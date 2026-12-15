import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

@main
struct MacDiskGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("MacDiskGuard · 系统数据与缓存清理", id: "main") {
            ContentView(vm: viewModel)
                .frame(minWidth: 960, minHeight: 640)
        }
        .defaultSize(width: 1080, height: 720)

        MenuBarExtra {
            MenuBarView(vm: viewModel)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: viewModel.overview.isCriticalSpace ? "externaldrive.badge.exclamationmark" : "internaldrive.fill")
                Text(ByteFormatter.string(viewModel.overview.availableBytes))
                    .monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
