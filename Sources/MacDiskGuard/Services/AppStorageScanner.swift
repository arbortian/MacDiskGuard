import Foundation

actor AppStorageScanner {
    private struct InstalledAppMeta: Sendable {
        let name: String
        let bundleID: String
        let executableName: String
        let appPath: String
        let matchTokens: Set<String>
        let profile: AppProfileInfo
    }

    /// 常见应用文件夹别名映射（用于关联不同命名的 Application Support / Caches 目录）
    private static let knownAliases: [String: [String]] = [
        "com.tencent.xinwechat": ["wechat", "微信", "xinwechat", "com.tencent.xinwechat"],
        "com.todesktop.230313mzl4w4u92": ["cursor", "com.todesktop.230313mzl4w4u92"],
        "com.microsoft.vscode": ["code", "vscode", "visual studio code", "com.microsoft.vscode"],
        "com.trae.app": ["trae", "trae cn"],
        "com.icube.trae.cn": ["trae cn", "trae"],
        "com.bytedance.doubao": ["doubao", "豆包"],
        "com.postmanlabs.mac": ["postman"],
        "com.google.chrome": ["google", "chrome", "com.google.chrome"],
        "com.tencent.qq": ["qq", "com.tencent.qq"],
        "com.tencent.meeting": ["wemeet", "tencentmeeting", "com.tencent.meeting"],
        "com.tencent.imamac": ["imamac", "com.tencent.imamac"],
        "tv.danmaku.bili": ["bilibili", "tv.danmaku.bili", "tv.danmaku.bilibilihd"],
        "tv.danmaku.bilibilihd": ["bilibili", "tv.danmaku.bilibilihd"],
        "com.raycast.macos": ["raycast", "com.raycast.macos"],
        "com.parallels.desktop.console": ["parallels", "com.parallels"],
        "com.logi.ghub": ["lghub", "logitech g hub", "com.logi.ghub"],
        "com.bohemiancoding.sketch3": ["sketch", "com.bohemiancoding.sketch3"]
    ]

    private static let electronCacheSubfolders: [String] = [
        "Cache",
        "CachedData",
        "Code Cache",
        "GPUCache",
        "WebStorage",
        "Service Worker",
        "DawnGraphiteCache",
        "DawnWebGPUCache",
        "logs",
        "Crashpad"
    ]

    func scanAllApps(
        runningApps: [String],
        progress: @Sendable @escaping (String) -> Void
    ) async -> [AppStorageRecord] {
        progress(LSync("正在读取已安装应用列表...", "Loading installed applications..."))
        let installedApps = discoverInstalledApps()

        progress(LSync("正在映射沙盒容器与应用支持目录...", "Mapping sandbox containers & support directories..."))
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let containerEntries = discoverContainers(home: home)
        let groupEntries = listTopLevelChildren(at: "\(home)/Library/Group Containers")
        let appSupportEntries = listTopLevelChildren(at: "\(home)/Library/Application Support")
        let cacheEntries = listTopLevelChildren(at: "\(home)/Library/Caches")
        let logEntries = listTopLevelChildren(at: "\(home)/Library/Logs")
        let httpEntries = listTopLevelChildren(at: "\(home)/Library/HTTPStorages")
        let savedStateEntries = listTopLevelChildren(at: "\(home)/Library/Saved Application State")

        // 记录已经被已安装 App 认领的路径，剩余的大体积目录将被识别为「已卸载孤儿残留」
        var claimedPaths = Set<String>()

        struct AppWorkItem: Sendable {
            let meta: InstalledAppMeta
            let candidatePaths: [(AppDataComponentKind, String, String, Bool)]
        }

        var workItems: [AppWorkItem] = []

        for meta in installedApps {
            var candidates: [(AppDataComponentKind, String, String, Bool)] = [
                (.appBundle, LSync("App 本体", "App Bundle"), meta.appPath, false)
            ]

            for c in containerEntries {
                if matchesContainer(identifier: c.identifier, folderName: c.folderName, meta: meta) {
                    candidates.append((.sandboxContainer, LSync("沙盒容器 (\(c.folderName))", "Sandbox Container (\(c.folderName))"), c.path, false))
                    claimedPaths.insert(c.path)
                }
            }

            for entry in groupEntries {
                if matchesName(entry.name, meta: meta) {
                    candidates.append((.groupContainer, LSync("共享容器 (\(entry.name))", "Group Container (\(entry.name))"), entry.path, false))
                    claimedPaths.insert(entry.path)
                }
            }

            for entry in appSupportEntries {
                if matchesName(entry.name, meta: meta) {
                    candidates.append((.applicationSupport, LSync("应用支持数据 (\(entry.name))", "App Support (\(entry.name))"), entry.path, false))
                    claimedPaths.insert(entry.path)
                }
            }

            for entry in cacheEntries {
                if matchesName(entry.name, meta: meta) {
                    candidates.append((.cache, LSync("系统缓存 (\(entry.name))", "System Cache (\(entry.name))"), entry.path, true))
                    claimedPaths.insert(entry.path)
                }
            }

            for entry in logEntries {
                if matchesName(entry.name, meta: meta) {
                    candidates.append((.logs, LSync("运行日志 (\(entry.name))", "Logs (\(entry.name))"), entry.path, true))
                    claimedPaths.insert(entry.path)
                }
            }

            for entry in httpEntries {
                if matchesName(entry.name, meta: meta) {
                    candidates.append((.httpAndState, LSync("网络缓存 (\(entry.name))", "HTTP Cache (\(entry.name))"), entry.path, true))
                    claimedPaths.insert(entry.path)
                }
            }

            for entry in savedStateEntries {
                let trimmed = entry.name.replacingOccurrences(of: ".savedState", with: "")
                if matchesName(trimmed, meta: meta) {
                    candidates.append((.httpAndState, LSync("窗口状态快照", "Saved Window State"), entry.path, true))
                    claimedPaths.insert(entry.path)
                }
            }

            workItems.append(AppWorkItem(meta: meta, candidatePaths: candidates))
        }

        // 并发计算每个已安装 App 的所有组件大小
        progress(LSync("正在并发计算各应用本体、沙盒容器与缓存占用...", "Calculating app bundles, containers & cache sizes..."))
        var records: [AppStorageRecord] = await withTaskGroup(of: AppStorageRecord?.self) { group in
            for item in workItems {
                group.addTask {
                    Self.measureInstalledApp(item.meta, candidates: item.candidatePaths, runningApps: runningApps)
                }
            }

            var list: [AppStorageRecord] = []
            for await rec in group {
                if let rec { list.append(rec) }
            }
            return list
        }

        // 扫描未认领的大体积残留目录（已卸载应用的孤儿数据，按同 key 自动合并！）
        progress(LSync("正在排查已卸载应用的孤儿残留数据...", "Detecting orphan leftovers from uninstalled apps..."))
        let orphanRecords = await scanOrphanResidue(
            containerEntries: containerEntries,
            appSupportEntries: appSupportEntries,
            cacheEntries: cacheEntries,
            claimedPaths: claimedPaths
        )
        records.append(contentsOf: orphanRecords)

        return records.sorted { $0.totalBytes > $1.totalBytes }
    }

    // MARK: - 卸载前额外扫描 Preferences 与 LaunchAgents
    nonisolated func discoverExtraUninstallComponents(for app: AppStorageRecord) -> [AppDataComponent] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let lowerBundle = app.bundleIdentifier.lowercased()
        guard lowerBundle.count >= 5, !lowerBundle.hasPrefix("com.apple.") else { return [] }

        var extras: [AppDataComponent] = []
        var seen = Set<String>()

        // 1. ~/Library/Preferences/<bundleID>*.plist
        let prefsDir = "\(home)/Library/Preferences"
        if let files = try? fm.contentsOfDirectory(atPath: prefsDir) {
            for file in files where file.hasSuffix(".plist") {
                let lower = file.lowercased()
                let base = lower.replacingOccurrences(of: ".plist", with: "")
                if base == lowerBundle || base.hasPrefix(lowerBundle + ".") {
                    let full = (prefsDir as NSString).appendingPathComponent(file)
                    if seen.insert(full).inserted {
                        let size = ScannerEngine.measurePath(full).sizeBytes
                        extras.append(
                            AppDataComponent(
                                kind: .preferences,
                                label: LSync("偏好设置 (\(file))", "Preferences (\(file))"),
                                path: full,
                                sizeBytes: size,
                                isSafeCache: false,
                                trashContentsOnly: false,
                                isArchivableMedia: false,
                                isRiskyOrShared: false
                            )
                        )
                    }
                }
            }
        }

        // 2. ~/Library/LaunchAgents/*<bundleID>*
        let agentsDir = "\(home)/Library/LaunchAgents"
        if let files = try? fm.contentsOfDirectory(atPath: agentsDir) {
            for file in files where file.hasSuffix(".plist") {
                let lower = file.lowercased()
                if lower.contains(lowerBundle) {
                    let full = (agentsDir as NSString).appendingPathComponent(file)
                    if seen.insert(full).inserted {
                        let size = ScannerEngine.measurePath(full).sizeBytes
                        extras.append(
                            AppDataComponent(
                                kind: .launchAgent,
                                label: LSync("开机自启项 (\(file))", "Launch Agent (\(file))"),
                                path: full,
                                sizeBytes: size,
                                isSafeCache: false,
                                trashContentsOnly: false,
                                isArchivableMedia: false,
                                isRiskyOrShared: false
                            )
                        )
                    }
                }
            }
        }

        return extras
    }

    // MARK: - 发现已安装 App
    nonisolated private func discoverInstalledApps() -> [InstalledAppMeta] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let appDirs = ["/Applications", "\(home)/Applications"]

        var seenBundleIDs = Set<String>()
        var metas: [InstalledAppMeta] = []

        for dir in appDirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let fullPath = (dir as NSString).appendingPathComponent(item)
                let plistPath = (fullPath as NSString).appendingPathComponent("Contents/Info.plist")
                guard let dict = NSDictionary(contentsOfFile: plistPath) else { continue }

                let bundleID = (dict["CFBundleIdentifier"] as? String) ?? item
                if seenBundleIDs.contains(bundleID.lowercased()) { continue }
                seenBundleIDs.insert(bundleID.lowercased())

                let displayName = (dict["CFBundleDisplayName"] as? String)
                    ?? (dict["CFBundleName"] as? String)
                    ?? (item as NSString).deletingPathExtension
                let execName = (dict["CFBundleExecutable"] as? String) ?? displayName
                let fileBase = (item as NSString).deletingPathExtension

                var tokens = Set<String>()
                let rawTokens = [bundleID, displayName, execName, fileBase]
                for t in rawTokens {
                    let norm = Self.normalizeToken(t)
                    if norm.count >= 3 { tokens.insert(norm) }
                }

                // 加上别名表
                if let aliases = Self.knownAliases[bundleID.lowercased()] {
                    for a in aliases {
                        tokens.insert(Self.normalizeToken(a))
                    }
                }

                let profile = AppProfileResolver.resolveInstalled(
                    name: displayName,
                    bundleID: bundleID,
                    appPath: fullPath,
                    infoDict: dict
                )

                metas.append(
                    InstalledAppMeta(
                        name: displayName,
                        bundleID: bundleID,
                        executableName: execName,
                        appPath: fullPath,
                        matchTokens: tokens,
                        profile: profile
                    )
                )
            }
        }
        return metas
    }

    private struct ContainerEntry: Sendable {
        let folderName: String
        let identifier: String
        let path: String
    }

    /// 扫描 ~/Library/Containers 并自动解析 UUID 容器的真实 Bundle ID
    nonisolated private func discoverContainers(home: String) -> [ContainerEntry] {
        let root = "\(home)/Library/Containers"
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root) else { return [] }

        var result: [ContainerEntry] = []
        for name in names {
            if name.hasPrefix(".") { continue }
            let path = (root as NSString).appendingPathComponent(name)
            let metaPlist = (path as NSString).appendingPathComponent(".com.apple.containermanagerd.metadata.plist")
            var identifier = name
            if let dict = NSDictionary(contentsOfFile: metaPlist),
               let mcmID = dict["MCMMetadataIdentifier"] as? String,
               !mcmID.isEmpty {
                identifier = mcmID
            }
            result.append(ContainerEntry(folderName: name, identifier: identifier, path: path))
        }
        return result
    }

    private struct DirEntry: Sendable {
        let name: String
        let path: String
    }

    nonisolated private func listTopLevelChildren(at root: String) -> [DirEntry] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root) else { return [] }
        return names
            .filter { !$0.hasPrefix(".") }
            .map { DirEntry(name: $0, path: (root as NSString).appendingPathComponent($0)) }
    }

    nonisolated private func matchesContainer(identifier: String, folderName: String, meta: InstalledAppMeta) -> Bool {
        let lowerID = identifier.lowercased()
        let lowerBundle = meta.bundleID.lowercased()
        if lowerID == lowerBundle || lowerID.hasPrefix(lowerBundle + ".") {
            return true
        }
        let lowerFolder = folderName.lowercased()
        if lowerFolder == lowerBundle {
            return true
        }
        return false
    }

    nonisolated private func matchesName(_ dirName: String, meta: InstalledAppMeta) -> Bool {
        let lowerDir = dirName.lowercased()
        let lowerBundle = meta.bundleID.lowercased()
        if lowerDir == lowerBundle || lowerDir.hasPrefix(lowerBundle + ".") || lowerDir.contains(lowerBundle) {
            return true
        }

        let normDir = Self.normalizeToken(dirName)
        guard normDir.count >= 3 else { return false }

        if meta.matchTokens.contains(normDir) {
            return true
        }

        // 处理 Group Container 的 TeamID 前缀（例如 5A4RE8SF68.com.tencent.xinWeChat）
        if let dotRange = lowerDir.range(of: ".") {
            let afterTeam = String(lowerDir[dotRange.upperBound...])
            if afterTeam == lowerBundle || meta.matchTokens.contains(Self.normalizeToken(afterTeam)) {
                return true
            }
        }
        return false
    }

    nonisolated private static func normalizeToken(_ str: String) -> String {
        str.lowercased()
            .replacingOccurrences(of: ".app", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 测量单个已安装 App 的详细组件
    nonisolated private static func measureInstalledApp(
        _ meta: InstalledAppMeta,
        candidates: [(AppDataComponentKind, String, String, Bool)],
        runningApps: [String]
    ) -> AppStorageRecord? {
        var components: [AppDataComponent] = []
        let isWeChat = meta.bundleID.lowercased().contains("xinwechat")
            || meta.name.lowercased().contains("wechat")
            || meta.name.contains("微信")

        let sharedVendorFolderNames: Set<String> = ["google", "microsoft", "adobe", "jetbrains"]

        for (kind, label, path, isSafeCache) in candidates {
            let m = ScannerEngine.measurePath(path)
            if m.sizeBytes < 200_000 && kind != .appBundle {
                continue
            }
            let folderLast = (path as NSString).lastPathComponent.lowercased()
            let isShared = sharedVendorFolderNames.contains(folderLast) && (kind == .applicationSupport || kind == .cache)
            let isRisky = isShared || (isWeChat && kind == .sandboxContainer) || (meta.profile.riskTier == .high && (kind == .sandboxContainer || kind == .applicationSupport))

            components.append(
                AppDataComponent(
                    kind: kind,
                    label: label,
                    path: path,
                    sizeBytes: m.sizeBytes,
                    isSafeCache: isSafeCache,
                    trashContentsOnly: kind == .cache || kind == .logs,
                    isArchivableMedia: false,
                    isRiskyOrShared: isRisky
                )
            )

            // Electron / 桌面应用内部缓存子目录拆解
            if kind == .applicationSupport {
                let subCaches = inspectElectronSubCaches(appSupportPath: path)
                components.append(contentsOf: subCaches)
            }

            // 微信专项内部拆解（缓存/小程序 vs 接收文件/视频/图片）
            if isWeChat && kind == .sandboxContainer {
                let wechatSubs = inspectWeChatContainer(containerPath: path)
                components.append(contentsOf: wechatSubs)
            }
        }

        let lowerName = meta.name.lowercased()
        let lowerBundle = meta.bundleID.lowercased()
        let isRunning = runningApps.contains { app in
            let l = app.lowercased()
            return l == lowerName || l == lowerBundle || l.contains(lowerName)
        }

        let record = AppStorageRecord(
            id: meta.bundleID,
            name: meta.name,
            bundleIdentifier: meta.bundleID,
            appBundlePath: meta.appPath,
            isRunning: isRunning,
            isWeChat: isWeChat,
            components: components,
            profile: meta.profile
        )

        // 过滤极小工具（总占不到 1 MB）
        return record.totalBytes >= 1_000_000 ? record : nil
    }

    nonisolated private static func inspectElectronSubCaches(appSupportPath: String) -> [AppDataComponent] {
        let fm = FileManager.default
        var list: [AppDataComponent] = []
        for folder in electronCacheSubfolders {
            let subPath = (appSupportPath as NSString).appendingPathComponent(folder)
            guard fm.fileExists(atPath: subPath) else { continue }
            let size = ScannerEngine.measurePath(subPath).sizeBytes
            if size >= 2_000_000 {
                list.append(
                    AppDataComponent(
                        kind: .cache,
                        label: LSync("应用内部缓存 (\(folder))", "Internal App Cache (\(folder))"),
                        path: subPath,
                        sizeBytes: size,
                        isSafeCache: true,
                        trashContentsOnly: true,
                        isArchivableMedia: false
                    )
                )
            }
        }
        return list
    }

    /// 微信专项内部目录拆解（支持 WeChat 3.x 和 4.x 目录结构）
    nonisolated private static func inspectWeChatContainer(containerPath: String) -> [AppDataComponent] {
        let fm = FileManager.default
        var result: [AppDataComponent] = []

        // 1. WeChat 4.x 路径：Data/Documents/xwechat_files
        let xwechatRoot = (containerPath as NSString).appendingPathComponent("Data/Documents/xwechat_files")
        if fm.fileExists(atPath: xwechatRoot) {
            let size = ScannerEngine.measurePath(xwechatRoot).sizeBytes
            if size > 1_000_000 {
                result.append(
                    AppDataComponent(
                        kind: .wechatMedia,
                        label: LSync("微信 4.x 聊天与文件总库 (xwechat_files)", "WeChat 4.x Chat & Media Store (xwechat_files)"),
                        path: xwechatRoot,
                        sizeBytes: size,
                        isSafeCache: false,
                        trashContentsOnly: false,
                        isArchivableMedia: true,
                        isRiskyOrShared: true
                    )
                )
            }
        }

        // 2. WeChat 3.x 路径：Data/Library/Application Support/com.tencent.xinWeChat/<ver>/<accountHash>/
        let v3Base = (containerPath as NSString).appendingPathComponent("Data/Library/Application Support/com.tencent.xinWeChat")
        if let versions = try? fm.contentsOfDirectory(atPath: v3Base) {
            for ver in versions where !ver.hasPrefix(".") {
                let verPath = (v3Base as NSString).appendingPathComponent(ver)
                guard let accounts = try? fm.contentsOfDirectory(atPath: verPath) else { continue }
                for acc in accounts where acc.count >= 16 && !acc.hasPrefix(".") {
                    let accPath = (verPath as NSString).appendingPathComponent(acc)
                    let cacheTargets: [(String, String)] = [
                        ("Message/MessageTemp", LSync("微信临时消息缓存 (MessageTemp)", "WeChat Temp Cache (MessageTemp)")),
                        ("FileStorage/Cache", LSync("微信文件缓存 (Cache)", "WeChat File Cache (Cache)")),
                        ("WeApp", LSync("微信小程序缓存 (WeApp)", "WeChat Mini Program Cache (WeApp)"))
                    ]
                    for (rel, label) in cacheTargets {
                        let p = (accPath as NSString).appendingPathComponent(rel)
                        if fm.fileExists(atPath: p) {
                            let s = ScannerEngine.measurePath(p).sizeBytes
                            if s >= 1_000_000 {
                                result.append(
                                    AppDataComponent(
                                        kind: .cache,
                                        label: label,
                                        path: p,
                                        sizeBytes: s,
                                        isSafeCache: true,
                                        trashContentsOnly: true,
                                        isArchivableMedia: false
                                    )
                                )
                            }
                        }
                    }

                    let mediaTargets: [(String, String)] = [
                        ("FileStorage/File", LSync("微信接收的文档与安装包 (File)", "WeChat Received Files (File)")),
                        ("FileStorage/Video", LSync("微信接收的视频 (Video)", "WeChat Videos (Video)")),
                        ("FileStorage/Image", LSync("微信聊天图片 (Image)", "WeChat Images (Image)"))
                    ]
                    for (rel, label) in mediaTargets {
                        let p = (accPath as NSString).appendingPathComponent(rel)
                        if fm.fileExists(atPath: p) {
                            let s = ScannerEngine.measurePath(p).sizeBytes
                            if s >= 5_000_000 {
                                result.append(
                                    AppDataComponent(
                                        kind: .wechatMedia,
                                        label: label,
                                        path: p,
                                        sizeBytes: s,
                                        isSafeCache: false,
                                        trashContentsOnly: false,
                                        isArchivableMedia: true,
                                        isRiskyOrShared: true
                                    )
                                )
                            }
                        }
                    }
                }
            }
        }
        return result
    }

    // MARK: - 发现已卸载应用的孤儿残留（同名自动归并，>= 20 MB 展示）
    nonisolated private func scanOrphanResidue(
        containerEntries: [ContainerEntry],
        appSupportEntries: [DirEntry],
        cacheEntries: [DirEntry],
        claimedPaths: Set<String>
    ) async -> [AppStorageRecord] {
        let ignoredPrefixes = [
            "com.apple.", "apple", "macdiskguard", "cloudkit", "knowledge",
            "crashreporter", "addressbook", "callhistory", "dock", "finder",
            "icloud", "mobilesync", "syncservices", "fileprovider", "cef"
        ]

        func isSystemOrIgnored(_ name: String) -> Bool {
            let l = name.lowercased()
            return ignoredPrefixes.contains { l.hasPrefix($0) || l == $0 }
        }

        struct OrphanItem: Sendable {
            let kind: AppDataComponentKind
            let path: String
            let isSafeCache: Bool
        }

        struct OrphanGroup: Sendable {
            let key: String
            let displayName: String
            let items: [OrphanItem]
        }

        // 按规范化 key 归并同名目录（例如 Application Support/Google 与 Caches/Google 合并为同一条记录）
        var grouped: [String: (displayName: String, items: [OrphanItem])] = [:]

        func addCandidate(key: String, displayName: String, item: OrphanItem) {
            if var existing = grouped[key] {
                existing.items.append(item)
                grouped[key] = existing
            } else {
                grouped[key] = (displayName, [item])
            }
        }

        for c in containerEntries where !claimedPaths.contains(c.path) {
            if isSystemOrIgnored(c.identifier) || isSystemOrIgnored(c.folderName) { continue }
            let isWeChat = c.identifier.lowercased().contains("xinwechat")
            let name = isWeChat ? LSync("微信 (WeChat · 残留容器)", "WeChat (Orphan Container)") : c.identifier
            addCandidate(
                key: c.identifier.lowercased(),
                displayName: name,
                item: OrphanItem(kind: .sandboxContainer, path: c.path, isSafeCache: false)
            )
        }

        for e in appSupportEntries where !claimedPaths.contains(e.path) {
            if isSystemOrIgnored(e.name) { continue }
            addCandidate(
                key: e.name.lowercased(),
                displayName: e.name,
                item: OrphanItem(kind: .applicationSupport, path: e.path, isSafeCache: false)
            )
        }

        for e in cacheEntries where !claimedPaths.contains(e.path) {
            if isSystemOrIgnored(e.name) { continue }
            addCandidate(
                key: e.name.lowercased(),
                displayName: e.name,
                item: OrphanItem(kind: .cache, path: e.path, isSafeCache: true)
            )
        }

        let groups = grouped.map { OrphanGroup(key: $0.key, displayName: $0.value.displayName, items: $0.value.items) }

        return await withTaskGroup(of: AppStorageRecord?.self) { group in
            for grp in groups {
                group.addTask {
                    let isWeChat = grp.key.contains("xinwechat") || grp.key.contains("wechat")
                    let threshold: Int64 = isWeChat ? 1_000_000 : 20_000_000

                    var comps: [AppDataComponent] = []
                    var measuredTopPaths: [String] = []
                    var topTotal: Int64 = 0

                    for item in grp.items {
                        let size = ScannerEngine.measurePath(item.path).sizeBytes
                        guard size >= 500_000 else { continue }
                        topTotal += size
                        measuredTopPaths.append(item.path)

                        comps.append(
                            AppDataComponent(
                                kind: item.kind,
                                label: LSync("孤儿残留：\(item.kind.localizedTitle)", "Orphan Leftover: \(item.kind.localizedTitle)"),
                                path: item.path,
                                sizeBytes: size,
                                isSafeCache: item.isSafeCache,
                                trashContentsOnly: false,
                                isArchivableMedia: false
                            )
                        )

                        if isWeChat && item.kind == .sandboxContainer {
                            comps.append(contentsOf: Self.inspectWeChatContainer(containerPath: item.path))
                        } else if item.kind == .applicationSupport {
                            comps.append(contentsOf: Self.inspectElectronSubCaches(appSupportPath: item.path))
                        }
                    }

                    guard topTotal >= threshold, !comps.isEmpty else { return nil }

                    let profile = AppProfileResolver.resolveOrphan(
                        key: grp.key,
                        displayName: grp.displayName,
                        paths: measuredTopPaths
                    )

                    return AppStorageRecord(
                        id: "orphan-\(grp.key)",
                        name: grp.displayName,
                        bundleIdentifier: grp.key,
                        appBundlePath: nil,
                        isRunning: false,
                        isWeChat: isWeChat,
                        components: comps,
                        profile: profile
                    )
                }
            }

            var list: [AppStorageRecord] = []
            for await rec in group {
                if let rec { list.append(rec) }
            }
            return list
        }
    }
}
