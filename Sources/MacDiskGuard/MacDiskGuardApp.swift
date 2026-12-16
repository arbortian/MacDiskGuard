import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private weak var viewModel: AppViewModel?
    private var menuBarHost: NSHostingController<MenuBarView>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    @MainActor
    func bind(viewModel: AppViewModel) {
        guard self.viewModel !== viewModel else { return }
        self.viewModel = viewModel
        setupStatusItem(with: viewModel)
    }

    @MainActor
    private func setupStatusItem(with viewModel: AppViewModel) {
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            statusItem = item
            if let button = item.button {
                button.image = NSImage(systemSymbolName: "internaldrive.fill", accessibilityDescription: "MacDiskGuard")
                button.imagePosition = .imageLeading
                button.action = #selector(togglePopover(_:))
                button.target = self
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
        }

        let root = MenuBarView(vm: viewModel, onOpenMainWindow: { [weak self] in
            self?.openMainWindow()
        })
        let host = NSHostingController(rootView: root)
        menuBarHost = host

        let pop = popover ?? NSPopover()
        pop.contentSize = NSSize(width: 300, height: 280)
        pop.behavior = .transient
        pop.contentViewController = host
        popover = pop

        refreshStatusTitle()
    }

    @MainActor
    func refreshStatusTitle() {
        guard let button = statusItem?.button, let viewModel else { return }
        let freeText = ByteFormatter.string(viewModel.overview.availableBytes)
        button.title = " \(freeText)"
        let symbol = viewModel.overview.isCriticalSpace
            ? "externaldrive.badge.exclamationmark"
            : "internaldrive.fill"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "MacDiskGuard")
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            Task { @MainActor in
                if let viewModel {
                    menuBarHost?.rootView = MenuBarView(vm: viewModel, onOpenMainWindow: { [weak self] in
                        self?.openMainWindow()
                    })
                    refreshStatusTitle()
                }
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    @MainActor
    private func openMainWindow() {
        popover?.performClose(nil)
        if let window = NSApp.windows.first(where: { $0.isVisible || $0.canBecomeMain }) ?? NSApp.windows.first {
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct MacDiskGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(vm: viewModel)
                .environmentObject(LanguageManager.shared)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    appDelegate.bind(viewModel: viewModel)
                }
                .onReceive(viewModel.$overview) { _ in
                    appDelegate.refreshStatusTitle()
                }
        }
    }
}
