import XCTest
@testable import AutoService

final class DashboardNavigationTests: XCTestCase {
    @MainActor func testReturningToListKeepsSeparateDraftsUntilCancelled() {
        let nav = DashboardNavigation()
        let service = ServiceDefinition(id: "api", name: "API", command: "run")
        nav.edit(service)
        nav.editor?.draft.command = "run --debug"
        nav.showList()
        XCTAssertNil(nav.editor)

        nav.edit(nil)
        nav.editor?.draft.name = "New worker"
        nav.showList()
        nav.edit(service)
        XCTAssertEqual(nav.editor?.draft.command, "run --debug")
        nav.finishEditing()
        nav.edit(service)
        XCTAssertEqual(nav.editor?.draft.command, "run")

        nav.showList()
        nav.edit(nil)
        XCTAssertEqual(nav.editor?.draft.name, "New worker")
    }

    @MainActor func testReopeningAnUnmodifiedServiceReadsLatestConfiguration() {
        let nav = DashboardNavigation()
        var service = ServiceDefinition(id: "api", name: "API", command: "run")
        nav.edit(service)
        nav.showList()
        service.command = "new command"
        nav.edit(service)
        XCTAssertEqual(nav.editor?.draft.command, "new command")
    }
}
