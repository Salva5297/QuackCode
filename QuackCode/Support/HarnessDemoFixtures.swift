import Foundation

enum HarnessDemoFixtures {
    static let version = "demo"
    static let host = "demo"
    static let username = "demo"
    static let directory = "/demo"
    static let claudeSessionID = "44444444-4444-4444-8444-444444444444"
    static let claudeModel = "claude-sonnet-4-5"
    static let claudeSessionPath = "/demo/.claude/projects/-demo/44444444-4444-4444-8444-444444444444.jsonl"
    static let codexSessionID = "33333333-3333-4333-8333-333333333333"
    static let codexModel = "gpt-5.2-codex"
    static let codexSessionPath = "/demo/.codex/sessions/2026/12/22/rollout-2026-12-22T10-00-00-33333333-3333-4333-8333-333333333333.jsonl"
    static let antigravityConversationID = "55555555-5555-4555-8555-555555555555"
    static let antigravityTextFallback = "Respuesta de ejemplo de Antigravity.\n"
    static let openCodeSessionID = "66666666-6666-4666-8666-666666666666"
    static let openCodeTextFallback = "Respuesta de ejemplo de OpenCode.\n"
    static let codexAppServerThreadID = "thr_1"
    static let codexAppServerTurnID = "turn_1"

    fileprivate static func jsonLine(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func connection(
        kind: HarnessKind,
        posture: HarnessPosture = .readOnly,
        id: UUID = UUID()
    ) -> HarnessConnection? {
        guard kind.isCLIKind else { return nil }
        return HarnessConnection(
            id: id,
            name: "Demo \(kind.displayName)",
            kind: kind,
            host: host,
            port: 22,
            username: username,
            directory: directory,
            command: kind.defaultCommand ?? "demo",
            model: nil,
            posture: posture,
            isDemo: true,
            lastChecked: nil,
            lastVersion: nil
        )
    }

    static func checkResult(kind: HarnessKind) -> HarnessCheckResult {
        guard kind.isCLIKind else {
            return HarnessCheckResult(
                kind: kind,
                executablePath: nil,
                version: nil,
                directoryExists: false,
                configFound: false,
                failure: .commandNotFound
            )
        }
        return HarnessCheckResult(
            kind: kind,
            executablePath: "/demo/\(kind.defaultCommand ?? "demo")",
            version: version,
            directoryExists: true,
            configFound: false,
            failure: nil
        )
    }

    static let claudeTranscriptJSONL: String = {
        let lines = [
            "{\"type\":\"summary\",\"summary\":\"Revisa el login\",\"leafUuid\":\"a2\"}",
            "{\"type\":\"user\",\"uuid\":\"u1\",\"parentUuid\":null,\"sessionId\":\"\(claudeSessionID)\",\"cwd\":\"/demo\",\"timestamp\":\"2026-12-22T10:00:00.000Z\",\"message\":{\"role\":\"user\",\"content\":\"Revisa el login\"}}",
            "{\"type\":\"assistant\",\"uuid\":\"a1\",\"parentUuid\":\"u1\",\"sessionId\":\"\(claudeSessionID)\",\"cwd\":\"/demo\",\"timestamp\":\"2026-12-22T10:00:02.000Z\",\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"text\",\"text\":\"Voy a revisar.\"},{\"type\":\"tool_use\",\"id\":\"toolu_1\",\"name\":\"Read\",\"input\":{\"file_path\":\"src/login.ts\"}}],\"usage\":{\"input_tokens\":1200,\"output_tokens\":80}}}",
            "{\"type\":\"user\",\"uuid\":\"u2\",\"parentUuid\":\"a1\",\"sessionId\":\"\(claudeSessionID)\",\"cwd\":\"/demo\",\"timestamp\":\"2026-12-22T10:00:03.000Z\",\"message\":{\"role\":\"user\",\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"toolu_1\",\"content\":\"ok\"}]}}",
            "{\"type\":\"assistant\",\"uuid\":\"a2\",\"parentUuid\":\"u2\",\"sessionId\":\"\(claudeSessionID)\",\"cwd\":\"/demo\",\"timestamp\":\"2026-12-22T10:00:05.000Z\",\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"text\",\"text\":\"Listo: el login usa tokens de sesión.\"}]}}",
            "{\"type\":\"user\",\"uuid\":\"s1\",\"isSidechain\":true,\"sessionId\":\"\(claudeSessionID)\",\"timestamp\":\"2026-12-22T10:00:04.000Z\",\"message\":{\"role\":\"user\",\"content\":\"side task\"}}"
        ]
        return lines.joined(separator: "\n")
    }()

    static func claudeConfigOutput(nonce: String) -> String {
        let settings = "{\"model\":\"claude-sonnet-4-5\",\"hooks\":{\"PreToolUse\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"echo demo\"}]}],\"Stop\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"echo done\"}]}]}}"
        let mcp = "{\"mcpServers\":{\"demo-tools\":{\"command\":\"npx\",\"args\":[\"-y\",\"demo-mcp\"],\"env\":{\"TOKEN\":\"SECRET\"}}}}"
        let agent = "---\nname: reviewer\ndescription: Reviews pull requests\ntools: Read, Grep\nmodel: sonnet\n---\nYou review code.\n"
        let instructions = "# Demo\n\nClaude Code demo instructions.\n"

        func record(_ scope: String, _ label: String, _ content: String) -> String {
            let bytes = content.utf8.count
            return "CONFIG_FILE \(scope) \(bytes) \(label)\n\(content)\nCONFIG_END \(nonce) \(scope) \(label)"
        }

        return [
            record("project", ".claude/settings.json", settings),
            record("project", ".mcp.json", mcp),
            record("project", ".claude/agents/reviewer.md", agent),
            record("project", "CLAUDE.md", instructions)
        ].joined(separator: "\n")
    }

    static func claudeSessionsOutput(nonce: String) -> String {
        let lines = [
            "SESSION_PATH \(claudeSessionPath)",
            "SESSION_BEGIN \(nonce) \(claudeSessionPath)",
            claudeTranscriptJSONL,
            "SESSION_END \(nonce) \(claudeSessionPath)"
        ]
        return lines.joined(separator: "\n")
    }

    static func claudeRunLines() -> [String] {
        let initLine = "{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"\(claudeSessionID)\",\"model\":\"\(claudeModel)\"}"
        let deltaOne = "{\"type\":\"stream_event\",\"session_id\":\"\(claudeSessionID)\",\"event\":{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Voy \"}}}"
        let deltaTwo = "{\"type\":\"stream_event\",\"session_id\":\"\(claudeSessionID)\",\"event\":{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"a revisar.\"}}}"
        let assistant = "{\"type\":\"assistant\",\"session_id\":\"\(claudeSessionID)\",\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"text\",\"text\":\"Voy a revisar.\"}]}}"
        let result = "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"Voy a revisar.\",\"session_id\":\"\(claudeSessionID)\",\"usage\":{\"input_tokens\":1200,\"output_tokens\":80}}"
        return [initLine, deltaOne, deltaTwo, assistant, result]
    }

    static let codexTranscriptJSONL: String = {
        let assistantBlocks: [[String: Any]] = [["type": "output_text", "text": "Voy a mirar el README."]]
        let finalBlocks: [[String: Any]] = [["type": "output_text", "text": "El repo tiene Sources y README."]]
        let arguments = jsonLine(["command": ["bash", "-lc", "ls"]])
        let lines: [String] = [
            jsonLine([
                "timestamp": "2026-12-22T10:00:00.000Z",
                "type": "session_meta",
                "payload": [
                    "id": codexSessionID,
                    "timestamp": "2026-12-22T10:00:00.000Z",
                    "cwd": "/demo",
                    "title": "Resume el repo"
                ]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:01.000Z",
                "type": "event_msg",
                "payload": ["type": "user_message", "message": "Resume el repo"]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:02.000Z",
                "type": "response_item",
                "payload": ["type": "message", "role": "assistant", "content": assistantBlocks]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:03.000Z",
                "type": "response_item",
                "payload": ["type": "function_call", "name": "shell", "arguments": arguments]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:04.000Z",
                "type": "response_item",
                "payload": ["type": "function_call_output", "call_id": "call_1", "output": "README.md"]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:05.000Z",
                "type": "response_item",
                "payload": ["type": "message", "role": "assistant", "content": finalBlocks]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:05.500Z",
                "type": "event_msg",
                "payload": ["type": "token_count", "info": ["input_tokens": 1000]]
            ])
        ]
        return lines.joined(separator: "\n")
    }()

    static func codexConfigOutput(nonce: String) -> String {
        let config = """
        model = "\(codexModel)"
        model_provider = "openai"
        approval_policy = "on-request"
        sandbox_mode = "read-only"

        [mcp_servers.docs]
        url = "https://mcp.example.com/mcp"
        bearer_token_env_var = "SECRET_ENV"

        [mcp_servers.local]
        command = "npx"
        args = ["-y", "some-mcp"]

        [mcp_servers.local.env]
        TOKEN = "SECRET"
        """
        let instructions = "# Demo\n\nCodex demo instructions.\n"

        func record(_ scope: String, _ label: String, _ content: String) -> String {
            let bytes = content.utf8.count
            return "CONFIG_FILE \(scope) \(bytes) \(label)\n\(content)\nCONFIG_END \(nonce) \(scope) \(label)"
        }

        return [
            record("user", "~/.codex/config.toml", config),
            record("project", "AGENTS.md", instructions)
        ].joined(separator: "\n")
    }

    static func codexSessionsOutput(nonce: String) -> String {
        let lines = [
            "SESSION_PATH \(codexSessionPath)",
            "SESSION_BEGIN \(nonce) \(codexSessionPath)",
            codexTranscriptJSONL,
            "SESSION_END \(nonce) \(codexSessionPath)"
        ]
        return lines.joined(separator: "\n")
    }

    static func codexRunLines() -> [String] {
        let thread = jsonLine(["type": "thread.started", "thread_id": codexSessionID])
        let turnStarted = jsonLine(["type": "turn.started"])
        let started = jsonLine([
            "type": "item.started",
            "item": ["id": "item_1", "type": "command_execution", "command": "bash -lc ls", "status": "in_progress"]
        ])
        let completed = jsonLine([
            "type": "item.completed",
            "item": [
                "id": "item_1",
                "type": "command_execution",
                "command": "bash -lc ls",
                "status": "completed",
                "exit_code": 0
            ]
        ])
        let agent = jsonLine([
            "type": "item.completed",
            "item": ["id": "item_2", "type": "agent_message", "text": "El repo tiene un README."]
        ])
        let usage: [String: Any] = [
            "input_tokens": 24763,
            "cached_input_tokens": 24448,
            "output_tokens": 122,
            "reasoning_output_tokens": 0
        ]
        let turnCompleted = jsonLine(["type": "turn.completed", "usage": usage])
        return [thread, turnStarted, started, completed, agent, turnCompleted]
    }

    static func openCodeConfigOutput(nonce: String) -> String {
        let config = jsonLine([
            "model": "anthropic/claude-sonnet-4-5",
            "mcp": [
                "docs": [
                    "type": "remote",
                    "url": "https://mcp.example.com/mcp",
                    "headers": ["Authorization": "Bearer SECRET"]
                ],
                "local": [
                    "type": "local",
                    "command": ["npx", "-y", "some-mcp"],
                    "environment": ["TOKEN": "SECRET"]
                ]
            ]
        ])
        let skill = "---\nname: reviewer\ndescription: Reviews pull requests\n---\nYou review code.\n"

        func record(_ scope: String, _ label: String, _ content: String) -> String {
            let bytes = content.utf8.count
            return "CONFIG_FILE \(scope) \(bytes) \(label)\n\(content)\nCONFIG_END \(nonce) \(scope) \(label)"
        }

        return [
            "CONFIG_PRESENT project AGENTS.md",
            record("project", "opencode.json", config),
            record("project", ".agents/skills/reviewer/SKILL.md", skill)
        ].joined(separator: "\n")
    }

    static func openCodeRunLines() -> [String] {
        let stepStart = jsonLine([
            "type": "step_start",
            "sessionID": openCodeSessionID,
            "part": ["type": "step-start"]
        ])
        let textOne = jsonLine([
            "type": "text",
            "sessionID": openCodeSessionID,
            "part": ["type": "text", "text": "Voy "]
        ])
        let textTwo = jsonLine([
            "type": "text",
            "sessionID": openCodeSessionID,
            "part": ["type": "text", "text": "a revisar."]
        ])
        let tool = jsonLine([
            "type": "tool_use",
            "sessionID": openCodeSessionID,
            "part": [
                "type": "tool",
                "callID": "call_1",
                "tool": "bash",
                "state": [
                    "status": "completed",
                    "input": ["command": "bash -lc ls"]
                ]
            ]
        ])
        let finish = jsonLine([
            "type": "step_finish",
            "sessionID": openCodeSessionID,
            "part": [
                "type": "step-finish",
                "reason": "stop",
                "tokens": [
                    "input": 100,
                    "output": 8,
                    "reasoning": 0,
                    "cache": ["read": 0]
                ]
            ]
        ])
        return [stepStart, textOne, textTwo, tool, finish]
    }

    static func antigravityConfigOutput(nonce: String) -> String {
        let hooks = #"{"linter":{"PreToolUse":[{"matcher":"run_command","hooks":[{"type":"command","command":"./scripts/check.sh"}]}],"PostToolUse":[{"matcher":"run_command","hooks":[{"type":"command","command":"./scripts/lint.sh"}]}]}}"#
        let mcp = #"{"mcpServers":{"docs":{"serverUrl":"https://mcp.example.com/mcp","headers":{"Authorization":"Bearer SECRET"}}}}"#
        let skill = "---\nname: Reviewer\ndescription: Reviews code\n---\nBody\n"

        func record(_ scope: String, _ label: String, _ content: String) -> String {
            let bytes = content.utf8.count
            return "CONFIG_FILE \(scope) \(bytes) \(label)\n\(content)\nCONFIG_END \(nonce) \(scope) \(label)"
        }

        let records = [
            "CONFIG_PRESENT project AGENTS.md",
            record("project", ".agents/hooks.json", hooks),
            record("project", "mcp_config.json", mcp),
            record("project", ".agents/skills/reviewer/SKILL.md", skill)
        ]
        return records.joined(separator: "\n")
    }

    static func antigravityRunLines() -> [String] {
        let usage: [String: Any] = [
            "input_tokens": 100,
            "output_tokens": 8,
            "thinking_tokens": 0,
            "cache_read_tokens": 0,
            "total_tokens": 108
        ]
        let initLine = jsonLine([
            "event": "init",
            "conversation_id": antigravityConversationID,
            "init": [
                "cwd": "/demo",
                "tools": ["ask_permission", "run_command", "write_to_file"],
                "permission_mode": "request-review"
            ]
        ])
        let userStep = jsonLine([
            "event": "step_update",
            "step_update": [
                "conversation_id": antigravityConversationID,
                "step_index": 0,
                "state": "DONE",
                "step_type": "user_input"
            ]
        ])
        let active = jsonLine([
            "event": "step_update",
            "step_update": [
                "conversation_id": antigravityConversationID,
                "step_index": 2,
                "state": "ACTIVE",
                "step_type": "agent_response",
                "text_delta": "El repo"
            ]
        ])
        let done = jsonLine([
            "event": "step_update",
            "step_update": [
                "conversation_id": antigravityConversationID,
                "step_index": 2,
                "state": "DONE",
                "step_type": "agent_response",
                "text_delta": " tiene README.",
                "usage": usage
            ]
        ])
        let result = jsonLine([
            "event": "result",
            "result": [
                "conversation_id": antigravityConversationID,
                "status": "SUCCESS",
                "response": "El repo tiene README.",
                "duration_seconds": 1.4,
                "num_turns": 1,
                "usage": usage
            ]
        ])
        return [initLine, userStep, active, done, result]
    }
}

struct DemoHarnessProcessTransport: HarnessProcessTransport {
    let kind: HarnessKind

