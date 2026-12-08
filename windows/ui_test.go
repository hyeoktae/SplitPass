package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func call(t *testing.T, h http.Handler, path, token, entry string) (int, string) {
	t.Helper()
	req := httptest.NewRequest("POST", path, strings.NewReader(`{"entry":"`+entry+`"}`))
	req.Header.Set("X-Token", token)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec.Code, rec.Body.String()
}

func TestUI(t *testing.T) {
	t.Setenv("TMPDIR", t.TempDir())
	defer func(l lang) { curLang = l }(curLang)
	curLang = langEn
	u := &UI{app: &App{}, token: "tok"}
	h := u.Handler()

	if c, _ := call(t, h, "/api/state", "wrong", ""); c != 403 {
		t.Fatalf("token not enforced: %d", c)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest("GET", "/?t=nope", nil))
	if rec.Code != 403 {
		t.Fatalf("page token not enforced: %d", rec.Code)
	}
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest("GET", "/?t=tok", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), `"tok"`) || !strings.Contains(rec.Body.String(), `"title":"Exclusions"`) ||
		!strings.Contains(rec.Body.String(), `lang="en"`) || strings.Contains(rec.Body.String(), "__MESSAGES__") {
		t.Fatalf("page: %d", rec.Code)
	}

	_, body := call(t, h, "/api/add", "tok", "*.example.com, bank.example.kr")
	if !strings.Contains(body, `"user":["*.example.com","bank.example.kr"]`) || strings.Contains(body, "error") {
		t.Fatalf("add: %s", body)
	}
	if _, body = call(t, h, "/api/add", "tok", "10.0.0.0/8"); !strings.Contains(body, "10.*") {
		t.Fatalf("cidr not rejected: %s", body)
	}
	if _, body = call(t, h, "/api/add", "tok", "BANK.example.kr"); !strings.Contains(body, "Already in the list") {
		t.Fatalf("dup not rejected: %s", body)
	}
	if _, body = call(t, h, "/api/add", "tok", "*.ts.net"); !strings.Contains(body, "built-in exclusion") {
		t.Fatalf("builtin dup not rejected: %s", body)
	}
	if _, body = call(t, h, "/api/remove", "tok", "*.example.com"); !strings.Contains(body, `"user":["bank.example.kr"]`) {
		t.Fatalf("remove: %s", body)
	}

	req := httptest.NewRequest("POST", "/api/default", strings.NewReader(`{"id":"ts-v4","on":false}`))
	req.Header.Set("X-Token", "tok")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if !strings.Contains(rec.Body.String(), `"id":"ts-v4","group":"tailscale","label":"100.64.*.* ~ 100.127.*.*","locked":false,"on":false`) {
		t.Fatalf("toggle: %s", rec.Body.String())
	}
	req = httptest.NewRequest("POST", "/api/default", strings.NewReader(`{"id":"loopback","on":false}`))
	req.Header.Set("X-Token", "tok")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if !strings.Contains(rec.Body.String(), `"id":"loopback","group":"local","label":"localhost · 127.*.*.*","locked":true,"on":true`) {
		t.Fatalf("locked toggled: %s", rec.Body.String())
	}
}
