import XCTest
@testable import QuackCodeCore

/// Subagents are child sessions that work in the background and wake their
/// parent with a synthetic report when they go idle. The parent chat must not
/// finish while one works, nor when it ends: it finishes when the main agent
/// finishes its final round.
final class SubagentTrackerTests: XCTestCase {
    private func event(_ json: String) -> ServerEvent {
        guard let event = ServerEvent(json: json) else {
            XCTFail("evento inválido: \(json)")
            return ServerEvent(json: #"{"type":"test.invalid"}"#)!
        }
        return event
    }

    private func created(_ child: String, parent: String) -> ServerEvent {
        event("""
        {"type":"session.created","data":{"sessionID":"\(child)","projectID":"prj_1",
         "location":{"directory":"/tmp"},"slug":"child","version":"2", "parentID":"\(parent)"}}
        """)
    }

    private func ended(_ session: String) -> ServerEvent {
        event(#"{"type":"session.execution.succeeded","data":{"sessionID":"\#(session)"}}"#)
    }

    private func started(_ session: String) -> ServerEvent {
        event(#"{"type":"session.execution.started","data":{"sessionID":"\#(session)"}}"#)
    }

    func testChildSessionStartsAndEndsItsSubagent() {
        var tracker = SubagentTracker()

        XCTAssertEqual(tracker.apply(created("ses_child", parent: "ses_parent")), .started("ses_child"))
        XCTAssertEqual(tracker.parents["ses_child"], "ses_parent")
        XCTAssertTrue(tracker.isSubagent("ses_child"))
        XCTAssertEqual(tracker.runningDescendants(of: "ses_parent"), ["ses_child"])

        // The parent's own execution does not touch the child's tracking.
        XCTAssertNil(tracker.apply(ended("ses_parent")))
        XCTAssertFalse(tracker.runningDescendants(of: "ses_parent").isEmpty)

        // A second event of the same child execution does not start it twice.
        XCTAssertNil(tracker.apply(event(#"{"type":"session.text.delta","data":{"sessionID":"ses_child","delta":"x"}}"#)))

        XCTAssertEqual(tracker.apply(ended("ses_child")), .finished("ses_child"))
        XCTAssertTrue(tracker.runningDescendants(of: "ses_parent").isEmpty)
    }

    func testChildCanBeWokenForAnotherRound() {
        var tracker = SubagentTracker()
        _ = tracker.apply(created("ses_child", parent: "ses_parent"))
        _ = tracker.apply(ended("ses_child"))

        XCTAssertEqual(tracker.apply(started("ses_child")), .started("ses_child"))
        XCTAssertEqual(tracker.runningDescendants(of: "ses_parent"), ["ses_child"])
        XCTAssertEqual(tracker.apply(ended("ses_child")), .finished("ses_child"))
    }

    func testStatusBusyAndIdle() {
        var tracker = SubagentTracker()
        _ = tracker.apply(created("ses_child", parent: "ses_parent"))
        _ = tracker.apply(ended("ses_child"))

        let busy = event(#"{"type":"session.status","data":{"sessionID":"ses_child","status":{"type":"busy"}}}"#)
        XCTAssertEqual(tracker.apply(busy), .started("ses_child"))

        let idle = event(#"{"type":"session.status","data":{"sessionID":"ses_child","status":{"type":"idle"}}}"#)
        XCTAssertEqual(tracker.apply(idle), .finished("ses_child"))
    }

    func testNestedSubagentsKeepEveryAncestorWorking() {
        var tracker = SubagentTracker()
        _ = tracker.apply(created("ses_child", parent: "ses_parent"))
        _ = tracker.apply(created("ses_grandchild", parent: "ses_child"))

        XCTAssertEqual(tracker.ancestors(of: "ses_grandchild"), ["ses_child", "ses_parent"])
        XCTAssertEqual(tracker.runningDescendants(of: "ses_child"), ["ses_grandchild"])
        XCTAssertEqual(tracker.runningDescendants(of: "ses_parent"), ["ses_child", "ses_grandchild"])

        XCTAssertEqual(tracker.apply(ended("ses_grandchild")), .finished("ses_grandchild"))
        XCTAssertEqual(tracker.runningDescendants(of: "ses_parent"), ["ses_child"])

        XCTAssertEqual(tracker.apply(ended("ses_child")), .finished("ses_child"))
        XCTAssertTrue(tracker.runningDescendants(of: "ses_parent").isEmpty)
    }

    func testForkIsAChildButNotASubagent() {
        var tracker = SubagentTracker()
        let fork = event("""
        {"type":"session.forked","data":{"sessionID":"ses_fork","parentID":"ses_parent",
         "boundary":{"type":"through","messageID":"msg_1"}}}
        """)
        XCTAssertNil(tracker.apply(fork))
        XCTAssertEqual(tracker.parents["ses_fork"], "ses_parent")
        XCTAssertFalse(tracker.isSubagent("ses_fork"))
        XCTAssertTrue(tracker.runningDescendants(of: "ses_parent").isEmpty)

        XCTAssertNil(tracker.apply(started("ses_fork")))
        XCTAssertTrue(tracker.runningDescendants(of: "ses_parent").isEmpty)
    }

    func testSessionDeletedAndInboxEvents() {
        var tracker = SubagentTracker()
        _ = tracker.apply(created("ses_child", parent: "ses_parent"))
        _ = tracker.apply(ended("ses_child"))

        // A synthetic report to the child wakes it for another round.
        let synthetic = event(#"{"type":"session.synthetic","data":{"sessionID":"ses_child","text":"report"}}"#)
        XCTAssertEqual(tracker.apply(synthetic), .started("ses_child"))
        XCTAssertEqual(tracker.runningDescendants(of: "ses_parent"), ["ses_child"])

        // Delivering another report keeps it working.
        let delivered = event(#"{"type":"session.inbox.delivered","data":{"sessionID":"ses_child","inboxID":"inb_1"}}"#)
        XCTAssertNil(tracker.apply(delivered))

        // Deleting the child ends its work.
        let deleted = event(#"{"type":"session.deleted","data":{"sessionID":"ses_child"}}"#)
        XCTAssertEqual(tracker.apply(deleted), .finished("ses_child"))
        XCTAssertTrue(tracker.runningDescendants(of: "ses_parent").isEmpty)
    }

    func testSyncWithActiveSessions() {
        var tracker = SubagentTracker()
        tracker.link(child: "ses_child", parent: "ses_parent")
        tracker.link(child: "ses_grandchild", parent: "ses_child")
        tracker.setRunning(["ses_parent", "ses_child", "ses_grandchild", "otra"])

        XCTAssertEqual(tracker.runningDescendants(of: "ses_parent"), ["ses_child", "ses_grandchild"])
        XCTAssertEqual(tracker.runningDescendants(of: "ses_child"), ["ses_grandchild"])
    }
}

/// A subagent finishing never finishes the turn: even while the main agent
/// is still executing a round, its report has to wake it for the final one.
final class TurnGateTests: XCTestCase {
    func testSubagentFinishingNeverEndsTheTurn() {
        var gate = TurnGate()
        gate.parentStarted()
        gate.subagentStarted("child")

        XCTAssertTrue(gate.held)

        // The subagent ends while the main agent is still executing its
        // round: that round is not the final one.
        gate.subagentFinished("child")
        XCTAssertTrue(gate.held)
        XCTAssertTrue(gate.awaitingWake)
        XCTAssertFalse(gate.parentEnded())

        // The report wakes the main agent for its final round.
        gate.parentStarted()
        XCTAssertFalse(gate.held)

        // Only when that final round ends does the turn finish.
        XCTAssertTrue(gate.parentEnded())
    }

    func testSubagentFinishingAfterTheMainRoundStillWaits() {
        var gate = TurnGate()
        gate.parentStarted()
        gate.subagentStarted("child")

        // The main agent ended its first round while the subagent worked.
        XCTAssertFalse(gate.parentEnded())
        XCTAssertTrue(gate.held)

        gate.subagentFinished("child")
        XCTAssertTrue(gate.held)
        XCTAssertTrue(gate.awaitingWake)

        // A new message in the thread is not the wake by itself.
        XCTAssertTrue(gate.held)

        // The report wakes the main agent.
        gate.parentStarted()
        XCTAssertFalse(gate.held)
        XCTAssertTrue(gate.parentEnded())
    }

    func testSeveralSubagentsHoldUntilTheLastReport() {
        var gate = TurnGate()
        gate.parentStarted()
        gate.subagentStarted("a")
        gate.subagentStarted("b")

        gate.subagentFinished("a")
        XCTAssertTrue(gate.held)
        gate.subagentStarted("a")
        gate.subagentFinished("a")
        gate.subagentFinished("b")
        XCTAssertTrue(gate.held)
        XCTAssertTrue(gate.awaitingWake)

        gate.parentStarted()
        XCTAssertTrue(gate.parentEnded())
    }

    func testSyncDroppingTheLastSubagentStillWaitsForItsReport() {
        var gate = TurnGate()
        gate.parentStarted()
        gate.subagentStarted("child")

        // While disconnected the subagent ended: the server no longer lists
        // it, but its report has not woken the main agent.
        gate.replaceActive([])
        XCTAssertTrue(gate.held)
        XCTAssertTrue(gate.awaitingWake)
        XCTAssertFalse(gate.parentEnded())

        gate.reportArrived()
        XCTAssertFalse(gate.held)
    }

    func testThreadReportDoesNotFinishBeforeTheFinalAnswer() {
        let report = Fixture.json("""
        {"id":"u","type":"user","text":"revisa","time":{"created":1}}
        """)
        let firstRound = Fixture.json("""
        {"id":"a1","type":"assistant","time":{"created":2,"completed":3},"content":[
          {"type":"text","text":"He lanzado un subagente."}
        ]}
        """)
        let synthetic = Fixture.json(#"{"id":"s","type":"synthetic","time":{"created":4},"text":"<background-result kind=\"subagent\" state=\"completed\">listo</background-result>"}"#)
        let finalAnswer = Fixture.json("""
        {"id":"a2","type":"assistant","time":{"created":5,"completed":6},"content":[
          {"type":"text","text":"Terminado."}
        ]}
        """)

        let reported = ChatMessageParser.messages(from: [report, firstRound, synthetic])
        XCTAssertEqual(reported.last?.role, .user)
        XCTAssertTrue(reported.last?.isSynthetic == true)
        XCTAssertTrue(ChatRunState.hasSubagentReport(reported))
        XCTAssertFalse(ChatRunState.isFinished(reported))
        XCTAssertFalse(ChatRunState.hasFinalAnswerAfterReport(reported))

        let answered = ChatMessageParser.messages(from: [report, firstRound, synthetic, finalAnswer])
        XCTAssertTrue(ChatRunState.hasFinalAnswerAfterReport(answered))
        XCTAssertTrue(ChatRunState.isFinished(answered))
    }
}

final class SubagentMessageIDTests: XCTestCase {
    private func apply(
        _ json: String,
        _ activity: inout AgentActivity,
        _ parts: inout [LivePart]
    ) {
        guard let event = ServerEvent(json: json) else {
            return XCTFail("evento inválido: \(json)")
        }
        AgentActivityReducer.apply(event, to: &activity, parts: &parts)
    }

    /// The real server calls the message identifier `assistantMessageID`.
    func testAssistantMessageIDIsCaptured() {
        var activity = AgentActivity()
        var parts: [LivePart] = []

        apply(
            #"{"type":"session.text.delta","data":{"sessionID":"s","assistantMessageID":"m1","ordinal":0,"delta":"hola"}}"#,
            &activity,
            &parts
        )

        XCTAssertEqual(activity.messageID, "m1")
        XCTAssertEqual(parts.first?.text, "hola")
    }

    func testWaitingForSubagentsPhase() {
        var activity = AgentActivity()
        activity.signals = AgentActivity.Signals(waitingSubagents: true)

        XCTAssertEqual(activity.phase, .waitingSubagents)
        XCTAssertTrue(activity.isActive)
        withLanguage(.spanish) {
            XCTAssertEqual(activity.title, "Esperando a los subagentes")
        }
    }
}

final class OpenCodeCompletionClassifierTests: XCTestCase {
    private let key = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 1)

    private func evidence(
        observedActive: Bool = true,
        resultInThread: Bool = true,
        heldBySubagents: Bool = false,
        permissionsEmpty: Bool = true,
        isCompacting: Bool = false,
        outcome: CompletionOutcome = .completed
    ) -> OpenCodeCompletionEvidence {
        OpenCodeCompletionEvidence(
            observedActive: observedActive,
            resultInThread: resultInThread,
            heldBySubagents: heldBySubagents,
            permissionsEmpty: permissionsEmpty,
            isCompacting: isCompacting,
            outcome: outcome
        )
    }

    func testOpenCodeCompletionEvidenceFullCompletionOnly() {
        let complete = OpenCodeCompletionClassifier.signals(
            for: evidence(),
            turnKey: key
        )
        XCTAssertEqual(complete, [.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        )])
        var gate = CompletionNotificationGate(source: .openCode(sessionID: "ses_main"))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        var decision: CompletionNotificationDecision?
        for signal in complete {
            decision = gate.apply(signal)
        }
        XCTAssertEqual(decision?.shouldNotify, true)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])

        let inactive = OpenCodeCompletionClassifier.signals(
            for: evidence(observedActive: false),
            turnKey: key
        )
        XCTAssertTrue(inactive.isEmpty)
        var coldGate = CompletionNotificationGate(source: .openCode(sessionID: "ses_main"))
        for signal in inactive {
            _ = coldGate.apply(signal)
        }
        XCTAssertTrue(coldGate.notifiedTurnKeys.isEmpty)
        XCTAssertNil(coldGate.currentTurnKey)
    }

    func testOpenCodeCompletionEvidenceSubagentCompactionPermissionsTimeoutAndFailure() {
        let held = OpenCodeCompletionClassifier.signals(
            for: evidence(heldBySubagents: true),
            turnKey: key
        )
        XCTAssertEqual(held, [.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: false
        )])

        let permissions = OpenCodeCompletionClassifier.signals(
            for: evidence(permissionsEmpty: false),
            turnKey: key
        )
        XCTAssertEqual(permissions, [.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: false
        )])

        let compacting = OpenCodeCompletionClassifier.signals(
            for: evidence(isCompacting: true),
            turnKey: key
        )
        XCTAssertEqual(compacting, [.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: false
        )])
        var compactGate = CompletionNotificationGate(source: .openCode(sessionID: "ses_main"))
        _ = compactGate.apply(.mainRunStarted(turnKey: key))
        for signal in compacting {
            let decision = compactGate.apply(signal)
            XCTAssertFalse(decision.shouldNotify)
        }
        XCTAssertTrue(compactGate.notifiedTurnKeys.isEmpty)

        let timedOut = OpenCodeCompletionClassifier.signals(
            for: evidence(resultInThread: false),
            turnKey: key
        )
        XCTAssertEqual(timedOut, [.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: false
        )])

        XCTAssertEqual(
            OpenCodeCompletionClassifier.signals(
                for: evidence(outcome: .failed("boom")),
                turnKey: key
            ),
            [.mainFailed(turnKey: key)]
        )
        XCTAssertEqual(
            OpenCodeCompletionClassifier.signals(
                for: evidence(outcome: .cancelled),
                turnKey: key
            ),
            [.mainCancelled(turnKey: key)]
        )
        XCTAssertTrue(OpenCodeCompletionClassifier.signals(
            for: evidence(observedActive: false, isCompacting: true),
            turnKey: key
        ).isEmpty)
        XCTAssertTrue(OpenCodeCompletionClassifier.signals(
            for: evidence(observedActive: false, outcome: .failed("boom")),
            turnKey: key
        ).isEmpty)
        XCTAssertTrue(OpenCodeCompletionClassifier.signals(
            for: evidence(observedActive: false, outcome: .cancelled),
            turnKey: key
        ).isEmpty)
    }
}
