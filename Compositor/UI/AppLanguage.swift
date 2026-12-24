import Foundation

/// The app's language, independent of the system's. SwiftUI resolves localized text at launch, so a change
/// takes effect on the next run; the setting writes this app's AppleLanguages before anything is drawn.
enum AppLanguage: String, CaseIterable {
    /// Follow the system's language order: no per-app override.
    case system = "system"
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    static let defaultsKey = "compositorLanguage"
    /// The app's named preference domain beside `UserDefaults.standard`. A sandboxed app's standard
    /// defaults read the container while the named suite writes the host domain; a run from a built
    /// product elsewhere reads the named one. Applying the choice writes both so either launch finds it.
    static var suite: UserDefaults {
        UserDefaults(suiteName: Bundle.main.bundleIdentifier ?? "com.wonderassembly.compositor") ?? .standard
    }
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

    /// Call when the setting changes. The choice enters the preference domains macOS reads at the next
    /// launch; rewriting it at launch instead raced the catalog already loaded.
    func apply() {
        switch self {
        case .system:
            for store in [UserDefaults.standard, Self.suite] { store.removeObject(forKey: "AppleLanguages") }
        case .english:
            for store in [UserDefaults.standard, Self.suite] { store.set(["en", "zh-Hans"], forKey: "AppleLanguages") }
        case .simplifiedChinese:
            for store in [UserDefaults.standard, Self.suite] { store.set(["zh-Hans", "en"], forKey: "AppleLanguages") }
        }
        UserDefaults.standard.synchronize()
        Self.suite.synchronize()
    }
}
