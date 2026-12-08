import Foundation

/// UI text in Korean and English. The language follows the system's preferred languages:
/// the first of them that is Korean or English wins; anything else gets English.
public enum L10n {
    public enum Lang: String, CaseIterable { case ko, en }

    public static var lang: Lang = detect(Locale.preferredLanguages)

    public static func detect(_ preferred: [String]) -> Lang {
        for p in preferred {
            let s = p.lowercased()
            if s.hasPrefix("ko") { return .ko }
            if s.hasPrefix("en") { return .en }
        }
        return .en
    }

    public enum Key: String, CaseIterable {
        case statusOff, statusOn, statusWaiting, turnOff, turnOn, editBypass, editBypassCount, openAtLogin, quit
        case title, subtitle, placeholder, add, hint, myEntries, count, emptyList, delete, builtinSummary
        case groupLocal, groupTailscale, groupLAN, noteLocal, noteTailscale, noteLAN
        case errEmpty, errTooLong, errSpaces, errChars, errDuplicate, errBuiltin
    }

    /// [Korean, English]
    static let table: [Key: [String]] = [
        .statusOff: ["꺼짐", "Off"],
        .statusOn: ["켜짐 — 차단 우회 중", "On — bypassing blocks"],
        .statusWaiting: ["대기 — 포트 %d 여는 중 (시스템 프록시 해제됨)", "Waiting — opening port %d (system proxy off)"],
        .turnOff: ["끄기", "Turn Off"],
        .turnOn: ["켜기", "Turn On"],
        .editBypass: ["제외 목록 편집…", "Edit Exclusions…"],
        .editBypassCount: ["제외 목록 편집… (%d개)", "Edit Exclusions… (%d)"],
        .openAtLogin: ["로그인 시 자동 실행", "Open at Login"],
        .quit: ["종료 (프록시 설정 원복)", "Quit (Restore Proxy Settings)"],
        .title: ["제외 목록", "Exclusions"],
        .subtitle: ["여기 있는 주소는 SplitPass를 거치지 않고 바로 연결됩니다. 바꾸면 바로 적용돼요.",
                    "Addresses listed here connect directly, without SplitPass. Changes apply right away."],
        .placeholder: ["예: *.example.com, bank.example.kr, 10.0.0.0/8", "e.g. *.example.com, intranet.example.org, 10.0.0.0/8"],
        .add: ["추가", "Add"],
        .hint: ["*.example.com 처럼 쓰면 모든 하위 주소가 포함됩니다. 여러 개를 쉼표로 붙여넣어도 됩니다.",
                "*.example.com covers every subdomain. You can paste several entries separated by commas."],
        .myEntries: ["내가 추가한 항목", "Added by You"],
        .count: ["%d개", "%d"],
        .emptyList: ["아직 추가한 항목이 없습니다", "Nothing added yet"],
        .delete: ["삭제", "Delete"],
        .builtinSummary: ["기본 제외 항목 — %d/%d개 사용 중", "Built-in exclusions — %d of %d in use"],
        .groupLocal: ["이 컴퓨터", "This Computer"],
        .groupTailscale: ["Tailscale", "Tailscale"],
        .groupLAN: ["내부망", "Local Network"],
        .noteLocal: ["항상 제외됩니다.", "Always excluded."],
        .noteTailscale: ["Tailscale을 쓰지 않으면 꺼도 됩니다.", "Can be turned off if you don't use Tailscale."],
        .noteLAN: ["공유기·사내망·프린터 같은 주소입니다.", "Router, office network, printers and similar."],
        .errEmpty: ["주소를 입력하세요.", "Enter an address."],
        .errTooLong: ["너무 깁니다.", "Too long."],
        .errSpaces: ["공백 없이 하나씩 입력하세요.", "Enter one address at a time, without spaces."],
        .errChars: ["영문 도메인, IP, *, / 만 쓸 수 있습니다. (한글 도메인은 punycode로)",
                    "Only ASCII domains, IPs, * and / are allowed (use punycode for international domains)."],
        .errDuplicate: ["이미 목록에 있습니다.", "Already in the list."],
        .errBuiltin: ["기본 제외 항목에 있습니다. 아래 체크박스로 켜고 끄세요.",
                      "This is a built-in exclusion. Use the checkboxes below to turn it on or off."],
    ]

    public static func text(_ key: Key, in l: Lang) -> String {
        let row = table[key] ?? []
        let i = l == .ko ? 0 : 1
        return i < row.count ? row[i] : key.rawValue
    }

    public static func t(_ key: Key, _ args: CVarArg...) -> String {
        let s = text(key, in: lang)
        return args.isEmpty ? s : String(format: s, arguments: args)
    }

    /// Display name and note for a built-in bypass group id.
    public static func groupName(_ id: String) -> String {
        switch id {
        case "tailscale": return t(.groupTailscale)
        case "lan": return t(.groupLAN)
        default: return t(.groupLocal)
        }
    }

    public static func groupNote(_ id: String) -> String {
        switch id {
        case "tailscale": return t(.noteTailscale)
        case "lan": return t(.noteLAN)
        default: return t(.noteLocal)
        }
    }
}
