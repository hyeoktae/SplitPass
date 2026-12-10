import XCTest
@testable import SplitPassCore
import Network

final class TLSFragmenterTests: XCTestCase {
    /// Minimal valid ClientHello record carrying one extra extension before server_name.
    func clientHello(host: String, trailing: [UInt8] = []) -> [UInt8] {
        let name = Array(host.utf8)
        let sni: [UInt8] = [0x00, 0x00] + be16(name.count + 5) + be16(name.count + 3) + [0x00] + be16(name.count) + name
        let other: [UInt8] = [0x00, 0x17, 0x00, 0x00]              // extended_master_secret
        let exts = other + sni
        var hello: [UInt8] = [0x03, 0x03] + [UInt8](repeating: 7, count: 32)
        hello += [0x20] + [UInt8](repeating: 9, count: 32)          // session id
        hello += be16(4) + [0x13, 0x01, 0x13, 0x02]                 // cipher suites
        hello += [0x01, 0x00]                                       // compression
        hello += be16(exts.count) + exts
        let hs: [UInt8] = [0x01, 0x00] + be16(hello.count) + hello
        return [0x16, 0x03, 0x01] + be16(hs.count) + hs + trailing
    }
    func be16(_ n: Int) -> [UInt8] { [UInt8(n >> 8), UInt8(n & 0xff)] }

    func testFindsSNI() {
        let d = clientHello(host: "blocked.example.com")
        let r = TLSFragmenter.sniRange(d)!
        XCTAssertEqual(String(decoding: d[r], as: UTF8.self), "blocked.example.com")
    }

    func testFragmentSplitsHostAcrossTwoValidRecords() {
        let host = "blocked.example.com"
        let d = clientHello(host: host, trailing: [0xAA, 0xBB])
        let chunks = TLSFragmenter.fragment(d)
        XCTAssertEqual(chunks.count, 2)
        var body: [UInt8] = []
        for c in chunks.prefix(2) {
            XCTAssertEqual(c[0], 0x16)
            let len = Int(c[3]) << 8 | Int(c[4])
            body += c[5..<(5 + len)]
        }
        XCTAssertEqual(body, Array(d[5..<(d.count - 2)]), "record bodies rejoin to the original handshake")
        XCTAssertEqual(Array(chunks[1].suffix(2)), [0xAA, 0xBB], "bytes after the record are kept")
        for c in chunks {
            XCTAssertNil(String(decoding: c, as: UTF8.self).range(of: host), "no chunk holds the whole host")
        }
    }

    func testNonTLSPassesThrough() {
        let d = Array("GET / HTTP/1.1\r\n\r\n".utf8)
        XCTAssertEqual(TLSFragmenter.fragment(d), [d])
        XCTAssertNil(TLSFragmenter.handshakeRecordLength(d))
    }

    func testTruncatedHelloIsNotParsed() {
        let d = clientHello(host: "a.com")
        XCTAssertNil(TLSFragmenter.sniRange(Array(d.prefix(d.count - 3))))
        XCTAssertEqual(TLSFragmenter.fragment(Array(d.prefix(20))).count, 1)
    }
}

final class PolicyTests: XCTestCase {
    func ep(_ s: String) -> NWEndpoint { .hostPort(host: NWEndpoint.Host(s), port: 443) }

    func testForbidden() {
        for s in ["127.0.0.1", "127.9.9.9", "0.0.0.0", "169.254.169.254", "::1", "fe80::1", "::ffff:127.0.0.1", "::"] {
            XCTAssertTrue(DestinationPolicy.isForbidden(ep(s)), s)
        }
        for s in ["192.168.0.1", "10.0.0.1", "100.101.102.103", "1.1.1.1", "2606:4700::1111"] {
            XCTAssertFalse(DestinationPolicy.isForbidden(ep(s)), s)
        }
    }

    func testUpstreamCannotFallBackToOwnProxy() {
        let p = NWParameters.tcp
        ProxySession.avoidOwnProxy(p)
        XCTAssertTrue(p.preferNoProxies)
        XCTAssertEqual(p.prohibitedInterfaceTypes, [.loopback])
    }

    func testCloseResponseHead() {
        let h = ProxyRequest.closeResponseHead("HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: keep-alive\r\nKeep-Alive: timeout=5\r\n\r\n")
        XCTAssertEqual(h, "HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\n")
    }
}

final class BypassParseTests: XCTestCase {
    func testValidate() {
        XCTAssertNil(SystemProxy.validateBypassEntry("*.example.com", existing: []))
        XCTAssertNil(SystemProxy.validateBypassEntry("10.1.0.0/16", existing: []))
        XCTAssertNotNil(SystemProxy.validateBypassEntry("  ", existing: []))
        XCTAssertNotNil(SystemProxy.validateBypassEntry("a b.com", existing: []))
        XCTAssertNotNil(SystemProxy.validateBypassEntry("한글.com", existing: []))
        XCTAssertNotNil(SystemProxy.validateBypassEntry("A.example.com", existing: ["a.example.com"]))
        XCTAssertNotNil(SystemProxy.validateBypassEntry("*.ts.net", existing: []))
    }

