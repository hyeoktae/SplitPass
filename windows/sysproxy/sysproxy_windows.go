//go:build windows

// Package sysproxy points the Windows (WinINet) user proxy at SplitPass and restores the previous settings.
package sysproxy

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strconv"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const (
	inetKey = `Software\Microsoft\Windows\CurrentVersion\Internet Settings`
	runKey  = `Software\Microsoft\Windows\CurrentVersion\Run`
	appName = "SplitPass"
)

// Bypass: tailnet (100.x, *.ts.net), LAN, loopback, single-label names.
const Bypass = "localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.2*;172.30.*;172.31.*;192.168.*;169.254.*;100.*;*.ts.net;*.local;<local>"

type saved struct {
	Enable      uint64 `json:"enable"`
	Server      string `json:"server"`
	HasServer   bool   `json:"has_server"`
	Override    string `json:"override"`
	HasOverride bool   `json:"has_override"`
}

func stateDir() string {
	d, err := os.UserConfigDir() // %APPDATA%
	if err != nil {
		d = os.TempDir()
	}
	d = filepath.Join(d, appName)
	os.MkdirAll(d, 0o755)
	return d
}

func statePath() string { return filepath.Join(stateDir(), "saved-proxy.json") }

// StateDir is where settings and logs live.
func StateDir() string { return stateDir() }

func refresh() {
	p := windows.NewLazySystemDLL("wininet.dll").NewProc("InternetSetOptionW")
	p.Call(0, 39, 0, 0) // INTERNET_OPTION_SETTINGS_CHANGED
	p.Call(0, 37, 0, 0) // INTERNET_OPTION_REFRESH
}

// Enable points the user proxy at 127.0.0.1:port; extra entries are appended to the bypass list.
func Enable(port int, extra []string) error {
	k, err := registry.OpenKey(registry.CURRENT_USER, inetKey, registry.QUERY_VALUE|registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	if _, err := os.Stat(statePath()); errors.Is(err, os.ErrNotExist) { // keep the oldest snapshot after a crash
		var s saved
		s.Enable, _, _ = k.GetIntegerValue("ProxyEnable")
		var e1, e2 error
		s.Server, _, e1 = k.GetStringValue("ProxyServer")
		s.Override, _, e2 = k.GetStringValue("ProxyOverride")
		s.HasServer, s.HasOverride = e1 == nil, e2 == nil
		if b, err := json.Marshal(s); err == nil {
			os.WriteFile(statePath(), b, 0o644)
		}
	}
	if err := k.SetStringValue("ProxyServer", "127.0.0.1:"+strconv.Itoa(port)); err != nil {
		return err
	}
	override := Bypass
	for _, e := range extra {
		override += ";" + e
	}
	if err := k.SetStringValue("ProxyOverride", override); err != nil {
		return err
	}
	if err := k.SetDWordValue("ProxyEnable", 1); err != nil {
		return err
	}
	refresh()
	return nil
}

func Disable() error {
	k, err := registry.OpenKey(registry.CURRENT_USER, inetKey, registry.QUERY_VALUE|registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	b, err := os.ReadFile(statePath())
	var s saved
	if err != nil || json.Unmarshal(b, &s) != nil {
		k.SetDWordValue("ProxyEnable", 0)
		refresh()
		return nil
	}
	if s.HasServer {
		k.SetStringValue("ProxyServer", s.Server)
	} else {
		k.DeleteValue("ProxyServer")
	}
	if s.HasOverride {
		k.SetStringValue("ProxyOverride", s.Override)
	} else {
		k.DeleteValue("ProxyOverride")
	}
	k.SetDWordValue("ProxyEnable", uint32(s.Enable))
	os.Remove(statePath())
	refresh()
	return nil
}

// Autostart reports whether SplitPass starts at sign-in.
func Autostart() bool {
	k, err := registry.OpenKey(registry.CURRENT_USER, runKey, registry.QUERY_VALUE)
	if err != nil {
		return false
	}
	defer k.Close()
	_, _, err = k.GetStringValue(appName)
	return err == nil
}

func SetAutostart(on bool) error {
	k, err := registry.OpenKey(registry.CURRENT_USER, runKey, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	if !on {
		return k.DeleteValue(appName)
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	return k.SetStringValue(appName, `"`+exe+`"`)
}
