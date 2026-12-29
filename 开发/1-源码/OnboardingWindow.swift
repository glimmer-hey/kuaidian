import Cocoa

/// 首次运行引导：装到应用程序、允许运行、开启辅助功能、重启
final class OnboardingWindow: NSWindow {

    private let palette = Palette.current()
    private var refreshTimer: Timer?
    private var stepDots: [NSView] = []
    private var stepButtons: [NSButton] = []
    private var primaryButton: NSButton!
    private var moveButton: NSButton!

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// 每个版本各记一次，升级后能看到这版的变化说明
    private static var doneMarkKey: String { "onboardingDone_\(appVersion)" }

    static var isDone: Bool {
        UserDefaults.standard.bool(forKey: doneMarkKey)
    }

    static func markDone() {
        UserDefaults.standard.set(true, forKey: doneMarkKey)
    }

    /// 从磁盘映像里运行：这种位置重启后就没了，必须引导用户移动
    ///
    /// 不能只看 "/Volumes/" 前缀 —— 外置硬盘上的工程目录也挂在那里，
    /// 会变成每次启动都弹引导。真正的 dmg 挂载卷是只读的，用它来区分。
    static var runningFromDiskImage: Bool {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix("/Volumes/") else { return false }
        if let ro = try? Bundle.main.bundleURL
            .resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly {
            return ro
        }
        return false
    }

    private var installedInApplications: Bool {
        Bundle.main.bundlePath.hasPrefix("/Applications/")
    }

