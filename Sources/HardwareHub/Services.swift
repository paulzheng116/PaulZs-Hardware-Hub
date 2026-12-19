import Foundation

/// 一个由 launchd 托管的 Mac 端小服务。
struct ServiceDef: Identifiable {
    enum Kind { case grok, passport }
    let id: String          // launchd label
    let kind: Kind
    let name: String
    let devices: String     // 哪些板子在用
    let port: Int
    let logName: String

    var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(id).plist")
    }
    var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/\(logName)")
    }
}

let allServices: [ServiceDef] = [
    ServiceDef(id: "com.paulz.potato-grok-bridge", kind: .grok, name: "Grok 桥接",
               devices: "Mosaico · Potato 对话", port: 47823, logName: "potato-grok-bridge.log"),
    ServiceDef(id: "com.paulz.passport-bridge", kind: .passport, name: "Passport 小服务",
               devices: "Mosaico · Paper S3 · AI Passport", port: 47822, logName: "passport-bridge.log"),
]

/// 一块板子：用到哪些服务、在局域网里的地址（不知道就留空）。
struct DeviceDef: Identifiable {
    let id: String
    let name: String
    let mac: String         // 靠它在局域网里认板子，地址变了也不怕
    let hint: String?       // 还没见过时先用的地址
    let serviceIDs: [String]
}

let allDevices: [DeviceDef] = [
    DeviceDef(id: "mosaico", name: "Mosaico", mac: "02:00:00:00:00:01", hint: nil,
              serviceIDs: ["com.paulz.potato-grok-bridge", "com.paulz.passport-bridge"]),
    DeviceDef(id: "passport", name: "AI Passport", mac: "02:00:00:00:00:02", hint: nil,
              serviceIDs: ["com.paulz.passport-bridge"]),
    DeviceDef(id: "papers3", name: "Paper S3", mac: "02:00:00:00:00:03", hint: nil,
              serviceIDs: ["com.paulz.passport-bridge"]),
]

/// 板子当前的局域网地址：从系统的 ARP 表按 MAC 查，查到过就记住。
enum Addresses {
    private static let lock = NSLock()
    private static var map: [String: String] = [:]

    static func ip(_ device: DeviceDef) -> String? {
        lock.lock(); defer { lock.unlock() }
        return map[device.id] ?? UserDefaults.standard.string(forKey: "ip.\(device.id)") ?? device.hint
    }

    static func all() -> [String: String] {
        Dictionary(uniqueKeysWithValues: allDevices.compactMap { d in ip(d).map { (d.id, $0) } })
    }

    private static func normalize(_ mac: String) -> String {
        mac.split(separator: ":").map { String(Int($0, radix: 16) ?? 0, radix: 16) }.joined(separator: ":")
    }

    static func refresh() {
        var seen: [String: String] = [:]   // mac → ip
        for line in Shell.run("/usr/sbin/arp", ["-an"]).out.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count >= 4, parts[3] != "(incomplete)" else { continue }
            seen[normalize(String(parts[3]))] = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        }
        lock.lock(); defer { lock.unlock() }
        for device in allDevices {
            guard let ip = seen[normalize(device.mac)] else { continue }
            map[device.id] = ip
            UserDefaults.standard.set(ip, forKey: "ip.\(device.id)")
        }
    }
}

struct ServiceState {
    var deviceLines: [String: String] = [:]   // 设备 id → 这块板子的取数情况
    var installed = true     // plist 在不在
    var running = false
    var pid: Int?
    var autostart = true
    var busy = false
    var usage = ""           // 用量一行
    var device = ""          // 设备一行
    var grokLimit: Double = 30
}

enum Shell {
    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> (code: Int32, out: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}

enum Launchd {
    static let domain = "gui/\(getuid())"
    static let tool = "/bin/launchctl"

    static func status(_ label: String) -> (running: Bool, pid: Int?) {
        let result = Shell.run(tool, ["print", "\(domain)/\(label)"])
        guard result.code == 0 else { return (false, nil) }
        var running = false
        var pid: Int?
        for raw in result.out.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == "state = running" { running = true }
            if pid == nil, line.hasPrefix("pid = ") { pid = Int(line.dropFirst(6)) }
        }
        return (running, pid)
    }

    static func disabledLabels() -> Set<String> {
        let out = Shell.run(tool, ["print-disabled", domain]).out
        var labels = Set<String>()
        for raw in out.split(separator: "\n") where raw.contains("=> disabled") {
            let parts = raw.split(separator: "\"")
            if parts.count >= 2 { labels.insert(String(parts[1])) }
        }
        return labels
    }

    static func setAutostart(_ label: String, _ on: Bool) {
        Shell.run(tool, [on ? "enable" : "disable", "\(domain)/\(label)"])
    }

