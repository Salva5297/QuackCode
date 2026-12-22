import XCTest
@testable import QuackCodeCore

final class RelayEngineTests: XCTestCase {
    private let serverID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let otherServerID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
    private let otherEndpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!
    private let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
    private let otherConversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000021")!
    private let ruleID = UUID(uuidString: "00000000-0000-0000-0000-000000000030")!
    private let secondRuleID = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
    private let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

    private func openSource(
        label: String = "OpenCode · Mac",
        title: String = "Revisar",
        serverID: UUID? = nil,
        sessionID: String? = "s1",
        hop: Int = 0
    ) -> HandoffSource {
        HandoffSource(
            kind: .openCode,
            label: label,
            title: title,
            serverID: serverID ?? self.serverID,
            sessionID: sessionID,
            hop: hop
        )
    }

    private func localSource(
        label: String = "Local · Ollama · Box",
        title: String = "Local",
        endpointID: UUID? = nil,
        conversationID: UUID? = nil,
        hop: Int = 0
    ) -> HandoffSource {
        HandoffSource(
            kind: .localModel,
            label: label,
            title: title,
            endpointID: endpointID ?? self.endpointID,
            conversationID: conversationID ?? self.conversationID,
            hop: hop
        )
    }

    private func target() -> HandoffTarget {
        .openCodeNewSession(serverID: serverID, label: "Mac · Nueva sesión")
    }

    private func rule(
        id: UUID? = nil,
        source: HandoffSource? = nil,
        target: HandoffTarget? = nil,
        includePrompt: Bool = true,
        isEnabled: Bool = true,
        lastDeliveredTurnKey: String? = nil
    ) -> RelayRule {
        RelayRule(
            id: id ?? ruleID,
            source: source ?? openSource(),
            target: target ?? self.target(),
            includePrompt: includePrompt,
            isEnabled: isEnabled,
            createdAt: fixedNow,
            lastDeliveredTurnKey: lastDeliveredTurnKey,
            lastDelivery: nil
        )
    }

    private func turn(
        source: HandoffSource? = nil,
        turnKey: String = "opencode:s1:1",
        outcome: RelayOutcome = .completed,
        answer: String? = "hola",
        prompt: String? = "pregunta",
        now: Date? = nil
    ) -> RelayTurn {
        RelayTurn(
            source: source ?? openSource(),
            turnKey: turnKey,
            outcome: outcome,
            answer: answer,
            prompt: prompt,
            now: now ?? fixedNow
        )
    }

    func testDecisionGuards() {
        let base = turn()
        let baseRule = rule()
        XCTAssertEqual(RelayEngine.decisions(turn: base, rules: [baseRule]).count, 1)

        XCTAssertTrue(RelayEngine.decisions(turn: base, rules: [rule(isEnabled: false)]).isEmpty)
        XCTAssertTrue(RelayEngine.decisions(turn: turn(outcome: .failed), rules: [baseRule]).isEmpty)
        XCTAssertTrue(RelayEngine.decisions(turn: turn(outcome: .stopped), rules: [baseRule]).isEmpty)
        XCTAssertTrue(RelayEngine.decisions(turn: turn(answer: nil), rules: [baseRule]).isEmpty)
        XCTAssertTrue(RelayEngine.decisions(turn: turn(answer: "  \n\t "), rules: [baseRule]).isEmpty)
        XCTAssertTrue(
            RelayEngine.decisions(turn: base, rules: [rule(lastDeliveredTurnKey: base.turnKey)]).isEmpty
        )
        XCTAssertTrue(
            RelayEngine.decisions(turn: turn(source: openSource(hop: 1)), rules: [baseRule]).isEmpty
        )
        XCTAssertTrue(
            RelayEngine.decisions(
                turn: turn(prompt: HandoffFormatter.render(
                    HandoffFormatter.makeEnvelope(
                        source: openSource(),
                        body: "previo",
                        prompt: nil,
                        includePrompt: false,
                        reason: .manual,
                        now: fixedNow
                    )
                )),
                rules: [baseRule]
            ).isEmpty
        )
    }

    func testSourceMatchingByKindAndIDsIncludingDifferingMetadata() {
        let base = turn()

        let differentLabel = rule(source: openSource(label: "OpenCode · Otro", title: "Otro título"))
        XCTAssertEqual(RelayEngine.decisions(turn: base, rules: [differentLabel]).count, 1)
        let differentHop = rule(source: openSource(hop: 2))
        XCTAssertEqual(RelayEngine.decisions(turn: base, rules: [differentHop]).count, 1)

        let differentServer = rule(source: openSource(serverID: otherServerID))
        XCTAssertTrue(RelayEngine.decisions(turn: base, rules: [differentServer]).isEmpty)
        let differentSession = rule(source: openSource(sessionID: "s2"))
        XCTAssertTrue(RelayEngine.decisions(turn: base, rules: [differentSession]).isEmpty)
        let differentKind = rule(source: localSource())
        XCTAssertTrue(RelayEngine.decisions(turn: base, rules: [differentKind]).isEmpty)

        let localTurn = turn(source: localSource(), turnKey: "local:\(conversationID.uuidString):x")
        let localRule = rule(source: localSource(label: "Local · Otro", title: "Otro"))
        XCTAssertEqual(RelayEngine.decisions(turn: localTurn, rules: [localRule]).count, 1)

        let otherLocalEndpoint = rule(source: localSource(endpointID: otherEndpointID))
        XCTAssertTrue(RelayEngine.decisions(turn: localTurn, rules: [otherLocalEndpoint]).isEmpty)
        let otherLocalConversation = rule(source: localSource(conversationID: otherConversationID))
        XCTAssertTrue(RelayEngine.decisions(turn: localTurn, rules: [otherLocalConversation]).isEmpty)
        let otherKind = rule(source: openSource())
        XCTAssertTrue(RelayEngine.decisions(turn: localTurn, rules: [otherKind]).isEmpty)
    }

