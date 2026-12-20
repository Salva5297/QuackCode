import XCTest
@testable import QuackCodeCore

final class LayoutModeTests: XCTestCase {
    func testOuterDisplayStaysSingleInBothOrientations() {
        // The outer display is compact horizontally: rotating it must not stack
        // a second pane below the active tab.
        XCTAssertEqual(
            LayoutMode.resolve(width: 466, height: 678, compactWidth: true),
            .folded
        )
        XCTAssertEqual(
            LayoutMode.resolve(width: 678, height: 466, compactWidth: true),
            .folded
        )
    }

    func testInnerPortraitShowsOnlyOneTab() {
        // The inner display in portrait is tall: rotating from the wide layout
        // leaves the active tab alone instead of putting a tab below it.
        let mode = LayoutMode.resolve(width: 669, height: 951, compactWidth: false)
        XCTAssertEqual(mode, .semiOpen)
        XCTAssertNotEqual(mode, .open)
    }

    func testInnerLandscapeAllowsTheSecondPaneBesideIt() {
        XCTAssertEqual(
            LayoutMode.resolve(width: 951, height: 669, compactWidth: false),
            .open
        )
    }

    func testWidePortraitWindowStaysSingle() {
        XCTAssertEqual(
            LayoutMode.resolve(width: 800, height: 1000, compactWidth: false),
            .semiOpen
        )
    }

    func testNarrowWindowStaysSingle() {
        XCTAssertEqual(
            LayoutMode.resolve(width: 500, height: 800, compactWidth: false),
            .folded
        )
    }

    func testWideLandscapeWindowAllowsTheSecondPane() {
        XCTAssertEqual(
            LayoutMode.resolve(width: 1200, height: 800, compactWidth: false),
            .open
        )
    }
}
