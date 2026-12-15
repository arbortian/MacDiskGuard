import SwiftUI

struct SpaceExplorerView: View {
    @Bindable var vm: AppViewModel

    private var shortcuts: [(title: String, path: String)] {
        [
            ("~/Library", "~/Library"),
            ("Application Support", "~/Library/Application Support"),
            ("Developer", "~/Library/Developer"),
            (L("用户主目录 (~)", "Home (~)"), "~"),
            ("/Library", "/Library"),
            ("AssetsV2", "/System/Library/AssetsV2"),
            ("/Users/Shared", "/Users/Shared")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            shortcutBar
            Divider()
            pathHeaderBar
            Divider()

            if vm.isExplorerLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(L("正在安全计算 \(vm.explorerPath) 下各子目录真实占用...", "Calculating real disk usage inside \(vm.explorerPath)..."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vm.explorerNodes.isEmpty {
                ContentUnavailableView(
                    L("空目录或无权访问", "Empty Directory or No Permission"),
                    systemImage: "folder",
                    description: Text(L("路径：", "Path: ") + vm.explorerPath)
                )
            } else {
                let maxSize = max(vm.explorerNodes.first?.sizeBytes ?? 1, 1)
                let totalSize = vm.explorerNodes.reduce(0) { $0 + $1.sizeBytes }

                List(vm.explorerNodes) { node in
                    HStack(spacing: 12) {
                        Image(systemName: node.isSymlink ? "link" : (node.isDirectory ? "folder.fill" : "doc.fill"))
                            .foregroundStyle(node.isDirectory ? .blue : .secondary)
                            .frame(width: 20)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(node.name)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                Text(ByteFormatter.string(node.sizeBytes))
                                    .font(.subheadline.bold().monospacedDigit())
                                if totalSize > 0 {
                                    Text(String(format: "%.1f%%", Double(node.sizeBytes) / Double(totalSize) * 100))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 48, alignment: .trailing)
                                }
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.secondary.opacity(0.14))
                                    Capsule()
                                        .fill(Color.accentColor.opacity(0.7))
                                        .frame(width: max(4, geo.size.width * CGFloat(node.sizeBytes) / CGFloat(maxSize)))
                                }
                            }
                            .frame(height: 5)
                        }

                        if node.isDirectory && !node.isSymlink {
                            Button(L("下钻", "Open")) {
                                Task { await vm.loadExplorerDirectory(node.path) }
                            }
                            .controlSize(.small)
                        }

                        Button {
                            vm.revealInFinder(node.path)
                        } label: {
                            Image(systemName: "arrow.up.forward.square")
                        }
                        .buttonStyle(.borderless)
                        .help(L("在 Finder 中打开", "Reveal in Finder"))
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        if node.isDirectory && !node.isSymlink {
                            Task { await vm.loadExplorerDirectory(node.path) }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .task {
            if vm.explorerNodes.isEmpty {
                await vm.loadExplorerDirectory(vm.explorerPath)
            }
        }
    }

    private var shortcutBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text(L("常用入口：", "Shortcuts:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(shortcuts, id: \.path) { item in
                    Button(item.title) {
                        Task { await vm.loadExplorerDirectory(item.path) }
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var pathHeaderBar: some View {
        HStack(spacing: 10) {
            Button {
                Task { await vm.navigateExplorerUp() }
            } label: {
                Label(L("上一级", "Up"), systemImage: "chevron.left")
            }
            .controlSize(.small)
            .disabled(vm.explorerPath == "/" || vm.isExplorerLoading)

            Text(vm.explorerPath)
                .font(.caption.monospaced())
                .lineLimit(1)
                .truncationMode(.head)

            Spacer()

            Button(L("刷新", "Refresh")) {
                Task { await vm.loadExplorerDirectory(vm.explorerPath) }
            }
            .controlSize(.small)
            .disabled(vm.isExplorerLoading)

            Button(L("在 Finder 中打开", "Reveal in Finder")) {
                vm.revealInFinder(vm.explorerPath)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
