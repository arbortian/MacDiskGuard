import SwiftUI

struct CleanerListView: View {
    @Bindable var vm: AppViewModel
    @State private var selectedCategory: CleanCategory? = nil
    @State private var riskFilter: RiskLevel? = nil
    @State private var searchText: String = ""
    @State private var showConfirmSheet: Bool = false

    private var filteredItems: [CleanItem] {
        vm.items.filter { item in
            if let cat = selectedCategory, item.category != cat { return false }
            if let risk = riskFilter, item.risk != risk { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let matchTitle = item.title.lowercased().contains(q)
                let matchDesc = item.description.lowercased().contains(q)
                let matchPath = item.primaryPath.lowercased().contains(q)
                if !(matchTitle || matchDesc || matchPath) { return false }
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            filterToolbar
            Divider()

            if filteredItems.isEmpty {
                ContentUnavailableView(
                    vm.isScanning ? L("正在扫描磁盘...", "Scanning disk...") : L("没有匹配的清理项", "No matching items"),
                    systemImage: "sparkles",
                    description: Text(vm.items.isEmpty
                                      ? L("请点击右上角「全面扫描」开始检测。", "Click \"Full Scan\" in the top right to start.")
                                      : L("尝试切换分类筛选或清空搜索关键词。", "Try changing the filter or clearing your search query."))
                )
            } else {
                List {
                    ForEach(CleanCategory.allCases) { category in
                        let catItems = filteredItems.filter { $0.category == category }
                        if !catItems.isEmpty {
                            Section {
                                ForEach(catItems) { item in
                                    CleanItemRow(
                                        item: item,
                                        onToggle: {
                                            vm.toggleSelection(for: item.id)
                                        },
                                        onReveal: {
                                            vm.revealInFinder(item.primaryPath)
                                        },
                                        onOffload: (item.category == .toolchainsAndPackages && item.risk == .protected)
                                            ? { vm.selectedTab = .offload }
                                            : nil
                                    )
                                }
                            } header: {
                                HStack {
                                    Label(category.localizedTitle, systemImage: category.symbolName)
                                        .font(.headline)
                                        .foregroundStyle(category.accentColor)
                                    Spacer()
                                    Text(ByteFormatter.string(catItems.reduce(0) { $0 + $1.sizeBytes }))
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            bottomActionBar
        }
        .sheet(isPresented: $showConfirmSheet) {
            CleanConfirmSheet(
                items: vm.selectedCleanableItems,
                totalBytes: vm.selectedCleanableBytes,
                isDryRun: vm.isDryRun
            ) {
                showConfirmSheet = false
                Task { await vm.executeSelectedClean() }
            } onCancel: {
                showConfirmSheet = false
            }
        }
    }

    private var filterToolbar: some View {
        HStack(spacing: 10) {
            Picker(L("分类", "Category"), selection: $selectedCategory) {
                Text(L("全部分类", "All Categories")).tag(CleanCategory?.none)
                ForEach(CleanCategory.allCases) { cat in
                    Text(cat.localizedTitle).tag(CleanCategory?.some(cat))
                }
            }
            .frame(width: 185)

            Picker(L("风险等级", "Risk"), selection: $riskFilter) {
                Text(L("全部等级", "All Levels")).tag(RiskLevel?.none)
                ForEach(RiskLevel.allCases, id: \.self) { risk in
                    Text(risk.localizedTitle).tag(RiskLevel?.some(risk))
                }
            }
            .frame(width: 155)

            TextField(L("搜索路径或名称...", "Search path or name..."), text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)

            Spacer()

            Button(L("仅选安全项", "Safe Only")) {
                vm.selectSafeOnly()
            }
            .controlSize(.small)

            Button(L("全不选", "Clear")) {
                vm.clearSelection()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var bottomActionBar: some View {
        HStack(spacing: 14) {
            Toggle(isOn: $vm.isDryRun) {
                Label(L("演练模式（只模拟不删文件）", "Dry Run (simulate without deleting)"), systemImage: "eye.fill")
                    .font(.callout)
            }
            .toggleStyle(.switch)

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(L("已选 \(vm.selectedCleanableItems.count) 项", "\(vm.selectedCleanableItems.count) selected"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(L("预计释放 \(ByteFormatter.string(vm.selectedCleanableBytes))", "Est. \(ByteFormatter.string(vm.selectedCleanableBytes))"))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(vm.selectedCleanableBytes > 0 ? .green : .secondary)
            }

            Button {
                showConfirmSheet = true
            } label: {
                if vm.isCleaning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label(
                        vm.isDryRun ? L("执行演练", "Run Simulation") : L("安全清理（优先进废纸篓）", "Safe Clean (Trash First)"),
                        systemImage: vm.isDryRun ? "play.fill" : "trash"
                    )
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(vm.isDryRun ? .blue : .green)
            .disabled(vm.selectedCleanableItems.isEmpty || vm.isCleaning || vm.isScanning)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

private struct CleanItemRow: View {
    let item: CleanItem
    let onToggle: () -> Void
    let onReveal: () -> Void
    let onOffload: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: checkboxSymbol)
                    .font(.title3)
                    .foregroundStyle(checkboxColor)
            }
            .buttonStyle(.plain)
            .disabled(!item.canClean)
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.body.weight(.semibold))

                    Label(item.risk.localizedTitle, systemImage: item.risk.symbolName)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(item.risk.badgeColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(item.risk.badgeColor)

                    if !item.runningAppNames.isEmpty {
                        Label(
                            L("运行中: \(item.runningAppNames.joined(separator: ", "))", "Running: \(item.runningAppNames.joined(separator: ", "))"),
                            systemImage: "bolt.fill"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red.opacity(0.14), in: Capsule())
                        .foregroundStyle(.red)
                    }

                    Spacer()

                    Text(ByteFormatter.string(item.sizeBytes))
                        .font(.headline.monospacedDigit())
                }

                Text(item.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !item.advice.isEmpty {
                    Text(L("建议：\(item.advice)", "Tip: \(item.advice)"))
                        .font(.caption)
                        .foregroundStyle(.primary.opacity(0.82))
                }

                HStack(spacing: 10) {
                    Text(item.primaryPath)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if item.paths.count > 1 {
                        Text(L("等 \(item.paths.count) 个路径", "+ \(item.paths.count) paths"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Spacer()

                    if let onOffload {
                        Button(L("去外置盘迁移", "Offload to Drive"), action: onOffload)
                            .font(.caption)
                            .buttonStyle(.borderedProminent)
                            .tint(.teal)
                            .controlSize(.mini)
                    }

                    Button(L("在 Finder 中打开", "Reveal in Finder"), action: onReveal)
                        .font(.caption)
                        .buttonStyle(.link)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var checkboxSymbol: String {
        if !item.canClean { return "lock.circle" }
        return item.isSelected ? "checkmark.circle.fill" : "circle"
    }

    private var checkboxColor: Color {
        if !item.canClean { return .secondary.opacity(0.5) }
        return item.isSelected ? .accentColor : .secondary
    }
}

private struct CleanConfirmSheet: View {
    let items: [CleanItem]
    let totalBytes: Int64
    let isDryRun: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: isDryRun ? "eye.circle.fill" : "trash.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(isDryRun ? .blue : .orange)
                VStack(alignment: .leading) {
                    Text(isDryRun ? L("确认执行演练模拟", "Confirm Dry Run Simulation") : L("确认安全清理以下项目", "Confirm Safe Cleanup"))
                        .font(.title3.bold())
                    Text(L(
                        "共 \(items.count) 项，预计释放 \(ByteFormatter.string(totalBytes))",
                        "\(items.count) item(s), estimated \(ByteFormatter.string(totalBytes)) recoverable"
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }

            let runningWarnings = items.filter { !$0.runningAppNames.isEmpty }
            if !runningWarnings.isEmpty && !isDryRun {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(L(
                        "注意：有 \(runningWarnings.count) 项对应的应用正在运行，强烈建议先退出对应应用再清理。",
                        "Warning: \(runningWarnings.count) item(s) belong to currently running apps. Quit them first for best results."
                    ))
                    .font(.caption)
                }
                .padding(10)
                .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            List(items) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.subheadline.weight(.medium))
                        Text(actionSummary(item.action))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(ByteFormatter.string(item.sizeBytes))
                        .font(.subheadline.monospacedDigit())
                }
            }
            .frame(minHeight: 160, maxHeight: 260)

            HStack {
                Spacer()
                Button(L("取消", "Cancel"), role: .cancel, action: onCancel)
                Button(isDryRun ? L("开始演练", "Start Dry Run") : L("确认执行", "Clean Now"), action: onConfirm)
                    .buttonStyle(.borderedProminent)
                    .tint(isDryRun ? .blue : .green)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func actionSummary(_ action: CleanAction) -> String {
        switch action {
        case .trashPath, .trashContents:
            return L("动作：移入废纸篓（可随时从废纸篓还原）", "Action: Move to Trash (recoverable anytime)")
        case .adminDelete:
            return L("动作：请求管理员密码后彻底移除升级残留", "Action: Request administrator password to remove upgrade leftovers")
        case .command(_, _, let display):
            return L("动作：执行官方命令 `\(display)`", "Action: Run official CLI `\(display)`")
        case .inspectOnly:
            return L("动作：仅展示", "Action: Inspect only")
        }
    }
}