    init(kind: HarnessKind) {
        self.kind = kind
    }

    func start(
        _ request: HarnessProcessRequest,
        onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void
    ) -> HarnessProcessHandle {
        DemoHarnessProcessHandle(kind: kind, request: request, onEvent: onEvent)
    }
}

private final class DemoHarnessProcessHandle: HarnessProcessHandle, @unchecked Sendable {
    private enum State {
        case idle
        case waitingResponse
        case codexAwaitThread
        case codexAwaitTurn
        case waitingCodexQuestion
        case waitingCodexApproval
        case acpAwaitSession
        case acpAuthAwaitSession
        case acpAwaitMode
        case acpAwaitPrompt
        case acpWaitingQuestion
        case acpWaitingPermission
        case acpWaitingUnsupported
        case acpWaitingURL
        case finished
        case unsupported
        case failed(HarnessRunError)
    }

    private let kind: HarnessKind
    private let request: HarnessProcessRequest
    private let onEvent: @Sendable (HarnessProcessEvent) -> Void
    private var state: State = .idle
    private var closed = false
    private var acpSessionID = "sess_1"

    private let questionTexts = [
        "¿Qué formato de salida prefieres?",
        "¿Qué secciones incluyo?"
    ]

    init(
        kind: HarnessKind,
        request: HarnessProcessRequest,
        onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void
    ) {
        self.kind = kind
        self.request = request
        self.onEvent = onEvent
    }

