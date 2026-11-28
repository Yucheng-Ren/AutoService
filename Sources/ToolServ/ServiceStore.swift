import AppKit
import Foundation
import SwiftUI

@MainActor
final class ServiceStore: ObservableObject {
    @Published private(set) var services: [ServiceDefinition] = []
    @Published private(set) var runtimes: [String: ServiceRuntime] = [:]
    @Published private(set) var isBusy = false
    @Published var message: String?

    let repository: ServiceRepository
    var manager: LaunchdServiceManager { repository.manager }

    init(repository: ServiceRepository = ServiceRepository()) {
        self.repository = repository
    }

    private var refreshTask: Task<Void, Never>?
    private var timer: Timer?
    private var didStart = false

    static func menuBarSystemImage(for runtimes: [String: ServiceRuntime]) -> String {
        if runtimes.values.contains(where: { if case .failed = $0.state { true } else { false } }) {
            return "exclamationmark.triangle"
        }

        if runtimes.values.contains(where: { $0.state.isActive }) {
            return "bolt.horizontal.circle.fill"
        }

        return "bolt.horizontal.circle"
    }

    var activeCount: Int {
        runtimes.values.filter { $0.state.isActive }.count
    }

    func start() {
        guard !didStart else {
            return
        }

        didStart = true
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func loadConfig() {
        do {
            let latest = try repository.list()
            if services != latest { services = latest }
            if message?.hasPrefix("Config error:") == true { message = nil }
        } catch {
            services = []
            message = "Config error: \(error.localizedDescription)"
        }
    }

    func refresh() {
        loadConfig()
        refreshTask?.cancel()

        let servicesSnapshot = services
        let managerSnapshot = manager

        refreshTask = Task {
            let results = await Task.detached(priority: .userInitiated) {
                managerSnapshot.runtimes(for: servicesSnapshot)
            }.value

            guard !Task.isCancelled else {
                return
            }

            runtimes = Dictionary(uniqueKeysWithValues: results.map { ($0.service.id, $0) })
        }
    }

    func startService(_ service: ServiceDefinition) {
        perform(.start, service, "Started \(service.name).")
    }

    func stopService(_ service: ServiceDefinition) {
        perform(.stop, service, "Stopped \(service.name).")
    }

    func restartService(_ service: ServiceDefinition) {
        perform(.restart, service, "Restarted \(service.name).")
    }

    @discardableResult
    func saveDraft(_ draft: ServiceDraft, replacing original: ServiceDefinition?) throws -> ServiceDefinition {
        defer { refresh() }
        do {
            let service = try repository.saveDraft(draft, replacing: original)
            message = "Saved \(service.name)."
            return service
        } catch let failure as InstallationFailure {
            message = failure.localizedDescription
            return failure.service
        }
    }

    func deleteService(_ service: ServiceDefinition) {
        let repository = repository
        runAction("Deleted \(service.name).") { try repository.delete(service) }
    }

    func uninstallService(_ service: ServiceDefinition) {
        perform(.uninstall, service, "Removed \(service.name) LaunchAgent.")
    }

    private func perform(_ action: ServiceAction, _ service: ServiceDefinition, _ success: String) {
        let repository = repository
        runAction(success) { try repository.perform(action, id: service.id) }
    }

    func openLogs() {
        manager.openLogsDirectory()
    }

    func openEndpoint(_ service: ServiceDefinition) {
        guard let url = service.resolvedEndpointURL else {
            return
        }

        openEndpoint(url)
    }

    func openEndpoint(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func quit() {
        NSApp.terminate(nil)
    }

    private func runAction(_ successMessage: String, action: @escaping @Sendable () throws -> Void) {
        guard !isBusy else {
            return
        }

        isBusy = true
        message = nil

        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try action()
                }.value

                message = successMessage
                refresh()
            } catch {
                message = error.localizedDescription
                refresh()
            }

            isBusy = false
        }
    }
}
