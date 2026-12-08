import AppKit
import SplitPassCore

let proxyPort: UInt16 = 18443
let args = CommandLine.arguments

if args.contains("--restore") {          // recovery: put system proxy settings back
    SystemProxy.disable(port: proxyPort)
    print("restored")
    exit(0)
}
if let i = args.firstIndex(of: "--check"), i + 1 < args.count {
    print(SystemProxy.proxies(for: args[i + 1]))
    exit(0)
}
if let i = args.firstIndex(of: "--render-menu-icon"), i + 1 < args.count {   // dev aid: write the menu bar glyphs as PNG
    for on in [true, false] {
        let img = menuIcon(on: on)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 72, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
        rep.size = img.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill(); NSRect(origin: .zero, size: img.size).fill()
        img.draw(in: NSRect(origin: .zero, size: img.size))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1] + "/menu-\(on ? "on" : "off").png"))
    }
    exit(0)
}
if let i = args.firstIndex(of: "--preview-bypass-ui"), i + 1 < args.count {   // dev aid: screenshot the window
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let sample = args.contains("--empty") ? [] : ["*.example.com", "bank.example.kr", "10.1.0.0/16", "intranet.local"]
    let c = BypassWindowController(store: BypassStore(preview: sample))
    c.preview(to: args[i + 1], dark: args.contains("--dark"))
    app.run()
}
if args.contains("--headless") {         // proxy only, system settings untouched
    setvbuf(stdout, nil, _IOLBF, 0)   // line-buffered log even when piped
    var port = proxyPort
    if let i = args.firstIndex(of: "--port"), i + 1 < args.count, let p = UInt16(args[i + 1]) { port = p }
    let server = ProxyServer(port: port, wifiOnly: args.contains("--wifi-only"))
    if args.contains("--short-timeouts") { server.idleTimeout = 20; server.halfCloseGrace = 3; server.logSessionCount = true }   // test aid
    server.log = { print($0) }
    do { try server.start() } catch { print("start failed: \(error)"); exit(1) }
    print("SplitPass listening on 127.0.0.1:\(port)")
    dispatchMain()
}

/// Menu bar glyph matching the app icon: a shield split in two, with an arrow passing through when on.
func menuIcon(on: Bool) -> NSImage {
    let img = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
        let shield = NSBezierPath()
        shield.move(to: NSPoint(x: 10, y: 17))
        shield.curve(to: NSPoint(x: 3.5, y: 14.6), controlPoint1: NSPoint(x: 7.6, y: 15.9), controlPoint2: NSPoint(x: 5.6, y: 14.9))
        shield.line(to: NSPoint(x: 3.5, y: 9.2))
        shield.curve(to: NSPoint(x: 10, y: 1), controlPoint1: NSPoint(x: 3.5, y: 5.2), controlPoint2: NSPoint(x: 6.4, y: 2.6))
        shield.curve(to: NSPoint(x: 16.5, y: 9.2), controlPoint1: NSPoint(x: 13.6, y: 2.6), controlPoint2: NSPoint(x: 16.5, y: 5.2))
        shield.line(to: NSPoint(x: 16.5, y: 14.6))
        shield.curve(to: NSPoint(x: 10, y: 17), controlPoint1: NSPoint(x: 14.4, y: 14.9), controlPoint2: NSPoint(x: 12.4, y: 15.9))
        shield.close()
        NSColor.black.set()
        for half in [NSRect(x: 0, y: 0, width: 9.25, height: 18), NSRect(x: 10.75, y: 0, width: 9.25, height: 18)] {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: half).addClip()
            if on { shield.fill() } else { shield.lineWidth = 1.3; shield.stroke() }
            NSGraphicsContext.restoreGraphicsState()
        }
        if on {
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: 0.5, y: 9)); arrow.line(to: NSPoint(x: 18.6, y: 9))
            arrow.move(to: NSPoint(x: 15.6, y: 11.8)); arrow.line(to: NSPoint(x: 18.8, y: 9)); arrow.line(to: NSPoint(x: 15.6, y: 6.2))
            arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
            NSGraphicsContext.current?.compositingOperation = .clear   // cut a gap around the arrow
            arrow.lineWidth = 3.6; arrow.stroke()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            arrow.lineWidth = 1.5; arrow.stroke()
        }
        return true
    }
    img.isTemplate = true
    return img
}

