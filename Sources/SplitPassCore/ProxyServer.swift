import Foundation
import Network

/// Destinations the proxy refuses: this machine and link-local addresses. Browsers send names that are not
/// on the bypass list through the proxy, so without this a page could reach local services via a name that
/// resolves to 127.0.0.1. Checked on the address actually connected to (no DNS-rebinding window).
public enum DestinationPolicy {
    public static func isForbidden(_ ep: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = ep else { return false }
        switch host {
        case .ipv4(let a): return isForbidden(a)
        case .ipv6(let a):
            if let v4 = a.asIPv4 { return isForbidden(v4) }
            return a.isLoopback || a.isLinkLocal || a == .any || a.isMulticast
        default: return false
        }
    }

    static func isForbidden(_ a: IPv4Address) -> Bool {
        let b = [UInt8](a.rawValue)
        return b[0] == 127 || b[0] == 0 || (b[0] == 169 && b[1] == 254) || b[0] >= 224
    }
}

/// Local HTTP proxy (CONNECT + plain HTTP) bound to 127.0.0.1 that fragments the first TLS record / HTTP head.
public final class ProxyServer {
    public let port: UInt16
    let wifiOnly: Bool
    let queue = DispatchQueue(label: "splitpass.listener")
    var listener: NWListener?
    var sessions: [ObjectIdentifier: ProxySession] = [:]
    public var log: (String) -> Void = { _ in }
    /// A tunnel with no data either way for this long is closed (matches the Windows version).
    public var idleTimeout: TimeInterval = 600
    /// After one side has closed, the rest is closed once quiet for this long (a dead peer never sends FIN).
    public var halfCloseGrace: TimeInterval = 30
    /// Test aid: log the live session count whenever it changes.
    public var logSessionCount = false
    /// Called on the main queue: true when listening, false when the listener failed (it retries every second).
    public var onListening: (Bool) -> Void = { _ in }

    /// `wifiOnly`: force upstream connections onto Wi-Fi (test aid: skips other VPN tunnels).
    public init(port: UInt16, wifiOnly: Bool = false) {
        self.port = port
        self.wifiOnly = wifiOnly
    }

    public func start() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let l = try NWListener(using: params)
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self, weak l] st in
            guard let self else { return }
            switch st {
            case .ready:
                DispatchQueue.main.async { self.onListening(true) }
            case .failed(let e):
                self.log("listener failed: \(e); retrying in 1s")
                l?.cancel()
                DispatchQueue.main.async { self.onListening(false) }
                self.queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                    guard let self, self.listener === l else { return }
                    try? self.start()
                }
            default: break
            }
        }
        listener = l
        l.start(queue: queue)
    }

    public func stop() {
        let l = listener
        listener = nil
        l?.cancel()
    }

    func accept(_ c: NWConnection) {
        let s = ProxySession(client: c, wifiOnly: wifiOnly, log: log, idleTimeout: idleTimeout, halfCloseGrace: halfCloseGrace)
        let id = ObjectIdentifier(s)
        sessions[id] = s
        if logSessionCount { log("sessions: \(sessions.count)") }
        s.onClose = { [weak self] in
            self?.queue.async {
                guard let self else { return }
                self.sessions[id] = nil
                if self.logSessionCount { self.log("sessions: \(self.sessions.count)") }
            }
        }
        s.start()
    }
}

final class ProxySession {
    let client: NWConnection
    var upstream: NWConnection?
    let wifiOnly: Bool
    let log: (String) -> Void
    let queue = DispatchQueue(label: "splitpass.session")
    var buf: [UInt8] = []
    var established = false
    var closed = false
    var finished = 0
    var onClose: (() -> Void)?
    let idleTimeout: TimeInterval
    let halfCloseGrace: TimeInterval
    var lastActive = DispatchTime.now()
    static let maxHead = 64 * 1024

    init(client: NWConnection, wifiOnly: Bool, log: @escaping (String) -> Void,
         idleTimeout: TimeInterval, halfCloseGrace: TimeInterval) {
        self.client = client
        self.wifiOnly = wifiOnly
        self.log = log
        self.idleTimeout = idleTimeout
        self.halfCloseGrace = halfCloseGrace
    }

