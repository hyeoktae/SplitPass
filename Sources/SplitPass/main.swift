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
if args.contains("--headless") {         // proxy only, system settings untouched
    let server = ProxyServer(port: proxyPort, wifiOnly: args.contains("--wifi-only"))
    server.log = { print($0) }
    do { try server.start() } catch { print("start failed: \(error)"); exit(1) }
    print("SplitPass listening on 127.0.0.1:\(proxyPort)")
    dispatchMain()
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
        refresh()
        proxyQueue.async { [self] in
            guard applied != want else { return }
            if want { SystemProxy.enable(port: proxyPort) } else { SystemProxy.disable() }
            applied = want
            NSLog("SplitPass: system proxy %@", want ? "on" : "off")
        }
    }

    func refresh() {
        let symbol = isOn ? "bolt.shield.fill" : "bolt.shield"
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "SplitPass") {
            img.isTemplate = true
            item.button?.image = img
            item.button?.title = ""
        } else {
            item.button?.title = isOn ? "SP●" : "SP○"
        }
        let menu = NSMenu()
        let title = !isOn ? "꺼짐" : (listening ? "켜짐 — 차단 우회 중" : "대기 — 포트 \(proxyPort) 여는 중 (시스템 프록시 해제됨)")
        let status = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(withTitle: isOn ? "끄기" : "켜기", action: #selector(toggle), keyEquivalent: "t").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "종료 (프록시 설정 원복)", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
    }

    @objc func toggle() { setOn(!isOn) }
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
