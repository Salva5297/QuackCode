import XCTest
@testable import QuackCodeCore

final class ComposerKeyPolicyTests: XCTestCase {
    func testReturnKeyInsertsNewline() {
        XCTAssertEqual(ComposerKeyPolicy.action(for: .returnKey), .insertNewline)
    }

    func testSendArrowSends() {
        XCTAssertEqual(ComposerKeyPolicy.action(for: .sendArrow), .send)
    }
}
