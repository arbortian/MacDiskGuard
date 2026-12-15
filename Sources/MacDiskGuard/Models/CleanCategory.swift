import Foundation
import SwiftUI

enum CleanCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case cachesAndLogs = "缓存与日志"
    case developerXcode = "Xcode 与模拟器"
    case aiAndDesktopApps = "AI IDE 与应用数据"
    case toolchainsAndPackages = "工具链与包管理"
    case systemDataInsights = "系统数据与残留"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .cachesAndLogs: return LSync("缓存与日志", "Caches & Logs")
        case .developerXcode: return LSync("Xcode 与模拟器", "Xcode & Simulators")
        case .aiAndDesktopApps: return LSync("AI IDE 与应用数据", "AI IDEs & App Data")
        case .toolchainsAndPackages: return LSync("工具链与包管理", "Toolchains & Packages")
        case .systemDataInsights: return LSync("系统数据与残留", "System Data & Leftovers")
        }
    }

    var symbolName: String {
        switch self {
        case .cachesAndLogs: return "sparkles"
        case .developerXcode: return "hammer.fill"
        case .aiAndDesktopApps: return "cpu.fill"
        case .toolchainsAndPackages: return "shippingbox.fill"
        case .systemDataInsights: return "internaldrive.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .cachesAndLogs: return .green
        case .developerXcode: return .blue
        case .aiAndDesktopApps: return .purple
        case .toolchainsAndPackages: return .orange
        case .systemDataInsights: return .red
        }
    }

    var subtitle: String {
        switch self {
        case .cachesAndLogs:
            return LSync("系统及应用临时缓存、历史日志，删除后会自动重建", "Temporary app caches and logs that safely regenerate automatically")
        case .developerXcode:
            return LSync("模拟器镜像、设备支持文件、DerivedData 等开发大户", "Simulator runtimes, DeviceSupport symbols, DerivedData, and Archives")
        case .aiAndDesktopApps:
            return LSync("Cursor、Trae、Doubao、Postman 等桌面应用缓存与数据库", "Caches and growing databases from Cursor, VS Code, Trae, Postman, etc.")
        case .toolchainsAndPackages:
            return LSync("npm、Homebrew、PlatformIO、ESP-IDF 等隐藏工具链", "Hidden package caches and embedded toolchains (npm, Homebrew, PlatformIO, ESP-IDF)")
        case .systemDataInsights:
            return LSync("升级迁移残留、离线模型、诊断日志等「系统数据」透视", "macOS upgrade leftovers, diagnostics logs, and MobileAssets inside System Data")
        }
    }
}

enum RiskLevel: String, CaseIterable, Codable, Sendable, Comparable {
    case safe = "安全清理"
    case caution = "建议确认"
    case protected = "受保护/仅展示"

    var localizedTitle: String {
        switch self {
        case .safe: return LSync("安全清理", "Safe")
        case .caution: return LSync("建议确认", "Review")
        case .protected: return LSync("受保护/仅展示", "Protected")
        }
    }

    var sortOrder: Int {
        switch self {
        case .safe: return 0
        case .caution: return 1
        case .protected: return 2
        }
    }

    static func < (lhs: RiskLevel, rhs: RiskLevel) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }

    var badgeColor: Color {
        switch self {
        case .safe: return .green
        case .caution: return .orange
        case .protected: return .secondary
        }
    }

    var symbolName: String {
        switch self {
        case .safe: return "checkmark.shield.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .protected: return "lock.shield.fill"
        }
    }
}

enum CleanAction: Codable, Hashable, Sendable {
    /// 将目标路径整体移入废纸篓
    case trashPath
    /// 保留父目录，仅将目录内子项移入废纸篓
    case trashContents
    /// 需要管理员权限清理的系统/共享路径（执行前弹窗授权）
    case adminDelete
    /// 调用官方安全命令清理（如 simctl / brew / npm）
    case command(executable: String, arguments: [String], displayCommand: String)
    /// 仅展示体检与建议，禁止直接删除
    case inspectOnly
}

struct CleanRule: Identifiable, Sendable {
    let id: String
    let title: String
    let category: CleanCategory
    let risk: RiskLevel
    let action: CleanAction
    let targetPath: String
    /// 若设置，则会按通配前缀在父目录下动态展开匹配（如 Previously Relocated Items*）
    let matchPrefix: String?
    let description: String
    let advice: String
    /// 相关应用的 Bundle ID 或进程名关键词，用于运行态冲突检测
    let relatedAppKeywords: [String]
    /// 是否默认勾选（仅安全项允许默认勾选）
    let defaultSelected: Bool

    init(
        id: String,
        title: String,
        category: CleanCategory,
        risk: RiskLevel,
        action: CleanAction,
        targetPath: String,
        matchPrefix: String? = nil,
        description: String,
        advice: String = "",
        relatedAppKeywords: [String] = [],
        defaultSelected: Bool = false
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.risk = risk
        self.action = action
        self.targetPath = targetPath
        self.matchPrefix = matchPrefix
        self.description = description
        self.advice = advice
        self.relatedAppKeywords = relatedAppKeywords
        self.defaultSelected = defaultSelected && risk == .safe
    }
}

struct CleanItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let category: CleanCategory
    let risk: RiskLevel
    let action: CleanAction
    let paths: [String]
    let sizeBytes: Int64
    let fileCount: Int
    let description: String
    let advice: String
    let runningAppNames: [String]
    var isSelected: Bool

    var canClean: Bool {
        if case .inspectOnly = action { return false }
        return sizeBytes > 0
    }

    var primaryPath: String {
        paths.first ?? ""
    }
}

struct DiskOverview: Sendable {
    let volumeName: String
    let totalBytes: Int64
    let availableBytes: Int64
    let importantAvailableBytes: Int64
    let usedBytes: Int64
    let externalVolumes: [ExternalVolumeInfo]

    var usedRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    var isLowSpace: Bool {
        availableBytes < 25 * 1_000_000_000
    }

    var isCriticalSpace: Bool {
        availableBytes < 15 * 1_000_000_000
    }
}

struct ExternalVolumeInfo: Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let totalBytes: Int64
    let availableBytes: Int64
    let fileSystemFormat: String
    let supportsPosixSymlinks: Bool
}

struct DirectoryNode: Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let sizeBytes: Int64
    let isDirectory: Bool
    let isSymlink: Bool
    let modifiedDate: Date?
}

struct AuditLogEntry: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let title: String
    let paths: [String]
    let freedBytes: Int64
    let isDryRun: Bool
    let succeeded: Bool
    let message: String
}

enum ByteFormatter {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    static func signedString(_ deltaBytes: Int64) -> String {
        if deltaBytes == 0 { return "0 B" }
        let prefix = deltaBytes > 0 ? "+" : "-"
        return prefix + string(abs(deltaBytes))
    }
}
