import XCTest
@testable import AutoService

final class ServiceEndpointTests: XCTestCase {
    func testNormalizesEndpointWithoutScheme() {
        XCTAssertEqual(
            ServiceEndpoint.normalizedURLString("localhost:3000"),
            "http://localhost:3000"
        )
    }

    func testAllowsHTTPSURL() {
        XCTAssertEqual(
            ServiceEndpoint.normalizedURLString("https://example.com/app"),
            "https://example.com/app"
        )
    }

    func testRejectsNonWebURL() {
        XCTAssertNil(ServiceEndpoint.normalizedURLString("ftp://example.com"))
    }

    func testServiceUsesConfiguredEndpointBeforePortFallback() {
        let service = ServiceDefinition(
            id: "dashboard",
            name: "Dashboard",
            command: "npm run dev",
            endpointURL: "https://localhost:4443",
            port: 3000
        )

        XCTAssertEqual(service.resolvedEndpointURL?.absoluteString, "https://localhost:4443")
    }

    func testServiceFallsBackToLocalhostPortEndpoint() {
        let service = ServiceDefinition(
            id: "dashboard",
            name: "Dashboard",
            command: "npm run dev",
            port: 3000
        )

        XCTAssertEqual(service.resolvedEndpointURL?.absoluteString, "http://localhost:3000")
    }
}
