import Foundation

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case english = "en"

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .system: return "Auto / 跟随系统"
        case .zhHans: return "简体中文"
        case .english: return "English"
        }
    }
}

private enum LanguageCache {
    static let lock = NSLock()
    static var isEnglish: Bool = false
}

@MainActor
final class LanguageManager: ObservableObject {
    static let shared = LanguageManager()
    private static let storageKey = "MacDiskGuard.appLanguage"

    @Published var selection: AppLanguage {
        didSet {
            UserDefaults.standard.set(selection.rawValue, forKey: Self.storageKey)
            Self.syncAtomicFlag(selection)
        }
    }

    private init() {
        let saved = AppLanguage(rawValue: UserDefaults.standard.string(forKey: Self.storageKey) ?? "") ?? .system
        self.selection = saved
        Self.syncAtomicFlag(saved)
    }

    var isEnglish: Bool {
        Self.computeIsEnglish(selection)
    }

    nonisolated static var currentIsEnglish: Bool {
        LanguageCache.lock.lock()
        defer { LanguageCache.lock.unlock() }
        return LanguageCache.isEnglish
    }

    private nonisolated static func syncAtomicFlag(_ lang: AppLanguage) {
        let value = computeIsEnglish(lang)
        LanguageCache.lock.lock()
        LanguageCache.isEnglish = value
        LanguageCache.lock.unlock()
    }

    private nonisolated static func computeIsEnglish(_ lang: AppLanguage) -> Bool {
        switch lang {
        case .english:
            return true
        case .zhHans:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return !preferred.lowercased().hasPrefix("zh")
        }
    }
}

/// SwiftUI 主线程双语助手：界面需观察 LanguageManager 才会随语言切换刷新
@MainActor
func L(_ zh: String, _ en: String) -> String {
    LanguageManager.shared.isEnglish ? en : zh
}

/// 后台非隔离上下文双语助手（用于 Scanner / RuleCatalog / Executor）
func LSync(_ zh: String, _ en: String) -> String {
    LanguageManager.currentIsEnglish ? en : zh
}
