import Foundation

/// 界面语言。选择存在 macOS 的 AppleLanguages 里，和「系统设置 → 语言与地区 → 应用程序」是同一个开关；
/// 没选过就跟随系统。
enum Language: String, CaseIterable, Identifiable {
    case zh = "zh-Hans"
    case en

    private static let key = "AppleLanguages"

    var id: String { rawValue }
    var title: String { self == .zh ? "简体中文" : "English" }

    static var current: Language { match(UserDefaults.standard.stringArray(forKey: key)) ?? .en }

    /// 单独给这个 App 选的语言；nil 是跟随系统。
    static var chosen: Language? {
        get {
            let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
            return match(own?[key] as? [String])
        }
        set {
            if let newValue { UserDefaults.standard.set([newValue.rawValue], forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    /// 按偏好顺序找第一个支持的。
    private static func match(_ tags: [String]?) -> Language? {
        tags?.lazy.compactMap { $0.hasPrefix("zh") ? .zh : $0.hasPrefix("en") ? .en : nil }.first
    }
}

func tr(_ zh: String, _ en: String) -> String { Language.current == .zh ? zh : en }
