import Cocoa

extension Notification.Name {
    static let lbPauseKeyTap = Notification.Name("lbPauseKeyTap")
    static let lbResumeKeyTap = Notification.Name("lbResumeKeyTap")
}

// MARK: - 键帽

final class KeyCapView: NSView {
    let capWidth: CGFloat
    static let height: CGFloat = 20
    private let label: NSTextField

    init(text: String, palette: Palette) {
        let font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let textW = ceil((text as NSString).size(withAttributes: attrs).width)
        self.capWidth = text.count <= 1 ? 22 : max(24, textW + 12)
        self.label = NSTextField(labelWithString: text)
        super.init(frame: NSRect(x: 0, y: 0, width: capWidth, height: Self.height))

        wantsLayer = true
        layer?.backgroundColor = palette.capBg.cgColor
        layer?.borderColor = palette.capBorder.cgColor
        layer?.borderWidth = 0.5
        layer?.cornerRadius = 4.5
        layer?.cornerCurve = .continuous

        label.font = font
        label.textColor = palette.capText
        label.alignment = .center
        label.isEditable = false
        label.isSelectable = false
        label.isBordered = false
        label.isBezeled = false
        label.drawsBackground = false
        label.focusRingType = .none
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let h = label.intrinsicContentSize.height
        label.frame = NSRect(x: 0, y: (bounds.height - h) / 2,
                             width: bounds.width, height: h)
    }
}

/// 键帽之间的小箭头
final class KeyArrowView: NSView {
    static let width: CGFloat = 9
    private let label: NSTextField

    init(palette: Palette) {
        self.label = NSTextField(labelWithString: "›")
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: KeyCapView.height))
        label.font = .systemFont(ofSize: 7.5, weight: .bold)
        label.textColor = palette.arrow
        label.alignment = .center
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let h = label.intrinsicContentSize.height
        label.frame = NSRect(x: 0, y: (bounds.height - h) / 2,
                             width: bounds.width, height: h)
    }
}

// MARK: - 范围标签

/// 生效范围小标签：文字水平垂直都居中，宽度按内容算
final class ScopeBadgeView: NSView {
    static let height: CGFloat = 15
    private let label: NSTextField

    static func width(for text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
        let w = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        return max(26, w + 12)
    }

    init(text: String, palette: Palette, enabled: Bool) {
        self.label = NSTextField(labelWithString: text)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width(for: text),
                                 height: Self.height))
        wantsLayer = true
        layer?.backgroundColor = palette.badgeBg.cgColor
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous

        label.font = .systemFont(ofSize: 8.5, weight: .semibold)
        label.textColor = enabled ? palette.badgeText
            : palette.badgeText.withAlphaComponent(0.45)
        label.alignment = .center
        label.isEditable = false
        label.isSelectable = false
        label.isBordered = false
        label.isBezeled = false
        label.drawsBackground = false
        label.focusRingType = .none
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let h = ceil(label.intrinsicContentSize.height)
        // 文字块整体居中：水平铺满、垂直居中
        label.frame = NSRect(x: 0, y: (bounds.height - h) / 2,
                             width: bounds.width, height: h)
    }
}

// MARK: - 单行动作

final class ActionRowView: NSView {

    let spec: ActionSpec
    let enabled: Bool
    let palette: Palette
    private let onTap: () -> Void
    var onDelete: (() -> Void)?

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private var badgeView: ScopeBadgeView?
    private var badgeWidth: CGFloat = 26
    private var caps: [(view: NSView, width: CGFloat)] = []

    private var trackingAreaRef: NSTrackingArea?
    private var hovering = false
    private var pressed = false
    private var selected = false

    static let rowHeight: CGFloat = 37

