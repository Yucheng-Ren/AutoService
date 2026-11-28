import Foundation

struct ServiceDraft: Equatable {
    var name = ""
    var command = ""
    var workingDirectory = ""
    var pythonVirtualEnv = ""
    var endpointURL = ""
    var port = ""
    var autoStart = false
    var keepAlive = false
    var environmentText = ""

    init() {}

    init(service: ServiceDefinition) {
        name = service.name
        command = service.command
        workingDirectory = service.workingDirectory ?? ""
        pythonVirtualEnv = service.pythonVirtualEnv ?? ""
        endpointURL = service.endpointURL ?? ""
        port = service.port.map(String.init) ?? ""
        autoStart = service.autoStart
        keepAlive = service.keepAlive
        environmentText = service.environment
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "\n")
    }

    func makeService(id: String) throws -> ServiceDefinition {
        try makeService(id: id, environment: parsedEnvironment())
    }

    func makeService(id: String, environment: [String: String]) throws -> ServiceDefinition {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDirectory = workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVirtualEnv = pythonVirtualEnv.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEndpoint = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPort = port.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedName.isEmpty else {
            throw ServiceDraftError.missingName
        }

        guard !trimmedCommand.isEmpty else {
            throw ServiceDraftError.missingCommand
        }

        let parsedPort: Int?
        if trimmedPort.isEmpty {
            parsedPort = nil
        } else if let value = Int(trimmedPort), (1...65535).contains(value) {
            parsedPort = value
        } else {
            throw ServiceDraftError.invalidPort
        }

        let normalizedEndpoint: String?
        if trimmedEndpoint.isEmpty {
            normalizedEndpoint = nil
        } else if let value = ServiceEndpoint.normalizedURLString(trimmedEndpoint) {
            normalizedEndpoint = value
        } else {
            throw ServiceDraftError.invalidEndpoint
        }

        return ServiceDefinition(
            id: id,
            name: trimmedName,
            command: trimmedCommand,
            workingDirectory: trimmedDirectory.isEmpty ? nil : trimmedDirectory,
            pythonVirtualEnv: trimmedVirtualEnv.isEmpty ? nil : trimmedVirtualEnv,
            endpointURL: normalizedEndpoint,
            autoStart: autoStart,
            keepAlive: keepAlive,
            port: parsedPort,
            environment: environment
        )
    }

    private func parsedEnvironment() throws -> [String: String] {
        var environment: [String: String] = [:]

        for rawLine in environmentText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else {
                continue
            }

            guard let separator = line.firstIndex(of: "=") else {
                throw ServiceDraftError.invalidEnvironment(line)
            }

            let key = line[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = line[line.index(after: separator)...]

            guard !key.isEmpty else {
                throw ServiceDraftError.invalidEnvironment(line)
            }

            environment[key] = String(value)
        }

        return environment
    }
}

enum ServiceDraftError: LocalizedError {
    case missingName
    case missingCommand
    case invalidPort
    case invalidEndpoint
    case invalidEnvironment(String)

    var errorDescription: String? {
        switch self {
        case .missingName:
            return "Service name is required."
        case .missingCommand:
            return "Command is required."
        case .invalidPort:
            return "Port must be a number between 1 and 65535."
        case .invalidEndpoint:
            return "Endpoint must be an http or https URL."
        case .invalidEnvironment(let line):
            return "Environment entry must use KEY=value: \(line)"
        }
    }
}

enum ServiceID {
    static func uniqueID(for name: String, existingIDs: Set<String>) -> String {
        let base = slug(name)
        var candidate = base
        var suffix = 2

        while existingIDs.contains(candidate) {
            candidate = "\(base)-\(suffix)"
            suffix += 1
        }

        return candidate
    }

    private static func slug(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let lowercased = value.lowercased()
        var output = ""
        var previousWasSeparator = false

        for scalar in lowercased.unicodeScalars {
            if allowed.contains(scalar) {
                output.unicodeScalars.append(scalar)
                previousWasSeparator = false
            } else if !previousWasSeparator {
                output.append("-")
                previousWasSeparator = true
            }
        }

        let trimmed = output.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return trimmed.isEmpty ? "service" : trimmed
    }
}