    func start() {
        client.stateUpdateHandler = { [weak self] st in
            switch st {
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        client.start(queue: queue)
        readHead()
        // a client that never finishes its request (or never gets an upstream) is dropped
        queue.asyncAfter(deadline: .now() + 30) { [weak self] in
            if let self, !self.established { self.close() }
        }
        checkIdle(after: idleTimeout)
    }

    /// One timer per session, re-armed for the remaining time, so a busy tunnel costs no extra wakeups.
    func checkIdle(after s: TimeInterval) {
        queue.asyncAfter(deadline: .now() + s) { [weak self] in
            guard let self, !self.closed else { return }
            let limit = self.finished > 0 ? self.halfCloseGrace : self.idleTimeout
            let quiet = Double(DispatchTime.now().uptimeNanoseconds - self.lastActive.uptimeNanoseconds) / 1e9
            if quiet >= limit { self.close() } else { self.checkIdle(after: limit - quiet) }
        }
    }

    // MARK: request head

    func readHead() {
        client.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, done, err in
            if closed { return }
            if let data { buf += data }
            if let end = Self.headEnd(buf) {
                let head = String(decoding: buf[..<end], as: UTF8.self)
                buf = Array(buf[end...])
                handle(head)
            } else if err != nil || done || buf.count > Self.maxHead {
                close()
            } else {
                readHead()
            }
        }
    }

    static func headEnd(_ b: [UInt8]) -> Int? {
        guard b.count >= 4 else { return nil }
        for i in 0...(b.count - 4) where b[i] == 13 && b[i + 1] == 10 && b[i + 2] == 13 && b[i + 3] == 10 {
            return i + 4
        }
        return nil
    }

    func handle(_ head: String) {
        guard let req = ProxyRequest.parse(head) else {
            reply("HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n") { [self] in close() }
            return
        }
        connect(req.host, req.port) { [self] up in
            switch req.kind {
            case .connect:
                reply("HTTP/1.1 200 Connection Established\r\n\r\n") { [self] in
                    pump(from: up, to: client)   // server-speaks-first protocols must not wait for the client
                    firstFlight(up)
                }
            case .http:
                var chunks = [req.forwardHead]
                if let s = req.splitAt, s > 0, s < req.forwardHead.count {
                    chunks = [Array(req.forwardHead[..<s]), Array(req.forwardHead[s...])]
                }
                if !buf.isEmpty { chunks.append(buf); buf = [] }
                send(chunks, to: up) { [self] in
                    pump(from: client, to: up)
                    firstResponse(up, req)
                }
            }
        }
    }

    // MARK: upstream

    /// Keeps our upstream off the system proxy, which is this proxy. preferNoProxies alone is not enough: when the
    /// direct attempt fails, Network.framework falls back to the proxy, so each unreachable host looped through us
    /// endlessly. The proxy is on 127.0.0.1, so forbidding loopback rules the fallback out.
    static func avoidOwnProxy(_ params: NWParameters) {
        params.preferNoProxies = true
        params.prohibitedInterfaceTypes = [.loopback]
    }

    func connect(_ host: String, _ port: UInt16, ready: @escaping (NWConnection) -> Void) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 15
        tcp.enableKeepalive = true   // notice an upstream that vanished (sleep, Wi-Fi change)
        tcp.keepaliveIdle = 60
        tcp.keepaliveInterval = 10
        tcp.keepaliveCount = 3
        let params = NWParameters(tls: nil, tcp: tcp)
        Self.avoidOwnProxy(params)
        if wifiOnly { params.requiredInterfaceType = .wifi }
        guard let p = NWEndpoint.Port(rawValue: port) else { fail("bad port"); return }
        let up = NWConnection(host: NWEndpoint.Host(host), port: p, using: params)
        upstream = up
        up.stateUpdateHandler = { [weak self] st in
            guard let self, !self.closed else { return }
            switch st {
            case .ready:
                if let ep = up.currentPath?.remoteEndpoint, DestinationPolicy.isForbidden(ep) {
                    self.fail("refused local destination \(host):\(port)")
                    return
                }
                if !self.established { self.established = true; ready(up) }
            case .waiting(let e): self.fail("\(host):\(port) waiting: \(e)")
            case .failed(let e): self.fail("\(host):\(port) failed: \(e)")
            case .cancelled: self.close()
            default: break
            }
        }
        up.start(queue: queue)
    }

