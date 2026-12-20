import XCTest
@testable import QuackCodeCore

final class PermissionStateTests: XCTestCase {
    func testLastPermissionAnsweredLeavesTheWaitingState() {
        XCTAssertEqual(
            PermissionSync.nextStatus(current: .awaitingPermission, hasPermissions: false),
            .idle
        )
    }

    func testEmptyListDoesNotChangeAWorkingOrIdleChat() {
        XCTAssertEqual(
            PermissionSync.nextStatus(current: .running, hasPermissions: false),
            .running
        )
        XCTAssertEqual(
            PermissionSync.nextStatus(current: .idle, hasPermissions: false),
            .idle
        )
        XCTAssertEqual(
            PermissionSync.nextStatus(current: .unknown, hasPermissions: false),
            .unknown
        )
    }

    func testPendingPermissionAlwaysMovesToWaiting() {
        XCTAssertEqual(
            PermissionSync.nextStatus(current: .idle, hasPermissions: true),
            .awaitingPermission
        )
        XCTAssertEqual(
            PermissionSync.nextStatus(current: .running, hasPermissions: true),
            .awaitingPermission
        )
        XCTAssertEqual(
            PermissionSync.nextStatus(current: .awaitingPermission, hasPermissions: true),
            .awaitingPermission
        )
    }
}
