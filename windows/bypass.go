package main

import (
	"os"
	"path/filepath"
	"strings"

	"splitpass/sysproxy"
)

const bypassHeader = "# SplitPass 제외 목록 (앱의 '제외 목록 편집' 화면에서 관리됩니다)\n"

func bypassPath() string { return filepath.Join(sysproxy.StateDir(), "bypass.txt") }

// ParseBypass reads entries from user text: one per line (commas/semicolons/spaces also split), "#" starts a comment.
func ParseBypass(text string) []string {
	var out []string
	text = strings.TrimPrefix(text, "\ufeff")
	for _, line := range strings.Split(text, "\n") {
		line = strings.SplitN(line, "#", 2)[0]
		out = append(out, strings.FieldsFunc(line, func(r rune) bool {
			return r == ',' || r == ';' || r == ' ' || r == '\t' || r == '\r'
		})...)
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

func saveBypass(entries []string) error {
	return os.WriteFile(bypassPath(), []byte(bypassHeader+strings.Join(entries, "\n")+"\n"), 0o644)
}

// ValidateBypass returns "" when entry is usable as a WinINet ProxyOverride entry, else a Korean reason.
func ValidateBypass(e string, existing []string) string {
	switch {
	case e == "":
		return "주소를 입력하세요."
	case len(e) > 253:
		return "너무 깁니다."
	case strings.Contains(e, "/"):
		return "Windows는 10.0.0.0/8 같은 표기를 지원하지 않습니다. 10.* 처럼 입력하세요."
	}
	for _, r := range e {
		ok := r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || strings.ContainsRune(".-_*:[]", r)
		if !ok {
			return "영문 도메인, IP, * 만 쓸 수 있습니다. (한글 도메인은 punycode로)"
		}
	}
	for _, x := range existing {
		if strings.EqualFold(x, e) {
			return "이미 목록에 있습니다."
		}
	}
	for _, x := range sysproxy.AllDefaultEntries() {
		if strings.EqualFold(x, e) {
			return "기본 제외 항목에 있습니다. 아래 체크박스로 켜고 끄세요."
		}
	}
	return ""
}
