package main

import (
	"fmt"
	"os"
	"strings"
)

// UI language: Korean or English. SPLITPASS_LANG (ko/en) overrides the system language; anything
// other than Korean gets English.
type lang int

const (
	langKo lang = iota
	langEn
)

var curLang = detectLang()

func detectLang() lang {
	if v := os.Getenv("SPLITPASS_LANG"); v != "" {
		return parseLang(v)
	}
	return systemLang()
}

// parseLang reads tags such as "ko", "ko_KR.UTF-8", "en-US".
func parseLang(s string) lang {
	if strings.HasPrefix(strings.ToLower(s), "ko") {
		return langKo
	}
	return langEn
}

func (l lang) tag() string {
	if l == langKo {
		return "ko"
	}
	return "en"
}

// messages maps a key to [Korean, English].
var messages = map[string][2]string{
	"statusOff":        {"꺼짐", "Off"},
	"statusOn":         {"켜짐 — 차단 우회 중", "On — bypassing blocks"},
	"statusWaiting":    {"대기 — 포트 %d 여는 중 (시스템 프록시 해제됨)", "Waiting — opening port %d (system proxy off)"},
	"on":               {"켜짐", "On"},
	"off":              {"꺼짐", "Off"},
	"turnOff":          {"끄기", "Turn Off"},
	"turnOn":           {"켜기", "Turn On"},
	"editBypass":       {"제외 목록 편집…", "Edit Exclusions…"},
	"editBypassTip":    {"SplitPass를 거치지 않을 주소", "Addresses that skip SplitPass"},
	"startWithWindows": {"Windows 시작 시 자동 실행", "Start with Windows"},
	"quit":             {"종료 (프록시 설정 원복)", "Quit (Restore Proxy Settings)"},
	"title":            {"제외 목록", "Exclusions"},
	"subtitle":         {"여기 있는 주소는 SplitPass를 거치지 않고 바로 연결됩니다.", "Addresses listed here connect directly, without SplitPass."},
	"placeholder":      {"예: *.example.com, bank.example.kr, 10.1.*", "e.g. *.example.com, intranet.example.org, 10.1.*"},
	"add":              {"추가", "Add"},
	"hint":             {"*.example.com 처럼 쓰면 모든 하위 주소가 포함됩니다. 여러 개를 쉼표로 붙여넣어도 됩니다.", "*.example.com covers every subdomain. You can paste several entries separated by commas."},
	"myEntries":        {"내가 추가한 항목", "Added by You"},
	"count":            {"%d개", "%d"},
	"emptyList":        {"아직 추가한 항목이 없습니다", "Nothing added yet"},
	"delete":           {"삭제", "Delete"},
	"builtinSummary":   {"기본 제외 항목 — %d/%d개 사용 중", "Built-in exclusions — %d of %d in use"},
	"group.local":      {"이 컴퓨터", "This Computer"},
	"group.tailscale":  {"Tailscale", "Tailscale"},
	"group.lan":        {"내부망", "Local Network"},
	"note.local":       {"항상 제외됩니다.", "Always excluded."},
	"note.tailscale":   {"Tailscale을 쓰지 않으면 꺼도 됩니다.", "Can be turned off if you don't use Tailscale."},
	"note.lan":         {"공유기·사내망·프린터 같은 주소입니다.", "Router, office network, printers and similar."},
	"label.plain":      {"점 없는 이름 (예: nas, printer)", "Names without dots (e.g. nas, printer)"},
	"errEmpty":         {"주소를 입력하세요.", "Enter an address."},
	"errTooLong":       {"너무 깁니다.", "Too long."},
	"errCIDR":          {"Windows는 10.0.0.0/8 같은 표기를 지원하지 않습니다. 10.* 처럼 입력하세요.", "Windows doesn't support notation like 10.0.0.0/8. Use 10.* instead."},
	"errChars":         {"영문 도메인, IP, * 만 쓸 수 있습니다. (한글 도메인은 punycode로)", "Only ASCII domains, IPs and * are allowed (use punycode for international domains)."},
	"errDuplicate":     {"이미 목록에 있습니다.", "Already in the list."},
	"errBuiltin":       {"기본 제외 항목에 있습니다. 아래 체크박스로 켜고 끄세요.", "This is a built-in exclusion. Use the checkboxes below to turn it on or off."},
	"errSave":          {"저장 실패: ", "Couldn't save: "},
	"errRequest":       {"요청 실패", "Request failed"},
}

// T returns the message for key in the current language, formatted with args.
func T(key string, args ...any) string {
	m, ok := messages[key]
	if !ok {
		return key
	}
	s := m[curLang]
	if len(args) > 0 {
		return fmt.Sprintf(s, args...)
	}
	return s
}

// pageMessages is the message table for the exclusion page in the current language.
func pageMessages() map[string]string {
	out := make(map[string]string, len(messages))
	for k, v := range messages {
		out[k] = v[curLang]
	}
	return out
}
