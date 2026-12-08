package main

import (
	"encoding/json"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"time"

	"splitpass/proxy"
	"splitpass/sysproxy"
)

// App owns the proxy server and keeps the system proxy in sync with (wanted on) && (listening).
type App struct {
	port int
	srv  *proxy.Server

	mu        sync.Mutex
	on        bool
	listening bool
	applied   *bool
	bypass    []string        // extra bypass entries last applied
	disabled  map[string]bool // built-in bypass groups switched off
	applyMu   sync.Mutex      // serializes registry changes
	ui        *UI
	onChange  func()
}

type settings struct {
	On               bool     `json:"on"`
	DisabledDefaults []string `json:"disabled_defaults,omitempty"`
	FirstRun         bool     `json:"-"`
}

func settingsPath() string { return filepath.Join(sysproxy.StateDir(), "settings.json") }

func loadSettings() settings {
	b, err := os.ReadFile(settingsPath())
	if err != nil {
		return settings{On: true, FirstRun: true}
	}
	s := settings{On: true}
	json.Unmarshal(b, &s)
	return s
}

func (a *App) save() {
	var dis []string
	for id := range a.disabled {
		dis = append(dis, id)
	}
	slices.Sort(dis)
	b, _ := json.Marshal(settings{On: a.on, DisabledDefaults: dis})
	os.WriteFile(settingsPath(), b, 0o644)
}

func NewApp(port int) *App {
	s := loadSettings()
	if s.FirstRun {
		// A crash leaves the system proxy pointing at a dead port; starting at sign-in repairs that.
		sysproxy.SetAutostart(true)
	}
	dis := map[string]bool{}
	for _, id := range s.DisabledDefaults {
		dis[id] = true
	}
	return &App{port: port, on: s.On, disabled: dis}
}

// Start runs the proxy, retrying every second while the port is taken.
func (a *App) Start() {
	go func() {
		for {
			srv := &proxy.Server{Addr: fmt.Sprintf("127.0.0.1:%d", a.port), Logf: log.Printf}
			srv.OnReady = func() { a.setListening(true) }
			a.mu.Lock()
			a.srv = srv
			a.mu.Unlock()
			err := srv.ListenAndServe()
			if srv.Closed() {
				return
			}
			log.Printf("listener: %v; retrying in 1s", err)
			a.setListening(false)
			time.Sleep(time.Second)
		}
	}()
	a.apply()
}

func (a *App) setListening(v bool) {
	a.mu.Lock()
	changed := a.listening != v
	a.listening = v
	a.mu.Unlock()
	if changed {
		a.apply()
	}
}

func (a *App) SetOn(v bool) {
	a.mu.Lock()
	a.on = v
	a.save()
	a.mu.Unlock()
	a.apply()
}

func (a *App) State() (on, listening bool) {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.on, a.listening
}

func (a *App) apply() {
	a.applyMu.Lock()
	defer a.applyMu.Unlock()
	on, listening := a.State()
	want := on && listening
	a.mu.Lock()
	extra := sysproxy.BypassList(a.disabled, loadBypass())
	a.mu.Unlock()
	if a.applied == nil || *a.applied != want || (want && !slices.Equal(extra, a.bypass)) {
		var err error
		if want {
			err = sysproxy.Enable(a.port, extra)
		} else {
			err = sysproxy.Disable(a.port)
		}
		if err != nil {
			log.Printf("system proxy: %v", err)
		} else {
			a.applied = &want
			a.bypass = extra
			log.Printf("system proxy %v", map[bool]string{true: "on", false: "off"}[want])
		}
	}
	if a.onChange != nil {
		a.onChange()
	}
}

// DefaultOn reports whether a built-in bypass group is in use.
func (a *App) DefaultOn(d sysproxy.DefaultBypass) bool {
	a.mu.Lock()
	defer a.mu.Unlock()
	return d.Locked || !a.disabled[d.ID]
}

// SetDefault switches a built-in bypass group on or off (locked groups stay on).
func (a *App) SetDefault(id string, on bool) {
	a.mu.Lock()
	if a.disabled == nil {
		a.disabled = map[string]bool{}
	}
	for _, d := range sysproxy.Defaults {
		if d.ID == id && !d.Locked {
			if on {
				delete(a.disabled, id)
			} else {
				a.disabled[id] = true
			}
		}
	}
	a.save()
	a.mu.Unlock()
	a.apply()
}

// EditBypass opens the exclusion-list page in the default browser.
func (a *App) EditBypass() {
	a.mu.Lock()
	if a.ui == nil {
		a.ui = &UI{app: a}
	}
	ui := a.ui
	a.mu.Unlock()
	u, err := ui.URL()
	if err == nil {
		err = openURL(u)
	}
	if err != nil {
		log.Printf("bypass ui: %v", err)
	}
}

// Shutdown restores the system proxy and stops the server.
func (a *App) Shutdown() {
	a.applyMu.Lock()
	sysproxy.Disable(a.port)
	a.applyMu.Unlock()
	a.mu.Lock()
	if a.srv != nil {
		a.srv.Close()
	}
	a.mu.Unlock()
}
