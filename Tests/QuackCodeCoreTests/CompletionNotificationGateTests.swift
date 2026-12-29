import Foundation
import XCTest
@testable import QuackCodeCore

final class CompletionNotificationGateTests: XCTestCase {
    private let source = CompletionSource.openCode(sessionID: "ses_main")
    private let key = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 1)

    private func finalSignal(
        key: String,
        outcome: CompletionOutcome = .completed,
        settled: Bool = true
    ) -> CompletionSignal {
        .mainFinalCompleted(turnKey: key, outcome: outcome, finalAnswerSettled: settled)
    }

    func testMainFinalCompletedNotifiesOnceAndDuplicateIsSuppressed() {
        var gate = CompletionNotificationGate(source: source)
        XCTAssertFalse(gate.hasPendingWork)
        let started = gate.apply(.mainRunStarted(turnKey: key))
        XCTAssertFalse(started.shouldNotify)
        XCTAssertEqual(started.suppression, .intermediate)
        XCTAssertEqual(started.source, source)
        XCTAssertEqual(started.turnKey, key)

        let final = gate.apply(finalSignal(key: key))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertNil(final.suppression)
        XCTAssertEqual(final.source, source)
        XCTAssertEqual(final.turnKey, key)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
        XCTAssertTrue(gate.currentTurnNotified)
        XCTAssertEqual(gate.terminalTurnKey, key)
        XCTAssertFalse(gate.hasPendingWork)

        let duplicate = gate.apply(finalSignal(key: key))
        XCTAssertFalse(duplicate.shouldNotify)
        XCTAssertEqual(duplicate.suppression, .duplicate)
        XCTAssertEqual(duplicate.turnKey, key)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
    }

    func testColdEmptyGateAndUnknownOrOldTurnNeverNotify() {
        var fresh = CompletionNotificationGate(source: source)
        let cold = fresh.apply(finalSignal(key: key))
        XCTAssertFalse(cold.shouldNotify)
        XCTAssertEqual(cold.suppression, .notStarted)
        XCTAssertEqual(cold.turnKey, key)
        XCTAssertNil(fresh.currentTurnKey)
        XCTAssertTrue(fresh.notifiedTurnKeys.isEmpty)

        let turn1 = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 1)
        let turn2 = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 2)
        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: turn1))
        _ = gate.apply(.mainRunStarted(turnKey: turn2))
        XCTAssertEqual(gate.currentTurnKey, turn2)
        let oldFinal = gate.apply(finalSignal(key: turn1))
        XCTAssertFalse(oldFinal.shouldNotify)
        XCTAssertEqual(oldFinal.suppression, .unknownTurn)
        XCTAssertEqual(oldFinal.turnKey, turn1)

        _ = gate.apply(.questionAsked(turnKey: turn2, batchID: "q1"))
        let sameKey = gate.apply(.mainRunStarted(turnKey: turn2))
        XCTAssertFalse(sameKey.shouldNotify)
        XCTAssertEqual(sameKey.suppression, .intermediate)
        XCTAssertTrue(gate.pendingQuestionIDs.contains("q1"))
        XCTAssertTrue(gate.hasPendingWork)
        let blocked = gate.apply(finalSignal(key: turn2))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertEqual(blocked.suppression, .pendingQuestion)
    }

    func testIntermediateStepToolSubagentAndReportNeverNotify() {
        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: key))

        let intermediate = gate.apply(.mainIntermediateTaskEnded(turnKey: key))
        XCTAssertFalse(intermediate.shouldNotify)
        XCTAssertEqual(intermediate.suppression, .intermediate)

        let step = gate.apply(.stepOrToolCompleted(turnKey: key, id: "tool_1"))
        XCTAssertFalse(step.shouldNotify)
        XCTAssertEqual(step.suppression, .intermediate)

        let started = gate.apply(.subagentStarted(turnKey: key, id: "a"))
        XCTAssertFalse(started.shouldNotify)
        XCTAssertEqual(started.suppression, .subagentActive)
        XCTAssertTrue(gate.hasPendingWork)

        let second = gate.apply(.subagentStarted(turnKey: key, id: "b"))
        XCTAssertFalse(second.shouldNotify)
        XCTAssertEqual(second.suppression, .subagentActive)

        let firstEnded = gate.apply(.subagentFinished(turnKey: key, id: "a"))
        XCTAssertFalse(firstEnded.shouldNotify)
        XCTAssertEqual(firstEnded.suppression, .subagentActive)

        let lastEnded = gate.apply(.subagentFinished(turnKey: key, id: "b"))
        XCTAssertFalse(lastEnded.shouldNotify)
        XCTAssertEqual(lastEnded.suppression, .awaitingWake)
        XCTAssertTrue(gate.awaitingWake)

        let report = gate.apply(.reportArrived(turnKey: key))
        XCTAssertFalse(report.shouldNotify)
        XCTAssertEqual(report.suppression, .intermediate)
        XCTAssertFalse(gate.awaitingWake)
        XCTAssertFalse(gate.hasPendingWork)
    }

    func testAwaitingWakeHoldsUntilParentWokeOrReportThenFinalNotifies() {
        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: key))
        _ = gate.apply(.subagentStarted(turnKey: key, id: "a"))
        _ = gate.apply(.subagentFinished(turnKey: key, id: "a"))

        let blocked = gate.apply(finalSignal(key: key))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertEqual(blocked.suppression, .awaitingWake)

        let woke = gate.apply(.parentWoke(turnKey: key))
        XCTAssertFalse(woke.shouldNotify)
        XCTAssertEqual(woke.suppression, .intermediate)

        let final = gate.apply(finalSignal(key: key))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertNil(final.suppression)

        var reportGate = CompletionNotificationGate(source: source)
        _ = reportGate.apply(.mainRunStarted(turnKey: key))
        _ = reportGate.apply(.subagentStarted(turnKey: key, id: "a"))
        _ = reportGate.apply(.subagentFinished(turnKey: key, id: "a"))
        let reportBlocked = reportGate.apply(finalSignal(key: key))
        XCTAssertFalse(reportBlocked.shouldNotify)
        XCTAssertEqual(reportBlocked.suppression, .awaitingWake)
        let report = reportGate.apply(.reportArrived(turnKey: key))
        XCTAssertFalse(report.shouldNotify)
        XCTAssertEqual(report.suppression, .intermediate)
        let reportFinal = reportGate.apply(finalSignal(key: key))
        XCTAssertTrue(reportFinal.shouldNotify)

        var alone = CompletionNotificationGate(source: source)
        _ = alone.apply(.mainRunStarted(turnKey: key))
        let aloneWoke = alone.apply(.parentWoke(turnKey: key))
        XCTAssertFalse(aloneWoke.shouldNotify)
        let aloneReport = alone.apply(.reportArrived(turnKey: key))
        XCTAssertFalse(aloneReport.shouldNotify)
        XCTAssertTrue(alone.notifiedTurnKeys.isEmpty)
    }

    func testPendingQuestionBlocksFinalAndSettleAloneNeverNotifies() {
        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: key))

        let asked = gate.apply(.questionAsked(turnKey: key, batchID: "b1"))
        XCTAssertFalse(asked.shouldNotify)
        XCTAssertEqual(asked.suppression, .pendingQuestion)

        let settled = gate.apply(.questionSettled(turnKey: key, batchID: "b1"))
        XCTAssertFalse(settled.shouldNotify)
        XCTAssertEqual(settled.suppression, .intermediate)

        let unknownSettle = gate.apply(.questionSettled(turnKey: key, batchID: "missing"))
        XCTAssertFalse(unknownSettle.shouldNotify)
        XCTAssertEqual(unknownSettle.suppression, .intermediate)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)
    }

    func testContinuingMainEventsDoNotClearAwaitingWake() {
        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: key))
        _ = gate.apply(.subagentStarted(turnKey: key, id: "a"))
        _ = gate.apply(.subagentFinished(turnKey: key, id: "a"))
        XCTAssertTrue(gate.awaitingWake)

        // The main agent keeps streaming its current round after the subagent
        // ended: that activity is not the wake its report still owes.
        _ = gate.apply(.mainIntermediateTaskEnded(turnKey: key))
        _ = gate.apply(.stepOrToolCompleted(turnKey: key, id: "tool_1"))
        XCTAssertTrue(gate.awaitingWake)

        let blocked = gate.apply(finalSignal(key: key))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertEqual(blocked.suppression, .awaitingWake)

        _ = gate.apply(.parentWoke(turnKey: key))
        let final = gate.apply(finalSignal(key: key))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertNil(final.suppression)
    }

    func testPendingQuestionDedupeAndFinalAfterSettleNotifiesOnce() {
        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: key))
        _ = gate.apply(.questionAsked(turnKey: key, batchID: "b1"))
        _ = gate.apply(.questionAsked(turnKey: key, batchID: "b1"))
        XCTAssertEqual(gate.pendingQuestionIDs, ["b1"])

        let blocked = gate.apply(finalSignal(key: key))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertEqual(blocked.suppression, .pendingQuestion)
        XCTAssertFalse(gate.currentTurnNotified)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)
        XCTAssertTrue(gate.pendingQuestionIDs.contains("b1"))

        let settled = gate.apply(.questionSettled(turnKey: key, batchID: "b1"))
        XCTAssertFalse(settled.shouldNotify)
        XCTAssertEqual(settled.suppression, .intermediate)
        let duplicateSettle = gate.apply(.questionSettled(turnKey: key, batchID: "b1"))
        XCTAssertFalse(duplicateSettle.shouldNotify)
        XCTAssertEqual(duplicateSettle.suppression, .intermediate)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)

        let final = gate.apply(finalSignal(key: key))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertNil(final.suppression)
        let duplicate = gate.apply(finalSignal(key: key))
        XCTAssertFalse(duplicate.shouldNotify)
        XCTAssertEqual(duplicate.suppression, .duplicate)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
    }

    func testPermissionAndCompactionBlockersSuppressUntilResolved() {
        var gate = CompletionNotificationGate(source: source)
        let started = gate.apply(.mainRunStarted(turnKey: key))
        XCTAssertFalse(started.shouldNotify)
        XCTAssertEqual(started.suppression, .intermediate)

        let subagent = gate.apply(.subagentStarted(turnKey: key, id: "a"))
        XCTAssertFalse(subagent.shouldNotify)
        XCTAssertEqual(subagent.suppression, .subagentActive)
        let subagentFinal = gate.apply(finalSignal(key: key))
        XCTAssertFalse(subagentFinal.shouldNotify)
        XCTAssertEqual(subagentFinal.suppression, .subagentActive)

        let subagentDone = gate.apply(.subagentFinished(turnKey: key, id: "a"))
        XCTAssertFalse(subagentDone.shouldNotify)
        XCTAssertEqual(subagentDone.suppression, .awaitingWake)
        let wakeFinal = gate.apply(finalSignal(key: key))
        XCTAssertFalse(wakeFinal.shouldNotify)
        XCTAssertEqual(wakeFinal.suppression, .awaitingWake)

        let woke = gate.apply(.parentWoke(turnKey: key))
        XCTAssertFalse(woke.shouldNotify)
        XCTAssertEqual(woke.suppression, .intermediate)
        let asked = gate.apply(.questionAsked(turnKey: key, batchID: "q1"))
        XCTAssertFalse(asked.shouldNotify)
        XCTAssertEqual(asked.suppression, .pendingQuestion)
        let questionFinal = gate.apply(finalSignal(key: key))
        XCTAssertFalse(questionFinal.shouldNotify)
        XCTAssertEqual(questionFinal.suppression, .pendingQuestion)

        let settled = gate.apply(.questionSettled(turnKey: key, batchID: "q1"))
        XCTAssertFalse(settled.shouldNotify)
        XCTAssertEqual(settled.suppression, .intermediate)
        let permission = gate.apply(.permissionRequested(turnKey: key, id: "p1"))
        XCTAssertFalse(permission.shouldNotify)
        XCTAssertEqual(permission.suppression, .pendingPermission)
        let permissionFinal = gate.apply(finalSignal(key: key))
        XCTAssertFalse(permissionFinal.shouldNotify)
        XCTAssertEqual(permissionFinal.suppression, .pendingPermission)

        let resolved = gate.apply(.permissionResolved(turnKey: key, id: "p1"))
        XCTAssertFalse(resolved.shouldNotify)
        XCTAssertEqual(resolved.suppression, .intermediate)
        let compaction = gate.apply(.compactionStarted(turnKey: key))
        XCTAssertFalse(compaction.shouldNotify)
        XCTAssertEqual(compaction.suppression, .compacting)
        let compactionFinal = gate.apply(finalSignal(key: key))
        XCTAssertFalse(compactionFinal.shouldNotify)
        XCTAssertEqual(compactionFinal.suppression, .compacting)

        let ended = gate.apply(.compactionEnded(turnKey: key))
        XCTAssertFalse(ended.shouldNotify)
        XCTAssertEqual(ended.suppression, .intermediate)
        let final = gate.apply(finalSignal(key: key))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertNil(final.suppression)
        let duplicate = gate.apply(finalSignal(key: key))
        XCTAssertFalse(duplicate.shouldNotify)
        XCTAssertEqual(duplicate.suppression, .duplicate)
    }

    func testFailedCancelledStoppedAndNotSettledNeverNotify() {
        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: key))
        _ = gate.apply(.subagentStarted(turnKey: key, id: "a"))
        _ = gate.apply(.questionAsked(turnKey: key, batchID: "q1"))
        _ = gate.apply(.permissionRequested(turnKey: key, id: "p1"))
        _ = gate.apply(.compactionStarted(turnKey: key))
        let failed = gate.apply(.mainFailed(turnKey: key))
        XCTAssertFalse(failed.shouldNotify)
        XCTAssertEqual(failed.suppression, .notCompleted)
        XCTAssertEqual(gate.terminalTurnKey, key)
        XCTAssertTrue(gate.activeSubagents.isEmpty)
        XCTAssertFalse(gate.awaitingWake)
        XCTAssertTrue(gate.pendingQuestionIDs.isEmpty)
        XCTAssertTrue(gate.pendingPermissionIDs.isEmpty)
        XCTAssertFalse(gate.compacting)
        XCTAssertFalse(gate.hasPendingWork)

        let afterFailed = gate.apply(finalSignal(key: key))
        XCTAssertFalse(afterFailed.shouldNotify)
        XCTAssertEqual(afterFailed.suppression, .notCompleted)

        var cancelledGate = CompletionNotificationGate(source: source)
        _ = cancelledGate.apply(.mainRunStarted(turnKey: key))
        _ = cancelledGate.apply(.questionAsked(turnKey: key, batchID: "q1"))
        let cancelled = cancelledGate.apply(.mainCancelled(turnKey: key))
        XCTAssertFalse(cancelled.shouldNotify)
        XCTAssertEqual(cancelled.suppression, .notCompleted)
        XCTAssertFalse(cancelledGate.hasPendingWork)

        for outcome in [CompletionOutcome.failed("boom"), .cancelled] {
            var outcomeGate = CompletionNotificationGate(source: source)
            _ = outcomeGate.apply(.mainRunStarted(turnKey: key))
            _ = outcomeGate.apply(.questionAsked(turnKey: key, batchID: "q1"))
            _ = outcomeGate.apply(.permissionRequested(turnKey: key, id: "p1"))
            _ = outcomeGate.apply(.compactionStarted(turnKey: key))
            let result = outcomeGate.apply(finalSignal(key: key, outcome: outcome))
            XCTAssertFalse(result.shouldNotify)
            XCTAssertEqual(result.suppression, .notCompleted)
            XCTAssertEqual(outcomeGate.terminalTurnKey, key)
            XCTAssertTrue(outcomeGate.pendingQuestionIDs.isEmpty)
            XCTAssertTrue(outcomeGate.pendingPermissionIDs.isEmpty)
            XCTAssertFalse(outcomeGate.compacting)
        }

        var unsettledGate = CompletionNotificationGate(source: source)
        _ = unsettledGate.apply(.mainRunStarted(turnKey: key))
        let unsettled = unsettledGate.apply(finalSignal(key: key, settled: false))
        XCTAssertFalse(unsettled.shouldNotify)
        XCTAssertEqual(unsettled.suppression, .notSettled)
        XCTAssertFalse(unsettledGate.hasPendingWork)
        XCTAssertEqual(unsettledGate.terminalTurnKey, key)
        let laterFinal = unsettledGate.apply(finalSignal(key: key))
        XCTAssertFalse(laterFinal.shouldNotify)
        XCTAssertEqual(laterFinal.suppression, .notCompleted)
    }

    func testLocalModelSourceKeysAndCompletedOnlyGate() {
        let conversationID = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
        let local = CompletionSource.localModel(conversationID: conversationID)
        XCTAssertEqual(local.kind, .localModel)
        XCTAssertEqual(local.notificationKey, "local-\(conversationID.uuidString)")
        XCTAssertEqual(
            CompletionSourceKind(harnessKind: .localModel),
            .localModel
        )
        let key = CompletionTurnKey.localModel(conversationID: conversationID, turnToken: 3)
        XCTAssertEqual(key, "local:\(conversationID.uuidString):3")

        var gate = CompletionNotificationGate(source: local)
        _ = gate.apply(.mainRunStarted(turnKey: key))
        let final = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertEqual(final.source, local)

        let failedKey = CompletionTurnKey.localModel(conversationID: conversationID, turnToken: 4)
        var failedGate = CompletionNotificationGate(source: local)
        _ = failedGate.apply(.mainRunStarted(turnKey: failedKey))
        let failed = failedGate.apply(.mainFailed(turnKey: failedKey))
        XCTAssertFalse(failed.shouldNotify)
        XCTAssertEqual(failed.suppression, .notCompleted)
    }

    func testNewTurnResetsBlockersResetForNewTurnHasPendingWorkAndEquatable() {
        let turn1 = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 1)
        let turn2 = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 2)
        var gate = CompletionNotificationGate(source: source)
        XCTAssertEqual(gate, CompletionNotificationGate(source: source))
        _ = gate.apply(.mainRunStarted(turnKey: turn1))
        _ = gate.apply(.subagentStarted(turnKey: turn1, id: "a"))
        _ = gate.apply(.questionAsked(turnKey: turn1, batchID: "q1"))
        _ = gate.apply(.permissionRequested(turnKey: turn1, id: "p1"))
        _ = gate.apply(.compactionStarted(turnKey: turn1))
        XCTAssertTrue(gate.hasPendingWork)
        let blocked = gate.apply(finalSignal(key: turn1))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertNotNil(blocked.suppression)

        let startedNew = gate.apply(.mainRunStarted(turnKey: turn2))
        XCTAssertFalse(startedNew.shouldNotify)
        XCTAssertEqual(startedNew.suppression, .intermediate)
        XCTAssertEqual(gate.currentTurnKey, turn2)
        XCTAssertFalse(gate.hasPendingWork)
        XCTAssertFalse(gate.compacting)
        XCTAssertFalse(gate.awaitingWake)

        let finalNew = gate.apply(finalSignal(key: turn2))
        XCTAssertTrue(finalNew.shouldNotify)
        XCTAssertEqual(gate.notifiedTurnKeys, [turn2])
        let oldFinal = gate.apply(finalSignal(key: turn1))
        XCTAssertFalse(oldFinal.shouldNotify)
        XCTAssertEqual(oldFinal.suppression, .unknownTurn)

        gate.resetForNewTurn()
        XCTAssertNil(gate.currentTurnKey)
        XCTAssertFalse(gate.hasPendingWork)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)
        XCTAssertFalse(gate.currentTurnNotified)
        XCTAssertNil(gate.terminalTurnKey)
        XCTAssertEqual(gate, CompletionNotificationGate(source: source))

        let afterReset = gate.apply(finalSignal(key: turn2))
        XCTAssertFalse(afterReset.shouldNotify)
        XCTAssertEqual(afterReset.suppression, .notStarted)

        var equalGate = CompletionNotificationGate(source: source)
        equalGate.resetForNewTurn()
        XCTAssertEqual(equalGate, gate)

        var otherSource = CompletionNotificationGate(source: .openCode(sessionID: "ses_other"))
        otherSource.resetForNewTurn()
        XCTAssertNotEqual(otherSource, gate)
    }
}
