import Foundation
import XCTest
@testable import QuackCodeCore

final class SubagentParentLinkTests: XCTestCase {
    private func rebuild(_ tracker: SubagentTracker) -> SubagentParentLink {
        var links = SubagentParentLink()
        for entry in tracker.entries.values {
            if let parent = entry.parentID {
                links.record(child: entry.id, parent: parent)
            }
        }
        return links
    }

    private func requireEquatable<T: Equatable>(_ value: T) {
        XCTAssertEqual(value, value)
    }

    private func requireSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    func testRecordTrimmingIgnoringEmptyAndSelfAndDirectTargets() {
        let empty = SubagentParentLink()
        requireEquatable(empty)
        requireSendable(empty)
        XCTAssertNil(empty.parentID(of: "c"))
        XCTAssertNil(empty.backTarget(of: "c"))
        XCTAssertFalse(empty.isSubagent("c"))

        var links = SubagentParentLink()
        links.record(child: "", parent: "p")
        links.record(child: "   ", parent: "p")
        links.record(child: "c", parent: "")
        links.record(child: "c", parent: "  \n ")
        links.record(child: "c", parent: "c")
        links.record(child: "  c  ", parent: "  p  ")
        links.record(child: "c", parent: "c")
        XCTAssertEqual(links.parents, ["c": "p"])
        XCTAssertEqual(links.parentID(of: "c"), "p")
        XCTAssertEqual(links.backTarget(of: "c"), "p")
        XCTAssertTrue(links.isSubagent("c"))
        XCTAssertFalse(links.isSubagent("p"))
        XCTAssertNil(links.parentID(of: "p"))
        XCTAssertNil(links.backTarget(of: "p"))
        XCTAssertNil(links.parentID(of: "unknown"))
        XCTAssertNil(links.backTarget(of: "unknown"))
    }

    func testNestedPartialAndCycleBackTargets() {
        var nested = SubagentParentLink()
        nested.record(child: "grand", parent: "child")
        nested.record(child: "child", parent: "main")
        XCTAssertEqual(nested.parentID(of: "grand"), "child")
        XCTAssertEqual(nested.backTarget(of: "grand"), "main")
        XCTAssertEqual(nested.backTarget(of: "child"), "main")

        var partial = SubagentParentLink()
        partial.record(child: "leaf", parent: "mid")
        XCTAssertEqual(partial.backTarget(of: "leaf"), "mid")

        var cycle = SubagentParentLink()
        cycle.record(child: "a", parent: "b")
        cycle.record(child: "b", parent: "a")
        XCTAssertEqual(cycle.backTarget(of: "a"), "b")
        XCTAssertEqual(cycle.backTarget(of: "b"), "a")
        XCTAssertNotEqual(cycle.backTarget(of: "a"), "a")

        var longer = SubagentParentLink()
        longer.record(child: "start", parent: "a")
        longer.record(child: "a", parent: "b")
        longer.record(child: "b", parent: "a")
        XCTAssertEqual(longer.backTarget(of: "start"), "b")
        XCTAssertNotEqual(longer.backTarget(of: "start"), "start")
    }

    func testRebuildDropsForkedChildAndForkDescendants() {
        let t0 = Date(timeIntervalSince1970: 10)
        var tracker = SubagentTracker()
        tracker.link(child: "c", parent: "p", title: "C", at: t0)
        tracker.link(child: "g", parent: "c", title: "G", at: t0.addingTimeInterval(1))
        tracker.link(child: "s", parent: "p", title: "S", at: t0)

        var links = rebuild(tracker)
        XCTAssertEqual(links.backTarget(of: "c"), "p")
        XCTAssertEqual(links.backTarget(of: "g"), "p")
        XCTAssertEqual(links.backTarget(of: "s"), "p")

        tracker.link(child: "c", parent: "p", fork: true, at: t0.addingTimeInterval(2))
        links = rebuild(tracker)
        XCTAssertNil(tracker.entries["c"])
        XCTAssertNil(tracker.entries["g"])
        XCTAssertNotNil(tracker.entries["s"])
        XCTAssertNil(links.parentID(of: "c"))
        XCTAssertNil(links.backTarget(of: "c"))
        XCTAssertNil(links.parentID(of: "g"))
        XCTAssertNil(links.backTarget(of: "g"))
        XCTAssertFalse(links.isSubagent("c"))
        XCTAssertFalse(links.isSubagent("g"))
        XCTAssertEqual(links.backTarget(of: "s"), "p")

        var eventTracker = SubagentTracker()
        eventTracker.link(child: "c2", parent: "p", at: t0)
        eventTracker.link(child: "g2", parent: "c2", at: t0.addingTimeInterval(1))
        let forked = ServerEvent(json: """
        {"type":"session.forked","data":{"sessionID":"c2","parentID":"p"}}
        """)!
        XCTAssertNil(eventTracker.apply(forked, at: t0.addingTimeInterval(2)))
        let eventLinks = rebuild(eventTracker)
        XCTAssertNil(eventTracker.entries["c2"])
        XCTAssertNil(eventTracker.entries["g2"])
        XCTAssertNil(eventLinks.backTarget(of: "c2"))
        XCTAssertNil(eventLinks.backTarget(of: "g2"))

        var underFork = SubagentTracker()
        underFork.link(child: "fork", parent: "p", fork: true, at: t0)
        underFork.link(child: "under", parent: "fork", at: t0.addingTimeInterval(1))
        let underLinks = rebuild(underFork)
        XCTAssertNil(underFork.entries["under"])
        XCTAssertNil(underLinks.backTarget(of: "under"))
    }
}
