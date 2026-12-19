import AppKit
import Combine
import SwiftUI

/// 菜单栏图标 + 跟着内容变高矮的圆角面板（SwiftUI 的 MenuBarExtra 窗口不会随内容缩放）。
@MainActor
final class StatusPanelController: NSObject {
    private let model: HubModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 300),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: true)
    private var monitor: Any?
    private var watch: AnyCancellable?

    init(model: HubModel) {
        self.model = model
        super.init()

        item.button?.target = self
        item.button?.action = #selector(toggle)
        watch = model.$states.sink { [weak self] _ in
            Task { @MainActor in self?.updateIcon() }
        }
        updateIcon()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.isMovable = false

        // 内容自己报尺寸，窗口跟着变；毛玻璃底和圆角画在内容里。
        let host = NSHostingController(rootView: PanelView(model: model, inMenu: true)
            .background(GlassBackground()))
        host.sizingOptions = [.preferredContentSize]
        panel.contentViewController = host
        NotificationCenter.default.addObserver(self, selector: #selector(resized),
                                               name: NSWindow.didResizeNotification, object: panel)

        // 供脚本 / 快捷键从外部开合面板。
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(toggle), name: Notification.Name("com.paulz.hardware-hub.toggle"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(close),
                                               name: NSWindow.didResignKeyNotification, object: panel)
    }

    private func updateIcon() {
        let name = model.allRunning ? "cpu.fill" : "cpu"
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Hardware Hub")
    }

    /// 面板左上角钉在菜单栏图标下方；内容变高矮时顶边不动。
    private func place() {
        guard let button = item.button?.window?.frame else { return }
        let screen = item.button?.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        var x = button.minX
        x = min(x, screen.maxX - panel.frame.width - 8)
        x = max(x, screen.minX + 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: button.minY - 6))
    }

    @objc private func resized() {
        if panel.isVisible { place() }
        panel.invalidateShadow()
    }

    @objc private func toggle() {
        panel.isVisible ? close() : open()
    }

    private func open() {
        model.refresh()
        place()
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    @objc private func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        item.button?.highlight(false)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

enum PanelMetrics {
    static let width: CGFloat = 380
    static let corner: CGFloat = 16
}

/// 菜单材质的毛玻璃底，四角按面板圆角裁掉。
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .menu
        view.state = .active
        view.blendingMode = .behindWindow
        let radius = PanelMetrics.corner
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: StatusPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in status = StatusPanelController(model: .shared) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
