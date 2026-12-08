package main

import (
	"os"
	"path/filepath"
	"strings"

	"splitpass/sysproxy"
)

const bypassHeader = `# SplitPass 제외 목록 — 여기 적은 주소는 SplitPass를 거치지 않고 바로 연결합니다.
# 한 줄에 하나씩. 와일드카드 사용 가능 (Windows는 CIDR 표기를 지원하지 않습니다).
# 예:
#   *.example.com
#   bank.example.kr
#   10.1.*
# Tailscale(100.*, *.ts.net)과 내부망 주소는 이미 기본으로 제외됩니다.
# 저장하고 메모장을 닫으면 바로 적용됩니다.

`

func bypassPath() string { return filepath.Join(sysproxy.StateDir(), "bypass.txt") }

// ParseBypass reads entries from user text: one per line (commas/spaces also split), "#" starts a comment.
func ParseBypass(text string) []string {
	var out []string
	text = strings.TrimPrefix(text, "\ufeff")
	for _, line := range strings.Split(text, "\n") {
		line = strings.SplitN(line, "#", 2)[0]
		for _, f := range strings.FieldsFunc(line, func(r rune) bool { return r == ',' || r == ';' || r == ' ' || r == '\t' || r == '\r' }) {
			out = append(out, f)
		}
	}
	return out
}

func loadBypass() []string {
	b, err := os.ReadFile(bypassPath())
	if err != nil {
		return nil
	}
	return ParseBypass(string(b))
}

// ensureBypassFile creates the list file with instructions if it does not exist yet.
func ensureBypassFile() string {
	p := bypassPath()
	if _, err := os.Stat(p); os.IsNotExist(err) {
		os.WriteFile(p, []byte("\ufeff"+bypassHeader), 0o644) // BOM so Notepad opens it as UTF-8
	}
	return p
}
