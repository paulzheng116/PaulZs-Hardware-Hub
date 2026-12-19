import SwiftUI

@main
struct HardwareHubApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var model = HubModel.shared

    var body: some Scene {
        Window("Hardware Hub", id: "main") {
            PanelView(model: model, inMenu: false)
        }
        .windowResizability(.contentSize)
    }
}

struct PanelView: View {
    @ObservedObject var model: HubModel
    let inMenu: Bool
    @AppStorage("device") private var deviceID = allDevices[0].id

    private var device: DeviceDef { allDevices.first { $0.id == deviceID } ?? allDevices[0] }

    private var deviceStatus: String {
        guard let ip = model.ips[device.id] else { return "还没在局域网里见到它" }
        guard let up = model.online[device.id] else { return ip }
        return "\(ip) · \(up ? "在线" : "无响应（可能在休眠）")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Hardware Hub").font(.headline)
                Spacer()
                Text("\(model.runningCount)/\(allServices.count) 运行中")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("设备", selection: $deviceID) {
                ForEach(allDevices) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Label(deviceStatus, systemImage: "wifi")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(allServices.filter { device.serviceIDs.contains($0.id) }) { service in
                ServiceCard(model: model, service: service, deviceID: device.id,
                            state: model.states[service.id] ?? ServiceState())
            }
            Divider()
            HStack {
                Toggle("登录时打开 Hardware Hub", isOn: Binding(
                    get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }
            .font(.callout)
            Text("退出 Hardware Hub 不会停掉服务。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: PanelMetrics.width)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.refresh() }
    }
}

struct ServiceCard: View {
    @ObservedObject var model: HubModel
    let service: ServiceDef
    let deviceID: String
    let state: ServiceState

    private var deviceLine: String { state.deviceLines[deviceID] ?? state.device }

    private var statusText: String {
        if !state.installed { return "未安装" }
        if state.busy { return "处理中…" }
        guard state.running else { return "已停止" }
        return "运行中 · 端口 \(service.port)" + (state.pid.map { " · PID \($0)" } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(state.running ? Color.green : Color.red)
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(service.name).font(.system(size: 13, weight: .semibold))
                    Text(service.devices).font(.caption).foregroundStyle(.secondary)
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
            if service.kind == .grok {
                Stepper(value: Binding(
                    get: { state.grokLimit },
                    set: { model.setGrokLimit(service, $0) }), in: 10...240, step: 10) {
                    Text("每日上限 \(Int(state.grokLimit)) 分钟").font(.caption)
                }
                .disabled(state.busy)
            }
            HStack(spacing: 8) {
                if state.running {
                    Button("停止") { model.stop(service) }
                    Button("重启") { model.restart(service) }
                } else {
                    Button("启动") { model.start(service) }
                }
                Button("日志") { model.openLog(service) }
                Spacer()
                Toggle("自启", isOn: Binding(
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
