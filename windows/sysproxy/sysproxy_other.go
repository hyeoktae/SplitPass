//go:build !windows

// Package sysproxy is a no-op off Windows (lets the proxy core run and be tested on other OSes).
package sysproxy

import "os"

func Enable(port int, bypass []string) error { return nil }
func Disable() error                         { return nil }
func Autostart() bool                        { return false }
func SetAutostart(on bool) error             { return nil }
func StateDir() string                       { return os.TempDir() }
