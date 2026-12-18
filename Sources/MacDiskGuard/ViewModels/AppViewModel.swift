import AppKit
import Foundation

enum SidebarTab: String, CaseIterable, Identifiable, Hashable {
    case dashboard = "磁盘总览"
    case cleaner = "专项清理"
    case appStorage = "应用空间"
    case offload = "外置盘迁移"
    case growthRadar = "增长雷达"
    case explorer = "空间透视"
    case auditLog = "清理日志"

    var id: String { rawValue }

    @MainActor
    var localizedTitle: String {
        switch self {
        case .dashboard: return L("磁盘总览", "Overview")
        case .cleaner: return L("专项清理", "Smart Clean")
        case .appStorage: return L("应用空间", "App Storage")
        case .offload: return L("外置盘迁移", "External Offload")
        case .growthRadar: return L("增长雷达", "Growth Radar")
        case .explorer: return L("空间透视", "Space Explorer")
        case .auditLog: return L("清理日志", "Audit Log")
        }
    }

    var symbolName: String {
        switch self {
        case .dashboard: return "gauge"
        case .cleaner: return "sparkles"
        case .appStorage: return "square.grid.2x2.fill"
        case .offload: return "externaldrive.badge.plus"
        case .growthRadar: return "chart.bar.xaxis"
        case .explorer: return "folder"
        case .auditLog: return "clock"
        }
    }
}

@MainActor
final class AppViewModel: ObservableObject {
    // 导航状态
    @Published var selectedTab: SidebarTab = .dashboard

    // 磁盘概览与权限
    @Published var overview: DiskOverview = DiskUsageService.fetchOverview()
    @Published var hasFullDiskAccess: Bool = DiskUsageService.hasFullDiskAccess()

    // 扫描状态与结果
    @Published var items: [CleanItem] = []
    @Published var isScanning: Bool = false
    @Published var scanProgress: Double = 0
    @Published var scanStatusText: String = L("点击“开始扫描”分析系统数据与可清理空间", "Click \"Start Scan\" to analyze System Data & cleanable caches")
    @Published var lastScanDate: Date?

    // 清理状态
    @Published var isCleaning: Bool = false
    @Published var isDryRun: Bool = false
    @Published var lastCleanBanner: String?

    // 增长雷达
    @Published var snapshots: [DiskSnapshot] = []
    @Published var isCapturingSnapshot: Bool = false
    @Published var selectedBaselineSnapshotID: UUID?

    // 空间透视镜
    @Published var explorerPath: String = (("~/Library" as NSString).expandingTildeInPath)
    @Published var explorerNodes: [DirectoryNode] = []
    @Published var isExplorerLoading: Bool = false

    // 审计日志
    @Published var auditLogs: [AuditLogEntry] = []

    // 外置盘软链迁移
    @Published var offloadItems: [OffloadItem] = []
    @Published var isOffloadScanning: Bool = false
    @Published var isOffloadWorking: Bool = false
    @Published var offloadWorkingText: String = ""
    @Published var selectedExternalVolumePath: String = ""
    @Published var keepOffloadLocalBackup: Bool = true
    @Published var offloadBanner: (succeeded: Bool, message: String)?

    // 应用空间透视
    @Published var appStorageRecords: [AppStorageRecord] = []
    @Published var isAppStorageScanning: Bool = false
    @Published var appStorageScanStatus: String = L("点击“扫描应用”汇总每个 App 的真实总占用", "Click \"Scan Apps\" to aggregate true per-app storage")
    @Published var isAppStorageWorking: Bool = false
    @Published var appStorageBanner: (succeeded: Bool, message: String)?

    private let scanner = ScannerEngine()
    private let executor = CleanerExecutor()
    private let growthTracker = GrowthTracker()
    private let offloadMigrator = OffloadMigrator()
    private let appStorageScanner = AppStorageScanner()
    private var refreshTimer: Timer?

    init() {
        Task {
            await loadPersistedData()
        }
        startDiskRefreshTimer()
    }