    /// Collects the client's first TLS record, then sends it split around the SNI.
    func firstFlight(_ up: NWConnection) {
        if let total = TLSFragmenter.handshakeRecordLength(buf) {
            if buf.count >= total || total > 20_000 {
                let chunks = TLSFragmenter.fragment(buf)
                buf = []
                send(chunks, to: up) { [self] in pump(from: client, to: up) }
                return
            }
        } else if !buf.isEmpty && !(buf[0] == 0x16 && buf.count < 5) {
            let chunk = buf
            buf = []
            send([chunk], to: up) { [self] in pump(from: client, to: up) }   // not TLS: pass through
            return
        }
        client.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, done, err in
            if closed { return }
            if let data { buf += data }
            if err != nil || (done && buf.isEmpty) { close(); return }
            if done { send([buf], to: up) { [self] in close() }; return }
            firstFlight(up)
        }
    }

    /// Plain HTTP: reads the response head; a censorship redirect becomes a 307 to the HTTPS URL
    /// (HTTPS gets through because its SNI is fragmented). Anything else is relayed unchanged.
    func firstResponse(_ up: NWConnection, _ req: ProxyRequest, got: [UInt8] = []) {
        up.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, done, err in
            if closed { return }
            var resp = got
            if let data { resp += data }
            let end = Self.headEnd(resp)
            if end == nil && !done && err == nil && resp.count < Self.maxHead {
                firstResponse(up, req, got: resp)
                return
            }
            let head = String(decoding: resp[..<(end ?? resp.count)], as: UTF8.self)
            if ProxyRequest.isBlockRedirect(head) {
                log("http blocked, upgrading: \(req.httpsURL)")
                reply("HTTP/1.1 307 Temporary Redirect\r\nLocation: \(req.httpsURL)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n") { [self] in close() }
                return
            }
            if resp.isEmpty {
                if done { finish(client) } else { close() }
                return
            }
            // we asked the origin for Connection: close, so tell the client too (no reuse for another host)
            var out = resp
            if let end {
                out = Array(ProxyRequest.closeResponseHead(head).utf8) + resp[end...]
            }
            client.send(content: Data(out), completion: .contentProcessed { [self] e in
                if closed { return }
                if e != nil { close(); return }
                if done { finish(client) } else { pump(from: up, to: client) }
            })
        }
    }

    func send(_ chunks: [[UInt8]], to c: NWConnection, then: @escaping () -> Void) {
        guard let head = chunks.first else { then(); return }
        c.send(content: Data(head), completion: .contentProcessed { [self] e in
            if closed { return }
            if e != nil { close(); return }
            if chunks.count == 1 { then(); return }
            // brief gap so the pieces leave as separate TCP segments
            queue.asyncAfter(deadline: .now() + .milliseconds(3)) { [self] in
                send(Array(chunks.dropFirst()), to: c, then: then)
            }
        })
    }

    // MARK: relay

    func pump(from: NWConnection, to: NWConnection) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, done, err in
            if closed { return }
            if let data, !data.isEmpty {
                lastActive = .now()
                to.send(content: data, completion: .contentProcessed { [self] e in
                    if closed { return }
                    if e != nil { close(); return }
                    if done { finish(to) } else { pump(from: from, to: to) }
                })
                return
            }
            if done { finish(to); return }
            if err != nil { close(); return }
            pump(from: from, to: to)
        }
    }

    func finish(_ to: NWConnection) {
        to.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
        finished += 1
        lastActive = .now()
        if finished >= 2 { close() } else { checkIdle(after: halfCloseGrace) }
    }

    func reply(_ s: String, then: @escaping () -> Void) {
        client.send(content: Data(s.utf8), completion: .contentProcessed { [self] e in
            if closed { return }
            if e != nil { close() } else { then() }
        })
    }

    func fail(_ why: String) {
        if closed { return }
        log(why)
        if !established {
            established = true
            reply("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n") { [self] in close() }
        } else {
            close()
        }
    }

    func close() {
        if closed { return }
        closed = true
        client.cancel()
        upstream?.cancel()
        onClose?()
        onClose = nil
    }
}
