import AppKit
import Combine
import SwiftUI

@main
enum ToolServApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ServiceStore()
    private let tooltipStore = HoverTooltipStore()
    private var statusItem: NSStatusItem?
    private var iconSubscription: AnyCancellable?
    private lazy var dashboard: NSPopover = {
        let content = ContentView()
            .environmentObject(store)
            .environmentObject(tooltipStore)
            .frame(width: 440, height: 460)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: AnyView(content))
        return popover
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            button.toolTip = "ToolServ"
            button.setAccessibilityLabel("ToolServ")
            button.target = self
            button.action = #selector(toggleDashboard)
            iconSubscription = store.$runtimes
                .map(ServiceStore.menuBarSystemImage)
                .removeDuplicates()
                .sink { [weak button] symbol in
                    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "ToolServ")
                    image?.isTemplate = true
                    button?.image = image
                }
        }
        store.start()
    }

    @objc private func toggleDashboard() {
        if dashboard.isShown {
            dashboard.performClose(nil)
        } else {
            showDashboard()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboard()
        return false
    }

    private func showDashboard() {
        guard let button = statusItem?.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        dashboard.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        dashboard.contentViewController?.view.window?.makeKey()
    }
}
