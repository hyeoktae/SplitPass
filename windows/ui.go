package main

import (
	"crypto/rand"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"net"
	"net/http"
	"strings"
	"sync"

	"splitpass/sysproxy"
)

//go:embed ui.html
var uiHTML string

// UI serves the exclusion-list page on a random loopback port. Every request needs the per-run token,
// and API calls need it in a custom header, so other web pages cannot drive it.
type UI struct {
	app   *App
	token string
	mu    sync.Mutex
	url   string
}

func newToken() string {
	b := make([]byte, 16)
	rand.Read(b)
	return hex.EncodeToString(b)
}

// URL starts the server on first use and returns the page address.
func (u *UI) URL() (string, error) {
	u.mu.Lock()
	defer u.mu.Unlock()
	if u.url != "" {
		return u.url, nil
	}
	u.token = newToken()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return "", err
	}
	go http.Serve(ln, u.Handler())
	u.url = "http://" + ln.Addr().String() + "/?t=" + u.token
	return u.url, nil
}

type uiDefault struct {
	sysproxy.DefaultBypass
	On bool `json:"on"`
}

type uiState struct {
	User     []string    `json:"user"`
	Defaults []uiDefault `json:"defaults"`
	Active   bool        `json:"active"`
	Error    string      `json:"error,omitempty"`
}

func (u *UI) state(errMsg string) uiState {
	on, listening := u.app.State()
	user := loadBypass()
	if user == nil {
		user = []string{}
	}
	var defs []uiDefault
	for _, d := range sysproxy.Defaults {
		on := u.app.DefaultOn(d)
		if d.ID == "plain" {
			d.Label = T("label.plain")
		}
		defs = append(defs, uiDefault{DefaultBypass: d, On: on})
	}
	return uiState{User: user, Defaults: defs, Active: on && listening, Error: errMsg}
}

func (u *UI) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("t") != u.token {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'")
		msgs, _ := json.Marshal(pageMessages()) // json escapes <, > and & so it is safe inside <script>
		page := strings.NewReplacer("__TOKEN__", u.token, "__LANG__", curLang.tag(), "__MESSAGES__", string(msgs)).Replace(uiHTML)
		w.Write([]byte(page))
	})
	type reqBody struct {
		Entry string `json:"entry"`
		ID    string `json:"id"`
		On    bool   `json:"on"`
	}
	api := func(fn func(b reqBody) string) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			if r.Header.Get("X-Token") != u.token {
				http.Error(w, "forbidden", http.StatusForbidden)
				return
			}
			var body reqBody
			json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10)).Decode(&body)
			msg := ""
			if fn != nil {
				body.Entry = strings.TrimSpace(body.Entry)
				msg = fn(body)
			}
			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(u.state(msg))
		}
	}
	mux.HandleFunc("POST /api/state", api(nil))
	mux.HandleFunc("POST /api/add", api(func(b reqBody) string { return u.add(b.Entry) }))
	mux.HandleFunc("POST /api/remove", api(func(b reqBody) string { return u.remove(b.Entry) }))
	mux.HandleFunc("POST /api/default", api(func(b reqBody) string { u.app.SetDefault(b.ID, b.On); return "" }))
	return mux
}

// add accepts one or several entries (pasted with commas/newlines); returns the first error.
func (u *UI) add(text string) string {
	cur := loadBypass()
	parts := ParseBypass(text)
	if len(parts) == 0 {
		return T("errEmpty")
	}
	first := ""
	for _, p := range parts {
		if m := ValidateBypass(p, cur); m != "" {
			if first == "" {
				if len(parts) > 1 {
					m = p + ": " + m
				}
				first = m
			}
			continue
		}
		cur = append(cur, p)
	}
	if err := saveBypass(cur); err != nil {
		return T("errSave") + err.Error()
	}
	u.app.apply()
	return first
}

func (u *UI) remove(e string) string {
	cur := loadBypass()
	out := cur[:0]
	for _, x := range cur {
		if x != e {
			out = append(out, x)
		}
	}
	if err := saveBypass(out); err != nil {
		return T("errSave") + err.Error()
	}
	u.app.apply()
	return ""
}
