import AppKit
import Foundation
import ServiceManagement

@MainActor
final class HubModel: ObservableObject {
    static let shared = HubModel()
    @Published var states: [String: ServiceState] = [:]
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var online: [String: Bool] = [:]   // 设备 id → ping 得通
    @Published var ips: [String: String] = [:]    // 设备 id → 当前地址
    private var timer: Timer?
    private var tokenText = ""
    private var tokenAt = Date.distantPast

    var allRunning: Bool { allServices.allSatisfy { states[$0.id]?.running == true } }
    var runningCount: Int { allServices.filter { states[$0.id]?.running == true }.count }

    init() {
        for service in allServices { states[service.id] = ServiceState() }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        Task {
            let snapshot = await Task.detached { () -> [String: ServiceState] in
                Addresses.refresh()
                let disabled = Launchd.disabledLabels()
                var result: [String: ServiceState] = [:]
                for service in allServices {
                    var state = ServiceState()
                    state.installed = FileManager.default.fileExists(atPath: service.plistURL.path)
                    let status = Launchd.status(service.id)
                    state.running = status.running
                    state.pid = status.pid
                    state.autostart = !disabled.contains(service.id)
                    switch service.kind {
                    case .grok:
                        state.grokLimit = Usage.grokLimit(service)
                        state.usage = String(format: "今天已用 %.1f / %.0f 分钟",
                                             Usage.grokMinutesToday(), state.grokLimit)
                        state.device = status.running ? Usage.grokDevice(service) : ""
                    case .passport:
                        state.deviceLines = status.running ? Usage.passportDevices(service) : [:]
                    }
                    result[service.id] = state
                }
                return result
            }.value
            // Token 汇总较重，一分钟拉一次。
            if let passport = allServices.first(where: { $0.kind == .passport }) {
                if snapshot[passport.id]?.running != true {
                    tokenText = ""
                    tokenAt = .distantPast
                } else if Date().timeIntervalSince(tokenAt) > 60 {
                    tokenAt = Date()
                    tokenText = await Usage.tokensToday(port: passport.port)
                }
            }
            let reach = await Task.detached { () -> [String: Bool] in
                var result: [String: Bool] = [:]
                for device in allDevices {
                    if let ip = Addresses.ip(device) { result[device.id] = Usage.reachable(ip) }
                }
                return result
            }.value
            online = reach
            ips = Addresses.all()
            for (id, fresh) in snapshot {
                var next = fresh
                if allServices.first(where: { $0.id == id })?.kind == .passport { next.usage = tokenText }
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

    /// 改 Grok 每日分钟上限：写进 plist，运行中则重启生效。
    func setGrokLimit(_ service: ServiceDef, _ minutes: Double) {
        let wasRunning = states[service.id]?.running ?? false
        states[service.id]?.grokLimit = minutes
        act(service) { autostart in
            guard Usage.setGrokLimit(service, minutes: minutes) else { return }
            if wasRunning { Launchd.restart(service, autostart: autostart) }
        }
    }

    func openLog(_ service: ServiceDef) {
        NSWorkspace.shared.open(service.logURL)
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("launch at login: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
