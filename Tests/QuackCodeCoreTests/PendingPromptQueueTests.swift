import Foundation
import XCTest
@testable import QuackCodeCore

final class PendingPromptQueueTests: XCTestCase {
    private let date0 = Date(timeIntervalSince1970: 100)

    private func message(
        _ id: String,
        role: ChatMessage.Role = .user,
        _ text: String,
        at offset: TimeInterval = 0,
        synthetic: Bool = false
    ) -> ChatMessage {
        ChatMessage(
            id: id,
            role: role,
            text: text,
            timestamp: date0.addingTimeInterval(offset),
            isSynthetic: synthetic
        )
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

    private func requireLocalizedError<T: LocalizedError>(_ value: T) {
        XCTAssertNotNil(value.errorDescription)
    }

    func testNoArgInitDefaultsConformancesAndErrorCopy() {
        let queue = PendingPromptQueue()
        XCTAssertTrue(queue.items.isEmpty)
        XCTAssertTrue(queue.knownUserMessageIDs.isEmpty)
        XCTAssertNil(queue.lastServerMessageID)
        XCTAssertEqual(PendingPromptQueue.maxPending, 20)
        XCTAssertEqual(queue, PendingPromptQueue(messages: []))

        let prompt = PendingPrompt(
            id: UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!,
            text: "hola",
            createdAt: date0,
            state: .queued,
            afterMessageID: nil
        )
        requireIdentifiable(prompt)
        requireEquatable(prompt)
        requireSendable(prompt)
        requireEquatable(PendingPromptState.sending)
        requireSendable(PendingPromptState.queued)
        let error = PendingPromptError.tooMany
        requireEquatable(error)
        requireSendable(error)
        requireLocalizedError(error)
        requireEquatable(queue)
        requireSendable(queue)

        withLanguage(.spanish) {
            XCTAssertEqual(error.errorDescription, "Demasiados mensajes en cola.")
        }
        withLanguage(.english) {
            XCTAssertEqual(error.errorDescription, "Too many queued messages.")
        }
    }

    func testInitSeedsKnownNonSyntheticUserIDsAndLastMessageID() {
        let synthetic = message("u-syn", "hola", at: 2, synthetic: true)
        let queue = PendingPromptQueue(messages: [
            message("u1", "hola", at: 0),
            message("a1", role: .assistant, "respuesta", at: 1),
            synthetic
        ])

        XCTAssertEqual(queue.knownUserMessageIDs, ["u1"])
        XCTAssertEqual(queue.lastServerMessageID, "u-syn")
        XCTAssertTrue(queue.items.isEmpty)
    }

    func testEnqueueTrimsRejectsBlankAndCapsAtTwenty() {
        var queue = PendingPromptQueue(messages: [message("m0", "inicial")])
        let blank = queue.enqueue("  \n\t ", at: date0)
        XCTAssertNil(blank)
        XCTAssertTrue(queue.items.isEmpty)

        let first = queue.enqueue("  hola \n", at: date0, id: UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!)
        XCTAssertEqual(first?.text, "hola")
        XCTAssertEqual(first?.state, .sending)
        XCTAssertEqual(first?.createdAt, date0)
        XCTAssertEqual(first?.afterMessageID, "m0")
        XCTAssertEqual(queue.items.first?.id, first?.id)

        var capped = PendingPromptQueue()
        for index in 0..<PendingPromptQueue.maxPending {
            XCTAssertNotNil(capped.enqueue("m\(index)", at: date0.addingTimeInterval(Double(index))))
        }
        XCTAssertEqual(capped.items.count, 20)
        XCTAssertNil(capped.enqueue("uno más", at: date0.addingTimeInterval(30)))
        XCTAssertEqual(capped.items.count, 20)
    }

    func testMarkSentAndRemoveKnownAndUnknownIDs() {
        var queue = PendingPromptQueue()
        let id1 = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let id2 = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let first = queue.enqueue("uno", at: date0, id: id1)!
        let second = queue.enqueue("dos", at: date0.addingTimeInterval(1), id: id2)!
        XCTAssertEqual(first.state, .sending)
        XCTAssertEqual(second.state, .sending)

        queue.markSent(id: id1)
        XCTAssertEqual(queue.items.first(where: { $0.id == id1 })?.state, .queued)
        XCTAssertEqual(queue.items.first(where: { $0.id == id2 })?.state, .sending)

        queue.markSent(id: id2)
        queue.markSent(id: id1)
        queue.markSent(id: UUID())
        XCTAssertEqual(queue.items.map(\.id), [id1, id2])
        XCTAssertEqual(queue.items.map(\.state), [.queued, .queued])
        let queuedFirst = queue.items[0]
        let queuedSecond = queue.items[1]

        XCTAssertNil(queue.remove(id: UUID()))
        XCTAssertEqual(queue.items.map(\.id), [id1, id2])

        let removedFirst = queue.remove(id: id1)
        XCTAssertEqual(removedFirst, queuedFirst)
        XCTAssertEqual(queue.items.map(\.id), [id2])
        XCTAssertEqual(queue.remove(id: id2), queuedSecond)
        XCTAssertTrue(queue.items.isEmpty)
        XCTAssertNil(queue.remove(id: id2))
    }

    func testDisplayMessagesAppendsPendingRowsAfterServerInQueueOrder() {
        let server = [
            message("u1", "pregunta", at: 0),
            message("a1", role: .assistant, "respuesta", at: 1)
        ]
        var queue = PendingPromptQueue(messages: server)
        let id1 = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let id2 = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        _ = queue.enqueue("  primero  ", at: date0.addingTimeInterval(2), id: id1)
        _ = queue.enqueue("segundo", at: date0.addingTimeInterval(3), id: id2)

        let displayed = queue.displayMessages(server: server)
        XCTAssertEqual(displayed.prefix(2), server[...])
        XCTAssertEqual(displayed.count, 4)
        XCTAssertEqual(displayed[2].id, "pending-\(id1.uuidString)")
        XCTAssertEqual(displayed[2].role, .user)
        XCTAssertEqual(displayed[2].text, "primero")
        XCTAssertEqual(displayed[2].timestamp, date0.addingTimeInterval(2))
        XCTAssertTrue(displayed[2].isFinished)
        XCTAssertFalse(displayed[2].isSynthetic)
        XCTAssertEqual(displayed[3].id, "pending-\(id2.uuidString)")
        XCTAssertEqual(displayed[3].text, "segundo")
    }

    func testReconcileIgnoresKnownSyntheticNonUserAndConsumesDuplicatesFIFO() {
        let old = message("u-old", "hola", at: 0)
        let synthetic = message("u-syn", "hola", at: 1, synthetic: true)
        let assistant = message("a0", role: .assistant, "hola", at: 2)
        let initial = [old, synthetic, assistant]
        var queue = PendingPromptQueue(messages: initial)
        let id1 = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let id2 = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        _ = queue.enqueue("  hola  ", at: date0.addingTimeInterval(3), id: id1)
        _ = queue.enqueue("hola", at: date0.addingTimeInterval(4), id: id2)

        let firstReading = initial + [
            message("tool1", role: .tool, "hola", at: 5),
            message("u-new-1", "  hola\n", at: 6)
        ]
        let firstConsumed = queue.reconcile(with: firstReading)
        XCTAssertEqual(firstConsumed.map(\.id), [id1])
        XCTAssertEqual(queue.items.map(\.id), [id2])
        XCTAssertTrue(queue.knownUserMessageIDs.contains("u-new-1"))
        XCTAssertTrue(queue.knownUserMessageIDs.contains("u-old"))
        XCTAssertFalse(queue.knownUserMessageIDs.contains("u-syn"))
        XCTAssertEqual(queue.lastServerMessageID, "u-new-1")
        XCTAssertEqual(
            queue.displayMessages(server: firstReading).map(\.id),
            firstReading.map(\.id) + ["pending-\(id2.uuidString)"]
        )

        let secondReading = firstReading + [message("u-new-2", "hola", at: 7)]
        let secondConsumed = queue.reconcile(with: secondReading)
        XCTAssertEqual(secondConsumed.map(\.id), [id2])
        XCTAssertTrue(queue.items.isEmpty)
        XCTAssertTrue(queue.knownUserMessageIDs.contains("u-new-2"))
        XCTAssertEqual(queue.lastServerMessageID, "u-new-2")
        XCTAssertFalse(queue.displayMessages(server: secondReading).contains { $0.id.hasPrefix("pending-") })
    }

    func testReconcileWhitespaceAnchorPresentAndMissingFallback() {
        var anchored = PendingPromptQueue(messages: [
            message("m0", "later", at: 0),
            message("a0", role: .assistant, "ok", at: 1)
        ])
        _ = anchored.enqueue("  a  b  ", at: date0.addingTimeInterval(2))
        XCTAssertEqual(anchored.items.first?.text, "a  b")

        // Same text before the anchor is not eligible.
        let beforeAnchor = [
            message("before", "  a  b  ", at: -1),
            message("m0", "later", at: 0),
            message("a0", role: .assistant, "ok", at: 1)
        ]
        XCTAssertTrue(anchored.reconcile(with: beforeAnchor).isEmpty)
        XCTAssertEqual(anchored.items.count, 1)
        XCTAssertTrue(anchored.knownUserMessageIDs.contains("before"))

        // A new message after the anchor with outer whitespace matches; an
        // internal extra space is preserved.
        var afterAnchor = PendingPromptQueue(messages: beforeAnchor)
        _ = afterAnchor.enqueue("  a  b  ", at: date0.addingTimeInterval(2))
        let withWrongInner = beforeAnchor + [message("u-wrong", " a b ", at: 3)]
        XCTAssertTrue(afterAnchor.reconcile(with: withWrongInner).isEmpty)
        let withMatch = withWrongInner + [message("u-match", "\n  a  b  \t", at: 4)]
        XCTAssertEqual(afterAnchor.reconcile(with: withMatch).map(\.text), ["a  b"])
        XCTAssertTrue(afterAnchor.items.isEmpty)

        // The anchor disappeared from the reading: any unknown user message
        // may match.
        var fallback = PendingPromptQueue(messages: [message("gone", "x", at: 0)])
        _ = fallback.enqueue("hola", at: date0.addingTimeInterval(1))
        let readingWithoutAnchor = [message("u-any", "  hola ", at: 2)]
        XCTAssertEqual(fallback.reconcile(with: readingWithoutAnchor).map(\.text), ["hola"])
    }

    func testReconcileWithoutPendingStillAdvancesKnownIDsAndAnchor() {
        var queue = PendingPromptQueue()
        let reading = [
            message("u1", "uno", at: 0),
            message("a1", role: .assistant, "dos", at: 1),
            message("u2", "tres", at: 2)
        ]
        XCTAssertTrue(queue.reconcile(with: reading).isEmpty)
        XCTAssertEqual(queue.knownUserMessageIDs, ["u1", "u2"])
        XCTAssertEqual(queue.lastServerMessageID, "u2")

        let next = queue.enqueue("cuatro", at: date0.addingTimeInterval(3))
        XCTAssertEqual(next?.afterMessageID, "u2")

        // An empty reading clears the anchor to nil without losing the known IDs.
        XCTAssertTrue(queue.reconcile(with: []).isEmpty)
        XCTAssertNil(queue.lastServerMessageID)
        XCTAssertEqual(queue.knownUserMessageIDs, ["u1", "u2"])
        XCTAssertEqual(queue.items.first?.id, next?.id)
    }
}
