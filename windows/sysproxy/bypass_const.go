package sysproxy

import "strconv"

// DefaultBypass is a built-in bypass group the user can switch off (except Locked). WinINet ProxyOverride syntax.
type DefaultBypass struct {
	ID      string   `json:"id"`
	Group   string   `json:"group"` // "local", "tailscale" or "lan" (display names live in the app)
	Label   string   `json:"label"`
	Entries []string `json:"-"`
	Locked  bool     `json:"locked"`
}

var Defaults = []DefaultBypass{
	{ID: "loopback", Group: "local", Label: "localhost · 127.*.*.*", Entries: []string{"localhost", "127.*"}, Locked: true},
	{ID: "ts-dns", Group: "tailscale", Label: "*.ts.net", Entries: []string{"*.ts.net"}},
	{ID: "ts-v4", Group: "tailscale", Label: "100.64.*.* ~ 100.127.*.*", Entries: octetRange("100.", 64, 127)},
	{ID: "lan-10", Group: "lan", Label: "10.*.*.*", Entries: []string{"10.*"}},
	{ID: "lan-172", Group: "lan", Label: "172.16.*.* ~ 172.31.*.*", Entries: octetRange("172.", 16, 31)},
	{ID: "lan-192", Group: "lan", Label: "192.168.*.*", Entries: []string{"192.168.*"}},
	{ID: "mdns", Group: "lan", Label: "*.local", Entries: []string{"*.local"}},
	{ID: "linklocal", Group: "lan", Label: "169.254.*.*", Entries: []string{"169.254.*"}},
	{ID: "plain", Group: "lan", Label: "<local>", Entries: []string{"<local>"}},
}

// octetRange returns prefix+N+".*" for N in [from, to] (WinINet has no CIDR syntax).
func octetRange(prefix string, from, to int) []string {
	var out []string
	for n := from; n <= to; n++ {
		out = append(out, prefix+strconv.Itoa(n)+".*")
	}
	return out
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
