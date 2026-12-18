import Foundation
import SwiftUI

enum AppDataComponentKind: String, Codable, Hashable, Sendable {
    case appBundle = "App 本体"
    case sandboxContainer = "沙盒容器"
    case groupContainer = "共享容器"
    case applicationSupport = "应用数据"
    case cache = "可清缓存"
    case logs = "运行日志"
    case httpAndState = "网络与状态缓存"
    case wechatMedia = "微信文件/视频"
    case preferences = "偏好设置"
    case launchAgent = "开机自启项"

    var localizedTitle: String {
        switch self {
        case .appBundle: return LSync("App 本体", "App Bundle")
        case .sandboxContainer: return LSync("沙盒容器", "Sandbox Container")
        case .groupContainer: return LSync("共享容器", "Group Container")
        case .applicationSupport: return LSync("应用数据", "App Support")
        case .cache: return LSync("可清缓存", "Safe Cache")
        case .logs: return LSync("运行日志", "Logs")
        case .httpAndState: return LSync("网络与状态缓存", "HTTP & State")
        case .wechatMedia: return LSync("微信文件/视频", "WeChat Media")
        case .preferences: return LSync("偏好设置", "Preferences")
        case .launchAgent: return LSync("开机自启项", "Launch Agent")
        }
    }

    var symbolName: String {
        switch self {
        case .appBundle: return "app.fill"
        case .sandboxContainer: return "shippingbox.fill"
        case .groupContainer: return "square.stack.3d.up.fill"
        case .applicationSupport: return "folder.fill"
        case .cache: return "sparkles"
        case .logs: return "doc.text.fill"
        case .httpAndState: return "network"
        case .wechatMedia: return "message.fill"
        case .preferences: return "slider.horizontal.3"
        case .launchAgent: return "bolt.badge.a"
        }
    }

    var tintColor: Color {
        switch self {
        case .appBundle: return .blue
        case .sandboxContainer: return .indigo
        case .groupContainer: return .purple
        case .applicationSupport: return .orange
        case .cache: return .green
        case .logs: return .mint
        case .httpAndState: return .teal
        case .wechatMedia: return .green
        case .preferences: return .gray
        case .launchAgent: return .pink
        }
    }
}

enum AppRiskTier: String, Codable, Hashable, Sendable {
    case low
    case medium
    case high

    var localizedLabel: String {
        switch self {
        case .low: return LSync("低风险", "Low Risk")
        case .medium: return LSync("中风险 · 含数据", "Medium · User Data")
        case .high: return LSync("高风险 · 谨慎操作", "High Risk · Caution")
        }
    }

    var color: Color {
        switch self {
        case .low: return .green
        case .medium: return .orange
        case .high: return .red
        }
    }

    var symbolName: String {
        switch self {
        case .low: return "checkmark.shield.fill"
        case .medium: return "exclamationmark.shield.fill"
        case .high: return "exclamationmark.octagon.fill"
        }
    }
}

struct AppProfileInfo: Hashable, Sendable {
    let friendlyNameZh: String?
    let friendlyNameEn: String?
    let categoryZh: String
    let categoryEn: String
    let summaryZh: String
    let summaryEn: String
    let riskTier: AppRiskTier
    let warningZh: String?
    let warningEn: String?
    let isRecognized: Bool
    let isSharedVendorDir: Bool
    let version: String?
    let developer: String?
    let sourceLabelZh: String?
    let sourceLabelEn: String?
    let lastUsedDate: Date?
    let lastModifiedDate: Date?
    let subDirectoryHints: [String]

    var localizedCategory: String {
        LSync(categoryZh, categoryEn)
    }

    var localizedSummary: String {
        LSync(summaryZh, summaryEn)
    }

    var localizedWarning: String? {
        guard let zh = warningZh, let en = warningEn else { return nil }
        return LSync(zh, en)
    }

    var localizedSource: String? {
        guard let zh = sourceLabelZh, let en = sourceLabelEn else { return nil }
        return LSync(zh, en)
    }

    func preferredDisplayName(fallback: String) -> String {
        let zh = friendlyNameZh
        let en = friendlyNameEn
        if let zh, let en {
            return LSync(zh, en)
        }
        return zh ?? en ?? fallback
    }

    var formattedLastActivity: String? {
        if let lastUsedDate {
            let days = Calendar.current.dateComponents([.day], from: lastUsedDate, to: Date()).day ?? 0
            if days <= 0 {
                return LSync("今天使用过", "Used today")
            } else if days == 1 {
                return LSync("昨天使用过", "Used yesterday")
            } else if days < 365 {
                return LSync("上次使用：\(days) 天前", "Last used \(days)d ago")
            } else {
                return LSync("超过 1 年未使用", "Unused > 1 year")
            }
        }
        if let lastModifiedDate {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let dateStr = formatter.string(from: lastModifiedDate)
            return LSync("最近修改：\(dateStr)", "Modified: \(dateStr)")
        }
        return nil
    }
}

