import Foundation

/// The app's language, independent of the system's. SwiftUI resolves localized text at launch, so a change
/// takes effect on the next run; the setting writes this app's AppleLanguages before anything is drawn.
enum AppLanguage: String, CaseIterable {
    /// Follow the system's language order: no per-app override.
    case system = "system"
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    static let defaultsKey = "compositorLanguage"
    static var saved: Self {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    /// The name in the picker, in its own language so it stays readable in either UI language.
    var title: String {
        switch self {
        case .system: return String(localized: "System")
        case .english: return "English"
        case .simplifiedChinese: return "简体中文"
        }
    }

    /// Call before any localized content is resolved.
    func apply() {
        switch self {
        case .system: UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        case .english: UserDefaults.standard.set(["en", "zh-Hans"], forKey: "AppleLanguages")
        case .simplifiedChinese: UserDefaults.standard.set(["zh-Hans", "en"], forKey: "AppleLanguages")
        }
    }
}
