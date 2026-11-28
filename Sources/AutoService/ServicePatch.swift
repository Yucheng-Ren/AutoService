import Foundation

struct ServicePatch {
    private let fields: [String: Any]
    let id: String

    init(data: Data) throws {
        guard let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = fields["id"] as? String, !id.isEmpty else {
            throw ServiceError("apply expects one JSON object with a nonempty string id.")
        }
        let known = Set(ServiceDefinition.CodingKeys.allCases.map(\.rawValue))
        if let unknown = Set(fields.keys).subtracting(known).sorted().first {
            throw ServiceError("Unknown service field: \(unknown)")
        }
        let nullable = ["port", "workingDirectory", "pythonVirtualEnv", "endpointURL"]
        for (key, value) in fields where value is NSNull && !nullable.contains(key) {
            throw ServiceError("\(key) cannot be null.")
        }
        self.fields = fields
        self.id = id
    }

    func merged(with services: [ServiceDefinition]) throws -> ServiceDefinition {
        let existing = services.first { $0.id == id }
        let base = existing ?? ServiceDefinition(id: id, name: id, command: "")
        if existing == nil {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
            guard id.unicodeScalars.allSatisfy(allowed.contains),
                  let first = id.unicodeScalars.first, CharacterSet.alphanumerics.contains(first),
                  let last = id.unicodeScalars.last, CharacterSet.alphanumerics.contains(last) else {
                throw ServiceError("Use letters, digits, dots, underscores or hyphens for id. Start and end with a letter or digit.")
            }
        }
        let data = try JSONEncoder().encode(base)
        guard var merged = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ServiceError("Could not encode the service definition.")
        }
        merged.merge(fields) { _, patch in patch }
        let service: ServiceDefinition
        do {
            service = try JSONDecoder().decode(ServiceDefinition.self, from: JSONSerialization.data(withJSONObject: merged))
        } catch DecodingError.typeMismatch(_, let context) {
            throw ServiceError("Invalid value for \(context.codingPath.map(\.stringValue).joined(separator: ".")). \(context.debugDescription)")
        }
        var draft = ServiceDraft(service: service)
        if fields["workingDirectory"] is String {
            let path = draft.workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty && !path.hasPrefix("/") && path != "~" && !path.hasPrefix("~/") {
                draft.workingDirectory = URL(fileURLWithPath: path).standardizedFileURL.path
            }
        }
        return try draft.makeService(id: id, environment: service.environment)
    }
}
