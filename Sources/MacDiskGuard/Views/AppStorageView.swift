import AppKit
import SwiftUI

struct AppStorageView: View {
    @ObservedObject var vm: AppViewModel

    enum FilterMode: String, CaseIterable {
        case all = "全部"
        case installed = "已安装"
        case orphan = "已卸载残留"

        @MainActor
        var localizedTitle: String {
            switch self {
            case .all: return L("全部", "All")
            case .installed: return L("已安装", "Installed")
            case .orphan: return L("已卸载残留", "Leftovers")
            }
        }
    }

    enum SortMode: String, CaseIterable {
        case total = "按总占用"
        case data = "按数据量"
        case cache = "按可清缓存"

        @MainActor
        var localizedTitle: String {
            switch self {
            case .total: return L("按总占用", "Total Size")
            case .data: return L("按数据量", "Data Size")
            case .cache: return L("按可清缓存", "Safe Cache")
            }
        }
    }

    @State private var filterMode: FilterMode = .all
    @State private var sortMode: SortMode = .total
    @State private var searchText: String = ""
    @State private var selectedAppID: String?
    @State private var confirmCleanCacheApp: AppStorageRecord?
    @State private var confirmCleanOrphanApp: AppStorageRecord?

    // 卸载确认弹窗状态
    @State private var uninstallSheetApp: AppStorageRecord?
    @State private var uninstallTargets: [AppDataComponent] = []
    @State private var isPreparingUninstall: Bool = false

    private var filteredApps: [AppStorageRecord] {
        let base = vm.appStorageRecords.filter { app in
            switch filterMode {
            case .all: break
            case .installed: if !app.isInstalled { return false }
            case .orphan: if app.isInstalled { return false }
            }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let hit = app.name.lowercased().contains(q)
                    || app.displayName.lowercased().contains(q)
                    || app.bundleIdentifier.lowercased().contains(q)
                    || app.profile.localizedCategory.lowercased().contains(q)
                    || app.profile.localizedSummary.lowercased().contains(q)
                    || app.components.contains { $0.path.lowercased().contains(q) }
                if !hit { return false }
            }
            return true
        }

