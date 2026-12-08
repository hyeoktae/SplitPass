import Foundation
import CFNetwork

/// Points macOS system HTTP/HTTPS proxy at the local proxy, and restores the previous settings.
public enum SystemProxy {
    /// A built-in bypass group the user can switch off (except `locked`).
    public struct DefaultBypass: Identifiable, Hashable {
        public let id: String
        public let group: String   // "local", "tailscale" or "lan"; see L10n.groupName
        public let label: String
        public let entries: [String]
        public let locked: Bool
    }

    public static let defaultBypass: [DefaultBypass] = [
        .init(id: "loopback", group: "local", label: "localhost · 127.0.0.1 · ::1", entries: ["localhost", "127.0.0.1", "::1"], locked: true),
        .init(id: "ts-dns", group: "tailscale", label: "*.ts.net", entries: ["*.ts.net"], locked: false),
        .init(id: "ts-v4", group: "tailscale", label: "100.64.*.* ~ 100.127.*.*", entries: ["100.64.0.0/10"], locked: false),
        .init(id: "ts-v6", group: "tailscale", label: "fd7a:115c:a1e0::/48", entries: ["fd7a:115c:a1e0::/48"], locked: false),
        .init(id: "lan-10", group: "lan", label: "10.*.*.*", entries: ["10.0.0.0/8"], locked: false),
        .init(id: "lan-172", group: "lan", label: "172.16.*.* ~ 172.31.*.*", entries: ["172.16.0.0/12"], locked: false),
        .init(id: "lan-192", group: "lan", label: "192.168.*.*", entries: ["192.168.0.0/16"], locked: false),
        .init(id: "mdns", group: "lan", label: "*.local", entries: ["*.local"], locked: false),
        .init(id: "linklocal", group: "lan", label: "169.254.*.*", entries: ["169.254/16"], locked: false),
    ]

    /// Every built-in entry (for duplicate checks).
    public static var bypass: [String] { defaultBypass.flatMap(\.entries) }

    /// Effective bypass list: enabled built-ins (locked ones always) + user entries.
    public static func bypassList(disabled: Set<String>, extra: [String]) -> [String] {
        var out = defaultBypass.filter { $0.locked || !disabled.contains($0.id) }.flatMap(\.entries)
        for e in extra where !out.contains(e) { out.append(e) }
        return out
    }

    struct Saved: Codable {
        var service: String
        var web: Entry
        var secure: Entry
        var bypass: [String]
    }
    struct Entry: Codable { var on: Bool; var host: String; var port: String }

    static var stateURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SplitPass", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("saved-proxy.json")
    }

    /// Never call from the main thread of an app: waitUntilExit spins the run loop, so queued main-thread
    /// work can run in the middle of a multi-step enable/disable.
    @discardableResult
    static func ns(_ args: [String]) -> (code: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    public static func services() -> [String] {
        ns(["-listallnetworkservices"]).out.split(separator: "\n").dropFirst()
            .map(String.init).filter { !$0.hasPrefix("*") && !$0.isEmpty }
    }

    static func entry(_ flag: String, _ svc: String) -> Entry {
        var e = Entry(on: false, host: "", port: "0")
        for line in ns([flag, svc]).out.split(separator: "\n") {
            let kv = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { continue }
            switch kv[0] {
            case "Enabled": e.on = kv[1] == "Yes"
            case "Server": e.host = kv[1]
            case "Port": e.port = kv[1]
            default: break
            }
        }
        return e
    }

    /// nil when `entry` is a usable bypass entry, else a short reason in the UI language.
    public static func validateBypassEntry(_ entry: String, existing: [String]) -> String? {
        let e = entry.trimmingCharacters(in: .whitespaces)
        if e.isEmpty { return L10n.t(.errEmpty) }
        if e.count > 253 { return L10n.t(.errTooLong) }
        if e.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { return L10n.t(.errSpaces) }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_*:/[]")
        if e.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return L10n.t(.errChars)
        }
        if existing.contains(where: { $0.caseInsensitiveCompare(e) == .orderedSame }) { return L10n.t(.errDuplicate) }
        if bypass.contains(where: { $0.caseInsensitiveCompare(e) == .orderedSame }) { return L10n.t(.errBuiltin) }
        return nil
    }

    /// Splits user text (lines, commas, spaces) into bypass entries; "#" starts a comment.
    public static func parseBypass(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.components(separatedBy: "#")[0] }
            .flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ", \t")) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public static func enable(port: UInt16, bypass list: [String]) {
        let svcs = services()
        if !FileManager.default.fileExists(atPath: stateURL.path) {   // keep the oldest snapshot after a crash
            let saved = svcs.map { s -> Saved in
                let byp = ns(["-getproxybypassdomains", s]).out.split(separator: "\n").map(String.init)
                    .filter { !$0.hasPrefix("There aren't") }
                return Saved(service: s, web: entry("-getwebproxy", s), secure: entry("-getsecurewebproxy", s), bypass: byp)
            }
            if let data = try? JSONEncoder().encode(saved) { try? data.write(to: stateURL) }
        }
        for s in svcs {
            ns(["-setwebproxy", s, "127.0.0.1", String(port)])
            ns(["-setsecurewebproxy", s, "127.0.0.1", String(port)])
            ns(["-setproxybypassdomains", s] + list)
        }
    }

    /// Restores the snapshot taken by `enable`, then switches off any service still pointing at 127.0.0.1:port
    /// (covers services added after the snapshot and crash leftovers). Without a snapshot it only removes our own proxy,
    /// so other proxy settings are never touched. The snapshot is kept if a restore step fails.
    public static func disable(port: UInt16) {
        var ok = true
        if let data = try? Data(contentsOf: stateURL),
           let saved = try? JSONDecoder().decode([Saved].self, from: data) {
            for s in saved {
                ok = restore(s.web, "-setwebproxy", "-setwebproxystate", s.service) && ok
                ok = restore(s.secure, "-setsecurewebproxy", "-setsecurewebproxystate", s.service) && ok
                ok = ns(["-setproxybypassdomains", s.service] + (s.bypass.isEmpty ? ["Empty"] : s.bypass)).code == 0 && ok
            }
        }
        for s in services() {
            for (get, state) in [("-getwebproxy", "-setwebproxystate"), ("-getsecurewebproxy", "-setsecurewebproxystate")] {
                let e = entry(get, s)
                if e.on && e.host == "127.0.0.1" && e.port == String(port) {
                    ok = ns([state, s, "off"]).code == 0 && ok
                }
            }
        }
        if ok { try? FileManager.default.removeItem(at: stateURL) }
    }

    static func restore(_ e: Entry, _ set: String, _ state: String, _ svc: String) -> Bool {
        var ok = true
        if !e.host.isEmpty { ok = ns([set, svc, e.host, e.port]).code == 0 }
        return ns([state, svc, e.on ? "on" : "off"]).code == 0 && ok
    }

    /// What the system would use for `url` (for checks): e.g. "HTTPS 127.0.0.1:18443" or "None".
    public static func proxies(for url: String) -> String {
        guard let u = URL(string: url),
              let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() else { return "?" }
        let list = CFNetworkCopyProxiesForURL(u as CFURL, settings).takeRetainedValue() as? [[String: Any]] ?? []
        return list.map { p in
            let type = (p[kCFProxyTypeKey as String] as? String ?? "").replacingOccurrences(of: "kCFProxyType", with: "")
            if let h = p[kCFProxyHostNameKey as String] as? String {
                return "\(type) \(h):\(p[kCFProxyPortNumberKey as String] ?? "")"
            }
            return type
        }.joined(separator: ", ")
    }
}
