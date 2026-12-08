package proxy

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"net"
	"strconv"
	"sync"
	"syscall"
	"time"
)

const (
	maxHead = 64 << 10
	idle    = 10 * time.Minute // a direction with no data for this long ends the connection
)

var errForbidden = errors.New("refused local destination")

// Forbidden reports addresses the proxy refuses: this machine, unspecified, link-local, multicast.
// Browsers send names that are not on the bypass list through the proxy, so without this a page could reach
// local services via a name resolving to 127.0.0.1. Checked on the address actually dialed (no rebinding window).
func Forbidden(ip net.IP) bool {
	return ip == nil || ip.IsLoopback() || ip.IsUnspecified() || ip.IsLinkLocalUnicast() ||
		ip.IsLinkLocalMulticast() || ip.IsMulticast()
}

// dialer never goes through the system proxy and refuses Forbidden addresses.
var dialer = &net.Dialer{
	Timeout: 15 * time.Second,
	Control: func(network, address string, _ syscall.RawConn) error {
		host, _, err := net.SplitHostPort(address)
		if err != nil {
			return err
		}
		if Forbidden(net.ParseIP(host)) {
			return errForbidden
		}
		return nil
	},
}

// Server listens on Addr (use 127.0.0.1:port) and relays with SNI fragmentation.
type Server struct {
	Addr    string
	Logf    func(format string, args ...any)
	OnReady func() // called after the listener is up

	mu     sync.Mutex
	ln     net.Listener
	closed bool
}

func (s *Server) logf(f string, a ...any) {
	if s.Logf != nil {
		s.Logf(f, a...)
	}
}

// ListenAndServe blocks until Close or a listener error.
func (s *Server) ListenAndServe() error {
	ln, err := net.Listen("tcp", s.Addr)
	if err != nil {
		return err
	}
	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		ln.Close()
		return net.ErrClosed
	}
	s.ln = ln
	s.mu.Unlock()
	if s.OnReady != nil {
		s.OnReady()
	}
	for {
		c, err := ln.Accept()
		if err != nil {
			return err
		}
		go s.handle(c)
	}
}

func (s *Server) Close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.closed = true
	if s.ln != nil {
		s.ln.Close()
	}
}

func (s *Server) Closed() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.closed
}

// readHead reads up to and including the blank line that ends an HTTP head.
func readHead(r *bufio.Reader) (string, error) {
	var buf []byte
	for {
		line, err := r.ReadSlice('\n')
		buf = append(buf, line...)
		if err != nil && !errors.Is(err, bufio.ErrBufferFull) {
			return "", err
		}
		if len(buf) > maxHead {
			return "", errors.New("head too large")
		}
		if len(line) > 0 && (string(line) == "\r\n" || string(line) == "\n") && len(buf) > 2 {
			return string(buf), nil
		}
	}
}

func writeChunks(w net.Conn, chunks [][]byte) error {
	for i, c := range chunks {
		if i > 0 {
			time.Sleep(3 * time.Millisecond) // separate TCP segments
		}
		if _, err := w.Write(c); err != nil {
			return err
		}
	}
	return nil
}

func closeWrite(c net.Conn) {
	if t, ok := c.(*net.TCPConn); ok {
		t.CloseWrite()
	}
}

func (s *Server) handle(c net.Conn) {
	defer c.Close()
	c.SetReadDeadline(time.Now().Add(30 * time.Second))
	cr := bufio.NewReaderSize(c, maxHead)
	head, err := readHead(cr)
	if err != nil {
		return
	}
	c.SetReadDeadline(time.Time{})
	req, err := ParseRequest(head)
	if err != nil {
		io.WriteString(c, "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
		return
	}
	addr := net.JoinHostPort(req.Host, strconv.Itoa(req.Port))
	up, err := dialer.Dial("tcp", addr)
	if err != nil {
		s.logf("%s: %v", addr, err)
		io.WriteString(c, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
		return
	}
	defer up.Close()
	if t, ok := up.(*net.TCPConn); ok {
		t.SetNoDelay(true)
	}

	if req.Kind == Connect {
		if _, err := io.WriteString(c, "HTTP/1.1 200 Connection Established\r\n\r\n"); err != nil {
			return
		}
		done := make(chan struct{})
		go func() { pipe(c, up, up); close(done) }() // server->client right away (server-speaks-first protocols)
		if err := s.firstFlight(c, cr, up); err == nil {
			pipe(up, cr, c)
		}
		<-done
		return
	}

	// plain HTTP
	chunks := [][]byte{req.ForwardHead}
	if req.SplitAt > 0 && req.SplitAt < len(req.ForwardHead) {
		chunks = [][]byte{req.ForwardHead[:req.SplitAt], req.ForwardHead[req.SplitAt:]}
	}
	if err := writeChunks(up, chunks); err != nil {
		return
	}
	go pipe(up, cr, c) // request body, if any
	ur := bufio.NewReaderSize(up, maxHead)
	up.SetReadDeadline(time.Now().Add(idle))
	rhead, err := readHead(ur)
	if err != nil {
		return
	}
	if IsBlockRedirect(rhead) {
		s.logf("http blocked, upgrading: %s", req.HTTPSURL())
		fmt.Fprintf(c, "HTTP/1.1 307 Temporary Redirect\r\nLocation: %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", req.HTTPSURL())
		return
	}
	// we asked the origin for Connection: close, so tell the client too (no reuse for another host)
	if _, err := io.WriteString(c, CloseResponseHead(rhead)); err != nil {
		return
	}
	pipe(c, ur, up)
}

// firstFlight waits briefly for the client's first TLS record and sends it fragmented around the SNI.
// Anything else (or nothing, for server-speaks-first protocols) is left in cr for the relay.
func (s *Server) firstFlight(c net.Conn, cr *bufio.Reader, up net.Conn) error {
	c.SetReadDeadline(time.Now().Add(2 * time.Second))
	defer c.SetReadDeadline(time.Time{})
	hdr, err := cr.Peek(5)
	if err != nil {
		return nil
	}
	total, ok := handshakeRecordLength(hdr)
	if !ok || total > 20000 {
		return nil
	}
	buf := make([]byte, total)
	if _, err := io.ReadFull(cr, buf); err != nil {
		return err
	}
	return writeChunks(up, Fragment(buf))
}

// pipe copies src to dst until EOF, an error, or idle time with no data; then half-closes dst.
// srcConn is the connection under src (src may be a bufio.Reader over it).
func pipe(dst net.Conn, src io.Reader, srcConn net.Conn) {
	buf := make([]byte, 32<<10)
	for {
		srcConn.SetReadDeadline(time.Now().Add(idle))
		n, err := src.Read(buf)
		if n > 0 {
			dst.SetWriteDeadline(time.Now().Add(idle))
			if _, werr := dst.Write(buf[:n]); werr != nil {
				break
			}
		}
		if err != nil {
			break
		}
	}
	closeWrite(dst)
}
