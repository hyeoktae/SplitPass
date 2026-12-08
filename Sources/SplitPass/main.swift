import AppKit
import SplitPassCore

let proxyPort: UInt16 = 18443
let args = CommandLine.arguments

if args.contains("--restore") {          // recovery: put system proxy settings back
    SystemProxy.disable()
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
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 72, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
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
if args.contains("--headless") {         // proxy only, system settings untouched
    let server = ProxyServer(port: proxyPort, wifiOnly: args.contains("--wifi-only"))
    server.log = { print($0) }
    do { try server.start() } catch { print("start failed: \(error)"); exit(1) }
    print("SplitPass listening on 127.0.0.1:\(proxyPort)")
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    let server = ProxyServer(port: proxyPort)
    var item: NSStatusItem!
    var isOn = false          // user wants it on
    var listening = false
    var sigterm: DispatchSourceSignal?
    /// All networksetup work runs here, one change at a time, off the main run loop.
    let proxyQueue = DispatchQueue(label: "splitpass.sysproxy")
    var applied: Bool?   // touched only on proxyQueue
    var appliedBypass: [String] = []   // touched only on proxyQueue
    var userBypass: [String] {
        get { UserDefaults.standard.stringArray(forKey: "bypass") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "bypass") }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        server.log = { NSLog("SplitPass: %@", $0) }
        server.onListening = { [weak self] up in
            guard let self, up != self.listening else { return }
            self.listening = up
            self.apply()
        }
        do { try server.start() } catch {
            NSLog("SplitPass: proxy start failed: %@", "\(error)")
            proxyQueue.sync { SystemProxy.disable() }
            exit(1)
        }
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { [weak self] in self?.shutdown() }
        src.resume()
        sigterm = src
        setOn(UserDefaults.standard.object(forKey: "on") as? Bool ?? true)
    }

    func applicationWillTerminate(_ note: Notification) {
        proxyQueue.sync { SystemProxy.disable() }
    }

    func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: "on")
        apply()
    }

    /// System proxy points at us only while the user wants it AND the listener is up.
    func apply() {
        let want = isOn && listening
        let extra = userBypass
        refresh()
        proxyQueue.async { [self] in
            guard applied != want || (want && appliedBypass != extra) else { return }
            if want { SystemProxy.enable(port: proxyPort, extraBypass: extra) } else { SystemProxy.disable() }
            appliedBypass = extra
            applied = want
            NSLog("SplitPass: system proxy %@", want ? "on" : "off")
        }
    }

    func refresh() {
        item.button?.image = menuIcon(on: isOn && listening)
        item.button?.title = ""
        let menu = NSMenu()
        let title = !isOn ? "꺼짐" : (listening ? "켜짐 — 차단 우회 중" : "대기 — 포트 \(proxyPort) 여는 중 (시스템 프록시 해제됨)")
        let status = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(withTitle: isOn ? "끄기" : "켜기", action: #selector(toggle), keyEquivalent: "t").target = self
        menu.addItem(.separator())
        let n = userBypass.count
        menu.addItem(withTitle: n == 0 ? "제외 목록 편집…" : "제외 목록 편집… (\(n)개)", action: #selector(editBypass), keyEquivalent: "e").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "종료 (프록시 설정 원복)", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
    }

    @objc func toggle() { setOn(!isOn) }

    /// Sites/addresses that skip SplitPass and connect directly.
    @objc func editBypass() {
        let alert = NSAlert()
        alert.messageText = "제외 목록"
        alert.informativeText = "여기 적은 주소는 SplitPass를 거치지 않고 바로 연결합니다.\n한 줄에 하나씩 (쉼표도 가능). 예: *.example.com, bank.example.kr, 10.0.0.0/8\nTailscale(*.ts.net, 100.64.0.0/10)과 내부망 주소는 이미 기본으로 제외됩니다."
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 380, height: 180)
        scroll.borderType = .bezelBorder
        let text = scroll.documentView as! NSTextView
        text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.string = userBypass.joined(separator: "\n")
        alert.accessoryView = scroll
        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")
        alert.window.initialFirstResponder = text
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        userBypass = SystemProxy.parseBypass(text.string)
        apply()
    }
    @objc func quit() { shutdown() }

    func shutdown() {
        proxyQueue.sync { SystemProxy.disable() }
        exit(0)   // exit 0 = intentional; launchd KeepAlive only restarts on crashes
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