    init(spec: ActionSpec, enabled: Bool, palette: Palette, onTap: @escaping () -> Void) {
        self.spec = spec
        self.enabled = enabled
        self.palette = palette
        self.onTap = onTap
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous

        let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular)
        iconView.image = NSImage(systemSymbolName: spec.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        iconView.contentTintColor = enabled ? palette.icon : palette.iconDisabled
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        titleField.stringValue = spec.title
        titleField.font = .systemFont(ofSize: 12.5, weight: .medium)
        titleField.textColor = enabled ? palette.label : palette.labelDisabled
        titleField.lineBreakMode = .byTruncatingTail
        titleField.cell?.usesSingleLineMode = true
        addSubview(titleField)

        // 生效范围标签：系统 / 应用 / 特定应用名 / 自定义
        let badgeText = spec.scope.badge
        let badge = ScopeBadgeView(text: badgeText, palette: palette, enabled: enabled)
        addSubview(badge)
        badgeView = badge
        badgeWidth = ScopeBadgeView.width(for: badgeText)

        for (idx, group) in spec.keys.enumerated() {
            if idx > 0 {
                let arrow = KeyArrowView(palette: palette)
                addSubview(arrow)
                caps.append((arrow, KeyArrowView.width))
            }
            for k in group {
                let cap = KeyCapView(text: k, palette: palette)
                addSubview(cap)
                caps.append((cap, cap.capWidth))
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setSelected(_ value: Bool) {
        selected = value
        refreshBackground()
    }

    /// 危险操作的二次确认态：整行变红并改写文案
    func setConfirming(_ on: Bool) {
        guard enabled else { return }
        if on {
            titleField.stringValue = "再点一次确认清空"
            titleField.textColor = NSColor.systemRed
            iconView.contentTintColor = NSColor.systemRed
        } else {
            titleField.stringValue = spec.title
            titleField.textColor = palette.label
            iconView.contentTintColor = palette.icon
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        iconView.frame = NSRect(x: 9, y: (h - 16) / 2, width: 18, height: 16)

        // 范围标签贴右边框
        let badgeX = bounds.width - 9 - badgeWidth
        badgeView?.frame = NSRect(x: badgeX, y: (h - ScopeBadgeView.height) / 2,
                                  width: badgeWidth, height: ScopeBadgeView.height)

        // 组合键紧挨在标签左边，一起右对齐
        let gap: CGFloat = 2
        var totalW: CGFloat = 0
        for (i, item) in caps.enumerated() {
            totalW += item.width
            if i > 0 { totalW += gap }
        }
        var capX = badgeX - 7 - totalW
        for (i, item) in caps.enumerated() {
            if i > 0 { capX += gap }
            item.view.frame = NSRect(x: capX, y: (h - KeyCapView.height) / 2,
                                     width: item.width, height: KeyCapView.height)
            capX += item.width
        }

        // 标题吃掉剩下的宽度，过长省略
        // 注意：不能用 intrinsicContentSize —— 它会被当前 frame 宽度反噬，越量越窄
        let titleX: CGFloat = 9 + 18 + 10
        let titleRight = badgeX - 7 - totalW - 8
        let font = titleField.font ?? .systemFont(ofSize: 12.5, weight: .medium)
        let textW = ceil((titleField.stringValue as NSString)
            .size(withAttributes: [.font: font]).width)
        // +10 是 NSTextFieldCell 的内边距，少给了就会被省略号吃掉最后几个字
        let titleW = min(textW + 10, max(CGFloat(24), titleRight - titleX))
        titleField.frame = NSRect(x: titleX, y: (h - 17) / 2,
                                  width: titleW, height: 17)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingAreaRef { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds,
                               options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        trackingAreaRef = t
    }

    private func refreshBackground() {
        guard enabled else { return }
        let color: NSColor
        if selected || pressed {
            color = palette.selectedBg
        } else if hovering {
            color = palette.hoverBg
        } else {
            color = .clear
        }
        layer?.backgroundColor = color.cgColor
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        refreshBackground()
        NSCursor.pointingHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        pressed = false
        refreshBackground()
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        guard enabled else { return }
        pressed = true
        refreshBackground()
    }

    override func mouseUp(with event: NSEvent) {
        guard enabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false
        refreshBackground()
        if inside { onTap() }
    }

    private var deleteHandler: (() -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        guard spec.isCustom, let onDelete else { return super.rightMouseDown(with: event) }
        deleteHandler = onDelete
        let menu = NSMenu()
        let item = NSMenuItem(title: "删除「\(spec.title)」", action: #selector(doDelete), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        menu.popUp(positioning: item,
                   at: convert(event.locationInWindow, from: nil), in: self)
    }

    @objc private func doDelete() { deleteHandler?() }
}

// MARK: - 添加动作 / 录制行

final class CaptureRowView: NSView, NSTextFieldDelegate {

    enum Mode { case idle, capturing }

    private let palette: Palette
    private(set) var mode: Mode = .idle
    private let onStart: () -> Void
    private let onCommit: (UInt16, UInt64, String) -> Void
    var onCancelCapture: (() -> Void)?

    private let iconView = NSImageView()
    private let labelField = NSTextField(labelWithString: "")
    private var tracking: NSTrackingArea?

    static let rowHeight: CGFloat = 37

    init(palette: Palette,
         onStart: @escaping () -> Void,
         onCommit: @escaping (UInt16, UInt64, String) -> Void) {
        self.palette = palette
        self.onStart = onStart
        self.onCommit = onCommit
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous

        iconView.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .medium))
        iconView.contentTintColor = palette.addRowText
        addSubview(iconView)

        labelField.stringValue = "添加动作"
        labelField.font = .systemFont(ofSize: 12, weight: .medium)
        labelField.textColor = palette.addRowText
        addSubview(labelField)

        apply(mode: .idle)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func apply(mode: Mode) {
        self.mode = mode

        switch mode {
        case .idle:
            iconView.isHidden = false
            iconView.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .medium))
            iconView.contentTintColor = palette.addRowText
            labelField.isHidden = false
            labelField.stringValue = "添加动作"
            labelField.textColor = palette.addRowText
        case .capturing:
            iconView.isHidden = false
            iconView.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .medium))
            iconView.contentTintColor = palette.recordText
            labelField.isHidden = false
            labelField.stringValue = "按下要绑定的组合键…  Esc 取消"
            labelField.textColor = palette.recordText
        }
        needsLayout = true
    }

