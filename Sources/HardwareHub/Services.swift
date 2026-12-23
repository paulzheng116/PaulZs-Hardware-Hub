import Foundation

/// 板子当前的局域网地址：从系统的 ARP 表按 MAC 查，查到过就记住。
enum Addresses {
    private static let lock = NSLock()
    private static var map: [String: String] = [:]

    static func ip(_ device: DeviceDef) -> String? {
        lock.lock(); defer { lock.unlock() }
        return map[device.id] ?? UserDefaults.standard.string(forKey: "ip.\(device.id)") ?? device.hint
    }

    /// 在局域网里认到过它。没填 MAC 的认不了，当作连着，免得一直不显示。
    static func seen(_ device: DeviceDef) -> Bool {
        guard device.knownMAC != nil else { return true }
        lock.lock(); defer { lock.unlock() }
        return map[device.id] != nil || UserDefaults.standard.string(forKey: "ip.\(device.id)") != nil
    }

    static func all(_ devices: [DeviceDef]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: devices.compactMap { d in ip(d).map { (d.id, $0) } })
    }

    private static func normalize(_ mac: String) -> String {
        mac.split(separator: ":").map { String(Int($0, radix: 16) ?? 0, radix: 16) }.joined(separator: ":")
    }

    static func refresh(_ devices: [DeviceDef]) {
        var seen: [String: String] = [:]   // mac → ip
        for line in Shell.run("/usr/sbin/arp", ["-an"]).out.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count >= 4, parts[3] != "(incomplete)" else { continue }
            seen[normalize(String(parts[3]))] = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        }
        lock.lock(); defer { lock.unlock() }
        for device in devices {
            guard let mac = device.knownMAC, let ip = seen[normalize(mac)] else { continue }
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
    var limit: Double = 0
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
    static func tail(_ url: URL, bytes: Int = 96_000) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(bytes) ? size - UInt64(bytes) : 0)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    // MARK: 上限（plist 启动参数里的一个数字）

    private static func plist(_ service: ServiceDef) -> [String: Any]? {
        guard let data = try? Data(contentsOf: service.plistURL) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    static func limit(_ service: ServiceDef) -> Double {
        guard let def = service.limit else { return 0 }
        guard let args = plist(service)?["ProgramArguments"] as? [String],
              let at = args.firstIndex(of: def.argument), at + 1 < args.count,
              let value = Double(args[at + 1]) else { return def.fallback }
        return value
    }

    static func setLimit(_ service: ServiceDef, _ value: Double) -> Bool {
        guard let def = service.limit, var plist = plist(service),
              var args = plist["ProgramArguments"] as? [String] else { return false }
        if let at = args.firstIndex(of: def.argument) {
            args.removeSubrange(at...min(at + 1, args.count - 1))
        }
        args += [def.argument, String(Int(value))]
        plist["ProgramArguments"] = args
        guard let out = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        else { return false }
        return (try? out.write(to: service.plistURL, options: .atomic)) != nil
    }

    // MARK: 用量（从 JSON 里取一个数）

    static var unreadable: String { tr("用量数据读不到", "Can't read usage data") }

    static func text(_ def: UsageDef, limit: Double) async -> String {
        guard let json = await json(def) else { return unreadable }
        var value = 0.0
        if let key = def.date, pick(json, key) as? String != today() {
            value = 0   // 还是前一天的数，今天还没用过
        } else if let number = (pick(json, def.value) as? NSNumber)?.doubleValue {
            value = number * (def.scale ?? 1)
        } else {
            return unreadable
        }
        return def.format
            .replacingOccurrences(of: "{value}", with: def.compact == true ? short(value) : fixed(value, def.digits))
            .replacingOccurrences(of: "{limit}", with: fixed(limit, 0))
    }

    private static func json(_ def: UsageDef) async -> Any? {
        if let file = def.file {
            let url = URL(fileURLWithPath: (file as NSString).expandingTildeInPath)
            return (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        }
        guard let url = def.url.flatMap(URL.init(string:)) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// 按 "views.0.total" 这样的路径往里取。
    private static func pick(_ json: Any, _ path: String) -> Any? {
        path.split(separator: ".").reduce(json as Any?) { node, key in
            if let list = node as? [Any] {
                guard let i = Int(key), list.indices.contains(i) else { return nil }
                return list[i]
            }
            return (node as? [String: Any])?[String(key)]
        }
    }

    private static func today() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static func fixed(_ value: Double, _ digits: Int?) -> String {
        String(format: "%.\(max(0, digits ?? 0))f", value)
    }

    // MARK: 设备（从日志看）

    /// 长连接的服务：最后一次是连上还是断开。
    static func connection(_ service: ServiceDef, _ def: ActivityDef) -> String {
        guard let url = service.logURL, let online = def.online else { return "" }
        for line in tail(url).reversed() {
            let time = String(line.prefix(5))
            if line.contains(def.start) { break }
            if line.contains(online) { return tr("已连接（\(time) 连上）", "Connected since \(time)") }
            if let offline = def.offline, line.contains(offline) { return tr("未连接（\(time) 断开）", "Disconnected at \(time)") }
        }
        return tr("未连接", "Not connected")
    }

    /// 每块板子在本次启动后的取数情况；没登记地址的板子认领其余来源。
    static func requests(_ service: ServiceDef, _ def: ActivityDef, _ devices: [DeviceDef]) -> [String: String] {
        guard let url = service.logURL else { return [:] }
        var counts: [String: Int] = [:]
        var last: [String: String] = [:]
        let known = Dictionary(devices.compactMap { d in Addresses.ip(d).map { ($0, d.id) } },
                               uniquingKeysWith: { first, _ in first })
        let fallback = devices.first { Addresses.ip($0) == nil && $0.serviceIDs.contains(service.id) }?.id
        for line in tail(url).reversed() {
            if line.contains(def.start) { break }
            guard line.contains("\"GET ") || line.contains("\"POST ") else { continue }
            let parts = line.split(separator: " ")
            guard parts.count >= 2, parts[1] != "127.0.0.1" else { continue }
            guard let id = known[String(parts[1])] ?? fallback else { continue }
            counts[id, default: 0] += 1
            if last[id] == nil { last[id] = "\(parts[1]) · \(parts[0].prefix(5))" }
        }
        var lines: [String: String] = [:]
        for device in devices where device.serviceIDs.contains(service.id) {
            let count = counts[device.id] ?? 0
            let recent = last[device.id] ?? ""
            lines[device.id] = count == 0
                ? tr("本次启动后还没来取数", "No requests since the service started")
                : tr("请求 \(count) 次 · 最近 \(recent)", "\(count) request\(count == 1 ? "" : "s") · last \(recent)")
        }
        return lines
    }

    static func reachable(_ ip: String) -> Bool {
        Shell.run("/sbin/ping", ["-c", "1", "-t", "1", ip]).code == 0
    }

    static func short(_ value: Double) -> String {
        if Language.current == .en {
            if value >= 1e9 { return String(format: "%.2fB", value / 1e9) }
            if value >= 1e6 { return String(format: "%.1fM", value / 1e6) }
            if value >= 1e3 { return String(format: "%.0fK", value / 1e3) }
            return String(format: "%.0f", value)
        }
        if value >= 1e8 { return String(format: "%.2f 亿", value / 1e8) }
        if value >= 1e4 { return String(format: "%.0f 万", value / 1e4) }
        return String(format: "%.0f", value)
    }
}