    func testDecisionFieldsPromptOptionAndNow() {
        let decision = RelayEngine.decisions(
            turn: turn(answer: "  respuesta  "),
            rules: [rule(includePrompt: true)]
        ).first
        XCTAssertNotNil(decision)
        XCTAssertEqual(decision?.ruleID, ruleID)
        XCTAssertEqual(decision?.target, target())
        XCTAssertEqual(decision?.envelope.reason, .relay)
        XCTAssertEqual(decision?.envelope.hop, 1)
        XCTAssertEqual(decision?.envelope.createdAt, fixedNow)
        XCTAssertEqual(decision?.envelope.body, "  respuesta  ")
        XCTAssertEqual(decision?.envelope.prompt, "pregunta")
        XCTAssertEqual(decision?.envelope.fromLabel, "OpenCode · Mac")
        XCTAssertEqual(decision?.envelope.fromTitle, "Revisar")
        XCTAssertEqual(
            decision?.rendered,
            decision.map { HandoffFormatter.render($0.envelope) }
        )

        let withoutPrompt = RelayEngine.decisions(
            turn: turn(),
            rules: [rule(includePrompt: false)]
        ).first
        XCTAssertNil(withoutPrompt?.envelope.prompt)
    }

    func testMultipleRulesKeepOrder() {
        let first = rule(id: ruleID, target: .openCodeSession(
            serverID: serverID,
            sessionID: "s2",
            label: "Mac · Otra"
        ))
        let disabled = rule(id: UUID(), isEnabled: false)
        let second = rule(id: secondRuleID, source: openSource(), target: .openCodeNewSession(
            serverID: otherServerID,
            label: "Linux · Nueva sesión"
        ))
        let decisions = RelayEngine.decisions(turn: turn(), rules: [first, disabled, second])
        XCTAssertEqual(decisions.map(\.ruleID), [ruleID, secondRuleID])
        XCTAssertEqual(decisions.map(\.target), [first.target, second.target])
    }

    func testRelayTurnBuilderOpenCodeAndLocal() {
        let open = RelayTurnBuilder.openCode(
            source: openSource(hop: 1),
            sessionID: "ses_9",
            turnToken: 7,
            outcome: .failed,
            answer: "respuesta",
            prompt: "pregunta"
        )
        XCTAssertEqual(open.turnKey, "opencode:ses_9:7")
        XCTAssertEqual(open.source, openSource(hop: 1))
        XCTAssertEqual(open.outcome, .failed)
        XCTAssertEqual(open.answer, "respuesta")
        XCTAssertEqual(open.prompt, "pregunta")

        let noOrigin = RelayTurnBuilder.local(
            source: localSource(hop: 3),
            conversationID: conversationID,
            assistantMessageID: conversationID,
            outcome: .completed,
            answer: "hola",
            prompt: "pregunta",
            promptOrigin: nil
        )
        XCTAssertEqual(
            noOrigin.turnKey,
            "local:\(conversationID.uuidString):\(conversationID.uuidString)"
        )
        XCTAssertEqual(noOrigin.source.hop, 0)
        XCTAssertEqual(noOrigin.source.kind, .localModel)
        XCTAssertEqual(noOrigin.outcome, .completed)

        let zeroOrigin = RelayTurnBuilder.local(
            source: localSource(),
            conversationID: conversationID,
            assistantMessageID: otherConversationID,
            outcome: .stopped,
            answer: nil,
            prompt: "pregunta",
            promptOrigin: LocalMessageOrigin(isHandoff: true, hop: 0)
        )
        XCTAssertEqual(zeroOrigin.source.hop, 1)
        XCTAssertEqual(
            zeroOrigin.turnKey,
            "local:\(conversationID.uuidString):\(otherConversationID.uuidString)"
        )

        let hopOrigin = RelayTurnBuilder.local(
            source: localSource(),
            conversationID: conversationID,
            assistantMessageID: conversationID,
            outcome: .completed,
            answer: "hola",
            prompt: nil,
            promptOrigin: LocalMessageOrigin(isHandoff: true, hop: 2)
        )
        XCTAssertEqual(hopOrigin.source.hop, 2)
    }
}