    init() {
        let size = NSSize(width: 424, height: 582)
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.titled, .closable],
                   backing: .buffered, defer: false)
        title = "快捷一点"
        isReleasedWhenClosed = false
        level = .floating
        backgroundColor = palette.isDark
            ? NSColor(calibratedWhite: 0.11, alpha: 1)
            : NSColor(calibratedWhite: 0.97, alpha: 1)
        titlebarAppearsTransparent = false
        center()

        buildContent(size)
        updateStates()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.updateStates()
        }
    }

    deinit { refreshTimer?.invalidate() }

    override func close() {
        OnboardingWindow.markDone()
        refreshTimer?.invalidate()
        super.close()
    }

    // MARK: - 界面

    private func buildContent(_ size: NSSize) {
        let root = FlippedView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true

        // 图标
        let icon = NSImageView(frame: NSRect(x: 26, y: 22, width: 56, height: 56))
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        root.addSubview(icon)

        let title = NSTextField(labelWithString: "快捷一点")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = palette.title
        title.sizeToFit()
        title.frame.origin = NSPoint(x: 26 + 56 + 16, y: 28)
        root.addSubview(title)

        let sub = NSTextField(labelWithString: "完成下面四步，就能在菜单栏使用")
        sub.font = .systemFont(ofSize: 11.5)
        sub.textColor = palette.footerText
        sub.sizeToFit()
        sub.frame.origin = NSPoint(x: 26 + 56 + 16, y: 54)
        root.addSubview(sub)

        // 四个步骤
        let steps: [(String, String, String)] = [
            ("文件夹", "放进「应用程序」",
             "拖进应用程序文件夹，开机自启和后续更新才不会失效。"),
            ("盾牌", "通过系统放行",
             "双击被拦时：系统设置 › 隐私与安全性 › 点「仍要打开」。也可用右侧按钮直接清除隔离标记。"),
            ("手指", "开启辅助功能",
             "系统设置 → 隐私与安全性 → 辅助功能，勾选「快捷一点」。"),
            ("重启", "重新启动",
             "授权和清除隔离后要重启一次，设置才会生效。")
        ]

        var y: CGFloat = 108
        for (idx, s) in steps.enumerated() {
            let row = FlippedView(frame: NSRect(x: 0, y: y, width: size.width, height: 96))

            let dot = FlippedView(frame: NSRect(x: 26, y: 4, width: 22, height: 22))
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 11
            dot.layer?.backgroundColor = palette.dotOff.cgColor
            let num = NSTextField(labelWithString: "\(idx + 1)")
            num.font = .systemFont(ofSize: 11, weight: .semibold)
            num.alignment = .center
            num.textColor = palette.isDark ? .white : .black
            num.frame = NSRect(x: 0, y: 4, width: 22, height: 14)
            dot.addSubview(num)
            row.addSubview(dot)
            stepDots.append(dot)

            let head = NSTextField(labelWithString: s.1)
            head.font = .systemFont(ofSize: 13, weight: .medium)
            head.textColor = palette.label
            head.sizeToFit()
            head.frame.origin = NSPoint(x: 60, y: 4)
            row.addSubview(head)

            let desc = NSTextField(wrappingLabelWithString: s.2)
            desc.font = .systemFont(ofSize: 11.5)
            desc.textColor = palette.footerText
            desc.maximumNumberOfLines = 2
            desc.frame = NSRect(x: 60, y: 26, width: size.width - 60 - 26, height: 30)
            row.addSubview(desc)

            let btn = NSButton(title: "处理", target: self, action: #selector(stepAction(_:)))
            btn.tag = idx
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            btn.font = .systemFont(ofSize: 11, weight: .medium)
            btn.sizeToFit()
            row.addSubview(btn)
            stepButtons.append(btn)

            root.addSubview(row)
            y += 96
        }

        // 底部按钮
        let primary = NSButton(title: "重新启动", target: self, action: #selector(restart))
        primary.bezelStyle = .rounded
        primary.keyEquivalent = "\r"
        primary.controlSize = .large
        primary.font = .systemFont(ofSize: 13, weight: .medium)
        primary.sizeToFit()
        primary.frame = NSRect(x: size.width - 26 - primary.frame.width, y: size.height - 52,
                               width: primary.frame.width, height: 32)
        root.addSubview(primary)
        primaryButton = primary

        let req = NSTextField(labelWithString: "需要 macOS 13 或更高版本 · 仅支持 Apple 芯片 · 未公证版本首次需手动放行")
        req.font = .systemFont(ofSize: 10)
        req.textColor = palette.dotOff
        req.sizeToFit()
        req.frame.origin = NSPoint(x: 26, y: size.height - 78)
        root.addSubview(req)

        let later = NSButton(title: "稍后", target: self, action: #selector(closeAndMark))
        later.bezelStyle = .inline
        later.controlSize = .regular
        later.font = .systemFont(ofSize: 12)
        later.sizeToFit()
        later.frame.origin = NSPoint(x: 26, y: size.height - 40)
        root.addSubview(later)

        contentView = root
    }

    // MARK: - 状态刷新

    private func updateStates() {
        let axOK = KeySimulator.hasAccessibility
        let installed = installedInApplications
        let passed = !Quarantine.isSet

        setStep(0, done: installed, button: installed ? "已就位" : "移到应用程序", enabled: !installed)
        setStep(1, done: passed, button: passed ? "已放行" : "清除隔离", enabled: !passed)
        setStep(2, done: axOK, button: axOK ? "已授权" : "打开设置", enabled: !axOK)
        setStep(3, done: installed && passed && axOK, button: "重启", enabled: installed && passed && axOK)

        let allDone = installed && passed && axOK
        primaryButton.title = allDone ? "完成" : "重新启动后生效"
        // 全部就绪时它只是关窗口；没就绪时才是「重启」。
        // 之前固定绑到 restart，从菜单打开「使用指引」点完成会把整个应用退掉。
        primaryButton.action = allDone ? #selector(closeAndMark) : #selector(restart)
        primaryButton.sizeToFit()
        let pw = primaryButton.frame.width + 12
        let fullW = contentView?.bounds.width ?? 424
        let fullH = contentView?.bounds.height ?? 582
        primaryButton.frame = NSRect(x: fullW - 26 - pw, y: fullH - 52, width: pw, height: 32)
    }

    private func setStep(_ idx: Int, done: Bool, button: String, enabled: Bool) {
        guard idx < stepDots.count else { return }
        let dot = stepDots[idx]
        dot.layer?.backgroundColor = done
            ? NSColor.systemGreen.withAlphaComponent(0.85).cgColor
            : palette.dotOff.cgColor
        let btn = stepButtons[idx]
        btn.title = button
        btn.isEnabled = enabled
        btn.sizeToFit()
        let w = max(btn.frame.width, 68)
        let rowWidth = contentView?.bounds.width ?? 424
        btn.frame = NSRect(x: rowWidth - 26 - w, y: 0, width: w, height: 24)
    }

    // MARK: - 动作

    @objc private func stepAction(_ sender: NSButton) {
        switch sender.tag {
        case 0: moveToApplications()
        case 1: clearQuarantine()
        case 2: KeySimulator.openAccessibilitySettings()
        case 3: restart()
        default: break
        }
    }

    /// 清除 Gatekeeper 打的隔离标记
    private func clearQuarantine() {
        let ok = Quarantine.clear()
        let alert = NSAlert()
        if ok {
            alert.messageText = "隔离标记已清除"
            alert.informativeText = "以后打开不会被拦。接着开启辅助功能，然后重启一次即可。"
            alert.addButton(withTitle: "好")
        } else {
            alert.messageText = "没能自动清除"
            alert.informativeText = """
            可以手动放行：系统设置 › 隐私与安全性 › 仍要打开。

            或者双击 dmg 里的「双击安装.command」，它会把应用装进「应用程序」并顺带清掉隔离标记。
            """
            alert.addButton(withTitle: "打开系统设置")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertFirstButtonReturn {
                Quarantine.openSecuritySettings()
            }
        }
        if ok { alert.runModal() }
        updateStates()
    }

    private func moveToApplications() {
        let src = Bundle.main.bundlePath
        let dst = "/Applications/快捷一点.app"

        if FileManager.default.fileExists(atPath: dst) {
            let alert = NSAlert()
            alert.messageText = "「应用程序」里已经有「快捷一点」"
            alert.informativeText = "要替换成当前这个版本吗？旧版本会被移到废纸篓。"
            alert.addButton(withTitle: "替换")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            // 正在运行的旧副本先退出，否则删除会失败
            let bid = Bundle.main.bundleIdentifier ?? "com.akuan.kjyd"
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            where app.bundleURL?.path == dst {
                app.terminate()
            }
            NSWorkspace.shared.recycle([URL(fileURLWithPath: dst)]) { _, _ in }
            // 等 Finder 把它挪走
            var tries = 0
            while FileManager.default.fileExists(atPath: dst) && tries < 20 {
                usleep(100_000)
                tries += 1
            }
        }

        do {
            try FileManager.default.copyItem(atPath: src, toPath: dst)
            // 清掉隔离标记，避免复制过去后仍被 Gatekeeper 拦
            let xattr = Process()
            xattr.launchPath = "/usr/bin/xattr"
            xattr.arguments = ["-dr", "com.apple.quarantine", dst]
            try? xattr.run()
            xattr.waitUntilExit()
            NSWorkspace.shared.open(URL(fileURLWithPath: dst))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                NSApp.terminate(nil)
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "自动移动失败"
            alert.informativeText = "\(error.localizedDescription)\n请手动把「快捷一点」拖进应用程序文件夹。"
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }

    @objc private func restart() {
        OnboardingWindow.markDone()
        Relaunch.perform()
    }

    /// 调试用：等价于用户点底部主按钮
    func debugFirePrimary() {
        primaryButton.performClick(nil)
    }

    @objc private func closeAndMark() {
        OnboardingWindow.markDone()
        close()
    }
}

/// 顶部为原点的容器
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
