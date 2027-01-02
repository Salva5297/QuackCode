import Foundation

struct SelfCheckResult: Identifiable {
    let id = UUID()
    let name: String
    let passed: Bool
    let detail: String
}

/// Pure-logic checks (serialisation, routing, keys and parsers) that can run
/// without a server or a simulator. The project uses a single app target, so
/// they live here instead of in a test target.
enum SelfCheck {
    static func run() -> [SelfCheckResult] {
        [
            check(L("Compositor: Return añade línea y la flecha envía", "Composer: Return adds a line and the arrow sends")) {
                ComposerKeyPolicy.action(for: .returnKey) == .insertNewline
                    && ComposerKeyPolicy.action(for: .sendArrow) == .send
                    && ComposerTextEditing.insertingNewline(into: "") == "\n"
                    && ComposerTextEditing.insertingNewline(into: "a") == "a\n"
                    && ComposerTextEditing.insertingNewline(into: "a  ") == "a  \n"
                    && ComposerTextEditing.canSend("hola\n")
                    && !ComposerTextEditing.canSend("  \n\t")
            },
            check(L("Chat local: decodificador SSE", "Local chat: SSE decoder")) {
                let body = Data("""
                data: {"choices":[{"delta":{"content":"hola"},"finish_reason":null}]}

                data: {"choices":[{"delta":{},"finish_reason":"stop"}]}

                """.utf8)
                var decoder = LocalChatStreamDecoder()
                let events = decoder.consume(body) + decoder.finish()
                return events == [.delta("hola"), .finish(reason: "stop")]
            },
            check(L("Chat local: métricas y tok/s", "Local chat: metrics and tok/s")) {
                var tracker = LocalMetricsTracker()
                let start = Date(timeIntervalSince1970: 0)
                tracker.start(at: start)
                tracker.recordDelta(at: start.addingTimeInterval(0.41))
                tracker.recordUsage(promptTokens: 58, completionTokens: 58, totalTokens: 116)
                tracker.finish(at: start.addingTimeInterval(3.4), reason: "stop", failed: false)
                let metrics = tracker.metrics
                return abs((metrics.firstTokenSeconds ?? -1) - 0.41) < 0.001
                    && abs((metrics.elapsedSeconds ?? -1) - 3.4) < 0.001
                    && abs((metrics.generationTokensPerSecond ?? 0) - (58.0 / 2.99)) < 0.001
            },
            check(L("Chat local: motor, no leídos y recuperación", "Local chat: engine, unread and recovery")) {
                var conversation = DemoLocalFixtures.sampleConversation()
                conversation.messages = [conversation.messages[0]]
                var engine = LocalChatEngine(conversation: conversation)
                guard engine.needsRecovery, engine.retryPending(now: Date()) else { return false }
                engine.apply(.delta("listo"), now: Date())
                engine.finishTurn(now: Date(), active: false)
                return !engine.needsRecovery && engine.unreadCount == 1
            },
            check(L("Chat local: lectura y formato", "Local chat: readout and formatting")) {
                var tracker = LocalMetricsTracker()
                let start = Date(timeIntervalSince1970: 0)
                tracker.start(at: start)
                tracker.recordDelta(at: start.addingTimeInterval(0.41))
                tracker.recordUsage(promptTokens: 1150, completionTokens: 54, totalTokens: 1204)
                tracker.finish(at: start.addingTimeInterval(3.4), reason: "stop", failed: false)
                let readout = LocalReadout.make(metrics: tracker.metrics, contextLength: 32768, now: start)
                let expectedContext = L("1,2k / 32k", "1.2k / 32k")
                return readout.rate != nil && readout.context == expectedContext
                    && LocalFormat.contextDetail(32768) == "32768 (32k)"
            },
            check(L("Endpoint local: normaliza la dirección", "Local endpoint: normalizes the address")) {
                LocalEndpointURL.normalize("0.0.0.0:11434/") == "http://0.0.0.0:11434"
                    && LocalEndpointURL.normalize("http://127.0.0.1:11434/v1/?x=1#f") == "http://127.0.0.1:11434/v1"
                    && LocalEndpointURL.resolve(
                        baseURL: "http://127.0.0.1:1234/v1",
                        path: "/v1/chat/completions"
                    )?.absoluteString == "http://127.0.0.1:1234/v1/chat/completions"
                    && LocalEndpointURL.resolve(
                        baseURL: "http://127.0.0.1:8080/v1",
                        path: "/props"
                    )?.absoluteString == "http://127.0.0.1:8080/props"
                    && LocalEndpointURL.resolve(
                        baseURL: "http://127.0.0.1:8080/v1",
                        path: "/api/tags"
                    )?.absoluteString == "http://127.0.0.1:8080/api/tags"
            },
            check(L("Catálogo local: Ollama tags y show", "Local catalogue: Ollama tags and show")) {
                let tags = Data("""
                {"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b","size":4683075271,
                 "details":{"format":"gguf","family":"qwen2","parameter_size":"7.6B","quantization_level":"Q4_K_M"}}]}
                """.utf8)
                let show = Data("""
                {"model_info":{"llama.context_length":32768,"general.parameter_count":8030261248},
                 "capabilities":["completion","tools","vision","thinking"]}
                """.utf8)
                let strata = Data("""
                {"object":"list","data":[{"id":"qwen4-35b-a3b","object":"model","owned_by":"strata",
                 "max_model_len":1048576,"meta":{"n_ctx":1048576},
                 "architecture":{"input_modalities":["text"],"output_modalities":["text"]}}]}
                """.utf8)
                let models = LocalModelCatalog.parseOllamaTags(tags)
                let details = LocalModelCatalog.parseOllamaShow(show, modelID: "qwen2.5:7b")
                let listed = LocalModelCatalog.parseLlamaCppModels(strata)
                return models?.first?.id == "qwen2.5:7b"
                    && models?.first?.quantization == "Q4_K_M"
                    && details?.contextLength == 32768
                    && details?.capabilities == [.completion, .tools, .vision, .reasoning]
                    && listed?.first?.contextLength == 1048576
            },
            check(L("Detección local: Ollama por sus rutas", "Local detection: Ollama by its routes")) {
                let body = Data(#"{"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b"}]}"#.utf8)
                let transcript = LocalProbeTranscript(
                    baseURL: "http://127.0.0.1:11434",
                    responses: [
                        "/api/tags": LocalProbeResponse(
                            status: 200,
                            contentType: "application/json",
                            body: body,
                            transportFailed: false
                        )
                    ]
                )
                if case .success(let outcome) = LocalEndpointDetector.detect(
                    transcript: transcript,
                    forcedKind: nil
                ) {
                    return outcome.kind == .ollama && outcome.models.first?.id == "qwen2.5:7b"
                }
                return false
            },
            check(L("Git: direcciones y /user por proveedor", "Git: addresses and /user per provider")) {
                let github = GitHostURL.normalize("github.com")
                let gitlab = GitHostURL.normalize("https://gitlab.example.com/gitlab/")
                let githubAPI = GitHostURL.apiBaseURL(
                    baseURL: "https://github.com",
                    provider: .github
                )?.absoluteString
                let gitlabAPI = GitHostURL.apiBaseURL(
                    baseURL: "https://gitlab.example.com/gitlab",
                    provider: .gitlab
                )?.absoluteString
                let ghAccount = GitAccount.parse(Data(#"{"id":42,"login":"ana","name":"Ana"}"#.utf8), provider: .github)
                let glAccount = GitAccount.parse(Data(#"{"id":7,"username":"bea","name":null}"#.utf8), provider: .gitlab)
                return github == "https://github.com"
                    && githubAPI == "https://api.github.com"
                    && gitlab == "https://gitlab.example.com/gitlab"
                    && gitlabAPI == "https://gitlab.example.com/gitlab/api/v4"
                    && ghAccount?.login == "ana"
                    && ghAccount?.id == "42"
                    && glAccount?.login == "bea"
                    && glAccount?.name == nil
            },
            check(L("Git CLI: comandos, plan y salida", "Git CLI: commands, plan and output")) {
                let host = GitHost(name: "Work", provider: .github, baseURL: "https://github.com", account: "ana")
                guard case .success(let invocation) = GitCLIParser.parse(
                    line: "gh issue list --repo owner/repo --state closed --limit 3",
                    hosts: [host]
                ),
                case .success(let plan) = GitRequestPlanner.plan(
                    command: invocation.command,
                    host: host,
                    program: .gh,
                    token: "tok"
                ),
                let step = plan.steps.first
                else {
                    return false
                }
                let issue = GitIssue(
                    number: 1,
                    title: "Bug",
                    state: "open",
                    body: "",
                    author: "ana",
                    assignees: ["ana"],
                    labels: [],
                    repo: "owner/repo",
                    url: "",
                    isPullRequest: false,
                    updatedAt: nil
                )
                return step.method == "GET"
                    && step.url.absoluteString == "https://api.github.com/repos/owner/repo/issues?state=closed&assignee=ana&per_page=3"
                    && step.headers["Authorization"] == "Bearer tok"
                    && GitOutputFormatter.issueList([issue]).first?.text == "#1  open  Bug  owner/repo  @ana"
                    && GitOutputFormatter.redacted(
                        [GitOutputLine(style: .plain, text: "x tok")],
                        token: "tok"
                    ).first?.text == "x ***"
            },
            check(L("Git CLI: historial y host de ejemplo", "Git CLI: history and sample host")) {
                var history: [String] = []
                history = GitCLIHistory.record("gh issue list", into: history)
                history = GitCLIHistory.record("gh issue list", into: history)
                history = GitCLIHistory.record("help", into: history)
                let demo = GitDemoFixtures.host(provider: .github)
                return history == ["help", "gh issue list"]
                    && GitCLIHistory.recent(history) == ["help", "gh issue list"]
                    && GitCLIHistory.storageKey == "opencode.git.history.v1"
                    && GitCLIHistory.maxEntries == 50
                    && GitCLIHistory.recentLimit == 5
                    && demo.isDemo
                    && demo.name == "Demo GitHub"
                    && demo.provider == .github
                    && demo.account == "demo"
            },
            check(L("Arneses: comillas, framer y validación", "Harnesses: quoting, framer and validation")) {
                var framer = CommandOutputFramer(nonce: "0123456789abcdef")
                let events = framer.consume(Data("hello\n__QC_DONE_0123456789abcdef 0\n".utf8))
                let demo = HarnessDemoFixtures.connection(kind: .claudeCode)
                guard case .success(let connection) = HarnessConnection.validate(
                    name: "Work",
                    kind: .claudeCode,
                    host: "mac.local",
                    port: 22,
                    username: "ana",
                    directory: "/tmp/project/",
                    command: "claude",
                    model: nil
                ) else { return false }
                return ShellQuote.single("a'b; $(id)") == "'a'\\''b; $(id)'"
                    && events == [.output(Data("hello".utf8)), .exited(0)]
                    && framer.finish() == nil
                    && framer.exitCode == 0
                    && demo?.isDemo == true
                    && demo?.directory == "/demo"
                    && connection.directory == "/tmp/project"
            },
            check(L("Claude Code: configuración, stream y comando", "Claude Code: config, stream and command")) {
                let settings = #"{"model":"claude-sonnet-4-5","hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"echo ok"}]}]}}"#
                let bundle = ClaudeConfigBundle(
                    records: [ClaudeConfigRecord(scope: .project, label: ".claude/settings.json", content: settings, declaredBytes: settings.utf8.count)],
                    userAgentNames: []
                )
                let items = ClaudeConfigParser.inventory(bundle)
                let lines = "{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"s1\",\"model\":\"claude-sonnet-4-5\"}\n"
                    + "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"Hola\"}}}\n"
                    + "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"Hola\",\"session_id\":\"s1\"}\n"
                var decoder = ClaudeStreamDecoder()
                let events = decoder.consume(Data(lines.utf8))
                guard let connection = HarnessDemoFixtures.connection(kind: .claudeCode) else { return false }
                let script = ClaudeHarnessCommandBuilder.run(prompt: "hola", connection: connection, resumeSessionID: nil, nonce: "0123456789abcdef")
                return items.contains { $0.category == .hooks && $0.name == "PreToolUse" && $0.detail == L("1 manejador", "1 handler") }
                    && events.contains { if case .sessionStarted(let id, let model) = $0 { return id == "s1" && model == "claude-sonnet-4-5" }; return false }
                    && events.contains { if case .textDelta(let text) = $0 { return text == "Hola" }; return false }
                    && events.contains { if case .result(let text, let id, let isError) = $0 { return text == "Hola" && id == "s1" && !isError }; return false }
                    && script.contains("--output-format stream-json")
                    && script.contains("--include-partial-messages")
                    && script.contains("--permission-mode plan")
                    && script.contains("-- 'hola'")
                    && !script.contains("bypass")
                    && !script.contains("--continue")
            },
            check(L("Codex: configuración, rollout y stream", "Codex: config, rollout and stream")) {
                let config = """
                model = "gpt-5.2-codex"
                approval_policy = "on-request"
                [mcp_servers.local]
                command = "npx"
                """
                let items = CodexConfigParser.parseConfig(config, label: "~/.codex/config.toml", scope: "user")
                let rollout = "{\"timestamp\":\"2026-12-22T10:00:00.000Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"user_message\",\"message\":\"Hola\"}}\n"
                let transcript = CodexSessionParser.parseTranscript(content: rollout)
                let lines = "{\"type\":\"thread.started\",\"thread_id\":\"t1\"}\n"
                    + "{\"type\":\"item.completed\",\"item\":{\"id\":\"i1\",\"type\":\"agent_message\",\"text\":\"Hola\"}}\n"
                    + "{\"type\":\"turn.completed\",\"usage\":{\"input_tokens\":10,\"output_tokens\":2}}\n"
                var decoder = CodexStreamDecoder()
                let events = decoder.consume(Data(lines.utf8))
                guard let connection = HarnessDemoFixtures.connection(kind: .codex) else { return false }
                let script = try? CodexHarnessCommandBuilder.run(prompt: "hola", connection: connection, resumeSessionID: nil, nonce: "0123456789abcdef").get()
                let text = script ?? ""
                return items.contains { $0.category == .mcp && $0.name == "local" && $0.detail == "stdio" }
                    && items.contains { $0.category == .settings && $0.name == "model" && $0.detail == "gpt-5.2-codex" }
                    && transcript.messages.first?.text == "Hola"
                    && events.contains { if case .sessionStarted(let id, _) = $0 { return id == "t1" }; return false }
                    && events.contains { if case .assistantText(let text) = $0 { return text == "Hola" }; return false }
                    && events.contains { if case .usage(let usage) = $0 { return usage.input == 10 && usage.output == 2 }; return false }
                    && events.contains { if case .result(_, let id, let isError) = $0 { return id == "t1" && !isError }; return false }
                    && text.contains("exec --json --sandbox read-only")
                    && text.contains("'hola'")
                    && CodexHarnessCommandBuilder.validatePrompt("--peligro") == .promptStartsWithDash
            },
            check(L("Antigravity: configuración, stream y comando", "Antigravity: config, stream and command")) {
                let hooks = #"{"linter":{"PostToolUse":[{"matcher":"run_command","hooks":[{"type":"command","command":"./lint.sh"}]}]}}"#
                let hookItems = AntigravityConfigParser.parseHooks(hooks, label: ".agents/hooks.json", scope: "project")
                let mcp = #"{"mcpServers":{"docs":{"serverUrl":"https://mcp.example.com/mcp","headers":{"Authorization":"Bearer SECRET"}}}}"#
                let mcpItems = AntigravityConfigParser.parseMCP(mcp, label: "mcp_config.json", scope: "project")
                let lines = "{\"event\":\"init\",\"conversation_id\":\"g1\",\"init\":{\"tools\":[\"run_command\"],\"permission_mode\":\"request-review\"}}\n"
                    + "{\"event\":\"step_update\",\"step_update\":{\"state\":\"DONE\",\"step_type\":\"agent_response\",\"text_delta\":\"Hola\",\"usage\":{\"input_tokens\":10,\"output_tokens\":2}}}\n"
                    + "{\"event\":\"result\",\"result\":{\"conversation_id\":\"g1\",\"status\":\"SUCCESS\",\"response\":\"Hola\"}}\n"
                var decoder = AntigravityStreamDecoder()
                let events = decoder.consume(Data(lines.utf8))
                guard let connection = HarnessDemoFixtures.connection(kind: .antigravity) else { return false }
                let script = try? AntigravityHarnessCommandBuilder.run(prompt: "hola", connection: connection, nonce: "0123456789abcdef").get()
                let text = script ?? ""
                return hookItems.contains { $0.category == .hooks && $0.name == "linter" && ($0.detail ?? "").contains("PostToolUse") }
                    && mcpItems.contains { $0.category == .mcp && $0.name == "docs" && $0.detail == "http · mcp.example.com" }
                    && events.contains { if case .sessionStarted(let id, _) = $0 { return id == "g1" }; return false }
                    && events.contains { if case .textDelta(let value) = $0 { return value == "Hola" }; return false }
                    && events.contains { if case .usage(let usage) = $0 { return usage.input == 10 && usage.output == 2 }; return false }
                    && events.contains { if case .result(_, let id, let isError) = $0 { return id == "g1" && !isError }; return false }
                    && text.contains("-p 'hola' --mode plan --output-format stream-json")
                    && AntigravityHarnessCommandBuilder.validatePrompt("--mode auto") == .promptStartsWithDash
            },
            check(L("OpenCode: configuración, ACP y modo servidor", "OpenCode: config, ACP and server mode")) {
                let config = #"{"model":"anthropic/claude-sonnet-4-5","mcp":{"docs":{"type":"remote","url":"https://mcp.example.com/mcp","headers":{"Authorization":"Bearer SECRET"}},"local":{"type":"local","command":["npx","-y","some-mcp"],"environment":{"TOKEN":"SECRET"}}}}"#
                let items = OpenCodeConfigParser.parseConfig(config, label: "opencode.json", scope: "project")
                let lines = "{\"type\":\"step_start\",\"sessionID\":\"s1\",\"part\":{\"type\":\"step-start\"}}\n"
                    + "{\"type\":\"text\",\"sessionID\":\"s1\",\"part\":{\"type\":\"text\",\"text\":\"Hola\"}}\n"
                    + "{\"type\":\"step_finish\",\"sessionID\":\"s1\",\"part\":{\"type\":\"step-finish\",\"reason\":\"stop\",\"tokens\":{\"input\":10,\"output\":2}}}\n"
                var decoder = OpenCodeStreamDecoder()
                let events = decoder.consume(Data(lines.utf8))
                guard let connection = HarnessDemoFixtures.connection(kind: .openCode) else { return false }
                let script = try? OpenCodeHarnessCommandBuilder.run(prompt: "hola", connection: connection, nonce: "0123456789abcdef").get()
                let text = script ?? ""
                let acp = OpenCodeHarnessCommandBuilder.acp(connection: connection, nonce: "0123456789abcdef")
                return items.contains { $0.category == .mcp && $0.name == "docs" && $0.detail == "http · mcp.example.com" }
                    && items.contains { $0.category == .mcp && $0.name == "local" && $0.detail == "stdio" }
                    && items.contains { $0.category == .settings && $0.name == "model" && $0.detail == "anthropic/claude-sonnet-4-5" }
                    && events.contains { if case .sessionStarted(let id, _) = $0 { return id == "s1" }; return false }
                    && events.contains { if case .textDelta(let value) = $0 { return value == "Hola" }; return false }
                    && events.contains { if case .usage(let usage) = $0 { return usage.input == 10 && usage.output == 2 }; return false }
                    && events.contains { if case .result(_, let id, let isError) = $0 { return id == "s1" && !isError }; return false }
                    && text.contains("run --format json")
                    && text.contains("'hola'")
                    && acp.contains("acp")
                    && OpenCodeHarnessCommandBuilder.validatePrompt("--peligro") == .promptStartsWithDash
                    && HarnessKind.openCode.serverModes == [.acp, .http]
                    && HarnessKind.claudeCode.serverMode == .streamJSON
                    && HarnessKind.codex.serverMode == .appServer
                    && HarnessKind.antigravity.serverMode == .acp
                    && HarnessKind.openCode.serverMode == .acp
            },
            check(L("Preguntas de Claude: codec y cola", "Claude questions: codec and queue")) {
                let payload = #"{"type":"control_request","request_id":"r7","request":{"subtype":"can_use_tool","tool_name":"AskUserQuestion","input":{"questions":[{"question":"¿Formato?","header":"Formato","options":[{"label":"Resumen","description":"Breve"},{"label":"Detalle","description":"Completo"}],"multiSelect":false},{"question":"¿Secciones?","header":"Secciones","options":[{"label":"Introducción"},{"label":"Conclusión"}],"multiSelect":true}]}}}"#
                guard let value = JSONValue.parse(Data(payload.utf8)),
                      case .question(let batch) = ClaudeQuestionCodec.parseControlRequest(value),
                      batch.questions.count == 2,
                      batch.questions[0].header == "Formato",
                      batch.questions[0].allowsOther,
                      batch.questions[1].allowsMultiple
                else { return false }
                let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                    HarnessQuestionAnswer(questionID: "¿Formato?", selectedOptionIDs: ["0"]),
                    HarnessQuestionAnswer(questionID: "¿Secciones?", selectedOptionIDs: ["0"], otherText: "Pruebas")
                ])
                let allow = ClaudeQuestionCodec.encodeAllow(batch: batch, response: response)
                let encoded = JSONValue.parse(allow)?.objectValue
                let updated = encoded?["response"]?["response"]?["updatedInput"]?.objectValue
                let answers = updated?["answers"]?.objectValue
                var queue = HarnessQuestionQueue()
                let added = queue.enqueue(batch)
                let duplicate = queue.enqueue(batch)
                let settled = queue.settle(response)
                return answers?["¿Formato?"]?.stringValue == "Resumen"
                    && answers?["¿Secciones?"]?.stringValue == "Introducción, Pruebas"
                    && added && !duplicate
                    && settled?.id == batch.id
                    && queue.isEmpty
                    && ClaudeInteractiveFallback.shouldUseOneShot(sawInit: false, exitCode: 1, failed: false, cancelled: false, askedQuestion: false, alreadyFellBack: false)
                    && !ClaudeInteractiveFallback.shouldUseOneShot(sawInit: true, exitCode: nil, failed: true, cancelled: false, askedQuestion: false, alreadyFellBack: false)
            },
            check(L("Codex app-server: JSON-RPC y preguntas", "Codex app-server: JSON-RPC and questions")) {
                let payload = #"{"jsonrpc":"2.0","id":"req_9","method":"item/tool/requestUserInput","params":{"threadId":"thr_1","turnId":"turn_1","itemId":"item_2","isBlocking":true,"autoResolutionMs":null,"questions":[{"id":"q1","header":"Rama","question":"¿Sobre qué rama trabajo?","options":[{"label":"main","description":"Rama principal"},{"label":"feat/x","description":"Rama de trabajo"}],"isOther":false,"isSecret":false},{"id":"q2","header":"Clave","question":"Escribe el identificador","options":null,"isOther":true,"isSecret":true}]}}"#
                guard let value = JSONValue.parse(Data(payload.utf8)),
                      let message = CodexAppServerCodec.decode(value),
                      case .question(let batch) = CodexQuestionCodec.parseServerRequest(message),
                      batch.questions.count == 2,
                      batch.questions[0].header == "Rama",
                      !batch.questions[0].allowsOther,
                      batch.questions[1].allowsOther,
                      batch.questions[1].isSecret
                else { return false }
                let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                    HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
                    HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
                ])
                let answer = CodexQuestionCodec.encodeAnswer(batch: batch, response: response)
                let answers = JSONValue.parse(answer)?["result"]?["answers"]?.objectValue
                let skip = CodexQuestionCodec.encodeSkip(batch: batch)
                let skipAnswers = JSONValue.parse(skip)?["result"]?["answers"]?.objectValue
                let initialize = CodexAppServerCodec.encodeRequest(
                    id: .number(0),
                    method: "initialize",
                    params: .object(["capabilities": .object(["experimentalApi": .bool(true)])])
                )
                let initializeText = String(decoding: initialize, as: UTF8.self)
                return answers?["q1"]?["answers"]?.arrayValue?.first?.stringValue == "main"
                    && answers?["q2"]?["answers"]?.arrayValue?.first?.stringValue == "abc-123"
                    && skipAnswers?["q1"]?["answers"]?.arrayValue?.isEmpty == true
                    && skipAnswers?["q2"]?["answers"]?.arrayValue?.isEmpty == true
                    && initializeText.contains("experimentalApi")
                    && CodexAppServerFallback.shouldUseExec(sawTurnStarted: false, cancelled: false, askedQuestion: false, alreadyFellBack: false)
                    && !CodexAppServerFallback.shouldUseExec(sawTurnStarted: true, cancelled: false, askedQuestion: false, alreadyFellBack: false)
                    && !CodexAppServerFallback.shouldUseExec(sawTurnStarted: false, cancelled: true, askedQuestion: false, alreadyFellBack: false)
                    && !CodexAppServerFallback.shouldUseExec(sawTurnStarted: false, cancelled: false, askedQuestion: true, alreadyFellBack: false)
                    && !CodexAppServerFallback.shouldUseExec(sawTurnStarted: false, cancelled: false, askedQuestion: false, alreadyFellBack: true)
            },
            check(L("Antigravity ACP: formularios y preguntas", "Antigravity ACP: forms and questions")) {
                let payload = #"{"jsonrpc":"2.0","id":43,"method":"elicitation/create","params":{"sessionId":"sess_1","mode":"form","message":"Configura el release","requestedSchema":{"type":"object","properties":{"strategy":{"type":"string","title":"Estrategia","description":"Cómo publicar","enum":["conservative","balanced","aggressive"]},"channels":{"type":"array","title":"Canales","description":"Puedes elegir varios","items":{"type":"string","enum":["TestFlight","App Store"]}},"notes":{"type":"string","title":"Notas","description":"Detalles opcionales"}},"required":["strategy"]}}}"#
                guard let value = JSONValue.parse(Data(payload.utf8)),
                      let message = ACPCodec.decode(value),
                      case .question(let batch) = ACPQuestionCodec.parseElicitation(message),
                      batch.message == "Configura el release",
                      batch.questions.map(\.id) == ["channels", "notes", "strategy"],
                      batch.questions[0].allowsMultiple,
                      !batch.questions[0].allowsOther,
                      batch.questions[1].allowsOther,
                      !batch.questions[1].isRequired,
                      batch.questions[2].isRequired,
                      batch.questions[2].options.map(\.label) == ["conservative", "balanced", "aggressive"]
                else { return false }
                let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                    HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["1"]),
                    HarnessQuestionAnswer(questionID: "channels", selectedOptionIDs: ["0"]),
                    HarnessQuestionAnswer(questionID: "notes", otherText: " Solo iOS ")
                ])
                let accept = ACPQuestionCodec.encodeResponse(batch: batch, response: response)
                let content = JSONValue.parse(accept)?["result"]?["content"]?.objectValue
                let decline = ACPQuestionCodec.encodeDecline(batch: batch)
                let declineValue = JSONValue.parse(decline)
                let numericPayload = #"{"jsonrpc":"2.0","id":44,"method":"elicitation/create","params":{"mode":"form","requestedSchema":{"type":"object","properties":{"count":{"type":"integer","title":"Cuántos"}}}}}"#
                guard let numericValue = JSONValue.parse(Data(numericPayload.utf8)),
                      let numericMessage = ACPCodec.decode(numericValue),
                      case .question(let numericBatch) = ACPQuestionCodec.parseElicitation(numericMessage),
                      let connection = HarnessDemoFixtures.connection(kind: .antigravity)
                else { return false }
                var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
                guard let initializeLine = driver.start().first,
                      let initializeText = String(data: initializeLine, encoding: .utf8),
                      let initializeValue = JSONValue.parse(initializeLine),
                      let capabilities = initializeValue["params"]?["clientCapabilities"]?.objectValue,
                      let elicitation = capabilities["elicitation"]?.objectValue,
                      let form = elicitation["form"]?.objectValue
                else { return false }
                return content?["strategy"]?.stringValue == "balanced"
                    && content?["channels"] == .array([.string("TestFlight")])
                    && content?["notes"]?.stringValue == "Solo iOS"
                    && declineValue?["result"]?["action"]?.stringValue == "decline"
                    && declineValue?["result"]?["content"] == nil
                    && ACPQuestionCodec.numericError(for: "count", text: "7", in: numericBatch) == nil
                    && ACPQuestionCodec.numericError(for: "count", text: "1.5", in: numericBatch) != nil
                    && ACPStartupFallback.shouldUseHeadless(sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: nil)
                    && ACPStartupFallback.shouldUseHeadless(sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .startup("x"))
                    && !ACPStartupFallback.shouldUseHeadless(sawPromptSent: true, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .startup("x"))
                    && !ACPStartupFallback.shouldUseHeadless(sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .protocolMismatch("x"))
                    && !ACPStartupFallback.shouldUseHeadless(sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .authRequired("x"))
                    && !ACPStartupFallback.shouldUseHeadless(sawPromptSent: false, cancelled: false, askedQuestion: true, alreadyFellBack: false, failure: nil)
                    && !ACPStartupFallback.shouldUseHeadless(sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: true, failure: nil)
                    && capabilities.keys.sorted() == ["elicitation"]
                    && elicitation.keys.sorted() == ["form"]
                    && form.isEmpty
                    && !initializeText.lowercased().contains("url")
            },
            check(L("Notificaciones: solo final completo", "Notifications: full completion only")) {
                let source = CompletionSource.openCode(sessionID: "ses_notify")
                var gate = CompletionNotificationGate(source: source)
                let key = CompletionTurnKey.openCode(sessionID: "ses_notify", turnToken: 1)
                _ = gate.apply(.mainRunStarted(turnKey: key))
                let subagent = gate.apply(.subagentStarted(turnKey: key, id: "child"))
                let subagentEnd = gate.apply(.subagentFinished(turnKey: key, id: "child"))
                let intermediate = gate.apply(.mainIntermediateTaskEnded(turnKey: key))
                let woke = gate.apply(.parentWoke(turnKey: key))
                let asked = gate.apply(.questionAsked(turnKey: key, batchID: "b1"))
                let blocked = gate.apply(.mainFinalCompleted(
                    turnKey: key,
                    outcome: .completed,
                    finalAnswerSettled: true
                ))
                let settled = gate.apply(.questionSettled(turnKey: key, batchID: "b1"))
                let final = gate.apply(.mainFinalCompleted(
                    turnKey: key,
                    outcome: .completed,
                    finalAnswerSettled: true
                ))
                let duplicate = gate.apply(.mainFinalCompleted(
                    turnKey: key,
                    outcome: .completed,
                    finalAnswerSettled: true
                ))
                return !subagent.shouldNotify
                    && subagent.suppression == .subagentActive
                    && !subagentEnd.shouldNotify
                    && subagentEnd.suppression == .awaitingWake
                    && !intermediate.shouldNotify
                    && intermediate.suppression == .intermediate
                    && !woke.shouldNotify
                    && woke.suppression == .intermediate
                    && !asked.shouldNotify
                    && asked.suppression == .pendingQuestion
                    && !blocked.shouldNotify
                    && blocked.suppression == .pendingQuestion
                    && !settled.shouldNotify
                    && settled.suppression == .intermediate
                    && final.shouldNotify
                    && final.suppression == nil
                    && !duplicate.shouldNotify
                    && duplicate.suppression == .duplicate
                    && gate.notifiedTurnKeys == [key]
                    && !gate.hasPendingWork
            },
            check(L("Notificaciones: chat local y preguntas de arneses", "Notifications: local chat and harness questions")) {
                let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
                let connectionID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
                let source = CompletionSource.localModel(conversationID: conversationID)
                let key = CompletionTurnKey.localModel(conversationID: conversationID, turnToken: 1)
                var gate = CompletionNotificationGate(source: source)
                _ = gate.apply(.mainRunStarted(turnKey: key))
                let final = gate.apply(.mainFinalCompleted(
                    turnKey: key,
                    outcome: .completed,
                    finalAnswerSettled: true
                ))
                let duplicate = gate.apply(.mainFinalCompleted(
                    turnKey: key,
                    outcome: .completed,
                    finalAnswerSettled: true
                ))
                var failedGate = CompletionNotificationGate(source: source)
                let failedKey = CompletionTurnKey.localModel(conversationID: conversationID, turnToken: 2)
                _ = failedGate.apply(.mainRunStarted(turnKey: failedKey))
                let failed = failedGate.apply(.mainFailed(turnKey: failedKey))
                let notice = HarnessQuestionNotice(
                    conversationID: conversationID,
                    connectionID: connectionID,
                    title: "Refactor",
                    header: "¿Seguir?",
                    question: "¿Sigo con el refactor?"
                )
                let body = HarnessQuestionAlerts.body(notice)
                return source.notificationKey == "local-00000000-0000-0000-0000-000000000001"
                    && final.shouldNotify
                    && !duplicate.shouldNotify
                    && duplicate.suppression == .duplicate
                    && !failed.shouldNotify
                    && HarnessQuestionAlerts.title(notice) == L("Pregunta · Refactor", "Question · Refactor")
                    && HarnessQuestionAlerts.notificationID(forKey: "harness-x")
                        == "opencode.turn.question.harness-x"
                    && body.contains("¿Sigo con el refactor?")
            },
            check(L("Preguntas de OpenCode", "OpenCode questions")) {
                let value: JSONValue = .object(["sessionID": .string("s"), "id": .string("frm_1"),
                    "title": .string("Questions"), "fields": .array([.object([
                        "key": .string("q0"), "type": .string("string")
                    ])])])
                let form = SessionQuestionForm(value, sessionID: "s")
                return form?.reply(selected: [:], text: ["q0": "ok"])?["answer"]?["q0"]?.stringValue == "ok"
            },
            check(L("Permisos: aviso, decisión y respuesta", "Permissions: alert, decision and reply")) {
                var store = PermissionAlertStore()
                let alert = PendingPermissionAlert(
                    id: "perm_1",
                    sessionID: "ses_1",
                    action: "bash",
                    resources: ["rm -rf build"],
                    message: "¿Permitir?",
                    chatTitle: "Refactor",
                    serverName: "Mac"
                )
                store.add(alert)
                guard !store.add(alert), store.alert(id: "perm_1") != nil else { return false }

                guard PermissionAlerts.requestID(fromNotificationID: alert.notificationID) == "perm_1",
                      PermissionDecision(actionID: PermissionDecision.always.actionID) == .always,
                      PermissionDecision(actionID: "otra.cosa") == nil
                else {
                    return false
                }

                let body = PermissionAlerts.body(alert)
                guard body.contains("bash"), body.contains("rm -rf build"), body.contains("Refactor")
                else {
                    return false
                }

                let decoded = PermissionAlertStore.decode(store.encoded())
                guard decoded == store else { return false }

                store.remove(id: "perm_1")
                return store.isEmpty
            },
            check(L("Pestaña de chat: ida y vuelta", "Chat tab: round trip")) {
                try roundTrip(Tab.chat(sessionID: "ses_1"))
            },
            check(L("Pestaña de terminal: ida y vuelta", "Terminal tab: round trip")) {
                try roundTrip(Tab.terminal(ptyID: "pty_1", cwd: "/tmp"))
            },
            check(L("Pestaña de navegador: ida y vuelta", "Browser tab: round trip")) {
                try roundTrip(Tab.browser(url: "http://0.0.0.0:3000", title: "REST"))
            },
            check(L("Pestaña de archivo: ida y vuelta", "File tab: round trip")) {
                try roundTrip(Tab.file(path: "Sources/App.swift", directory: "/Users/ana/proyecto"))
            },
            check(L("Archivo: hijo directo de la ruta", "File: direct child of the path")) {
                FileEntry(path: "Sources/App.swift", isDirectory: false).isChild(of: "Sources")
                    && !FileEntry(path: "Sources/Deep/App.swift", isDirectory: false).isChild(of: "Sources")
                    && FileEntry(path: "README.md", isDirectory: false).isChild(of: "")
            },
            check(L("Espacio de trabajo: orden conservado", "Workspace: order preserved")) {
                let state = WorkspaceState(
                    tabs: [
                        TabItem(tab: .chat(sessionID: "a")),
                        TabItem(tab: .terminal(ptyID: "b", cwd: "/tmp")),
                        TabItem(tab: .browser(url: "http://x", title: "x"))
                    ],
                    activeTabID: nil
                )
                let data = try JSONEncoder().encode(state)
                let decoded = try JSONDecoder().decode(WorkspaceState.self, from: data)
                return decoded.tabs.map(\.tab) == state.tabs.map(\.tab)
            },
            check(L("Espacio de trabajo: sin pestaña repetida al dividir", "Workspace: no repeated tab when splitting")) {
                let item = TabItem(tab: .chat(sessionID: "a"))
                let state = WorkspaceState(
                    tabs: [item],
                    activeTabID: item.id,
                    splitTabID: item.id
                ).normalized()
                return state.activeTabID == item.id && state.splitTabID == nil
            },
            check(L("Pestañas: al girar a vertical solo una", "Tabs: only one when rotating to portrait")) {
                LayoutMode.resolve(width: 678, height: 466, compactWidth: true) == .folded
                    && LayoutMode.resolve(width: 669, height: 951, compactWidth: false) != .open
                    && LayoutMode.resolve(width: 951, height: 669, compactWidth: false) == .open
            },
            check(L("Evento: sessionID directo en data", "Event: sessionID directly in data")) {
                route("""
                {"type":"session.idle","data":{"sessionID":"ses_9"}}
                """) == "ses_9"
            },
            check(L("Evento: sessionID en info.id", "Event: sessionID in info.id")) {
                route("""
                {"type":"session.created","data":{"info":{"id":"ses_8"}}}
                """) == "ses_8"
            },
            check(L("Evento: sessionID anidado en session.id", "Event: sessionID nested in session.id")) {
                route("""
                {"type":"session.status","data":{"session":{"id":"ses_7"}}}
                """) == "ses_7"
            },
            check(L("Evento desconocido: se descarta", "Unknown event: discarded")) {
                ServerEvent(json: #"{"data":{}}"#) == nil
            },
            check(L("Flujo SSE: cada evento acaba en su línea en blanco", "SSE stream: each event ends on its blank line")) {
                let text = """
                : keepalive
                event: session.text.delta
                data: {"type":"session.text.delta","data":{"sessionID":"s","delta":"hola"}}

                data: {"type":"session.idle","data":{"sessionID":"s"}}

                """
                var parser = SSEParser()
                var events: [ServerEvent] = []
                for byte in text.utf8 {
                    if let message = parser.consume(byte),
                       let event = ServerEvent(sse: message) {
                        events.append(event)
                    }
                }
                if let message = parser.finish(), let event = ServerEvent(sse: message) {
                    events.append(event)
                }
                return events.map(\.type) == ["session.text.delta", "session.idle"]
                    && events.last?.sessionID == "s"
            },
            check(L("Subagente: termina con su padre, no antes", "Subagent: ends with its parent, not before")) {
                var tracker = SubagentTracker()
                guard let child = ServerEvent(json: """
                {"type":"session.created","data":{"sessionID":"ses_hijo","parentID":"ses_padre"}}
                """) else { return false }
                guard tracker.apply(child) == .started("ses_hijo") else { return false }

                guard let childEnd = ServerEvent(json: """
                {"type":"session.execution.succeeded","data":{"sessionID":"ses_hijo"}}
                """) else { return false }
                guard tracker.apply(childEnd) == .finished("ses_hijo") else { return false }

                return tracker.ancestors(of: "ses_hijo") == ["ses_padre"]
                    && tracker.runningDescendants(of: "ses_padre").isEmpty
            },
            check(L("Subagente: al acabar no acaba el turno del agente", "Subagent: ending it does not end the agent's turn")) {
                var gate = TurnGate()
                gate.parentStarted()
                gate.subagentStarted("ses_hijo")
                gate.subagentFinished("ses_hijo")
                guard gate.held, gate.awaitingWake, !gate.parentEnded() else { return false }

                gate.reportArrived()
                guard !gate.held else { return false }

                gate.parentStarted()
                return gate.parentEnded()
            },
            check(L("Subagente: su informe no cierra el turno antes de la respuesta final", "Subagent: its report does not close the turn before the final answer")) {
                let messages = ChatMessageParser.messages(from: [
                    JSONValue.parse(Data(#"{"id":"u","type":"user","text":"revisa","time":{"created":1}}"#.utf8)),
                    JSONValue.parse(Data(#"{"id":"a1","type":"assistant","time":{"created":2,"completed":3},"content":[{"type":"text","text":"voy"}]}"#.utf8)),
                    JSONValue.parse(Data(#"{"id":"s","type":"synthetic","time":{"created":4},"text":"<background-result kind=\"subagent\">listo</background-result>"}"#.utf8))
                ].compactMap { $0 })
                guard let last = messages.last else { return false }
                return last.isSynthetic
                    && ChatRunState.hasSubagentReport(messages)
                    && !ChatRunState.isFinished(messages)
                    && !ChatRunState.hasFinalAnswerAfterReport(messages)
            },
            check(L("Demo: servidor integrado con proyecto y chat de ejemplo", "Demo: built-in server with a sample project and chat")) {
                guard let root = DemoServer.listing(folder: "", in: DemoServer.projectDirectory),
                      let source = DemoServer.file(path: "QuackCode/Files/FilePane.swift", in: DemoServer.projectDirectory),
                      let readme = DemoServer.file(path: "README.md", in: DemoServer.projectDirectory)
                else {
                    return false
                }

                let messages = DemoServer.seedMessages(for: DemoServer.welcomeSessionID)
                let data = try JSONSerialization.data(withJSONObject: ["data": messages])
                let parsed = ChatMessageParser.messages(from: data)

                return root.contains { $0.name == "README.md" && !$0.isDirectory }
                    && root.contains { $0.name == "QuackCode" && $0.isDirectory }
                    && source.contains("UIPasteboard.general.string = document.text")
                    && !readme.isEmpty
                    && ChatRunState.isFinished(parsed)
                    && ChatRunState.hasResult(parsed)
                    && parsed.last?.blocks.contains { $0.kind == .tool } == true
                    && DemoWebSocket.acceptKey(for: "dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
            },
            check(L("Tecla Ctrl+C", "Ctrl+C key")) {
                TerminalKeyTable.sequence(for: TerminalKeyChord(key: "c", control: true)) == "\u{03}"
            },
            check(L("Terminal: shell de la cuenta, HOME y perfiles", "Terminal: account shell, HOME and profiles")) {
                // The server's `$SHELL`, `USER` and `HOME` are not always the
                // account's; bash's login shell never reads `~/.bashrc`, and
                // the server appends a `-l` that takes `$0`.
                let payload = OpenCodeClient.persistentPTYPayload(directory: "/tmp", title: "Terminal")
                let script = PtyLaunch.bootstrap
                return payload["command"] as? String == "/bin/sh"
                    && (payload["args"] as? [String]) == PtyLaunch.args
                    && (payload["env"] as? [String: String]) == [:]
                    && script.contains("id -un")
                    && script.contains("getent passwd")
                    && script.contains("id -P")
                    && script.contains("dscl")
                    && script.contains("export HOME")
                    && script.contains("exec \"$shell\" -l -i")
                    && script.contains("exec \\\"$shell\\\" -i")
                    && !script.contains("$0")
                    && !script.contains("/bin/zsh")
            },
            check(L("Terminal: diagnóstico copiable", "Terminal: copyable diagnostic")) {
                let command = PtyLaunch.diagnosticCommand
                return command.contains("hostname")
                    && command.contains("whoami")
                    && command.contains("command -v strata")
                    && command.contains("TERM=$TERM")
            },
            check(L("Tecla Ctrl+D", "Ctrl+D key")) {
                TerminalKeyTable.sequence(for: TerminalKeyChord(key: "d", control: true)) == "\u{04}"
            },
            check(L("Atajo Cmd+K", "Cmd+K shortcut")) {
                TerminalKeyTable.sequence(for: TerminalKeyChord(key: "k", command: true)) == "\u{0C}"
            },
            check(L("Tecla sin tabla: no se envía", "Key without table: not sent")) {
                TerminalKeyTable.sequence(for: TerminalKeyChord(key: "q", option: true)) == nil
            },
            check(L("Teclado propio: letra y Shift", "Own keyboard: letter and Shift")) {
                TerminalKeyTable.keyboardSequence(for: TerminalKeyChord(key: "a")) == "a"
                    && TerminalKeyTable.keyboardSequence(for: TerminalKeyChord(key: "1", shift: true)) == "!"
            },
            check(L("Teclado propio: ⌥ y ⌘ son meta", "Own keyboard: ⌥ and ⌘ are meta")) {
                TerminalKeyTable.keyboardSequence(for: TerminalKeyChord(key: "b", option: true)) == "\u{1B}b"
                    && TerminalKeyTable.keyboardSequence(for: TerminalKeyChord(key: "b", command: true)) == "\u{1B}b"
            },
            check(L("Teclado propio: ⌘K limpia la pantalla", "Own keyboard: ⌘K clears the screen")) {
                TerminalKeyTable.keyboardSequence(for: TerminalKeyChord(key: "k", command: true)) == "\u{0C}"
            },
            check(L("Teclado propio: F1 y flechas", "Own keyboard: F1 and arrows")) {
                TerminalKeyTable.keyboardSequence(for: TerminalKeyChord(key: "f1")) == "\u{1B}OP"
                    && TerminalKeyTable.keyboardSequence(for: TerminalKeyChord(key: "up")) == "\u{1B}[A"
            },
            check(L("Teclado del terminal: ocultar deja la barra, no el completo", "Terminal keyboard: hiding leaves the bar, not the full one")) {
                var state = TerminalKeyboardState()
                _ = state.showSystemKeyboard()
                state.systemKeyboardShowed()
                state.systemKeyboardHid()
                let action = state.toggleKeyboardButton(visible: true)
                return action == .dismissSystem && !state.showsOwn && !state.isVisible
            },
            check(L("Teclado del terminal: el botón muestra el de Apple", "Terminal keyboard: the button shows Apple's")) {
                var state = TerminalKeyboardState()
                let action = state.toggleKeyboardButton(visible: false)
                state.systemKeyboardShowed()
                return action == .focusTerminal && state.showsSystem && !state.showsOwn
            },
            check(L("Teclado del terminal: el propio sin el de Apple", "Terminal keyboard: the own one without Apple's")) {
                var state = TerminalKeyboardState()
                let action = state.setOwnKeyboard(true)
                let allows = state.allowsSystemKeyboard
                state.systemKeyboardShowed()
                return action == .none && !allows && state.showsSystem && !state.showsOwn
            },
            check(L("Navegador añade http://", "Browser adds http://")) {
                BrowserURL.normalize("0.0.0.0:3000")?.scheme == "http"
            },
            check(L("Navegador rechaza ftp", "Browser rejects ftp")) {
                BrowserURL.normalize("ftp://0.0.0.0") == nil
            },
            check(L("Navegador: enlace reutiliza la pestaña exacta", "Browser: link reuses the exact tab")) {
                let page = TabItem(tab: .browser(url: "https://mac.ts.net/docs", title: "Docs"))
                let other = TabItem(tab: .browser(url: "https://mac.ts.net/other", title: "Other"))
                let tabs = [other, page]
                return BrowserTabMatcher.exactTabID(for: "https://mac.ts.net/docs", in: tabs) == page.id
                    && BrowserTabMatcher.exactTabID(for: "https://mac.ts.net/settings", in: tabs) == nil
            },
            check(L("Mensaje de usuario", "User message")) {
                let data = Data("""
                {"data":[{"id":"m1","type":"user","text":"hola"}]}
                """.utf8)
                let messages = ChatMessageParser.messages(from: data)
                return messages.count == 1 && messages[0].text == "hola"
            },
            check(L("Mensaje del agente por partes", "Agent message in parts")) {
                let data = Data("""
                {"data":[{"id":"m2","type":"assistant","content":[{"type":"text","text":"uno"},{"type":"text","text":"dos"}]}]}
                """.utf8)
                let messages = ChatMessageParser.messages(from: data)
                return messages.count == 1 && messages[0].text == "uno\n\ndos"
            },
            check(L("El prompt va antes que la respuesta", "The prompt comes before the answer")) {
                let data = Data("""
                {"data":[
                  {"id":"a","type":"assistant","content":[{"type":"text","text":"listo"}],"time":{"created":2000}},
                  {"id":"u","type":"user","text":"hazlo","time":{"created":2000}}
                ]}
                """.utf8)
                return ChatMessageParser.messages(from: data).map(\.role) == [.user, .assistant]
            },
            check(L("El proceso del agente va en bloques", "The agent process goes in blocks")) {
                let data = Data("""
                {"data":[{"id":"m","type":"assistant","time":{"completed":2},"content":[
                  {"type":"tool","tool":"bash","state":{"status":"completed","input":{"command":"ls"}}},
                  {"type":"text","text":"hecho"}
                ]}]}
                """.utf8)
                guard let message = ChatMessageParser.messages(from: data).first else { return false }
                return message.steps.count == 1
                    && message.blocks.first?.title == "bash"
                    && message.answer == "hecho"
            },
            check(L("El hilo dice cuándo terminó el turno", "The thread says when the turn ended")) {
                let finished = Data("""
                {"data":[
                  {"id":"u","type":"user","text":"hazlo","time":{"created":1}},
                  {"id":"a","type":"assistant","content":[{"type":"text","text":"listo"}],"time":{"created":2,"completed":3}}
                ]}
                """.utf8)
                let running = Data("""
                {"data":[
                  {"id":"u","type":"user","text":"hazlo","time":{"created":1}},
                  {"id":"a","type":"assistant","content":[{"type":"text","text":"voy"}],"time":{"created":2}}
                ]}
                """.utf8)
                return ChatRunState.isFinished(ChatMessageParser.messages(from: finished))
                    && !ChatRunState.isFinished(ChatMessageParser.messages(from: running))
            },
            check(L("El hilo no da el turno por terminado sin respuesta", "The thread does not end the turn without an answer")) {
                let prompt = Data("""
                {"data":[{"id":"u","type":"user","text":"hazlo","time":{"created":1}}]}
                """.utf8)
                let empty = Data("""
                {"data":[
                  {"id":"u","type":"user","text":"hazlo","time":{"created":1}},
                  {"id":"a","type":"assistant","content":[],"time":{"created":2,"completed":3}}
                ]}
                """.utf8)
                return !ChatRunState.isFinished(ChatMessageParser.messages(from: prompt))
                    && !ChatRunState.isFinished(ChatMessageParser.messages(from: empty))
            },
            check(L("La respuesta del flujo llega al hilo al terminar el turno", "The stream answer reaches the thread when the turn ends")) {
                let server = ChatMessageParser.messages(from: Data("""
                {"data":[{"id":"u","type":"user","text":"hazlo","time":{"created":1}}]}
                """.utf8))
                let live = [LivePart(id: "a-text-0", kind: .text, text: "listo")]

                let merged = ChatOverlay.merge(
                    server,
                    live: live,
                    active: false,
                    messageID: "a"
                )
                return merged.count == 2
                    && merged.last?.role == .assistant
                    && merged.last?.answer == "listo"
            },
            check(L("La respuesta del hilo manda sobre el flujo", "The thread's answer rules over the stream")) {
                let server = ChatMessageParser.messages(from: Data("""
                {"data":[
                  {"id":"u","type":"user","text":"hazlo","time":{"created":1}},
                  {"id":"a","type":"assistant","content":[{"type":"text","text":"listo"}],"time":{"created":2,"completed":3}}
                ]}
                """.utf8))
                let live = [LivePart(id: "a-text-0", kind: .text, text: "listo de más")]

                let merged = ChatOverlay.merge(
                    server,
                    live: live,
                    active: false,
                    messageID: "a"
                )
                return merged == server
            },
            check(L("Modelo: variantes y proveedor", "Model: variants and provider")) {
                let value = JSONValue.parse(Data("""
                {"id":"claude-sonnet-4","modelID":"sonnet","providerID":"anthropic","name":"Claude Sonnet 4","variants":[{"id":"low"},{"id":"high"}],"status":"active","enabled":true}
                """.utf8))
                guard let model = value.flatMap(ModelInfo.parse) else { return false }
                return model.id == "claude-sonnet-4"
                    && model.providerID == "anthropic"
                    && model.name == "Claude Sonnet 4"
                    && model.variants == ["low", "high"]
                    && model.isAvailable
            },
            check(L("Agente: los subagentes se listan aparte", "Agent: subagents are listed separately")) {
                let primary = JSONValue.parse(Data("""
                {"id":"build","name":"build","mode":"primary","hidden":false}
                """.utf8)).flatMap(AgentInfo.parse)
                let sub = JSONValue.parse(Data("""
                {"id":"explore","name":"explore","mode":"subagent","hidden":false}
                """.utf8)).flatMap(AgentInfo.parse)
                let hidden = JSONValue.parse(Data("""
                {"id":"title","mode":"primary","hidden":true}
                """.utf8)).flatMap(AgentInfo.parse)
                return primary?.isSelectable == true
                    && primary?.isVisible == true
                    && sub?.isSelectable == false
                    && sub?.isVisible == true
                    && hidden?.isSelectable == false
                    && hidden?.isVisible == false
            },
            check(L("Agente: la lista se lee en cualquier respuesta", "Agent: the list is read in any response")) {
                let wrapped = JSONValue.parse(Data("""
                {"location":{"directory":"/tmp"},"data":[{"id":"build","mode":"primary"}]}
                """.utf8)).map(OpenCodeClient.agentList)
                let plain = JSONValue.parse(Data("""
                {"agents":[{"id":"reviewer","mode":"primary"}]}
                """.utf8)).map(OpenCodeClient.agentList)
                return wrapped?.map(\.id) == ["build"] && plain?.map(\.id) == ["reviewer"]
            },
            check(L("Comando de barra: nombre y descripción", "Slash command: name and description")) {
                let value = JSONValue.parse(Data("""
                {"name":"/init","description":"Crea AGENTS.md"}
                """.utf8))
                guard let command = value.flatMap(SlashCommand.parse) else { return false }
                return command.name == "init"
                    && command.description == "Crea AGENTS.md"
                    && command.displayName == "/init"
            },
            check(L("Comando de barra: se reconoce en el compositor", "Slash command: recognised in the composer")) {
                let commands = [SlashCommand(name: "init", description: nil)]
                return SlashCommand.match(draft: "/init ahora", commands: commands)?.name == "init"
                    && SlashCommand.match(draft: "  /INIT", commands: commands)?.name == "init"
                    && SlashCommand.match(draft: "/iniciar", commands: commands) == nil
                    && SlashCommand.match(draft: "hola /init", commands: commands) == nil
            },
            check(L("Sesión: agente y modelo elegidos", "Session: chosen agent and model")) {
                let value = JSONValue.parse(Data("""
                {"id":"ses_1","agent":"plan","model":{"id":"gpt-5","providerID":"openai","variant":"high"}}
                """.utf8))
                guard let session = value.flatMap(ServerSession.parse) else { return false }
                return session.selection.agent == "plan"
                    && session.selection.model?.id == "gpt-5"
                    && session.selection.model?.variant == "high"
            },
            check(L("Permiso: la respuesta viaja como decision", "Permission: reply travels as decision")) {
                let data = try JSONValue.data(from: ["decision": "once"])
                let json = JSONValue.parse(data)
                return json?["decision"]?.stringValue == "once" && json?["reply"] == nil
            },
            check(L("Fichero grande: troceado por debajo de 300 ms", "Large file: split under 300 ms")) {
                let text = String(repeating: "línea de código con palabras\n", count: 12_000)
                let started = Date()
                let table = TextLayout.table(text, limit: 4000)
                let elapsed = Date().timeIntervalSince(started)
                return table.totalLines == 12_001
                    && table.lines.count == 4000
                    && table.truncated
                    && table.numbers.hasPrefix("   1")
                    && elapsed < 0.3
            },
            check(L("Números de línea: alineados y sin recorte", "Line numbers: aligned and not clipped")) {
                let column = TextLayout.numberColumn(upTo: 9)
                let wide = TextLayout.numberColumn(upTo: 120)
                return column.components(separatedBy: "\n").count == 9
                    && wide.components(separatedBy: "\n").count == 120
                    && wide.hasPrefix("  1\n  2")
                    && TextLayout.gutterWidth(for: 120) > TextLayout.gutterWidth(for: 9)
            },
            check(L("QR: enlace opencode://pair", "QR: opencode://pair link")) {
                let pairing = ServerPairing.parse("opencode://pair?url=http%3A%2F%2F0.0.0.0%3A4096&password=secreto")
                return pairing?.baseURL == "http://0.0.0.0:4096" && pairing?.password == "secreto"
            },
            check(L("QR: enlace /auth/connect con su código", "QR: /auth/connect link with its code")) {
                let link = "https://spark-d645.tail1c8043.ts.net/auth/connect/KuWXvK3pq2G1qGxiaEoq3g"
                let pairing = ServerPairing.parse(link)
                return pairing?.baseURL == "https://spark-d645.tail1c8043.ts.net"
                    && pairing?.connectURL == link
                    && pairing?.hasConnectCode == true
            },
            check(L("QR: /auth/connect sin código se descarta", "QR: /auth/connect without code is rejected")) {
                ServerPairing.parse("https://spark-d645.tail1c8043.ts.net/auth/connect/") == nil
            },
            check(L("QR: JSON con usuario y contraseña", "QR: JSON with user and password")) {
                let pairing = ServerPairing.parse(#"{"url":"https://mac.local:4096","user":"ana","password":"x"}"#)
                return pairing?.baseURL == "https://mac.local:4096" && pairing?.username == "ana"
            },
            check(L("QR: solo la dirección", "QR: address only")) {
                ServerPairing.parse("0.0.0.0:4096")?.baseURL == "http://0.0.0.0:4096"
            },
            check(L("QR: texto de opencode serve", "QR: opencode serve text")) {
                ServerPairing.parse("Listening on http://127.0.0.1:4096")?.baseURL == "http://127.0.0.1:4096"
            },
            check(L("QR: texto ajeno se descarta", "QR: unrelated text is rejected")) {
                ServerPairing.parse("hola, esto no es un servidor") == nil
            },
            check(L("QR: el enlace para compartir vuelve idéntico", "QR: shared link round-trips")) {
                let original = ServerPairing(
                    baseURL: "http://10.0.0.2:4096",
                    username: "ana",
                    password: "a b&c",
                    directory: "/Users/ana/proyecto",
                    name: "Mac"
                )
                return ServerPairing.parse(original.encoded) == original
            },
            check(L("Dirección de servidor: sin barra final", "Server address: no trailing slash")) {
                ServerPairing.normalizedBaseURL("http://10.0.0.2:4096/") == "http://10.0.0.2:4096"
            },
            check(L("Dirección de servidor: rechaza ftp", "Server address: rejects ftp")) {
                ServerPairing.normalizedBaseURL("ftp://10.0.0.2") == nil
            },
            check(L("Navegador: host con puerto sin esquema", "Browser: host with port without scheme")) {
                BrowserURL.normalize("localhost:3000")?.absoluteString == "http://localhost:3000"
            },
            check(L("Servidores guardados: ida y vuelta", "Saved servers: round trip")) {
                let bookmark = ServerBookmark(name: "Mac", baseURL: "http://10.0.0.2:4096")
                let data = try JSONEncoder().encode([bookmark])
                let decoded = try JSONDecoder().decode([ServerBookmark].self, from: data)
                return decoded == [bookmark]
            },
            check(L("Tailscale: dirección 100.x reconocida", "Tailscale: 100.x address recognised")) {
                TailscaleStatus.isTailscaleAddress("100.101.102.103")
                    && !TailscaleStatus.isTailscaleAddress("100.128.0.1")
                    && !TailscaleStatus.isTailscaleAddress("0.0.0.0")
            },
            check(L("Tailscale: dirección IPv6 reconocida", "Tailscale: IPv6 address recognised")) {
                TailscaleStatus.isTailscaleAddress("fd7a:115c:a1e0::1")
                    && !TailscaleStatus.isTailscaleAddress("fd00::1")
            },
            check(L("Tailscale: nombre MagicDNS reconocido", "Tailscale: MagicDNS name recognised")) {
                TailscaleStatus.isTailscaleHost("mac.tailnet.ts.net")
                    && !TailscaleStatus.isTailscaleHost("mac.local")
            },
            check(L("Clave y contraseña sin cifrar solo fuera de Tailscale", "Key and password unencrypted only outside Tailscale")) {
                LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "http://192.168.1.198:8000", hasKey: true)
                    && !LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "http://100.117.3.125:8000", hasKey: true)
                    && !LocalEndpointSecurity.sendsKeyUnencrypted(
                        baseURL: "http://spark-d645.tail1c8043.ts.net:8000",
                        hasKey: true
                    )
                    && !ConnectionSettings(baseURL: "http://100.117.3.125:4096").sendsPasswordUnencrypted("secreto")
                    && !GitTokenSecurity.sendsTokenUnencrypted(
                        baseURL: "http://spark-d645.tail1c8043.ts.net",
                        hasToken: true
                    )
            },
            check(L("Terminal: PTY persistente por su id", "Terminal: persistent PTY by its id")) {
                PtyInfo.parse(JSONValue.parse(Data("""
                {"id":"pty_persistent_123","title":"t","cwd":"/tmp","status":"running","exitCode":0}
                """.utf8))!)?.backend == .persistent
                    && TerminalBackend.detect(ptyID: "pty_2094") == .classic
            },
            check(L("Terminal SSH directa: IP, usuario y puerto", "Direct SSH terminal: IP, user and port")) {
                guard case .success(let profile) = SSHProfile.parse(
                    host: "0.0.0.0",
                    port: "2222",
                    username: "usuario"
                ), case .failure(.invalidPort) = SSHProfile.parse(
                    host: "0.0.0.0",
                    port: "0",
                    username: "usuario"
                ) else {
                    return false
                }
                return profile.displayName == "usuario@0.0.0.0:2222"
                    && profile.port == 2222
                    && Tab.ssh(profile: profile).sshProfile == profile
            },
            check(L("Chat: el lector manda al tocar y «Nuevos pasos» vuelve", "Chat: the reader owns the scroll on touch and “New steps” returns")) {
                var policy = ChatScrollPolicy()
                guard policy.followsLatest else { return false }
                policy.userTouched()
                policy.contentChanged()
                guard !policy.followsLatest, policy.hasNewWhilePaused else { return false }
                policy.userLetGo(atBottom: true)
                guard policy.followsLatest, !policy.hasNewWhilePaused else { return false }
                policy.userTouched()
                policy.contentChanged()
                policy.resume()
                return policy.followsLatest && !policy.hasNewWhilePaused
            },
            check(L("Chat: al volver a la pestaña conserva la posición", "Chat: returning to the tab keeps the position")) {
                var memory = ChatScrollMemory()
                guard memory.restorePointY == nil else { return false }
                memory.remember(followsEnd: false, pointY: 240)
                guard memory.restorePointY == 240 else { return false }
                memory.remember(followsEnd: true, pointY: 800)
                return memory.restorePointY == nil
            },
            check(L("Chat: un desplazamiento más allá del final se repara", "Chat: a scroll past the end is repaired")) {
                let atEnd = ChatScrollMetrics(
                    contentHeight: 1000,
                    containerHeight: 500,
                    contentOffsetY: 500,
                    topInset: 0,
                    bottomInset: 0,
                    visibleMaxY: 1000
                )
                let pastEnd = ChatScrollMetrics(
                    contentHeight: 300,
                    containerHeight: 500,
                    contentOffsetY: 500,
                    topInset: 0,
                    bottomInset: 0,
                    visibleMaxY: 1000
                )
                let portrait = ChatScrollMetrics(
                    contentHeight: 1000,
                    containerHeight: 500,
                    contentOffsetY: 200,
                    topInset: 0,
                    bottomInset: 0,
                    visibleMaxY: 700,
                    containerWidth: 390
                )
                let landscape = ChatScrollMetrics(
                    contentHeight: 700,
                    containerHeight: 390,
                    contentOffsetY: 200,
                    topInset: 0,
                    bottomInset: 0,
                    visibleMaxY: 590,
                    containerWidth: 844
                )
                return atEnd.isAtBottom && !atEnd.isPastBottom
                    && pastEnd.isPastBottom && pastEnd.changedSize(from: atEnd)
                    && portrait.changedWidth(from: landscape)
                    && landscape.changedWidth(from: portrait)
                    && !portrait.changedWidth(from: portrait)
            },
            check(L("Terminal: frame «attached» con cursor", "Terminal: “attached” frame with cursor")) {
                let control = PtyControl.parse("""
                {"type":"attached","info":{"id":"pty_persistent_1","title":"x","cwd":"/tmp","status":"running"},"replay":{"requestedOffset":0,"availableOffset":0,"endOffset":80,"truncated":false}}
                """)
                guard case .attached(let info, let endOffset) = control else { return false }
                return info?.id == "pty_persistent_1" && endOffset == 80
            },
            check(L("Terminal: frame «exited» con código", "Terminal: “exited” frame with code")) {
                PtyControl.parse(#"{"type":"exited","exitCode":2,"finalOffset":118}"#) == .exited(2)
            },
            check(L("Terminal: frame de control desconocido", "Terminal: unknown control frame")) {
                PtyControl.parse(#"{"type":"controller_changed","generation":3}"#) == .unknown("controller_changed")
            },
            check(L("Sesión: la de terminal se marca aparte", "Session: terminal host is marked apart")) {
                let value = JSONValue.parse(Data("""
                {"id":"ses_1","title":"Terminal","metadata":{"app":"opencode-ios","kind":"terminal"}}
                """.utf8))
                let chat = JSONValue.parse(Data("""
                {"id":"ses_2","title":"Chat"}
                """.utf8))
                return value.flatMap(ServerSession.parse)?.isTerminalHost == true
                    && chat.flatMap(ServerSession.parse)?.isTerminalHost == false
            },
            check(L("Árbol: raíz absoluta y sin barra final", "Tree: absolute root without trailing slash")) {
                FilesTreeModel.absolute("") == "/"
                    && FilesTreeModel.absolute("/home/ana/proyecto/") == "/home/ana/proyecto"
                    && FilesTreeModel.absolute("home/ana") == "/home/ana"
            },
            check(L("Árbol: clave relativa a la raíz", "Tree: key relative to the root")) {
                FilesTreeModel.key("/config/agents/") == "config/agents"
                    && FilesTreeModel.key("config") == "config"
                    && FilesTreeModel.key("/") == ""
            },
            check(L("Árbol: una entrada anidada cuelga de su carpeta", "Tree: a nested entry hangs from its folder")) {
                let entry = FileEntry(path: "config/agents/builder.md", isDirectory: false)
                return entry.isChild(of: "config/agents")
                    && !entry.isChild(of: "config")
                    && entry.name == "builder.md"
            },
            check(L("Compactación: se ve en marcha y dice por qué falla", "Compaction: shown running and says why it fails")) {
                let running = Data("""
                {"data":[
                  {"id":"u","type":"user","text":"compacta","time":{"created":1}},
                  {"id":"c","type":"compaction","status":"running","reason":"manual","summary":"","time":{"created":2}}
                ]}
                """.utf8)
                let failed = Data("""
                {"data":[{"id":"c","type":"compaction","status":"failed","reason":"manual","error":{"type":"provider","message":"sin cuota"},"time":{"created":2}}]}
                """.utf8)
                let messages = ChatMessageParser.messages(from: running)
                let broken = ChatMessageParser.messages(from: failed)
                return messages.last?.compaction == .running
                    && !ChatRunState.isFinished(messages)
                    && broken.first?.compaction == .failed("sin cuota")
            },
            check(L("/compact: el cuerpo solo lleva delivery", "/compact: body carries only delivery")) {
                let data = try JSONValue.data(from: OpenCodeClient.compactPayload())
                return JSONValue.parse(data)?["delivery"]?.stringValue == "steer"
                    && JSONValue.parse(data)?["steer"] == nil
            },
            check(L("Contexto: tokens del último turno", "Context: tokens of the last turn")) {
                let data = Data("""
                {"data":[
                  {"id":"u","type":"user","text":"hola","time":{"created":1}},
                  {"id":"a","type":"assistant","content":[{"type":"text","text":"listo"}],
                   "time":{"created":2,"completed":3},
                   "tokens":{"input":1000,"output":250,"reasoning":0,"cache":{"read":3000,"write":0}}}
                ]}
                """.utf8)
                let values = JSONValue.parse(data)?["data"]?.arrayValue ?? []
                return ChatContextReader.usedTokens(from: values) == 4_250
                    && ChatContextUsage(used: 24_300, limit: 200_000).remaining == 175_700
                    && ChatContextUsage(used: 24_300, limit: 200_000).percent == 12
                    && ChatContextUsage.short(24_300).hasSuffix("k")
            },
            check(L("Modelo: el tope del contexto se lee de limit", "Model: context limit read from limit")) {
                let value = JSONValue.parse(Data(#"{"id":"m","limit":{"context":200000,"output":8192}}"#.utf8))
                return value.flatMap(ModelInfo.parse)?.contextLimit == 200_000
            },
            check(L("Visor: una línea de Markdown por línea de texto", "Viewer: one Markdown line per text line")) {
                let text = "# Título\n\n```\ncode\n```\ntexto"
                let all = text.components(separatedBy: "\n")
                let table = TextLayout.table(text, limit: 4000)
                return table.lines.count == all.count
                    && table.lines.first == "# Título"
                    && table.lines.last == "texto"
            },
            check(L("Herramienta en streaming: se pinta en curso", "Streaming tool: drawn in progress")) {
                let data = Data("""
                {"data":[{"id":"m","type":"assistant","time":{"created":1},"content":[
                  {"id":"t1","type":"tool","tool":"bash","state":{"status":"streaming","input":"{\\"command\\":\\"bun te"}}
                ]}]}
                """.utf8)
                guard let block = ChatMessageParser.messages(from: data).first?.blocks.first else {
                    return false
                }
                return block.isRunning && block.isStreaming && block.body.contains("bun te")
            },
            check(L("Actividad: la herramienta se prepara y luego corre", "Activity: tool prepares and then runs")) {
                var activity = AgentActivity()
                var parts: [LivePart] = []

                if let started = ServerEvent(json: """
                {"type":"session.tool.input.started","data":{"sessionID":"s","tool":"bash","callID":"c1"}}
                """) {
                    AgentActivityReducer.apply(started, to: &activity, parts: &parts)
                }
                guard case .preparingTool(let preparing) = activity.phase else { return false }

                if let called = ServerEvent(json: """
                {"type":"session.tool.called","data":{"sessionID":"s","tool":"bash","callID":"c1","input":{"command":"sleep 5"}}}
                """) {
                    AgentActivityReducer.apply(called, to: &activity, parts: &parts)
                }
                guard case .runningTool(let running) = activity.phase else { return false }

                return preparing == "bash"
                    && running == "bash"
                    && activity.detail == "$ sleep 5"
                    && parts.count == 1
                    && parts.first?.status == .running
            },
            check(L("Mezcla: el mensaje cerrado del servidor gana al flujo", "Merge: server closed message wins over the stream")) {
                let data = Data("""
                {"data":[{"id":"a","type":"assistant","time":{"created":1,"completed":2},
                  "content":[{"type":"text","text":"listo"}]}]}
                """.utf8)
                let messages = ChatMessageParser.messages(from: data)
                let live = [LivePart(id: "a-0", kind: .text, text: "listo del flujo")]
                return ChatOverlay.isSettled(messages)
                    && ChatOverlay.merge(messages, live: live, active: true) == messages
            },
            check(L("Markdown: títulos, listas y código", "Markdown: headings, lists and code")) {
                let blocks = MarkdownBlock.parse("""
                # Título
                - uno
                - dos

                ```swift
                let x = 1
                ```
                """)
                let table = MarkdownBlock.parse("""
                | Nombre | Estado |
                | :--- | ---: |
                | Uno | listo |
                """)
                let hasTable = table.count == 1
                    && table.first == .table(MarkdownTable(
                        header: ["Nombre", "Estado"],
                        alignments: [.leading, .trailing],
                        rows: [["Uno", "listo"]]
                    ))
                return blocks.count == 4
                    && blocks.first == .heading(1, "Título")
                    && blocks[1] == .bullet(0, "uno")
                    && blocks[3] == .code("swift", "let x = 1")
                    && hasTable
            },
            check(L("Tablero de arneses: presencia y orden", "Harness board: presence and order")) {
                let open = OpenCodeBoardInput(
                    serverID: nil,
                    serverName: "Mac",
                    sessionID: "s1",
                    title: "OpenCode",
                    isRunning: true,
                    hasPendingPermission: true,
                    pendingAction: "bash",
                    isFailed: true,
                    unread: 2,
                    modelName: "gpt",
                    updatedAt: Date(timeIntervalSince1970: 3)
                )
                let local = LocalBoardInput(
                    conversationID: UUID(),
                    endpointID: UUID(),
                    endpointName: "Ollama",
                    runtimeKind: .ollama,
                    title: "Local",
                    modelDisplayName: "qwen",
                    isGenerating: true,
                    isFailed: false,
                    unread: 1,
                    lastRate: 12.5,
                    updatedAt: Date(timeIntervalSince1970: 2)
                )
                let items = HarnessBoardBuilder.items(openCode: [open], local: [local])
                let sections = HarnessBoardBuilder.grouped(items)
                let harness = HarnessBoardInput(
                    conversationID: UUID(),
                    connectionID: UUID(),
                    connectionName: "Mac",
                    kind: .claudeCode,
                    title: "",
                    isWorking: true,
                    isFailed: false,
                    hasPendingQuestion: true,
                    pendingQuestionHeader: "Rama",
                    lastFailure: nil,
                    lastMessageAt: nil,
                    model: "sonnet",
                    updatedAt: Date(timeIntervalSince1970: 4)
                )
                let combined = HarnessBoardBuilder.items(openCode: [open], local: [local], harness: [harness])
                let expectedNeedsYou = L("Te necesita", "Needs you")
                let expectedWorking = L("Trabajando", "Working")
                return items.map(\.presence) == [.needsYou, .working]
                    && sections.map(\.presence) == [.needsYou, .working]
                    && HarnessBoardBuilder.presenceLabel(.needsYou) == expectedNeedsYou
                    && HarnessBoardBuilder.presenceLabel(.working) == expectedWorking
                    && combined.first?.harnessLabel == "Claude Code · Mac"
                    && combined.first?.title == L("Conversación", "Conversation")
                    && combined.first?.presence == .needsYou
                    && combined.first?.detail == "Rama"
                    && combined.map(\.presence) == [.needsYou, .needsYou, .working]
            },
            check(L("Arneses: sobre y análisis", "Harnesses: envelope and parsing")) {
                let source = HandoffSource(
                    kind: .openCode,
                    label: "OpenCode · Mac",
                    title: "Revisar",
                    serverID: UUID(uuidString: "00000000-0000-0000-0000-000000000001"),
                    sessionID: "s1",
                    hop: 0
                )
                let envelope = HandoffFormatter.makeEnvelope(
                    source: source,
                    body: "hola",
                    prompt: "pregunta",
                    includePrompt: true,
                    reason: .manual,
                    now: Date(timeIntervalSince1970: 0)
                )
                let rendered = HandoffFormatter.render(envelope)
                guard let meta = HandoffFormatter.parse(rendered) else { return false }
                return envelope.hop == 1
                    && envelope.prompt == "pregunta"
                    && HandoffFormatter.containsEnvelope(rendered)
                    && meta.from == "OpenCode · Mac"
                    && meta.title == "Revisar"
                    && meta.reason == .manual
                    && meta.hop == 1
                    && !meta.truncated
            },
            check(L("Arneses: destinos y origen", "Harnesses: targets and source")) {
                let serverID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
                let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
                let source = HandoffSource(
                    kind: .openCode,
                    label: "OpenCode · Mac",
                    title: "Revisar",
                    serverID: serverID,
                    sessionID: "s1",
                    hop: 0
                )
                let server = HandoffServerSummary(
                    id: serverID,
                    name: "Mac",
                    isActive: true,
                    sessions: [HandoffSessionSummary(id: "s1", title: "Uno")]
                )
                let endpoint = LocalEndpoint(
                    id: endpointID,
                    name: "Ollama",
                    kind: .ollama,
                    baseURL: "http://127.0.0.1:11434"
                )
                var chatModel = LocalModel(id: "qwen", displayName: "Qwen")
                chatModel.capabilities = [.completion]
                var embedding = LocalModel(id: "embed", displayName: "Embed")
                embedding.capabilities = [.embedding]
                let inputs = HandoffTargetInputs(
                    servers: [server],
                    locals: [
                        HandoffLocalInput(
                            endpoint: endpoint,
                            models: [chatModel, embedding],
                            conversations: []
                        )
                    ],
                    source: source
                )
                let options = HandoffTargetDirectory.options(inputs)
                let sourceOption = options.first {
                    $0.id == "opencode-session:\(serverID.uuidString):s1"
                }
                let embeddingOption = options.first {
                    $0.id == "local-model:\(endpointID.uuidString):embed"
                }
                let newChatOption = options.first {
                    $0.id == "local-model:\(endpointID.uuidString):qwen"
                }
                return sourceOption?.isEnabled == false
                    && sourceOption?.disabledNote == L("origen", "source")
                    && embeddingOption == nil
                    && newChatOption?.isEnabled == true
            },
            check(L("Arneses: plan de entrega", "Harnesses: delivery plan")) {
                let serverID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
                let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
                let source = HandoffSource(
                    kind: .openCode,
                    label: "OpenCode · Mac",
                    title: "Revisar",
                    hop: 0
                )
                let envelope = HandoffFormatter.makeEnvelope(
                    source: source,
                    body: "hola",
                    prompt: nil,
                    includePrompt: false,
                    reason: .manual,
                    now: Date(timeIntervalSince1970: 0)
                )
                let rendered = HandoffFormatter.render(envelope)
                let openSteps = HandoffDeliveryPlanner.steps(
                    envelope: envelope,
                    rendered: rendered,
                    target: .openCodeNewSession(serverID: serverID, label: "Mac · Nueva sesión"),
                    activeServerID: serverID
                )
                let localSteps = HandoffDeliveryPlanner.steps(
                    envelope: envelope,
                    rendered: rendered,
                    target: .localNewConversation(
                        endpointID: endpointID,
                        modelID: "qwen",
                        label: "Ollama · Qwen"
                    ),
                    activeServerID: serverID
                )
                return openSteps == [.openCodeNewSession(
                    serverID: serverID,
                    title: "Handoff: Revisar",
                    text: rendered,
                    openAndFocus: true
                )] && localSteps == [.localAppend(
                    conversationID: nil,
                    endpointID: endpointID,
                    modelID: "qwen",
                    text: rendered,
                    origin: LocalMessageOrigin(isHandoff: true, hop: 1)
                )]
            },
            check(L("Arneses: retransmisión y bucle", "Harnesses: relay and loop guard")) {
                let serverID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
                let source = HandoffSource(
                    kind: .openCode,
                    label: "OpenCode · Mac",
                    title: "Revisar",
                    serverID: serverID,
                    sessionID: "s1",
                    hop: 0
                )
                let rule = RelayRule(
                    id: UUID(uuidString: "00000000-0000-0000-0000-000000000040")!,
                    source: source,
                    target: .openCodeNewSession(serverID: serverID, label: "Mac · Revisar"),
                    includePrompt: true,
                    isEnabled: true,
                    createdAt: Date(timeIntervalSince1970: 0),
                    lastDeliveredTurnKey: nil,
                    lastDelivery: nil
                )
                let turn = RelayTurn(
                    source: source,
                    turnKey: "opencode:s1:1",
                    outcome: .completed,
                    answer: "hola",
                    prompt: "pregunta",
                    now: Date(timeIntervalSince1970: 0)
                )
                let decisions = RelayEngine.decisions(turn: turn, rules: [rule])
                guard let decision = decisions.first else { return false }
                var deliveredRule = rule
                deliveredRule.lastDeliveredTurnKey = turn.turnKey
                var hopped = turn
                hopped.source.hop = 1
                var enveloped = turn
                enveloped.prompt = decision.rendered
                var empty = turn
                empty.answer = "  \n "
                return decisions.count == 1
                    && decision.ruleID == rule.id
                    && decision.target == rule.target
                    && decision.envelope.reason == .relay
                    && decision.envelope.hop == 1
                    && RelayEngine.decisions(turn: turn, rules: [deliveredRule]).isEmpty
                    && RelayEngine.decisions(turn: hopped, rules: [rule]).isEmpty
                    && RelayEngine.decisions(turn: enveloped, rules: [rule]).isEmpty
                    && RelayEngine.decisions(turn: empty, rules: [rule]).isEmpty
            },
            check(L("Arneses: retransmisión guardada", "Harnesses: relay store")) {
                let serverID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
                let otherServerID = UUID(uuidString: "00000000-0000-0000-0000-000000000021")!
                let source = HandoffSource(
                    kind: .openCode,
                    label: "OpenCode · Mac",
                    title: "Revisar",
                    serverID: serverID,
                    sessionID: "s1",
                    hop: 0
                )
                let otherSource = HandoffSource(
                    kind: .openCode,
                    label: "OpenCode · Linux",
                    title: "Otra",
                    serverID: otherServerID,
                    sessionID: "s2",
                    hop: 0
                )
                let first = RelayRule(
                    id: UUID(uuidString: "00000000-0000-0000-0000-000000000040")!,
                    source: source,
                    target: .openCodeNewSession(serverID: serverID, label: "Mac · Nueva sesión"),
                    includePrompt: true,
                    isEnabled: true,
                    createdAt: Date(timeIntervalSince1970: 0),
                    lastDeliveredTurnKey: nil,
                    lastDelivery: nil
                )
                let second = RelayRule(
                    id: UUID(uuidString: "00000000-0000-0000-0000-000000000041")!,
                    source: source,
                    target: .openCodeSession(serverID: serverID, sessionID: "s2", label: "Mac · Otra"),
                    includePrompt: false,
                    isEnabled: true,
                    createdAt: Date(timeIntervalSince1970: 0),
                    lastDeliveredTurnKey: nil,
                    lastDelivery: nil
                )
                let at = Date(timeIntervalSince1970: 10)
                let delivered = RelayStore.markDelivered(
                    ruleID: first.id,
                    turnKey: "opencode:s1:2",
                    at: at,
                    in: [first, second]
                )
                let failed = RelayStore.markFailed(
                    ruleID: first.id,
                    failure: .busy,
                    at: at.addingTimeInterval(1),
                    in: delivered
                )
                return delivered.count == 2
                    && delivered[0].lastDeliveredTurnKey == "opencode:s1:2"
                    && delivered[0].lastDelivery == .delivered(at: at)
                    && delivered[1] == second
                    && failed[0].lastDeliveredTurnKey == "opencode:s1:2"
                    && failed[0].lastDelivery == .failed(at: at.addingTimeInterval(1), failure: .busy)
                    && failed[1] == second
                    && RelayStore.rules(for: source, in: failed).count == 2
                    && RelayStore.rules(for: otherSource, in: failed).isEmpty
            },
            check(L("Sesión: prompts en cola y reconciliación", "Session: queued prompts and reconcile")) {
                let base = Date(timeIntervalSince1970: 0)
                let old = ChatMessage(id: "u-old", role: .user, text: "hola", timestamp: base)
                let synthetic = ChatMessage(
                    id: "u-syn",
                    role: .user,
                    text: "hola",
                    timestamp: base.addingTimeInterval(1),
                    isSynthetic: true
                )
                let initial = [old, synthetic]
                var queue = PendingPromptQueue(messages: initial)
                guard let first = queue.enqueue(
                    "  hola  ",
                    at: base,
                    id: UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
                ),
                      let second = queue.enqueue(
                    "hola",
                    at: base.addingTimeInterval(1),
                    id: UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
                ) else {
                    return false
                }
                queue.markSent(id: first.id)
                let queuedFirst = queue.items.first { $0.id == first.id }?.state
                let messages = initial + [
                    ChatMessage(
                        id: "u-new",
                        role: .user,
                        text: "hola",
                        timestamp: base.addingTimeInterval(2)
                    )
                ]
                let consumed = queue.reconcile(with: messages)
                let displayed = queue.displayMessages(server: messages)
                let remaining = queue.items.map(\.id)
                queue.remove(id: second.id)
                guard let next = queue.enqueue("sigue", at: base.addingTimeInterval(3)) else {
                    return false
                }
                let after = messages + [
                    ChatMessage(
                        id: "u-next",
                        role: .user,
                        text: "sigue",
                        timestamp: base.addingTimeInterval(4)
                    )
                ]
                let nextConsumed = queue.reconcile(with: after)
                return queuedFirst == .queued
                    && consumed.map(\.id) == [first.id]
                    && remaining == [second.id]
                    && displayed.contains { $0.id == "pending-\(second.id.uuidString)" }
                    && queue.knownUserMessageIDs.contains("u-new")
                    && queue.knownUserMessageIDs.contains("u-next")
                    && !queue.knownUserMessageIDs.contains("u-syn")
                    && nextConsumed.map(\.id) == [next.id]
                    && queue.displayMessages(server: after).allSatisfy { !$0.id.hasPrefix("pending-") }
            },
            check(L("Sesión: subagentes, estado y orden", "Session: subagents, status and order")) {
                let at = Date(timeIntervalSince1970: 10)
                var tracker = SubagentTracker()
                tracker.link(
                    child: "child-1",
                    parent: "main",
                    title: "  Niño  ",
                    agent: "  build  ",
                    at: at
                )
                tracker.link(
                    child: "child-2",
                    parent: "main",
                    title: "Otra",
                    at: at.addingTimeInterval(1)
                )
                tracker.link(
                    child: "grand-1",
                    parent: "child-1",
                    at: at.addingTimeInterval(2)
                )
                tracker.link(
                    child: "fork-1",
                    parent: "main",
                    fork: true,
                    at: at.addingTimeInterval(3)
                )
                let entries = tracker.entries(for: "main")
                let sorted = SubagentRoster.sorted(entries)
                let working = entries.first { $0.id == "child-1" }.map {
                    SubagentRoster.displayName($0)
                }
                let label = SubagentRoster.statusLabel(.failed)
                tracker.link(
                    child: "child-2",
                    parent: "main",
                    fork: true,
                    at: at.addingTimeInterval(4)
                )
                return entries.count == 3
                    && !entries.contains { $0.id == "fork-1" }
                    && working == "Niño"
                    && label == L("Con error", "Failed")
                    && sorted.first?.id == "grand-1"
                    && !tracker.entries(for: "main").contains { $0.id == "child-2" }
                    && !tracker.entries(for: "main").contains { $0.id == "fork-1" }
            },
            check(L("Sesión: volver al agente principal", "Session: back to main agent")) {
                var links = SubagentParentLink()
                links.record(child: "  child  ", parent: "  main  ")
                links.record(child: "child", parent: "child")
                links.record(child: "grand", parent: "child")
                links.record(child: "a", parent: "b")
                links.record(child: "b", parent: "a")
                var partial = SubagentParentLink()
                partial.record(child: "leaf", parent: "mid")
                return links.parentID(of: "grand") == "child"
                    && links.backTarget(of: "grand") == "main"
                    && links.backTarget(of: "a") == "b"
                    && links.backTarget(of: "child") == "main"
                    && links.backTarget(of: "main") == nil
                    && links.backTarget(of: "unknown") == nil
                    && links.isSubagent("child")
                    && !links.isSubagent("main")
                    && partial.backTarget(of: "leaf") == "mid"
            },
            check(L("Versión: ID con la compilación", "Version: ID with the build number")) {
                AppVersion.identifier(version: "1.0", build: "31") == "1.31"
                    && AppVersion.identifier(version: "2.4", build: "7") == "2.7"
                    && AppVersion.identifier(version: "1.31", build: "31") == "1.31"
            },
            check(L("Conexión: fondo y reconexión silenciosa", "Connection: background and silent reconnect")) {
                let t = Date(timeIntervalSince1970: 0)
                let kind = ConnectionErrorClassifier.kind(of: CancellationError())
                let quiet = ConnectionErrorClassifier.failureClass(of: .offline, phase: .background, suppressing: false)
                var recovery = ConnectionRecovery()
                let background = recovery.setPhase(.background, at: t)
                let hidden = recovery.connectionFailed(.offline, at: t.addingTimeInterval(1))
                let foreground = recovery.setPhase(.active, at: t.addingTimeInterval(2))
                let connected = recovery.streamConnected(at: t.addingTimeInterval(3))
                var active = ConnectionRecovery()
                _ = active.connectionFailed(.offline, at: t)
                _ = active.connectionFailed(.offline, at: t.addingTimeInterval(1))
                let reveal = active.connectionFailed(.offline, at: t.addingTimeInterval(20))
                var network = ConnectionRecovery()
                let regained = network.networkRegained(at: t)
                var probeState = ConnectionRecovery()
                let probe = probeState.backgroundProbeSucceeded(at: t)
                return kind == .cancelled
                    && quiet == .expected
                    && background == [.beginBackgroundGrace, .scheduleBackgroundRefresh]
                    && hidden == [.stayQuiet]
                    && foreground == [.endBackgroundGrace, .clearUserFacingError, .restartEventStream]
                    && connected == [.clearUserFacingError, .resyncAll]
                    && reveal == [.showReconnect(.unreachable), .retry(after: 10)]
                    && regained == [.restartEventStream]
                    && probe == [.clearUserFacingError, .resyncAll]
            }
        ]
    }

    private static func check(_ name: String, _ body: () throws -> Bool) -> SelfCheckResult {
        do {
            let passed = try body()
            return SelfCheckResult(name: name, passed: passed, detail: passed ? "" : "falló")
        } catch {
            return SelfCheckResult(name: name, passed: false, detail: "error")
        }
    }

    private static func roundTrip(_ tab: Tab) throws -> Bool {
        let data = try JSONEncoder().encode(tab)
        let decoded = try JSONDecoder().decode(Tab.self, from: data)
        return decoded == tab
    }

    private static func route(_ json: String) -> String? {
        guard let value = JSONValue.parse(Data(json.utf8)) else { return nil }
        return EventRouter.sessionID(in: value)
    }
}
