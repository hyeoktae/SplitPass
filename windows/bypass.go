package main

import (
	"os"
	"path/filepath"
	"strings"

	"splitpass/sysproxy"
)

const bypassHeader = "# SplitPass exclusion list (managed from the app's exclusion page)\n"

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

// ValidateBypass returns "" when entry is usable as a WinINet ProxyOverride entry, else a reason in the UI language.
func ValidateBypass(e string, existing []string) string {
	switch {
	case e == "":
		return T("errEmpty")
	case len(e) > 253:
		return T("errTooLong")
	case strings.Contains(e, "/"):
		return T("errCIDR")
	}
	for _, r := range e {
		ok := r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || strings.ContainsRune(".-_*:[]", r)
		if !ok {
			return T("errChars")
		}
	}
	for _, x := range existing {
		if strings.EqualFold(x, e) {
			return T("errDuplicate")
		}
	}
	for _, x := range sysproxy.AllDefaultEntries() {
		if strings.EqualFold(x, e) {
			return T("errBuiltin")
		}
	}
	return ""
}
