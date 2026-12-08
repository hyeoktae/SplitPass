//go:build !windows

package main

import "os"

// systemLang reads the POSIX locale variables (used when testing off Windows).
func systemLang() lang {
	for _, k := range []string{"LC_ALL", "LC_MESSAGES", "LANG"} {
		if v := os.Getenv(k); v != "" {
			return parseLang(v)
		}
	}
	return langEn
}
