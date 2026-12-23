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

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: StatusPanelController?
    private var watch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = StatusPanelController(model: .shared)
        // 菜单和窗口标题不归 SwiftUI 管，换语言时重做一遍。
        watch = HubModel.shared.$language.dropFirst().sink { [weak self] _ in
            NSApp.mainMenu = self?.makeMenu()
            AppWindow.retitle()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose),
                                               name: NSWindow.willCloseNotification, object: nil)
        if !Prefs.quietLaunch {
            AppWindow.showMain()
        } else if Prefs.closeToMenuBar {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    /// 最后一个窗口关掉时，按设置收起 Dock 图标，只留菜单栏。
    @objc private func windowWillClose(_ notification: Notification) {
        guard Prefs.closeToMenuBar, let closing = notification.object as? NSWindow,
              closing.styleMask.contains(.titled) else { return }
        let others = NSApp.windows.contains {
            $0 !== closing && $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized)
        }
        if !others { NSApp.setActivationPolicy(.accessory) }
    }

    /// 已经在跑时又打开一次（Dock、启动台、聚焦搜索）：Dock 图标和主窗口都放回来。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        AppWindow.showMain()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func makeMenu() -> NSMenu {
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let parent = NSMenuItem()
            parent.submenu = NSMenu(title: title)
            items.forEach { parent.submenu?.addItem($0) }
            return parent
        }
        let about = NSMenuItem(title: tr("关于 Hardware Hub", "About Hardware Hub"), action: #selector(showAbout), keyEquivalent: "")
        let settings = NSMenuItem(title: tr("设置…", "Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        about.target = self
        settings.target = self
        let main = NSMenu()
        main.addItem(menu("Hardware Hub", [
            about, .separator(), settings, .separator(),
            NSMenuItem(title: tr("隐藏 Hardware Hub", "Hide Hardware Hub"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            NSMenuItem(title: tr("退出 Hardware Hub", "Quit Hardware Hub"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ]))
        let window = menu(tr("窗口", "Window"), [
            NSMenuItem(title: tr("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"),
            NSMenuItem(title: tr("关闭", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
        ])
        main.addItem(window)
        NSApp.windowsMenu = window.submenu
        return main
    }

    @objc private func showAbout() { About.show() }
    @objc private func showSettings() { AppWindow.showSettings() }
}
