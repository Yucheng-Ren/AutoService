import Foundation

struct ServiceConfigFile: Codable, Sendable {
    var services: [ServiceDefinition]
}

struct ServiceDefinition: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var command: String
    var workingDirectory: String?
    var pythonVirtualEnv: String?
    var endpointURL: String?
    var autoStart: Bool
    var keepAlive: Bool
    var port: Int?
    var environment: [String: String]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case name
        case command
        case workingDirectory
        case pythonVirtualEnv
        case endpointURL
        case autoStart
        case keepAlive
        case port
        case environment
    }

    init(
        id: String,
        name: String,
        command: String,
        workingDirectory: String? = nil,
        pythonVirtualEnv: String? = nil,
        endpointURL: String? = nil,
        autoStart: Bool = false,
        keepAlive: Bool = false,
        port: Int? = nil,
        environment: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.command = command
        self.workingDirectory = workingDirectory
        self.pythonVirtualEnv = pythonVirtualEnv
        self.endpointURL = endpointURL
        self.autoStart = autoStart
        self.keepAlive = keepAlive
        self.port = port
        self.environment = environment
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? id
        command = try container.decode(String.self, forKey: .command)
        workingDirectory = try container.decodeIfPresent(String.self, forKey: .workingDirectory)
        pythonVirtualEnv = try container.decodeIfPresent(String.self, forKey: .pythonVirtualEnv)
        endpointURL = try container.decodeIfPresent(String.self, forKey: .endpointURL)
        autoStart = try container.decodeIfPresent(Bool.self, forKey: .autoStart) ?? false
        keepAlive = try container.decodeIfPresent(Bool.self, forKey: .keepAlive) ?? false
        port = try container.decodeIfPresent(Int.self, forKey: .port)
        environment = try container.decodeIfPresent([String: String].self, forKey: .environment) ?? [:]
    }
}

extension ServiceDefinition {
    var resolvedEndpointURL: URL? {
        if let endpointURL,
           let normalized = ServiceEndpoint.normalizedURLString(endpointURL),
           let url = URL(string: normalized) {
            return url
        }

        if let port {
            return URL(string: "http://localhost:\(port)")
        }

        return nil
    }
}

enum ServiceEndpoint {
    static func normalizedURLString(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        let candidate = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              components.host != nil,
              let url = components.url
        else {
            return nil
        }

        return url.absoluteString
    }
}

enum ServiceState: Equatable, Sendable {
    case running(pid: Int?)
    case loaded
    case external(pid: Int)
    case stopped
    case failed(String)

    var isActive: Bool {
        switch self {
        case .running, .external:
            return true
        case .loaded, .stopped, .failed:
            return false
        }
    }

    var canStop: Bool {
        switch self {
        case .running, .loaded, .failed:
            return true
        case .stopped, .external:
            return false
        }
    }

    var isExternal: Bool {
        if case .external = self {
            return true
        }
        return false
    }

    var title: String {
        switch self {
        case .running(let pid):
            if let pid {
                return "Running, PID \(pid)"
            }
            return "Running"
        case .loaded:
            return "Loaded"
        case .external(let pid):
            return "External, PID \(pid)"
        case .stopped:
            return "Stopped"
        case .failed(let message):
            return message
        }
    }
}

struct ServiceRuntime: Identifiable, Equatable, Sendable {
    var id: String { service.id }
    var service: ServiceDefinition
    var state: ServiceState
    var resourceUsage: ServiceResourceUsage?
    var endpointURL: URL?
}

struct ServiceResourceUsage: Equatable, Sendable {
    var cpuPercent: Double
    var memoryBytes: UInt64
}
