import XCTest
@testable import QuackCodeCore

final class ComposerTextEditingTests: XCTestCase {
    func testInsertingNewlineAppendsNewline() {
        XCTAssertEqual(ComposerTextEditing.insertingNewline(into: ""), "\n")
        XCTAssertEqual(ComposerTextEditing.insertingNewline(into: "a"), "a\n")
        XCTAssertEqual(ComposerTextEditing.insertingNewline(into: "a  "), "a  \n")
    }

    func testCanSendRequiresVisibleText() {
        XCTAssertFalse(ComposerTextEditing.canSend(""))
        XCTAssertFalse(ComposerTextEditing.canSend("  \n\t"))
        XCTAssertFalse(ComposerTextEditing.canSend("\n"))
        XCTAssertTrue(ComposerTextEditing.canSend("hola\n"))
    }
}
