import AppKit
import Foundation
import ServiceManagement

@MainActor
final class HubModel: ObservableObject {
    static let shared = HubModel()
    @Published var config = HubConfig.load()
    @Published var connected: [DeviceDef] = []    // 连上过的设备，面板上只显示它们
    @Published var states: [String: ServiceState] = [:]
    @Published private(set) var language = Language.chosen   // nil 是跟随系统
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var online: [String: Bool] = [:]   // 设备 id → ping 得通
    @Published var ips: [String: String] = [:]    // 设备 id → 当前地址
    private var timer: Timer?
    private var usageText: [String: String] = [:]   // 从网址取的用量，不用每轮都拉
    private var usageAt: [String: Date] = [:]

    var allRunning: Bool { !config.services.isEmpty && runningCount == config.services.count }
    var runningCount: Int { config.services.filter { states[$0.id]?.running == true }.count }

    init() {
        connected = config.devices.filter(Addresses.seen)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        let fresh = HubConfig.load()   // 改了配置文件，几秒内就生效
        if fresh != config {
            config = fresh
            usageAt = [:]
        }
        let config = config
        Task {
            let snapshot = await Task.detached { () -> [String: ServiceState] in
                Addresses.refresh(config.devices)
                let disabled = Launchd.disabledLabels()
                var result: [String: ServiceState] = [:]
                for service in config.services {
                    var state = ServiceState()
                    state.installed = FileManager.default.fileExists(atPath: service.plistURL.path)
                    let status = Launchd.status(service.id)
                    state.running = status.running
                    state.pid = status.pid
                    state.autostart = !disabled.contains(service.id)
                    state.limit = Usage.limit(service)
                    if let usage = service.usage, usage.file != nil {
                        state.usage = await Usage.text(usage, limit: state.limit)
                    }
                    if let activity = service.activity, status.running {
                        state.device = Usage.connection(service, activity)
                        if activity.requests == true {
                            state.deviceLines = Usage.requests(service, activity, config.devices)
                        }
                    }
                    result[service.id] = state
                }
                return result
            }.value
            // 从网址取的用量可能较重，隔一阵拉一次。
            for service in config.services {
                guard let usage = service.usage, usage.file == nil else { continue }
                if snapshot[service.id]?.running != true {
                    usageText[service.id] = nil
                    usageAt[service.id] = nil
                } else if Date().timeIntervalSince(usageAt[service.id] ?? .distantPast) > usage.every ?? 60 {
                    usageAt[service.id] = Date()
                    let language = Language.current
                    usageText[service.id] = await Usage.text(usage, limit: snapshot[service.id]?.limit ?? 0)
                    if language != Language.current { usageAt[service.id] = nil }   // 取数时换了语言，重取一次
                    if usageText[service.id] == Usage.unreadable { usageAt[service.id] = nil }   // 服务可能还在启动，下一轮就再试
                }
            }
            let reach = await Task.detached { () -> [String: Bool] in
                var result: [String: Bool] = [:]
                for device in config.devices {
                    if let ip = Addresses.ip(device) { result[device.id] = Usage.reachable(ip) }
                }
                return result
            }.value
            connected = config.devices.filter(Addresses.seen)
            online = reach
            ips = Addresses.all(config.devices)
            for (id, fresh) in snapshot {
                var next = fresh
                if let text = usageText[id] { next.usage = text }
                next.busy = states[id]?.busy ?? false
                states[id] = next
            }
        }
    }

    private func act(_ service: ServiceDef, _ work: @escaping @Sendable (Bool) -> Void) {
        let autostart = states[service.id]?.autostart ?? true
        states[service.id]?.busy = true
        Task {
            await Task.detached { work(autostart) }.value
            try? await Task.sleep(nanoseconds: 800_000_000)
            states[service.id]?.busy = false
            refresh()
        }
    }

    func start(_ service: ServiceDef) { act(service) { Launchd.start(service, autostart: $0) } }
    func stop(_ service: ServiceDef) { act(service) { _ in Launchd.stop(service) } }
    func restart(_ service: ServiceDef) { act(service) { Launchd.restart(service, autostart: $0) } }

    func setAutostart(_ service: ServiceDef, _ on: Bool) {
        states[service.id]?.autostart = on
        Task {
            await Task.detached { Launchd.setAutostart(service.id, on) }.value
            refresh()
        }
    }

    /// 改上限：写进 plist，运行中则重启生效。
    func setLimit(_ service: ServiceDef, _ value: Double) {
        let wasRunning = states[service.id]?.running ?? false
        states[service.id]?.limit = value
        act(service) { autostart in
            guard Usage.setLimit(service, value) else { return }
            if wasRunning { Launchd.restart(service, autostart: autostart) }
        }
    }

    func openLog(_ service: ServiceDef) {
        if let url = service.logURL { NSWorkspace.shared.open(url) }
    }

    /// 打开配置目录；还没有就先建一个。
    func openConfig() {
        try? FileManager.default.createDirectory(at: HubConfig.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(HubConfig.directory)
    }

    func setLanguage(_ choice: Language?) {
        Language.chosen = choice
        language = choice
        usageAt = [:]   // 用量一行也换成新语言
        refresh()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("launch at login: \(error)")
        }
        refreshLaunchAtLogin()
    }

    /// 也可能在系统设置里改过，打开设置窗口时重新读一次。
    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
