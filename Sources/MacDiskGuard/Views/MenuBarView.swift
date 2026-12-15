import AppKit
import SwiftUI

struct MenuBarView: View {
    @Bindable var vm: AppViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.overview.volumeName)
                        .font(.headline)
                    Text("可用 \(ByteFormatter.string(vm.overview.availableBytes)) / \(ByteFormatter.string(vm.overview.totalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int(vm.overview.usedRatio * 100))%")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(vm.overview.isCriticalSpace ? .red : (vm.overview.isLowSpace ? .orange : .primary))
            }

            ProgressView(value: vm.overview.usedRatio)
                .tint(vm.overview.isCriticalSpace ? .red : (vm.overview.isLowSpace ? .orange : .blue))

            Divider()

            if vm.items.isEmpty {
                Text(vm.isScanning ? "正在扫描..." : "尚未扫描，点击下方开始检查")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Top 3 占用大户")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(Array(vm.items.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(3))) { item in
                    HStack {
                        Text(item.title)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Text(ByteFormatter.string(item.sizeBytes))
                            .font(.caption.bold().monospacedDigit())
                    }
                }
            }

            Divider()

            HStack {
                Button("打开主窗口") {
                    openWindow(id: "main")
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(vm.isScanning ? "扫描中..." : "刷新扫描") {
                    Task { await vm.startFullScan() }
                }
                .controlSize(.small)
                .disabled(vm.isScanning)

                Spacer()

                Button("退出") {
                    NSApplication.shared.terminate(nil)
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}
