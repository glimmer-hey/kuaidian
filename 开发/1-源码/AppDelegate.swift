import Cocoa
import ServiceManagement

/// 旧版本用 LaunchAgent 实现开机自启，这些 label 需要在升级时清掉
let kLegacyLoginLabels = ["com.akuan.launcherbar", "com.akuan.kuaidian"]

func dbg(_ s: String) {
    let env = ProcessInfo.processInfo.environment
    guard env["LB_DEBUG"] == "1" || ProcessInfo.processInfo.arguments.contains("--debug") else { return }
    let line = "\(Date().timeIntervalSince1970) \(s)\n"
    guard let d = line.data(using: .utf8) else { return }
    let path = "/tmp/lb-debug.log"
    if let h = FileHandle(forWritingAtPath: path) {
        h.seekToEndOfFile(); h.write(d); h.closeFile()
    } else {
        try? d.write(to: URL(fileURLWithPath: path))
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private var panel: PanelWindow!
    private var content: PopoverContent?
    private var actions: [ActionSpec] = []
    private var previousApp: NSRunningApplication?
    private var outsideMonitor: Any?
    private var appearanceObservation: NSKeyValueObservation?
    private var keyTap: CFMachPort?
    private var keyRunLoopSource: CFRunLoopSource?
    private var onboarding: OnboardingWindow?

    private let clipboardDelay: TimeInterval = 1.0

    // MARK: - 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        terminateIfDuplicate()
        cleanupLegacyAgents()
        handleLoginItemDebugArgs()

        actions = makeActions()
        setupStatusItem()

        panel = PanelWindow()
        _ = CustomActionStore.shared

        NotificationCenter.default.addObserver(
            forName: .lbPauseKeyTap, object: nil, queue: .main
        ) { [weak self] _ in self?.stopKeyTap() }
        NotificationCenter.default.addObserver(
            forName: .lbResumeKeyTap, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.panel.isVisible else { return }
            self.startKeyTap()
        }

        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.panel.isVisible else { return }
                self.reloadPanel()
            }
        }

        let env = ProcessInfo.processInfo.environment
        let args = ProcessInfo.processInfo.arguments
        let noPrompt = env["LB_NO_PROMPT"] == "1" || args.contains("--no-prompt")

        if args.contains("--clear-quarantine") {
            print("quarantined=\(Quarantine.isSet) cleared=\(Quarantine.clear()) stillSet=\(Quarantine.isSet)")
            exit(0)
        }

        if args.contains("--onboarding") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.showOnboarding() }
        } else if !OnboardingWindow.isDone || OnboardingWindow.runningFromDiskImage {
            // 从 dmg 里直接运行、或这个版本还没看过引导，都弹一次
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.showOnboarding() }
        } else if !KeySimulator.hasAccessibility && !noPrompt {
            KeySimulator.requestAccessibility()
        }

        if env["LB_SHOW_PANEL"] == "1" || args.contains("--show-panel") || args.contains("--keep-panel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.togglePanel() }
        }
        if args.contains("--keep-panel") {
            Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
                guard let self, !self.panel.isVisible else { return }
                self.togglePanel()
            }
        }
        if let i = args.firstIndex(of: "--tap"), i + 1 < args.count {
            let target = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                dbg("debugTap \(target)")
                self.content?.debugTap(target)
            }
        }
        if let i = args.firstIndex(of: "--click"), i + 1 < args.count {
            let target = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                if let spec = self.actions.first(where: { $0.id == target }) {
                    dbg("auto click \(target)")
                    self.trigger(spec)
                }
            }
        }
        if args.contains("--test-restart") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                dbg("debug restart")
                self.restartApp()
            }
        }
        if args.contains("--test-guide-primary") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.showOnboarding() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                dbg("debug fire primary")
                self.onboarding?.debugFirePrimary()
            }
        }
        if let i = args.firstIndex(of: "--test"), i + 1 < args.count {
            let target = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                dbg("test trigger \(target), ax=\(KeySimulator.hasAccessibility)")
                self.actions.first(where: { $0.id == target })?.run()
            }
        }
    }

    private func terminateIfDuplicate() {
        guard let bid = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            .filter { $0.processIdentifier != getpid() }
        if !others.isEmpty {
            dbg("duplicate instance, quitting")
            // 从磁盘映像里再开一次时，静默退出会让人以为「什么都没发生」
            if OnboardingWindow.runningFromDiskImage {
                let alert = NSAlert()
                alert.messageText = "「快捷一点」已经在运行"
                alert.informativeText = """
                当前运行的是「应用程序」里的版本。

                想换成磁盘映像里的这一版，请双击「双击安装.command」，
                它会替换旧版本并重新启动。
                """
                alert.addButton(withTitle: "好")
                alert.runModal()
            }
            NSApp.terminate(nil)
        }
    }

    // MARK: - 菜单栏图标

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image = Self.makeMenuBarIcon()
        button.imagePosition = .imageOnly
        button.toolTip = "快捷一点"
        button.target = self
        button.action = #selector(statusButtonClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 17, height: 17)
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            let d: CGFloat = 3.4
            let gap: CGFloat = 2.4
            let total = d * 3 + gap * 2
            let start = (rect.width - total) / 2
            for row in 0..<3 {
                for col in 0..<3 {
                    let x = start + CGFloat(col) * (d + gap)
                    let y = start + CGFloat(row) * (d + gap)
                    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: d, height: d),
                                 xRadius: 1.1, yRadius: 1.1).fill()
                }
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    @objc private func statusButtonClicked() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
            return
        }
        togglePanel()
    }

    // MARK: - 面板

    private func togglePanel() {
        if panel.isVisible { hidePanel() } else { showPanel() }
    }

    private func showPanel() {
        guard statusItem.button != nil else { return }
        captureFrontApp()

        let (size, axOK) = installContent()
        positionPanel(size)

        panel.orderFrontRegardless()
        startOutsideMonitor()
        startKeyTap()
        dbg("show ax=\(axOK) visible=\(panel.isVisible) n=\(actions.count) frame=\(panel.frame) level=\(panel.level.rawValue) screen=\(NSScreen.main?.frame ?? .zero)")
    }

    private func positionPanel(_ size: NSSize) {
        guard let button = statusItem.button, let win = button.window else { return }
        let btnRect = win.convertToScreen(button.convert(button.bounds, to: nil))
        var x = btnRect.midX - size.width / 2
        if let screen = win.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        }
        let y = btnRect.minY - size.height - 5
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height),
                       display: true)
    }

    private func hidePanel() {
        stopOutsideMonitor()
        stopKeyTap()
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        // 卸载视图：连带停掉左下角呼吸定时器、回收整棵视图树，
        // 面板隐藏期间后台不再有任何定时器或动画在跑。
        panel.contentView = nil
        content = nil
        previousApp?.activate()
    }

    private func reloadPanel() {
        guard panel.isVisible else { return }
        let (size, _) = installContent()
        positionPanel(size)
        panel.makeFirstResponder(content)
    }

    /// 生成并装载面板内容，返回面板尺寸与辅助功能是否就绪。
    /// showPanel / reloadPanel 共用，避免两处重复拼装尺寸、换视图。
    @discardableResult
    private func installContent() -> (size: NSSize, axOK: Bool) {
        let axOK = KeySimulator.hasAccessibility
        let content = makeContent()
        self.content = content
        let size = NSSize(width: PopoverContent.width,
                          height: PopoverContent.height(rowCount: actions.count,
                                                        showsPermissionBar: !axOK))
        panel.setContentSize(size)
        panel.contentView = content
        content.frame = NSRect(origin: .zero, size: size)
        return (size, axOK)
    }

    private func rebuildPanel() {
        actions = makeActions()
        reloadPanel()
    }

    private func makeContent() -> PopoverContent {
        return PopoverContent(
            actions: actions,
            currentApp: previousApp,
            accessibilityOK: KeySimulator.hasAccessibility,
            palette: Palette.current(),
            onTrigger: { [weak self] spec in self?.trigger(spec) },
            onOpenAX: { KeySimulator.openAccessibilitySettings() },
            onQuit: { NSApp.terminate(nil) },
            onRestart: { [weak self] in self?.restartApp() },
            onActionsChanged: { [weak self] in self?.rebuildPanel() },
            onClose: { [weak self] in self?.hidePanel() }
        )
    }

    private func startOutsideMonitor() {
        guard outsideMonitor == nil else { return }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            guard let self, self.panel.isVisible else { return }
            let click = NSEvent.mouseLocation
            if self.panel.frame.contains(click) { return }
            if let button = self.statusItem.button, let win = button.window {
                let r = win.convertToScreen(button.convert(button.bounds, to: nil))
                if r.insetBy(dx: -8, dy: -8).contains(click) { return }
            }
            self.hidePanel()
        }
    }

    // MARK: - 全局按键拦截（不激活 app 也能拿到键盘）

    private func startKeyTap() {
        guard keyTap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: keyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            dbg("key tap create failed")
            return
        }
        keyTap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        keyRunLoopSource = src
        CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopKeyTap() {
        if let t = keyTap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = keyRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), s, .commonModes)
        }
        keyTap = nil
        keyRunLoopSource = nil
    }

    func handleGlobalKey(_ event: CGEvent) -> Bool {
        guard panel.isVisible, let content else { return false }
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let mods = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        let chars = NSEvent(cgEvent: event)?.characters ?? ""
        return content.handle(keyCode: code, modifiers: mods, characters: chars)
    }

    func reenableKeyTap() {
        if let t = keyTap { CGEvent.tapEnable(tap: t, enable: true) }
    }

    private func stopOutsideMonitor() {
        if let m = outsideMonitor {
            NSEvent.removeMonitor(m)
            outsideMonitor = nil
        }
    }

    // MARK: - 前台应用

    private func captureFrontApp() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
            return
        }
        // 自己在前台（刚启动就被唤起时常见）：从窗口栈里找最近一个普通应用
        guard previousApp == nil,
              let list = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return }
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular else { continue }
            previousApp = app
            return
        }
    }

    // MARK: - 触发

    /// 先把指定应用带到前台，再执行动作。
    /// 「特定应用」类组合如果不切过去，键会打在当前应用上，等于没按。
    private func bringToFront(bundleID: String, then: @escaping () -> Void) {
        if let app = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID).first {
            if app.isActive {
                then()
                return
            }
            app.activate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: then)
            return
        }
        // 没在运行就拉起来
        guard let url = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: bundleID) else {
            dbg("app not installed: \(bundleID)")
            then()
            return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: then)
        }
    }

    private func trigger(_ spec: ActionSpec) {
        dbg("trigger \(spec.id) scope=\(spec.scope.badge) prev=\(previousApp?.bundleIdentifier ?? "nil")")
        hidePanel()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
            guard let self else { return }

            if let target = spec.scope.targetBundleID {
                self.bringToFront(bundleID: target) {
                    dbg("run \(spec.id) after switching to \(target)")
                    spec.run()
                }
                return
            }

            // 其余情况：回到打开面板前的那个应用，再发键
            var extra: TimeInterval = 0
            if let app = self.previousApp,
               app.bundleIdentifier != Bundle.main.bundleIdentifier,
               !app.isActive {
                app.activate()
                extra = 0.16
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + extra) {
                dbg("run \(spec.id) extra=\(extra)")
                spec.run()
            }
        }
    }

    // MARK: - 动作表

    private func makeActions() -> [ActionSpec] {
        return sortedForDisplay(builtinActions() + customActions())
    }

    /// 内置动作。「范围」决定右侧标签，以及执行前要不要先切到某个应用。
    private func builtinActions() -> [ActionSpec] {
        let cmd = CGEventFlags.maskCommand
        let opt = CGEventFlags.maskAlternate
        let ctrl = CGEventFlags.maskControl
        let shift = CGEventFlags.maskShift

        return [
            ActionSpec(id: "lock", title: "锁定屏幕", symbol: "lock.fill",
                       keys: [["⌃", "⌘", "Q"]], scope: .system) {
                KeySimulator.send(KeyCode.q, [ctrl, cmd])
            },

            ActionSpec(id: "clipboard", title: "粘贴板", symbol: "doc.on.clipboard",
                       keys: [["⌘", "Space"], ["⌘", "4"]], scope: .system) { [weak self] in
                let wait = self?.clipboardDelay ?? 1.0
                KeySimulator.sendSequence(
                    [(KeyCode.space, cmd), (KeyCode.four, cmd)],
                    delays: [wait, 0]
                )
            },

            ActionSpec(id: "paste-plain", title: "无格式粘贴", symbol: "doc.plaintext",
                       keys: [["⌥", "⇧", "⌘", "V"]], scope: .allApps) {
                KeySimulator.send(KeyCode.v, [opt, shift, cmd])
            },

            ActionSpec(id: "force-quit", title: "强制退出", symbol: "xmark.octagon.fill",
                       keys: [["⌥", "⌘", "⎋"]], scope: .allApps) {
                // 普通合成事件唤不出系统窗口，必须定向投递给 loginwindow
                if !KeySimulator.postToLoginWindow(KeyCode.escape, [opt, cmd]) {
                    KeySimulator.send(KeyCode.escape, [opt, cmd])
                }
            },

            ActionSpec(id: "hidden-files", title: "显示隐藏文件", symbol: "eye",
                       keys: [["⌘", "⇧", "."]], scope: .app("访达")) {
                KeySimulator.send(KeyCode.period, [cmd, shift])
            },

            ActionSpec(id: "path", title: "文件路径查找", symbol: "link",
                       keys: [["⌘", "⇧", "G"]], scope: .app("访达")) {
                KeySimulator.send(KeyCode.g, [cmd, shift])
            }
        ]
    }

    /// 用户自己录制的组合键，标签统一为「自定义」。
    private func customActions() -> [ActionSpec] {
        return CustomActionStore.shared.actions.map { c in
            ActionSpec(id: c.id, title: c.title, symbol: "command",
                       keys: c.displayedKeys, scope: .custom, isCustom: true) {
                KeySimulator.send(CGKeyCode(c.keyCode), CGEventFlags(rawValue: c.flags))
            }
        }
    }

    /// 系统 → 应用 → 特定应用 → 自定义；同范围内保持录入先后（稳定排序）。
    private func sortedForDisplay(_ list: [ActionSpec]) -> [ActionSpec] {
        return list.enumerated().sorted { a, b in
            if a.element.scope.order != b.element.scope.order {
                return a.element.scope.order < b.element.scope.order
            }
            return a.offset < b.offset
        }.map { $0.element }
    }

    // MARK: - 右键菜单

    private func showContextMenu() {
        let menu = NSMenu()

        let axTitle = KeySimulator.hasAccessibility
            ? "辅助功能权限：已授权"
            : "辅助功能权限：未授权（点击开启）"
        let axItem = NSMenuItem(title: axTitle, action: #selector(openAXSettings), keyEquivalent: "")
        axItem.target = self
        menu.addItem(axItem)

        menu.addItem(.separator())

        let about = NSMenuItem(title: "关于快捷一点", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let guide = NSMenuItem(title: "使用指引", action: #selector(openGuide), keyEquivalent: "")
        guide.target = self
        menu.addItem(guide)

        // 开机自启：合并为一个选项。已开启时仅在对勾处标记；未开启时点击直达登录项设置
        let loginItem = NSMenuItem(title: "开机自动启动",
                                   action: #selector(toggleLoginItem), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = loginItemEnabled ? .on : .off
        menu.addItem(loginItem)

        guard let button = statusItem.button else { return }
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 0, y: button.bounds.height + 4),
                   in: button)
    }

    /// 删除旧版本用 LaunchAgent 写的开机自启项（这类项不会出现在系统设置里）
    private func cleanupLegacyAgents() {
        let uid = getuid()
        for label in kLegacyLoginLabels {
            let path = (("~/Library/LaunchAgents/\(label).plist") as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let task = Process()
            task.launchPath = "/bin/launchctl"
            task.arguments = ["bootout", "gui/\(uid)/\(label)"]
            task.standardError = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            try? task.run()
            task.waitUntilExit()
            try? FileManager.default.removeItem(atPath: path)
            dbg("legacy agent removed: \(label)")
        }
    }

    @objc private func showAbout() {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        let alert = NSAlert()
        alert.messageText = "快捷一点"
        alert.informativeText = """
        版本 \(v)（build \(b)）

        菜单栏快捷键启动器。点图标唤出面板，按下组合键即可发给当前应用。

        需要 macOS 13 或更高版本，仅支持 Apple 芯片。
        辅助功能权限仅用于模拟按键。
        """
        alert.addButton(withTitle: "好")
        if let icon = NSApp.applicationIconImage { alert.icon = icon }
        alert.runModal()
    }

    private func showOnboarding() {
        if onboarding == nil {
            dbg("creating onboarding")
            onboarding = OnboardingWindow()
        }
        NSApp.activate(ignoringOtherApps: true)
        onboarding?.makeKeyAndOrderFront(nil)
        dbg("onboarding visible=\(onboarding?.isVisible ?? false) frame=\(String(describing: onboarding?.frame))")
    }

    @objc private func openGuide() {
        showOnboarding()
    }

    @objc private func openAXSettings() {
        KeySimulator.openAccessibilitySettings()
    }

    @objc private func restartApp() {
        hidePanel()
        Relaunch.perform()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - 开机自启（走系统登录项，能在「系统设置 › 通用 › 登录项」里看到）

    private var loginItemStatus: SMAppService.Status {
        SMAppService.mainApp.status
    }

    private var loginItemEnabled: Bool {
        loginItemStatus == .enabled
    }

    /// 合并后的开机自启项：已开启时菜单项只显示对勾、不动作；
    /// 未开启（含待允许）时点击引导到「系统设置 › 通用 › 登录项 › 登录时打开」。
    @objc private func toggleLoginItem() {
        if loginItemEnabled { return }
        SMAppService.openSystemSettingsLoginItems()
    }

    /// 调试用：--login-status / --login-on / --login-off
    private func handleLoginItemDebugArgs() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--login-status") || args.contains("--login-on")
                || args.contains("--login-off") else { return }
        let service = SMAppService.mainApp
        if args.contains("--login-on") {
            do { try service.register() } catch { print("register error: \(error)") }
        } else if args.contains("--login-off") {
            do { try service.unregister() } catch { print("unregister error: \(error)") }
        }
        print("status=\(service.status.rawValue) path=\(Bundle.main.bundlePath)")
        exit(0)
    }
}

/// 重启自己。
/// 关键点：不能「先 open 再 terminate」——新实例启动时旧实例还活着，
/// 会被 terminateIfDuplicate 判成重复实例而静默退出，看起来就是「重启没反应」。
/// 所以交给一个脱离的 shell：等旧进程真的退出，再拉起新进程。
enum Relaunch {
    static func perform(extraDelay: TimeInterval = 0.4) {
        let path = Bundle.main.bundlePath
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        i=0
        while kill -0 \(pid) 2>/dev/null && [ $i -lt 60 ]; do sleep 0.1; i=$((i+1)); done
        sleep \(String(format: "%.1f", extraDelay))
        /usr/bin/open -n "\(path)"
        """
        let task = Process()
        task.launchPath = "/bin/sh"
        task.arguments = ["-c", script]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            dbg("relaunch scheduled for \(path)")
        } catch {
            dbg("relaunch failed: \(error)")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.terminate(nil)
        }
    }
}

/// CGEventTap 回调（必须是文件作用域的 C 函数）
private func keyTapCallback(proxy: CGEventTapProxy,
                            type: CGEventType,
                            event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let refcon {
            Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue().reenableKeyTap()
        }
        return Unmanaged.passUnretained(event)
    }
    guard type == .keyDown, let refcon else { return Unmanaged.passUnretained(event) }
    let delegate = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
    return delegate.handleGlobalKey(event) ? nil : Unmanaged.passUnretained(event)
}
