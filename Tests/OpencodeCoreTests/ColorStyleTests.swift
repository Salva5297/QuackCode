import XCTest
@testable import OpencodeCore

final class ColorStyleTests: XCTestCase {
    func testStoredStyleFallsBackToOpenCode() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(ColorStyleChoice.stored(defaults: defaults), .opencode)

        ColorStyleChoice.quackCode.save(defaults: defaults)
        XCTAssertEqual(ColorStyleChoice.stored(defaults: defaults), .quackCode)

        ColorStyleChoice.opencode.save(defaults: defaults)
        XCTAssertEqual(ColorStyleChoice.stored(defaults: defaults), .opencode)
    }

    func testStyleLabelsAreTheProductNames() {
        XCTAssertEqual(ColorStyleChoice.opencode.label, "OpenCode")
        XCTAssertEqual(ColorStyleChoice.quackCode.label, "QuackCode")
    }
}
