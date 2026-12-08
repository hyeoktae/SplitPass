package proxy

import (
	"bytes"
	"strings"
	"testing"
)

func be16(n int) []byte { return []byte{byte(n >> 8), byte(n)} }

func clientHello(host string, trailing []byte) []byte {
	name := []byte(host)
	sni := append(append(append([]byte{0, 0}, be16(len(name)+5)...), be16(len(name)+3)...), 0)
	sni = append(append(sni, be16(len(name))...), name...)
	exts := append([]byte{0x00, 0x17, 0x00, 0x00}, sni...)
	hello := append([]byte{3, 3}, bytes.Repeat([]byte{7}, 32)...)
	hello = append(hello, 0x20)
	hello = append(hello, bytes.Repeat([]byte{9}, 32)...)
	hello = append(append(hello, be16(4)...), 0x13, 0x01, 0x13, 0x02)
	hello = append(hello, 1, 0)
	hello = append(append(hello, be16(len(exts))...), exts...)
	hs := append(append([]byte{1, 0}, be16(len(hello))...), hello...)
	rec := append(append([]byte{0x16, 3, 1}, be16(len(hs))...), hs...)
	return append(rec, trailing...)
}

func TestSNI(t *testing.T) {
	d := clientHello("blocked.example.com", nil)
	s, e, ok := sniRange(d)
	if !ok || string(d[s:e]) != "blocked.example.com" {
		t.Fatalf("sni: %v %q", ok, d[s:e])
	}
}

func TestFragment(t *testing.T) {
	host := "blocked.example.com"
	d := clientHello(host, []byte{0xAA, 0xBB})
	ch := Fragment(d)
	if len(ch) != 2 {
		t.Fatalf("chunks %d", len(ch))
	}
	var body []byte
	for _, c := range ch {
		if c[0] != 0x16 {
			t.Fatal("not a handshake record")
		}
		n := int(c[3])<<8 | int(c[4])
		body = append(body, c[5:5+n]...)
		if bytes.Contains(c, []byte(host)) {
			t.Fatal("a chunk holds the whole host")
		}
	}
	if !bytes.Equal(body, d[5:len(d)-2]) {
		t.Fatal("bodies do not rejoin")
	}
	if !bytes.HasSuffix(ch[1], []byte{0xAA, 0xBB}) {
		t.Fatal("trailing bytes lost")
	}
}

func TestNonTLSAndTruncated(t *testing.T) {
	d := []byte("GET / HTTP/1.1\r\n\r\n")
	if got := Fragment(d); len(got) != 1 || !bytes.Equal(got[0], d) {
		t.Fatal("non-TLS changed")
	}
	h := clientHello("a.com", nil)
	if _, _, ok := sniRange(h[:len(h)-3]); ok {
		t.Fatal("parsed truncated hello")
	}
}

func TestParseConnect(t *testing.T) {
	r, err := ParseRequest("CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")
	if err != nil || r.Kind != Connect || r.Host != "example.com" || r.Port != 443 {
		t.Fatalf("%+v %v", r, err)
	}
	r, err = ParseRequest("CONNECT [2606:4700::1]:8443 HTTP/1.1\r\n\r\n")
	if err != nil || r.Host != "2606:4700::1" || r.Port != 8443 {
		t.Fatalf("%+v %v", r, err)
	}
}

func TestParseHTTP(t *testing.T) {
	r, err := ParseRequest("GET http://example.com:8080/a?b=1 HTTP/1.1\r\nHost: example.com:8080\r\nProxy-Connection: keep-alive\r\nAccept: */*\r\n\r\n")
	if err != nil || r.Kind != HTTP || r.Port != 8080 {
		t.Fatalf("%+v %v", r, err)
	}
	want := "GET /a?b=1 HTTP/1.1\r\nHost: example.com:8080\r\nAccept: */*\r\nConnection: close\r\n\r\n"
	if string(r.ForwardHead) != want {
		t.Fatalf("head %q", r.ForwardHead)
	}
	if !strings.HasSuffix(string(r.ForwardHead[:r.SplitAt]), "Host: examp") {
		t.Fatalf("split %q", r.ForwardHead[:r.SplitAt])
	}
	if r.HTTPSURL() != "https://example.com/a?b=1" {
		t.Fatal(r.HTTPSURL())
	}
}

func TestBlockRedirect(t *testing.T) {
	hosts := map[string]bool{hostHash("block.example"): true}
	if !isBlockRedirect("HTTP/1.0 302 Redirect\r\nLocation: http://block.example/i11.html\r\n\r\n", hosts) ||
		!isBlockRedirect("HTTP/1.1 301 Moved\r\nlocation: http://BLOCK.example:80/\r\n\r\n", hosts) {
		t.Fatal("missed block")
	}
	for _, h := range []string{
		"HTTP/1.1 302 Found\r\nLocation: https://example.com/\r\n\r\n",
		"HTTP/1.1 302 Found\r\nLocation: http://block.example.com/\r\n\r\n",
		"HTTP/1.1 200 OK\r\nLocation: http://block.example/\r\n\r\n",
	} {
		if isBlockRedirect(h, hosts) {
			t.Fatalf("false positive: %q", h)
		}
	}
	if len(BlockPageHostHashes) != 1 {
		t.Fatal("block-page hash list changed")
	}
	for k := range BlockPageHostHashes {
		if len(k) != 64 {
			t.Fatalf("bad hash %q", k)
		}
	}
	if _, err := ParseRequest("hello\r\n\r\n"); err == nil {
		t.Fatal("garbage accepted")
	}
}
