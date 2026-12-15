import SwiftUI

struct GrowthRadarView: View {
    @Bindable var vm: AppViewModel

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if vm.snapshots.isEmpty {
                ContentUnavailableView(
                    "还没有空间快照",
                    systemImage: "chart.line.uptrend.xyaxis",
                    description: Text("点击右上角「立即拍摄快照」建立基线；过一天或几天后再拍一次，即可精准对比谁在偷偷涨空间。")
                )
            } else if vm.snapshots.count == 1, let first = vm.snapshots.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(.blue)
                            Text("已建立首份基线快照（\(Self.dateFormatter.string(from: first.timestamp))）。请过一段时间（如明天或几天后）再点击「拍摄新快照」，系统将自动计算每个目录的净增长量。")
                                .font(.callout)
                        }
                        .padding(14)
                        .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))

                        Text("当前监控目录基线大小")
                            .font(.headline)

                        ForEach(first.entries, id: \.path) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.label).font(.subheadline.weight(.medium))
                                    Text(entry.path).font(.caption2.monospaced()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ByteFormatter.string(entry.sizeBytes))
                                    .font(.subheadline.monospacedDigit())
                                Button {
                                    vm.revealInFinder(entry.path)
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 4)
                            Divider()
                        }
                    }
                    .padding(20)
                }
            } else {
                diffListView
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("空间增长雷达")
                    .font(.headline)
                Text("对比历史快照，一眼抓出过去几天往「系统数据」里塞垃圾的元凶")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if vm.snapshots.count >= 2 {
                Picker("对比基线", selection: $vm.selectedBaselineSnapshotID) {
                    ForEach(Array(vm.snapshots.dropFirst())) { snap in
                        Text(Self.dateFormatter.string(from: snap.timestamp))
                            .tag(UUID?.some(snap.id))
                    }
                }
                .frame(width: 220)
            }

            Button {
                Task { await vm.captureGrowthSnapshot() }
            } label: {
                if vm.isCapturingSnapshot {
                    ProgressView().controlSize(.small)
                } else {
                    Label("拍摄新快照", systemImage: "camera.metering.spot")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(vm.isCapturingSnapshot)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var diffListView: some View {
        let diffs = vm.growthDiffs
        return List {
            if let base = vm.baselineSnapshot, let latest = vm.latestSnapshot {
                let totalDelta = latest.diskUsedBytes - base.diskUsedBytes
                Section("磁盘总使用变化") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("对比区间：\(Self.dateFormatter.string(from: base.timestamp)) → \(Self.dateFormatter.string(from: latest.timestamp))")
                                .font(.subheadline)
                            Text("已用空间变化（正数为变大，负数为释放）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ByteFormatter.signedString(totalDelta))
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(totalDelta > 0 ? .red : (totalDelta < 0 ? .green : .secondary))
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("目录增长排行（按增量降序）") {
                ForEach(diffs) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.label)
                                .font(.subheadline.weight(.semibold))
                            Text(item.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(ByteFormatter.signedString(item.deltaBytes))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(item.deltaBytes > 50_000_000 ? .red : (item.deltaBytes < 0 ? .green : .secondary))
                            Text("\(ByteFormatter.string(item.previousBytes)) → \(ByteFormatter.string(item.currentBytes))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Button {
                            vm.revealInFinder(item.path)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .listStyle(.inset)
    }
}
