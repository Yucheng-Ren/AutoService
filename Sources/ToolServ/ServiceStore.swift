import AppKit
import Foundation
import SwiftUI

@MainActor
final class ServiceStore: ObservableObject {
    @Published private(set) var services: [ServiceDefinition] = []
    @Published private(set) var runtimes: [String: ServiceRuntime] = [:]
    @Published private(set) var isBusy = false
    @Published var message: String?

    let manager = LaunchdServiceManager()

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
        loadConfig()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func loadConfig() {
        do {
            try manager.ensureConfigExists()
            let data = try Data(contentsOf: manager.configURL)
            let decoder = JSONDecoder()

            if let file = try? decoder.decode(ServiceConfigFile.self, from: data) {
                services = file.services
            } else {
                services = try decoder.decode([ServiceDefinition].self, from: data)
            }

            message = services.isEmpty ? "No services configured." : nil
        } catch {
            services = []
            runtimes = [:]
            message = "Config error: \(error.localizedDescription)"
        }
    }

    func refresh() {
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
        let manager = manager
        runAction("Started \(service.name).") {
            try manager.start(service)
        }
    }

    func stopService(_ service: ServiceDefinition) {
        let manager = manager
        runAction("Stopped \(service.name).") {
            try manager.stop(service)
        }
    }

    func restartService(_ service: ServiceDefinition) {
        let manager = manager
        runAction("Restarted \(service.name).") {
            try manager.restart(service)
        }
    }

    @discardableResult
    func saveDraft(_ draft: ServiceDraft, replacing originalID: String?) throws -> ServiceDefinition {
        let id = originalID ?? ServiceID.uniqueID(
            for: draft.name,
            existingIDs: Set(services.map(\.id))
        )
        let service = try draft.makeService(id: id)
        var nextServices = services

        if let originalID {
            guard let index = nextServices.firstIndex(where: { $0.id == originalID }) else {
                throw ServiceStoreError.serviceNotFound
            }

            nextServices[index] = service
        } else {
            nextServices.append(service)
        }

        try persistServices(nextServices)
        services = nextServices

        do {
            try manager.install(service)
            message = "Saved \(service.name)."
        } catch {
            message = "Saved \(service.name), but LaunchAgent update failed: \(error.localizedDescription)"
        }

        refresh()
        return service
    }

    func deleteService(_ service: ServiceDefinition) {
        guard !isBusy else {
            return
        }

        let nextServices = services.filter { $0.id != service.id }
        let manager = manager

        do {
            try persistServices(nextServices)
            services = nextServices
            runtimes[service.id] = nil
        } catch {
            message = error.localizedDescription
            return
        }

        isBusy = true
        message = nil

        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try manager.uninstall(service)
                }.value

                message = "Deleted \(service.name)."
            } catch {
                message = "Deleted \(service.name), but LaunchAgent removal failed: \(error.localizedDescription)"
            }

            refresh()
            isBusy = false
        }
    }

    func uninstallService(_ service: ServiceDefinition) {
        let manager = manager
        runAction("Removed \(service.name) LaunchAgent.") {
            try manager.uninstall(service)
        }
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

    private func persistServices(_ services: [ServiceDefinition]) throws {
        try manager.ensureConfigExists()
        let file = ServiceConfigFile(services: services)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(file)
        try data.write(to: manager.configURL, options: .atomic)
    }
}

enum ServiceStoreError: LocalizedError {
    case serviceNotFound

    var errorDescription: String? {
        switch self {
        case .serviceNotFound:
            return "Service no longer exists."
        }
    }
}
