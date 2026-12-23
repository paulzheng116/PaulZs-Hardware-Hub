import Foundation

/// 命令行自检：HardwareHub --check 把读到的配置和当前状态打出来，不开界面。
enum Check {
    static func run() async {
        let config = HubConfig.load()
        print(tr("配置目录：", "Config folder: ") + HubConfig.directory.path)
        Addresses.refresh(config.devices)
        for device in config.devices {
            print(tr("设备 \(device.name)：", "Device \(device.name): ")
                  + (Addresses.ip(device) ?? tr("还没在局域网里见到它", "not seen on the local network yet")))
        }
        for service in config.services {
            let status = Launchd.status(service.id)
            let installed = FileManager.default.fileExists(atPath: service.plistURL.path)
            print(tr("服务 \(service.name)（\(service.id)）：", "Service \(service.name) (\(service.id)): ")
                  + (!installed ? tr("未安装", "not installed") : status.running ? tr("运行中", "running") : tr("已停止", "stopped")))
            let limit = Usage.limit(service)
            if let usage = service.usage, usage.file != nil || status.running {
                print(tr("  用量：", "  Usage: ") + (await Usage.text(usage, limit: limit)))
            }
            if let def = service.limit {
                print(tr("  上限：", "  Limit: ") + def.format.replacingOccurrences(of: "{value}", with: String(Int(limit))))
            }
            if let activity = service.activity, status.running {
                if activity.requests == true {
                    let lines = Usage.requests(service, activity, config.devices)
                    for device in config.devices { if let line = lines[device.id] { print(tr("  \(device.name)：", "  \(device.name): ") + line) } }
                } else {
                    print(tr("  设备：", "  Device: ") + Usage.connection(service, activity))
                }
            }
        }
        for problem in config.problems { print("⚠️ \(problem)") }
        if config.devices.isEmpty && config.services.isEmpty && config.problems.isEmpty { print(tr("还没有配置文件。", "No config files yet.")) }
    }
}