    func write(_ data: Data) async throws {
        if closed {
            throw HarnessRunError.connectionClosed
        }
        switch state {
        case .unsupported:
            throw HarnessRunError.unsupportedKind
        case .failed(_), .finished:
            throw HarnessRunError.connectionClosed
        case .waitingResponse:
            try handleResponse(data)
        case .codexAwaitThread:
            try handleCodexAwaitThread(data)
        case .codexAwaitTurn:
            try handleCodexAwaitTurn(data)
        case .waitingCodexQuestion:
            try handleCodexQuestionResponse(data)
        case .waitingCodexApproval:
            try handleCodexApprovalResponse(data)
        case .acpAwaitSession:
            try handleACPSession(data)
        case .acpAuthAwaitSession:
            try handleACPAuthSession(data)
        case .acpAwaitMode:
            try handleACPMode(data)
        case .acpAwaitPrompt:
            try handleACPPrompt(data)
        case .acpWaitingQuestion:
            try handleACPQuestionResponse(data)
        case .acpWaitingPermission:
            try handleACPPermissionResponse(data)
        case .acpWaitingUnsupported:
            try handleACPUnsupportedResponse(data)
        case .acpWaitingURL:
            try handleACPURLResponse(data)
        case .idle:
            try handleFirstWrite(data)
        }
    }