    func commit(code: UInt16, flags: UInt64) {
        let name = keyLabel(code: code, flags: flags)
        apply(mode: .idle)
        onCommit(code, flags, name)
    }

    func cancel() {
        apply(mode: .idle)
        onCancelCapture?()
    }

    private func keyLabel(code: UInt16, flags: UInt64) -> String {
        let mods = KeyNames.modifiers(from: CGEventFlags(rawValue: flags)).joined()
        return mods + KeyNames.text(for: code)
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        iconView.frame = NSRect(x: 9, y: (h - 14) / 2, width: 14, height: 14)
        labelField.sizeToFit()
        labelField.frame.origin = NSPoint(x: 9 + 14 + 9,
                                          y: (h - labelField.frame.height) / 2)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds,
                               options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = mode == .idle ? palette.hoverBg.cgColor : NSColor.clear.cgColor
        if mode == .idle { NSCursor.pointingHand.set() }
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
        NSCursor.arrow.set()
    }

    override func mouseUp(with event: NSEvent) {
        dbg("capture row mouseUp, mode=\(mode)")
        guard mode == .idle,
              bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onStart()
    }
}

// MARK: - 权限提示条

final class PermissionBar: NSView {
    private let palette: Palette
    private let onTap: () -> Void
    private var goLabel: NSTextField?

