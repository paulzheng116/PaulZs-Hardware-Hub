import AppKit

/// 关于窗口：版本号，加上「已支持的设备」和项目主页的链接。设备清单只在 README 里维护一份。
enum About {
    static let home = "https://github.com/paulzheng116/PaulZs-Hardware-Hub"

    @MainActor
    static func show() {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .paragraphStyle: center]
        let credits = NSMutableAttributedString()
        for (title, anchor) in [(tr("已支持的设备", "Supported devices"), "#已支持的设备"), (tr("GitHub 项目主页", "GitHub project page"), "")] {
            if credits.length > 0 { credits.append(NSAttributedString(string: "\n", attributes: base)) }
            let link = URL(string: home + (anchor.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed.union(["#"])) ?? ""))
            credits.append(NSAttributedString(string: title, attributes: base.merging([.link: link as Any]) { $1 }))
        }
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
