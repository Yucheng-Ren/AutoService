import XCTest
@testable import AutoService

final class ServiceRepositoryTests: XCTestCase {
    private func temporaryRepository() -> ServiceRepository {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return ServiceRepository(manager: LaunchdServiceManager(homeDirectory: directory))
    }

    @discardableResult
    private func apply(_ json: String, to repository: ServiceRepository) throws -> ServiceDefinition {
        let patch = try ServicePatch(data: Data(json.utf8))
        return try repository.save { try patch.merged(with: $0) }
    }

    @MainActor
    func testMenuRefreshAndConflictingEdits() throws {
        let repository = temporaryRepository()
        let menu = ServiceStore(repository: repository)
        let old = try apply(#"{"id":"api","command":"python app.py","autoStart":true,"environment":{"A":"x\ny"}}"#, to: repository)
        menu.refresh()
        XCTAssertEqual(menu.services, [old])

        try apply(#"{"id":"api","port":9000}"#, to: repository)
        XCTAssertThrowsError(try menu.saveDraft(ServiceDraft(service: old), replacing: old))
        let updated = try XCTUnwrap(menu.services.first)
        XCTAssertEqual(updated.port, 9000)
        XCTAssertTrue(updated.autoStart)
        XCTAssertEqual(updated.environment, ["A":"x\ny"])
        var other = ServiceDraft()
        other.name = "Web"
        other.command = "npm run dev"
        try menu.saveDraft(other, replacing: nil)
        XCTAssertEqual(try repository.list().first, updated)
        XCTAssertEqual(menu.services.count, 2)
    }

    func testLegacyStoreAndInvalidPatches() throws {
        let repository = temporaryRepository()
        let manager = repository.manager
        try FileManager.default.createDirectory(at: manager.legacySupportDirectory, withIntermediateDirectories: true)
        let legacy = Data(#"[{"id":"old","command":"npm start","port":8000}]"#.utf8)
        try legacy.write(to: manager.legacySupportDirectory.appendingPathComponent("services.json"))
        let updated = try apply(#"{"id":"old","port":null,"endpointURL":"localhost:8080"}"#, to: repository)
        XCTAssertNil(updated.port)
        XCTAssertEqual(updated.resolvedEndpointURL?.absoluteString, "http://localhost:8080")
        for json in [#"{"id":"old","port":65536}"#, #"{"id":"old","comand":"test"}"#,
                     #"{"id":"old","command":null}"#, #"{"id":"old","port":"8080"}"#,
                     #"{"id":"OLD","command":"other"}"#, #"{"id":"../bad","command":"other"}"#] {
            XCTAssertThrowsError(try apply(json, to: repository))
        }
        XCTAssertEqual(try repository.list(), [updated])
        XCTAssertTrue(FileManager.default.fileExists(atPath: manager.plistURL(for: updated).path))
    }

    func testConcurrentFirstWritesRetainEveryService() async throws {
        let repository = temporaryRepository()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 1...10 {
                group.addTask {
                    _ = try repository.save { _ in
                        ServiceDefinition(id: "worker-\(index)", name: "worker", command: "true")
                    }
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(try repository.list().count, 10)
    }
}
