import SwiftUI

struct OffloadView: View {
    @Bindable var vm: AppViewModel
    @State private var pendingMigrateItem: OffloadItem?
    @State private var pendingDeleteBackupItem: OffloadItem?
    @State private var pendingRestoreItem: OffloadItem?
    @State private var removeExternalCopyOnRestore: Bool = true

    private var localItems: [OffloadItem] {
        vm.offloadItems.filter {
            if case .local = $0.status { return true }
            return false
        }
    }

    private var migratedItems: [OffloadItem] {
        vm.offloadItems.filter { $0.isMigrated }
    }

    var body: some View {
        VStack(spacing: 0) {
            topControlBar
            Divider()

            if let banner = vm.offloadBanner {
                HStack(spacing: 8) {
                    Image(systemName: banner.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(banner.succeeded ? .green : .red)
                    Text(banner.message)
                        .font(.callout)
                    Spacer()
                    Button(L("关闭", "Dismiss")) { vm.offloadBanner = nil }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background((banner.succeeded ? Color.green : Color.red).opacity(0.12))
            }

            if vm.isOffloadWorking {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(vm.offloadWorkingText)
                        .font(.callout.weight(.medium))
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.blue.opacity(0.12))
            }

            if vm.isOffloadScanning && vm.offloadItems.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(L("正在扫描内置盘工具链与外置盘软链状态...", "Scanning internal toolchains & external symlinks..."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vm.offloadItems.isEmpty {
                ContentUnavailableView(
                    L("未检测到待迁移的大体积工具链", "No Large Toolchains Detected"),
                    systemImage: "externaldrive.badge.plus",
                    description: Text(L(
                        "你可以点击右上角「添加自定义目录」选择任意大文件夹迁移到外置硬盘。",
                        "Click \"Add Custom Folder\" above to offload any large directory to an external drive."
                    ))
                )
            } else {
                List {
                    if !localItems.isEmpty {
                        Section {
                            ForEach(localItems) { item in
                                OffloadLocalRow(
                                    item: item,
                                    selectedVolume: vm.selectedExternalVolume,
                                    isWorking: vm.isOffloadWorking,
                                    onMigrate: { pendingMigrateItem = item },
                                    onReveal: { vm.revealInFinder(item.localPath) },
                                    onRemoveCustom: item.isCustom ? {
                                        Task { await vm.removeCustomOffloadItem(item) }
                                    } : nil
                                )
                            }
                        } header: {
                            HStack {
                                Label(L("可迁移至外置盘（当前占用内置盘）", "Ready to Offload (Currently on Internal SSD)"), systemImage: "internaldrive")
                                    .font(.headline)
                                    .foregroundStyle(.orange)
                                Spacer()
                                Text(L("合计可腾出 \(ByteFormatter.string(vm.totalLocalOffloadableBytes))", "\(ByteFormatter.string(vm.totalLocalOffloadableBytes)) offloadable"))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if !migratedItems.isEmpty {
                        Section {
                            ForEach(migratedItems) { item in
                                OffloadMigratedRow(
                                    item: item,
                                    isWorking: vm.isOffloadWorking,
                                    onDeleteBackup: { pendingDeleteBackupItem = item },
                                    onRollback: { Task { await vm.rollbackOffloadItem(item) } },
                                    onRestore: { pendingRestoreItem = item },
                                    onRevealLocal: { vm.revealInFinder(item.localPath) },
                                    onRevealTarget: {
                                        if case .migrated(let targetPath, _, _) = item.status {
                                            vm.revealInFinder(targetPath)
                                        }
                                    }
                                )
                            }
                        } header: {
                            HStack {
                                Label(L("已迁移到外置盘（软链接生效中）", "Offloaded to External Drive (Active Symlinks)"), systemImage: "link.circle.fill")
                                    .font(.headline)
                                    .foregroundStyle(.teal)
                                Spacer()
                                Text(L("\(migratedItems.count) 项", "\(migratedItems.count) item(s)"))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .task {
            if vm.offloadItems.isEmpty {
                await vm.refreshOffloadItems()
            }
        }
        .sheet(item: $pendingMigrateItem) { item in
            MigrateConfirmSheet(
                item: item,
                volume: vm.selectedExternalVolume,
                keepBackup: $vm.keepOffloadLocalBackup
            ) {
                pendingMigrateItem = nil
                Task { await vm.migrateOffloadItem(item) }
            } onCancel: {
                pendingMigrateItem = nil
            }
        }
        .alert(L("确认彻底删除本地旧备份？", "Permanently Delete Local Backup?"), isPresented: Binding(
            get: { pendingDeleteBackupItem != nil },
            set: { if !$0 { pendingDeleteBackupItem = nil } }
        )) {
            Button(L("取消", "Cancel"), role: .cancel) { pendingDeleteBackupItem = nil }
            Button(L("彻底删除并释放空间", "Delete & Reclaim Space"), role: .destructive) {
                if let item = pendingDeleteBackupItem {
                    pendingDeleteBackupItem = nil
                    Task { await vm.deleteOffloadBackup(item) }
                }
            }
        } message: {
            if let item = pendingDeleteBackupItem {
                Text(L(
                    "将删除 \(item.backupPath ?? "")，立刻释放 \(ByteFormatter.string(item.backupSizeBytes)) 内置盘空间。请确认对应的外置盘工具链已验证可用。",
                    "Deletes \(item.backupPath ?? "") and frees \(ByteFormatter.string(item.backupSizeBytes)) on your internal SSD immediately. Confirm your offloaded toolchain works properly first."
                ))
            }
        }
        .sheet(item: $pendingRestoreItem) { item in
            VStack(alignment: .leading, spacing: 14) {
                Text(L("确认将「\(item.title)」迁回内置盘？", "Restore \"\(item.title)\" to Internal SSD?"))
                    .font(.title3.bold())
                Text(L(
                    "系统将使用 ditto 把外置盘文件完整拷回 \(item.localPath)，再替换掉符号链接（约需 \(ByteFormatter.string(item.migratedSizeBytes)) 内置盘空间）。",
                    "Uses ditto to copy files back to \(item.localPath) and replaces the symlink (requires ~\(ByteFormatter.string(item.migratedSizeBytes)) free space)."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                Toggle(L("迁回完成后自动删除外置盘上的副本", "Delete external drive copy after restore succeeds"), isOn: $removeExternalCopyOnRestore)
                HStack {
                    Spacer()
                    Button(L("取消", "Cancel"), role: .cancel) { pendingRestoreItem = nil }
                    Button(L("开始迁回", "Restore Now")) {
                        let removeCopy = removeExternalCopyOnRestore
                        pendingRestoreItem = nil
                        Task { await vm.restoreOffloadItemToInternal(item, removeExternalCopy: removeCopy) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .frame(width: 460)
        }
    }

    private var topControlBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("外置盘无损迁移助手（Symlink）", "Lossless External Drive Offload (Symlink)"))
                        .font(.headline)
                    Text(L(
                        "使用 ditto 完整拷贝至外置盘并在原路径建立符号链接，原路径配置零改动",
                        "Copies via ditto with integrity verification and creates a POSIX symlink — zero config changes needed"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    Task { await vm.addCustomOffloadDirectory() }
                } label: {
                    Label(L("添加自定义目录", "Add Custom Folder"), systemImage: "folder.badge.plus")
                }
                .controlSize(.small)
                .disabled(vm.isOffloadWorking)

                Button {
                    Task { await vm.refreshOffloadItems() }
                } label: {
                    Label(L("刷新状态", "Refresh"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .disabled(vm.isOffloadScanning || vm.isOffloadWorking)
            }

            HStack(spacing: 14) {
                if vm.overview.externalVolumes.isEmpty {
                    Label(
                        L("未检测到已挂载的外置硬盘，请先插上外置盘再点「刷新状态」", "No external drive mounted. Connect an APFS/HFS+ drive and click Refresh."),
                        systemImage: "externaldrive.trianglebadge.exclamationmark"
                    )
                    .font(.callout)
                    .foregroundStyle(.orange)
                } else {
                    Text(L("目标外置盘：", "Target Drive:"))
                        .font(.callout.weight(.medium))
                    Picker(L("目标外置盘", "Target Drive"), selection: $vm.selectedExternalVolumePath) {
                        ForEach(vm.overview.externalVolumes) { vol in
                            Text(L(
                                "\(vol.name)（\(vol.fileSystemFormat) · 剩 \(ByteFormatter.string(vol.availableBytes))）",
                                "\(vol.name) (\(vol.fileSystemFormat) · \(ByteFormatter.string(vol.availableBytes)) free)"
                            ))
                            .tag(vol.path)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 360)

                    if let vol = vm.selectedExternalVolume {
                        if vol.supportsPosixSymlinks {
                            Label(L("支持 POSIX 权限与软链", "POSIX Symlinks Supported"), systemImage: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        } else {
                            Label(L("非 APFS/HFS+，不建议放开发工具链", "Not APFS/HFS+ — incompatible with symlinks"), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }

                Spacer()

                Toggle(L("先留本地备份再手动释放（推荐）", "Keep local .bak backup first (Recommended)"), isOn: $vm.keepOffloadLocalBackup)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

private struct OffloadLocalRow: View {
    let item: OffloadItem
    let selectedVolume: ExternalVolumeInfo?
    let isWorking: Bool
    let onMigrate: () -> Void
    let onReveal: () -> Void
    let onRemoveCustom: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "folder.fill.badge.gearshape")
                .font(.title2)
                .foregroundStyle(.orange)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.body.weight(.semibold))

                    if !item.runningAppNames.isEmpty {
                        Label(
                            L("建议先退出: \(item.runningAppNames.joined(separator: ", "))", "Quit first: \(item.runningAppNames.joined(separator: ", "))"),
                            systemImage: "bolt.fill"
                        )
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red.opacity(0.14), in: Capsule())
                        .foregroundStyle(.red)
                    }

                    Spacer()

                    Text(ByteFormatter.string(item.localSizeBytes))
                        .font(.headline.monospacedDigit())
                }

                Text(item.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Text(item.localPath)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    if let onRemoveCustom {
                        Button(L("移出列表", "Remove"), role: .destructive, action: onRemoveCustom)
                            .font(.caption)
                            .buttonStyle(.borderless)
                    }

                    Button(L("在 Finder 中打开", "Reveal in Finder"), action: onReveal)
                        .font(.caption)
                        .buttonStyle(.link)

                    Button {
                        onMigrate()
                    } label: {
                        Label(L("一键迁移到外置盘", "Offload to Drive"), systemImage: "arrow.right.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                    .controlSize(.small)
                    .disabled(isWorking || selectedVolume == nil || !(selectedVolume?.supportsPosixSymlinks ?? false))
                }
            }
        }
        .padding(.vertical, 6)
    }
}

private struct OffloadMigratedRow: View {
    let item: OffloadItem
    let isWorking: Bool
    let onDeleteBackup: () -> Void
    let onRollback: () -> Void
    let onRestore: () -> Void
    let onRevealLocal: () -> Void
    let onRevealTarget: () -> Void

    var body: some View {
        let targetInfo: (path: String, available: Bool, size: Int64) = {
            if case .migrated(let p, let a, let s) = item.status {
                return (p, a, s)
            }
            return ("", false, 0)
        }()

        HStack(alignment: .top, spacing: 12) {
            Image(systemName: targetInfo.available ? "link.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(targetInfo.available ? .teal : .red)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.body.weight(.semibold))

                    Text(targetInfo.available ? L("外置盘已挂载", "Drive Mounted") : L("外置盘未挂载", "Drive Offline"))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((targetInfo.available ? Color.teal : Color.red).opacity(0.16), in: Capsule())
                        .foregroundStyle(targetInfo.available ? .teal : .red)

                    Spacer()

                    Text(targetInfo.available ? ByteFormatter.string(targetInfo.size) : L("离线", "Offline"))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(targetInfo.available ? .primary : .secondary)
                }

                Text(L("软链指向：", "Symlink: ") + "\(item.localPath)  →  \(targetInfo.path)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                if item.backupPath != nil {
                    HStack(spacing: 8) {
                        Image(systemName: "archivebox.fill")
                            .foregroundStyle(.orange)
                        Text(L(
                            "仍保留本地旧备份（占 \(ByteFormatter.string(item.backupSizeBytes))）。验证编译/插件正常后，点右侧「删除旧备份」即可真正释放内置盘空间！",
                            "Local backup preserved (\(ByteFormatter.string(item.backupSizeBytes))). Verify your apps work properly, then click \"Delete Backup\" to reclaim internal SSD space!"
                        ))
                        .font(.caption)
                    }
                    .padding(8)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }

                HStack(spacing: 10) {
                    Button(L("打开外置目录", "Reveal External"), action: onRevealTarget)
                        .font(.caption)
                        .buttonStyle(.link)
                        .disabled(!targetInfo.available)

                    Button(L("查看软链位置", "Reveal Symlink"), action: onRevealLocal)
                        .font(.caption)
                        .buttonStyle(.link)

                    Spacer()

                    if item.backupPath != nil {
                        Button(L("撤销并回滚", "Instant Rollback"), action: onRollback)
                            .controlSize(.small)
                            .disabled(isWorking)

                        Button {
                            onDeleteBackup()
                        } label: {
                            Label(
                                L("删除旧备份释放 \(ByteFormatter.string(item.backupSizeBytes))", "Delete Backup (\(ByteFormatter.string(item.backupSizeBytes)))"),
                                systemImage: "trash.fill"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.small)
                        .disabled(isWorking || !targetInfo.available)
                    } else {
                        Button(L("迁回内置盘", "Restore to Internal"), action: onRestore)
                            .controlSize(.small)
                            .disabled(isWorking || !targetInfo.available)
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
}

private struct MigrateConfirmSheet: View {
    let item: OffloadItem
    let volume: ExternalVolumeInfo?
    @Binding var keepBackup: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let dest = volume.map { "\($0.path)/\(OffloadMigrator.offloadRootFolderName)/\(item.offloadFolderName)" } ?? ""
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "externaldrive.fill.badge.plus")
                    .font(.largeTitle)
                    .foregroundStyle(.teal)
                VStack(alignment: .leading) {
                    Text(L("确认迁移「\(item.title)」", "Confirm Offload: \"\(item.title)\""))
                        .font(.title3.bold())
                    Text(L("大小约 \(ByteFormatter.string(item.localSizeBytes))", "Approx. \(ByteFormatter.string(item.localSizeBytes))"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L("源路径：", "Source: ") + item.localPath)
                Text(L("目标路径：", "Destination: ") + dest)
                Text(L(
                    "执行步骤：ditto 完整拷贝 → 体积完整性校验 → 原目录改名备份 → 原位置创建符号链接",
                    "Pipeline: ditto copy → integrity verification → rename source to .bak → create POSIX symlink"
                ))
            }
            .font(.caption.monospaced())
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

            if !item.runningAppNames.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(L(
                        "检测到可能占用该工具链的应用正在运行（\(item.runningAppNames.joined(separator: ", "))），建议先停止编译或退出相关 IDE。",
                        "Related apps currently running (\(item.runningAppNames.joined(separator: ", "))). Quit them before offloading."
                    ))
                    .font(.caption)
                }
                .padding(10)
                .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Toggle(
                L("先保留原目录 .bak 备份（推荐：验证工具链可用后再一键删除备份释放空间）", "Keep local .bak backup first (Recommended: delete after verifying symlink works)"),
                isOn: $keepBackup
            )
            .font(.callout)

            HStack {
                Spacer()
                Button(L("取消", "Cancel"), role: .cancel, action: onCancel)
                Button(L("开始无损迁移", "Start Offload"), action: onConfirm)
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
            }
        }
        .padding(20)
        .frame(width: 540)
    }
}
