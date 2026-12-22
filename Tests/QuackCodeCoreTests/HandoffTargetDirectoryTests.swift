import XCTest
@testable import QuackCodeCore

final class HandoffTargetDirectoryTests: XCTestCase {
    private let activeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let otherID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
    private let sourceConvID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!
    private let otherConvID = UUID(uuidString: "00000000-0000-0000-0000-000000000012")!
    private let start = Date(timeIntervalSince1970: 0)

    private func endpoint(kind: LocalRuntimeKind = .ollama, name: String = "Box") -> LocalEndpoint {
        LocalEndpoint(id: endpointID, name: name, kind: kind, baseURL: "http://127.0.0.1:11434")
    }

    private func chatModel() -> LocalModel {
        LocalModel(
            id: "qwen",
            displayName: "Qwen",
            contextLength: 32768,
            parameterSize: "7B",
            quantization: "Q4_K_M",
            capabilities: [.completion, .tools]
        )
    }

    private func embeddingModel() -> LocalModel {
        LocalModel(id: "embed", displayName: "Embed", capabilities: [.embedding])
    }

    private func conversation(
        id: UUID,
        endpointID: UUID? = nil,
        title: String,
        modelID: String = "qwen",
        modelDisplayName: String? = "Qwen"
    ) -> LocalConversation {
        LocalConversation(
            id: id,
            title: title,
            endpointID: endpointID ?? self.endpointID,
            modelID: modelID,
            modelDisplayName: modelDisplayName,
            messages: [],
            createdAt: start,
            updatedAt: start
        )
    }

    private func inputs(source: HandoffSource, kind: LocalRuntimeKind = .ollama) -> HandoffTargetInputs {
        HandoffTargetInputs(
            servers: [
                HandoffServerSummary(
                    id: activeID,
                    name: "Mac",
                    isActive: true,
                    sessions: [
                        HandoffSessionSummary(id: "s1", title: "Uno"),
                        HandoffSessionSummary(id: "s2", title: "   ")
                    ]
                ),
                HandoffServerSummary(id: otherID, name: "Linux", isActive: false, sessions: [])
            ],
            locals: [
                HandoffLocalInput(
                    endpoint: endpoint(kind: kind),
                    models: [chatModel(), embeddingModel()],
                    conversations: [
                        conversation(id: sourceConvID, title: "Origen local"),
                        conversation(id: otherConvID, title: "Otro", modelID: "m2", modelDisplayName: nil)
                    ]
                )
            ],
            source: source
        )
    }

    func testActiveOtherAndLocalOrderingTargetsLabelsAndFilters() {
        withLanguage(.spanish) {
            let source = HandoffSource(
                kind: .openCode,
                label: "OpenCode · Mac",
                title: "Uno",
                serverID: activeID,
                sessionID: "s1",
                hop: 0
            )
            let options = HandoffTargetDirectory.options(inputs(source: source))
            XCTAssertEqual(
                options.map(\.id),
                [
                    "opencode-session:\(activeID.uuidString):s1",
                    "opencode-session:\(activeID.uuidString):s2",
                    "opencode-new:\(activeID.uuidString)",
                    "opencode-new:\(otherID.uuidString)",
                    "local-model:\(endpointID.uuidString):qwen",
                    "local-conversation:\(endpointID.uuidString):\(sourceConvID.uuidString)",
                    "local-conversation:\(endpointID.uuidString):\(otherConvID.uuidString)"
                ]
            )
            XCTAssertEqual(options.first?.groupTitle, "OpenCode · Mac")
            XCTAssertEqual(options[1].groupTitle, "OpenCode · Mac")
            XCTAssertEqual(options[2].groupTitle, "OpenCode · Mac")
            XCTAssertEqual(options[3].groupTitle, "OpenCode · Linux")
            XCTAssertEqual(options.first?.title, "Uno")
            XCTAssertEqual(options[0].subtitle, "Mac")
            XCTAssertEqual(options[0].symbolName, "bubble.left.and.text.bubble.right")
            XCTAssertEqual(options[0].target, .openCodeSession(serverID: activeID, sessionID: "s1", label: "Mac · Uno"))
            XCTAssertFalse(options[0].isEnabled)
            XCTAssertEqual(options[0].disabledNote, L("origen", "source"))

            XCTAssertEqual(options[1].title, "Sesión sin título")
            XCTAssertTrue(options[1].isEnabled)
            XCTAssertNil(options[1].disabledNote)
            XCTAssertEqual(options[1].target, .openCodeSession(
                serverID: activeID,
                sessionID: "s2",
                label: "Mac · Sesión sin título"
            ))

            XCTAssertEqual(options[2].title, "Nueva sesión")
            XCTAssertNil(options[2].subtitle)
            XCTAssertEqual(options[2].target, .openCodeNewSession(serverID: activeID, label: "Mac · Nueva sesión"))
            XCTAssertEqual(options[2].symbolName, "plus")
            XCTAssertTrue(options[2].isEnabled)

            XCTAssertEqual(options[3].title, "Nueva sesión en Linux")
            XCTAssertEqual(options[3].target, .openCodeNewSession(serverID: otherID, label: "Linux · Nueva sesión"))
            XCTAssertEqual(options[3].symbolName, "plus")

            XCTAssertEqual(options[4].title, "Nueva conversación con Qwen")
            XCTAssertEqual(options[4].subtitle, "Q4_K_M · 7B · 32k")
            XCTAssertEqual(options[4].symbolName, "cpu")
            XCTAssertEqual(options[4].target, .localNewConversation(
                endpointID: endpointID,
                modelID: "qwen",
                label: "Box · Qwen"
            ))
            XCTAssertTrue(options[4].isEnabled)

            XCTAssertEqual(options[5].title, "Origen local")
            XCTAssertEqual(options[5].subtitle, "Box · Qwen")
            XCTAssertTrue(options[5].isEnabled, "Un origen OpenCode no desactiva conversaciones locales")
            XCTAssertEqual(options[5].target, .localConversation(
                endpointID: endpointID,
                conversationID: sourceConvID,
                label: "Box · Qwen"
            ))

            XCTAssertEqual(options[6].title, "Otro")
            XCTAssertEqual(options[6].subtitle, "Box · m2")
            XCTAssertEqual(options[6].target, .localConversation(
                endpointID: endpointID,
                conversationID: otherConvID,
                label: "Box · m2"
            ))

            XCTAssertFalse(options.contains { $0.id.contains(":embed") }, "Embedding-only no se ofrece")
            XCTAssertEqual(HandoffTargetDirectory.options(inputs(source: source)), options)

            let labels: [(HandoffTarget, String)] = [
                (.openCodeSession(serverID: activeID, sessionID: "s1", label: "L1"), "L1"),
                (.openCodeNewSession(serverID: activeID, label: "L2"), "L2"),
                (.localConversation(endpointID: endpointID, conversationID: sourceConvID, label: "L3"), "L3"),
                (.localNewConversation(endpointID: endpointID, modelID: "qwen", label: "L4"), "L4")
            ]
            for (target, label) in labels {
                XCTAssertEqual(target.label, label)
            }
        }
    }

