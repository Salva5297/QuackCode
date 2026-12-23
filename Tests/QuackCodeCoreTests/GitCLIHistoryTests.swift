import Foundation
import XCTest
@testable import QuackCodeCore

final class GitCLIHistoryTests: XCTestCase {
    func testStorageKeyAndRoundTrip() {
        XCTAssertEqual(GitCLIHistory.storageKey, "opencode.git.history.v1")
        XCTAssertEqual(GitCLIHistory.maxEntries, 50)
        XCTAssertEqual(GitCLIHistory.recentLimit, 5)

        let defaults = Fixture.defaults(function: #function)
        XCTAssertEqual(GitCLIHistory.load(defaults: defaults), [])

        GitCLIHistory.save(["gh issue list", "help"], defaults: defaults)
        XCTAssertEqual(GitCLIHistory.load(defaults: defaults), ["gh issue list", "help"])

        GitCLIHistory.save([], defaults: defaults)
        XCTAssertEqual(GitCLIHistory.load(defaults: defaults), [])

        defaults.set(42, forKey: GitCLIHistory.storageKey)
        XCTAssertEqual(GitCLIHistory.load(defaults: defaults), [])

        defaults.set(["only-a-string"], forKey: GitCLIHistory.storageKey)
        let other = Fixture.defaults(function: #function + ".other")
        XCTAssertEqual(GitCLIHistory.load(defaults: other), [])
        XCTAssertEqual(GitCLIHistory.load(defaults: defaults), ["only-a-string"])
    }

    func testRecordTrimsDedupesConsecutiveCapsAndRecent() {
        XCTAssertEqual(GitCLIHistory.record("", into: ["a"]), ["a"])
        XCTAssertEqual(GitCLIHistory.record("   \n\t", into: ["a"]), ["a"])
        XCTAssertEqual(GitCLIHistory.record("  gh issue list  ", into: []), ["gh issue list"])
        XCTAssertEqual(GitCLIHistory.record("gh issue list", into: ["gh issue list", "help"]), ["gh issue list", "help"])
        XCTAssertEqual(GitCLIHistory.record("help", into: ["gh issue list"]), ["help", "gh issue list"])
        XCTAssertEqual(GitCLIHistory.record("a", into: ["b", "a"]), ["a", "b", "a"])
        XCTAssertEqual(GitCLIHistory.record("c", into: ["a", "b", "a"]), ["c", "a", "b", "a"])

        var history: [String] = []
        for index in 0..<60 {
            history = GitCLIHistory.record("cmd \(index)", into: history)
        }
        XCTAssertEqual(history.count, 50)
        XCTAssertEqual(history.first, "cmd 59")
        XCTAssertEqual(history.last, "cmd 10")
        XCTAssertFalse(history.contains("cmd 9"))
        XCTAssertEqual(GitCLIHistory.recent(history), ["cmd 59", "cmd 58", "cmd 57", "cmd 56", "cmd 55"])
        XCTAssertEqual(GitCLIHistory.recent(["a", "b"]), ["a", "b"])

        // A consecutive duplicate does not grow the list or reorder entries.
        let before = history
        XCTAssertEqual(GitCLIHistory.record("cmd 59", into: history), before)
        XCTAssertEqual(GitCLIHistory.record("  cmd 59  ", into: history), before)
    }
}
