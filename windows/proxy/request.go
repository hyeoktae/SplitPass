package proxy

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net"
	"net/url"
	"strconv"
	"strings"
)

type Kind int

const (
	Connect Kind = iota
	HTTP
)

// Request is the first request a client sends to the proxy.
type Request struct {
	Kind        Kind
	Host        string
	Port        int
	ForwardHead []byte // HTTP only: head rewritten for the origin server
	SplitAt     int    // HTTP only: split offset in ForwardHead (middle of the Host value), 0 = none
	Path        string // HTTP only: origin-form path
}

// HTTPSURL is the same resource over HTTPS (used when plain HTTP is censored).
func (r *Request) HTTPSURL() string {
	h := r.Host
	if strings.Contains(h, ":") {
		h = "[" + h + "]"
	}
	return "https://" + h + r.Path
}

var errBad = errors.New("bad proxy request")

func ParseRequest(head string) (*Request, error) {
	lines := strings.Split(strings.TrimRight(head, "\r\n"), "\r\n")
	parts := strings.Fields(lines[0])
	if len(parts) != 3 {
		return nil, errBad
	}
	method, target, version := parts[0], parts[1], parts[2]
	if strings.EqualFold(method, "CONNECT") {
		h, p, err := hostPort(target, 443)
		if err != nil {
			return nil, err
		}
		return &Request{Kind: Connect, Host: h, Port: p}, nil
	}
	if !strings.HasPrefix(strings.ToLower(target), "http://") {
		return nil, errBad
	}
	rest := target[7:]
	authority, path := rest, "/"
	if i := strings.IndexByte(rest, '/'); i >= 0 {
		authority, path = rest[:i], rest[i:]
	}
	h, p, err := hostPort(authority, 80)
	if err != nil {
		return nil, err
	}
	dropped := map[string]bool{"proxy-connection": true, "connection": true, "keep-alive": true, "proxy-authorization": true}
	var b strings.Builder
	b.WriteString(method + " " + path + " " + version + "\r\n")
	hasHost := false
	for _, line := range lines[1:] {
		name := strings.ToLower(strings.TrimSpace(strings.SplitN(line, ":", 2)[0]))
		if line == "" || dropped[name] {
			continue
		}
		if name == "host" {
			hasHost = true
		}
		b.WriteString(line + "\r\n")
	}
	if !hasHost {
		b.WriteString("Host: " + authority + "\r\n")
	}
	b.WriteString("Connection: close\r\n\r\n")
	out := b.String()
	split := 0
	if i := strings.Index(strings.ToLower(out), "\r\nhost: "); i >= 0 {
		half := len(h) / 2
		if half < 1 {
			half = 1
		}
		split = i + len("\r\nHost: ") + half
	}
	return &Request{Kind: HTTP, Host: h, Port: p, ForwardHead: []byte(out), SplitAt: split, Path: path}, nil
}

func hostPort(s string, def int) (string, int, error) {
	if !strings.Contains(s, ":") || (strings.HasPrefix(s, "[") && strings.HasSuffix(s, "]")) {
		h := strings.Trim(s, "[]")
		if h == "" {
			return "", 0, errBad
		}
		return h, def, nil
	}
	h, ps, err := net.SplitHostPort(s)
	if err != nil || h == "" {
		return "", 0, errBad
	}
	p, err := strconv.Atoi(ps)
	if err != nil || p <= 0 || p > 65535 {
		return "", 0, errBad
	}
	return h, p, nil
}

// CloseResponseHead returns the response head with Connection: close (keep-alive headers removed).
func CloseResponseHead(head string) string {
	lines := strings.Split(strings.TrimRight(head, "\r\n"), "\r\n")
	out := []string{lines[0]}
	for _, l := range lines[1:] {
		name := strings.ToLower(strings.TrimSpace(strings.SplitN(l, ":", 2)[0]))
		if name == "connection" || name == "keep-alive" || name == "proxy-connection" {
			continue
		}
		out = append(out, l)
	}
	return strings.Join(append(out, "Connection: close", "", ""), "\r\n")
}

// BlockPageHostHashes holds the SHA-256 (hex) of known block-page host names. Stored as hashes so the
// source does not carry the names.
var BlockPageHostHashes = map[string]bool{"f3226a8f5ffe8167f0a65777c67996988ec4d9aa56a4cbaffc774e67f7f47790": true}

// IsBlockRedirect reports whether a plain-HTTP response head is a 30x redirect to a known block page.
func IsBlockRedirect(head string) bool { return isBlockRedirect(head, BlockPageHostHashes) }

func isBlockRedirect(head string, hosts map[string]bool) bool {
	lines := strings.Split(head, "\r\n")
	if !strings.HasPrefix(strings.ToLower(lines[0]), "http/") || !strings.Contains(lines[0], " 30") {
		return false
	}
	for _, l := range lines[1:] {
		k, v, ok := strings.Cut(l, ":")
		if !ok || !strings.EqualFold(strings.TrimSpace(k), "location") {
			continue
		}
		if u, err := url.Parse(strings.TrimSpace(v)); err == nil && u.Hostname() != "" && hosts[hostHash(u.Hostname())] {
			return true
		}
	}
	return false
}

func hostHash(h string) string {
	sum := sha256.Sum256([]byte(strings.ToLower(h)))
	return hex.EncodeToString(sum[:])
}
