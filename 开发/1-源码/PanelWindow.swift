import Cocoa

/// 自绘面板：替代 NSPopover。
/// NSPopover 在本项目里反复出现「首次可见、再次不可见」「不是 key window」「点击被吞」的问题。
final class PanelWindow: NSPanel {

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 326, height: 460),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// 允许第一次点击直接落到控件上
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
    }
}
