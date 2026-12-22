import XCTest
@testable import QuackCodeCore

final class HarnessBoardBuilderTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func openCode(
        sessionID: String = "ses_1",
        serverName: String = "Mac",
        title: String = "Sesión",
        isRunning: Bool = false,
        hasPendingPermission: Bool = false,
        pendingAction: String? = nil,
        isFailed: Bool = false,
        unread: Int = 0,
        modelName: String? = nil,
        updatedAt: Date? = nil
    ) -> OpenCodeBoardInput {
        OpenCodeBoardInput(
            serverID: UUID(uuidString: "00000000-0000-0000-0000-000000000001"),
            serverName: serverName,
            sessionID: sessionID,
            title: title,
            isRunning: isRunning,
            hasPendingPermission: hasPendingPermission,
            pendingAction: pendingAction,
            isFailed: isFailed,
            unread: unread,
            modelName: modelName,
            updatedAt: updatedAt
        )
    }

    private func local(
        conversationID: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!,
        endpointID: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!,
        endpointName: String = "Box",
        runtimeKind: LocalRuntimeKind = .ollama,
        title: String = "Local",
        modelDisplayName: String? = "qwen",
        isGenerating: Bool = false,
        isFailed: Bool = false,
        unread: Int = 0,
        lastRate: Double? = nil,
        updatedAt: Date? = nil
    ) -> LocalBoardInput {
        LocalBoardInput(
            conversationID: conversationID,
            endpointID: endpointID,
            endpointName: endpointName,
            runtimeKind: runtimeKind,
            title: title,
            modelDisplayName: modelDisplayName,
            isGenerating: isGenerating,
            isFailed: isFailed,
            unread: unread,
            lastRate: lastRate,
            updatedAt: updatedAt
        )
    }

    private func presence(of input: OpenCodeBoardInput) -> HarnessPresence? {
        HarnessBoardBuilder.items(openCode: [input], local: []).first?.presence
    }

    private func presence(of input: LocalBoardInput) -> HarnessPresence? {
        HarnessBoardBuilder.items(openCode: [], local: [input]).first?.presence
    }

    func testOpenCodePresenceRules() {
        XCTAssertEqual(
            presence(of: openCode(
                isRunning: true,
                hasPendingPermission: true,
                isFailed: true,
                unread: 3
            )),
            .needsYou,
            "El permiso gana a trabajar, fallar y no leído"
        )
        XCTAssertEqual(
            presence(of: openCode(isRunning: true, isFailed: true, unread: 2)),
            .working
        )
        XCTAssertEqual(
            presence(of: openCode(isFailed: true, unread: 2)),
            .failed
        )
        XCTAssertEqual(presence(of: openCode(unread: 1)), .done)
        XCTAssertEqual(presence(of: openCode()), .idle)
    }

    func testLocalPresenceRules() {
        XCTAssertEqual(
            presence(of: local(isGenerating: true, isFailed: true, unread: 2)),
            .working
        )
        XCTAssertEqual(
            presence(of: local(isFailed: true, unread: 2)),
            .failed
        )
        XCTAssertEqual(presence(of: local(unread: 1)), .done)
        XCTAssertEqual(presence(of: local()), .idle)
        XCTAssertEqual(
            presence(of: local(isFailed: true)),
            .failed,
            "Un chat local con el endpoint ausente cuenta como fallido"
        )
    }

    func testLabelsTitlesIdentifiersAndPassthrough() {
        let openID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
        let open = openCode(
            sessionID: "ses_1",
            serverName: "Mac",
            title: "  Chat con espacios  ",
            hasPendingPermission: true,
            pendingAction: "bash",
            unread: 3,
            modelName: "qwen",
            updatedAt: t0
        )
        let localInput = local(
            conversationID: conversationID,
            endpointID: endpointID,
            endpointName: "Box",
            runtimeKind: .ollama,
            title: "Local chat",
            modelDisplayName: "qwen2.5",
            lastRate: 28.4,
            updatedAt: t0.addingTimeInterval(1)
        )
        let items = HarnessBoardBuilder.items(openCode: [open], local: [localInput])
        XCTAssertEqual(items.count, 2)

        let openItem = items.first { $0.id == "opencode:ses_1" }
        XCTAssertNotNil(openItem)
        XCTAssertEqual(openItem?.id, "opencode:ses_1")
        XCTAssertEqual(openItem?.kind, .openCode)
        XCTAssertEqual(openItem?.harnessLabel, "OpenCode · Mac")
        XCTAssertEqual(openItem?.title, "  Chat con espacios  ")
        XCTAssertEqual(openItem?.subtitle, "qwen")
        XCTAssertEqual(openItem?.presence, .needsYou)
        XCTAssertEqual(openItem?.unread, 3)
        XCTAssertEqual(openItem?.detail, "bash")
        XCTAssertNil(openItem?.rate)
        XCTAssertEqual(openItem?.updatedAt, t0)
        XCTAssertEqual(openItem?.target, .openCode(sessionID: "ses_1"))
        XCTAssertEqual(openItem?.target, .openCode(sessionID: "ses_1"))
        XCTAssertNotNil(openID)

        let localItem = items.first { $0.id == "local:\(conversationID.uuidString)" }
        XCTAssertNotNil(localItem)
        XCTAssertEqual(localItem?.kind, .localModel)
        XCTAssertEqual(localItem?.harnessLabel, "Local · Ollama · Box")
        XCTAssertEqual(localItem?.title, "Local chat")
        XCTAssertEqual(localItem?.subtitle, "qwen2.5")
        XCTAssertEqual(localItem?.presence, .idle)
        XCTAssertEqual(localItem?.unread, 0)
        XCTAssertNil(localItem?.detail)
        XCTAssertEqual(localItem?.rate ?? -1, 28.4, accuracy: 0.0001)
        XCTAssertEqual(localItem?.updatedAt, t0.addingTimeInterval(1))
        XCTAssertEqual(
            localItem?.target,
            .localChat(conversationID: conversationID, endpointID: endpointID)
        )

        XCTAssertNil(
            HarnessBoardBuilder.items(
                openCode: [openCode(title: "Sin modelo")],
                local: []
            ).first?.subtitle
        )
    }

    func testEmptyTitleFallbacksAndCopyInBothLanguages() {
        withLanguage(.english) {
            let items = HarnessBoardBuilder.items(
                openCode: [openCode(title: "   ")],
                local: [local(endpointName: "Box", runtimeKind: .openAICompatible, title: "")]
            )
            XCTAssertEqual(items.first { $0.kind == .openCode }?.title, "Untitled session")
            XCTAssertEqual(items.first { $0.kind == .localModel }?.title, "Local chat")
            XCTAssertEqual(
                HarnessBoardBuilder.localLabel(endpointName: "Box", kind: .openAICompatible),
                "Local · OpenAI-compatible · Box"
            )
            XCTAssertEqual(HarnessBoardBuilder.openCodeLabel(serverName: "Mac"), "OpenCode · Mac")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.needsYou), "Needs you")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.working), "Working")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.done), "Done")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.failed), "Failed")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.idle), "Idle")
            XCTAssertEqual(HarnessBoardCopy.emptyEyebrow, "No conversations")
            XCTAssertEqual(
                HarnessBoardCopy.emptyMessage,
                "No conversations yet. Open a session or chat with a local model."
            )
            XCTAssertEqual(HarnessBoardCopy.newSessionLabel, "New session")
            XCTAssertEqual(HarnessBoardCopy.localChatLabel, "Local chat")
        }

        withLanguage(.spanish) {
            let items = HarnessBoardBuilder.items(
                openCode: [openCode(title: "")],
                local: [local(endpointName: "Box", runtimeKind: .openAICompatible, title: "  ")]
            )
            XCTAssertEqual(items.first { $0.kind == .openCode }?.title, "Sesión sin título")
            XCTAssertEqual(items.first { $0.kind == .localModel }?.title, "Chat local")
            XCTAssertEqual(
                HarnessBoardBuilder.localLabel(endpointName: "Box", kind: .openAICompatible),
                "Local · Compatible con OpenAI · Box"
            )
            XCTAssertEqual(HarnessBoardBuilder.openCodeLabel(serverName: "Mac"), "OpenCode · Mac")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.needsYou), "Te necesita")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.working), "Trabajando")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.done), "Terminado")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.failed), "Con error")
            XCTAssertEqual(HarnessBoardBuilder.presenceLabel(.idle), "En espera")
            XCTAssertEqual(HarnessBoardCopy.emptyEyebrow, "Sin conversaciones")
            XCTAssertEqual(
                HarnessBoardCopy.emptyMessage,
                "Aún no hay conversaciones. Abre una sesión o habla con un modelo local."
            )
            XCTAssertEqual(HarnessBoardCopy.newSessionLabel, "Nueva sesión")
            XCTAssertEqual(HarnessBoardCopy.localChatLabel, "Chat local")
        }
    }

    func testCallTimeSnapshotsDoNotChangeWithLanguage() {
        withLanguage(.english) {
            let items = HarnessBoardBuilder.items(
                openCode: [openCode(title: "")],
                local: [local(runtimeKind: .openAICompatible, title: "")]
            )
            let openItem = items.first { $0.kind == .openCode }
            let localItem = items.first { $0.kind == .localModel }
            XCTAssertEqual(openItem?.title, "Untitled session")
            XCTAssertEqual(localItem?.title, "Local chat")
            XCTAssertEqual(localItem?.harnessLabel, "Local · OpenAI-compatible · Box")

            withLanguage(.spanish) {
                XCTAssertEqual(openItem?.title, "Untitled session")
                XCTAssertEqual(localItem?.title, "Local chat")
                XCTAssertEqual(localItem?.harnessLabel, "Local · OpenAI-compatible · Box")
                XCTAssertEqual(
                    HarnessBoardBuilder.presenceLabel(openItem?.presence ?? .idle),
                    "En espera"
                )
                let rebuilt = HarnessBoardBuilder.items(
                    openCode: [openCode(title: "")],
                    local: [local(runtimeKind: .openAICompatible, title: "")]
                )
                XCTAssertEqual(rebuilt.first { $0.kind == .openCode }?.title, "Sesión sin título")
                XCTAssertEqual(
                    rebuilt.first { $0.kind == .localModel }?.harnessLabel,
                    "Local · Compatible con OpenAI · Box"
                )
            }
        }
    }

    func testSortingAcrossPresencesDatesTitlesAndIDs() {
        let items = HarnessBoardBuilder.items(
            openCode: [
                openCode(sessionID: "idle", title: "Idle", updatedAt: t0.addingTimeInterval(5)),
                openCode(sessionID: "done", title: "Done", unread: 1, updatedAt: t0.addingTimeInterval(4)),
                openCode(sessionID: "failed", title: "Failed", isFailed: true, updatedAt: t0.addingTimeInterval(3)),
                openCode(
                    sessionID: "permission",
                    title: "Needs",
                    hasPendingPermission: true,
                    updatedAt: t0.addingTimeInterval(1)
                )
            ],
            local: [
                local(
                    conversationID: UUID(uuidString: "00000000-0000-0000-0000-000000000030")!,
                    title: "Working",
                    isGenerating: true,
                    updatedAt: t0.addingTimeInterval(2)
                )
            ]
        )
        XCTAssertEqual(
            items.map(\.presence),
            [.needsYou, .working, .done, .failed, .idle]
        )

        let dated = HarnessBoardBuilder.items(
            openCode: [
                openCode(sessionID: "nil", title: "A", updatedAt: nil),
                openCode(sessionID: "old", title: "B", updatedAt: t0),
                openCode(sessionID: "new", title: "C", updatedAt: t0.addingTimeInterval(10))
            ],
            local: []
        )
        XCTAssertEqual(dated.map(\.title), ["C", "B", "A"])
        XCTAssertNil(dated.last?.updatedAt)

        let titles = HarnessBoardBuilder.items(
            openCode: [
                openCode(sessionID: "beta", title: "Beta", updatedAt: t0),
                openCode(sessionID: "alpha", title: "Alpha", updatedAt: t0)
            ],
            local: []
        )
        XCTAssertEqual(titles.map(\.title), ["Alpha", "Beta"])

        let ids = HarnessBoardBuilder.items(
            openCode: [
                openCode(sessionID: "opencode:2", title: "Same", updatedAt: t0),
                openCode(sessionID: "opencode:1", title: "Same", updatedAt: t0)
            ],
            local: []
        )
        XCTAssertEqual(ids.map(\.id), ["opencode:opencode:1", "opencode:opencode:2"])
    }

    func testGroupedOmitsEmptyPresencesAndPreservesInputOrder() {
        let items = [
            HarnessBoardItem(
                id: "idle",
                kind: .openCode,
                harnessLabel: "OpenCode · Mac",
                title: "Idle",
                subtitle: nil,
                presence: .idle,
                unread: 0,
                detail: nil,
                rate: nil,
                updatedAt: nil,
                target: .openCode(sessionID: "idle")
            ),
            HarnessBoardItem(
                id: "needs-1",
                kind: .openCode,
                harnessLabel: "OpenCode · Mac",
                title: "Needs 1",
                subtitle: nil,
                presence: .needsYou,
                unread: 0,
                detail: "bash",
                rate: nil,
                updatedAt: nil,
                target: .openCode(sessionID: "needs-1")
            ),
            HarnessBoardItem(
                id: "done",
                kind: .openCode,
                harnessLabel: "OpenCode · Mac",
                title: "Done",
                subtitle: nil,
                presence: .done,
                unread: 1,
                detail: nil,
                rate: nil,
                updatedAt: nil,
                target: .openCode(sessionID: "done")
            ),
            HarnessBoardItem(
                id: "needs-2",
                kind: .openCode,
                harnessLabel: "OpenCode · Mac",
                title: "Needs 2",
                subtitle: nil,
                presence: .needsYou,
                unread: 0,
                detail: "edit",
                rate: nil,
                updatedAt: nil,
                target: .openCode(sessionID: "needs-2")
            )
        ]
        let sections = HarnessBoardBuilder.grouped(items)
        XCTAssertEqual(sections.map(\.presence), [.needsYou, .done, .idle])
        XCTAssertEqual(sections[0].items.map(\.id), ["needs-1", "needs-2"])
        XCTAssertEqual(sections[1].items.map(\.id), ["done"])
        XCTAssertEqual(sections[2].items.map(\.id), ["idle"])
    }

    func testKindAndTargetCodableRoundTrip() throws {
        let open = HarnessKind.openCode
        let localKind = HarnessKind.localModel
        XCTAssertEqual(
            try JSONDecoder().decode(HarnessKind.self, from: JSONEncoder().encode(open)),
            .openCode
        )
        XCTAssertEqual(
            try JSONDecoder().decode(HarnessKind.self, from: JSONEncoder().encode(localKind)),
            .localModel
        )

        let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
        let targets: [HarnessTarget] = [
            .openCode(sessionID: "ses_1"),
            .localChat(conversationID: conversationID, endpointID: endpointID)
        ]
        for target in targets {
            let data = try JSONEncoder().encode(target)
            XCTAssertEqual(try JSONDecoder().decode(HarnessTarget.self, from: data), target)
        }
    }
}
