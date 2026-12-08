package main

import (
	"regexp"
	"strings"
	"testing"
)

func TestMessagesComplete(t *testing.T) {
	hangul := regexp.MustCompile("[가-힣]")
	for k, v := range messages {
		if v[langKo] == "" || v[langEn] == "" {
			t.Errorf("%s: missing translation", k)
		}
		if strings.Count(v[langKo], "%d") != strings.Count(v[langEn], "%d") {
			t.Errorf("%s: placeholder mismatch", k)
		}
		if hangul.MatchString(v[langEn]) {
			t.Errorf("%s: Korean in English text", k)
		}
	}
}

func TestParseLang(t *testing.T) {
	for in, want := range map[string]lang{"ko": langKo, "ko_KR.UTF-8": langKo, "en-US": langEn, "ja_JP": langEn, "C": langEn} {
		if got := parseLang(in); got != want {
			t.Errorf("parseLang(%q) = %v, want %v", in, got, want)
		}
	}
}