    func close() async {
        closed = true
    }

    private func handleFirstWrite(_ data: Data) throws {
        let firstLine = request.script
            .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init) ?? ""
        if kind == .codex, firstLine == "# qc:codex-app-server" {
            try handleCodexInitialize(data, fallback: false)
            return
        }
        if kind == .codex, firstLine == "# qc:codex-app-server-fallback" {
            try handleCodexInitialize(data, fallback: true)
            return
        }
        if kind == .antigravity {
            if firstLine == "# qc:antigravity-acp" {
                try handleACPInitialize(data, authRequired: false, unavailable: false)
                return
            }
            if firstLine == "# qc:antigravity-acp-auth-required" {
                try handleACPInitialize(data, authRequired: true, unavailable: false)
                return
            }
            if firstLine == "# qc:antigravity-acp-unavailable" {
                try handleACPInitialize(data, authRequired: false, unavailable: true)
                return
            }
        }
        if kind == .openCode {
            if firstLine == "# qc:opencode-acp" {
                try handleACPInitialize(data, authRequired: false, unavailable: false)
                return
            }
            if firstLine == "# qc:opencode-acp-auth-required" {
                try handleACPInitialize(data, authRequired: true, unavailable: false)
                return
            }
            if firstLine == "# qc:opencode-acp-unavailable" {
                try handleACPInitialize(data, authRequired: false, unavailable: true)
                return
            }
        }
        guard kind == .claudeCode, firstLine == "# qc:claude-interactive" else {
            state = .unsupported
            onEvent(.failed(.unsupportedKind))
            throw HarnessRunError.unsupportedKind
        }
        guard let value = JSONValue.parse(data),
              let object = value.objectValue,
              object["type"]?.stringValue == "user"
        else {
            try failInvalidChannel()
        }

        let initLine = HarnessDemoFixtures.jsonLine([
            "type": "system",
            "subtype": "init",
            "session_id": HarnessDemoFixtures.claudeSessionID,
            "model": HarnessDemoFixtures.claudeModel
        ])
        let deltaLine = HarnessDemoFixtures.jsonLine([
            "type": "stream_event",
            "session_id": HarnessDemoFixtures.claudeSessionID,
            "event": [
                "type": "content_block_delta",
                "index": 0,
                "delta": [
                    "type": "text_delta",
                    "text": "Voy a revisar."
                ]
            ]
        ])
        let questions: [[String: Any]] = [
            [
                "question": "¿Qué formato de salida prefieres?",
                "header": "Formato",
                "multiSelect": false,
                "options": [
                    ["label": "Resumen", "description": "Solo los puntos clave"],
                    ["label": "Detalle", "description": "Explicación completa"]
                ]
            ],
            [
                "question": "¿Qué secciones incluyo?",
                "header": "Secciones",
                "multiSelect": true,
                "options": [
                    ["label": "Introducción", "description": "Contexto"],
                    ["label": "Conclusión", "description": "Siguientes pasos"]
                ]
            ]
        ]
        let controlLine = HarnessDemoFixtures.jsonLine([
            "type": "control_request",
            "request_id": "r7",
            "request": [
                "subtype": "can_use_tool",
                "tool_name": ClaudeQuestionCodec.askUserQuestionToolName,
                "input": ["questions": questions]
            ]
        ])
        emit(initLine)
        emit(deltaLine)
        emit(controlLine)
        state = .waitingResponse
    }

