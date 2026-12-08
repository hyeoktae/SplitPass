import AppKit
import SwiftUI
import SplitPassCore

/// User exclusion list (UserDefaults "bypass"); every change is saved and applied right away.
final class BypassStore: ObservableObject {
    @Published private(set) var entries: [String]
    @Published private(set) var disabledDefaults: Set<String>
    var onChange: () -> Void = {}

    private let persist: Bool

    init(preview: [String]? = nil) {
        persist = preview == nil
        entries = preview ?? UserDefaults.standard.stringArray(forKey: "bypass") ?? []
        disabledDefaults = preview == nil ? Set(UserDefaults.standard.stringArray(forKey: "disabledDefaults") ?? []) : ["ts-v6"]
    }

    func isOn(_ d: SystemProxy.DefaultBypass) -> Bool { d.locked || !disabledDefaults.contains(d.id) }

    func setDefault(_ d: SystemProxy.DefaultBypass, on: Bool) {
        guard !d.locked else { return }
        if on { disabledDefaults.remove(d.id) } else { disabledDefaults.insert(d.id) }
        save()
    }

    /// Returns an error message, or nil when added.
    func add(_ raw: String) -> String? {
        let e = raw.trimmingCharacters(in: .whitespaces)
        if let err = SystemProxy.validateBypassEntry(e, existing: entries) { return err }
        entries.append(e)
        save()
        return nil
    }

    func remove(_ e: String) {
        entries.removeAll { $0 == e }
        save()
    }

    private func save() {
        if persist {
            UserDefaults.standard.set(entries, forKey: "bypass")
            UserDefaults.standard.set(Array(disabledDefaults).sorted(), forKey: "disabledDefaults")
        }
        onChange()
    }
}

struct BypassView: View {
    @ObservedObject var store: BypassStore
    @State private var input = ""
    @State private var error: String?
    @State private var showDefaults: Bool
    @FocusState private var inputFocused: Bool

    init(store: BypassStore, expandDefaults: Bool = false) {
        self.store = store
        _showDefaults = State(initialValue: expandDefaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("제외 목록").font(.title2.bold())
                Text("여기 있는 주소는 SplitPass를 거치지 않고 바로 연결됩니다. 바꾸면 바로 적용돼요.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            // add
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TextField("예: *.example.com, bank.example.kr, 10.0.0.0/8", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .focused($inputFocused)
                        .onSubmit(add)
                        .onChange(of: input) { _ in error = nil }
                    Button(action: add) { Label("추가", systemImage: "plus") }
                        .keyboardShortcut(.defaultAction)
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(.caption).foregroundStyle(.red)
                } else {
                    Text("*.example.com 처럼 쓰면 모든 하위 주소가 포함됩니다. 여러 개를 쉼표로 붙여넣어도 됩니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            // user list
            VStack(spacing: 0) {
                HStack {
                    Text("내가 추가한 항목").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(store.entries.count)개").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                Divider()
                if store.entries.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "tray").font(.title2).foregroundStyle(.tertiary)
                        Text("아직 추가한 항목이 없습니다").font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(store.entries, id: \.self) { e in
                                EntryRow(text: e) { store.remove(e) }
                                if e != store.entries.last { Divider().padding(.leading, 12) }
                            }
                        }
                    }
                    .frame(minHeight: 120, maxHeight: 300)
                }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))

            // built-in
            DefaultsSection(store: store, expanded: $showDefaults)
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { inputFocused = true }
    }

    private func add() {
        // allow pasting several at once
        let parts = SystemProxy.parseBypass(input)
        guard !parts.isEmpty else { error = "주소를 입력하세요."; return }
        var firstError: String?
        for p in parts {
            if let err = store.add(p), firstError == nil { firstError = parts.count > 1 ? "\(p): \(err)" : err }
        }
        error = firstError
        if firstError == nil { input = "" }
    }
}

struct DefaultsSection: View {
    @ObservedObject var store: BypassStore
    @Binding var expanded: Bool

    private var groups: [(String, [SystemProxy.DefaultBypass])] {
        var order: [String] = []
        var map: [String: [SystemProxy.DefaultBypass]] = [:]
        for d in SystemProxy.defaultBypass {
            if map[d.group] == nil { order.append(d.group) }
            map[d.group, default: []].append(d)
        }
        return order.map { ($0, map[$0]!) }
    }

    private func note(_ group: String) -> String {
        switch group {
        case "Tailscale": return "Tailscale을 쓰지 않으면 꺼도 됩니다."
        case "내부망": return "공유기·사내망·프린터 같은 주소입니다."
        default: return "항상 제외됩니다."
        }
    }

    var body: some View {
        let total = SystemProxy.defaultBypass.count
        let onCount = SystemProxy.defaultBypass.filter(store.isOn).count
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(groups, id: \.0) { group, items in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(group).font(.subheadline.weight(.semibold))
                            Text(note(group)).font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(items) { d in
                            Toggle(isOn: Binding(get: { store.isOn(d) }, set: { store.setDefault(d, on: $0) })) {
                                HStack(spacing: 6) {
                                    Text(d.label).font(.system(.callout, design: .monospaced))
                                    if d.locked { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.tertiary) }
                                }
                            }
                            .toggleStyle(.checkbox)
                            .disabled(d.locked)
                        }
                    }
                }
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("기본 제외 항목 — \(onCount)/\(total)개 사용 중").font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct EntryRow: View {
    let text: String
    let onDelete: () -> Void
    @State private var hover = false

    var body: some View {
        HStack {
            Image(systemName: "globe").foregroundStyle(.secondary).font(.callout)
            Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(hover ? Color.red : Color.secondary)
                    .font(.title3)
            }
            .buttonStyle(.borderless)
            .help("삭제")
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(hover ? Color.primary.opacity(0.05) : .clear)
        .onHover { hover = $0 }
    }
}

final class BypassWindowController {
    let store: BypassStore
    init(store: BypassStore = BypassStore()) { self.store = store }
    private var window: NSWindow?

    func show(expandDefaults: Bool = false, activate: Bool = true) {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "SplitPass"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: BypassView(store: store, expandDefaults: expandDefaults))
            w.center()
            window = w
        }
        guard activate else { window?.orderFrontRegardless(); return }   // preview: never take keyboard focus
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Dev aid: show the real window, screenshot it, quit.
    func preview(to path: String, dark: Bool) {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        show(expandDefaults: true, activate: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            if let frame = window?.contentView?.superview,   // theme frame: includes title bar + background
               let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }
}
