import Foundation

struct AutoServiceCLI {
    var repository = ServiceRepository()

    static let help = """
    Auto Service manages local macOS development services.

    autoservice apply [FILE|-]          Create or patch one service from JSON (default: stdin)
    autoservice status [ID] [--json]    Show state, PID and endpoint for one or all services
    autoservice start|stop|restart ID   Control a registered service
    autoservice logs ID                 Show the last 80 lines of stdout and stderr

    Example (run from the project directory):
      echo '{"id":"web","command":"npm run dev","workingDirectory":".","port":5173}' | autoservice apply
      autoservice start web
      autoservice status web --json
      echo '{"id":"web","autoStart":true}' | autoservice apply

    Fields: id, name, command, workingDirectory, pythonVirtualEnv, port, endpointURL,
            autoStart, keepAlive, environment (an object of string values).
    New services require id and command. Omitted fields retain their current values.
    Use null to clear an optional path, port or endpoint, and {} to clear environment.
    apply saves without starting. Restart a running service to use changed settings.
    status --json returns an array. An endpoint URL is an address, not a health check.
    """

    func run(_ arguments: [String]) throws {
        guard let command = arguments.first else { print(Self.help); return }
        let args = Array(arguments.dropFirst())
        switch command {
        case "help", "--help", "-h":
            print(Self.help)
        case "apply":
            guard args.count <= 1 else { throw ServiceError("Usage: autoservice apply [FILE|-]") }
            let input: Data
            if let file = args.first, file != "-" {
                input = try Data(contentsOf: URL(fileURLWithPath: file))
            } else {
                input = try FileHandle.standardInput.readToEnd() ?? Data()
            }
            let patch = try ServicePatch(data: input)
            let service = try repository.save { try patch.merged(with: $0) }
            try printJSON(["id": service.id, "result": "saved"])
        case "status":
            let json = args.contains("--json")
            let ids = args.filter { $0 != "--json" }
            guard ids.count <= 1, args.count == ids.count + (json ? 1 : 0) else {
                throw ServiceError("Usage: autoservice status [ID] [--json]")
            }
            let services = try repository.list()
            let selected = try ids.first.map { [try ServiceRepository.find($0, in: services)] } ?? services
            let rows = repository.manager.runtimes(for: selected).map(StatusRow.init)
            if json { try printJSON(rows) } else {
                print("ID\tSTATE\tPID\tENDPOINT")
                for row in rows {
                    print([row.id, row.state, row.pid.map(String.init) ?? "-", row.endpointURL ?? "-"].joined(separator: "\t"))
                }
            }
        case "start", "stop", "restart":
            guard args.count == 1, let action = ServiceAction(rawValue: command) else {
                throw ServiceError("Usage: autoservice \(command) ID")
            }
            try repository.perform(action, id: args[0])
            try printJSON(["id": args[0], "action": command])
        case "logs":
            guard args.count == 1 else { throw ServiceError("Usage: autoservice logs ID") }
            let service = try ServiceRepository.find(args[0], in: repository.list())
            let logs = repository.manager.logURLs(for: service)
            for (label, url) in [("stdout", logs.stdout), ("stderr", logs.stderr)] {
                print("== \(label) ==")
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                let result = try Shell.run("/usr/bin/tail", ["-n", "80", url.path])
                guard result.exitCode == 0 else { throw ServiceError(result.stderr) }
                print(result.stdout, terminator: result.stdout.hasSuffix("\n") ? "" : "\n")
            }
        default: throw ServiceError("Unknown command '\(command)'. Run autoservice --help.")
        }
    }

    private func printJSON(_ value: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        print(String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    private struct StatusRow: Encodable {
        let id: String
        let name: String
        let state: String
        var pid: Int?
        let endpointURL: String?
        var error: String?

        init(_ runtime: ServiceRuntime) {
            id = runtime.id
            name = runtime.service.name
            endpointURL = runtime.endpointURL?.absoluteString
            switch runtime.state {
            case .running(let pid): state = "running"; self.pid = pid
            case .external(let pid): state = "external"; self.pid = pid
            case .loaded: state = "loaded"
            case .stopped: state = "stopped"
            case .failed(let reason): state = "failed"; error = reason
            }
        }
    }
}