    private func handleResponse(_ data: Data) throws {
        guard let value = JSONValue.parse(data),
              let object = value.objectValue,
              object["type"]?.stringValue == "control_response",
              let response = object["response"]?.objectValue,
              response["subtype"]?.stringValue == "success",
              response["request_id"]?.stringValue == "r7",
              let payload = response["response"]?.objectValue,
              let behavior = payload["behavior"]?.stringValue
        else {
            try failInvalidChannel()
        }

        let final: String
        if behavior == "allow" {
            guard let updatedInput = payload["updatedInput"]?.objectValue,
                  let answers = updatedInput["answers"]?.objectValue
            else {
                try failInvalidChannel()
            }
            let values = questionTexts.map { answers[$0]?.stringValue ?? "" }
            let joined = values.joined(separator: " · ")
            final = "Voy a revisar. Respuestas: \(joined)"
        } else if behavior == "deny" {
            final = "Voy a revisar. Pregunta omitida."
        } else {
            try failInvalidChannel()
        }

        let assistantLine = HarnessDemoFixtures.jsonLine([
            "type": "assistant",
            "session_id": HarnessDemoFixtures.claudeSessionID,
            "message": [
                "role": "assistant",
                "content": [["type": "text", "text": final]]
            ]
        ])
        let resultLine = HarnessDemoFixtures.jsonLine([
            "type": "result",
            "subtype": "success",
            "is_error": false,
            "result": final,
            "session_id": HarnessDemoFixtures.claudeSessionID,
            "usage": ["input_tokens": 1200, "output_tokens": 80]
        ])
        emit(assistantLine)
        emit(resultLine)
        state = .finished
        onEvent(.exited(0))
    }

    private func handleCodexInitialize(_ data: Data, fallback: Bool) throws {
        let messages = try decodeCodexMessages(data)
        guard let first = messages.first,
              case .request(let id, let method, _) = first,
              method == "initialize",
              case .number(let number) = id,
              number == 0
        else {
            try failInvalidChannel()
        }
        if fallback {
            let errorLine = HarnessDemoFixtures.jsonLine([
                "jsonrpc": "2.0",
                "id": 0,
                "error": ["code": -32601, "message": "Method not found"]
            ])
            emit(errorLine)
            state = .finished
            onEvent(.exited(1))
            return
        }
        let response = HarnessDemoFixtures.jsonLine([
            "jsonrpc": "2.0",
            "id": 0,
            "result": [
                "userAgent": "codex/0.136",
                "platformFamily": "unix",
                "platformOs": "macos"
            ]
        ])
        emit(response)
        state = .codexAwaitThread
    }

    private func handleCodexAwaitThread(_ data: Data) throws {
        let messages = try decodeCodexMessages(data)
        for message in messages {
            switch message {
            case .notification(let method, _) where method == "initialized":
                continue
            case .request(let id, let method, let params) where method == "thread/start" || method == "thread/resume":
                guard case .number(let number) = id, number == 1 else {
                    try failInvalidChannel()
                }
                let requested = params?["threadId"]?.stringValue ?? ""
                let threadID = method == "thread/resume" && !requested.isEmpty
                    ? requested
                    : HarnessDemoFixtures.codexAppServerThreadID
                let response = HarnessDemoFixtures.jsonLine([
                    "jsonrpc": "2.0",
                    "id": 1,
                    "result": ["thread": ["id": threadID]]
                ])
                emit(response)
                state = .codexAwaitTurn
            default:
                try failInvalidChannel()
            }
        }
    }

    private func handleCodexAwaitTurn(_ data: Data) throws {
        let messages = try decodeCodexMessages(data)
        guard let message = messages.last,
              case .request(let id, let method, let params) = message,
              method == "turn/start",
              case .number(let number) = id,
              number == 2,
              let object = params?.objectValue
        else {
            try failInvalidChannel()
        }
        let prompt = object["input"]?.arrayValue?.first?.objectValue?["text"]?.stringValue ?? ""
        let turnResponse = HarnessDemoFixtures.jsonLine([
            "jsonrpc": "2.0",
            "id": 2,
            "result": [
                "turn": [
                    "id": HarnessDemoFixtures.codexAppServerTurnID,
                    "status": "inProgress",
                    "items": [],
                    "error": NSNull()
                ]
            ]
        ])
        emit(turnResponse)
        emit(HarnessDemoFixtures.jsonLine([
            "method": "turn/started",
            "params": [
                "turn": [
                    "id": HarnessDemoFixtures.codexAppServerTurnID,
                    "status": "inProgress",
                    "items": []
                ]
            ]
        ]))
        emit(HarnessDemoFixtures.jsonLine([
            "method": "item/started",
            "params": [
                "item": [
                    "id": "item_1",
                    "type": "commandExecution",
                    "command": "bash -lc ls",
                    "status": "inProgress"
                ]
            ]
        ]))
        emit(HarnessDemoFixtures.jsonLine([
            "method": "item/completed",
            "params": [
                "item": [
                    "id": "item_1",
                    "type": "commandExecution",
                    "command": "bash -lc ls",
                    "status": "completed",
                    "exitCode": 0
                ]
            ]
        ]))
        if prompt.trimmingCharacters(in: .whitespacesAndNewlines) == "demo: approval" {
            emit(HarnessDemoFixtures.jsonLine([
                "id": "req_10",
                "method": "item/commandExecution/requestApproval",
                "params": [
                    "itemId": "item_4",
                    "threadId": HarnessDemoFixtures.codexAppServerThreadID,
                    "turnId": HarnessDemoFixtures.codexAppServerTurnID,
                    "command": "rm -rf build"
                ]
            ]))
            state = .waitingCodexApproval
        } else {
            emit(HarnessDemoFixtures.jsonLine([
                "id": "req_9",
                "method": "item/tool/requestUserInput",
                "params": [
                    "threadId": HarnessDemoFixtures.codexAppServerThreadID,
                    "turnId": HarnessDemoFixtures.codexAppServerTurnID,
                    "itemId": "item_2",
                    "isBlocking": true,
                    "autoResolutionMs": NSNull(),
                    "questions": [
                        [
                            "id": "q1",
                            "header": "Rama",
                            "question": "¿Sobre qué rama trabajo?",
                            "options": [
                                ["label": "main", "description": "Rama principal"],
                                ["label": "feat/x", "description": "Rama de trabajo"]
                            ],
                            "isOther": false,
                            "isSecret": false
                        ],
                        [
                            "id": "q2",
                            "header": "Clave",
                            "question": "Escribe el identificador",
                            "options": NSNull(),
                            "isOther": true,
                            "isSecret": true
                        ]
                    ]
                ]
            ]))
            state = .waitingCodexQuestion
        }
    }

