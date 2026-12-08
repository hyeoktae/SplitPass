package main

import (
	"reflect"
	"testing"
)

func TestParseBypass(t *testing.T) {
	got := ParseBypass("\ufeff# header\r\n*.example.com\r\nbank.example.kr, 10.1.*  # office\r\n\r\n intranet ")
	exp := []string{"*.example.com", "bank.example.kr", "10.1.*", "intranet"}
	if !reflect.DeepEqual(got, exp) {
		t.Fatalf("got %q", got)
	}
}