        switch sortMode {
        case .total:
            return base.sorted { $0.totalBytes > $1.totalBytes }
        case .data:
            return base.sorted { $0.dataBytes > $1.dataBytes }
        case .cache:
            return base.sorted { $0.safeCacheBytes > $1.safeCacheBytes }
        }
    }

    private var selectedApp: AppStorageRecord? {
        if let id = selectedAppID, let match = filteredApps.first(where: { $0.id == id }) {
            return match
        }
        return filteredApps.first
    }

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider()

            if let banner = vm.appStorageBanner {
                HStack(spacing: 8) {
                    Image(systemName: banner.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .mdForeground(banner.succeeded ? .green : .red)
                    Text(banner.message)
                        .font(.callout)
                    Spacer()
                    Button(L("关闭", "Dismiss")) { vm.appStorageBanner = nil }
                        .buttonStyle(.plain)
                        .mdForeground(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background((banner.succeeded ? Color.green : Color.red).opacity(0.12))
            }

            if vm.isAppStorageScanning && vm.appStorageRecords.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(vm.appStorageScanStatus)
                        .font(.callout)
                        .mdForeground(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty {
                MDEmptyState(
                    title: L("没有匹配的应用记录", "No Matching Applications"),
                    systemImage: "square.grid.2x2",
                    description: vm.appStorageRecords.isEmpty
                        ? L("点击右上角「重新扫描」分析各应用真实占用。", "Click \"Rescan\" to analyze true per-app storage.")
                        : L("尝试切换筛选条件或清空搜索词。", "Try switching filters or clearing the search box.")
                )
            } else {
                HSplitView {
                    appListPane
                        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)

                    if let app = selectedApp {
                        appDetailPane(app)
                            .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        MDEmptyState(
                            title: L("请选择左侧应用查看拆解详情", "Select an app to view its breakdown"),
                            systemImage: "sidebar.left"
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .mdTask {
            if vm.appStorageRecords.isEmpty {
                await vm.scanAppStorage()
            }
        }
        .alert(L("确认仅清理缓存与日志？", "Clean Safe Caches & Logs Only?"), isPresented: Binding(
            get: { confirmCleanCacheApp != nil },
            set: { if !$0 { confirmCleanCacheApp = nil } }
        )) {
            Button(L("取消", "Cancel"), role: .cancel) { confirmCleanCacheApp = nil }
            Button(L("移入废纸篓", "Move to Trash"), role: .destructive) {
                if let app = confirmCleanCacheApp {
                    confirmCleanCacheApp = nil
                    Task { await vm.cleanAppSafeCaches(app) }
                }
            }
        } message: {
            if let app = confirmCleanCacheApp {
                Text(L(
                    "将把「\(app.displayName)」的 \(app.safeCacheComponents.count) 项纯缓存/日志（共 \(ByteFormatter.string(app.safeCacheBytes))）移入废纸篓。不会删除 App 本体、登录状态和聊天记录。\(app.isRunning ? "\n\n⚠️ 注意：该应用当前正在运行，建议先退出后再清理。" : "")",
                    "Move \(app.safeCacheComponents.count) safe cache/log item(s) (\(ByteFormatter.string(app.safeCacheBytes))) for \"\(app.displayName)\" to Trash. App bundle, logins, and user data remain untouched.\(app.isRunning ? "\n\n⚠️ Note: This app is currently running. Quitting it first is recommended." : "")"
                ))
            }
        }
        .alert(L("确认清理已卸载应用残留？", "Remove Uninstalled App Leftovers?"), isPresented: Binding(
            get: { confirmCleanOrphanApp != nil },
            set: { if !$0 { confirmCleanOrphanApp = nil } }
        )) {
            Button(L("取消", "Cancel"), role: .cancel) { confirmCleanOrphanApp = nil }
            Button(L("全部移入废纸篓", "Move All to Trash"), role: .destructive) {
                if let app = confirmCleanOrphanApp {
                    confirmCleanOrphanApp = nil
                    Task { await vm.cleanOrphanAppResidue(app) }
                }
            }
        } message: {
            if let app = confirmCleanOrphanApp {
                let extraWarn = app.profile.isSharedVendorDir
                    ? L("\n\n⚠️ 高风险提示：该目录可能被同厂商其他软件共用，建议先在 Finder 中确认内容！", "\n\n⚠️ High-risk warning: This folder may be shared by other apps from the same vendor. Check in Finder first!")
                    : ""
                Text(L(
                    "检测到「\(app.displayName)」的 App 本体已不存在，将把其后台残留数据（共 \(ByteFormatter.string(app.totalBytes))）移入废纸篓。若将来还需要恢复，可从废纸篓还原。\(extraWarn)",
                    "\"\(app.displayName)\" is no longer installed. Move its leftover data (\(ByteFormatter.string(app.totalBytes))) to Trash? You can still restore it from Trash later.\(extraWarn)"
                ))
            }
        }
        .sheet(item: $uninstallSheetApp) { app in
            UninstallAppSheet(
                app: app,
                targets: uninstallTargets,
                isLoading: isPreparingUninstall,
                onCancel: {
                    uninstallSheetApp = nil
                    uninstallTargets = []
                },
                onConfirm: { selected, quitRunning in
                    uninstallSheetApp = nil
                    uninstallTargets = []
                    Task {
                        await vm.uninstallApp(app, selectedComponents: selected, quitIfRunning: quitRunning)
                    }
                }
            )
        }
    }

    private func beginUninstall(_ app: AppStorageRecord) {
        guard app.canUninstall else { return }
        uninstallTargets = app.deduplicatedTopLevelComponents
        isPreparingUninstall = true
        uninstallSheetApp = app
        Task {
            let fullTargets = await vm.prepareUninstallTargets(for: app)
            uninstallTargets = fullTargets
            isPreparingUninstall = false
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 10) {
            Picker(L("筛选", "Filter"), selection: $filterMode) {
                ForEach(FilterMode.allCases, id: \.self) { mode in
                    Text(mode.localizedTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 225)

            Picker(L("排序", "Sort"), selection: $sortMode) {
                ForEach(SortMode.allCases, id: \.self) { mode in
                    Text(mode.localizedTitle).tag(mode)
                }
            }
            .frame(width: 135)

            TextField(L("搜索 App 名称 / 微信 / 分类 / Bundle ID...", "Search app, category, or Bundle ID..."), text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 250)

            Spacer()

            Text(vm.appStorageScanStatus)
                .font(.caption)
                .mdForeground(.secondary)
                .lineLimit(1)

            Button {
                Task { await vm.scanAppStorage() }
            } label: {
                if vm.isAppStorageScanning {
                    ProgressView().controlSize(.small)
                } else {
                    Label(L("重新扫描", "Rescan"), systemImage: "arrow.clockwise")
                }
            }
            .controlSize(.small)
            .disabled(vm.isAppStorageScanning || vm.isAppStorageWorking)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var appListPane: some View {
        let maxBytes = max(filteredApps.first?.totalBytes ?? 1, 1)

        return List(filteredApps, selection: $selectedAppID) { app in
            HStack(spacing: 10) {
                appIconView(for: app, size: 34)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(app.displayName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)

                        if !app.isInstalled {
                            Text(app.profile.isSharedVendorDir ? L("共享", "Shared") : L("残留", "Orphan"))
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .mdFillBackground((app.profile.isSharedVendorDir ? Color.red : Color.orange).opacity(0.2), in: Capsule())
                                .mdForeground(app.profile.isSharedVendorDir ? .red : .orange)
                        } else if app.isRunning {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 6, height: 6)
                                .help(L("正在运行", "Running"))
                        }

                        Spacer()

                        Text(ByteFormatter.string(app.totalBytes))
                            .font(.subheadline.bold().monospacedDigit())
                    }

                    GeometryReader { geo in
                        let ratio = min(CGFloat(app.totalBytes) / CGFloat(maxBytes), 1.0)
                        let barWidth = max(8, geo.size.width * ratio)
                        let total = max(Double(app.totalBytes), 1)
                        let bundleW = barWidth * CGFloat(Double(app.appBundleBytes) / total)
                        let dataW = barWidth * CGFloat(Double(app.dataBytes) / total)
                        let cacheW = max(0, barWidth - bundleW - dataW)

                        HStack(spacing: 0) {
                            Rectangle().fill(Color.blue.opacity(0.75)).frame(width: bundleW)
                            Rectangle().fill(Color.orange.opacity(0.8)).frame(width: dataW)
                            Rectangle().fill(Color.green.opacity(0.85)).frame(width: cacheW)
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 5)

                    HStack(spacing: 8) {
                        if app.safeCacheBytes > 1_000_000 {
                            Text(L("可清缓存 \(ByteFormatter.string(app.safeCacheBytes))", "Cache \(ByteFormatter.string(app.safeCacheBytes))"))
                                .font(.caption2.monospacedDigit())
                                .mdForeground(.green)
                        } else {
                            Text(app.bundleIdentifier)
                                .font(.caption2)
                                .mdForeground(.mdTertiary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(L("\(app.components.count) 处目录", "\(app.components.count) locs"))
                            .font(.caption2)
                            .mdForeground(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
            .tag(app.id)
        }
        .listStyle(.inset)
    }

    private func appDetailPane(_ app: AppStorageRecord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    appIconView(for: app, size: 56)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(app.displayName)
                                .font(.title2.bold())
                            if !app.isInstalled {
                                Label(
                                    app.profile.isSharedVendorDir
                                        ? L("厂商共享目录（请先核对）", "Shared Vendor Folder (Check First)")
                                        : L("App 本体已卸载（孤儿残留）", "App Uninstalled (Orphan Data)"),
                                    systemImage: "exclamationmark.triangle.fill"
                                )
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .mdFillBackground((app.profile.isSharedVendorDir ? Color.red : Color.orange).opacity(0.18), in: Capsule())
                                .mdForeground(app.profile.isSharedVendorDir ? .red : .orange)
                            } else if app.isRunning {
                                Label(L("运行中", "Running"), systemImage: "bolt.fill")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .mdFillBackground(Color.green.opacity(0.16), in: Capsule())
                                    .mdForeground(.green)
                            }
                        }

                        // Bundle ID + 版本号 + 上次使用/修改时间
                        HStack(spacing: 8) {
                            Text(app.bundleIdentifier)
                                .font(.caption.monospaced())
                                .mdForeground(.secondary)
                                .textSelection(.enabled)

                            if let ver = app.profile.version, !ver.isEmpty {
                                Text("· v\(ver)")
                                    .font(.caption.monospacedDigit())
                                    .mdForeground(.secondary)
                            }

                            if let activity = app.profile.formattedLastActivity {
                                Text("· \(activity)")
                                    .font(.caption)
                                    .mdForeground(.secondary)
                            }
                        }

                        HStack(spacing: 10) {
                            if app.safeCacheBytes > 0 {
                                Button {
                                    confirmCleanCacheApp = app
                                } label: {
                                    Label(
                                        L("一键清理缓存（\(ByteFormatter.string(app.safeCacheBytes))）", "Clean Cache (\(ByteFormatter.string(app.safeCacheBytes)))"),
                                        systemImage: "sparkles"
                                    )
                                }
                                .mdBorderedProminent()
                                .mdTint(.green)
                                .controlSize(.small)
                                .disabled(vm.isAppStorageWorking)
                            }

                            if !app.isInstalled {
                                Button(role: .destructive) {
                                    confirmCleanOrphanApp = app
                                } label: {
                                    Label(
                                        L("清理全部残留（\(ByteFormatter.string(app.totalBytes))）", "Remove Leftovers (\(ByteFormatter.string(app.totalBytes)))"),
                                        systemImage: "trash"
                                    )
                                }
                                .mdBorderedProminent()
                                .mdTint(app.profile.isSharedVendorDir ? .red : .orange)
                                .controlSize(.small)
                                .disabled(vm.isAppStorageWorking)
                            }

                            if let bundlePath = app.appBundlePath {
                                Button(L("定位 App 本体", "Reveal App")) {
                                    vm.revealInFinder(bundlePath)
                                }
                                .controlSize(.small)

                                Button(role: .destructive) {
                                    beginUninstall(app)
                                } label: {
                                    Label(L("卸载应用", "Uninstall"), systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                                .mdTint(.red)
                                .controlSize(.small)
                                .disabled(!app.canUninstall || vm.isAppStorageWorking)
                                .help(app.uninstallProtectedReason ?? L("将 App 本体与勾选的关联数据安全移入废纸篓", "Move app bundle and selected data safely to Trash"))
                            }
                        }
                        .padding(.top, 4)
                    }
                    Spacer()
                }

                // 应用简介与风险评估卡片
                appProfileCard(app)

                HStack(spacing: 12) {
                    summaryMiniCard(title: L("真实总占用", "True Total"), value: ByteFormatter.string(app.totalBytes), color: .primary)
                    summaryMiniCard(title: L("App 本体", "App Bundle"), value: ByteFormatter.string(app.appBundleBytes), color: .blue)
                    summaryMiniCard(title: L("容器与业务数据", "Containers & Data"), value: ByteFormatter.string(app.dataBytes), color: .orange)
                    summaryMiniCard(title: L("安全可清缓存", "Safe Cache"), value: ByteFormatter.string(app.safeCacheBytes), color: .green)
                }

                if app.isWeChat {
                    wechatAdviceCard
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(L("关联目录拆解明细（共 \(app.components.count) 项）", "Associated Storage Locations (\(app.components.count))"))
                        .font(.headline)

                    ForEach(app.componentsSortedBySize) { comp in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: comp.kind.symbolName)
                                .mdForeground(comp.kind.tintColor)
                                .font(.title3)
                                .frame(width: 24)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(comp.label)
                                        .font(.subheadline.weight(.semibold))

                                    Text(comp.kind.localizedTitle)
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .mdFillBackground(comp.kind.tintColor.opacity(0.15), in: Capsule())
                                        .mdForeground(comp.kind.tintColor)

                                    if comp.isSafeCache {
                                        Text(L("可安全清理", "Safe to Clean"))
                                            .font(.caption2.weight(.medium))
                                            .mdForeground(.green)
                                    }

                                    Spacer()

                                    Text(ByteFormatter.string(comp.sizeBytes))
                                        .font(.subheadline.bold().monospacedDigit())
                                }

                                Text(comp.path)
                                    .font(.caption2.monospaced())
                                    .mdForeground(.secondary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)

                                HStack(spacing: 10) {
                                    Button(L("在 Finder 中打开", "Reveal in Finder")) {
                                        vm.revealInFinder(comp.path)
                                    }
                                    .font(.caption)
                                    .buttonStyle(.link)

                                    if comp.isSafeCache {
                                        Button(L("移入废纸篓", "Move to Trash")) {
                                            Task { await vm.cleanSingleAppComponent(appName: app.displayName, component: comp) }
                                        }
                                        .font(.caption)
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .disabled(vm.isAppStorageWorking)
                                    }

                                    if comp.isArchivableMedia {
                                        Button(L("归档备份到外置盘", "Archive to External Drive")) {
                                            Task { await vm.archiveComponentToExternal(appName: app.displayName, component: comp) }
                                        }
                                        .font(.caption)
                                        .mdBorderedProminent()
                                        .mdTint(.teal)
                                        .controlSize(.mini)
                                        .disabled(vm.isAppStorageWorking || vm.selectedExternalVolume == nil)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                        .padding(12)
                        .mdFillBackground(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                        )
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: - 应用简介卡片
    private func appProfileCard(_ app: AppStorageRecord) -> some View {
        let profile = app.profile

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: profile.isRecognized ? "info.circle.fill" : "questionmark.circle.fill")
                    .mdForeground(profile.isRecognized ? .blue : .orange)
                Text(L("应用简介", "About This App"))
                    .font(.subheadline.bold())

                Text(profile.localizedCategory)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .mdFillBackground(Color.blue.opacity(0.14), in: Capsule())
                    .mdForeground(.blue)

                Label(profile.riskTier.localizedLabel, systemImage: profile.riskTier.symbolName)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .mdFillBackground(profile.riskTier.color.opacity(0.15), in: Capsule())
                    .mdForeground(profile.riskTier.color)

                if let src = profile.localizedSource {
                    Text(src)
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .mdFillBackground(Color.secondary.opacity(0.14), in: Capsule())
                        .mdForeground(.secondary)
                }

                Spacer()

                Button {
                    vm.openWebSearch(for: app)
                } label: {
                    Label(L("联网查询", "Look Up"), systemImage: "safari")
                        .font(.caption)
                }
                .buttonStyle(.link)
                .help(L("用默认浏览器搜索此 Bundle ID 核实用途（App 本身不自动联网）", "Search this Bundle ID in your browser (App stays 100% offline)"))
            }

            Text(profile.localizedSummary)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)

            if !profile.subDirectoryHints.isEmpty {
                HStack(spacing: 6) {
                    Text(L("检测到内部子项：", "Subfolders detected:"))
                        .font(.caption)
                        .mdForeground(.secondary)
                    ForEach(profile.subDirectoryHints.prefix(5), id: \.self) { hint in
                        Text(hint)
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .mdFillBackground(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }

            if let warning = profile.localizedWarning {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .mdForeground(profile.riskTier == .high ? .red : .orange)
                        .padding(.top, 1)
                    Text(warning)
                        .font(.caption)
                        .mdForeground(profile.riskTier == .high ? .red : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .mdFillBackground((profile.riskTier == .high ? Color.red : Color.orange).opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            if let dev = profile.developer, !dev.isEmpty {
                Text(dev)
                    .font(.caption2)
                    .mdForeground(.mdTertiary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mdMaterialBackground(in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(profile.riskTier == .high ? Color.red.opacity(0.28) : Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private var wechatAdviceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "message.badge.filled.fill")
                    .mdForeground(.green)
                Text(L("微信空间专项治理建议（防丢聊天记录 & 防沙盒报错）", "WeChat Storage Safety Guide (Preserve Chat History & Sandbox)"))
                    .font(.subheadline.bold())
            }
            Text(L(
                "1. 先保底清缓存：点上方「一键清理缓存」或在微信「设置 → 通用 → 存储空间管理」清理缓存与小程序，绝不删文字聊天记录。",
                "1. Clean caches first: Use \"Clean Cache\" above or WeChat Settings → General → Storage to clear caches & Mini Programs without losing chats."
            ))
            .font(.caption)
            Text(L(
                "2. 历史大视频/文件：点击下方对应目录的「归档备份到外置盘」备份至外置 APFS 硬盘后，再在微信“存储空间管理”按群聊勾选清理原视频和文件。",
                "2. Large videos & files: Click \"Archive to External Drive\" below to safely back them up first, then prune old media inside WeChat."
            ))
            .font(.caption)
            Text(L(
                "3. ⚠️ 避坑提醒：App Store 沙盒版微信受 macOS Sandbox 限制，不要直接将整个 Containers/com.tencent.xinWeChat 软链接到外置盘，否则可能导致无法打开。",
                "3. ⚠️ Sandbox Warning: Never symlink the entire Mac App Store WeChat container to an external drive, as macOS Sandbox may block launch."
            ))
            .font(.caption)
            .mdForeground(.orange)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mdFillBackground(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private func summaryMiniCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .mdForeground(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
                .mdForeground(color)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mdMaterialBackground(in: RoundedRectangle(cornerRadius: 10))
    }

    private func appIconView(for app: AppStorageRecord, size: CGFloat) -> some View {
        Group {
            if let path = app.appBundlePath, FileManager.default.fileExists(atPath: path) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.22)
                        .fill((app.profile.isSharedVendorDir ? Color.red : Color.orange).opacity(0.16))
                    Image(systemName: app.isWeChat ? "message.fill" : (app.profile.isSharedVendorDir ? "folder.badge.questionmark" : "shippingbox.fill"))
                        .font(.system(size: size * 0.45))
                        .mdForeground(app.isWeChat ? .green : (app.profile.isSharedVendorDir ? .red : .orange))
                }
                .frame(width: size, height: size)
            }
        }
    }
}

// MARK: - 卸载应用明细确认弹窗（Sheet）
private struct UninstallAppSheet: View {
    let app: AppStorageRecord
    let targets: [AppDataComponent]
    let isLoading: Bool
    let onCancel: () -> Void
    let onConfirm: ([AppDataComponent], Bool) -> Void

    @State private var selectedIDs: Set<String> = []
    @State private var hasInitializedSelection = false
    @State private var quitIfRunning: Bool = true

    private var selectedComponents: [AppDataComponent] {
        targets.filter { $0.kind == .appBundle || selectedIDs.contains($0.id) }
    }

    private var totalSelectedBytes: Int64 {
        selectedComponents.reduce(0) { $0 + $1.sizeBytes }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部标题与简介
            HStack(spacing: 12) {
                if let path = app.appBundlePath, FileManager.default.fileExists(atPath: path) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 44, height: 44)
                } else {
                    Image(systemName: "trash.circle.fill")
                        .font(.system(size: 36))
                        .mdForeground(.red)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L("卸载「\(app.displayName)」", "Uninstall \"\(app.displayName)\""))
                        .font(.title3.bold())
                    Text(app.bundleIdentifier)
                        .font(.caption.monospaced())
                        .mdForeground(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(L("预计释放", "Will Free"))
                        .font(.caption2)
                        .mdForeground(.secondary)
                    Text(ByteFormatter.string(totalSelectedBytes))
                        .font(.headline.monospacedDigit())
                        .mdForeground(.red)
                }
            }

            // 简要介绍与风险提示
            VStack(alignment: .leading, spacing: 6) {
                Text(app.profile.localizedSummary)
                    .font(.caption)
                    .mdForeground(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let warning = app.profile.localizedWarning {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .mdForeground(app.profile.riskTier == .high ? .red : .orange)
                        Text(warning)
                            .font(.caption)
                            .mdForeground(app.profile.riskTier == .high ? .red : .orange)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mdFillBackground(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

            // 运行态检测横幅
            if app.isRunning {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.circle.fill")
                        .mdForeground(.orange)
                    Toggle(
                        L("检测到应用正在运行，卸载前先自动温和退出（推荐）", "App is currently running — quit gracefully before uninstalling (recommended)"),
                        isOn: $quitIfRunning
                    )
                    .font(.caption.weight(.medium))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .mdFillBackground(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // 快捷选择行
            HStack {
                Text(L("选择要一并移入废纸篓的项目（共 \(targets.count) 项）", "Select items to move to Trash (\(targets.count))"))
                    .font(.subheadline.weight(.semibold))
                if isLoading {
                    ProgressView().controlSize(.mini)
                }
                Spacer()
                Button(L("全选", "Select All")) {
                    selectedIDs = Set(targets.map(\.id))
                }
                .controlSize(.mini)
                Button(L("仅卸本体与缓存", "App & Caches Only")) {
                    selectedIDs = Set(targets.filter {
                        $0.kind == .appBundle || $0.isSafeCache || $0.kind == .preferences || $0.kind == .launchAgent
                    }.map(\.id))
                }
                .controlSize(.mini)
            }

            // 项目勾选列表
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(targets) { comp in
                        let isBundle = comp.kind == .appBundle
                        let isChecked = isBundle || selectedIDs.contains(comp.id)

                        HStack(alignment: .top, spacing: 10) {
                            Button {
                                guard !isBundle else { return }
                                if selectedIDs.contains(comp.id) {
                                    selectedIDs.remove(comp.id)
                                } else {
                                    selectedIDs.insert(comp.id)
                                }
                            } label: {
                                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                                    .font(.title3)
                                    .mdForeground(isBundle ? .blue : (isChecked ? .red : .secondary))
                            }
                            .buttonStyle(.plain)
                            .disabled(isBundle)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(comp.label)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)

                                    Text(comp.kind.localizedTitle)
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .mdFillBackground(comp.kind.tintColor.opacity(0.14), in: Capsule())
                                        .mdForeground(comp.kind.tintColor)

                                    if isBundle {
                                        Text(L("必选", "Required"))
                                            .font(.caption2)
                                            .mdForeground(.secondary)
                                    } else if comp.isRiskyOrShared {
                                        Text(L("高风险/默认保留", "Risky · Kept by default"))
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .mdFillBackground(Color.orange.opacity(0.18), in: Capsule())
                                            .mdForeground(.orange)
                                    }

                                    Spacer()

                                    Text(ByteFormatter.string(comp.sizeBytes))
                                        .font(.subheadline.bold().monospacedDigit())
                                }

                                Text(comp.path)
                                    .font(.caption2.monospaced())
                                    .mdForeground(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .mdFillBackground(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .frame(maxHeight: 240)

            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .mdForeground(.green)
                Text(L("所有勾选文件均移入 macOS 废纸篓（不直接永久删除），若发现误删可随时还原。", "All selected items are moved to macOS Trash (not permanently erased) and can be restored anytime."))
                    .font(.caption)
                    .mdForeground(.secondary)
            }

            HStack {
                Spacer()
                Button(L("取消", "Cancel"), role: .cancel, action: onCancel)
                Button(role: .destructive) {
                    onConfirm(selectedComponents, quitIfRunning)
                } label: {
                    Text(L("移入废纸篓卸载（\(ByteFormatter.string(totalSelectedBytes))）", "Uninstall to Trash (\(ByteFormatter.string(totalSelectedBytes)))"))
                }
                .mdBorderedProminent()
                .mdTint(.red)
                .disabled(selectedComponents.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            syncDefaultSelection()
        }
        .onChange(of: targets) { _ in
            syncDefaultSelection()
        }
    }

    private func syncDefaultSelection() {
        if !hasInitializedSelection {
            selectedIDs = Set(targets.filter { !$0.isRiskyOrShared }.map(\.id))
            hasInitializedSelection = true
        } else {
            // 额外扫描出的 Preferences / LaunchAgents 默认勾选
            for comp in targets where (comp.kind == .preferences || comp.kind == .launchAgent) && !comp.isRiskyOrShared {
                selectedIDs.insert(comp.id)
            }
        }
    }
}
