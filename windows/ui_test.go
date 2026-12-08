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
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), `"tok"`) {
		t.Fatalf("page: %d", rec.Code)
	}

	_, body := call(t, h, "/api/add", "tok", "*.example.com, bank.example.kr")
	if !strings.Contains(body, `"user":["*.example.com","bank.example.kr"]`) || strings.Contains(body, "error") {
		t.Fatalf("add: %s", body)
	}
	if _, body = call(t, h, "/api/add", "tok", "10.0.0.0/8"); !strings.Contains(body, "10.*") {
		t.Fatalf("cidr not rejected: %s", body)
	}
	if _, body = call(t, h, "/api/add", "tok", "BANK.example.kr"); !strings.Contains(body, "이미") {
		t.Fatalf("dup not rejected: %s", body)
	}
	if _, body = call(t, h, "/api/add", "tok", "*.ts.net"); !strings.Contains(body, "기본") {
		t.Fatalf("builtin dup not rejected: %s", body)
	}
	if _, body = call(t, h, "/api/remove", "tok", "*.example.com"); !strings.Contains(body, `"user":["bank.example.kr"]`) {
		t.Fatalf("remove: %s", body)
	}
}
