import Cocoa

// MARK: - 配色

/// 深/浅两套配色，跟随系统外观
struct Palette {
    let isDark: Bool
    let title: NSColor
    let countText: NSColor
    let label: NSColor
    let labelDisabled: NSColor
    let icon: NSColor
    let iconDisabled: NSColor
    let capBg: NSColor
    let capBorder: NSColor
    let capText: NSColor
    let arrow: NSColor
    let hoverBg: NSColor
    let selectedBg: NSColor
    let badgeBg: NSColor
    let badgeText: NSColor
    let overlay: NSColor
    let dotOff: NSColor
    let footerText: NSColor
    let addRowText: NSColor
    let recordText: NSColor

    static func current() -> Palette {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--light") { return .light }
        if args.contains("--dark") { return .dark }
        let match = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        return match == .darkAqua ? .dark : .light
    }

    static let dark = Palette(
        isDark: true,
        title: NSColor.white.withAlphaComponent(0.92),
        countText: NSColor.white.withAlphaComponent(0.32),
        label: NSColor.white.withAlphaComponent(0.95),
        labelDisabled: NSColor.white.withAlphaComponent(0.30),
        icon: NSColor.white.withAlphaComponent(0.82),
        iconDisabled: NSColor.white.withAlphaComponent(0.24),
        capBg: NSColor.white.withAlphaComponent(0.10),
        capBorder: NSColor.white.withAlphaComponent(0.15),
        capText: NSColor.white.withAlphaComponent(0.88),
        arrow: NSColor.white.withAlphaComponent(0.30),
        hoverBg: NSColor.white.withAlphaComponent(0.085),
        selectedBg: NSColor.white.withAlphaComponent(0.14),
        badgeBg: NSColor.white.withAlphaComponent(0.07),
        badgeText: NSColor.white.withAlphaComponent(0.45),
        overlay: NSColor.black.withAlphaComponent(0.46),
        dotOff: NSColor.white.withAlphaComponent(0.18),
        footerText: NSColor.white.withAlphaComponent(0.40),
        addRowText: NSColor.white.withAlphaComponent(0.42),
        recordText: NSColor.systemOrange.withAlphaComponent(0.95)
    )

    static let light = Palette(
        isDark: false,
        title: NSColor.black.withAlphaComponent(0.88),
        countText: NSColor.black.withAlphaComponent(0.38),
        label: NSColor.black.withAlphaComponent(0.90),
        labelDisabled: NSColor.black.withAlphaComponent(0.32),
        icon: NSColor.black.withAlphaComponent(0.78),
        iconDisabled: NSColor.black.withAlphaComponent(0.28),
        capBg: NSColor.black.withAlphaComponent(0.07),
        capBorder: NSColor.black.withAlphaComponent(0.12),
        capText: NSColor.black.withAlphaComponent(0.78),
        arrow: NSColor.black.withAlphaComponent(0.32),
        hoverBg: NSColor.black.withAlphaComponent(0.06),
        selectedBg: NSColor.black.withAlphaComponent(0.11),
        badgeBg: NSColor.black.withAlphaComponent(0.06),
        badgeText: NSColor.black.withAlphaComponent(0.50),
        overlay: NSColor.white.withAlphaComponent(0.62),
        dotOff: NSColor.black.withAlphaComponent(0.18),
        footerText: NSColor.black.withAlphaComponent(0.45),
        addRowText: NSColor.black.withAlphaComponent(0.45),
        recordText: NSColor.systemOrange
    )
}

// MARK: - 自定义动作

struct CustomAction: Codable, Identifiable {
    var id: String
    var title: String
    var keyCode: UInt16
    var flags: UInt64
    var finderOnly: Bool = false

    var displayedKeys: [[String]] {
        var parts = KeyNames.modifiers(from: CGEventFlags(rawValue: flags))
        parts.append(KeyNames.text(for: keyCode))
        return [parts]
    }
}

final class CustomActionStore {
    static let shared = CustomActionStore()
    private let legacyKey = "customActions"

    private(set) var actions: [CustomAction] = []

    private var supportBase: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
    }

    private var fileURL: URL {
        let dir = supportBase.appendingPathComponent("Kuaidian", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("actions.json")
    }

    /// 旧版本（bundle id 为 com.akuan.launcherbar）的存放位置
    private var legacyFileURL: URL {
        supportBase.appendingPathComponent("LauncherBar", isDirectory: true)
            .appendingPathComponent("actions.json")
    }

    private init() { load() }

    private func load() {
        // 1. 新位置
        if let data = try? Data(contentsOf: fileURL),
           let list = try? JSONDecoder().decode([CustomAction].self, from: data) {
            actions = list
            return
        }
        // 2. 旧目录（改名前的 LauncherBar）
        if let data = try? Data(contentsOf: legacyFileURL),
           let list = try? JSONDecoder().decode([CustomAction].self, from: data) {
            actions = list
            persist()
            return
        }
        // 3. 更早的 UserDefaults（旧 bundle id 域）
        let legacyDomain = UserDefaults(suiteName: "com.akuan.launcherbar")
        if let data = legacyDomain?.data(forKey: legacyKey),
           let list = try? JSONDecoder().decode([CustomAction].self, from: data),
           !list.isEmpty {
            actions = list
            persist()
            return
        }
        // 4. 当前域（极少用到）
        if let data = UserDefaults.standard.data(forKey: legacyKey),
           let list = try? JSONDecoder().decode([CustomAction].self, from: data),
           !list.isEmpty {
            actions = list
            persist()
            return
        }
        actions = []
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(actions) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func add(_ action: CustomAction) {
        actions.append(action)
        persist()
    }

    func remove(id: String) {
        actions.removeAll { $0.id == id }
        persist()
    }

    func rename(id: String, to title: String) {
        guard let i = actions.firstIndex(where: { $0.id == id }) else { return }
        actions[i].title = title
        persist()
    }
}

// MARK: - 键名

enum KeyNames {

    static func modifiers(from flags: CGEventFlags) -> [String] {
        var parts: [String] = []
        if flags.contains(.maskControl) { parts.append("⌃") }
        if flags.contains(.maskAlternate) { parts.append("⌥") }
        if flags.contains(.maskShift) { parts.append("⇧") }
        if flags.contains(.maskCommand) { parts.append("⌘") }
        return parts
    }

    static func modifierFlags(from flags: CGEventFlags) -> CGEventFlags {
        var f: CGEventFlags = []
        if flags.contains(.maskControl) { f.insert(.maskControl) }
        if flags.contains(.maskAlternate) { f.insert(.maskAlternate) }
        if flags.contains(.maskShift) { f.insert(.maskShift) }
        if flags.contains(.maskCommand) { f.insert(.maskCommand) }
        return f
    }

    /// 纯修饰键的键码，录制时应忽略
    static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    static func text(for keyCode: UInt16) -> String {
        if let named = special[keyCode] { return named }
        if let ch = ascii[keyCode] { return ch.uppercased() }
        return "Key\(keyCode)"
    }

    private static let ascii: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7",
        28: "8", 29: "0", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J",
        40: "K", 45: "N", 46: "M", 24: "=", 27: "-", 30: "]", 33: "[", 39: "'",
        41: ";", 42: "\\", 43: ",", 44: "/", 47: ".", 50: "`"
    ]

    private static let special: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤",
        115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
    ]
}
