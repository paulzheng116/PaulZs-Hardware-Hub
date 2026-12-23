import Foundation

/// 一个由 launchd 托管的 Mac 端小服务。
struct ServiceDef: Identifiable, Codable, Equatable, Sendable {
    let id: String              // launchd label
    let name: String
    let port: Int?
    let log: String?            // 日志路径，可以用 ~ 开头
    let usage: UsageDef?        // 用量一行
    let limit: LimitDef?        // 可以在面板里调的上限
    let activity: ActivityDef?  // 设备一行，从日志里看

    enum CodingKeys: String, CodingKey { case id = "label", name, port, log, usage, limit, activity }

    var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(id).plist")
    }
    var logURL: URL? { log.map(expand) }
}

/// 从 JSON（url 或 file）里取一个数显示出来。
struct UsageDef: Codable, Equatable, Sendable {
    let url: String?
    let file: String?
    let value: String       // 取哪个字段，如 "views.0.total"
    let scale: Double?      // 乘上它再显示，如秒换分钟用 0.0166667
    let date: String?       // 这个字段不是今天（yyyy-MM-dd）就当 0
    let format: String      // {value} 换成数字，{limit} 换成 limit 的当前值
    let digits: Int?        // 小数位数，默认 0
    let compact: Bool?      // 用万 / 亿
    let every: Double?      // url 多少秒拉一次，默认 60
}

/// 服务 plist 启动参数里的一个数字，面板上用步进器改。
struct LimitDef: Codable, Equatable, Sendable {
    let argument: String    // 如 "--daily-minutes"
    let format: String      // {value} 换成当前值
    let fallback: Double    // plist 里没写时的值
    let min: Double
    let max: Double
    let step: Double

    enum CodingKeys: String, CodingKey { case argument, format, fallback = "default", min, max, step }
}

/// 从日志看设备在不在用。每行日志以 HH:mm:ss 开头。
struct ActivityDef: Codable, Equatable, Sendable {
    let start: String       // 服务启动时打的那行里的字，只看它之后的
    let online: String?     // 连上 / 断开时打的字（长连接）
    let offline: String?
    let requests: Bool?     // true：按来源 IP 数 HTTP 请求（"时间 IP "GET …"）
}

/// 一块板子：用到哪些服务、怎么在局域网里认它。
struct DeviceDef: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let mac: String?        // 靠它在局域网里认板子，地址变了也不怕
    let hint: String?       // 还没见过时先用的地址
    let serviceIDs: [String]

    enum CodingKeys: String, CodingKey { case id, name, mac, hint = "ip", serviceIDs = "services" }

    /// 填好了的 MAC；没填、写错或还是示例里的占位值时为 nil。
    var knownMAC: String? {
        guard let mac, mac.uppercased() != "AA:BB:CC:DD:EE:FF" else { return nil }
        let parts = mac.split(separator: ":")
        return parts.count == 6 && parts.allSatisfy({ UInt8($0, radix: 16) != nil }) ? mac : nil
    }
}

private func expand(_ path: String) -> URL {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
}

/// 配置目录里所有 *.json 合在一起；每块板子一个文件，互不相干。
struct HubConfig: Equatable, Sendable {
    var devices: [DeviceDef] = []
    var services: [ServiceDef] = []
    var problems: [String] = []

    static var directory: URL {
        expand(ProcessInfo.processInfo.environment["HARDWARE_HUB_CONFIG"] ?? "~/.config/hardware-hub")
    }

    private struct File: Decodable {
        let devices: [DeviceDef]?
        let services: [ServiceDef]?
    }

    /// 按文件名顺序读；同一个 id / label 出现多次时用第一个（几块板子可以共用一个服务）。
    static func load(_ directory: URL = directory) -> HubConfig {
        var config = HubConfig()
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for url in files {
            do {
                let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
                for device in file.devices ?? [] where !config.devices.contains(where: { $0.id == device.id }) {
                    config.devices.append(device)
                }
                for service in file.services ?? [] where !config.services.contains(where: { $0.id == service.id }) {
                    config.services.append(service)
                }
            } catch {
                config.problems.append("\(url.lastPathComponent)：\(describe(error))")
            }
        }
        let labels = Set(config.services.map(\.id))
        for device in config.devices {
            for label in device.serviceIDs where !labels.contains(label) {
                config.problems.append("\(device.name) 用到的服务没有配置：\(label)")
            }
        }
        return config
    }

    /// 这块板子要显示的服务；没有板子认领的服务始终显示。还没连上板子时全部显示。
    func services(for device: DeviceDef?) -> [ServiceDef] {
        guard let device else { return services }
        let claimed = Set(devices.flatMap(\.serviceIDs))
        return services.filter { device.serviceIDs.contains($0.id) || !claimed.contains($0.id) }
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case DecodingError.keyNotFound(let key, _): return "缺少 \(key.stringValue)"
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            return "\(context.codingPath.map(\.stringValue).joined(separator: ".")) 的类型不对"
        case DecodingError.dataCorrupted: return "不是有效的 JSON"
        default: return error.localizedDescription
        }
    }
}