    func testLocalSourceDisablesOnlySourceConversation() {
        let source = HandoffSource(
            kind: .localModel,
            label: "Local · Ollama · Box",
            title: "Origen local",
            endpointID: endpointID,
            conversationID: sourceConvID,
            hop: 0
        )
        let options = HandoffTargetDirectory.options(inputs(source: source))
        let session = options.first { $0.id == "opencode-session:\(activeID.uuidString):s1" }
        XCTAssertEqual(session?.isEnabled, true)

        let sourceConversation = options.first {
            $0.id == "local-conversation:\(endpointID.uuidString):\(sourceConvID.uuidString)"
        }
        XCTAssertEqual(sourceConversation?.isEnabled, false)
        XCTAssertEqual(sourceConversation?.disabledNote, L("origen", "source"))

        let otherConversation = options.first {
            $0.id == "local-conversation:\(endpointID.uuidString):\(otherConvID.uuidString)"
        }
        XCTAssertEqual(otherConversation?.isEnabled, true)
        XCTAssertNil(otherConversation?.disabledNote)

        let newModel = options.first { $0.id == "local-model:\(endpointID.uuidString):qwen" }
        XCTAssertEqual(newModel?.isEnabled, true)
    }

    func testEmptyInputsReturnNoOptions() {
        let source = HandoffSource(kind: .openCode, label: "OpenCode · Mac", title: "Sin destinos")
        let inputs = HandoffTargetInputs(servers: [], locals: [], source: source)
        XCTAssertEqual(HandoffTargetDirectory.options(inputs), [])
    }

    func testLocalizedTitlesAndSourceNote() {
        let source = HandoffSource(
            kind: .localModel,
            label: "Local · OpenAI-compatible · Box",
            title: "Origen local",
            endpointID: endpointID,
            conversationID: sourceConvID,
            hop: 0
        )
        withLanguage(.english) {
            let options = HandoffTargetDirectory.options(inputs(source: source, kind: .openAICompatible))
            XCTAssertEqual(options.first { $0.id == "opencode-new:\(activeID.uuidString)" }?.title, "New session")
            XCTAssertEqual(options.first { $0.id == "opencode-new:\(otherID.uuidString)" }?.title, "New session on Linux")
            XCTAssertEqual(options.first { $0.id == "opencode-session:\(activeID.uuidString):s2" }?.title, "Untitled session")
            XCTAssertEqual(options.first { $0.id == "local-model:\(endpointID.uuidString):qwen" }?.title, "New conversation with Qwen")
            XCTAssertEqual(options.first?.groupTitle, "OpenCode · Mac")
            XCTAssertEqual(options.first { $0.id.hasPrefix("local-model:") }?.groupTitle, "Local · OpenAI-compatible · Box")
            XCTAssertEqual(options.first { $0.id == "local-conversation:\(endpointID.uuidString):\(otherConvID.uuidString)" }?.disabledNote, nil)
            XCTAssertEqual(options.first { $0.id == "local-conversation:\(endpointID.uuidString):\(sourceConvID.uuidString)" }?.disabledNote, "source")
        }
        withLanguage(.spanish) {
            let options = HandoffTargetDirectory.options(inputs(source: source, kind: .openAICompatible))
            XCTAssertEqual(options.first { $0.id == "opencode-new:\(activeID.uuidString)" }?.title, "Nueva sesión")
            XCTAssertEqual(options.first { $0.id == "opencode-new:\(otherID.uuidString)" }?.title, "Nueva sesión en Linux")
            XCTAssertEqual(options.first { $0.id == "opencode-session:\(activeID.uuidString):s2" }?.title, "Sesión sin título")
            XCTAssertEqual(options.first { $0.id == "local-model:\(endpointID.uuidString):qwen" }?.title, "Nueva conversación con Qwen")
            XCTAssertEqual(options.first { $0.id.hasPrefix("local-model:") }?.groupTitle, "Local · Compatible con OpenAI · Box")
            XCTAssertEqual(options.first { $0.id == "local-conversation:\(endpointID.uuidString):\(sourceConvID.uuidString)" }?.disabledNote, "origen")
        }
    }
}
