//go:build windows

package main

import "syscall"

// systemLang reads the Windows display language (LANGID primary language 0x12 = Korean).
func systemLang() lang {
	r, _, _ := syscall.NewLazyDLL("kernel32.dll").NewProc("GetUserDefaultUILanguage").Call()
	if r&0x3ff == 0x12 {
		return langKo
	}
	return langEn
}
