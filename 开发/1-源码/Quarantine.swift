import Cocoa

/// 检测并清除自己身上的隔离标记。
/// 未公证的应用被系统打上 com.apple.quarantine 后，每次打开都要过一遍 Gatekeeper，
/// 提示「无法验证开发者」。安装脚本里用 xattr 清过，这里再兜一层，供引导窗口手动触发。
enum Quarantine {

    private static let attr = "com.apple.quarantine"

    static var isSet: Bool {
        has(attr, at: Bundle.main.bundlePath)
    }

    static func has(_ name: String, at path: String) -> Bool {
        getxattr(path, name, nil, 0, 0, 0) > 0
    }

    /// 递归清除整个 bundle 上的隔离标记
    @discardableResult
    static func clear() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        p.arguments = ["-dr", attr, Bundle.main.bundlePath]
        p.standardError = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return !isSet
    }

    /// 跳到「系统设置 › 隐私与安全性」，让用户点「仍要打开」
    static func openSecuritySettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension",
            "x-apple.systempreferences:com.apple.preference.security?Privacy"
        ]
        for c in candidates {
            if let url = URL(string: c), NSWorkspace.shared.open(url) { return }
        }
    }
}
