import XCTest
@testable import QuackCodeCore

final class ColorStyleTests: XCTestCase {
    func testStoredStyleFallsBackToOpenCode() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(ColorStyleChoice.stored(defaults: defaults), .opencode)

        ColorStyleChoice.quackCode.save(defaults: defaults)
        XCTAssertEqual(ColorStyleChoice.stored(defaults: defaults), .quackCode)

        ColorStyleChoice.opencode.save(defaults: defaults)
        XCTAssertEqual(ColorStyleChoice.stored(defaults: defaults), .opencode)
    }

    func testEveryStyleRoundTripsThroughDefaults() {
        let defaults = Fixture.defaults()
        for style in ColorStyleChoice.allCases {
            style.save(defaults: defaults)
            XCTAssertEqual(ColorStyleChoice.stored(defaults: defaults), style, style.rawValue)
        }
    }

    func testStyleLabelsAreTheProductNames() {
        XCTAssertEqual(ColorStyleChoice.opencode.label, "OpenCode")
        XCTAssertEqual(ColorStyleChoice.quackCode.label, "QuackCode")
        XCTAssertEqual(ColorStyleChoice.terminal.label, "Terminal")
        XCTAssertEqual(ColorStyleChoice.nord.label, "Nord")
        XCTAssertEqual(ColorStyleChoice.gruvbox.label, "Gruvbox")
    }

    func testStylesIncludeTheLightThemeAndNewThemes() {
        let styles = ColorStyleChoice.allCases
        XCTAssertGreaterThanOrEqual(styles.count, 7)
        XCTAssertTrue(styles.contains(.terminal))
        XCTAssertTrue(styles.contains(.nord))
        XCTAssertTrue(styles.contains(.dracula))
        XCTAssertTrue(styles.contains(.gruvbox))
        XCTAssertTrue(styles.contains(.paper))
        XCTAssertFalse(ColorStyleChoice.paper.isDark)
        XCTAssertTrue(styles.filter { $0 != .paper }.allSatisfy(\.isDark))
    }

    func testStyleLabelsAndDetailsChangeWithLanguage() {
        withLanguage(.spanish) {
            XCTAssertEqual(ColorStyleChoice.paper.label, "Papel")
            XCTAssertEqual(ColorStyleChoice.dracula.label, "Drácula")
            XCTAssertTrue(ColorStyleChoice.paper.detail.contains("Papel"))
        }
        withLanguage(.english) {
            XCTAssertEqual(ColorStyleChoice.paper.label, "Paper")
            XCTAssertEqual(ColorStyleChoice.dracula.label, "Dracula")
            XCTAssertTrue(ColorStyleChoice.paper.detail.lowercased().contains("paper"))
        }
        XCTAssertTrue(ColorStyleChoice.allCases.allSatisfy { !$0.detail.isEmpty })
    }
}
