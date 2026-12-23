import SwiftUI

@main
enum Entry {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--check") {
            Task.detached { await Check.run(); exit(0) }
            dispatchMain()
        }
        // 不用 SwiftUI 的 App：它会自己决定启动时弹哪个窗口。
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.mainMenu = delegate.makeMenu()
        withExtendedLifetime(delegate) { app.run() }
    }
}

struct PanelView: View {
    @ObservedObject var model: HubModel
    let inMenu: Bool
    @AppStorage("device") private var deviceID = ""

    /// 选过的那台；没选过就跟着现在在线的走。
    private var device: DeviceDef? {
        model.connected.first { $0.id == deviceID }
            ?? model.connected.first { model.online[$0.id] == true }
            ?? model.connected.first
    }

    private func status(_ device: DeviceDef) -> String {
        guard device.knownMAC != nil else { return tr("配置里没填 MAC，看不到它在不在线", "No MAC in the config, status unknown") }
        guard let ip = model.ips[device.id] else { return tr("正在查地址…", "Looking up address…") }
        guard let up = model.online[device.id] else { return ip }
        return "\(ip) · " + (up ? tr("在线", "Online") : tr("无响应（可能在休眠）", "No response (asleep?)"))
    }

    /// 几台设备共用的服务才标出是哪几台。
    private func users(of service: ServiceDef) -> String {
        let names = model.connected.filter { $0.serviceIDs.contains(service.id) }.map(\.name)
        return names.count > 1 ? names.joined(separator: " · ") : ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Hardware Hub").font(.headline)
                Spacer()
                Text("\(model.runningCount)/\(model.config.services.count) " + tr("运行中", "running"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let device {
                HStack {
                    if model.connected.count > 1 {
                        Picker(tr("设备", "Device"), selection: Binding(get: { device.id }, set: { deviceID = $0 })) {
                            ForEach(model.connected) { Text($0.name).tag($0.id) }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .fixedSize()
                    } else {
                        Text(device.name).font(.system(size: 13, weight: .medium))
                    }
                    Spacer()
                    Label(status(device), systemImage: "wifi")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if !model.config.devices.isEmpty {
                let names = model.config.devices.map(\.name).joined(separator: tr("、", ", "))
                Text(tr("还没有连上的设备。\(names) 开机并连上同一个 Wi-Fi 后，会自动出现在这里。",
                        "No devices yet. \(names) will show up here once turned on and connected to the same Wi-Fi."))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.config.services(for: device)) { service in
                ServiceCard(model: model, service: service, users: users(of: service),
                            deviceID: device?.id ?? "", state: model.states[service.id] ?? ServiceState())
            }
            if model.config.devices.isEmpty && model.config.services.isEmpty {
                Text(tr("还没有配置。把板子项目里的 Hub 配置（.json）放进配置目录，几秒后会显示在这里。",
                        "No config yet. Put the Hub config (.json) from your board's project into the config folder, and it will show up here in a few seconds."))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.config.problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(spacing: 4) {
                Text(tr("退出 Hardware Hub 不会停掉服务。", "Services keep running after you quit.")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                IconButton(title: tr("设置", "Settings"), symbol: "gearshape") { AppWindow.showSettings() }
                IconButton(title: tr("关于", "About"), symbol: "info.circle") { About.show() }
                Button(tr("退出", "Quit")) { NSApp.terminate(nil) }.font(.callout).padding(.leading, 4)
            }
        }
        .padding(16)
        .frame(width: PanelMetrics.width)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.refresh() }
    }
}

/// 只有图标的按钮：悬停时有底色，停一会儿显示名字。
struct IconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 26, height: 24)
                .background(.quaternary.opacity(hovering ? 1 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

struct ServiceCard: View {
    @ObservedObject var model: HubModel
    let service: ServiceDef
    let users: String       // 哪些板子在用
    let deviceID: String
    let state: ServiceState

    private var deviceLine: String { state.deviceLines[deviceID] ?? state.device }

    private var statusText: String {
        if !state.installed { return tr("未安装", "Not installed") }
        if state.busy { return tr("处理中…", "Working…") }
        guard state.running else { return tr("已停止", "Stopped") }
        return tr("运行中", "Running") + (service.port.map { tr(" · 端口 \($0)", " · Port \($0)") } ?? "") + (state.pid.map { " · PID \($0)" } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(state.running ? Color.green : Color.red)
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(service.name).font(.system(size: 13, weight: .semibold))
                    if !users.isEmpty { Text(users).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if state.busy { ProgressView().controlSize(.small) }
            }
            Text(statusText).font(.caption).foregroundStyle(.secondary)
            if !state.usage.isEmpty {
                Label(state.usage, systemImage: "chart.bar").font(.caption)
            }
            if !deviceLine.isEmpty {
                Label(deviceLine, systemImage: "dot.radiowaves.left.and.right").font(.caption)
            }
            if let limit = service.limit {
                Stepper(value: Binding(
                    get: { state.limit },
                    set: { model.setLimit(service, $0) }), in: limit.min...max(limit.min, limit.max), step: limit.step) {
                    Text(limit.format.replacingOccurrences(of: "{value}", with: String(Int(state.limit)))).font(.caption)
                }
                .disabled(state.busy)
            }
            HStack(spacing: 8) {
                if state.running {
                    Button(tr("停止", "Stop")) { model.stop(service) }
                    Button(tr("重启", "Restart")) { model.restart(service) }
                } else {
                    Button(tr("启动", "Start")) { model.start(service) }
                }
                if service.log != nil { Button(tr("日志", "Log")) { model.openLog(service) } }
                Spacer()
                Toggle(tr("自启", "Auto-start"), isOn: Binding(
                    get: { state.autostart }, set: { model.setAutostart(service, $0) }))
                    .toggleStyle(.switch).controlSize(.mini)
            }
            .controlSize(.small)
            .disabled(state.busy || !state.installed)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}
