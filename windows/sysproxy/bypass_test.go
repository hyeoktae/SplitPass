package sysproxy

import (
	"slices"
	"testing"
)

func TestBypassList(t *testing.T) {
	all := BypassList(nil, []string{"a.example.com", "*.ts.net"})
	if !slices.Contains(all, "*.ts.net") || all[len(all)-1] != "a.example.com" {
		t.Fatalf("all: %v", all)
	}
	if slices.Contains(all, "172.2*") || !slices.Contains(all, "172.25.*") || slices.Contains(all, "172.32.*") || !slices.Contains(all, "100.127.*") || slices.Contains(all, "100.128.*") {
		t.Fatalf("ranges: %v", all)
	}
	no := BypassList(map[string]bool{"ts-dns": true, "ts-v4": true, "loopback": true}, nil)
	if slices.Contains(no, "*.ts.net") || slices.Contains(no, "100.64.*") || !slices.Contains(no, "127.*") {
		t.Fatalf("disabled: %v", no)
	}
}
