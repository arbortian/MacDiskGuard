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
        }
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
}

struct AppStorageRecord: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let bundleIdentifier: String
    let appBundlePath: String?
    let isRunning: Bool
    let isWeChat: Bool
    let components: [AppDataComponent]

    var isInstalled: Bool {
        appBundlePath != nil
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
        // 仅返回顶层非嵌套组件用于清理
        var topPaths: [String] = []
        var result: [AppDataComponent] = []
        for comp in components.sorted(by: { $0.path.count < $1.path.count }) {
            let isChild = topPaths.contains { comp.path.hasPrefix($0 + "/") }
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