    static func start(_ service: ServiceDef, autostart: Bool) {
        // 被 disable 的服务加载不了：先放开，加载后再按原样关回去。
        Shell.run(tool, ["enable", "\(domain)/\(service.id)"])
        let loaded = Shell.run(tool, ["bootstrap", domain, service.plistURL.path])
        if loaded.code != 0 {
            Shell.run(tool, ["kickstart", "\(domain)/\(service.id)"])
        }
        if !autostart { Shell.run(tool, ["disable", "\(domain)/\(service.id)"]) }
    }

    static func stop(_ service: ServiceDef) {
        Shell.run(tool, ["bootout", "\(domain)/\(service.id)"])
    }

    static func restart(_ service: ServiceDef, autostart: Bool) {
        // bootout + bootstrap 才会重读 plist（改过参数时需要）。
        stop(service)
        for _ in 0..<20 where status(service.id).running { usleep(150_000) }
        start(service, autostart: autostart)
    }
}

enum Usage {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static func tail(_ url: URL, bytes: Int = 96_000) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(bytes) ? size - UInt64(bytes) : 0)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    // MARK: Grok

    static func grokLimit(_ service: ServiceDef) -> Double {
        guard let data = try? Data(contentsOf: service.plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String],
              let at = args.firstIndex(of: "--daily-minutes"), at + 1 < args.count,
              let value = Double(args[at + 1]) else { return 30 }
        return value
    }

    static func setGrokLimit(_ service: ServiceDef, minutes: Double) -> Bool {
        guard let data = try? Data(contentsOf: service.plistURL),
              var plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              var args = plist["ProgramArguments"] as? [String] else { return false }
        if let at = args.firstIndex(of: "--daily-minutes") {
            args.removeSubrange(at...min(at + 1, args.count - 1))
        }
        args += ["--daily-minutes", String(Int(minutes))]
        plist["ProgramArguments"] = args
        guard let out = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        else { return false }
        return (try? out.write(to: service.plistURL, options: .atomic)) != nil
    }

    static func grokMinutesToday() -> Double {
        let url = home.appendingPathComponent(".config/potato-grok/usage.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return 0 }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard json["date"] as? String == formatter.string(from: Date()) else { return 0 }
        return ((json["seconds"] as? Double) ?? 0) / 60
    }

    static func grokDevice(_ service: ServiceDef) -> String {
        for line in tail(service.logURL).reversed() {
            let time = String(line.prefix(5))
            if line.contains("桥接已启动") { break }
            if line.contains("Potato 已连接") { return "Potato 在线（\(time) 连上）" }
            if line.contains("Potato 断开了") { return "Potato 未连接（\(time) 断开）" }
        }
        return "Potato 未连接"
    }

    // MARK: Passport

    /// 每块板子在本次启动后的取数情况；没登记地址的板子认领其余来源。
    static func passportDevices(_ service: ServiceDef) -> [String: String] {
        var counts: [String: Int] = [:]
        var last: [String: String] = [:]
        let known = Dictionary(allDevices.compactMap { d in Addresses.ip(d).map { ($0, d.id) } },
                               uniquingKeysWith: { first, _ in first })
        let fallback = allDevices.first { Addresses.ip($0) == nil && $0.serviceIDs.contains(service.id) }?.id
        for line in tail(service.logURL).reversed() {
            if line.contains("小服务已启动") { break }
            guard line.contains("\"GET ") || line.contains("\"POST ") else { continue }
            let parts = line.split(separator: " ")
            guard parts.count >= 2, parts[1] != "127.0.0.1" else { continue }
            guard let id = known[String(parts[1])] ?? fallback else { continue }
            counts[id, default: 0] += 1
            if last[id] == nil { last[id] = "\(parts[1]) · \(parts[0].prefix(5))" }
        }
        var lines: [String: String] = [:]
        for device in allDevices where device.serviceIDs.contains(service.id) {
            let count = counts[device.id] ?? 0
            lines[device.id] = count == 0 ? "本次启动后还没来取数"
                                          : "请求 \(count) 次 · 最近 \(last[device.id] ?? "")"
        }
        return lines
    }

    static func reachable(_ ip: String) -> Bool {
        Shell.run("/sbin/ping", ["-c", "1", "-t", "1", ip]).code == 0
    }

    static func tokensToday(port: Int) async -> String {
        guard let url = URL(string: "http://127.0.0.1:\(port)/v1/token") else { return "" }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let views = json["views"] as? [[String: Any]],
              let total = (views.first?["total"] as? NSNumber)?.doubleValue else { return "Token 数据读不到" }
        return "今天 \(short(total)) tokens"
    }

    static func short(_ value: Double) -> String {
        if value >= 1e8 { return String(format: "%.2f 亿", value / 1e8) }
        if value >= 1e4 { return String(format: "%.0f 万", value / 1e4) }
        return String(format: "%.0f", value)
    }
}