    init(palette: Palette, onTap: @escaping () -> Void) {
        self.palette = palette
        self.onTap = onTap
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.systemOrange
            .withAlphaComponent(palette.isDark ? 0.10 : 0.12).cgColor

        let icon = NSImageView(frame: NSRect(x: 9, y: 9, width: 12, height: 12))
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold))
        icon.contentTintColor = NSColor.systemOrange
        addSubview(icon)

        let label = NSTextField(labelWithString: "未授权：勾选后需重启本应用才生效")
        label.font = .systemFont(ofSize: 10.5, weight: .medium)
        label.textColor = palette.isDark ? NSColor.white.withAlphaComponent(0.72)
            : NSColor.black.withAlphaComponent(0.68)
        label.sizeToFit()
        label.frame.origin = NSPoint(x: 26, y: 7)
        addSubview(label)

        let go = NSTextField(labelWithString: "去设置")
        go.font = .systemFont(ofSize: 10.5, weight: .semibold)
        go.textColor = NSColor.systemOrange
        go.sizeToFit()
        addSubview(go)
        goLabel = go
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        if let go = goLabel {
            go.frame.origin = NSPoint(x: bounds.width - 9 - go.frame.width, y: 7)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onTap() }
    }
    override func mouseEntered(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
}

// MARK: - 面板容器

final class PopoverContent: NSView {

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    static let width: CGFloat = 326
    static let headerH: CGFloat = 40
    static let rowGap: CGFloat = 1
    static let footerH: CGFloat = 38
    static let maxCustom = 12

    private let palette: Palette
    private var rows: [ActionRowView] = []
    private var captureRow: CaptureRowView!
    private var selectedIndex: Int = -1
    private var mode: CaptureRowView.Mode = .idle
    private var confirmingID: String?
    private var breathTimer: Timer?

    private let onTrigger: (ActionSpec) -> Void
    private let onActionsChanged: () -> Void
    private let onClose: () -> Void

    static func height(rowCount: Int, showsPermissionBar: Bool) -> CGFloat {
        let rows = CGFloat(rowCount) * ActionRowView.rowHeight
            + CGFloat(max(0, rowCount - 1)) * rowGap
        return headerH + rows + rowGap + CaptureRowView.rowHeight + 5
            + footerH + (showsPermissionBar ? 37 : 0)
    }

