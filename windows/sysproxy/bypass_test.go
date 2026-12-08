package sysproxy

import (
	"slices"
	"testing"
)

func TestBypassList(t *testing.T) {
	all := BypassList(nil, []string{"a.example.com", "100.*"})
	if !slices.Contains(all, "*.ts.net") || all[len(all)-1] != "a.example.com" {
		t.Fatalf("all: %v", all)
	}
	no := BypassList(map[string]bool{"ts-dns": true, "ts-v4": true, "loopback": true}, nil)
	if slices.Contains(no, "*.ts.net") || slices.Contains(no, "100.*") || !slices.Contains(no, "127.*") {
		t.Fatalf("disabled: %v", no)
	}
}
