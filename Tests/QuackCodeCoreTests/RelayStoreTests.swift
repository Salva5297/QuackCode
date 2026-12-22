import XCTest
@testable import QuackCodeCore

final class RelayStoreTests: XCTestCase {
    private let serverID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let otherServerID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
    private let otherEndpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!
    private let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
    private let otherConversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000021")!
    private let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000030")!
    private let secondID = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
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

    private func rule(
        id: UUID,
        source: HandoffSource? = nil,
        target: HandoffTarget? = nil,
        includePrompt: Bool = true,
        isEnabled: Bool = true
    ) -> RelayRule {
        RelayRule(
            id: id,
            source: source ?? openSource(),
            target: target ?? .openCodeNewSession(serverID: serverID, label: "Mac · Nueva sesión"),
            includePrompt: includePrompt,
            isEnabled: isEnabled,
            createdAt: fixedNow,
            lastDeliveredTurnKey: nil,
            lastDelivery: nil
        )
    }

    func testStorageKeyAndRoundTrip() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(RelayStore.storageKey, "opencode.relays.v1")
        XCTAssertTrue(RelayStore.load(defaults: defaults).isEmpty)

        let first = rule(id: firstID)
        let second = rule(
            id: secondID,
            source: localSource(),
            target: .localNewConversation(
                endpointID: endpointID,
                modelID: "qwen",
                label: "Box · Qwen"
            )
        )
        var delivered = first
        delivered.lastDeliveredTurnKey = "opencode:s1:4"
        delivered.lastDelivery = .delivered(at: fixedNow.addingTimeInterval(5))
        let failed = second
        var failedRule = failed
        failedRule.lastDelivery = .failed(at: fixedNow.addingTimeInterval(6), failure: .busy)
        let rules = [delivered, failedRule]
        RelayStore.save(rules, defaults: defaults)
        XCTAssertEqual(RelayStore.load(defaults: defaults), rules)
    }

    func testUpsertReplacesInPlaceAndAppends() {
        let first = rule(id: firstID)
        let second = rule(id: secondID, includePrompt: false)
        let initial = [first, second]

        var changed = first
        changed.isEnabled = false
        changed.includePrompt = false
        XCTAssertEqual(RelayStore.upsert(changed, in: initial), [changed, second])

        let third = rule(id: UUID(), includePrompt: true)
        XCTAssertEqual(RelayStore.upsert(third, in: initial), [first, second, third])
    }

    func testRemoveAndRulesForIdentityMatching() {
        let first = rule(id: firstID)
        let second = rule(id: secondID, source: localSource())
        let rules = [first, second]
        XCTAssertEqual(RelayStore.remove(id: firstID, from: rules), [second])
        XCTAssertEqual(RelayStore.remove(id: UUID(), from: rules), rules)

        let matching = RelayStore.rules(for: openSource(), in: rules)
        XCTAssertEqual(matching.map(\.id), [firstID])

        let differentMetadata = rule(
            id: UUID(),
            source: openSource(label: "OpenCode · Otro", title: "Otro título", hop: 2)
        )
        XCTAssertEqual(RelayStore.rules(for: openSource(), in: [differentMetadata]).count, 1)
        XCTAssertEqual(RelayStore.rules(for: differentMetadata.source, in: [first]).count, 1)
        XCTAssertTrue(RelayStore.rules(for: openSource(serverID: otherServerID), in: rules).isEmpty)
        XCTAssertTrue(RelayStore.rules(for: openSource(sessionID: "s2"), in: rules).isEmpty)
        XCTAssertTrue(RelayStore.rules(for: openSource(label: "OpenCode · Otro"), in: [localSource().asRule(id: UUID())]).isEmpty)

        let local = rule(id: secondID, source: localSource())
        XCTAssertEqual(RelayStore.rules(for: localSource(label: "Local · Otro", title: "Otro", hop: 4), in: [local]).count, 1)
        XCTAssertTrue(RelayStore.rules(for: localSource(endpointID: otherEndpointID), in: [local]).isEmpty)
        XCTAssertTrue(RelayStore.rules(for: localSource(conversationID: otherConversationID), in: [local]).isEmpty)
        XCTAssertTrue(RelayStore.rules(for: openSource(), in: [local]).isEmpty)
        XCTAssertTrue(RelayStore.rules(for: localSource(), in: [first]).isEmpty)

        XCTAssertEqual(RelayStore.matches(openSource(), differentMetadata.source), true)
        XCTAssertEqual(RelayStore.matches(localSource(), localSource(label: "Local · Otro")), true)
        XCTAssertEqual(RelayStore.matches(openSource(), localSource()), false)
    }

    func testMarkDeliveredAndFailedOnlyTargetRule() {
        let first = rule(id: firstID)
        let second = rule(id: secondID)
        let initial = [first, second]
        let at = fixedNow.addingTimeInterval(10)

        let delivered = RelayStore.markDelivered(
            ruleID: firstID,
            turnKey: "opencode:s1:9",
            at: at,
            in: initial
        )
        XCTAssertEqual(initial, [first, second], "No muta la entrada")
        XCTAssertEqual(delivered[0].lastDeliveredTurnKey, "opencode:s1:9")
        XCTAssertEqual(delivered[0].lastDelivery, .delivered(at: at))
        XCTAssertEqual(delivered[1], second)

        let failedAt = at.addingTimeInterval(20)
        let failed = RelayStore.markFailed(
            ruleID: firstID,
            failure: .http(503),
            at: failedAt,
            in: delivered
        )
        XCTAssertEqual(failed[0].lastDeliveredTurnKey, "opencode:s1:9")
        XCTAssertEqual(failed[0].lastDelivery, .failed(at: failedAt, failure: .http(503)))
        XCTAssertEqual(failed[1], second)

        let untouched = RelayStore.markFailed(
            ruleID: UUID(),
            failure: .busy,
            at: failedAt,
            in: initial
        )
        XCTAssertEqual(untouched, initial)
    }

    func testCodableRoundTrips() throws {
        let targets: [HandoffTarget] = [
            .openCodeSession(serverID: serverID, sessionID: "s3", label: "Mac · Tres"),
            .openCodeNewSession(serverID: serverID, label: "Mac · Nueva"),
            .localConversation(endpointID: endpointID, conversationID: conversationID, label: "Box · Qwen"),
            .localNewConversation(endpointID: endpointID, modelID: "qwen", label: "Box · Qwen")
        ]
        let sources = [
            openSource(),
            openSource(hop: 2),
            localSource(),
            localSource(hop: 1)
        ]
        for source in sources {
            let data = try JSONEncoder().encode(source)
            XCTAssertEqual(try JSONDecoder().decode(HandoffSource.self, from: data), source)
        }
        for target in targets {
            let data = try JSONEncoder().encode(target)
            XCTAssertEqual(try JSONDecoder().decode(HandoffTarget.self, from: data), target)
            XCTAssertEqual(target.label, try JSONDecoder().decode(HandoffTarget.self, from: data).label)
        }

        let statuses: [RelayDeliveryStatus] = [
            .delivered(at: fixedNow),
            .failed(at: fixedNow.addingTimeInterval(3), failure: .localModelMissing)
        ]
        for status in statuses {
            let data = try JSONEncoder().encode(status)
            XCTAssertEqual(try JSONDecoder().decode(RelayDeliveryStatus.self, from: data), status)
        }

        var stored = rule(id: firstID, source: localSource(), target: targets[2])
        stored.lastDeliveredTurnKey = "local:\(conversationID.uuidString):x"
        stored.lastDelivery = statuses[1]
        let data = try JSONEncoder().encode(stored)
        let decoded = try JSONDecoder().decode(RelayRule.self, from: data)
        XCTAssertEqual(decoded, stored)
        XCTAssertEqual(decoded.id, firstID)
    }
}

private extension HandoffSource {
    func asRule(id: UUID) -> RelayRule {
        RelayRule(
            id: id,
            source: self,
            target: .openCodeNewSession(serverID: UUID(), label: "X"),
            includePrompt: true,
            isEnabled: true,
            createdAt: Date(timeIntervalSince1970: 0),
            lastDeliveredTurnKey: nil,
            lastDelivery: nil
        )
    }
}
