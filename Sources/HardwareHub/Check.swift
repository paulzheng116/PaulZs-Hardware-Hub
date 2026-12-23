import Foundation

/// 命令行自检：HardwareHub --check 把读到的配置和当前状态打出来，不开界面。
enum Check {
    static func run() async {
        let config = HubConfig.load()
        print("配置目录：\(HubConfig.directory.path)")
        Addresses.refresh(config.devices)
        for device in config.devices {
            print("设备 \(device.name)：\(Addresses.ip(device) ?? "还没在局域网里见到它")")
        }
        for service in config.services {
            let status = Launchd.status(service.id)
            let installed = FileManager.default.fileExists(atPath: service.plistURL.path)
            print("服务 \(service.name)（\(service.id)）：\(!installed ? "未安装" : status.running ? "运行中" : "已停止")")
            let limit = Usage.limit(service)
            if let usage = service.usage, usage.file != nil || status.running {
                print("  用量：\(await Usage.text(usage, limit: limit))")
            }
            if let def = service.limit {
                print("  上限：\(def.format.replacingOccurrences(of: "{value}", with: String(Int(limit))))")
            }
            if let activity = service.activity, status.running {
                if activity.requests == true {
                    let lines = Usage.requests(service, activity, config.devices)
                    for device in config.devices { if let line = lines[device.id] { print("  \(device.name)：\(line)") } }
                } else {
                    print("  设备：\(Usage.connection(service, activity))")
                }
            }
        }
        for problem in config.problems { print("⚠️ \(problem)") }
        if config.devices.isEmpty && config.services.isEmpty && config.problems.isEmpty { print("还没有配置文件。") }
    }
}