/// Per-user LaunchAgent pointing at this app copy: starts at login, relaunches after a crash (not after Quit).
enum LoginItem {
    static let label = "io.github.hyeoktae.splitpass"
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static var isOn: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func set(_ on: Bool) {
        guard on else { try? FileManager.default.removeItem(at: plistURL); return }
        guard let exe = Bundle.main.executablePath else { return }
        let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SplitPass.log").path
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "LimitLoadToSessionType": "Aqua",
            "StandardErrorPath": log,
        ]
        try? FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: plistURL)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let server = ProxyServer(port: proxyPort)
    var item: NSStatusItem?
    var isOn = false          // user wants it on
    var listening = false
    var sigterm: DispatchSourceSignal?
    lazy var bypassWindow: BypassWindowController = {
        let c = BypassWindowController()
        c.store.onChange = { [weak self] in self?.apply() }
        return c
    }()
    /// All networksetup work runs here, one change at a time, off the main run loop.
    let proxyQueue = DispatchQueue(label: "splitpass.sysproxy")
    var applied: Bool?   // touched only on proxyQueue
    var appliedBypass: [String] = []   // touched only on proxyQueue
    var userBypass: [String] {
        get { UserDefaults.standard.stringArray(forKey: "bypass") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "bypass") }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        // One instance only: a second copy would fight over the port and the system proxy.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) {
            exit(0)
        }
        if !UserDefaults.standard.bool(forKey: "didFirstRun") {
            // A crash leaves the system proxy pointing at a dead port; starting at login (KeepAlive) repairs that.
            UserDefaults.standard.set(true, forKey: "didFirstRun")
            LoginItem.set(true)
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        server.log = { NSLog("SplitPass: %@", $0) }
        server.onListening = { [weak self] up in
            guard let self, up != self.listening else { return }
            self.listening = up
            self.apply()
        }
        do { try server.start() } catch {
            NSLog("SplitPass: proxy start failed: %@", "\(error)")
            disableProxyAndWait()
            exit(1)
        }
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { [weak self] in self?.shutdown() }
        src.resume()
        sigterm = src
        setOn(UserDefaults.standard.object(forKey: "on") as? Bool ?? true)
    }

    /// Blocks until the system proxy is restored. A DispatchWorkItem (escaping) keeps the compiler's
    /// non-escaping-closure check, which embeds the source file path, out of the binary.
    func disableProxyAndWait() {
        proxyQueue.sync(execute: DispatchWorkItem { SystemProxy.disable(port: proxyPort) })
    }

    func applicationWillTerminate(_ note: Notification) {
        disableProxyAndWait()
    }

    func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: "on")
        apply()
    }

    /// System proxy points at us only while the user wants it AND the listener is up.
    func apply() {
        let want = isOn && listening
        let extra = SystemProxy.bypassList(
            disabled: Set(UserDefaults.standard.stringArray(forKey: "disabledDefaults") ?? []), extra: userBypass)
        refresh()
        proxyQueue.async { [self] in
            guard applied != want || (want && appliedBypass != extra) else { return }
            if want { SystemProxy.enable(port: proxyPort, bypass: extra) } else { SystemProxy.disable(port: proxyPort) }
            appliedBypass = extra
            applied = want
            NSLog("SplitPass: system proxy %@", want ? "on" : "off")
        }
    }

    func refresh() {
        item?.button?.image = menuIcon(on: isOn && listening)
        item?.button?.title = ""
        let menu = NSMenu()
        let title = !isOn ? L10n.t(.statusOff) : (listening ? L10n.t(.statusOn) : L10n.t(.statusWaiting, Int(proxyPort)))
        let status = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(withTitle: isOn ? L10n.t(.turnOff) : L10n.t(.turnOn), action: #selector(toggle), keyEquivalent: "t").target = self
        menu.addItem(.separator())
        let n = userBypass.count
        menu.addItem(withTitle: n == 0 ? L10n.t(.editBypass) : L10n.t(.editBypassCount, n), action: #selector(editBypass), keyEquivalent: "e").target = self
        let login = NSMenuItem(title: L10n.t(.openAtLogin), action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isOn ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.t(.quit), action: #selector(quit), keyEquivalent: "q").target = self
        item?.menu = menu
    }

    @objc func toggle() { setOn(!isOn) }
    @objc func toggleLogin() { LoginItem.set(!LoginItem.isOn); refresh() }

    /// Sites/addresses that skip SplitPass and connect directly.
    @objc func editBypass() { bypassWindow.show() }
    @objc func quit() { shutdown() }

    func shutdown() {
        disableProxyAndWait()
        exit(0)   // exit 0 = intentional; launchd KeepAlive only restarts on crashes
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
