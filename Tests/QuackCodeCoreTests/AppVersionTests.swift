import XCTest
@testable import QuackCodeCore

final class AppVersionTests: XCTestCase {
    func testVersionIDUsesMajorVersionAndBuildNumber() {
        XCTAssertEqual(AppVersion.identifier(version: "1.0", build: "31"), "1.31")
        XCTAssertEqual(AppVersion.identifier(version: "2.4", build: "7"), "2.7")
        XCTAssertEqual(AppVersion.identifier(version: "1.31", build: "31"), "1.31")
        XCTAssertEqual(AppVersion.identifier(version: "1.0", build: "031"), "1.31")
    }

    func testVersionIDFallsBackWhenBuildIsMissing() {
        XCTAssertEqual(AppVersion.identifier(version: "1.0", build: ""), "1.0")
        XCTAssertEqual(AppVersion.identifier(version: "", build: "31"), "31")
    }

    func testInfoBuildsIdentifierFromItsParts() {
        let info = AppVersion.Info(marketingVersion: "1.0", buildNumber: "31")
        XCTAssertEqual(info.identifier, "1.31")
    }
}