struct AppDataComponent: Identifiable, Hashable, Sendable {
    var id: String { "\(kind.rawValue)|\(path)" }
    let kind: AppDataComponentKind
    let label: String
    let path: String
    let sizeBytes: Int64
    /// 是否属于删除后会自动重建的安全缓存/日志（不动账号与聊天记录）
    let isSafeCache: Bool
    /// 是否属于仅清子内容而保留父目录
    let trashContentsOnly: Bool
    /// 是否属于微信大文件/视频等适合归档到外置盘的目录
    let isArchivableMedia: Bool
    /// 是否属于共享厂商目录或高风险业务数据（卸载弹窗中默认不勾选）
    let isRiskyOrShared: Bool

    init(
        kind: AppDataComponentKind,
        label: String,
        path: String,
        sizeBytes: Int64,
        isSafeCache: Bool,
        trashContentsOnly: Bool,
        isArchivableMedia: Bool,
        isRiskyOrShared: Bool = false
    ) {
        self.kind = kind
        self.label = label
        self.path = path
        self.sizeBytes = sizeBytes
        self.isSafeCache = isSafeCache
        self.trashContentsOnly = trashContentsOnly
        self.isArchivableMedia = isArchivableMedia
        self.isRiskyOrShared = isRiskyOrShared
    }
}

struct AppStorageRecord: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let bundleIdentifier: String
    let appBundlePath: String?
    let isRunning: Bool
    let isWeChat: Bool
    let components: [AppDataComponent]
    let profile: AppProfileInfo

    var isInstalled: Bool {
        appBundlePath != nil
    }

    var displayName: String {
        profile.preferredDisplayName(fallback: name)
    }

    var isSystemOrSelfProtected: Bool {
        let lowerID = bundleIdentifier.lowercased()
        let selfID = (Bundle.main.bundleIdentifier ?? "com.tianguo.MacDiskGuard").lowercased()
        if lowerID == selfID || lowerID.contains("macdiskguard") {
            return true
        }
        if lowerID.hasPrefix("com.apple.") {
            return true
        }
        if let path = appBundlePath, path.hasPrefix("/System/") {
            return true
        }
        return false
    }

    var canUninstall: Bool {
        isInstalled && !isSystemOrSelfProtected
    }

    var uninstallProtectedReason: String? {
        guard isInstalled else { return nil }
        let lowerID = bundleIdentifier.lowercased()
        let selfID = (Bundle.main.bundleIdentifier ?? "com.tianguo.MacDiskGuard").lowercased()
        if lowerID == selfID || lowerID.contains("macdiskguard") {
            return LSync("无法在应用内卸载 MacDiskGuard 自身。", "MacDiskGuard cannot uninstall itself.")
        }
        if lowerID.hasPrefix("com.apple.") || (appBundlePath?.hasPrefix("/System/") ?? false) {
            return LSync("受 macOS 系统保护的 Apple 内置应用不可卸载。", "Protected Apple system apps cannot be uninstalled.")
        }
        return nil
    }

    var totalBytes: Int64 {
        // 避免父子目录重复计算：若同时存在 Application Support 父目录与其内部 Electron 缓存子目录，不重复加总
        var countedPaths: [String] = []
        let sortedByPathLen = components.sorted { $0.path.count < $1.path.count }
        var sum: Int64 = 0
        for comp in sortedByPathLen {
            let isChildOfCounted = countedPaths.contains { parent in
                comp.path != parent && comp.path.hasPrefix(parent + "/")
            }
            if !isChildOfCounted {
                sum += comp.sizeBytes
                countedPaths.append(comp.path)
            }
        }
        return sum
    }

    var appBundleBytes: Int64 {
        components.filter { $0.kind == .appBundle }.reduce(0) { $0 + $1.sizeBytes }
    }

    var safeCacheBytes: Int64 {
        components.filter { $0.isSafeCache }.reduce(0) { $0 + $1.sizeBytes }
    }

    var dataBytes: Int64 {
        max(totalBytes - appBundleBytes - safeCacheBytes, 0)
    }

    var safeCacheComponents: [AppDataComponent] {
        components.filter { $0.isSafeCache && $0.sizeBytes > 0 }
    }

    var orphanCleanableComponents: [AppDataComponent] {
        guard !isInstalled else { return [] }
        return deduplicatedTopLevelComponents
    }

    /// 去除嵌套子目录（例如 Application Support 与其下 Electron Cache 同时存在时仅保留父项）
    var deduplicatedTopLevelComponents: [AppDataComponent] {
        var topPaths: [String] = []
        var result: [AppDataComponent] = []
        for comp in components.sorted(by: { $0.path.count < $1.path.count }) {
            let isChild = topPaths.contains { comp.path != $0 && comp.path.hasPrefix($0 + "/") }
            if !isChild {
                result.append(comp)
                topPaths.append(comp.path)
            }
        }
        return result
    }

    var componentsSortedBySize: [AppDataComponent] {
        components.sorted { $0.sizeBytes > $1.sizeBytes }
    }
}
