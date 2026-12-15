import AppKit
import SwiftUI

struct AppStorageView: View {
    @Bindable var vm: AppViewModel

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
                    || app.bundleIdentifier.lowercased().contains(q)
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
                        .foregroundStyle(banner.succeeded ? .green : .red)
                    Text(banner.message)
                        .font(.callout)
                    Spacer()
                    Button(L("关闭", "Dismiss")) { vm.appStorageBanner = nil }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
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
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty {
                ContentUnavailableView(
                    L("没有匹配的应用记录", "No Matching Applications"),
                    systemImage: "square.grid.2x2",
                    description: Text(vm.appStorageRecords.isEmpty
                                      ? L("点击右上角「重新扫描」分析各应用真实占用。", "Click \"Rescan\" to analyze true per-app storage.")
                                      : L("尝试切换筛选条件或清空搜索词。", "Try switching filters or clearing the search box."))
                )
            } else {
                HSplitView {
                    appListPane
                        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)

                    if let app = selectedApp {
                        appDetailPane(app)
                            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView(L("请选择左侧应用查看拆解详情", "Select an app to view its breakdown"), systemImage: "sidebar.left")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .task {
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
                    "将把「\(app.name)」的 \(app.safeCacheComponents.count) 项纯缓存/日志（共 \(ByteFormatter.string(app.safeCacheBytes))）移入废纸篓。不会删除 App 本体、登录状态和聊天记录。\(app.isRunning ? "\n\n⚠️ 注意：该应用当前正在运行，建议先退出后再清理。" : "")",
                    "Move \(app.safeCacheComponents.count) safe cache/log item(s) (\(ByteFormatter.string(app.safeCacheBytes))) for \"\(app.name)\" to Trash. App bundle, logins, and user data remain untouched.\(app.isRunning ? "\n\n⚠️ Note: This app is currently running. Quitting it first is recommended." : "")"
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
                Text(L(
                    "检测到「\(app.name)」的 App 本体已不存在，将把其后台残留数据（共 \(ByteFormatter.string(app.totalBytes))）移入废纸篓。若将来还需要恢复，可从废纸篓还原。",
                    "\"\(app.name)\" is no longer installed. Move its leftover data (\(ByteFormatter.string(app.totalBytes))) to Trash? You can still restore it from Trash later."
                ))
            }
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

            TextField(L("搜索 App 名称 / 微信 / Bundle ID...", "Search app name or Bundle ID..."), text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)

            Spacer()

            Text(vm.appStorageScanStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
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
                        Text(app.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)

                        if !app.isInstalled {
                            Text(L("残留", "Orphan"))
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.orange.opacity(0.2), in: Capsule())
                                .foregroundStyle(.orange)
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
                                .foregroundStyle(.green)
                        } else {
                            Text(app.bundleIdentifier)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(L("\(app.components.count) 处目录", "\(app.components.count) locs"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
                HStack(spacing: 16) {
                    appIconView(for: app, size: 56)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(app.name)
                                .font(.title2.bold())
                            if !app.isInstalled {
                                Label(L("App 本体已卸载（孤儿残留）", "App Uninstalled (Orphan Data)"), systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.orange)
                            } else if app.isRunning {
                                Label(L("运行中", "Running"), systemImage: "bolt.fill")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.green.opacity(0.16), in: Capsule())
                                    .foregroundStyle(.green)
                            }
                        }

                        Text(app.bundleIdentifier)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)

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
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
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
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                .controlSize(.small)
                                .disabled(vm.isAppStorageWorking)
                            }

                            if let bundlePath = app.appBundlePath {
                                Button(L("定位 App 本体", "Reveal App")) {
                                    vm.revealInFinder(bundlePath)
                                }
                                .controlSize(.small)
                            }
                        }
                        .padding(.top, 4)
                    }
                    Spacer()
                }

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
                                .foregroundStyle(comp.kind.tintColor)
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
                                        .background(comp.kind.tintColor.opacity(0.15), in: Capsule())
                                        .foregroundStyle(comp.kind.tintColor)

                                    if comp.isSafeCache {
                                        Text(L("可安全清理", "Safe to Clean"))
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.green)
                                    }

                                    Spacer()

                                    Text(ByteFormatter.string(comp.sizeBytes))
                                        .font(.subheadline.bold().monospacedDigit())
                                }

                                Text(comp.path)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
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
                                            Task { await vm.cleanSingleAppComponent(appName: app.name, component: comp) }
                                        }
                                        .font(.caption)
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .disabled(vm.isAppStorageWorking)
                                    }

                                    if comp.isArchivableMedia {
                                        Button(L("归档备份到外置盘", "Archive to External Drive")) {
                                            Task { await vm.archiveComponentToExternal(appName: app.name, component: comp) }
                                        }
                                        .font(.caption)
                                        .buttonStyle(.borderedProminent)
                                        .tint(.teal)
                                        .controlSize(.mini)
                                        .disabled(vm.isAppStorageWorking || vm.selectedExternalVolume == nil)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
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

    private var wechatAdviceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "message.badge.filled.fill")
                    .foregroundStyle(.green)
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
            .foregroundStyle(.orange)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private func summaryMiniCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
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
                        .fill(Color.orange.opacity(0.16))
                    Image(systemName: app.isWeChat ? "message.fill" : "shippingbox.fill")
                        .font(.system(size: size * 0.45))
                        .foregroundStyle(app.isWeChat ? .green : .orange)
                }
                .frame(width: size, height: size)
            }
        }
    }
}
