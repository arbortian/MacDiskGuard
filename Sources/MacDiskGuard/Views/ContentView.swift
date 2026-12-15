import SwiftUI

struct ContentView: View {
    @Bindable var vm: AppViewModel

    var body: some View {
        NavigationSplitView {
            List(SidebarTab.allCases, selection: $vm.selectedTab) { tab in
                Label {
                    HStack {
                        Text(tab.rawValue)
                        Spacer()
                        if tab == .cleaner && vm.safeCleanableBytes > 0 {
                            Text(ByteFormatter.string(vm.safeCleanableBytes))
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.18), in: Capsule())
                                .foregroundStyle(.green)
                        } else if tab == .appStorage && vm.orphanAppCount > 0 {
                            Text("\(vm.orphanAppCount) 残留")
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)
                        } else if tab == .offload && vm.totalLocalOffloadableBytes > 0 {
                            Text(ByteFormatter.string(vm.totalLocalOffloadableBytes))
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.teal.opacity(0.18), in: Capsule())
                                .foregroundStyle(.teal)
                        }
                    }
                } icon: {
                    Image(systemName: tab.symbolName)
                }
                .tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 185, ideal: 210)
            .safeAreaInset(edge: .bottom) {
                sidebarDiskFooter
            }
        } detail: {
            VStack(spacing: 0) {
                if !vm.hasFullDiskAccess {
                    fullDiskAccessBanner
                }

                if let banner = vm.lastCleanBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(banner)
                            .font(.callout)
                        Spacer()
                        Button("关闭") {
                            vm.lastCleanBanner = nil
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.green.opacity(0.12))
                }

                Group {
                    switch vm.selectedTab {
                    case .dashboard:
                        DashboardView(vm: vm)
                    case .cleaner:
                        CleanerListView(vm: vm)
                    case .appStorage:
                        AppStorageView(vm: vm)
                    case .offload:
                        OffloadView(vm: vm)
                    case .growthRadar:
                        GrowthRadarView(vm: vm)
                    case .explorer:
                        SpaceExplorerView(vm: vm)
                    case .auditLog:
                        AuditLogView(vm: vm)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if vm.isScanning {
                    ProgressView(value: vm.scanProgress)
                        .frame(width: 90)
                }
                Button {
                    Task { await vm.startFullScan() }
                } label: {
                    Label(vm.isScanning ? "扫描中..." : "全面扫描", systemImage: "magnifyingglass")
                }
                .disabled(vm.isScanning || vm.isCleaning)
            }
        }
        .task {
            if vm.items.isEmpty {
                await vm.startFullScan()
            }
            if vm.offloadItems.isEmpty {
                await vm.refreshOffloadItems()
            }
        }
    }

    private var fullDiskAccessBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.trianglebadge.exclamationmark.fill")
                .foregroundStyle(.orange)
            Text("建议授予「完全磁盘访问权限」（若系统设置里已打开开关仍提示，请先 `-` 移除旧条目再重新添加并重启 App）。")
                .font(.callout)
            Spacer()
            Button("前往系统设置") {
                vm.openFullDiskAccessSettings()
            }
            .controlSize(.small)
            Button("刷新状态") {
                vm.refreshDiskOverview()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.14))
    }

    private var sidebarDiskFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                Text(vm.overview.volumeName)
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("剩 \(ByteFormatter.string(vm.overview.availableBytes))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(vm.overview.isCriticalSpace ? .red : (vm.overview.isLowSpace ? .orange : .secondary))
            }
            ProgressView(value: vm.overview.usedRatio)
                .tint(vm.overview.isCriticalSpace ? .red : (vm.overview.isLowSpace ? .orange : .blue))
            Text("\(ByteFormatter.string(vm.overview.usedBytes)) / \(ByteFormatter.string(vm.overview.totalBytes))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }
}
