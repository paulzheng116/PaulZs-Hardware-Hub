import AppKit
import SwiftUI

/// App 自己的偏好。板子和服务不在这里，在配置目录的 JSON 里。
enum Prefs {
    static let closeToMenuBarKey = "closeToMenuBar"
    static let quietLaunchKey = "quietLaunch"

    /// 关掉窗口后收起 Dock 图标，只留菜单栏。
    static var closeToMenuBar: Bool { UserDefaults.standard.object(forKey: closeToMenuBarKey) as? Bool ?? true }
    /// 打开 App 时不弹出窗口。
    static var quietLaunch: Bool { UserDefaults.standard.bool(forKey: quietLaunchKey) }
}

struct SettingsView: View {
    @ObservedObject var model: HubModel
    @AppStorage(Prefs.closeToMenuBarKey) private var closeToMenuBar = true
    @AppStorage(Prefs.quietLaunchKey) private var quietLaunch = false

    var body: some View {
        Form {
            Section(tr("通用", "General")) {
                Picker(tr("语言", "Language"), selection: Binding(
                    get: { model.language }, set: { model.setLanguage($0) })) {
                    Text(tr("跟随系统", "System")).tag(Language?.none)
                    Divider()
                    ForEach(Language.allCases) { Text($0.title).tag(Language?.some($0)) }
                }
                Toggle(tr("登录时打开 Hardware Hub", "Open Hardware Hub at login"), isOn: Binding(
                    get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                Toggle(tr("打开时不弹出窗口", "Open without showing the window"), isOn: $quietLaunch)
                Toggle(isOn: $closeToMenuBar) {
                    Text(tr("关闭窗口时最小化到菜单栏", "Minimize to menu bar when closing the window"))
                    Text(tr("Dock 图标也会收起，再打开一次 App 窗口就回来。",
                            "Hides the Dock icon too. Reopen the app to restore it."))
                }
            }
            Section(tr("设备和服务", "Devices & Services")) {
                LabeledContent {
                    Button(tr("打开", "Open")) { model.openConfig() }
                } label: {
                    Text(tr("配置文件", "Config files"))
                    Text((HubConfig.directory.path as NSString).abbreviatingWithTildeInPath)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: closeToMenuBar) { _, on in
            if !on { NSApp.setActivationPolicy(.regular) }   // 已经收起的 Dock 图标马上放回来
        }
    }
}

/// 主窗口和设置窗口。不用 SwiftUI 的 Window：它会记住上次是关着的，下次打开就不弹；关掉后也叫不回来。
@MainActor
enum AppWindow {
    private static let main = make("Hardware Hub", PanelView(model: .shared, inMenu: false), autosave: "main")
    private static let settings = make(tr("设置", "Settings"), SettingsView(model: .shared), autosave: "settings")

    static func retitle() { settings.title = tr("设置", "Settings") }

    static func showMain() { main.makeKeyAndOrderFront(nil) }

    static func showSettings() {
        HubModel.shared.refreshLaunchAtLogin()
        NSApp.activate(ignoringOtherApps: true)
        settings.makeKeyAndOrderFront(nil)
    }

    private static func make(_ title: String, _ view: some View, autosave: String) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.center()
        window.setFrameAutosaveName(autosave)
        return window
    }
}
