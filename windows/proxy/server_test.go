package proxy

import (
	"bufio"
	"net"
	"strings"
	"testing"
)

func TestForbidden(t *testing.T) {
	for _, s := range []string{"127.0.0.1", "0.0.0.0", "169.254.169.254", "::1", "fe80::1", "::ffff:127.0.0.1"} {
		if !Forbidden(net.ParseIP(s)) {
			t.Errorf("%s allowed", s)
		}
	}
	for _, s := range []string{"192.168.0.1", "10.0.0.1", "100.101.102.103", "1.1.1.1"} {
		if Forbidden(net.ParseIP(s)) {
			t.Errorf("%s refused", s)
		}
	}
}

func TestCloseResponseHead(t *testing.T) {
	got := CloseResponseHead("HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: keep-alive\r\nKeep-Alive: timeout=5\r\n\r\n")
	if got != "HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\n" {
		t.Fatalf("%q", got)
	}
}

// A CONNECT to a loopback service must be refused (502), not relayed.
func TestRefusesLoopback(t *testing.T) {
	target, _ := net.Listen("tcp", "127.0.0.1:0")
	defer target.Close()
	srv := &Server{Addr: "127.0.0.1:0"}
	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	srv.ln = ln
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go srv.handle(c)
		}
	}()
	defer ln.Close()
	for _, host := range []string{target.Addr().String(), "localhost:" + strings.Split(target.Addr().String(), ":")[1]} {
		c, _ := net.Dial("tcp", ln.Addr().String())
		c.Write([]byte("CONNECT " + host + " HTTP/1.1\r\n\r\n"))
		line, _ := bufio.NewReader(c).ReadString('\n')
		c.Close()
		if !strings.Contains(line, "502") {
			t.Fatalf("%s: %q", host, line)
		}
	}
}
