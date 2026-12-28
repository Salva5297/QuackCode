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

    // MARK: - Sprint 12 harness board integration

    private func harness(
        conversationID: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!,
        connectionID: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000201")!,
        connectionName: String = "Mac",
        kind: HarnessKind = .claudeCode,
        title: String = "Conversación",
        isWorking: Bool = false,
        isFailed: Bool = false,
        hasPendingQuestion: Bool = false,
        pendingQuestionHeader: String? = nil,
        lastFailure: String? = nil,
        lastMessageAt: Date? = nil,
        model: String? = nil,
        updatedAt: Date? = nil
    ) -> HarnessBoardInput {
        HarnessBoardInput(
            conversationID: conversationID,
            connectionID: connectionID,
            connectionName: connectionName,
            kind: kind,
            title: title,
            isWorking: isWorking,
            isFailed: isFailed,
            hasPendingQuestion: hasPendingQuestion,
            pendingQuestionHeader: pendingQuestionHeader,
            lastFailure: lastFailure,
            lastMessageAt: lastMessageAt,
            model: model,
            updatedAt: updatedAt
        )
    }

    private func harnessItems(_ inputs: [HarnessBoardInput]) -> [HarnessBoardItem] {
        HarnessBoardBuilder.items(openCode: [], local: [], harness: inputs)
    }

    func testHarnessPresenceQuestionWorkingFailedIdleAndPrecedence() {
        let questionID = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
        let workingID = UUID(uuidString: "00000000-0000-0000-0000-000000000102")!
        let failedID = UUID(uuidString: "00000000-0000-0000-0000-000000000103")!
        let idleID = UUID(uuidString: "00000000-0000-0000-0000-000000000104")!

        XCTAssertEqual(
            harnessItems([harness(
                isWorking: true,
                isFailed: true,
                hasPendingQuestion: true,
                pendingQuestionHeader: "Rama",
                updatedAt: t0
            )]).first?.presence,
            .needsYou,
            "La pregunta pendiente gana a trabajar, fallar y esperar"
        )
        XCTAssertEqual(
            harnessItems([harness(
                hasPendingQuestion: true,
                pendingQuestionHeader: "  Rama  ",
                updatedAt: t0
            )]).first?.detail,
            "Rama"
        )
        XCTAssertEqual(
            harnessItems([harness(isWorking: true, isFailed: true, updatedAt: t0)]).first?.presence,
            .working
        )
        XCTAssertEqual(
            harnessItems([harness(isFailed: true, updatedAt: t0)]).first?.presence,
            .failed,
            "La conexión ausente o el fallo del turno cuenta como fallido"
        )
        XCTAssertEqual(harnessItems([harness(updatedAt: t0)]).first?.presence, .idle)

        withLanguage(.english) {
            XCTAssertEqual(
                harnessItems([harness(hasPendingQuestion: true, pendingQuestionHeader: "   ")])
                    .first?.detail,
                "Question waiting"
            )
        }
        withLanguage(.spanish) {
            XCTAssertEqual(
                harnessItems([harness(hasPendingQuestion: true, pendingQuestionHeader: nil)])
                    .first?.detail,
                "Pregunta pendiente"
            )
        }

        let items = HarnessBoardBuilder.items(
            openCode: [openCode(sessionID: "open-working", title: "Open working", isRunning: true, updatedAt: t0)],
            local: [local(title: "Local failed", isFailed: true, updatedAt: t0)],
            harness: [
                harness(conversationID: idleID, title: "H idle", updatedAt: t0),
                harness(conversationID: failedID, title: "H failed", isFailed: true, updatedAt: t0),
                harness(conversationID: workingID, title: "H working", isWorking: true, updatedAt: t0),
                harness(
                    conversationID: questionID,
                    title: "H question",
                    isWorking: true,
                    isFailed: true,
                    hasPendingQuestion: true,
                    pendingQuestionHeader: "Rama",
                    updatedAt: t0
                )
            ]
        )
        XCTAssertEqual(
            items.map(\.presence),
            [.needsYou, .working, .working, .failed, .failed, .idle]
        )
        XCTAssertEqual(items.first?.id, "harness:\(questionID.uuidString)")
        XCTAssertEqual(items.first?.detail, "Rama")
    }

    func testHarnessLabelsTitlesSubtitlesDetailSortingAndGrouping() {
        let connectionID = UUID(uuidString: "00000000-0000-0000-0000-000000000201")!
        let claudeID = UUID(uuidString: "00000000-0000-0000-0000-000000000301")!
        let codexID = UUID(uuidString: "00000000-0000-0000-0000-000000000302")!
        let antigravityID = UUID(uuidString: "00000000-0000-0000-0000-000000000303")!

        let claude = harnessItems([harness(
            conversationID: claudeID,
            connectionID: connectionID,
            connectionName: "Mac",
            kind: .claudeCode,
            title: "  Chat con espacios  ",
            model: "  sonnet  ",
            updatedAt: t0
        )]).first
        XCTAssertEqual(claude?.id, "harness:\(claudeID.uuidString)")
        XCTAssertEqual(claude?.kind, .claudeCode)
        XCTAssertEqual(claude?.harnessLabel, "Claude Code · Mac")
        XCTAssertEqual(claude?.title, "  Chat con espacios  ")
        XCTAssertEqual(claude?.subtitle, "sonnet")
        XCTAssertEqual(claude?.unread, 0)
        XCTAssertNil(claude?.rate)
        XCTAssertEqual(claude?.updatedAt, t0)
        XCTAssertEqual(
            claude?.target,
            .harness(conversationID: claudeID, connectionID: connectionID)
        )

        XCTAssertEqual(
            harnessItems([harness(conversationID: codexID, connectionName: "Box", kind: .codex)]).first?.harnessLabel,
            "Codex · Box"
        )
        XCTAssertEqual(
            harnessItems([harness(conversationID: antigravityID, connectionName: "Studio", kind: .antigravity)]).first?.harnessLabel,
            "Antigravity · Studio"
        )
        XCTAssertNil(harnessItems([harness(model: "   ")]).first?.subtitle)
        XCTAssertNil(harnessItems([harness(model: nil)]).first?.subtitle)

        withLanguage(.english) {
            XCTAssertEqual(harnessItems([harness(title: "   ")]).first?.title, "Conversation")
        }
        withLanguage(.spanish) {
            XCTAssertEqual(harnessItems([harness(title: "")]).first?.title, "Conversación")
        }

        XCTAssertEqual(
            harnessItems([harness(lastFailure: "  boom\n\n  bad  ", updatedAt: t0)]).first?.detail,
            "boom bad"
        )
        let longFailure = String(repeating: "a", count: 250)
        XCTAssertEqual(
            harnessItems([harness(lastFailure: longFailure, updatedAt: t0)]).first?.detail,
            String(repeating: "a", count: 200)
        )
        XCTAssertNil(harnessItems([harness(lastFailure: "  \n ", updatedAt: t0)]).first?.detail)
        XCTAssertNil(harnessItems([harness(updatedAt: t0)]).first?.detail)

        let olderID = UUID(uuidString: "00000000-0000-0000-0000-000000000401")!
        let newerID = UUID(uuidString: "00000000-0000-0000-0000-000000000402")!
        let unreadDateID = UUID(uuidString: "00000000-0000-0000-0000-000000000403")!
        let dated = harnessItems([
            harness(conversationID: unreadDateID, title: "A", updatedAt: nil),
            harness(conversationID: olderID, title: "B", updatedAt: t0),
            harness(
                conversationID: newerID,
                title: "C",
                lastMessageAt: t0.addingTimeInterval(10),
                updatedAt: t0
            )
        ])
        XCTAssertEqual(dated.map(\.id), [
            "harness:\(newerID.uuidString)",
            "harness:\(olderID.uuidString)",
            "harness:\(unreadDateID.uuidString)"
        ])
        XCTAssertEqual(dated.first?.updatedAt, t0.addingTimeInterval(10))
        XCTAssertNil(dated.last?.updatedAt)

        let alphaID = UUID(uuidString: "00000000-0000-0000-0000-000000000501")!
        let betaID = UUID(uuidString: "00000000-0000-0000-0000-000000000502")!
        let titles = harnessItems([
            harness(conversationID: betaID, title: "Beta", updatedAt: t0),
            harness(conversationID: alphaID, title: "Alpha", updatedAt: t0)
        ])
        XCTAssertEqual(titles.map(\.title), ["Alpha", "Beta"])

        let idOne = UUID(uuidString: "00000000-0000-0000-0000-000000000601")!
        let idTwo = UUID(uuidString: "00000000-0000-0000-0000-000000000602")!
        let ids = harnessItems([
            harness(conversationID: idTwo, title: "Same", updatedAt: t0),
            harness(conversationID: idOne, title: "Same", updatedAt: t0)
        ])
        XCTAssertEqual(ids.map(\.id), [
            "harness:\(idOne.uuidString)",
            "harness:\(idTwo.uuidString)"
        ])

        let sections = HarnessBoardBuilder.grouped(
            harnessItems([
                harness(title: "Idle", updatedAt: t0),
                harness(title: "Failed", isFailed: true, updatedAt: t0),
                harness(title: "Working", isWorking: true, updatedAt: t0),
                harness(hasPendingQuestion: true, pendingQuestionHeader: "Rama", updatedAt: t0)
            ])
        )
        XCTAssertEqual(sections.map(\.presence), [.needsYou, .working, .failed, .idle])
        XCTAssertEqual(sections.first?.items.first?.detail, "Rama")
    }

    func testHarnessTargetCodableAndDefaultHarnessParameter() throws {
        let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000701")!
        let connectionID = UUID(uuidString: "00000000-0000-0000-0000-000000000702")!
        let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000703")!
        let targets: [HarnessTarget] = [
            .openCode(sessionID: "ses_1"),
            .localChat(conversationID: conversationID, endpointID: endpointID),
            .harness(conversationID: conversationID, connectionID: connectionID)
        ]
        for target in targets {
            let data = try JSONEncoder().encode(target)
            XCTAssertEqual(try JSONDecoder().decode(HarnessTarget.self, from: data), target)
        }

        let harnessItem = harnessItems([harness(
            conversationID: conversationID,
            connectionID: connectionID,
            connectionName: "Mac",
            kind: .codex,
            title: "Revisa",
            model: "gpt-5.2-codex",
            updatedAt: t0
        )]).first
        XCTAssertEqual(harnessItem?.id, "harness:\(conversationID.uuidString)")
        XCTAssertEqual(harnessItem?.kind, .codex)
        XCTAssertEqual(harnessItem?.target, .harness(conversationID: conversationID, connectionID: connectionID))
        XCTAssertEqual(harnessItem?.unread, 0)
        XCTAssertNil(harnessItem?.rate)

        let open = openCode(sessionID: "ses_default", title: "Open", updatedAt: t0)
        let localInput = local(title: "Local", updatedAt: t0)
        XCTAssertEqual(
            HarnessBoardBuilder.items(openCode: [open], local: [localInput]),
            HarnessBoardBuilder.items(openCode: [open], local: [localInput], harness: [])
        )
    }

    func testBoardItemsMarkStoredConversationsAsRemovableAndDeletionCopy() {
        let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000801")!
        let items = HarnessBoardBuilder.items(
            openCode: [openCode(sessionID: "ses_1", updatedAt: t0)],
            local: [local(conversationID: conversationID, updatedAt: t0)],
            harness: [harness(conversationID: conversationID, updatedAt: t0)]
        )
        XCTAssertEqual(items.first { $0.kind == .openCode }?.isRemovable, false)
        XCTAssertEqual(items.first { $0.kind == .localModel }?.isRemovable, true)
        XCTAssertEqual(items.first { $0.kind == .claudeCode }?.isRemovable, true)
        XCTAssertEqual(harnessItems([harness(kind: .codex)]).first?.isRemovable, true)
        XCTAssertEqual(harnessItems([harness(kind: .antigravity)]).first?.isRemovable, true)

        withLanguage(.english) {
            XCTAssertEqual(HarnessBoardCopy.selectLabel, "Select")
            XCTAssertEqual(HarnessBoardCopy.doneLabel, "Done")
            XCTAssertEqual(HarnessBoardCopy.selectAllLabel, "All")
            XCTAssertEqual(HarnessBoardCopy.selectNoneLabel, "None")
            XCTAssertEqual(HarnessBoardCopy.deleteLabel, "Delete")
            XCTAssertEqual(HarnessBoardCopy.deleteCountLabel(3), "Delete (3)")
            XCTAssertEqual(HarnessBoardCopy.selectionCountLabel(1), "1 conversation")
            XCTAssertEqual(HarnessBoardCopy.selectionCountLabel(2), "2 conversations")
            XCTAssertEqual(HarnessBoardCopy.deleteConfirmTitle, "Delete the conversation?")
            XCTAssertEqual(
                HarnessBoardCopy.deleteSelectionConfirmTitle(2),
                "Delete 2 conversations?"
            )
            XCTAssertEqual(
                HarnessBoardCopy.deleteConfirmMessage,
                "It is removed from this device with its history. It cannot be undone."
            )
            XCTAssertEqual(
                HarnessBoardCopy.deleteSelectionMessage,
                "They are removed from this device with their history. It cannot be undone."
            )
            XCTAssertEqual(HarnessBoardCopy.deleteRowLabel, "Delete conversation")
        }

        withLanguage(.spanish) {
            XCTAssertEqual(HarnessBoardCopy.selectLabel, "Seleccionar")
            XCTAssertEqual(HarnessBoardCopy.doneLabel, "Hecho")
            XCTAssertEqual(HarnessBoardCopy.selectAllLabel, "Todas")
            XCTAssertEqual(HarnessBoardCopy.selectNoneLabel, "Ninguna")
            XCTAssertEqual(HarnessBoardCopy.deleteLabel, "Borrar")
            XCTAssertEqual(HarnessBoardCopy.deleteCountLabel(3), "Borrar (3)")
            XCTAssertEqual(HarnessBoardCopy.selectionCountLabel(1), "1 conversación")
            XCTAssertEqual(HarnessBoardCopy.selectionCountLabel(2), "2 conversaciones")
            XCTAssertEqual(HarnessBoardCopy.deleteConfirmTitle, "¿Borrar la conversación?")
            XCTAssertEqual(
                HarnessBoardCopy.deleteSelectionConfirmTitle(2),
                "¿Borrar 2 conversaciones?"
            )
            XCTAssertEqual(
                HarnessBoardCopy.deleteConfirmMessage,
                "Se borra del dispositivo con su historial. No se puede deshacer."
            )
            XCTAssertEqual(
                HarnessBoardCopy.deleteSelectionMessage,
                "Se borran del dispositivo con su historial. No se puede deshacer."
            )
            XCTAssertEqual(HarnessBoardCopy.deleteRowLabel, "Borrar conversación")
        }
    }

}
