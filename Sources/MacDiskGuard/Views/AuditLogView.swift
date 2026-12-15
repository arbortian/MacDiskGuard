import SwiftUI

struct AuditLogView: View {
    @Bindable var vm: AppViewModel

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("清理审计日志", "Cleanup Audit Log"))
                        .font(.headline)
                    Text(L(
                        "累计实际释放空间：\(ByteFormatter.string(vm.totalFreedHistoryBytes))",
                        "Total space reclaimed: \(ByteFormatter.string(vm.totalFreedHistoryBytes))"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("清空日志", "Clear Log")) {
                    Task { await vm.clearAuditHistory() }
                }
                .controlSize(.small)
                .disabled(vm.auditLogs.isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            if vm.auditLogs.isEmpty {
                ContentUnavailableView(
                    L("暂无清理记录", "No Cleanup Records"),
                    systemImage: "clock.arrow.circlepath",
                    description: Text(L(
                        "执行演练或安全清理后，所有操作细节与释放体积都会记录在此。",
                        "Every dry run, cleanup, offload, and rollback is recorded here with exact bytes freed."
                    ))
                )
            } else {
                List(vm.auditLogs) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: entry.succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(entry.isDryRun ? .blue : (entry.succeeded ? .green : .red))
                            Text(entry.title)
                                .font(.subheadline.weight(.semibold))
                            if entry.isDryRun {
                                Text(L("演练", "Dry Run"))
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                            Spacer()
                            Text(ByteFormatter.string(entry.freedBytes))
                                .font(.subheadline.bold().monospacedDigit())
                        }

                        Text(entry.message)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(Self.dateFormatter.string(from: entry.timestamp))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
        }
    }
}
