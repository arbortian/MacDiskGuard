import Foundation
import Observation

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

@MainActor
@Observable
final class LanguageManager {
    static let shared = LanguageManager()
    private nonisolated static let storageKey = "MacDiskGuard.appLanguage"

    var selection: AppLanguage {
        didSet {
            UserDefaults.standard.set(selection.rawValue, forKey: Self.storageKey)
            Self.syncAtomicFlag(selection)
        }
    }

    private nonisolated(unsafe) static var cachedIsEnglish: Bool = computeIsEnglish(
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
    )

    private init() {
        let saved = AppLanguage(rawValue: UserDefaults.standard.string(forKey: Self.storageKey) ?? "") ?? .system
        self.selection = saved
        Self.syncAtomicFlag(saved)
    }

    var isEnglish: Bool {
        Self.computeIsEnglish(selection)
    }

    nonisolated static var currentIsEnglish: Bool {
        cachedIsEnglish
    }

    private nonisolated static func syncAtomicFlag(_ lang: AppLanguage) {
        cachedIsEnglish = computeIsEnglish(lang)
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

/// SwiftUI 主线程双语助手：自动订阅 LanguageManager.shared 实现界面实时切换
@MainActor
func L(_ zh: String, _ en: String) -> String {
    LanguageManager.shared.isEnglish ? en : zh
}

/// 后台非隔离上下文双语助手（用于 Scanner / RuleCatalog / Executor）
func LSync(_ zh: String, _ en: String) -> String {
    LanguageManager.currentIsEnglish ? en : zh
}
