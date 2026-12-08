import Foundation
import CryptoKit

/// First request a client sends to an HTTP proxy.
public struct ProxyRequest: Equatable {
    public enum Kind: Equatable { case connect, http }
    public let kind: Kind
    public let host: String
    public let port: UInt16
    /// Plain HTTP only: the request head rewritten for the origin server.
    public let forwardHead: [UInt8]
    /// Plain HTTP only: offset inside `forwardHead` to split the send at (middle of the Host value).
    public let splitAt: Int?
    /// Plain HTTP only: origin-form path ("/a?b=1").
    public var path: String = "/"

    /// Same resource over HTTPS (used when plain HTTP is censored).
    public var httpsURL: String {
        let h = host.contains(":") ? "[\(host)]" : host
        return "https://\(h)\(path)"
    }

    /// Response head with Connection: close (keep-alive headers removed).
    public static func closeResponseHead(_ head: String) -> String {
        var lines = head.components(separatedBy: "\r\n")
        while lines.last == "" { lines.removeLast() }
        let dropped: Set<String> = ["connection", "keep-alive", "proxy-connection"]
        let kept = lines.enumerated().filter { i, l in
            i == 0 || !dropped.contains(l.split(separator: ":", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? "")
        }.map(\.1)
        return (kept + ["Connection: close", "", ""]).joined(separator: "\r\n")
    }

    /// SHA-256 (hex) of the host names of known block pages. Stored as hashes so the source does not carry the names.
    public static let blockPageHostHashes: Set<String> = ["f3226a8f5ffe8167f0a65777c67996988ec4d9aa56a4cbaffc774e67f7f47790"]

    /// True when a plain-HTTP response head is a 30x redirect to a known block page.
    public static func isBlockRedirect(_ head: String, blockHosts: Set<String> = blockPageHostHashes) -> Bool {
        let lines = head.components(separatedBy: "\r\n")
        guard let status = lines.first?.lowercased(), status.hasPrefix("http/"), status.contains(" 30") else { return false }
        for line in lines.dropFirst() {
            let kv = line.split(separator: ":", maxSplits: 1)
            guard kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces).lowercased() == "location",
                  let host = URL(string: kv[1].trimmingCharacters(in: .whitespaces))?.host else { continue }
            if blockHosts.contains(sha256Hex(host.lowercased())) { return true }
        }
        return false
    }

    public static func sha256Hex(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func parse(_ head: String) -> ProxyRequest? {
        var lines = head.components(separatedBy: "\r\n")
        while lines.last == "" { lines.removeLast() }
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 3 else { return nil }
        let (method, target, version) = (parts[0], parts[1], parts[2])

        if method.uppercased() == "CONNECT" {
            guard let (h, p) = hostPort(target, defaultPort: 443) else { return nil }
            return ProxyRequest(kind: .connect, host: h, port: p, forwardHead: [], splitAt: nil)
        }
        guard target.lowercased().hasPrefix("http://") else { return nil }
        let rest = target.dropFirst(7)
        let slash = rest.firstIndex(of: "/")
        let authority = String(slash.map { rest[..<$0] } ?? rest)
        let path = slash.map { String(rest[$0...]) } ?? "/"
        guard let (h, p) = hostPort(authority, defaultPort: 80) else { return nil }

        let dropped: Set<String> = ["proxy-connection", "connection", "keep-alive", "proxy-authorization"]
        var out = "\(method) \(path) \(version)\r\n"
        var hasHost = false
        for line in lines.dropFirst() {
            let name = line.split(separator: ":", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            if dropped.contains(name) { continue }
            if name == "host" { hasHost = true }
            out += line + "\r\n"
        }
        if !hasHost { out += "Host: \(authority)\r\n" }
        out += "Connection: close\r\n\r\n"
        let bytes = Array(out.utf8)
        var split: Int?
        if let r = out.range(of: "\r\nHost: ", options: .caseInsensitive) {
            split = out.utf8.distance(from: out.startIndex, to: r.upperBound) + max(1, h.utf8.count / 2)
        }
        var req = ProxyRequest(kind: .http, host: h, port: p, forwardHead: bytes, splitAt: split)
        req.path = path
        return req
    }

    static func hostPort(_ s: String, defaultPort: UInt16) -> (String, UInt16)? {
        if s.hasPrefix("[") {                           // [v6]:port
            guard let close = s.firstIndex(of: "]") else { return nil }
            let host = String(s[s.index(after: s.startIndex)..<close])
            let after = s[s.index(after: close)...]
            if after.isEmpty { return (host, defaultPort) }
            guard after.hasPrefix(":"), let p = UInt16(after.dropFirst()) else { return nil }
            return (host, p)
        }
        let parts = s.split(separator: ":")
        switch parts.count {
        case 1: return parts[0].isEmpty ? nil : (String(parts[0]), defaultPort)
        case 2: guard let p = UInt16(parts[1]), !parts[0].isEmpty else { return nil }; return (String(parts[0]), p)
        default: return nil
        }
    }
}
