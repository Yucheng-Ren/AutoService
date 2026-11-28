import Darwin
import Foundation

struct ServiceError: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

struct InstallationFailure: LocalizedError {
    let service: ServiceDefinition
    let reason: String
    var errorDescription: String? {
        "Saved \(service.id), but LaunchAgent installation failed. Retry after fixing: \(reason)"
    }
}

enum ServiceAction: String {
    case start, stop, restart, uninstall
}

struct ServiceRepository: Sendable {
    var manager = LaunchdServiceManager()

    // The data file is atomically replaced, so writers lock a separate, stable inode.
    private func withLock<T>(_ operation: () throws -> T) throws -> T {
        try manager.fileManager.createDirectory(at: manager.supportDirectory, withIntermediateDirectories: true)
        let lock = manager.supportDirectory.appendingPathComponent("services.lock")
        let fd = open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            if errno != EINTR { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        }
        return try operation()
    }

    func list() throws -> [ServiceDefinition] {
        if !manager.fileManager.fileExists(atPath: manager.configURL.path) {
            try withLock { try manager.ensureConfigExists() }
        }
        return try read()
    }

    private func read() throws -> [ServiceDefinition] {
        let data = try Data(contentsOf: manager.configURL)
        let decoder = JSONDecoder()
        let services: [ServiceDefinition]
        if let legacy = try? decoder.decode([ServiceDefinition].self, from: data) {
            services = legacy
        } else {
            services = try decoder.decode(ServiceConfigFile.self, from: data).services
        }
        guard Set(services.map(\.id)).count == services.count else {
            throw ServiceError("Duplicate service IDs in services.json.")
        }
        return services
    }

    private func write(_ services: [ServiceDefinition]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(ServiceConfigFile(services: services)).write(to: manager.configURL, options: .atomic)
    }

    func save(_ build: ([ServiceDefinition]) throws -> ServiceDefinition) throws -> ServiceDefinition {
        try withLock {
            try manager.ensureConfigExists()
            var services = try read()
            let service = try build(services)
            if let index = services.firstIndex(where: { $0.id == service.id }) {
                services[index] = service
            } else {
                let label = manager.label(for: service)
                guard !services.contains(where: { manager.label(for: $0).caseInsensitiveCompare(label) == .orderedSame }) else {
                    throw ServiceError("ID collides with an existing LaunchAgent filename.")
                }
                services.append(service)
            }
            try write(services)
            do {
                try manager.install(service)
            } catch {
                throw InstallationFailure(service: service, reason: error.localizedDescription)
            }
            return service
        }
    }

    func saveDraft(_ draft: ServiceDraft, replacing original: ServiceDefinition?) throws -> ServiceDefinition {
        try save { services in
            if let original {
                guard services.contains(original) else {
                    throw ServiceError("This service has changed. Reopen the editor to use its latest configuration.")
                }
                return try draft.makeService(id: original.id)
            }
            let id = ServiceID.uniqueID(for: draft.name, existingIDs: Set(services.map(\.id)))
            return try draft.makeService(id: id)
        }
    }

    func delete(_ original: ServiceDefinition) throws {
        try withLock {
            var services = try read()
            guard let index = services.firstIndex(of: original) else {
                throw ServiceError("Service changed. Reload before deleting it.")
            }
            try manager.uninstall(original)
            services.remove(at: index)
            try write(services)
        }
    }

    func perform(_ action: ServiceAction, id: String) throws {
        try withLock {
            try manager.ensureConfigExists()
            let service = try Self.find(id, in: read())
            switch action {
            case .start, .restart, .stop:
                let state = manager.state(for: service)
                if state.isExternal {
                    throw ServiceError("\(id) is running outside Auto Service.")
                }
                if action == .start && state.isActive { return }
                if action == .stop {
                    try manager.stop(service)
                } else {
                    try manager.start(service)
                }
            case .uninstall: try manager.uninstall(service)
            }
        }
    }

    static func find(_ id: String, in services: [ServiceDefinition]) throws -> ServiceDefinition {
        guard let service = services.first(where: { $0.id == id }) else {
            throw ServiceError("Unknown service ID: \(id)")
        }
        return service
    }
}
