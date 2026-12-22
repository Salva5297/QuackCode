import Foundation
import XCTest
@testable import QuackCodeCore

final class SubagentRosterTests: XCTestCase {
    private func event(_ json: String) -> ServerEvent {
        guard let event = ServerEvent(json: json) else {
            XCTFail("evento inválido: \(json)")
            return ServerEvent(json: #"{"type":"test.invalid"}"#)!
        }
        return event
    }

    private func created(
        _ child: String,
        parent: String,
        title: String? = nil,
        agent: String? = nil
    ) -> ServerEvent {
        var payload: [String: Any] = [
            "sessionID": child,
            "parentID": parent
        ]
        if let title { payload["title"] = title }
        if let agent { payload["agent"] = agent }
        let data = try! JSONSerialization.data(withJSONObject: [
            "type": "session.created",
            "data": payload
        ])
        return ServerEvent(json: String(decoding: data, as: UTF8.self))!
    }

    private func status(_ session: String, _ value: String) -> ServerEvent {
        event("""
        {"type":"session.status","data":{"sessionID":"\(session)","status":{"type":"\(value)"}}}
        """)
    }

    private func end(_ session: String, _ type: String) -> ServerEvent {
        event("""
        {"type":"\(type)","data":{"sessionID":"\(session)"}}
        """)
    }

    private func requireEquatable<T: Equatable>(_ value: T) {
        XCTAssertEqual(value, value)
    }

    private func requireSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func requireIdentifiable<T: Identifiable>(_ value: T) {
        _ = value.id
    }

    func testCreatedEntryPathsAndNormalization() {
        let at0 = Date(timeIntervalSince1970: 10)
        var tracker = SubagentTracker()

        let direct = created("c1", parent: "p", title: "  Niño  ", agent: "  build  ")
        let info = event("""
        {"type":"session.created","data":{"sessionID":"c2","parentID":"p",
         "info":{"title":"Info","agent":"plan"}}}
        """)
        let sessionInfo = event("""
        {"type":"session.created","data":{"sessionID":"c3","parentID":"p",
         "session":{"info":{"title":"Nested","agent":"review"}}}}
        """)
        let session = event("""
        {"type":"session.created","data":{"sessionID":"c4","parentID":"p",
         "session":{"title":"Direct","agent":"explore"}}}
        """)

        XCTAssertEqual(tracker.apply(direct, at: at0), .started("c1"))
        XCTAssertEqual(tracker.apply(info, at: at0.addingTimeInterval(1)), .started("c2"))
        XCTAssertEqual(tracker.apply(sessionInfo, at: at0.addingTimeInterval(2)), .started("c3"))
        XCTAssertEqual(tracker.apply(session, at: at0.addingTimeInterval(3)), .started("c4"))

        XCTAssertEqual(tracker.entries["c1"], SubagentEntry(
            id: "c1",
            parentID: "p",
            title: "Niño",
            agent: "build",
            status: .working,
            updatedAt: at0
        ))
        XCTAssertEqual(tracker.entries["c2"]?.title, "Info")
        XCTAssertEqual(tracker.entries["c2"]?.agent, "plan")
        XCTAssertEqual(tracker.entries["c3"]?.title, "Nested")
        XCTAssertEqual(tracker.entries["c3"]?.agent, "review")
        XCTAssertEqual(tracker.entries["c4"]?.title, "Direct")
        XCTAssertEqual(tracker.entries["c4"]?.agent, "explore")

        XCTAssertEqual(
            tracker.entries(for: "p").map(\.id),
            ["c4", "c3", "c2", "c1"]
        )

        tracker.link(
            child: "c5",
            parent: "p",
            title: "   ",
            agent: "  agent-x  ",
            at: at0.addingTimeInterval(4)
        )
        XCTAssertNil(tracker.entries["c5"]?.title)
        XCTAssertEqual(tracker.entries["c5"]?.agent, "agent-x")
        XCTAssertEqual(SubagentRoster.displayName(tracker.entries["c5"]!), "agent-x")

        tracker.link(
            child: "c5",
            parent: "p",
            title: "  Nuevo  ",
            agent: "   ",
            at: at0.addingTimeInterval(5)
        )
        XCTAssertEqual(tracker.entries["c5"]?.title, "Nuevo")
        XCTAssertEqual(tracker.entries["c5"]?.agent, "agent-x")
        XCTAssertEqual(tracker.entries["c5"]?.updatedAt, at0.addingTimeInterval(5))

        tracker.link(
            child: "c5",
            parent: "p",
            title: "\n",
            agent: nil,
            at: at0.addingTimeInterval(6)
        )
        XCTAssertEqual(tracker.entries["c5"]?.title, "Nuevo")
        XCTAssertEqual(tracker.entries["c5"]?.agent, "agent-x")

        tracker.link(child: "c6", parent: "p", at: at0.addingTimeInterval(7))
        withLanguage(.spanish) {
            XCTAssertEqual(SubagentRoster.displayName(tracker.entries["c6"]!), "Subagente")
            XCTAssertEqual(SubagentRoster.statusLabel(.working), "Trabajando")
            XCTAssertEqual(SubagentRoster.statusLabel(.completed), "Terminado")
            XCTAssertEqual(SubagentRoster.statusLabel(.failed), "Con error")
        }
        withLanguage(.english) {
            XCTAssertEqual(SubagentRoster.displayName(tracker.entries["c6"]!), "Subagent")
            XCTAssertEqual(SubagentRoster.statusLabel(.working), "Working")
            XCTAssertEqual(SubagentRoster.statusLabel(.completed), "Done")
            XCTAssertEqual(SubagentRoster.statusLabel(.failed), "Failed")
        }

        XCTAssertEqual(SubagentRoster.shortID("abcdefgh"), "abcdefgh")
        XCTAssertEqual(SubagentRoster.shortID("abcdefghi"), "…defghi")

        let entry = tracker.entries["c1"]!
        requireIdentifiable(entry)
        requireEquatable(entry)
        requireSendable(entry)
        let status = SubagentStatus.failed
        XCTAssertEqual(status.rawValue, "failed")
        requireEquatable(status)
        requireSendable(status)
    }

    func testSortedOrderAndEntriesForAncestor() {
        let t0 = Date(timeIntervalSince1970: 100)
        var tracker = SubagentTracker()
        tracker.link(child: "c1", parent: "main", at: t0)
        tracker.link(child: "c2", parent: "main", at: t0)
        tracker.link(child: "c3", parent: "main", at: t0)
        tracker.link(child: "c4", parent: "main", at: t0)
        tracker.link(child: "grand", parent: "c1", at: t0.addingTimeInterval(0.5))
        tracker.link(child: "fork", parent: "main", fork: true, at: t0)

        _ = tracker.apply(end("c2", "session.execution.failed"), at: t0.addingTimeInterval(1))
        _ = tracker.apply(end("c3", "session.execution.succeeded"), at: t0.addingTimeInterval(1.5))

        XCTAssertEqual(
            tracker.entries(for: "main").map(\.id),
            ["grand", "c1", "c4", "c2", "c3"]
        )
        XCTAssertEqual(tracker.entries(for: "c1").map(\.id), ["grand"])
        XCTAssertTrue(tracker.entries(for: "c3").isEmpty)
        XCTAssertTrue(tracker.entries(for: "unknown").isEmpty)
        XCTAssertNil(tracker.entries["fork"])

        let ties = [
            SubagentEntry(id: "b", parentID: "p", title: nil, agent: nil, status: .working, updatedAt: t0),
            SubagentEntry(id: "a", parentID: "p", title: nil, agent: nil, status: .working, updatedAt: t0),
            SubagentEntry(id: "new", parentID: "p", title: nil, agent: nil, status: .working, updatedAt: t0.addingTimeInterval(1)),
            SubagentEntry(id: "nil", parentID: "p", title: nil, agent: nil, status: .working, updatedAt: nil)
        ]
        XCTAssertEqual(
            SubagentRoster.sorted(ties).map(\.id),
            ["new", "a", "b", "nil"]
        )
    }

    func testEventStatusMappingAndUpdatedAt() {
        let t0 = Date(timeIntervalSince1970: 10)
        var tracker = SubagentTracker()
        XCTAssertEqual(tracker.apply(created("c", parent: "p"), at: t0), .started("c"))
        XCTAssertEqual(tracker.entries["c"]?.status, .working)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0)

        XCTAssertEqual(
            tracker.apply(end("c", "session.execution.succeeded"), at: t0.addingTimeInterval(1)),
            .finished("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .completed)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(1))

        XCTAssertEqual(
            tracker.apply(status("c", "retry"), at: t0.addingTimeInterval(2)),
            .started("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .working)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(2))

        let runningEvent = event("""
        {"type":"session.text.delta","data":{"sessionID":"c","delta":"x"}}
        """)
        XCTAssertNil(tracker.apply(runningEvent, at: t0.addingTimeInterval(3)))
        XCTAssertEqual(tracker.entries["c"]?.status, .working)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(2))

        XCTAssertEqual(
            tracker.apply(status("c", "idle"), at: t0.addingTimeInterval(4)),
            .finished("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .completed)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(4))

        XCTAssertEqual(
            tracker.apply(status("c", "busy"), at: t0.addingTimeInterval(5)),
            .started("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .working)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(5))

        XCTAssertEqual(
            tracker.apply(end("c", "session.execution.interrupted"), at: t0.addingTimeInterval(6)),
            .finished("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .failed)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(6))

        XCTAssertEqual(
            tracker.apply(status("c", "running"), at: t0.addingTimeInterval(7)),
            .started("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .working)

        XCTAssertEqual(
            tracker.apply(end("c", "session.deleted"), at: t0.addingTimeInterval(8)),
            .finished("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .completed)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(8))

        let synthetic = event("""
        {"type":"session.synthetic","data":{"sessionID":"c","text":"report"}}
        """)
        XCTAssertEqual(
            tracker.apply(synthetic, at: t0.addingTimeInterval(9)),
            .started("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .working)

        let delivered = event("""
        {"type":"session.inbox.delivered","data":{"sessionID":"c","inboxID":"i1"}}
        """)
        XCTAssertNil(tracker.apply(delivered, at: t0.addingTimeInterval(10)))
        XCTAssertEqual(tracker.entries["c"]?.status, .working)

        XCTAssertEqual(
            tracker.apply(end("c", "session.idle"), at: t0.addingTimeInterval(11)),
            .finished("c")
        )
        XCTAssertEqual(tracker.entries["c"]?.status, .completed)

        XCTAssertNil(tracker.apply(end("c", "session.execution.failed"), at: t0.addingTimeInterval(12)))
        XCTAssertEqual(tracker.entries["c"]?.status, .failed)
        XCTAssertEqual(tracker.entries["c"]?.updatedAt, t0.addingTimeInterval(12))
    }

    func testSetRunningTransitionsPreserveFailedAndCompleted() {
        let t0 = Date(timeIntervalSince1970: 100)
        var tracker = SubagentTracker()
        tracker.link(child: "c1", parent: "p", at: t0)
        tracker.link(child: "c2", parent: "p", at: t0)
        tracker.link(child: "c3", parent: "p", at: t0)

        tracker.setRunning(["c1", "c2"], at: t0.addingTimeInterval(1))
        XCTAssertEqual(tracker.entries["c1"]?.status, .working)
        XCTAssertEqual(tracker.entries["c1"]?.updatedAt, t0)
        XCTAssertEqual(tracker.entries["c2"]?.status, .working)
        XCTAssertEqual(tracker.entries["c3"]?.status, .completed)
        XCTAssertEqual(tracker.entries["c3"]?.updatedAt, t0.addingTimeInterval(1))
        XCTAssertEqual(tracker.running, ["c1", "c2"])

        _ = tracker.apply(end("c2", "session.execution.failed"), at: t0.addingTimeInterval(2))
        XCTAssertEqual(tracker.entries["c2"]?.status, .failed)

        tracker.setRunning(["c1", "c2"], at: t0.addingTimeInterval(3))
        XCTAssertEqual(tracker.entries["c1"]?.status, .working)
        XCTAssertEqual(tracker.entries["c2"]?.status, .working)
        XCTAssertEqual(tracker.entries["c2"]?.updatedAt, t0.addingTimeInterval(3))
        XCTAssertEqual(tracker.entries["c3"]?.status, .completed)
        XCTAssertEqual(tracker.entries["c3"]?.updatedAt, t0.addingTimeInterval(1))

        _ = tracker.apply(status("c2", "running"), at: t0.addingTimeInterval(3.5))
        _ = tracker.apply(end("c2", "session.execution.interrupted"), at: t0.addingTimeInterval(4))
        XCTAssertEqual(tracker.entries["c2"]?.status, .failed)
        tracker.setRunning(["c1"], at: t0.addingTimeInterval(5))
        XCTAssertEqual(tracker.entries["c2"]?.status, .failed)
        XCTAssertEqual(tracker.entries["c2"]?.updatedAt, t0.addingTimeInterval(4))
        XCTAssertEqual(tracker.entries["c1"]?.status, .working)
        XCTAssertEqual(tracker.entries["c3"]?.status, .completed)

        tracker.setRunning([], at: t0.addingTimeInterval(6))
        XCTAssertEqual(tracker.entries["c1"]?.status, .completed)
        XCTAssertEqual(tracker.entries["c1"]?.updatedAt, t0.addingTimeInterval(6))
        XCTAssertEqual(tracker.entries["c2"]?.status, .failed)
        XCTAssertEqual(tracker.entries["c3"]?.status, .completed)

        tracker.setRunning(["c2"], at: t0.addingTimeInterval(7))
        XCTAssertEqual(tracker.entries["c1"]?.status, .completed)
        XCTAssertEqual(tracker.entries["c2"]?.status, .working)
        XCTAssertEqual(tracker.entries["c2"]?.updatedAt, t0.addingTimeInterval(7))
        XCTAssertEqual(tracker.entries["c3"]?.status, .completed)
        XCTAssertEqual(tracker.running, ["c2"])
    }

    func testForkAndForkDescendantPruning() {
        let t0 = Date(timeIntervalSince1970: 10)
        var tracker = SubagentTracker()
        tracker.link(child: "c", parent: "p", title: "C", at: t0)
        tracker.link(child: "g", parent: "c", title: "G", at: t0.addingTimeInterval(1))
        tracker.link(child: "s", parent: "p", title: "S", at: t0)
        XCTAssertEqual(tracker.entries(for: "p").map(\.id), ["g", "c", "s"])

        tracker.link(child: "c", parent: "p", fork: true, at: t0.addingTimeInterval(2))
        XCTAssertNil(tracker.entries["c"])
        XCTAssertNil(tracker.entries["g"])
        XCTAssertNotNil(tracker.entries["s"])
        XCTAssertTrue(tracker.entries(for: "c").isEmpty)
        XCTAssertEqual(tracker.entries(for: "p").map(\.id), ["s"])
        XCTAssertFalse(tracker.isSubagent("c"))

        var eventTracker = SubagentTracker()
        eventTracker.link(child: "c2", parent: "p", at: t0)
        eventTracker.link(child: "g2", parent: "c2", at: t0.addingTimeInterval(1))
        let forked = event("""
        {"type":"session.forked","data":{"sessionID":"c2","parentID":"p"}}
        """)
        XCTAssertNil(eventTracker.apply(forked, at: t0.addingTimeInterval(2)))
        XCTAssertNil(eventTracker.entries["c2"])
        XCTAssertNil(eventTracker.entries["g2"])
        XCTAssertTrue(eventTracker.entries(for: "p").isEmpty)

        var underFork = SubagentTracker()
        underFork.link(child: "fork", parent: "p", fork: true, at: t0)
        underFork.link(child: "under", parent: "fork", title: "U", at: t0.addingTimeInterval(1))
        XCTAssertNil(underFork.entries["fork"])
        XCTAssertNil(underFork.entries["under"])
        XCTAssertTrue(underFork.entries(for: "p").isEmpty)
    }
}