    private func handleCodexQuestionResponse(_ data: Data) throws {
        let messages = try decodeCodexMessages(data)
        guard let message = messages.last,
              case .response(let id, let result) = message,
              CodexQuestionCodec.requestIDString(id) == "req_9",
              let answers = result["answers"]?.objectValue,
              let q1 = answers["q1"]?.objectValue?["answers"]?.arrayValue,
              let q2 = answers["q2"]?.objectValue?["answers"]?.arrayValue
        else {
            try failInvalidChannel()
        }
        let q1Value = q1.first?.stringValue ?? ""
        let skipped = q1.isEmpty && q2.isEmpty
        if !skipped && q1Value.isEmpty {
            try failInvalidChannel()
        }
        let final = skipped
            ? "Voy a revisar. Pregunta omitida."
            : "Voy a revisar. Respuestas: \(q1Value) · ••••"
        emit(HarnessDemoFixtures.jsonLine([
            "method": "item/agentMessage/delta",
            "params": ["delta": final]
        ]))
        emit(HarnessDemoFixtures.jsonLine([
            "method": "item/completed",
            "params": [
                "item": [
                    "id": "item_3",
                    "type": "agentMessage",
                    "text": final
                ]
            ]
        ]))
        emit(HarnessDemoFixtures.jsonLine([
            "method": "serverRequest/resolved",
            "params": [
                "threadId": HarnessDemoFixtures.codexAppServerThreadID,
                "requestId": "req_9"
            ]
        ]))
        emitCodexTurnCompleted()
        state = .finished
        onEvent(.exited(0))
    }

    private func handleCodexApprovalResponse(_ data: Data) throws {
        let messages = try decodeCodexMessages(data)
        guard let message = messages.last,
              case .response(let id, let result) = message,
              CodexQuestionCodec.requestIDString(id) == "req_10",
              result["decision"]?.stringValue == "decline"
        else {
            try failInvalidChannel()
        }
        emit(HarnessDemoFixtures.jsonLine([
            "method": "item/completed",
            "params": [
                "item": [
                    "id": "item_3",
                    "type": "agentMessage",
                    "text": "Aprobación denegada."
                ]
            ]
        ]))
        emit(HarnessDemoFixtures.jsonLine([
            "method": "serverRequest/resolved",
            "params": [
                "threadId": HarnessDemoFixtures.codexAppServerThreadID,
                "requestId": "req_10"
            ]
        ]))
        emitCodexTurnCompleted()
        state = .finished
        onEvent(.exited(0))
    }

    private func emitCodexTurnCompleted() {
        emit(HarnessDemoFixtures.jsonLine([
            "method": "turn/completed",
            "params": [
                "turn": [
                    "id": HarnessDemoFixtures.codexAppServerTurnID,
                    "status": "completed",
                    "items": [],
                    "error": NSNull()
                ]
            ]
        ]))
    }