    init(actions: [ActionSpec],
         currentApp: NSRunningApplication?,
         accessibilityOK: Bool,
         palette: Palette,
         onTrigger: @escaping (ActionSpec) -> Void,
         onOpenAX: @escaping () -> Void,
         onQuit: @escaping () -> Void,
         onRestart: @escaping () -> Void,
         onActionsChanged: @escaping () -> Void,
         onClose: @escaping () -> Void) {

        self.palette = palette
        self.onTrigger = onTrigger
        self.onActionsChanged = onActionsChanged
        self.onClose = onClose

        let h = Self.height(rowCount: actions.count, showsPermissionBar: !accessibilityOK)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: h))
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        let fx = NSVisualEffectView(frame: bounds)
        fx.material = .hudWindow
        fx.blendingMode = .withinWindow
        fx.state = .active
        fx.appearance = NSAppearance(named: palette.isDark ? .vibrantDark : .vibrantLight)
        fx.autoresizingMask = [.width, .height]
        addSubview(fx)

        let dim = NSView(frame: bounds)
        dim.wantsLayer = true
        dim.layer?.backgroundColor = palette.overlay.cgColor
        dim.autoresizingMask = [.width, .height]
        addSubview(dim)

        // 标题
        let title = NSTextField(labelWithString: "快捷一点")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = palette.title
        title.sizeToFit()
        title.frame.origin = NSPoint(x: 14, y: 14)
        addSubview(title)

        let count = NSTextField(labelWithString: "\(actions.count) 项")
        count.font = .systemFont(ofSize: 10, weight: .medium)
        count.textColor = palette.countText
        count.sizeToFit()
        count.frame.origin = NSPoint(x: Self.width - 14 - count.frame.width, y: 17)
        addSubview(count)

        // 动作行（执行时会自动切应用，所以始终可点）
        var y = Self.headerH
        for spec in actions {
            let row = ActionRowView(spec: spec, enabled: true, palette: palette) { [weak self] in
                self?.handleTap(spec)
            }
            row.onDelete = spec.isCustom ? { [weak self] in
                CustomActionStore.shared.remove(id: spec.id)
                self?.onActionsChanged()
            } : nil
            row.frame = NSRect(x: 6, y: y, width: Self.width - 12, height: ActionRowView.rowHeight)
            addSubview(row)
            rows.append(row)
            y += ActionRowView.rowHeight + Self.rowGap
        }

        // 添加动作行
        let canAdd = actions.filter { $0.isCustom }.count < Self.maxCustom
        let capRow = CaptureRowView(
            palette: palette,
            onStart: { [weak self] in
                guard let self, canAdd else { return }
                self.mode = .capturing
                self.captureRow.apply(mode: .capturing)
                self.window?.makeFirstResponder(self)
            },
            onCommit: { [weak self] code, flags, _ in
                guard let self else { return }
                self.mode = .idle
                let keys = KeyNames.modifiers(from: CGEventFlags(rawValue: flags)).joined()
                    + KeyNames.text(for: code)
                guard let name = Self.askName(defaultName: keys) else {
                    self.captureRow.cancel()
                    return
                }
                let custom = CustomAction(id: UUID().uuidString, title: name,
                                          keyCode: code, flags: flags)
                CustomActionStore.shared.add(custom)
                self.onActionsChanged()
            }
        )
        capRow.onCancelCapture = { [weak self] in
            guard let self else { return }
            self.mode = .idle
            self.window?.makeFirstResponder(self)
        }
        capRow.frame = NSRect(x: 6, y: y, width: Self.width - 12, height: CaptureRowView.rowHeight)
        capRow.alphaValue = canAdd ? 1.0 : 0.4
        addSubview(capRow)
        captureRow = capRow
        y += CaptureRowView.rowHeight + 5

        // 权限条
        if !accessibilityOK {
            let bar = PermissionBar(palette: palette, onTap: onOpenAX)
            bar.frame = NSRect(x: 6, y: y, width: Self.width - 12, height: 30)
            addSubview(bar)
            y += 37
        }

        // 底部左：当前应用指示（呼吸式明暗）
        let iconSide: CGFloat = 14
        let appBox = NSView(frame: NSRect(x: 14, y: y + 8, width: 170, height: 20))
        appBox.wantsLayer = true
        addSubview(appBox)

        let appIcon = NSImageView(frame: NSRect(x: 0, y: 3, width: iconSide, height: iconSide))
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        if let app = currentApp, let url = app.bundleURL {
            if let img = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage {
                img.size = NSSize(width: iconSide, height: iconSide)
                appIcon.image = img
            }
        }
        appBox.addSubview(appIcon)

        let appName = currentApp?.localizedName ?? "未知应用"
        let status = NSTextField(labelWithString: appName)
        status.font = .systemFont(ofSize: 10.5, weight: .medium)
        // 不再用发灰的 footerText，跟标题同亮度
        status.textColor = palette.label
        status.lineBreakMode = .byTruncatingTail
        status.sizeToFit()
        let maxW = Self.width - 14 - iconSide - 8 - 62
        status.frame = NSRect(x: iconSide + 7, y: 3,
                              width: min(status.frame.width, maxW), height: 14)
        appBox.addSubview(status)

        // 明暗呼吸：1.0 ↔ 0.42，由定时器驱动（在视图入窗口前加 CAAnimation 不会生效）
        startBreathing(appBox)

        // 底部右：重启 + 退出（自绘，保证可点、不发灰、带悬停反馈）
        let quit = FooterButtonView(palette: palette, title: "退出",
                                    symbol: "xmark.circle.fill", onFire: onQuit)
        let qs = quit.intrinsicSize
        quit.frame = NSRect(x: Self.width - 12 - qs.width, y: y + 8,
                            width: qs.width, height: qs.height)
        addSubview(quit)

        let restart = FooterButtonView(palette: palette, title: "重启",
                                       symbol: "arrow.clockwise", onFire: onRestart)
        let rs = restart.intrinsicSize
        restart.frame = NSRect(x: quit.frame.minX - 6 - rs.width, y: y + 8,
                               width: rs.width, height: rs.height)
        addSubview(restart)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { breathTimer?.invalidate() }

    /// 左下角当前应用：明暗往复
    private func startBreathing(_ box: NSView) {
        breathTimer?.invalidate()
        box.alphaValue = 1.0
        var dim = false
        let t = Timer(timeInterval: 1.55, repeats: true) { [weak box] _ in
            guard let box else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 1.55
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                box.animator().alphaValue = dim ? 1.0 : 0.42
            }
            dim.toggle()
        }
        RunLoop.main.add(t, forMode: .common)
        breathTimer = t
    }

    /// 用系统模态框命名（NSPopover/NSPanel 内的输入框收不到键盘，改用 NSAlert）
    static func askName(defaultName: String) -> String? {
        // 弹模态框期间必须暂停全局按键拦截，否则回车会被面板吃掉
        dbg("askName start")
        NotificationCenter.default.post(name: .lbPauseKeyTap, object: nil)
        NSApp.activate(ignoringOtherApps: true)
        defer { NotificationCenter.default.post(name: .lbResumeKeyTap, object: nil) }

        let alert = NSAlert()
        alert.messageText = "给这个快捷键起个名字"
        alert.informativeText = "组合键：\(defaultName)"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = defaultName
        field.font = .systemFont(ofSize: 13)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        let resp = alert.runModal()
        dbg("askName resp=\(resp.rawValue)")
        guard resp == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? defaultName : name
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    // MARK: 键盘

    override func keyDown(with event: NSEvent) {
        if !handle(keyCode: event.keyCode, modifiers: event.modifierFlags,
                   characters: event.characters ?? "") {
            super.keyDown(with: event)
        }
    }

    /// 统一按键入口：窗口 keyDown 与全局事件拦截共用。
    /// 返回 true 表示事件已被消费
    func handle(keyCode: UInt16, modifiers: NSEvent.ModifierFlags,
                characters: String = "") -> Bool {
        switch mode {
        case .capturing:
            return handleCapture(keyCode: keyCode, modifiers: modifiers)
        case .idle:
            switch keyCode {
            case 125: moveSelection(1); return true
            case 126: moveSelection(-1); return true
            case 36, 76: activateSelection(); return true
            case 53: onClose(); return true
            default: return false
            }
        }
    }

    private func handleCapture(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        if keyCode == 53 {
            mode = .idle
            captureRow.cancel()
            return true
        }
        if KeyNames.modifierKeyCodes.contains(keyCode) { return true }

        let flags = modifiers.intersection(.deviceIndependentFlagsMask)
        var cg: CGEventFlags = []
        if flags.contains(.control) { cg.insert(.maskControl) }
        if flags.contains(.option) { cg.insert(.maskAlternate) }
        if flags.contains(.shift) { cg.insert(.maskShift) }
        if flags.contains(.command) { cg.insert(.maskCommand) }

        guard !cg.isEmpty else { return true }

        let keys = KeyNames.modifiers(from: cg).joined() + KeyNames.text(for: keyCode)
        mode = .idle
        captureRow.apply(mode: .idle)
        // 先返回，避免在事件回调里直接跑模态循环
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let name = Self.askName(defaultName: keys) else { return }
            let custom = CustomAction(id: UUID().uuidString, title: name,
                                      keyCode: keyCode, flags: cg.rawValue)
            CustomActionStore.shared.add(custom)
            self.onActionsChanged()
        }
        return true
    }

    /// 清空垃圾桶需要点两次：第一次进入确认态，4 秒内再点才执行
    private func handleTap(_ spec: ActionSpec) {
        guard let row = rows.first(where: { $0.spec.id == spec.id }) else {
            onTrigger(spec)
            return
        }
        guard spec.requiresConfirm else {
            cancelConfirming()
            onTrigger(spec)
            return
        }
        if confirmingID == spec.id {
            cancelConfirming()
            onTrigger(spec)
            return
        }
        cancelConfirming()
        confirmingID = spec.id
        row.setConfirming(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.confirmingID == spec.id else { return }
            self.cancelConfirming()
        }
    }

    /// 调试用：按 id 触发一次点击（含二次确认逻辑）
    func debugTap(_ id: String) {
        guard let spec = rows.first(where: { $0.spec.id == id })?.spec else {
            dbg("debugTap: no row \(id)")
            return
        }
        handleTap(spec)
    }

    private func cancelConfirming() {
        guard let id = confirmingID else { return }
        rows.first(where: { $0.spec.id == id })?.setConfirming(false)
        confirmingID = nil
    }

    private func moveSelection(_ delta: Int) {
        guard !rows.isEmpty else { return }
        var idx = selectedIndex
        for _ in 0..<rows.count {
            idx += delta
            if idx < 0 { idx = rows.count - 1 }
            if idx >= rows.count { idx = 0 }
            if rows[idx].enabled {
                setSelected(idx)
                return
            }
        }
    }

    private func setSelected(_ idx: Int) {
        if selectedIndex >= 0 && selectedIndex < rows.count {
            rows[selectedIndex].setSelected(false)
        }
        selectedIndex = idx
        if idx >= 0 && idx < rows.count {
            rows[idx].setSelected(true)
        }
    }

    private func activateSelection() {
        guard selectedIndex >= 0, selectedIndex < rows.count else { return }
        let row = rows[selectedIndex]
        guard row.enabled else { return }
        onTrigger(row.spec)
    }
}

