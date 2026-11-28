import AppKit
import Combine
import SwiftUI

@main
enum AutoServiceApp {
    @MainActor static func main() {
        var arguments = Array(CommandLine.arguments.dropFirst())
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent
        if executable == "autoservice" || executable == "toolserv" || arguments.first == "--cli" {
            if arguments.first == "--cli" { arguments.removeFirst() }
            do {
                try AutoServiceCLI().run(arguments)
            } catch {
                FileHandle.standardError.write(Data("autoservice: \(error.localizedDescription)\n".utf8))
                exit(EXIT_FAILURE)
            }
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ServiceStore()
    private let navigation = DashboardNavigation()
    private let tooltipStore = HoverTooltipStore()
    private var statusItem: NSStatusItem?
    private var iconSubscription: AnyCancellable?
    private lazy var dashboard: NSPopover = {
        let content = ContentView(navigation: navigation)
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
            button.toolTip = "Auto Service"
            button.setAccessibilityLabel("Auto Service")
            button.target = self
            button.action = #selector(toggleDashboard)
            iconSubscription = store.$runtimes
                .map(MenuBarStatus.init)
                .removeDuplicates()
                .sink { [weak button] status in
                    button?.image = status.image
                    button?.setAccessibilityValue(status.description)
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
        let isOpening = !dashboard.isShown
        if isOpening { navigation.showList() }
        NSApp.activate(ignoringOtherApps: true)
        dashboard.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if let window = dashboard.contentViewController?.view.window {
            window.makeKey()
            if isOpening { window.makeFirstResponder(nil) }
        }
    }
}

private enum MenuBarStatus {
    case idle, active, failed

    init(_ runtimes: [String: ServiceRuntime]) {
        if runtimes.values.contains(where: { if case .failed = $0.state { true } else { false } }) {
            self = .failed
        } else {
            self = runtimes.values.contains(where: { $0.state.isActive }) ? .active : .idle
        }
    }

    var description: String {
        switch self {
        case .idle: "No active services"
        case .active: "Services active"
        case .failed: "Service failure"
        }
    }

    var image: NSImage? {
        if self == .failed {
            return NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: description)
        }
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let track = NSBezierPath(roundedRect: NSRect(x: 1, y: 3.5, width: 18, height: 11),
                                     xRadius: 5.5, yRadius: 5.5)
            track.lineWidth = 1.5
            track.stroke()
            let thumbX: CGFloat = self == .active ? 9.5 : 3.5
            NSBezierPath(ovalIn: NSRect(x: thumbX, y: 5.5, width: 7, height: 7)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
