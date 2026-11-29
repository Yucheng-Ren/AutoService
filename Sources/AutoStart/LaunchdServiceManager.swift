import Darwin
import AppKit
import Foundation

struct LaunchdServiceManager: Sendable {
    var homeDirectory = FileManager.default.homeDirectoryForCurrentUser

    var fileManager: FileManager {
        FileManager.default
    }

    var userDomain: String {
        "gui/\(getuid())"
    }

    var supportDirectory: URL {
        homeDirectory.appendingPathComponent(".toolserv", isDirectory: true)
    }

    var legacySupportDirectory: URL {
        homeDirectory.appendingPathComponent(".toolsev", isDirectory: true)
    }

    var configURL: URL {
        supportDirectory.appendingPathComponent("services.json")
    }

    var logsDirectory: URL {
        supportDirectory.appendingPathComponent("logs", isDirectory: true)
    }

    var binDirectory: URL {
        supportDirectory.appendingPathComponent("bin", isDirectory: true)
    }

    var launchAgentsDirectory: URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
    }

    func bootstrapTarget(for service: ServiceDefinition) -> String {
        "\(userDomain)/\(label(for: service))"
    }

    func label(for service: ServiceDefinition) -> String {
        "com.toolserv.service.\(sanitize(service.id))"
    }

    func legacyLabel(for service: ServiceDefinition) -> String {
        "com.toolsev.service.\(sanitize(service.id))"
    }

    func plistURL(for service: ServiceDefinition) -> URL {
        launchAgentsDirectory.appendingPathComponent("\(label(for: service)).plist")
    }

    func legacyPlistURL(for service: ServiceDefinition) -> URL {
        launchAgentsDirectory.appendingPathComponent("\(legacyLabel(for: service)).plist")
    }

    func runtimes(for services: [ServiceDefinition]) -> [ServiceRuntime] {
        let snapshots = processSnapshots()

        return services.map { service in
            let state = status(for: service, snapshots: snapshots)
            return ServiceRuntime(
                service: service,
                state: state,
                resourceUsage: resourceUsage(for: state, snapshots: snapshots),
                endpointURL: endpointURL(for: service, state: state, snapshots: snapshots)
            )
        }
    }

    func state(for service: ServiceDefinition) -> ServiceState {
        status(for: service, snapshots: processSnapshots())
    }

    private func status(
        for service: ServiceDefinition,
        snapshots: [ProcessSnapshot]
    ) -> ServiceState {
        if let state = launchctlStatus(for: bootstrapTarget(for: service)) {
            return state
        }

        if let state = launchctlStatus(for: "\(userDomain)/\(legacyLabel(for: service))") {
            return state
        }

        if let pid = processMatching(service, snapshots: snapshots) {
            return .external(pid: pid)
        }

        if let port = service.port, let pid = processListening(on: port) {
            return .external(pid: pid)
        }

        return .stopped
    }

    func start(_ service: ServiceDefinition) throws {
        try ensureSupportFiles()
        let plistURL = try writePlist(for: service)
        _ = try? Shell.run("/bin/launchctl", ["bootout", userDomain, plistURL.path])
        _ = try? Shell.run("/bin/launchctl", ["bootout", "\(userDomain)/\(legacyLabel(for: service))"])
        try removeLegacyLaunchAgentFile(for: service)

        let bootstrap = try Shell.run("/bin/launchctl", ["bootstrap", userDomain, plistURL.path])
        guard bootstrap.exitCode == 0 else {
            throw LaunchdError.commandFailed("launchctl bootstrap", bootstrap.stderrOrStdout)
        }

        let kickstart = try Shell.run("/bin/launchctl", ["kickstart", "-k", bootstrapTarget(for: service)])
        guard kickstart.exitCode == 0 else {
            throw LaunchdError.commandFailed("launchctl kickstart", kickstart.stderrOrStdout)
        }
    }

    func stop(_ service: ServiceDefinition) throws {
        let targets = [
            bootstrapTarget(for: service),
            "\(userDomain)/\(legacyLabel(for: service))"
        ]
        let results = try targets.map { target in
            try Shell.run("/bin/launchctl", ["bootout", target])
        }

        if results.contains(where: { $0.exitCode == 0 }) {
            return
        }

        guard results.allSatisfy(isMissingService) else {
            let output = results.map(\.stderrOrStdout).joined(separator: "\n")
            throw LaunchdError.commandFailed("launchctl bootout", output)
        }
    }

    func restart(_ service: ServiceDefinition) throws {
        try start(service)
    }

    func install(_ service: ServiceDefinition) throws {
        try ensureSupportFiles()
        _ = try writePlist(for: service)
    }

    func uninstall(_ service: ServiceDefinition) throws {
        _ = try? Shell.run("/bin/launchctl", ["bootout", bootstrapTarget(for: service)])
        _ = try? Shell.run("/bin/launchctl", ["bootout", "\(userDomain)/\(legacyLabel(for: service))"])
        let plistURL = plistURL(for: service)
        if fileManager.fileExists(atPath: plistURL.path) {
            try fileManager.removeItem(at: plistURL)
        }

        try removeLegacyLaunchAgentFile(for: service)
    }

    func removeLegacyLaunchAgentFile(for service: ServiceDefinition) throws {
        let legacyPlistURL = legacyPlistURL(for: service)
        if fileManager.fileExists(atPath: legacyPlistURL.path) {
            try fileManager.removeItem(at: legacyPlistURL)
        }
    }

    func ensureConfigExists() throws {
        try fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)

        let legacyConfigURL = legacySupportDirectory.appendingPathComponent("services.json")
        if !fileManager.fileExists(atPath: configURL.path),
           fileManager.fileExists(atPath: legacyConfigURL.path) {
            try fileManager.copyItem(at: legacyConfigURL, to: configURL)
        }

        guard !fileManager.fileExists(atPath: configURL.path) else {
            return
        }

        let emptyConfig = ServiceConfigFile(services: [])
        let data = try JSONEncoder.pretty.encode(emptyConfig)
        try data.write(to: configURL, options: .atomic)
    }

    func openLogsDirectory() {
        NSWorkspace.shared.open(logsDirectory)
    }

    func logURLs(for service: ServiceDefinition) -> (stdout: URL, stderr: URL) {
        let stem = sanitize(service.id)
        return (logsDirectory.appendingPathComponent("\(stem).out.log"),
                logsDirectory.appendingPathComponent("\(stem).err.log"))
    }

    private func writePlist(for service: ServiceDefinition) throws -> URL {
        try fileManager.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: logsDirectory, withIntermediateDirectories: true)

        let plistURL = plistURL(for: service)
        let runnerURL = try writeRunnerScript()
        let workingDirectory = resolveWorkingDirectory(service.workingDirectory)
        let pythonVirtualEnv = resolveOptionalPath(service.pythonVirtualEnv, relativeTo: workingDirectory) ?? ""
        let logs = logURLs(for: service)

        var plist: [String: Any] = [
            "Label": label(for: service),
            "ProgramArguments": [
                runnerURL.path,
                service.command,
                workingDirectory,
                pythonVirtualEnv
            ],
            "WorkingDirectory": workingDirectory,
            "RunAtLoad": service.autoStart,
            "KeepAlive": service.keepAlive,
            "StandardOutPath": logs.stdout.path,
            "StandardErrorPath": logs.stderr.path,
            "ProcessType": "Interactive"
        ]

        var environment = service.environment
        if !pythonVirtualEnv.isEmpty, environment["PATH"] == nil {
            // Venv services run without a login shell. Keep inherited paths first
            // and include common locations for tools installed outside the venv.
            let inherited = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            var paths = inherited.components(separatedBy: ":")
            let localBin = homeDirectory.appendingPathComponent(".local/bin").path
            for directory in [localBin, "/opt/homebrew/bin", "/usr/local/bin"] where !paths.contains(directory) {
                paths.append(directory)
            }
            environment["PATH"] = paths.joined(separator: ":")
        }
        if !environment.isEmpty {
            plist["EnvironmentVariables"] = environment
        }

        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try data.write(to: plistURL, options: .atomic)
        try removeLegacyLaunchAgentFile(for: service)
        return plistURL
    }

    private func ensureSupportFiles() throws {
        try fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: logsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: binDirectory, withIntermediateDirectories: true)
    }

    private func writeRunnerScript() throws -> URL {
        try fileManager.createDirectory(at: binDirectory, withIntermediateDirectories: true)
        let runnerURL = binDirectory.appendingPathComponent("toolserv-runner.zsh")
        let script = """
        #!/bin/zsh
        set -u

        command_string="$1"
        working_dir="${2:-$HOME}"
        python_venv="${3:-}"

        cd "$working_dir" || exit 72

        if [[ -n "$python_venv" ]]; then
          if [[ -f "$python_venv/bin/activate" ]]; then
            source "$python_venv/bin/activate"
          elif [[ -x "$python_venv/bin/python" ]]; then
            export VIRTUAL_ENV="$python_venv"
            export PATH="$python_venv/bin:$PATH"
          elif [[ -x "$python_venv" && "$(basename "$python_venv")" == python* ]]; then
            venv_bin="$(dirname "$python_venv")"
            export VIRTUAL_ENV="$(dirname "$venv_bin")"
            export PATH="$venv_bin:$PATH"
          else
            echo "Python virtual environment not found: $python_venv" >&2
            exit 73
          fi
        fi

        if [[ -n "$python_venv" ]]; then
          /bin/zsh -c "$command_string" &
        else
          /bin/zsh -lc "$command_string" &
        fi
        child_pid=$!

        stop_child() {
          kill -TERM "$child_pid" 2>/dev/null || true
          wait "$child_pid" 2>/dev/null
          exit 0
        }

        trap stop_child TERM INT
        wait "$child_pid"
        exit $?
        """

        try script.write(to: runnerURL, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: runnerURL.path)
        return runnerURL
    }

    private func resolveWorkingDirectory(_ rawPath: String?) -> String {
        guard let rawPath, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return homeDirectory.path
        }

        if rawPath == "~" {
            return homeDirectory.path
        }

        if rawPath.hasPrefix("~/") {
            return homeDirectory
                .appendingPathComponent(String(rawPath.dropFirst(2)))
                .path
        }

        return rawPath
    }

    private func resolveOptionalPath(_ rawPath: String?, relativeTo basePath: String) -> String? {
        guard let rawPath, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)

        if path == "~" {
            return homeDirectory.path
        }

        if path.hasPrefix("~/") {
            return homeDirectory
                .appendingPathComponent(String(path.dropFirst(2)))
                .path
        }

        if path.hasPrefix("/") {
            return path
        }

        return URL(fileURLWithPath: basePath)
            .appendingPathComponent(path)
            .standardizedFileURL
            .path
    }

    private func processListening(on port: Int) -> Int? {
        guard let result = try? Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"]),
              result.exitCode == 0
        else {
            return nil
        }

        return result.stdout
            .split(whereSeparator: \.isNewline)
            .compactMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .first
    }

    private func processMatching(
        _ service: ServiceDefinition,
        snapshots: [ProcessSnapshot]
    ) -> Int? {
        let command = service.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            return nil
        }

        let requiredWorkingDirectory = service.workingDirectory.flatMap { rawPath -> String? in
            let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : resolveWorkingDirectory(trimmed)
        }
        let snapshotsByPID = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.pid, $0) })
        var cwdCache: [Int: String?] = [:]

        for snapshot in snapshots where commandLineMatches(snapshot.command, command: command) {
            guard !isManagerProcess(snapshot.command) else {
                continue
            }

            guard let requiredWorkingDirectory else {
                return snapshot.pid
            }

            if processTreeContainsWorkingDirectory(
                snapshot.pid,
                requiredWorkingDirectory: requiredWorkingDirectory,
                snapshotsByPID: snapshotsByPID,
                cwdCache: &cwdCache
            ) {
                return snapshot.pid
            }
        }

        return nil
    }

    private func launchctlStatus(for target: String) -> ServiceState? {
        do {
            let result = try Shell.run("/bin/launchctl", ["print", target])
            guard result.exitCode == 0 else {
                return nil
            }

            if let pid = parsePID(from: result.stdout) {
                return .running(pid: pid)
            }

            if let exitCode = parseLastExitCode(from: result.stdout), exitCode != 0 {
                return .failed("Exited with code \(exitCode)")
            }

            return .loaded
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func processSnapshots() -> [ProcessSnapshot] {
        guard let result = try? Shell.run(
            "/bin/ps",
            ["-axo", "pid=,ppid=,pcpu=,rss=,command="]
        ),
              result.exitCode == 0
        else {
            return []
        }

        return result.stdout
            .split(whereSeparator: \.isNewline)
            .compactMap(ProcessSnapshot.init)
    }

    private func resourceUsage(
        for state: ServiceState,
        snapshots: [ProcessSnapshot]
    ) -> ServiceResourceUsage? {
        guard let rootPID = rootProcessID(for: state) else {
            return nil
        }

        let processIDs = descendantProcessIDs(rootPID: rootPID, snapshots: snapshots)
        let matchingSnapshots = snapshots.filter { processIDs.contains($0.pid) }

        guard !matchingSnapshots.isEmpty else {
            return nil
        }

        let cpuPercent = matchingSnapshots.reduce(0) { $0 + $1.cpuPercent }
        let memoryKilobytes = matchingSnapshots.reduce(UInt64(0)) { $0 + $1.residentMemoryKilobytes }

        return ServiceResourceUsage(
            cpuPercent: cpuPercent,
            memoryBytes: memoryKilobytes * 1_024
        )
    }

    private func endpointURL(
        for service: ServiceDefinition,
        state: ServiceState,
        snapshots: [ProcessSnapshot]
    ) -> URL? {
        if let url = service.resolvedEndpointURL {
            return url
        }

        guard let rootPID = rootProcessID(for: state) else {
            return nil
        }

        let processIDs = descendantProcessIDs(rootPID: rootPID, snapshots: snapshots)
        return detectedEndpointURL(for: processIDs, snapshots: snapshots)
    }

    private func rootProcessID(for state: ServiceState) -> Int? {
        switch state {
        case .running(let pid):
            return pid
        case .external(let pid):
            return pid
        case .loaded, .stopped, .failed:
            return nil
        }
    }

    private func detectedEndpointURL(
        for processIDs: Set<Int>,
        snapshots: [ProcessSnapshot]
    ) -> URL? {
        let snapshotsByPID = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.pid, $0) })
        guard let endpoint = listeningEndpoints(for: processIDs)
            .sorted(by: { lhs, rhs in
                endpointIsPreferred(lhs, over: rhs, snapshotsByPID: snapshotsByPID)
            })
            .first
        else {
            return nil
        }

        return URL(string: "http://localhost:\(endpoint.port)")
    }

    private func listeningEndpoints(for processIDs: Set<Int>) -> [ListeningEndpoint] {
        let pidList = processIDs.sorted().map(String.init).joined(separator: ",")
        guard !pidList.isEmpty,
              let result = try? Shell.run(
                "/usr/sbin/lsof",
                ["-P", "-n", "-a", "-p", pidList, "-iTCP", "-sTCP:LISTEN", "-Fpn"]
              ),
              result.exitCode == 0 || !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return []
        }

        var currentProcessID: Int?
        var endpoints = Set<ListeningEndpoint>()

        for line in result.stdout.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("p") {
                currentProcessID = Int(line.dropFirst())
                continue
            }

            guard line.hasPrefix("n"),
                  let currentProcessID,
                  let port = listeningPort(from: String(line.dropFirst()))
            else {
                continue
            }

            endpoints.insert(ListeningEndpoint(port: port, processID: currentProcessID))
        }

        return Array(endpoints)
    }

    private func listeningPort(from lsofName: String) -> Int? {
        let trimmed = lsofName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let separator = trimmed.lastIndex(of: ":") else {
            return nil
        }

        let suffix = trimmed[trimmed.index(after: separator)...]
        let digits = suffix.prefix { $0.isNumber }
        guard !digits.isEmpty,
              let port = Int(digits),
              (1...65535).contains(port)
        else {
            return nil
        }

        return port
    }

    private func endpointIsPreferred(
        _ lhs: ListeningEndpoint,
        over rhs: ListeningEndpoint,
        snapshotsByPID: [Int: ProcessSnapshot]
    ) -> Bool {
        let lhsCategory = endpointCategory(lhs, snapshotsByPID: snapshotsByPID)
        let rhsCategory = endpointCategory(rhs, snapshotsByPID: snapshotsByPID)
        if lhsCategory != rhsCategory {
            return lhsCategory < rhsCategory
        }

        let lhsRank = frontendPortRank(lhs.port) ?? lhs.port
        let rhsRank = frontendPortRank(rhs.port) ?? rhs.port
        if lhsRank != rhsRank {
            return lhsRank < rhsRank
        }

        if lhs.port != rhs.port {
            return lhs.port < rhs.port
        }

        return lhs.processID < rhs.processID
    }

    private func endpointCategory(
        _ endpoint: ListeningEndpoint,
        snapshotsByPID: [Int: ProcessSnapshot]
    ) -> Int {
        let command = snapshotsByPID[endpoint.processID]?.command.lowercased() ?? ""
        let frontendProcessIndicators = [
            "/vite",
            " vite",
            "next dev",
            "webpack-dev-server",
            "react-scripts",
            "astro dev",
            "svelte-kit",
            "ng serve"
        ]

        if frontendProcessIndicators.contains(where: { command.contains($0) }) {
            return 0
        }

        if frontendPortRank(endpoint.port) != nil {
            return 1
        }

        return 2
    }

    private func frontendPortRank(_ port: Int) -> Int? {
        [5173, 3000, 3001, 4200, 8080, 5174, 4173].firstIndex(of: port)
    }

    private func descendantProcessIDs(
        rootPID: Int,
        snapshots: [ProcessSnapshot]
    ) -> Set<Int> {
        let childrenByParent = Dictionary(grouping: snapshots, by: \.ppid)
        var processIDs: Set<Int> = [rootPID]
        var pendingPIDs = [rootPID]

        while let parentPID = pendingPIDs.popLast() {
            for child in childrenByParent[parentPID, default: []]
                where processIDs.insert(child.pid).inserted {
                pendingPIDs.append(child.pid)
            }
        }

        return processIDs
    }

    private func processTreeContainsWorkingDirectory(
        _ pid: Int,
        requiredWorkingDirectory: String,
        snapshotsByPID: [Int: ProcessSnapshot],
        cwdCache: inout [Int: String?]
    ) -> Bool {
        let requiredPath = standardizedPath(requiredWorkingDirectory)
        var currentPID: Int? = pid
        var visitedPIDs = Set<Int>()

        while let pid = currentPID,
              !visitedPIDs.contains(pid),
              let snapshot = snapshotsByPID[pid] {
            visitedPIDs.insert(pid)

            let cwd: String?
            if let cached = cwdCache[pid] {
                cwd = cached
            } else {
                cwd = processWorkingDirectory(pid)
                cwdCache[pid] = cwd
            }

            if let cwd, path(cwd, isInsideOrEqualTo: requiredPath) {
                return true
            }

            currentPID = snapshot.ppid > 1 ? snapshot.ppid : nil
        }

        return false
    }

    private func processWorkingDirectory(_ pid: Int) -> String? {
        guard let result = try? Shell.run("/usr/sbin/lsof", ["-a", "-p", "\(pid)", "-d", "cwd", "-Fn"]),
              result.exitCode == 0
        else {
            return nil
        }

        return result.stdout
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> String? in
                guard line.hasPrefix("n") else {
                    return nil
                }

                return String(line.dropFirst())
            }
            .first
    }

    private func commandLineMatches(_ commandLine: String, command: String) -> Bool {
        let haystack = normalizedCommand(commandLine)
        let needle = normalizedCommand(command)

        guard !needle.isEmpty else {
            return false
        }

        if haystack.contains(needle) {
            return true
        }

        let tokens = needle.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count > 1 else {
            return false
        }

        var searchRange = haystack.startIndex..<haystack.endIndex
        for token in tokens {
            guard let range = haystack.range(of: token, range: searchRange) else {
                return false
            }

            searchRange = range.upperBound..<haystack.endIndex
        }

        return true
    }

    private func normalizedCommand(_ command: String) -> String {
        command
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private func path(_ path: String, isInsideOrEqualTo requiredPath: String) -> Bool {
        let standardized = standardizedPath(path)
        return standardized == requiredPath || standardized.hasPrefix("\(requiredPath)/")
    }

    private func standardizedPath(_ path: String) -> String {
        let standardized = URL(fileURLWithPath: path)
            .standardizedFileURL
            .path

        guard standardized.count > 1, standardized.hasSuffix("/") else {
            return standardized
        }

        return String(standardized.dropLast())
    }

    private func isMissingService(_ result: CommandResult) -> Bool {
        let output = result.stderrOrStdout
        return output.contains("No such process") ||
            output.contains("Could not find service") ||
            output.contains("Bad request")
    }

    private func isManagerProcess(_ command: String) -> Bool {
        command.contains("/Auto Start.app/Contents/MacOS/AutoStart") ||
            command.contains("/Auto Service.app/Contents/MacOS/AutoService") ||
            command.contains("/debug/AutoStart") ||
            command.contains("/release/AutoStart") ||
            command.contains("/ToolServ.app/Contents/MacOS/ToolServ") ||
            command.contains(".build/debug/ToolServ") ||
            command.contains(".build/release/ToolServ")
    }

    private func parsePID(from launchctlOutput: String) -> Int? {
        let lines = launchctlOutput.split(whereSeparator: \.isNewline)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("pid = ") else {
                continue
            }

            let value = trimmed.replacingOccurrences(of: "pid = ", with: "")
            return Int(value)
        }
        return nil
    }

    private func parseLastExitCode(from launchctlOutput: String) -> Int? {
        let prefixes = ["last exit code = ", "last exit status = "]
        let lines = launchctlOutput.split(whereSeparator: \.isNewline)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

            for prefix in prefixes where trimmed.hasPrefix(prefix) {
                let value = trimmed.replacingOccurrences(of: prefix, with: "")
                return Int(value)
            }
        }

        return nil
    }

    private func sanitize(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let scalars = value.unicodeScalars.map { scalar in
            allowed.contains(scalar) ? Character(scalar) : "-"
        }
        let sanitized = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: ".-_"))
        return sanitized.isEmpty ? "service" : sanitized
    }
}

private struct ProcessSnapshot: Sendable {
    var pid: Int
    var ppid: Int
    var cpuPercent: Double
    var residentMemoryKilobytes: UInt64
    var command: String

    init?(_ line: Substring) {
        let parts = line
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)

        guard parts.count == 5,
              let pid = Int(parts[0]),
              let ppid = Int(parts[1]),
              let cpuPercent = Double(parts[2]),
              let residentMemoryKilobytes = UInt64(parts[3])
        else {
            return nil
        }

        self.pid = pid
        self.ppid = ppid
        self.cpuPercent = cpuPercent
        self.residentMemoryKilobytes = residentMemoryKilobytes
        command = String(parts[4])
    }
}

private struct ListeningEndpoint: Hashable, Sendable {
    var port: Int
    var processID: Int
}

enum LaunchdError: LocalizedError, Sendable {
    case commandFailed(String, String)

    var errorDescription: String? {
        switch self {
        case .commandFailed(let command, let output):
            return "\(command) failed: \(output.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
    }
}

private extension CommandResult {
    var stderrOrStdout: String {
        stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? stdout : stderr
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