/// 底部小按钮（退出 / 重启）：自绘，保证可点、不发灰、带悬停反馈
final class FooterButtonView: NSView {

    private let palette: Palette
    private let onFire: () -> Void
    private let iconView = NSImageView()
    private let label: NSTextField
    private var hovering = false
    private var pressed = false
    private var track: NSTrackingArea?

    private(set) var intrinsicSize: NSSize = .zero

    init(palette: Palette, title: String, symbol: String, onFire: @escaping () -> Void) {
        self.palette = palette
        self.onFire = onFire
        self.label = NSTextField(labelWithString: title)
        super.init(frame: .zero)

        let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbol,
                                 accessibilityDescription: title)?
            .withSymbolConfiguration(cfg)
        iconView.contentTintColor = palette.label
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        label.font = .systemFont(ofSize: 10.5, weight: .medium)
        label.textColor = palette.label
        label.sizeToFit()
        addSubview(label)

        let textW = label.frame.width
        intrinsicSize = NSSize(width: ceil(7 + 12 + 4 + textW + 8), height: 22)
        frame = NSRect(origin: .zero, size: intrinsicSize)

        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let h = bounds.height
        iconView.frame = NSRect(x: 7, y: (h - 12) / 2, width: 12, height: 12)
        let th = label.intrinsicContentSize.height
        label.frame = NSRect(x: 7 + 12 + 4, y: (h - th) / 2,
                             width: bounds.width - (7 + 12 + 4) - 6, height: th)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = track { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds,
                               options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        track = t
    }

    private func refresh() {
        let bg: NSColor
        if pressed {
            bg = palette.selectedBg
        } else if hovering {
            bg = palette.hoverBg
        } else {
            bg = .clear
        }
        layer?.backgroundColor = bg.cgColor
        // 悬停时提亮，明确告诉用户这是可点的
        let tint = hovering ? palette.label : palette.label.withAlphaComponent(0.78)
        label.textColor = tint
        iconView.contentTintColor = tint
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        refresh()
        NSCursor.pointingHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        pressed = false
        refresh()
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        pressed = true
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false
        refresh()
        if inside { onFire() }
    }
}
