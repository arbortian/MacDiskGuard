import SwiftUI

struct DashboardView: View {
    @Bindable var vm: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerCard
                categoryGrid
                if !vm.overview.externalVolumes.isEmpty {
                    externalOffloadCard
                }
                topHogsCard
            }
            .padding(24)
        }
    }

    private var headerCard: some View {
        HStack(spacing: 24) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: vm.overview.usedRatio)
                    .stroke(
                        vm.overview.isCriticalSpace ? Color.red : (vm.overview.isLowSpace ? Color.orange : Color.blue),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.5), value: vm.overview.usedRatio)
                VStack(spacing: 2) {
                    Text("\(Int(vm.overview.usedRatio * 100))%")
                        .font(.title.bold().monospacedDigit())
                    Text(L("已使用", "Used"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 112, height: 112)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(vm.overview.volumeName)
                        .font(.title2.bold())
                    if vm.overview.isLowSpace {
                        Text(vm.overview.isCriticalSpace ? L("空间告急", "Critical Space") : L("空间偏低", "Low Space"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((vm.overview.isCriticalSpace ? Color.red : Color.orange).opacity(0.18), in: Capsule())
                            .foregroundStyle(vm.overview.isCriticalSpace ? .red : .orange)
                    }
                }

                Text(L(
                    "总容量 \(ByteFormatter.string(vm.overview.totalBytes)) · 当前剩余 \(ByteFormatter.string(vm.overview.availableBytes))",
                    "Capacity \(ByteFormatter.string(vm.overview.totalBytes)) · \(ByteFormatter.string(vm.overview.availableBytes)) available"
                ))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)

                Text(vm.scanStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button {
                        Task { await vm.startFullScan() }
                    } label: {
                        Label(vm.isScanning ? L("扫描中...", "Scanning...") : L("立即全面扫描", "Scan Now"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.isScanning)

                    Button {
                        vm.selectedTab = .cleaner
                    } label: {
                        Label(
                            L("去清理（安全可释 \(ByteFormatter.string(vm.safeCleanableBytes))）", "Clean (\(ByteFormatter.string(vm.safeCleanableBytes)) safe)"),
                            systemImage: "sparkles"
                        )
                    }
                    .buttonStyle(.bordered)
                    .disabled(vm.items.isEmpty)

                    Button {
                        Task {
                            await vm.captureGrowthSnapshot()
                            vm.selectedTab = .growthRadar
                        }
                    } label: {
                        Label(L("记录增长快照", "Capture Snapshot"), systemImage: "camera.metering.spot")
                    }
                    .buttonStyle(.bordered)
                    .disabled(vm.isCapturingSnapshot)
                }
                .padding(.top, 4)
            }
            Spacer()
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("系统数据与空间分布", "System Data & Storage Breakdown"))
                .font(.headline)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                ForEach(CleanCategory.allCases) { category in
                    let total = vm.categoryTotalBytes(category)
                    let count = vm.items.filter { $0.category == category }.count
                    Button {
                        vm.selectedTab = .cleaner
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: category.symbolName)
                                    .foregroundStyle(category.accentColor)
                                    .font(.title3)
                                Spacer()
                                Text(ByteFormatter.string(total))
                                    .font(.headline.monospacedDigit())
                            }
                            Text(category.localizedTitle)
                                .font(.subheadline.weight(.semibold))
                            Text(L("\(count) 项检测结果", "\(count) item(s) found"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var externalOffloadCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "externaldrive.fill.badge.checkmark")
                    .foregroundStyle(.teal)
                Text(L("检测到大容量外置磁盘（支持一键冷数据迁移）", "External Drive Detected (Zero-Loss Symlink Offload Ready)"))
                    .font(.headline)
                Spacer()
                Button {
                    vm.selectedTab = .offload
                } label: {
                    Label(L("去外置盘迁移", "Open Offload"), systemImage: "arrow.right.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .controlSize(.small)
            }
            Text(L(
                "内置盘空间紧张时，可将 ~/.platformio、~/.espressif、Xcode Archives 等大体积只读/开发工具链移动到外置盘并通过软链接挂载回原目录。",
                "Offload heavy toolchains (~/.platformio, ~/.espressif, Xcode Archives, Cargo, npm) to an APFS external drive via symlinks with zero breakage."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                ForEach(vm.overview.externalVolumes) { vol in
                    HStack(spacing: 8) {
                        Image(systemName: "externaldrive.fill")
                            .foregroundStyle(.teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vol.name)
                                .font(.subheadline.weight(.medium))
                            Text(L("可用 \(ByteFormatter.string(vol.availableBytes)) / \(ByteFormatter.string(vol.totalBytes))", "\(ByteFormatter.string(vol.availableBytes)) free / \(ByteFormatter.string(vol.totalBytes))"))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var topHogsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("当前占用 Top 6 大户", "Top 6 Storage Consumers"))
                    .font(.headline)
                Spacer()
                Button(L("查看全部", "View All")) {
                    vm.selectedTab = .cleaner
                }
                .buttonStyle(.link)
            }

            if vm.items.isEmpty {
                Text(vm.isScanning
                     ? L("正在扫描分析中...", "Scanning and analyzing...")
                     : L("暂无扫描结果，请点击上方“立即全面扫描”。", "No results yet. Click \"Scan Now\" above to start."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.vertical, 12)
            } else {
                let topItems = Array(vm.items.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(6))
                let maxBytes = max(topItems.first?.sizeBytes ?? 1, 1)

                VStack(spacing: 10) {
                    ForEach(topItems) { item in
                        HStack(spacing: 12) {
                            Image(systemName: item.risk.symbolName)
                                .foregroundStyle(item.risk.badgeColor)
                                .frame(width: 18)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(ByteFormatter.string(item.sizeBytes))
                                        .font(.subheadline.bold().monospacedDigit())
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.secondary.opacity(0.14))
                                        Capsule()
                                            .fill(item.category.accentColor.opacity(0.75))
                                            .frame(width: max(6, geo.size.width * CGFloat(item.sizeBytes) / CGFloat(maxBytes)))
                                    }
                                }
                                .frame(height: 6)
                            }

                            Button {
                                vm.revealInFinder(item.primaryPath)
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.borderless)
                            .help(L("在 Finder 中显示", "Reveal in Finder"))
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
    }
}
