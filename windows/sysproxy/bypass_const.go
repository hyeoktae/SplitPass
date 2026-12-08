package sysproxy

// DefaultBypass is a built-in bypass group the user can switch off (except Locked). WinINet ProxyOverride syntax.
type DefaultBypass struct {
	ID      string   `json:"id"`
	Group   string   `json:"group"`
	Label   string   `json:"label"`
	Entries []string `json:"-"`
	Locked  bool     `json:"locked"`
}

var Defaults = []DefaultBypass{
	{ID: "loopback", Group: "이 컴퓨터", Label: "localhost · 127.*.*.*", Entries: []string{"localhost", "127.*"}, Locked: true},
	{ID: "ts-dns", Group: "Tailscale", Label: "*.ts.net", Entries: []string{"*.ts.net"}},
	{ID: "ts-v4", Group: "Tailscale", Label: "100.*.*.*", Entries: []string{"100.*"}},
	{ID: "lan-10", Group: "내부망", Label: "10.*.*.*", Entries: []string{"10.*"}},
	{ID: "lan-172", Group: "내부망", Label: "172.16.*.* ~ 172.31.*.*", Entries: []string{"172.16.*", "172.17.*", "172.18.*", "172.19.*", "172.2*", "172.30.*", "172.31.*"}},
	{ID: "lan-192", Group: "내부망", Label: "192.168.*.*", Entries: []string{"192.168.*"}},
	{ID: "mdns", Group: "내부망", Label: "*.local", Entries: []string{"*.local"}},
	{ID: "linklocal", Group: "내부망", Label: "169.254.*.*", Entries: []string{"169.254.*"}},
	{ID: "plain", Group: "내부망", Label: "점 없는 이름 (예: nas, printer)", Entries: []string{"<local>"}},
}

// AllDefaultEntries lists every built-in entry (for duplicate checks).
func AllDefaultEntries() []string {
	var out []string
	for _, d := range Defaults {
		out = append(out, d.Entries...)
	}
	return out
}

// BypassList is the effective list: enabled built-ins (locked ones always) + user entries.
func BypassList(disabled map[string]bool, extra []string) []string {
	var out []string
	seen := map[string]bool{}
	for _, d := range Defaults {
		if d.Locked || !disabled[d.ID] {
			for _, e := range d.Entries {
				out = append(out, e)
				seen[e] = true
			}
		}
	}
	for _, e := range extra {
		if !seen[e] {
			out = append(out, e)
			seen[e] = true
		}
	}
	return out
}
