import Foundation

actor OffloadMigrator {
    static let offloadRootFolderName = "MacOffload"
    static let backupSuffix = ".macdiskguard.bak"

    private let customListURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MacDiskGuard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.customListURL = dir.appendingPathComponent("custom_offload_dirs.json")
    }

    static let builtInCandidates: [OffloadCandidateConfig] = [
        OffloadCandidateConfig(
            id: "offload-espressif",
            title: "ESP-IDF 工具链 (~/.espressif)",
            localPath: "~/.espressif",
            offloadFolderName: ".espressif",
            description: "乐鑫 ESP32 编译工具链与 Python 虚拟环境。软链迁移后所有配置与 IDE 插件无感继续使用。",
            relatedAppKeywords: ["Code", "Cursor", "Trae"],
            isCustom: false
        ),
        OffloadCandidateConfig(
            id: "offload-platformio",
            title: "PlatformIO 嵌入式工具链 (~/.platformio)",
            localPath: "~/.platformio",
            offloadFolderName: ".platformio",
            description: "PlatformIO 编译器、SDK 平台包与 penv 虚拟环境。迁移后可立刻释放 5+ GB 内置空间。",
            relatedAppKeywords: ["Code", "Cursor", "Trae"],
            isCustom: false
        ),
        OffloadCandidateConfig(
            id: "offload-xcode-archives",
            title: "Xcode 历史打包归档 (Archives)",
            localPath: "~/Library/Developer/Xcode/Archives",
            offloadFolderName: "Xcode-Archives",
            description: "历史 App 归档包与 dSYM，极少频繁读取，非常适合冷迁移至外置盘。",
            relatedAppKeywords: ["Xcode"],
            isCustom: false
        ),
        OffloadCandidateConfig(
            id: "offload-xcode-devicesupport",
            title: "iOS 真机调试符号 (iOS DeviceSupport)",
            localPath: "~/Library/Developer/Xcode/iOS DeviceSupport",
            offloadFolderName: "Xcode-iOS-DeviceSupport",
            description: "各版本 iPhone 真机符号表，常占 5~15 GB，迁移后连真机调试仍可正常读取。",
            relatedAppKeywords: ["Xcode"],
            isCustom: false
        ),
        OffloadCandidateConfig(
            id: "offload-npm",
            title: "npm 依赖缓存 (~/.npm)",
            localPath: "~/.npm",
            offloadFolderName: ".npm",
            description: "Node.js npm 缓存目录，迁移后装包依然命中缓存且不占内置盘。",
            relatedAppKeywords: [],
            isCustom: false
        ),
        OffloadCandidateConfig(
            id: "offload-cargo",
            title: "Rust Cargo 工具链缓存 (~/.cargo)",
            localPath: "~/.cargo",
            offloadFolderName: ".cargo",
            description: "Rust crate 源码与二进制缓存目录。",
            relatedAppKeywords: [],
            isCustom: false
        ),
        OffloadCandidateConfig(
            id: "offload-gradle",
            title: "Gradle 缓存 (~/.gradle)",
            localPath: "~/.gradle",
            offloadFolderName: ".gradle",
            description: "Java / Android Gradle 依赖与 Wrapper 缓存。",
            relatedAppKeywords: [],
            isCustom: false
        ),
        OffloadCandidateConfig(
            id: "offload-grok",
            title: "Grok 本地目录 (~/.grok)",
            localPath: "~/.grok",
            offloadFolderName: ".grok",
            description: "隐藏目录 ~/.grok 中的大体积本地数据。",
            relatedAppKeywords: ["Grok"],
            isCustom: false
        )
    ]

    func loadCustomCandidates() -> [OffloadCandidateConfig] {
        guard let data = try? Data(contentsOf: customListURL),
              let list = try? JSONDecoder().decode([OffloadCandidateConfig].self, from: data) else {
            return []
        }
        return list
    }

    func addCustomCandidate(directoryPath: String) -> OffloadCandidateConfig? {
        let expanded = (directoryPath as NSString).expandingTildeInPath
        let name = (expanded as NSString).lastPathComponent
        guard !name.isEmpty else { return nil }

        var list = loadCustomCandidates()
        if list.contains(where: { ($0.localPath as NSString).expandingTildeInPath == expanded }) {
            return nil
        }

        let config = OffloadCandidateConfig(
            id: "custom-\(UUID().uuidString.prefix(8))",
            title: "\(name)（自定义目录）",
            localPath: expanded,
            offloadFolderName: "custom-\(name)",
            description: "用户手动添加的外置盘软链迁移目录。",
            relatedAppKeywords: [],
            isCustom: true
        )
        list.append(config)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: customListURL, options: .atomic)
        }
        return config
    }

    func removeCustomCandidate(id: String) {
        var list = loadCustomCandidates()
        list.removeAll { $0.id == id }
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: customListURL, options: .atomic)
        }
    }

    /// 扫描所有候选目录的本地/已迁移/备份状态
    func inspectAll(runningApps: [String]) async -> [OffloadItem] {
        let allConfigs = Self.builtInCandidates + loadCustomCandidates()

        return await withTaskGroup(of: (Int, OffloadItem?).self) { group in
            for (idx, cfg) in allConfigs.enumerated() {
                group.addTask {
                    let item = Self.inspectSingle(cfg, runningApps: runningApps)
                    return (idx, item)
                }
            }

            var indexed: [(Int, OffloadItem)] = []
            for await (idx, item) in group {
                if let item {
                    indexed.append((idx, item))
                }
            }
            return indexed
                .sorted { lhs, rhs in
                    if lhs.1.isMigrated != rhs.1.isMigrated {
                        return !lhs.1.isMigrated && rhs.1.isMigrated
                    }
                    if lhs.1.displaySizeBytes != rhs.1.displaySizeBytes {
                        return lhs.1.displaySizeBytes > rhs.1.displaySizeBytes
                    }
                    return lhs.0 < rhs.0
                }
                .map(\.1)
        }
    }

    nonisolated private static func inspectSingle(_ cfg: OffloadCandidateConfig, runningApps: [String]) -> OffloadItem? {
        let fm = FileManager.default
        let expanded = (cfg.localPath as NSString).expandingTildeInPath
        let backupCandidate = expanded + Self.backupSuffix

        let hasBackup = fm.fileExists(atPath: backupCandidate)
        let backupSize: Int64 = hasBackup ? ScannerEngine.measurePath(backupCandidate).sizeBytes : 0

        let activeApps = runningApps.filter { app in
            let lower = app.lowercased()
            return cfg.relatedAppKeywords.contains { lower.contains($0.lowercased()) }
        }

        // 检查是否是符号链接（即使目标外置盘暂时拔出，lstat/attributesOfItem 也能检测到软链存在！）
        if let attrs = try? fm.attributesOfItem(atPath: expanded),
           let fileType = attrs[.type] as? FileAttributeType,
           fileType == .typeSymbolicLink {
            let dest = (try? fm.destinationOfSymbolicLink(atPath: expanded)) ?? ""
            var isDir: ObjCBool = false
            let available = !dest.isEmpty && fm.fileExists(atPath: dest, isDirectory: &isDir)
            let destSize: Int64 = available ? ScannerEngine.measurePath(dest).sizeBytes : 0

            return OffloadItem(
                id: cfg.id,
                title: cfg.title,
                localPath: expanded,
                offloadFolderName: cfg.offloadFolderName,
                description: cfg.description,
                relatedAppKeywords: cfg.relatedAppKeywords,
                isCustom: cfg.isCustom,
                status: .migrated(targetPath: dest, isTargetAvailable: available, targetSizeBytes: destSize),
                backupPath: hasBackup ? backupCandidate : nil,
                backupSizeBytes: backupSize,
                runningAppNames: activeApps
            )
        }

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue else {
            // 自定义目录即使不存在也返回以便用户移除；内置目录不存在且无备份则隐藏
            if cfg.isCustom || hasBackup {
                return OffloadItem(
                    id: cfg.id,
                    title: cfg.title,
                    localPath: expanded,
                    offloadFolderName: cfg.offloadFolderName,
                    description: cfg.description,
                    relatedAppKeywords: cfg.relatedAppKeywords,
                    isCustom: cfg.isCustom,
                    status: .missing,
                    backupPath: hasBackup ? backupCandidate : nil,
                    backupSizeBytes: backupSize,
                    runningAppNames: activeApps
                )
            }
            return nil
        }

        let size = ScannerEngine.measurePath(expanded).sizeBytes
        // 内置目录小于 50 MB 且非自定义时不展示，保持界面聚焦大户
        if !cfg.isCustom && size < 50_000_000 && !hasBackup {
            return nil
        }

        return OffloadItem(
            id: cfg.id,
            title: cfg.title,
            localPath: expanded,
            offloadFolderName: cfg.offloadFolderName,
            description: cfg.description,
            relatedAppKeywords: cfg.relatedAppKeywords,
            isCustom: cfg.isCustom,
            status: .local(sizeBytes: size),
            backupPath: hasBackup ? backupCandidate : nil,
            backupSizeBytes: backupSize,
            runningAppNames: activeApps
        )
    }

    /// 无损迁移目录到外置盘并建立符号链接
    func migrateToExternal(
        item: OffloadItem,
        volume: ExternalVolumeInfo,
        keepLocalBackup: Bool,
        statusCallback: @Sendable @escaping (String) -> Void
    ) async -> OffloadResult {
        let fm = FileManager.default
        let sourcePath = item.localPath

        guard case .local(let sourceBytes) = item.status else {
            return OffloadResult(succeeded: false, title: item.title, message: "该目录当前不在本地或已经迁移。", freedBytes: 0)
        }

        // 1. 校验外置盘格式与空间
        guard volume.supportsPosixSymlinks else {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "外置盘「\(volume.name)」格式为 \(volume.fileSystemFormat)，不支持 POSIX 权限/软链接，请改选 APFS 或 HFS+ 磁盘。",
                freedBytes: 0
            )
        }

        let requiredSpace = Int64(Double(sourceBytes) * 1.15) + 500_000_000
        guard volume.availableBytes > requiredSpace else {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "外置盘「\(volume.name)」可用空间不足（需要至少 \(ByteFormatter.string(requiredSpace))）。",
                freedBytes: 0
            )
        }

        let offloadRoot = (volume.path as NSString).appendingPathComponent(Self.offloadRootFolderName)
        let destPath = (offloadRoot as NSString).appendingPathComponent(item.offloadFolderName)
        let backupPath = sourcePath + Self.backupSuffix

        if fm.fileExists(atPath: backupPath) {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "已存在旧备份目录 \(backupPath)，请先删除旧备份或回滚后再迁移。",
                freedBytes: 0
            )
        }

        if fm.fileExists(atPath: destPath) {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "外置盘目标路径已存在：\(destPath)。为防止覆盖已有数据，已中止迁移，请先检查该目录。",
                freedBytes: 0
            )
        }

        do {
            try fm.createDirectory(atPath: offloadRoot, withIntermediateDirectories: true)
        } catch {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "无法在外置盘创建目录 \(offloadRoot)：\(error.localizedDescription)",
                freedBytes: 0
            )
        }

        // 2. 使用 ditto 完整拷贝（保留权限、内部软链接、扩展属性）
        statusCallback("正在使用 ditto 完整拷贝 \(item.title) 到 \(volume.name)（约 \(ByteFormatter.string(sourceBytes))），请勿拔出外置盘...")
        let copyResult = runProcess(executable: "/usr/bin/ditto", arguments: [sourcePath, destPath])
        guard copyResult.exitCode == 0 else {
            try? fm.removeItem(atPath: destPath)
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "拷贝失败（原目录完好无损）：\(copyResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines))",
                freedBytes: 0
            )
        }

        // 3. 校验拷贝结果完整性
        statusCallback("拷贝完成，正在校验外置盘文件完整性...")
        let destMeasurement = ScannerEngine.measurePath(destPath)
        guard destMeasurement.fileCount > 0, destMeasurement.sizeBytes >= Int64(Double(sourceBytes) * 0.90) else {
            try? fm.removeItem(atPath: destPath)
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "完整性校验未通过（外置盘体积异常偏小），已自动回滚并保留原目录。",
                freedBytes: 0
            )
        }

        // 4. 原子切换：原目录改名为 .macdiskguard.bak，然后建立软链接
        statusCallback("正在切换为符号链接...")
        do {
            try fm.moveItem(atPath: sourcePath, toPath: backupPath)
        } catch {
            try? fm.removeItem(atPath: destPath)
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "重命名原目录失败（可能有进程正在占用，请退出相关 IDE 后重试）：\(error.localizedDescription)",
                freedBytes: 0
            )
        }

        do {
            try fm.createSymbolicLink(atPath: sourcePath, withDestinationPath: destPath)
        } catch {
            // 软链创建失败，立即把原目录改回
            try? fm.moveItem(atPath: backupPath, toPath: sourcePath)
            try? fm.removeItem(atPath: destPath)
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "创建符号链接失败，已自动恢复原目录：\(error.localizedDescription)",
                freedBytes: 0
            )
        }

        // 5. 根据用户选择保留或删除本地旧备份
        if keepLocalBackup {
            return OffloadResult(
                succeeded: true,
                title: item.title,
                message: "已迁移到 \(destPath) 并建立软链接！原目录已暂存为备份（验证工具链正常后，点「删除旧备份」即可立即释放 \(ByteFormatter.string(sourceBytes))）。",
                freedBytes: 0
            )
        } else {
            statusCallback("正在删除本地旧备份以释放内置盘空间...")
            do {
                try fm.removeItem(atPath: backupPath)
                return OffloadResult(
                    succeeded: true,
                    title: item.title,
                    message: "迁移完成！已链接至 \(destPath)，并删除本地备份，成功释放 \(ByteFormatter.string(sourceBytes))。",
                    freedBytes: sourceBytes
                )
            } catch {
                return OffloadResult(
                    succeeded: true,
                    title: item.title,
                    message: "软链接已生效，但自动删除旧备份失败（可稍后手动点「删除旧备份」）：\(error.localizedDescription)",
                    freedBytes: 0
                )
            }
        }
    }

    /// 删除已验证无误的本地 .macdiskguard.bak 备份，真正释放内置盘空间
    func deleteLocalBackup(item: OffloadItem) -> OffloadResult {
        guard let backupPath = item.backupPath else {
            return OffloadResult(succeeded: false, title: item.title, message: "没有找到待删除的本地备份。", freedBytes: 0)
        }
        guard case .migrated(_, let available, _) = item.status, available else {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "安全拦截：外置盘目标当前未挂载或软链异常，禁止删除本地备份！",
                freedBytes: 0
            )
        }

        let size = item.backupSizeBytes
        do {
            try FileManager.default.removeItem(atPath: backupPath)
            return OffloadResult(
                succeeded: true,
                title: "\(item.title)（清理迁移旧备份）",
                message: "已彻底删除本地旧备份，内置盘成功释放 \(ByteFormatter.string(size))！",
                freedBytes: size
            )
        } catch {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "删除本地备份失败：\(error.localizedDescription)",
                freedBytes: 0
            )
        }
    }

    /// 如果还留着本地 .bak 备份，一键秒级回滚（撤销迁移）
    func rollbackUsingBackup(item: OffloadItem) -> OffloadResult {
        let fm = FileManager.default
        guard let backupPath = item.backupPath, fm.fileExists(atPath: backupPath) else {
            return OffloadResult(succeeded: false, title: item.title, message: "本地备份已不存在，请使用「迁回内置盘」。", freedBytes: 0)
        }

        var externalTarget: String? = nil
        if case .migrated(let targetPath, _, _) = item.status {
            externalTarget = targetPath
        }

        do {
            try fm.removeItem(atPath: item.localPath)
            try fm.moveItem(atPath: backupPath, toPath: item.localPath)
            if let ext = externalTarget, fm.fileExists(atPath: ext) {
                try? fm.removeItem(atPath: ext)
            }
            return OffloadResult(
                succeeded: true,
                title: "\(item.title)（撤销迁移回滚）",
                message: "已秒级恢复原内置盘目录并移除符号链接。",
                freedBytes: 0
            )
        } catch {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "回滚失败：\(error.localizedDescription)",
                freedBytes: 0
            )
        }
    }

    /// 从外置盘完整迁回内置盘
    func restoreToInternal(
        item: OffloadItem,
        internalAvailableBytes: Int64,
        removeExternalCopy: Bool,
        statusCallback: @Sendable @escaping (String) -> Void
    ) async -> OffloadResult {
        let fm = FileManager.default
        guard case .migrated(let targetPath, let available, let targetBytes) = item.status, available else {
            return OffloadResult(succeeded: false, title: item.title, message: "外置盘未挂载或目标目录不可读，无法迁回。", freedBytes: 0)
        }

        let needed = targetBytes + 2_000_000_000
        guard internalAvailableBytes > needed else {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "内置盘剩余空间不足（迁回至少需要 \(ByteFormatter.string(needed)) 空间）。",
                freedBytes: 0
            )
        }

        let tempRestorePath = item.localPath + ".macdiskguard.restoring"
        try? fm.removeItem(atPath: tempRestorePath)

        statusCallback("正在从外置盘拷回 \(item.title)（约 \(ByteFormatter.string(targetBytes))）...")
        let copyResult = runProcess(executable: "/usr/bin/ditto", arguments: [targetPath, tempRestorePath])
        guard copyResult.exitCode == 0 else {
            try? fm.removeItem(atPath: tempRestorePath)
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "拷回失败：\(copyResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines))",
                freedBytes: 0
            )
        }

        statusCallback("正在替换符号链接为本地目录...")
        do {
            try fm.removeItem(atPath: item.localPath)
            try fm.moveItem(atPath: tempRestorePath, toPath: item.localPath)
            if removeExternalCopy {
                try? fm.removeItem(atPath: targetPath)
            }
            return OffloadResult(
                succeeded: true,
                title: "\(item.title)（迁回内置盘）",
                message: "已成功迁回内置盘：\(item.localPath)。",
                freedBytes: 0
            )
        } catch {
            return OffloadResult(
                succeeded: false,
                title: item.title,
                message: "替换本地目录失败：\(error.localizedDescription)",
                freedBytes: 0
            )
        }
    }

    private func runProcess(executable: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            process.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