    private func startDiskRefreshTimer() {
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDiskOverview()
            }
        }
    }

    func refreshDiskOverview() {
        overview = DiskUsageService.fetchOverview()
        hasFullDiskAccess = DiskUsageService.hasFullDiskAccess()
        if selectedExternalVolumePath.isEmpty || !overview.externalVolumes.contains(where: { $0.path == selectedExternalVolumePath }) {
            // 优先选支持 POSIX 软链且可用空间最大的外置盘（如 APFS 格式外置硬盘）
            let preferred = overview.externalVolumes.first(where: { $0.supportsPosixSymlinks })
                ?? overview.externalVolumes.first
            selectedExternalVolumePath = preferred?.path ?? ""
        }
    }

    func loadPersistedData() async {
        let loadedLogs = await executor.loadAuditLogs()
        let loadedSnapshots = await growthTracker.loadSnapshots()
        self.auditLogs = loadedLogs
        self.snapshots = loadedSnapshots
        if loadedSnapshots.count >= 2 {
            self.selectedBaselineSnapshotID = loadedSnapshots[1].id
        } else {
            self.selectedBaselineSnapshotID = loadedSnapshots.first?.id
        }
    }

    // MARK: - 统计计算
    var totalScannedBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    var safeCleanableBytes: Int64 {
        items.filter { $0.risk == .safe && $0.canClean }.reduce(0) { $0 + $1.sizeBytes }
    }

    var selectedCleanableItems: [CleanItem] {
        items.filter { $0.isSelected && $0.canClean }
    }

    var selectedCleanableBytes: Int64 {
        selectedCleanableItems.reduce(0) { $0 + $1.sizeBytes }
    }

    var totalFreedHistoryBytes: Int64 {
        auditLogs.filter { !$0.isDryRun && $0.succeeded }.reduce(0) { $0 + $1.freedBytes }
    }

    func categoryTotalBytes(_ category: CleanCategory) -> Int64 {
        items.filter { $0.category == category }.reduce(0) { $0 + $1.sizeBytes }
    }

    // MARK: - 语言切换实时刷新
    func refreshLocalizedStrings() {
        let ruleMap = Dictionary(uniqueKeysWithValues: RuleCatalog.allRules().map { ($0.id, $0) })
        for idx in items.indices {
            if let rule = ruleMap[items[idx].id] {
                items[idx] = CleanItem(
                    id: items[idx].id,
                    title: rule.title,
                    category: items[idx].category,
                    risk: items[idx].risk,
                    action: items[idx].action,
                    paths: items[idx].paths,
                    sizeBytes: items[idx].sizeBytes,
                    fileCount: items[idx].fileCount,
                    description: rule.description,
                    advice: rule.advice,
                    runningAppNames: items[idx].runningAppNames,
                    isSelected: items[idx].isSelected
                )
            }
        }
        if !isScanning {
            if items.isEmpty {
                scanStatusText = L("点击“开始扫描”分析系统数据与可清理空间", "Click \"Start Scan\" to analyze System Data & cleanable caches")
            } else {
                scanStatusText = L(
                    "扫描完成，发现 \(items.count) 项占用（合计 \(ByteFormatter.string(totalScannedBytes))）",
                    "Scan complete: found \(items.count) items (\(ByteFormatter.string(totalScannedBytes)) total)"
                )
            }
        }
        if !isAppStorageScanning {
            if appStorageRecords.isEmpty {
                appStorageScanStatus = L("点击“扫描应用”汇总每个 App 的真实总占用", "Click \"Scan Apps\" to aggregate true per-app storage")
            } else {
                appStorageScanStatus = L(
                    "已汇总 \(appStorageRecords.count) 个应用（含 \(orphanAppCount) 个已卸载残留），合计 \(ByteFormatter.string(totalAppStorageBytes))",
                    "Aggregated \(appStorageRecords.count) apps (\(orphanAppCount) uninstalled leftovers), \(ByteFormatter.string(totalAppStorageBytes)) total"
                )
            }
        }
        if !offloadItems.isEmpty && !isOffloadScanning {
            Task { await refreshOffloadItems() }
        }
    }

    // MARK: - 扫描
    func startFullScan() async {
        guard !isScanning else { return }
        isScanning = true
        scanProgress = 0
        scanStatusText = L("正在并发扫描缓存、Xcode、应用数据与系统资产...", "Scanning caches, Xcode, app data & system assets...")
        refreshDiskOverview()

        let rules = RuleCatalog.allRules()
        let runningApps = ScannerEngine.currentRunningAppNames()

        let results = await scanner.scanRules(rules, runningApps: runningApps) { [weak self] done, total, label in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.scanProgress = total > 0 ? Double(done) / Double(total) : 1.0
                self.scanStatusText = L("已扫描 \(done)/\(total)：\(label)", "Scanned \(done)/\(total): \(label)")
            }
        }

        self.items = results
        self.lastScanDate = Date()
        self.isScanning = false
        self.scanProgress = 1.0
        self.scanStatusText = L(
            "扫描完成，发现 \(results.count) 项占用（合计 \(ByteFormatter.string(totalScannedBytes))）",
            "Scan complete: found \(results.count) items (\(ByteFormatter.string(totalScannedBytes)) total)"
        )

        // 如果还没有任何增长快照，首次扫描完成后自动打一个基线快照
        if snapshots.isEmpty {
            await captureGrowthSnapshot()
        }
    }

    // MARK: - 选择控制
    func toggleSelection(for itemID: String) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        guard items[idx].canClean else { return }
        items[idx].isSelected.toggle()
    }

    func selectSafeOnly() {
        for idx in items.indices {
            items[idx].isSelected = (items[idx].risk == .safe && items[idx].canClean && items[idx].runningAppNames.isEmpty)
        }
    }

    func clearSelection() {
        for idx in items.indices {
            items[idx].isSelected = false
        }
    }

    // MARK: - 执行清理
    func executeSelectedClean() async {
        let targets = selectedCleanableItems
        guard !targets.isEmpty, !isCleaning else { return }

        isCleaning = true
        lastCleanBanner = nil
        var freedTotal: Int64 = 0
        var successCount = 0

        for item in targets {
            let log = await executor.clean(item: item, dryRun: isDryRun)
            if log.succeeded {
                freedTotal += log.freedBytes
                successCount += 1
            }
        }

        auditLogs = await executor.loadAuditLogs()
        refreshDiskOverview()
        isCleaning = false

        if isDryRun {
            lastCleanBanner = L(
                "演练完成：共模拟 \(successCount) 项，预计释放 \(ByteFormatter.string(freedTotal))（未改动任何文件）",
                "Dry run complete: simulated \(successCount) item(s), est. \(ByteFormatter.string(freedTotal)) recoverable (no files changed)"
            )
        } else {
            lastCleanBanner = L(
                "清理完成：成功处理 \(successCount)/\(targets.count) 项，释放 \(ByteFormatter.string(freedTotal))",
                "Cleanup complete: processed \(successCount)/\(targets.count) item(s), freed \(ByteFormatter.string(freedTotal))"
            )
            await startFullScan()
        }
    }

    func clearAuditHistory() async {
        await executor.clearAuditLogs()
        auditLogs = []
    }

    // MARK: - 增长雷达
    func captureGrowthSnapshot() async {
        guard !isCapturingSnapshot else { return }
        isCapturingSnapshot = true
        refreshDiskOverview()

        _ = await growthTracker.captureSnapshot(overview: overview)
        snapshots = await growthTracker.loadSnapshots()
        if snapshots.count >= 2 && selectedBaselineSnapshotID == nil {
            selectedBaselineSnapshotID = snapshots[1].id
        } else if snapshots.count == 1 {
            selectedBaselineSnapshotID = snapshots[0].id
        }
        isCapturingSnapshot = false
    }

    var latestSnapshot: DiskSnapshot? {
        snapshots.first
    }

    var baselineSnapshot: DiskSnapshot? {
        if let id = selectedBaselineSnapshotID,
           let match = snapshots.first(where: { $0.id == id }) {
            return match
        }
        return snapshots.dropFirst().first ?? snapshots.first
    }

    var growthDiffs: [GrowthDiffItem] {
        guard let latest = latestSnapshot, let baseline = baselineSnapshot, latest.id != baseline.id else {
            return []
        }
        return GrowthTracker.computeDiff(baseline: baseline, current: latest)
    }

    // MARK: - 空间透视镜
    func loadExplorerDirectory(_ path: String) async {
        let expanded = (path as NSString).expandingTildeInPath
        explorerPath = expanded
        isExplorerLoading = true
        let nodes = await scanner.scanDirectChildren(of: expanded)
        explorerNodes = nodes
        isExplorerLoading = false
    }

    func navigateExplorerUp() async {
        let parent = (explorerPath as NSString).deletingLastPathComponent
        guard !parent.isEmpty, parent != explorerPath else { return }
        await loadExplorerDirectory(parent)
    }

    // MARK: - 外置盘迁移助手
    var selectedExternalVolume: ExternalVolumeInfo? {
        overview.externalVolumes.first(where: { $0.path == selectedExternalVolumePath })
            ?? overview.externalVolumes.first
    }

    var totalLocalOffloadableBytes: Int64 {
        offloadItems.reduce(0) { $0 + $1.localSizeBytes }
    }

    func refreshOffloadItems() async {
        guard !isOffloadScanning else { return }
        isOffloadScanning = true
        refreshDiskOverview()
        let runningApps = ScannerEngine.currentRunningAppNames()
        offloadItems = await offloadMigrator.inspectAll(runningApps: runningApps)
        isOffloadScanning = false
    }

    func addCustomOffloadDirectory() async {
        let panel = NSOpenPanel()
        panel.title = L("选择要迁移到外置盘的大目录", "Choose a large folder to offload to external drive")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path

        // 安全护栏：不允许迁移根目录、/System、/Users、主目录本身或外置盘目录
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let forbidden = ["/", "/System", "/Library", "/Applications", "/Users", home, "\(home)/Library"]
        if forbidden.contains(path) || path.hasPrefix("/Volumes/") || path.hasPrefix("/System/") {
            offloadBanner = (false, L("安全拦截：禁止将系统根目录或外置盘目录加入迁移列表。", "Blocked: cannot offload system root folders or external volume paths."))
            return
        }

        _ = await offloadMigrator.addCustomCandidate(directoryPath: path)
        await refreshOffloadItems()
    }

    func removeCustomOffloadItem(_ item: OffloadItem) async {
        await offloadMigrator.removeCustomCandidate(id: item.id)
        await refreshOffloadItems()
    }

    func migrateOffloadItem(_ item: OffloadItem) async {
        guard let volume = selectedExternalVolume else {
            offloadBanner = (false, L("未检测到已挂载的外置硬盘，请先连接外置盘后重试。", "No mounted external drive detected. Connect a drive and try again."))
            return
        }
        guard !isOffloadWorking else { return }

        isOffloadWorking = true
        offloadWorkingText = L("准备迁移 \(item.title)...", "Preparing to offload \(item.title)...")
        offloadBanner = nil

        let keepBackup = keepOffloadLocalBackup
        let result = await offloadMigrator.migrateToExternal(
            item: item,
            volume: volume,
            keepLocalBackup: keepBackup
        ) { [weak self] text in
            Task { @MainActor [weak self] in
                self?.offloadWorkingText = text
            }
        }

        await executor.recordCustomLog(
            title: L("外置盘迁移：\(result.title)", "External Offload: \(result.title)"),
            paths: [item.localPath],
            freedBytes: result.freedBytes,
            succeeded: result.succeeded,
            message: result.message
        )
        auditLogs = await executor.loadAuditLogs()
        offloadBanner = (result.succeeded, result.message)
        isOffloadWorking = false
        offloadWorkingText = ""
        await refreshOffloadItems()
    }

    func deleteOffloadBackup(_ item: OffloadItem) async {
        guard !isOffloadWorking else { return }
        isOffloadWorking = true
        offloadWorkingText = L("正在删除本地旧备份释放空间...", "Deleting local backup to reclaim space...")

        let result = await offloadMigrator.deleteLocalBackup(item: item)
        await executor.recordCustomLog(
            title: result.title,
            paths: [item.backupPath ?? item.localPath],
            freedBytes: result.freedBytes,
            succeeded: result.succeeded,
            message: result.message
        )
        auditLogs = await executor.loadAuditLogs()
        offloadBanner = (result.succeeded, result.message)
        isOffloadWorking = false
        offloadWorkingText = ""
        await refreshOffloadItems()
    }

    func rollbackOffloadItem(_ item: OffloadItem) async {
        guard !isOffloadWorking else { return }
        isOffloadWorking = true
        offloadWorkingText = L("正在使用本地备份秒级回滚...", "Rolling back instantaneously from local backup...")

        let result = await offloadMigrator.rollbackUsingBackup(item: item)
        await executor.recordCustomLog(
            title: result.title,
            paths: [item.localPath],
            freedBytes: 0,
            succeeded: result.succeeded,
            message: result.message
        )
        auditLogs = await executor.loadAuditLogs()
        offloadBanner = (result.succeeded, result.message)
        isOffloadWorking = false
        offloadWorkingText = ""
        await refreshOffloadItems()
    }

    func restoreOffloadItemToInternal(_ item: OffloadItem, removeExternalCopy: Bool) async {
        guard !isOffloadWorking else { return }
        isOffloadWorking = true
        offloadWorkingText = L("准备迁回内置盘...", "Preparing to restore to internal SSD...")
        refreshDiskOverview()

        let result = await offloadMigrator.restoreToInternal(
            item: item,
            internalAvailableBytes: overview.availableBytes,
            removeExternalCopy: removeExternalCopy
        ) { [weak self] text in
            Task { @MainActor [weak self] in
                self?.offloadWorkingText = text
            }
        }

        await executor.recordCustomLog(
            title: result.title,
            paths: [item.localPath],
            freedBytes: 0,
            succeeded: result.succeeded,
            message: result.message
        )
        auditLogs = await executor.loadAuditLogs()
        offloadBanner = (result.succeeded, result.message)
        isOffloadWorking = false
        offloadWorkingText = ""
        await refreshOffloadItems()
    }

    // MARK: - 应用空间透视与治理
    var totalAppStorageBytes: Int64 {
        appStorageRecords.reduce(0) { $0 + $1.totalBytes }
    }

    var orphanAppCount: Int {
        appStorageRecords.filter { !$0.isInstalled }.count
    }

    func scanAppStorage() async {
        guard !isAppStorageScanning else { return }
        isAppStorageScanning = true
        appStorageScanStatus = L("正在扫描已安装应用与隐藏容器...", "Scanning installed apps & hidden containers...")
        refreshDiskOverview()

        let runningApps = ScannerEngine.currentRunningAppNames()
        let results = await appStorageScanner.scanAllApps(runningApps: runningApps) { [weak self] msg in
            Task { @MainActor [weak self] in
                self?.appStorageScanStatus = msg
            }
        }

        appStorageRecords = results
        isAppStorageScanning = false
        appStorageScanStatus = L(
            "已汇总 \(results.count) 个应用（含 \(orphanAppCount) 个已卸载残留），合计 \(ByteFormatter.string(totalAppStorageBytes))",
            "Aggregated \(results.count) apps (\(orphanAppCount) uninstalled leftovers), \(ByteFormatter.string(totalAppStorageBytes)) total"
        )
    }

    /// 安全清理单个 App 的纯缓存/日志（默认移入废纸篓，不碰聊天记录与配置）
    func cleanAppSafeCaches(_ app: AppStorageRecord) async {
        let targets = app.safeCacheComponents
        guard !targets.isEmpty, !isAppStorageWorking else { return }
        await trashAppComponents(
            title: L("应用缓存清理：\(app.name)", "App Cache Cleanup: \(app.name)"),
            components: targets
        )
    }

    /// 清理已卸载孤儿 App 的残留数据（默认移入废纸篓可恢复）
    func cleanOrphanAppResidue(_ app: AppStorageRecord) async {
        guard !app.isInstalled, !isAppStorageWorking else { return }
        let targets = app.orphanCleanableComponents
        guard !targets.isEmpty else { return }
        await trashAppComponents(
            title: L("清理已卸载残留：\(app.name)", "Clean Uninstalled Leftover: \(app.name)"),
            components: targets
        )
    }

    /// 清理单个安全缓存组件
    func cleanSingleAppComponent(appName: String, component: AppDataComponent) async {
        guard component.isSafeCache, !isAppStorageWorking else { return }
        await trashAppComponents(
            title: "\(appName) · \(component.label)",
            components: [component]
        )
    }

    /// 准备卸载目标列表：去重顶层组件 + 额外扫描 Preferences 与 LaunchAgents
    func prepareUninstallTargets(for app: AppStorageRecord) async -> [AppDataComponent] {
        let base = app.deduplicatedTopLevelComponents
        let extras = await Task.detached { [appStorageScanner] in
            appStorageScanner.discoverExtraUninstallComponents(for: app)
        }.value

        var seenPaths = Set(base.map(\.path))
        var merged = base
        for extra in extras where seenPaths.insert(extra.path).inserted {
            merged.append(extra)
        }
        return merged.sorted { a, b in
            if a.kind == .appBundle && b.kind != .appBundle { return true }
            if a.kind != .appBundle && b.kind == .appBundle { return false }
            return a.sizeBytes > b.sizeBytes
        }
    }

    /// 卸载已安装应用：支持自动退出运行中进程、按用户勾选将 App 本体与关联数据移入废纸篓、root 权限 .app 提权兜底
    func uninstallApp(
        _ app: AppStorageRecord,
        selectedComponents: [AppDataComponent],
        quitIfRunning: Bool
    ) async {
        guard app.canUninstall, !isAppStorageWorking, !selectedComponents.isEmpty else { return }

        isAppStorageWorking = true
        appStorageBanner = nil

        // 1. 如应用正在运行，先尝试温和退出（不强制 kill 以防丢数据）
        if quitIfRunning {
            let terminated = await terminateRunningAppIfNeeded(bundleIdentifier: app.bundleIdentifier)
            if !terminated {
                let msg = L(
                    "「\(app.displayName)」仍在运行中且未能自动退出，请先手动退出应用（⌘Q）后再执行卸载。",
                    "\"\(app.displayName)\" is still running and did not quit automatically. Please quit it (⌘Q) before uninstalling."
                )
                appStorageBanner = (false, msg)
                isAppStorageWorking = false
                return
            }
        }

        let fm = FileManager.default
        var freedTotal: Int64 = 0
        var trashedCount = 0
        var errors: [String] = []
        var paths: [String] = []

        for comp in selectedComponents {
            guard fm.fileExists(atPath: comp.path) else { continue }
            paths.append(comp.path)
            let before = comp.sizeBytes
            let url = URL(fileURLWithPath: comp.path)

            // 卸载 LaunchAgent 前先尽力从 launchd 卸载
            if comp.kind == .launchAgent {
                await bootoutLaunchAgent(plistPath: comp.path)
            }

            do {
                var out: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &out)
                trashedCount += 1
            } catch {
                // 对 root 所有的 /Applications/*.app 提供原生管理员授权移入废纸篓兜底
                if comp.kind == .appBundle && isPermissionError(error) {
                    let adminResult = await moveAppBundleToTrashWithAdmin(path: comp.path)
                    if adminResult.succeeded {
                        trashedCount += 1
                    } else {
                        errors.append("\(url.lastPathComponent): \(adminResult.errorMessage ?? error.localizedDescription)")
                    }
                } else {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }

            let after = fm.fileExists(atPath: comp.path) ? ScannerEngine.measurePath(comp.path).sizeBytes : 0
            freedTotal += max(before - after, 0)
        }

        let appBundleRemoved = app.appBundlePath.map { !fm.fileExists(atPath: $0) } ?? true
        let succeeded = appBundleRemoved && trashedCount > 0 && errors.isEmpty
        let message: String
        if errors.isEmpty {
            message = L(
                "已卸载「\(app.displayName)」并将 \(trashedCount) 项移入废纸篓，释放 \(ByteFormatter.string(freedTotal))（如需后悔可随时从废纸篓还原）。",
                "Uninstalled \"\(app.displayName)\": moved \(trashedCount) item(s) to Trash, freed \(ByteFormatter.string(freedTotal)) (restorable from Trash)."
            )
        } else if trashedCount > 0 {
            message = L(
                "已完成部分卸载（已移入废纸篓 \(trashedCount) 项，释放 \(ByteFormatter.string(freedTotal))），部分受保护项已跳过：\(errors.prefix(2).joined(separator: "; "))",
                "Partially uninstalled (\(trashedCount) item(s) moved to Trash, freed \(ByteFormatter.string(freedTotal))); skipped: \(errors.prefix(2).joined(separator: "; "))"
            )
        } else {
            message = L(
                "卸载失败：\(errors.prefix(2).joined(separator: "; "))",
                "Uninstall failed: \(errors.prefix(2).joined(separator: "; "))"
            )
        }

        await executor.recordCustomLog(
            title: L("卸载应用：\(app.displayName)", "Uninstall App: \(app.displayName)"),
            paths: paths,
            freedBytes: freedTotal,
            succeeded: succeeded || (appBundleRemoved && trashedCount > 0),
            message: message
        )
        auditLogs = await executor.loadAuditLogs()
        appStorageBanner = (succeeded || (appBundleRemoved && trashedCount > 0), message)
        isAppStorageWorking = false
        await scanAppStorage()
    }

    /// 温和退出运行中的应用（最多等待 2.5 秒）
    private func terminateRunningAppIfNeeded(bundleIdentifier: String) async -> Bool {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        if running.isEmpty { return true }
        for proc in running {
            _ = proc.terminate()
        }
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            let stillAlive = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
                .contains { !$0.isTerminated }
            if !stillAlive { return true }
        }
        return false
    }

    private func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && (ns.code == NSFileWriteNoPermissionError || ns.code == NSFileReadNoPermissionError) {
            return true
        }
        if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EACCES) || ns.code == Int(EPERM)) {
            return true
        }
        let msg = error.localizedDescription.lowercased()
        return msg.contains("permission") || msg.contains("权限") || msg.contains("privilege")
    }

    private func bootoutLaunchAgent(plistPath: String) async {
        await Task.detached {
            let uid = getuid()
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["bootout", "gui/\(uid)", plistPath]
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            try? p.run()
            p.waitUntilExit()
        }.value
    }

    /// 安全白名单提权移入废纸篓：仅允许 /Applications/*.app 或 ~/Applications/*.app，绝不执行 rm -rf
    private func moveAppBundleToTrashWithAdmin(path: String) async -> (succeeded: Bool, errorMessage: String?) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let allowedPrefix = path.hasPrefix("/Applications/") || path.hasPrefix("\(home)/Applications/")
        guard allowedPrefix, path.hasSuffix(".app"), !path.contains("..") else {
            return (false, L("路径不在允许的应用目录白名单内。", "Path is outside allowed Applications directories."))
        }

        let baseName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let stamp = Int(Date().timeIntervalSince1970)
        let trashDir = "\(home)/.Trash"
        let dest = "\(trashDir)/\(baseName)-\(stamp).app"

        return await Task.detached {
            func shellQuote(_ s: String) -> String {
                "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
            }
            func appleScriptQuote(_ s: String) -> String {
                s.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
            }

            let cmd = "/bin/mv \(shellQuote(path)) \(shellQuote(dest))"
            let script = "do shell script \"\(appleScriptQuote(cmd))\" with administrator privileges"

            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            let errPipe = Pipe()
            p.standardError = errPipe
            do {
                try p.run()
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    return (true, nil)
                }
                let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (false, err?.isEmpty == false ? err : "Exit code \(p.terminationStatus)")
            } catch {
                return (false, error.localizedDescription)
            }
        }.value
    }

    /// 仅在用户主动点击时打开系统默认浏览器搜索 Bundle ID / 应用名（保持 App 自身 100% 离线）
    func openWebSearch(for app: AppStorageRecord) {
        let queryRaw = app.isInstalled
            ? "\(app.displayName) \(app.bundleIdentifier) macOS app"
            : "\(app.bundleIdentifier) macOS app"
        guard let encoded = queryRaw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/search?q=\(encoded)") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func trashAppComponents(title: String, components: [AppDataComponent]) async {
        isAppStorageWorking = true
        appStorageBanner = nil
        let fm = FileManager.default
        var freedTotal: Int64 = 0
        var trashedCount = 0
        var errors: [String] = []
        var paths: [String] = []

        for comp in components {
            paths.append(comp.path)
            let before = comp.sizeBytes
            let url = URL(fileURLWithPath: comp.path)

            if comp.trashContentsOnly {
                if let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: []) {
                    for child in children {
                        do {
                            var out: NSURL?
                            try fm.trashItem(at: child, resultingItemURL: &out)
                            trashedCount += 1
                        } catch {
                            errors.append("\(child.lastPathComponent): \(error.localizedDescription)")
                        }
                    }
                }
            } else {
                do {
                    var out: NSURL?
                    try fm.trashItem(at: url, resultingItemURL: &out)
                    trashedCount += 1
                } catch {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }

            let after = ScannerEngine.measurePath(comp.path).sizeBytes
            freedTotal += max(before - after, 0)
        }

        let succeeded = trashedCount > 0 || errors.isEmpty
        let message: String
        if errors.isEmpty {
            message = L(
                "已安全移入废纸篓（\(trashedCount) 项），释放 \(ByteFormatter.string(freedTotal))。",
                "Moved \(trashedCount) item(s) to Trash, freed \(ByteFormatter.string(freedTotal))."
            )
        } else if trashedCount > 0 {
            message = L(
                "已移入废纸篓 \(trashedCount) 项（释放 \(ByteFormatter.string(freedTotal))），部分文件被锁定已跳过：\(errors.prefix(2).joined(separator: "; "))",
                "Moved \(trashedCount) item(s) to Trash (freed \(ByteFormatter.string(freedTotal))); skipped locked files: \(errors.prefix(2).joined(separator: "; "))"
            )
        } else {
            message = L(
                "清理失败（建议先退出该应用或授予完全磁盘访问权限）：\(errors.prefix(2).joined(separator: "; "))",
                "Cleanup failed (quit the app or grant Full Disk Access): \(errors.prefix(2).joined(separator: "; "))"
            )
        }

        await executor.recordCustomLog(
            title: title,
            paths: paths,
            freedBytes: freedTotal,
            succeeded: succeeded,
            message: message
        )
        auditLogs = await executor.loadAuditLogs()
        appStorageBanner = (succeeded, message)
        isAppStorageWorking = false
        await scanAppStorage()
    }

    /// 把微信等大媒体目录归档备份到外置盘（仅复制归档，绝不直接删原文件，安全零风险）
    func archiveComponentToExternal(appName: String, component: AppDataComponent) async {
        guard let vol = selectedExternalVolume else {
            appStorageBanner = (false, L("未检测到已挂载的外置硬盘，请先连接外置盘后再归档。", "No mounted external drive detected. Connect a drive first."))
            return
        }
        guard !isAppStorageWorking else { return }

        isAppStorageWorking = true
        appStorageBanner = nil

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let stamp = formatter.string(from: Date())
        let folderName = (component.path as NSString).lastPathComponent
        let destDir = "\(vol.path)/MacOffload/AppArchives/\(appName)-\(folderName)-\(stamp)"

        let result: (Int32, String) = await Task.detached {
            let fm = FileManager.default
            try? fm.createDirectory(atPath: (destDir as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = [component.path, destDir]
            let errPipe = Pipe()
            p.standardError = errPipe
            do {
                try p.run()
                p.waitUntilExit()
                let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                return (p.terminationStatus, err)
            } catch {
                return (-1, error.localizedDescription)
            }
        }.value

        let succeeded = result.0 == 0
        let msg = succeeded
            ? L(
                "已归档备份到外置盘：\(destDir)（原文件完好保留；确认备份无误后可在微信“存储空间管理”中放心清理旧视频/文件）。",
                "Archived to external drive: \(destDir) (originals preserved intact; once verified, clean old media inside the app)."
            )
            : L("归档失败：\(result.1.trimmingCharacters(in: .whitespacesAndNewlines))", "Archive failed: \(result.1.trimmingCharacters(in: .whitespacesAndNewlines))")

        await executor.recordCustomLog(
            title: L("外置盘归档：\(appName) · \(component.label)", "External Archive: \(appName) · \(component.label)"),
            paths: [component.path, destDir],
            freedBytes: 0,
            succeeded: succeeded,
            message: msg
        )
        auditLogs = await executor.loadAuditLogs()
        appStorageBanner = (succeeded, msg)
        isAppStorageWorking = false
    }

    // MARK: - Finder 辅助
    func revealInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func openFullDiskAccessSettings() {
        DiskUsageService.openFullDiskAccessSettings()
    }
}
