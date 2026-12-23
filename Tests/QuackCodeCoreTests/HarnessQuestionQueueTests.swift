import Foundation
import XCTest
@testable import QuackCodeCore

final class HarnessQuestionQueueTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func batch(_ id: String, requestID: String) -> HarnessQuestionBatch {
        HarnessQuestionBatch(
            id: id,
            source: .claudeControlRequest(requestID: requestID, originalInput: .object([:])),
            questions: [
                HarnessQuestion(
                    id: "Q",
                    header: "H",
                    question: "Q",
                    options: [
                        HarnessQuestionOption(id: "0", label: "A"),
                        HarnessQuestionOption(id: "1", label: "B")
                    ],
                    allowsMultiple: false,
                    allowsOther: true,
                    isSecret: false,
                    isRequired: true
                )
            ],
            message: nil,
            createdAt: epoch
        )
    }

    private func response(_ batchID: String, declined: Bool = false, answer: HarnessQuestionAnswer? = nil) -> HarnessQuestionResponse {
        HarnessQuestionResponse(
            batchID: batchID,
            answers: answer.map { [$0] } ?? [],
            isDeclined: declined
        )
    }

    func testFIFOEnqueueCurrentAndOrder() {
        var queue = HarnessQuestionQueue()
        XCTAssertNil(queue.current)
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.count, 0)
        let first = batch("b1", requestID: "r1")
        let second = batch("b2", requestID: "r2")
        let third = batch("b3", requestID: "r3")
        XCTAssertTrue(queue.enqueue(first))
        XCTAssertTrue(queue.enqueue(second))
        XCTAssertTrue(queue.enqueue(third))
        XCTAssertEqual(queue.current, first)
        XCTAssertEqual(queue.batches.map(\.id), ["b1", "b2", "b3"])
        XCTAssertEqual(queue.count, 3)
        XCTAssertFalse(queue.isEmpty)
    }

    func testDuplicateBatchAndRequestIDDedupe() {
        var queue = HarnessQuestionQueue()
        let first = batch("b1", requestID: "r1")
        XCTAssertTrue(queue.enqueue(first))
        XCTAssertFalse(queue.enqueue(first))
        XCTAssertFalse(queue.enqueue(batch("b1", requestID: "other")))
        XCTAssertFalse(queue.enqueue(batch("other", requestID: "r1")))
        XCTAssertEqual(queue.count, 1)

        XCTAssertNotNil(queue.settle(response("b1")))
        XCTAssertTrue(queue.enqueue(batch("other", requestID: "r1")))
        XCTAssertEqual(queue.current?.id, "other")

        var cancelQueue = HarnessQuestionQueue()
        XCTAssertTrue(cancelQueue.enqueue(batch("c1", requestID: "same")))
        XCTAssertFalse(cancelQueue.enqueue(batch("c2", requestID: "same")))
        XCTAssertNotNil(cancelQueue.cancel(requestID: "same"))
        XCTAssertTrue(cancelQueue.enqueue(batch("c2", requestID: "same")))

        var emptyRequestQueue = HarnessQuestionQueue()
        XCTAssertTrue(emptyRequestQueue.enqueue(batch("e1", requestID: "")))
        XCTAssertFalse(emptyRequestQueue.enqueue(batch("e1", requestID: "")))
        XCTAssertTrue(emptyRequestQueue.enqueue(batch("e2", requestID: "")))
        XCTAssertEqual(emptyRequestQueue.count, 2)
    }

    func testSettleAnsweredCurrentPromotesNext() {
        var queue = HarnessQuestionQueue()
        let first = batch("b1", requestID: "r1")
        let second = batch("b2", requestID: "r2")
        queue.enqueue(first)
        queue.enqueue(second)
        let answer = HarnessQuestionAnswer(questionID: "Q", selectedOptionIDs: ["1"], otherText: "extra")
        let settled = queue.settle(response("b1", answer: answer))
        XCTAssertEqual(settled, first)
        XCTAssertEqual(queue.current, second)
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(response("b2", answer: answer).answer(for: "Q"), answer)

        let wrong = queue.settle(response("wrong", answer: answer))
        XCTAssertNil(wrong)
        XCTAssertEqual(queue.current, second)
        XCTAssertNotNil(queue.settle(response("b2", answer: answer)))
        XCTAssertNil(queue.current)
        XCTAssertTrue(queue.isEmpty)
        XCTAssertNil(queue.settle(response("b2")))
        var emptyQueue = HarnessQuestionQueue()
        XCTAssertNil(emptyQueue.settle(response("none")))
    }

    func testSettleDeclinedSkipPromotesNext() {
        var queue = HarnessQuestionQueue()
        let first = batch("b1", requestID: "r1")
        let second = batch("b2", requestID: "r2")
        queue.enqueue(first)
        queue.enqueue(second)
        let declined = response("b1", declined: true)
        XCTAssertEqual(HarnessQuestionPersistence.responseState(declined), .skipped)
        XCTAssertEqual(queue.settle(declined), first)
        XCTAssertEqual(queue.current, second)
        XCTAssertEqual(queue.count, 1)
    }

    func testCancelCurrentAndQueuedByRequestID() {
        var queue = HarnessQuestionQueue()
        let first = batch("b1", requestID: "r1")
        let second = batch("b2", requestID: "r2")
        let third = batch("b3", requestID: "r3")
        queue.enqueue(first)
        queue.enqueue(second)
        queue.enqueue(third)

        XCTAssertEqual(queue.cancel(requestID: "r1"), first)
        XCTAssertEqual(queue.current, second)
        XCTAssertEqual(queue.batches.map(\.id), ["b2", "b3"])

        XCTAssertEqual(queue.cancel(requestID: "r3"), third)
        XCTAssertEqual(queue.batches.map(\.id), ["b2"])
        XCTAssertNil(queue.cancel(requestID: "unknown"))
        XCTAssertNil(queue.cancel(requestID: ""))
        XCTAssertEqual(queue.batches.map(\.id), ["b2"])
        XCTAssertNil(queue.cancel(requestID: "b2"))
        XCTAssertEqual(queue.count, 1)

        var batchIDQueue = HarnessQuestionQueue()
        let custom = batch("custom-id", requestID: "req")
        batchIDQueue.enqueue(custom)
        XCTAssertNil(batchIDQueue.cancel(requestID: "custom-id"))
        XCTAssertEqual(batchIDQueue.current, custom)
    }

    func testExpireAllAndInitializerDedupe() {
        let first = batch("b1", requestID: "r1")
        let duplicate = batch("b1", requestID: "r1")
        let second = batch("b2", requestID: "r2")
        var queue = HarnessQuestionQueue(batches: [first, duplicate, second])
        XCTAssertEqual(queue.batches.map(\.id), ["b1", "b2"])
        let expired = queue.expireAll()
        XCTAssertEqual(expired.map(\.id), ["b1", "b2"])
        XCTAssertTrue(queue.isEmpty)
        XCTAssertNil(queue.current)
        XCTAssertEqual(queue.expireAll(), [])
        XCTAssertTrue(queue.enqueue(first))
        XCTAssertEqual(queue.current?.id, "b1")
    }

    func testCompletionSignalQuestionAskedBlocksAndSettledUnblocksFinal() {
        var queue = HarnessQuestionQueue()
        let first = batch("b1", requestID: "r1")
        XCTAssertTrue(queue.enqueue(first))
        let key = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 1)
        var gate = CompletionNotificationGate(source: .openCode(sessionID: "ses_main"))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        for pending in queue.batches {
            let asked = gate.apply(.questionAsked(turnKey: key, batchID: pending.id))
            XCTAssertFalse(asked.shouldNotify)
            XCTAssertEqual(asked.suppression, .pendingQuestion)
        }
        let blocked = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertEqual(blocked.suppression, .pendingQuestion)
        let removed = queue.settle(response("b1", answer: HarnessQuestionAnswer(questionID: "Q", selectedOptionIDs: ["0"])))
        XCTAssertEqual(removed?.id, first.id)
        let settled = gate.apply(.questionSettled(turnKey: key, batchID: first.id))
        XCTAssertFalse(settled.shouldNotify)
        XCTAssertEqual(settled.suppression, .intermediate)
        let final = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertNil(final.suppression)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
    }

    func testCompletionSignalQuestionCancelExpiryAndRacedFinalNoReplay() {
        var queue = HarnessQuestionQueue()
        let first = batch("b1", requestID: "r1")
        let second = batch("b2", requestID: "r2")
        XCTAssertTrue(queue.enqueue(first))
        XCTAssertTrue(queue.enqueue(second))
        let key = CompletionTurnKey.openCode(sessionID: "ses_main", turnToken: 1)
        var gate = CompletionNotificationGate(source: .openCode(sessionID: "ses_main"))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        for pending in queue.batches {
            _ = gate.apply(.questionAsked(turnKey: key, batchID: pending.id))
        }
        let racedFinal = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertFalse(racedFinal.shouldNotify)
        XCTAssertEqual(racedFinal.suppression, .pendingQuestion)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)

        let cancelled = queue.cancel(requestID: "r1")
        XCTAssertEqual(cancelled?.id, first.id)
        let cancelDecision = gate.apply(.questionSettled(turnKey: key, batchID: first.id))
        XCTAssertFalse(cancelDecision.shouldNotify)
        XCTAssertEqual(cancelDecision.suppression, .pendingQuestion)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)

        let expired = queue.expireAll()
        XCTAssertEqual(expired.map(\.id), [second.id])
        for batch in expired {
            let expireDecision = gate.apply(.questionSettled(turnKey: key, batchID: batch.id))
            XCTAssertFalse(expireDecision.shouldNotify)
        }
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)
        let finalAfterSettle = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertTrue(finalAfterSettle.shouldNotify)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
        let duplicate = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertFalse(duplicate.shouldNotify)
        XCTAssertEqual(duplicate.suppression, .duplicate)
    }

}