    func testBypassList() {
        let all = SystemProxy.bypassList(disabled: [], extra: ["a.example.com"])
        XCTAssertTrue(all.contains("*.ts.net") && all.contains("192.168.0.0/16") && all.last == "a.example.com")
        let noTS = SystemProxy.bypassList(disabled: ["ts-dns", "ts-v4", "ts-v6", "loopback"], extra: [])
        XCTAssertFalse(noTS.contains("*.ts.net") || noTS.contains("100.64.0.0/10"))
        XCTAssertTrue(noTS.contains("127.0.0.1"), "loopback is locked on")
        XCTAssertEqual(SystemProxy.bypassList(disabled: [], extra: ["*.ts.net"]).filter { $0 == "*.ts.net" }.count, 1)
    }

    func testParse() {
        let t = "*.example.com\n# comment\nbank.example.kr, 10.1.0.0/16  # office\n\n  intranet "
        XCTAssertEqual(SystemProxy.parseBypass(t), ["*.example.com", "bank.example.kr", "10.1.0.0/16", "intranet"])
    }
}

final class ProxyRequestTests: XCTestCase {
    func testConnect() {
        let r = ProxyRequest.parse("CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")!
        XCTAssertEqual(r.kind, .connect)
        XCTAssertEqual(r.host, "example.com")
        XCTAssertEqual(r.port, 443)
    }

    func testConnectIPv6() {
        let r = ProxyRequest.parse("CONNECT [2606:4700::1]:8443 HTTP/1.1\r\n\r\n")!
        XCTAssertEqual(r.host, "2606:4700::1")
        XCTAssertEqual(r.port, 8443)
    }

    func testPlainHTTPRewrite() {
        let r = ProxyRequest.parse("GET http://example.com:8080/a?b=1 HTTP/1.1\r\nHost: example.com:8080\r\nProxy-Connection: keep-alive\r\nAccept: */*\r\n\r\n")!
        XCTAssertEqual(r.kind, .http)
        XCTAssertEqual(r.port, 8080)
        let s = String(decoding: r.forwardHead, as: UTF8.self)
        XCTAssertEqual(s, "GET /a?b=1 HTTP/1.1\r\nHost: example.com:8080\r\nAccept: */*\r\nConnection: close\r\n\r\n")
        let split = r.splitAt!
        XCTAssertTrue(String(decoding: r.forwardHead[..<split], as: UTF8.self).hasSuffix("Host: examp"))
    }

    func testHTTPSUpgradeURLAndBlockDetection() {
        let r = ProxyRequest.parse("GET http://blocked.example.com/list?p=2 HTTP/1.1\r\nHost: blocked.example.com\r\n\r\n")!
        XCTAssertEqual(r.httpsURL, "https://blocked.example.com/list?p=2")
        let hosts: Set<String> = [ProxyRequest.sha256Hex("block.example")]
        XCTAssertTrue(ProxyRequest.isBlockRedirect("HTTP/1.0 302 Redirect\r\nLocation: http://block.example/i11.html\r\n\r\n", blockHosts: hosts))
        XCTAssertTrue(ProxyRequest.isBlockRedirect("HTTP/1.1 301 Moved\r\nlocation: http://BLOCK.example:80/\r\n\r\n", blockHosts: hosts))
        XCTAssertFalse(ProxyRequest.isBlockRedirect("HTTP/1.1 302 Found\r\nLocation: https://example.com/\r\n\r\n", blockHosts: hosts))
        XCTAssertFalse(ProxyRequest.isBlockRedirect("HTTP/1.1 302 Found\r\nLocation: http://block.example.com/\r\n\r\n", blockHosts: hosts))
        XCTAssertFalse(ProxyRequest.isBlockRedirect("HTTP/1.1 200 OK\r\nLocation: http://block.example/\r\n\r\n", blockHosts: hosts))
        XCTAssertEqual(ProxyRequest.blockPageHostHashes.count, 1)
        XCTAssertTrue(ProxyRequest.blockPageHostHashes.allSatisfy { $0.count == 64 })
    }

    func testRejectsGarbage() {
        XCTAssertNil(ProxyRequest.parse("hello\r\n\r\n"))
        XCTAssertNil(ProxyRequest.parse("GET /relative HTTP/1.1\r\n\r\n"))
    }
}

final class L10nTests: XCTestCase {
    func testEveryKeyHasBothLanguagesWithMatchingPlaceholders() {
        for k in L10n.Key.allCases {
            let ko = L10n.text(k, in: .ko), en = L10n.text(k, in: .en)
            XCTAssertNotEqual(ko, k.rawValue, "missing ko: \(k)")
            XCTAssertNotEqual(en, k.rawValue, "missing en: \(k)")
            XCTAssertEqual(ko.components(separatedBy: "%d").count, en.components(separatedBy: "%d").count, "\(k)")
            XCTAssertNil(en.range(of: "[가-힣]", options: .regularExpression), "Korean in en: \(k)")
        }
    }

    func testDetect() {
        XCTAssertEqual(L10n.detect(["ko-KR", "en-US"]), .ko)
        XCTAssertEqual(L10n.detect(["en-GB"]), .en)
        XCTAssertEqual(L10n.detect(["ja-JP", "ko-KR"]), .ko)
        XCTAssertEqual(L10n.detect(["fr-FR"]), .en)
        XCTAssertEqual(L10n.detect([]), .en)
    }
}
