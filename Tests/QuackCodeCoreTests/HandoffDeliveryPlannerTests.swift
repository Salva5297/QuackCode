import XCTest
@testable import QuackCodeCore

final class HandoffDeliveryPlannerTests: XCTestCase {
    private let activeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let otherID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
    private let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!

    private func envelope() -> HandoffEnvelope {
        HandoffFormatter.makeEnvelope(
            source: HandoffSource(
                kind: .openCode,
                label: "OpenCode · Mac",
                title: "Revisar",
                serverID: activeID,
                sessionID: "ses_1",
                hop: 0
            ),
            body: "hola",
            prompt: "pregunta",
            includePrompt: true,
            reason: .manual,
            now: Date(timeIntervalSince1970: 0)
        )
    }

    func testOpenCodeSessionAndNewSessionSteps() {
        let envelope = envelope()
        let rendered = HandoffFormatter.render(envelope)

        let activeSession = HandoffDeliveryPlanner.steps(
            envelope: envelope,
            rendered: rendered,
            target: .openCodeSession(serverID: activeID, sessionID: "ses_1", label: "Mac · Revisar"),
            activeServerID: activeID
        )
        XCTAssertEqual(activeSession, [.openCodePrompt(
            serverID: activeID,
            sessionID: "ses_1",
            text: rendered,
            openAndFocus: true
        )])

        let otherSession = HandoffDeliveryPlanner.steps(
            envelope: envelope,
            rendered: rendered,
            target: .openCodeSession(serverID: otherID, sessionID: "ses_2", label: "Linux · Otra"),
            activeServerID: activeID
        )
        XCTAssertEqual(otherSession, [.openCodePrompt(
            serverID: otherID,
            sessionID: "ses_2",
            text: rendered,
            openAndFocus: false
        )])

        let activeNew = HandoffDeliveryPlanner.steps(
            envelope: envelope,
            rendered: rendered,
            target: .openCodeNewSession(serverID: activeID, label: "Mac · Nueva sesión"),
            activeServerID: activeID
        )
        XCTAssertEqual(activeNew, [.openCodeNewSession(
            serverID: activeID,
            title: HandoffFormatter.sessionTitle(fromTitle: envelope.fromTitle),
            text: rendered,
            openAndFocus: true
        )])
        XCTAssertEqual(
            HandoffFormatter.sessionTitle(fromTitle: envelope.fromTitle),
            "Handoff: Revisar"
        )

        let otherNew = HandoffDeliveryPlanner.steps(
            envelope: envelope,
            rendered: rendered,
            target: .openCodeNewSession(serverID: otherID, label: "Linux · Nueva sesión"),
            activeServerID: activeID
        )
        XCTAssertEqual(otherNew, [.openCodeNewSession(
            serverID: otherID,
            title: "Handoff: Revisar",
            text: rendered,
            openAndFocus: false
        )])
    }

    func testLocalExistingAndNewStepsCarryOriginAndModels() {
        let envelope = envelope()
        let rendered = HandoffFormatter.render(envelope)
        let origin = LocalMessageOrigin(isHandoff: true, hop: envelope.hop)
        XCTAssertEqual(envelope.hop, 1)

        let existing = HandoffDeliveryPlanner.steps(
            envelope: envelope,
            rendered: rendered,
            target: .localConversation(
                endpointID: endpointID,
                conversationID: conversationID,
                label: "Box · Qwen"
            ),
            activeServerID: activeID
        )
        XCTAssertEqual(existing, [.localAppend(
            conversationID: conversationID,
            endpointID: endpointID,
            modelID: nil,
            text: rendered,
            origin: origin
        )])

        let fresh = HandoffDeliveryPlanner.steps(
            envelope: envelope,
            rendered: rendered,
            target: .localNewConversation(
                endpointID: endpointID,
                modelID: "qwen",
                label: "Box · Qwen"
            ),
            activeServerID: activeID
        )
        XCTAssertEqual(fresh, [.localAppend(
            conversationID: nil,
            endpointID: endpointID,
            modelID: "qwen",
            text: rendered,
            origin: LocalMessageOrigin(isHandoff: true, hop: 1)
        )])
    }
}
