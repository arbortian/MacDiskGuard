import AppKit
import Foundation

struct PathMeasurement: Sendable {
    let sizeBytes: Int64
    let fileCount: Int
}

actor ScannerEngine {
    /// 虚拟或挂载文件系统路径片段，绝对禁止深入遍历（避免 1TB 虚拟盘或模拟器挂载卷导致卡死）
    private static let blockedSubstrings: [String] = [
        "/CoreDevice/DeviceFS",
        "/CoreSimulator/Volumes/",
        "/private/var/run/com.apple.security.cryptexd",
        "/System/Volumes/Data/Volumes/",
        "/.Spotlight-V100",
        "/.fseventsd"
    ]

    nonisolated static func isBlockedPath(_ path: String) -> Bool {
        for fragment in blockedSubstrings {
            if path.contains(fragment) {
                return true
            }
        }
        return false
    }

    /// 计算单个文件或目录的真实磁盘占用（强制单卷边界，不跟随符号链接，避免虚拟挂载卡死）
    nonisolated static func measurePath(_ path: String, maxFiles: Int = 500_000) -> PathMeasurement {
        let fm = FileManager.default
        guard !isBlockedPath(path) else {
            return PathMeasurement(sizeBytes: 0, fileCount: 0)
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else {
            return PathMeasurement(sizeBytes: 0, fileCount: 0)
        }

        let rootURL = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .volumeIdentifierKey,
            .linkCountKey,
            .fileResourceIdentifierKey
        ]

        guard let rootValues = try? rootURL.resourceValues(forKeys: keys) else {
            return PathMeasurement(sizeBytes: 0, fileCount: 0)
        }

        if rootValues.isSymbolicLink == true {
            return PathMeasurement(sizeBytes: 0, fileCount: 0)
        }

        if !isDir.boolValue {
            let size = Int64(
                rootValues.totalFileAllocatedSize
                ?? rootValues.fileAllocatedSize
                ?? rootValues.fileSize
                ?? 0
            )
            return PathMeasurement(sizeBytes: size, fileCount: 1)
        }

        let rootVolumeID = rootValues.volumeIdentifier as? NSObject

        guard let deepEnumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return PathMeasurement(sizeBytes: 0, fileCount: 0)
        }

        var totalBytes: Int64 = 0
        var count = 0
        var seenHardlinks = Set<NSObject>()

        for case let fileURL as URL in deepEnumerator {
            if Task.isCancelled { break }
            let filePath = fileURL.path
            if isBlockedPath(filePath) {
                deepEnumerator.skipDescendants()
                continue
            }

            guard let values = try? fileURL.resourceValues(forKeys: keys) else {
                continue
            }

            if values.isSymbolicLink == true {
                if values.isDirectory == true {
                    deepEnumerator.skipDescendants()
                }
                continue
            }

            // 严格单卷边界检查：一旦跨卷立即停止向下遍历
            if let rootID = rootVolumeID,
               let currentID = values.volumeIdentifier as? NSObject,
               !rootID.isEqual(currentID) {
                deepEnumerator.skipDescendants()
                continue
            }

            if values.isRegularFile == true {
                // 硬链接去重：与 du 一致，避免工具链硬链接二进制重复计算占用
                if let linkCount = values.linkCount, linkCount > 1,
                   let fileID = values.fileResourceIdentifier as? NSObject {
                    if !seenHardlinks.insert(fileID).inserted {
                        continue
                    }
                }
                let allocated = Int64(
                    values.totalFileAllocatedSize
                    ?? values.fileAllocatedSize
                    ?? values.fileSize
                    ?? 0
                )
                totalBytes += allocated
                count += 1
                if count >= maxFiles {
                    break
                }
            }
        }

        return PathMeasurement(sizeBytes: totalBytes, fileCount: count)
    }

    /// 并发扫描全部清理规则
    func scanRules(
        _ rules: [CleanRule],
        runningApps: [String],
        progress: @Sendable @escaping (Int, Int, String) -> Void
    ) async -> [CleanItem] {
        let total = rules.count
        var completed = 0

        return await withTaskGroup(of: (Int, CleanItem?).self) { group in
            for (index, rule) in rules.enumerated() {
                group.addTask {
                    let item = Self.evaluateRule(rule, runningApps: runningApps)
                    return (index, item)
                }
            }

            var indexedResults: [(Int, CleanItem)] = []
            for await (index, maybeItem) in group {
                completed += 1
                let label = maybeItem?.title ?? rules[index].title
                progress(completed, total, label)
                if let item = maybeItem {
                    indexedResults.append((index, item))
                }
            }

            return indexedResults
                .sorted { lhs, rhs in
                    if lhs.1.category != rhs.1.category {
                        return lhs.0 < rhs.0
                    }
                    return lhs.1.sizeBytes > rhs.1.sizeBytes
                }
                .map(\.1)
        }
    }

    nonisolated private static func evaluateRule(_ rule: CleanRule, runningApps: [String]) -> CleanItem? {
        let matchedPaths = resolvePaths(for: rule)
        guard !matchedPaths.isEmpty else { return nil }

        var totalBytes: Int64 = 0
        var totalFiles = 0

        for path in matchedPaths {
            let m = measurePath(path)
            totalBytes += m.sizeBytes
            totalFiles += m.fileCount
        }

        // 小于 100 KB 的条目且不是命令行规则时隐藏，保持界面清爽
        if totalBytes < 100_000 {
            return nil
        }

        let activeApps = matchRunningApps(keywords: rule.relatedAppKeywords, runningApps: runningApps)

        return CleanItem(
            id: rule.id,
            title: rule.title,
            category: rule.category,
            risk: rule.risk,
            action: rule.action,
            paths: matchedPaths,
            sizeBytes: totalBytes,
            fileCount: totalFiles,
            description: rule.description,
            advice: rule.advice,
            runningAppNames: activeApps,
            isSelected: rule.defaultSelected && activeApps.isEmpty
        )
    }

    nonisolated private static func resolvePaths(for rule: CleanRule) -> [String] {
        let fm = FileManager.default
        let expanded = (rule.targetPath as NSString).expandingTildeInPath

        if let prefix = rule.matchPrefix {
            guard let children = try? fm.contentsOfDirectory(atPath: expanded) else {
                return []
            }
            return children
                .filter { $0.hasPrefix(prefix) }
                .map { (expanded as NSString).appendingPathComponent($0) }
                .sorted()
        } else {
            return fm.fileExists(atPath: expanded) ? [expanded] : []
        }
    }

    nonisolated private static func matchRunningApps(keywords: [String], runningApps: [String]) -> [String] {
        guard !keywords.isEmpty else { return [] }
        var matched: [String] = []
        for app in runningApps {
            let lower = app.lowercased()
            if keywords.contains(where: { lower.contains($0.lowercased()) }) {
                if !matched.contains(app) {
                    matched.append(app)
                }
            }
        }
        return matched
    }

    /// 扫描某个目录的直接子项并按真实磁盘占用降序排列（用于「系统数据透视镜」）
    func scanDirectChildren(of directoryPath: String) async -> [DirectoryNode] {
        let fm = FileManager.default
        let expanded = (directoryPath as NSString).expandingTildeInPath
        let dirURL = URL(fileURLWithPath: expanded)

        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .contentModificationDateKey,
            .volumeIdentifierKey
        ]

        guard let children = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: keys,
            options: []
        ) else {
            return []
        }

        let parentVolumeID = (try? dirURL.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject

        return await withTaskGroup(of: DirectoryNode?.self) { group in
            for child in children {
                let childPath = child.path
                if Self.isBlockedPath(childPath) { continue }

                group.addTask {
                    let vals = try? child.resourceValues(forKeys: Set(keys))
                    let isSymlink = vals?.isSymbolicLink ?? false
                    let isDir = vals?.isDirectory ?? false

                    if let pID = parentVolumeID,
                       let cID = vals?.volumeIdentifier as? NSObject,
                       !pID.isEqual(cID) {
                        return DirectoryNode(
                            name: child.lastPathComponent + " (外挂卷)",
                            path: childPath,
                            sizeBytes: 0,
                            isDirectory: isDir,
                            isSymlink: isSymlink,
                            modifiedDate: vals?.contentModificationDate
                        )
                    }

                    let measurement = isSymlink
                        ? PathMeasurement(sizeBytes: 0, fileCount: 0)
                        : Self.measurePath(childPath)

                    return DirectoryNode(
                        name: child.lastPathComponent,
                        path: childPath,
                        sizeBytes: measurement.sizeBytes,
                        isDirectory: isDir,
                        isSymlink: isSymlink,
                        modifiedDate: vals?.contentModificationDate
                    )
                }
            }

            var nodes: [DirectoryNode] = []
            for await node in group {
                if let node {
                    nodes.append(node)
                }
            }
            return nodes.sorted { $0.sizeBytes > $1.sizeBytes }
        }
    }

    /// 采集当前正在运行的普通应用名列表（需在主线程或快照传入）
    @MainActor
    static func currentRunningAppNames() -> [String] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            let name = app.localizedName ?? ""
            let bundle = app.bundleIdentifier ?? ""
            if name.isEmpty && bundle.isEmpty { return nil }
            return name.isEmpty ? bundle : name
        }
    }
}