    private func handleACPInitialize(
        _ data: Data,
        authRequired: Bool,
        unavailable: Bool
    ) throws {
        let messages = try decodeACPMessages(data)
        guard let first = messages.first,
              case .request(let id, let method, _) = first,
              method == "initialize",
              ACPQuestionCodec.requestIDString(id) == "0"
        else {
            try failInvalidChannel()
        }
        if unavailable {
            emit("{\"jsonrpc\":\"2.0\",\"id\":0,\"error\":{\"code\":-32601,\"message\":\"Method not found\"}}")
            state = .finished
            onEvent(.exited(1))
            return
        }
        var result: [String: Any] = [
            "protocolVersion": 1,
            "agentCapabilities": ["loadSession": false],
            "authMethods": authRequired ? [["id": "login"]] : []
        ]
        if !authRequired {
            result["agentInfo"] = [
                "name": kind == .openCode ? "opencode" : "antigravity",
                "version": kind == .openCode ? "1.17.7" : "1.5.18"
            ]
        }
        let response: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 0,
            "result": result
        ]
        emit(HarnessDemoFixtures.jsonLine(response))
        state = authRequired ? .acpAuthAwaitSession : .acpAwaitSession
    }

    private func handleACPSession(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .request(let id, let method, let params) = message,
              ACPQuestionCodec.requestIDString(id) == "1",
              method == "session/new" || method == "session/load",
              let paramsObject = params?.objectValue,
              let cwd = paramsObject["cwd"]?.stringValue,
              !cwd.isEmpty,
              paramsObject["mcpServers"]?.arrayValue != nil
        else {
            try failInvalidChannel()
        }
        let sessionID = method == "session/load" ? "saved_1" : "sess_1"
        acpSessionID = sessionID
        let response: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "result": ["sessionId": sessionID]
        ]
        emit(HarnessDemoFixtures.jsonLine(response))
        state = .acpAwaitMode
    }

    private func handleACPAuthSession(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .request(let id, let method, _) = message,
              method == "session/new",
              ACPQuestionCodec.requestIDString(id) == "1"
        else {
            try failInvalidChannel()
        }
        emit("{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32000,\"message\":\"auth_required\"}}")
        state = .finished
    }

    private func handleACPMode(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .request(let id, let method, let params) = message,
              method == "session/set_mode",
              ACPQuestionCodec.requestIDString(id) == "2",
              let paramsObject = params?.objectValue,
              paramsObject["sessionId"]?.stringValue == acpSessionID,
              let mode = paramsObject["modeId"]?.stringValue,
              mode == ACPModePolicy.modeID(kind: kind, posture: .readOnly)
                  || mode == ACPModePolicy.modeID(kind: kind, posture: .workspaceWrite)
        else {
            try failInvalidChannel()
        }
        let response: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 2,
            "result": [String: Any]()
        ]
        emit(HarnessDemoFixtures.jsonLine(response))
        state = .acpAwaitPrompt
    }

    private func handleACPPrompt(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .request(let id, let method, let params) = message,
              method == "session/prompt",
              ACPQuestionCodec.requestIDString(id) == "3",
              let paramsObject = params?.objectValue,
              paramsObject["sessionId"]?.stringValue == acpSessionID,
              let promptEntries = paramsObject["prompt"]?.arrayValue,
              let first = promptEntries.first?.objectValue,
              first["type"]?.stringValue == "text",
              let prompt = first["text"]?.stringValue
        else {
            try failInvalidChannel()
        }
        emitSessionUpdate([
            "sessionUpdate": "agent_message_chunk",
            "content": ["type": "text", "text": "Necesito dos datos."]
        ])
        emitSessionUpdate([
            "sessionUpdate": "tool_call",
            "toolCallId": "call_1",
            "kind": "execute",
            "title": "bash -lc ls",
            "status": "in_progress",
            "rawInput": ["command": "bash -lc ls"]
        ])
        emitSessionUpdate([
            "sessionUpdate": "tool_call_update",
            "toolCallId": "call_1",
            "kind": "execute",
            "title": "bash -lc ls",
            "status": "completed",
            "rawInput": ["command": "bash -lc ls"]
        ])
        switch prompt.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "demo: permission":
            let params: [String: Any] = [
                "sessionId": acpSessionID,
                "toolCall": ["toolCallId": "call_1"],
                "options": [
                    ["optionId": "allow-once", "name": "Allow once", "kind": "allow_once"],
                    ["optionId": "reject-once", "name": "Reject", "kind": "reject_once"]
                ]
            ]
            emit(HarnessDemoFixtures.jsonLine([
                "jsonrpc": "2.0",
                "id": 44,
                "method": "session/request_permission",
                "params": params
            ]))
            state = .acpWaitingPermission
        case "demo: unsupported":
            let schema: [String: Any] = [
                "type": "object",
                "properties": ["cfg": ["type": "object"]]
            ]
            let params: [String: Any] = [
                "sessionId": acpSessionID,
                "mode": "form",
                "message": "Formulario no compatible",
                "requestedSchema": schema
            ]
            emit(HarnessDemoFixtures.jsonLine([
                "jsonrpc": "2.0",
                "id": "req_u",
                "method": "elicitation/create",
                "params": params
            ]))
            state = .acpWaitingUnsupported
        case "demo: url":
            let schema: [String: Any] = [
                "type": "object",
                "properties": [String: Any]()
            ]
            let params: [String: Any] = [
                "sessionId": acpSessionID,
                "mode": "url",
                "message": "Configura el release",
                "requestedSchema": schema
            ]
            emit(HarnessDemoFixtures.jsonLine([
                "jsonrpc": "2.0",
                "id": "req_url",
                "method": "elicitation/create",
                "params": params
            ]))
            state = .acpWaitingURL
        default:
            let schema: [String: Any] = [
                "type": "object",
                "properties": [
                    "strategy": [
                        "type": "string",
                        "title": "Estrategia",
                        "description": "Cómo publicar",
                        "enum": ["conservative", "balanced", "aggressive"]
                    ],
                    "channels": [
                        "type": "array",
                        "title": "Canales",
                        "description": "Puedes elegir varios",
                        "items": [
                            "type": "string",
                            "enum": ["TestFlight", "App Store"]
                        ]
                    ],
                    "notes": [
                        "type": "string",
                        "title": "Notas",
                        "description": "Detalles opcionales"
                    ]
                ],
                "required": ["strategy"]
            ]
            let params: [String: Any] = [
                "sessionId": acpSessionID,
                "mode": "form",
                "message": "Configura el release",
                "requestedSchema": schema
            ]
            emit(HarnessDemoFixtures.jsonLine([
                "jsonrpc": "2.0",
                "id": 43,
                "method": "elicitation/create",
                "params": params
            ]))
            state = .acpWaitingQuestion
        }
    }

    private func handleACPQuestionResponse(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .response(let id, let result) = message,
              ACPQuestionCodec.requestIDString(id) == "43",
              let action = result["action"]?.stringValue
        else {
            try failInvalidChannel()
        }
        let final: String
        if action == "accept" {
            guard result["content"]?.objectValue != nil else {
                try failInvalidChannel()
            }
            final = "Voy a revisar. Respuestas recibidas."
        } else if action == "decline" {
            final = "Voy a revisar. Pregunta omitida."
        } else {
            try failInvalidChannel()
        }
        emitFinalAndFinish(final)
    }

    private func handleACPPermissionResponse(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .response(let id, let result) = message,
              ACPQuestionCodec.requestIDString(id) == "44",
              let outcome = result["outcome"]?.objectValue,
              let kind = outcome["outcome"]?.stringValue
        else {
            try failInvalidChannel()
        }
        let valid: Bool
        if kind == "selected" {
            valid = outcome["optionId"]?.stringValue == "reject-once"
        } else if kind == "cancelled" {
            valid = true
        } else {
            valid = false
        }
        guard valid else {
            try failInvalidChannel()
        }
        emitFinalAndFinish("Voy a revisar. Aprobación rechazada.")
    }

    private func handleACPUnsupportedResponse(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .response(let id, let result) = message,
              ACPQuestionCodec.requestIDString(id) == "req_u",
              result["action"]?.stringValue == "decline"
        else {
            try failInvalidChannel()
        }
        emitFinalAndFinish("Voy a revisar. Formulario no compatible.")
    }

    private func handleACPURLResponse(_ data: Data) throws {
        let messages = try decodeACPMessages(data)
        guard let message = messages.last,
              case .error(let id, let code, _, _) = message,
              ACPQuestionCodec.requestIDString(id) == "req_url",
              code == ACPCodec.invalidParamsCode
        else {
            try failInvalidChannel()
        }
        emitFinalAndFinish("Voy a revisar. Solicitud URL rechazada.")
    }

    private func emitSessionUpdate(_ update: [String: Any]) {
        let params: [String: Any] = [
            "sessionId": acpSessionID,
            "update": update
        ]
        emit(HarnessDemoFixtures.jsonLine([
            "jsonrpc": "2.0",
            "method": "session/update",
            "params": params
        ]))
    }

    private func emitFinalAndFinish(_ final: String) {
        emitSessionUpdate([
            "sessionUpdate": "agent_message_chunk",
            "content": ["type": "text", "text": final]
        ])
        let response: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 3,
            "result": ["stopReason": "end_turn"]
        ]
        emit(HarnessDemoFixtures.jsonLine(response))
        state = .finished
        onEvent(.exited(0))
    }

    private func decodeACPMessages(_ data: Data) throws -> [ACPMessage] {
        let text = String(decoding: data, as: UTF8.self)
        var messages: [ACPMessage] = []
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(rawLine)
            if line.hasSuffix("\r") { line.removeLast() }
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            guard let value = JSONValue.parse(Data(line.utf8)),
                  let message = ACPCodec.decode(value)
            else {
                try failInvalidChannel()
            }
            messages.append(message)
        }
        guard !messages.isEmpty else {
            try failInvalidChannel()
        }
        return messages
    }

    private func decodeCodexMessages(_ data: Data) throws -> [CodexAppServerMessage] {
        let text = String(decoding: data, as: UTF8.self)
        var messages: [CodexAppServerMessage] = []
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(rawLine)
            if line.hasSuffix("\r") { line.removeLast() }
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            guard let value = JSONValue.parse(Data(line.utf8)),
                  let message = CodexAppServerCodec.decode(value)
            else {
                try failInvalidChannel()
            }
            messages.append(message)
        }
        guard !messages.isEmpty else {
            try failInvalidChannel()
        }
        return messages
    }

    private func failInvalidChannel() throws -> Never {
        state = .failed(.invalidChannel)
        onEvent(.failed(.invalidChannel))
        throw HarnessRunError.invalidChannel
    }

    private func emit(_ line: String) {
        onEvent(.output(Data((line + "\n").utf8)))
    }
}

