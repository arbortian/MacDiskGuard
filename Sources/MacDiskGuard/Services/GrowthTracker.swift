import Foundation

actor GrowthTracker {
    private let fileURL: URL

    /// 重点监控的“系统数据”与用户高增长目录
    static let watchedDirectories: [(label: String, path: String)] = [
        ("Application Support", "~/Library/Application Support"),
        ("Cursor 数据", "~/Library/Application Support/Cursor"),
        ("开发者目录 (~/Library/Developer)", "~/Library/Developer"),
        ("Containers 容器", "~/Library/Containers"),
        ("用户缓存 (~/Library/Caches)", "~/Library/Caches"),
        ("用户日志 (~/Library/Logs)", "~/Library/Logs"),
        ("HTTPStorages", "~/Library/HTTPStorages"),
        ("模拟器镜像 (/Library/Developer)", "/Library/Developer"),
        ("系统资产 (AssetsV2)", "/System/Library/AssetsV2"),
        ("系统诊断日志 (/private/var/db/diagnostics)", "/private/var/db/diagnostics"),
        ("系统临时缓存 (/private/var/folders)", "/private/var/folders"),
        ("升级迁移残留 (/Users/Shared)", "/Users/Shared"),
        ("Grok 数据 (~/.grok)", "~/.grok"),
        ("PlatformIO (~/.platformio)", "~/.platformio"),
        ("ESP-IDF (~/.espressif)", "~/.espressif"),
        ("npm 缓存 (~/.npm)", "~/.npm")
    ]

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MacDiskGuard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("snapshots.json")
    }

    func loadSnapshots() -> [DiskSnapshot] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([DiskSnapshot].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.timestamp > $1.timestamp }
    }

    func captureSnapshot(overview: DiskOverview) async -> DiskSnapshot {
        let entries = await withTaskGroup(of: DirectorySnapshotEntry?.self) { group in
            for target in Self.watchedDirectories {
                group.addTask {
                    let expanded = (target.path as NSString).expandingTildeInPath
                    guard FileManager.default.fileExists(atPath: expanded) else { return nil }
                    let m = ScannerEngine.measurePath(expanded)
                    return DirectorySnapshotEntry(
                        path: expanded,
                        label: target.label,
                        sizeBytes: m.sizeBytes
                    )
                }
            }
            var list: [DirectorySnapshotEntry] = []
            for await item in group {
                if let item { list.append(item) }
            }
            return list.sorted { $0.sizeBytes > $1.sizeBytes }
        }

        let snapshot = DiskSnapshot(
            id: UUID(),
            timestamp: Date(),
            diskUsedBytes: overview.usedBytes,
            diskAvailableBytes: overview.availableBytes,
            entries: entries
        )

        var existing = loadSnapshots()
        existing.insert(snapshot, at: 0)
        // 保留最近 60 条快照
        if existing.count > 60 {
            existing = Array(existing.prefix(60))
        }
        if let data = try? JSONEncoder().encode(existing) {
            try? data.write(to: fileURL, options: .atomic)
        }
        return snapshot
    }

    nonisolated static func computeDiff(baseline: DiskSnapshot, current: DiskSnapshot) -> [GrowthDiffItem] {
        let prevMap = Dictionary(uniqueKeysWithValues: baseline.entries.map { ($0.path, $0) })
        let currMap = Dictionary(uniqueKeysWithValues: current.entries.map { ($0.path, $0) })
        let allPaths = Set(prevMap.keys).union(currMap.keys)

        var diffs: [GrowthDiffItem] = []
        for path in allPaths {
            let prev = prevMap[path]
            let curr = currMap[path]
            let label = curr?.label ?? prev?.label ?? (path as NSString).lastPathComponent
            let prevSize = prev?.sizeBytes ?? 0
            let currSize = curr?.sizeBytes ?? 0
            diffs.append(
                GrowthDiffItem(
                    path: path,
                    label: label,
                    previousBytes: prevSize,
                    currentBytes: currSize
                )
            )
        }
        return diffs.sorted { $0.deltaBytes > $1.deltaBytes }
    }
}
