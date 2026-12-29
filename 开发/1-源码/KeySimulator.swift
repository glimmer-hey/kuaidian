import Cocoa
import ApplicationServices

/// 虚拟键码（macOS HID）
enum KeyCode {
    static let f: CGKeyCode = 3
    static let h: CGKeyCode = 4
    static let g: CGKeyCode = 5
    static let v: CGKeyCode = 9
    static let q: CGKeyCode = 12
    static let four: CGKeyCode = 21
    static let period: CGKeyCode = 47
    static let space: CGKeyCode = 49
    static let delete: CGKeyCode = 51
    static let escape: CGKeyCode = 53
}

/// 通过 CGEvent 合成按键，需要「辅助功能」权限
enum KeySimulator {

    static var hasAccessibility: Bool {
        AXIsProcessTrusted()
    }

    /// 首次启动时唤起系统的权限申请提示
    @discardableResult
    static func requestAccessibility() -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    static func openAccessibilitySettings() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let u = URL(string: url) {
            NSWorkspace.shared.open(u)
        }
    }

    /// 单击一组 modifier + key
    static func send(_ key: CGKeyCode, _ flags: CGEventFlags) {
        guard let src = CGEventSource(stateID: .hidSystemState) else {
            dbg("CGEventSource nil")
            return
        }
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: false) else {
            dbg("CGEvent create failed")
            return
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
        down.post(tap: .cghidEventTap)
        usleep(15_000)
        up.post(tap: .cghidEventTap)
        dbg("sent key=\(key) flags=\(flags.rawValue)")
    }

    /// 定向投递给 loginwindow。
    /// ⌥⌘⎋、⌃⌘Q 这类由系统进程处理的快捷键，普通 post(tap:) 合成出来不会生效，
    /// 必须用 postToPid 直接送给 loginwindow，效果才和苹果菜单里点「强制退出」一致。
    @discardableResult
    static func postToLoginWindow(_ key: CGKeyCode, _ flags: CGEventFlags) -> Bool {
        let logins = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.loginwindow")
        guard !logins.isEmpty else {
            dbg("loginwindow not found")
            return false
        }
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: false) else {
            dbg("loginwindow event create failed")
            return false
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
        for app in logins {
            down.postToPid(app.processIdentifier)
            usleep(20_000)
            up.postToPid(app.processIdentifier)
        }
        dbg("posted to loginwindow key=\(key) flags=\(flags.rawValue)")
        return true
    }

    /// 连续按下多组组合键，每组之间插入延迟
    /// - pairs: [(键码, 修饰键)]
    /// - delays: 每一组按下之后等待的秒数，长度应为 pairs.count
    static func sendSequence(_ pairs: [(CGKeyCode, CGEventFlags)], delays: [TimeInterval]) {
        var i = 0
        func step() {
            guard i < pairs.count else { return }
            let (key, flags) = pairs[i]
            send(key, flags)
            let wait = i < delays.count ? delays[i] : 0
            i += 1
            if i < pairs.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + max(wait, 0.05)) { step() }
            }
        }
        step()
    }
}

/// 快捷键生效范围：决定面板里的标注，以及执行前要不要先切到某个应用
enum ActionScope {
    /// 系统级：开关系统行为，与当前在哪个应用无关
    case system
    /// 所有应用：把组合键发给当前应用
    case allApps
    /// 特定应用：只在这个应用里有意义；执行前会先切过去
    case app(String)
    /// 自定义：用户自己录制的组合键，没有固定归属
    case custom

    /// 面板右侧的标签文案
    var badge: String {
        switch self {
        case .system: return "系统"
        case .allApps: return "应用"
        case .app(let name): return name
        case .custom: return "自定义"
        }
    }

    /// 排序权重：系统 → 所有应用 → 特定应用 → 自定义
    var order: Int {
        switch self {
        case .system: return 0
        case .allApps: return 1
        case .app: return 2
        case .custom: return 3
        }
    }

    /// 执行前需要先激活的应用；nil 表示留在当前应用
    var targetBundleID: String? {
        guard case .app(let name) = self else { return nil }
        return AppDirectory.bundleID(for: name)
    }
}

/// 应用名 → bundle id 的映射（用于「先切到该应用再发键」）
enum AppDirectory {
    private static let table: [String: String] = [
        "访达": "com.apple.finder",
        "Finder": "com.apple.finder",
        "备忘录": "com.apple.Notes",
        "文本编辑": "com.apple.TextEdit",
        "终端": "com.apple.Terminal",
        "Safari 浏览器": "com.apple.Safari",
        "Safari": "com.apple.Safari",
        "预览": "com.apple.Preview",
        "邮件": "com.apple.mail",
        "日历": "com.apple.iCal",
        "活动监视器": "com.apple.ActivityMonitor"
    ]

    static func bundleID(for name: String) -> String? {
        if let hit = table[name] { return hit }
        // 系统里真在跑的同名应用兜一层
        return NSWorkspace.shared.runningApplications
            .first { $0.localizedName == name }?
            .bundleIdentifier
    }
}

struct ActionSpec: Identifiable {
    let id: String
    let title: String
    let symbol: String
    /// 每一段是一组同时按下的键；多段之间用箭头连接
    let keys: [[String]]
    var scope: ActionScope = .allApps
    var isCustom: Bool = false
    /// 危险操作：需要点两次确认
    var requiresConfirm: Bool = false
    let run: () -> Void
}