struct DemoHarnessTransport: HarnessCommandTransport {
    let kind: HarnessKind

    init(kind: HarnessKind) {
        self.kind = kind
    }

    func run(request: HarnessCommandRequest) -> AsyncThrowingStream<HarnessCommandEvent, Error> {
        AsyncThrowingStream { continuation in
            let firstLine = request.script
                .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                .first
                .map(String.init) ?? ""

            if kind == .claudeCode {
                switch firstLine {
                case "# qc:claude-config":
                    let output = HarnessDemoFixtures.claudeConfigOutput(nonce: request.nonce)
                    continuation.yield(.output(Data(output.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:claude-sessions":
                    let output = HarnessDemoFixtures.claudeSessionsOutput(nonce: request.nonce)
                    continuation.yield(.output(Data(output.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:claude-read":
                    continuation.yield(.output(Data((HarnessDemoFixtures.claudeTranscriptJSONL + "\n").utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:claude-run":
                    for line in HarnessDemoFixtures.claudeRunLines() {
                        continuation.yield(.output(Data((line + "\n").utf8)))
                    }
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                default:
                    break
                }
            }

            if kind == .codex {
                switch firstLine {
                case "# qc:codex-config":
                    let output = HarnessDemoFixtures.codexConfigOutput(nonce: request.nonce)
                    continuation.yield(.output(Data(output.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:codex-sessions":
                    let output = HarnessDemoFixtures.codexSessionsOutput(nonce: request.nonce)
                    continuation.yield(.output(Data(output.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:codex-read":
                    continuation.yield(.output(Data((HarnessDemoFixtures.codexTranscriptJSONL + "\n").utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:codex-run":
                    for line in HarnessDemoFixtures.codexRunLines() {
                        continuation.yield(.output(Data((line + "\n").utf8)))
                    }
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                default:
                    break
                }
            }

            if kind == .antigravity {
                switch firstLine {
                case "# qc:antigravity-config":
                    let output = HarnessDemoFixtures.antigravityConfigOutput(nonce: request.nonce)
                    continuation.yield(.output(Data(output.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:antigravity-run":
                    for line in HarnessDemoFixtures.antigravityRunLines() {
                        continuation.yield(.output(Data((line + "\n").utf8)))
                    }
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:antigravity-text-fallback":
                    continuation.yield(.output(Data(HarnessDemoFixtures.antigravityTextFallback.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                default:
                    break
                }
            }

            if kind == .openCode {
                switch firstLine {
                case "# qc:opencode-config":
                    let output = HarnessDemoFixtures.openCodeConfigOutput(nonce: request.nonce)
                    continuation.yield(.output(Data(output.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:opencode-run":
                    for line in HarnessDemoFixtures.openCodeRunLines() {
                        continuation.yield(.output(Data((line + "\n").utf8)))
                    }
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                case "# qc:opencode-text-fallback":
                    continuation.yield(.output(Data(HarnessDemoFixtures.openCodeTextFallback.utf8)))
                    continuation.yield(.exited(0))
                    continuation.finish()
                    return
                default:
                    break
                }
            }

            let output = "DIR_OK\nCMD /demo/\(kind.defaultCommand ?? "demo")\nVERSION demo\n"
            continuation.yield(.output(Data(output.utf8)))
            continuation.yield(.exited(0))
            continuation.finish()
        }
    }
}
