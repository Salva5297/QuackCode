import Foundation
import XCTest
@testable import QuackCodeCore

final class AntigravityHarnessConfigTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func record(
        _ scope: String,
        _ label: String,
        _ content: String,
        nonce: String? = nil,
        declared: Int? = nil
    ) -> String {
        let bytes = declared ?? content.utf8.count
        let value = nonce ?? self.nonce
        return "CONFIG_FILE \(scope) \(bytes) \(label)\n\(content)\nCONFIG_END \(value) \(scope) \(label)"
    }

    private func allFields(_ items: [HarnessConfigItem]) -> String {
        items.map { [$0.id, $0.name, $0.detail ?? "", $0.path ?? "", $0.scope ?? ""].joined(separator: " ") }
            .joined(separator: "\n")
    }

    private func inventory(records: [AntigravityConfigRecord], present: [String] = []) -> [HarnessConfigItem] {
        AntigravityConfigParser.inventory(AntigravityConfigBundle(records: records, presentInstructions: present))
    }

    // MARK: - 1. Hooks

    func testHooksShapesEventsEnabledAndHandlerCounts() {
        let hooks = """
        {
          "linter": {"PostToolUse": [{"matcher": "run_command", "hooks": [{"type": "command", "command": "./scripts/lint.sh", "timeout": 10}]}]},
          "safety-gate": {"enabled": false, "PreToolUse": [{"matcher": "run_command", "hooks": [{"command": "./scripts/safety.sh"}]}]},
          "session-init": {"SessionStart": [{"type": "command", "command": "./scripts/init.sh"}]}
        }
        """
        withLanguage(.english) {
            let items = AntigravityConfigParser.parseHooks(hooks, label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(items.map(\.name), ["linter", "safety-gate", "session-init"])
            XCTAssertEqual(items.map(\.id), [
                "hook:project:linter",
                "hook:project:safety-gate",
                "hook:project:session-init"
            ])
            XCTAssertEqual(items.map(\.detail), [
                "PostToolUse · 1 handler (command)",
                "PreToolUse · 1 handler · disabled",
                "SessionStart · 1 handler (command)"
            ])
            XCTAssertTrue(items.allSatisfy { $0.category == .hooks && $0.path == ".agents/hooks.json" && $0.scope == "project" })
            let fields = allFields(items)
            for token in ["./scripts/lint.sh", "./scripts/safety.sh", "./scripts/init.sh", "run_command", "timeout"] {
                XCTAssertFalse(fields.contains(token), "Hooks leaked \(token)")
            }

            let multi = #"{"multi":{"PreToolUse":[{"hooks":[{"type":"command","command":"a"}]}],"PostToolUse":[{"hooks":[{"type":"command","command":"b"}]}]}}"#
            let multiItems = AntigravityConfigParser.parseHooks(multi, label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(multiItems.first?.detail, "PostToolUse, PreToolUse · 2 handlers (command)")

            let arrayValue = #"{"plain":[{"type":"command","command":"x"}]}"#
            let arrayItems = AntigravityConfigParser.parseHooks(arrayValue, label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(arrayItems.first?.detail, "no events · 1 handler (command)")
            XCTAssertEqual(arrayItems.first?.id, "hook:project:plain")

            let malformed = AntigravityConfigParser.parseHooks("{bad", label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(malformed.count, 1)
            XCTAssertEqual(malformed.first?.id, "hook:project:.agents/hooks.json:unparsed")
            XCTAssertEqual(malformed.first?.name, "Hooks (unreadable)")
            XCTAssertNil(malformed.first?.detail)
            XCTAssertEqual(malformed.first?.category, .hooks)

            let nonObject = AntigravityConfigParser.parseHooks("[]", label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(nonObject.first?.name, "Hooks (unreadable)")

            let onlyBad = AntigravityConfigParser.parseHooks(#"{"bad":"value"}"#, label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(onlyBad.count, 1)
            XCTAssertEqual(onlyBad.first?.name, "Hooks (unreadable)")

            let mixed = #"{"good":{"Stop":[{"type":"command"}]},"bad":"x"}"#
            let mixedItems = AntigravityConfigParser.parseHooks(mixed, label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(mixedItems.map(\.name), ["good"])
            XCTAssertEqual(mixedItems.first?.detail, "Stop · 1 handler (command)")

            XCTAssertTrue(AntigravityConfigParser.parseHooks("", label: ".agents/hooks.json", scope: "project").isEmpty)
            XCTAssertTrue(AntigravityConfigParser.parseHooks("  \n", label: ".agents/hooks.json", scope: "project").isEmpty)
            XCTAssertTrue(AntigravityConfigParser.parseHooks("{}", label: ".agents/hooks.json", scope: "project").isEmpty)
        }

        withLanguage(.spanish) {
            let items = AntigravityConfigParser.parseHooks(hooks, label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(items.map(\.detail), [
                "PostToolUse · 1 manejador (command)",
                "PreToolUse · 1 manejador · desactivado",
                "SessionStart · 1 manejador (command)"
            ])
            let malformed = AntigravityConfigParser.parseHooks("{bad", label: ".agents/hooks.json", scope: "project")
            XCTAssertEqual(malformed.first?.name, "Hooks (ilegible)")
            let arrayItems = AntigravityConfigParser.parseHooks(
                #"{"plain":[{"type":"command"}]}"#,
                label: ".agents/hooks.json",
                scope: "project"
            )
            XCTAssertEqual(arrayItems.first?.detail, "sin eventos · 1 manejador (command)")
        }
    }

    // MARK: - 2. MCP

    func testMCPNamesTransportsAndHostOnlyNoSecrets() {
        let mcp = """
        {"mcpServers": {
          "docs": {"serverUrl": "https://mcp.example.com/mcp", "headers": {"Authorization": "Bearer SECRET"}},
          "local": {"command": "npx", "args": ["-y", "some-mcp"], "env": {"TOKEN": "SECRET"}}
        }}
        """
        withLanguage(.english) {
            let items = AntigravityConfigParser.parseMCP(
                mcp,
                label: "~/.gemini/config/mcp_config.json",
                scope: "user"
            )
            XCTAssertEqual(items.map(\.name), ["docs", "local"])
            XCTAssertEqual(items.map(\.id), ["mcp:user:docs", "mcp:user:local"])
            XCTAssertEqual(items.first { $0.name == "docs" }?.detail, "http · mcp.example.com")
            XCTAssertEqual(items.first { $0.name == "local" }?.detail, "stdio")
            XCTAssertTrue(items.allSatisfy { $0.category == .mcp && $0.scope == "user" && $0.path == "~/.gemini/config/mcp_config.json" })

            let fields = allFields(items)
            let docsDetail = items.first { $0.name == "docs" }?.detail ?? ""
            for token in [
                "SECRET", "Bearer", "Authorization", "headers", "env", "TOKEN",
                "npx", "some-mcp", "https://mcp.example.com/mcp"
            ] {
                XCTAssertFalse(fields.contains(token), "MCP leaked \(token)")
            }
            XCTAssertFalse(docsDetail.contains("/mcp"))

            let topLevel = #"{"docs":{"serverUrl":"https://a.example/x"}}"#
            let topItems = AntigravityConfigParser.parseMCP(topLevel, label: "mcp_config.json", scope: "project")
            XCTAssertEqual(topItems.map(\.name), ["docs"])
            XCTAssertEqual(topItems.first?.detail, "http · a.example")

            let shapes = """
            {"mcpServers": {
              "s": {"type": "sse", "url": "https://s.example:8443/path?x=1"},
              "h": {"type": "http", "serverUrl": "https://h.example"},
              "stdioUrl": {"type": "stdio", "url": "https://std.example"},
              "weird": {"type": "other", "url": "https://w.example"},
              "missingType": {"url": "https://m.example"},
              "cmd": {"command": "tool", "url": "https://ignored.example"},
              "none": {"args": ["x"]},
              "creds": {"url": "https://user:pass@secret.example/path?token=SECRET"}
            }}
            """
            let shapeItems = AntigravityConfigParser.parseMCP(shapes, label: "mcp_config.json", scope: "project")
            let details = Dictionary(uniqueKeysWithValues: shapeItems.map { ($0.name, $0.detail ?? "") })
            XCTAssertEqual(details["s"], "sse · s.example")
            XCTAssertEqual(details["h"], "http · h.example")
            XCTAssertEqual(details["stdioUrl"], "http · std.example")
            XCTAssertEqual(details["weird"], "http · w.example")
            XCTAssertEqual(details["missingType"], "http · m.example")
            XCTAssertEqual(details["cmd"], "stdio")
            XCTAssertEqual(details["none"], "invalid type")
            XCTAssertEqual(details["creds"], "http · secret.example")
            XCTAssertFalse(allFields(shapeItems).contains("user"))
            XCTAssertFalse(allFields(shapeItems).contains("pass"))
            XCTAssertFalse(allFields(shapeItems).contains("token"))
            XCTAssertFalse(allFields(shapeItems).contains("SECRET"))

            let malformed = AntigravityConfigParser.parseMCP("{bad", label: "~/.gemini/config/mcp_config.json", scope: "user")
            XCTAssertEqual(malformed.count, 1)
            XCTAssertEqual(malformed.first?.id, "mcp:user:~/.gemini/config/mcp_config.json:unparsed")
            XCTAssertEqual(malformed.first?.name, "MCP (unreadable)")
            XCTAssertNil(malformed.first?.detail)
            XCTAssertEqual(AntigravityConfigParser.parseMCP("[]", label: "mcp_config.json", scope: "project").first?.name, "MCP (unreadable)")
            XCTAssertEqual(AntigravityConfigParser.parseMCP(#"{"mcpServers":[]}"#, label: "mcp_config.json", scope: "project").first?.name, "MCP (unreadable)")

            XCTAssertTrue(AntigravityConfigParser.parseMCP("", label: "mcp_config.json", scope: "project").isEmpty)
            XCTAssertTrue(AntigravityConfigParser.parseMCP("{}", label: "mcp_config.json", scope: "project").isEmpty)
            XCTAssertTrue(AntigravityConfigParser.parseMCP(#"{"mcpServers":{}}"#, label: "mcp_config.json", scope: "project").isEmpty)
            let onlyBad = AntigravityConfigParser.parseMCP(#"{"mcpServers":{"a":"bad"}}"#, label: "mcp_config.json", scope: "project")
            XCTAssertEqual(onlyBad.count, 1)
            XCTAssertEqual(onlyBad.first?.name, "MCP (unreadable)")
        }

        withLanguage(.spanish) {
            let shapes = #"{"mcpServers":{"none":{"args":["x"]}}}"#
            let items = AntigravityConfigParser.parseMCP(shapes, label: "mcp_config.json", scope: "project")
            XCTAssertEqual(items.first?.detail, "tipo no válido")
            let malformed = AntigravityConfigParser.parseMCP("{bad", label: "mcp_config.json", scope: "project")
            XCTAssertEqual(malformed.first?.name, "MCP (ilegible)")
        }
    }

    // MARK: - 3. Skills, instructions and inventory order

    func testSkillsInstructionsAndInventoryOrder() {
        let reviewerSkill = "---\nname: Reviewer Pro\ndescription: Reviews pull requests\n---\nBody\n"
        let helperSkill = "---\ndescription: Helps out\n---\nBody\n"
        let otherHelper = "---\nname: Other Helper\ndescription: Other\n---\nBody\n"
        let plainSkill = "No frontmatter\n"
        let malformedSkill = "---\nnot a pair\n---\nBody\n"

        let skillItems = inventory(records: [
            AntigravityConfigRecord(scope: .project, label: ".agents/skills/reviewer/SKILL.md", content: reviewerSkill, declaredBytes: reviewerSkill.utf8.count),
            AntigravityConfigRecord(scope: .user, label: "~/.gemini/config/skills/helper/SKILL.md", content: helperSkill, declaredBytes: helperSkill.utf8.count),
            AntigravityConfigRecord(scope: .user, label: "~/.agents/skills/helper/SKILL.md", content: otherHelper, declaredBytes: otherHelper.utf8.count),
            AntigravityConfigRecord(scope: .project, label: ".agents/skills/plain/SKILL.md", content: plainSkill, declaredBytes: nil),
            AntigravityConfigRecord(scope: .project, label: ".agents/skills/broken/SKILL.md", content: malformedSkill, declaredBytes: nil)
        ])
        XCTAssertTrue(skillItems.allSatisfy { $0.category == .skills })
        let byID = Dictionary(uniqueKeysWithValues: skillItems.map { ($0.id, $0) })
        let projectSkill = byID["skill:project:.agents/skills/reviewer/SKILL.md"]
        XCTAssertEqual(projectSkill?.name, "Reviewer Pro")
        XCTAssertEqual(projectSkill?.detail, "Reviews pull requests")
        XCTAssertEqual(projectSkill?.path, ".agents/skills/reviewer/SKILL.md")
        XCTAssertEqual(projectSkill?.scope, "project")
        let geminiSkill = byID["skill:user:~/.gemini/config/skills/helper/SKILL.md"]
        XCTAssertEqual(geminiSkill?.name, "helper")
        XCTAssertEqual(geminiSkill?.detail, "Helps out")
        XCTAssertEqual(geminiSkill?.scope, "user")
        let agentsSkill = byID["skill:user:~/.agents/skills/helper/SKILL.md"]
        XCTAssertEqual(agentsSkill?.name, "Other Helper")
        XCTAssertEqual(agentsSkill?.detail, "Other")
        XCTAssertEqual(byID["skill:project:.agents/skills/plain/SKILL.md"]?.name, "plain")
        XCTAssertNil(byID["skill:project:.agents/skills/plain/SKILL.md"]?.detail)
        XCTAssertEqual(byID["skill:project:.agents/skills/broken/SKILL.md"]?.name, "broken")
        XCTAssertNil(byID["skill:project:.agents/skills/broken/SKILL.md"]?.detail)

        XCTAssertEqual(
            AntigravityConfigParser.parseSkill(reviewerSkill, label: ".agents/skills/reviewer/SKILL.md", scope: "project"),
            projectSkill
        )
        XCTAssertEqual(skillItems.map(\.id), [
            "skill:project:.agents/skills/broken/SKILL.md",
            "skill:project:.agents/skills/plain/SKILL.md",
            "skill:project:.agents/skills/reviewer/SKILL.md",
            "skill:user:~/.agents/skills/helper/SKILL.md",
            "skill:user:~/.gemini/config/skills/helper/SKILL.md"
        ])

        withLanguage(.english) {
            let hooks = #"{"linter":{"PostToolUse":[{"type":"command"}]},"safety-gate":{"enabled":false,"PreToolUse":[{"hooks":[{"command":"./scripts/safety.sh"}]}]}}"#
            let mcpProject = #"{"mcpServers":{"docs":{"url":"https://docs.example"}}}"#
            let mcpUser = #"{"mcpServers":{"local":{"command":"tool"}}}"#
            let records = [
                AntigravityConfigRecord(scope: .project, label: ".agents/hooks.json", content: hooks, declaredBytes: hooks.utf8.count),
                AntigravityConfigRecord(scope: .project, label: "mcp_config.json", content: mcpProject, declaredBytes: mcpProject.utf8.count),
                AntigravityConfigRecord(scope: .user, label: "~/.gemini/config/mcp_config.json", content: mcpUser, declaredBytes: mcpUser.utf8.count),
                AntigravityConfigRecord(scope: .project, label: ".agents/skills/reviewer/SKILL.md", content: reviewerSkill, declaredBytes: reviewerSkill.utf8.count),
                AntigravityConfigRecord(scope: .user, label: "~/.gemini/config/skills/helper/SKILL.md", content: helperSkill, declaredBytes: helperSkill.utf8.count),
                AntigravityConfigRecord(scope: .user, label: "~/.agents/skills/helper/SKILL.md", content: otherHelper, declaredBytes: otherHelper.utf8.count)
            ]
            let mixed = inventory(records: records, present: ["AGENTS.md"])
            XCTAssertEqual(mixed.map(\.id), [
                "instructions:AGENTS.md",
                "hook:project:linter",
                "hook:project:safety-gate",
                "mcp:project:docs",
                "mcp:user:local",
                "skill:project:.agents/skills/reviewer/SKILL.md",
                "skill:user:~/.agents/skills/helper/SKILL.md",
                "skill:user:~/.gemini/config/skills/helper/SKILL.md"
            ])
            let instructions = mixed.first { $0.id == "instructions:AGENTS.md" }
            XCTAssertEqual(instructions?.category, .instructions)
            XCTAssertEqual(instructions?.name, "AGENTS.md")
            XCTAssertEqual(instructions?.path, "AGENTS.md")
            XCTAssertEqual(instructions?.scope, "project")
            XCTAssertEqual(instructions?.detail, "instructions file present")
            XCTAssertEqual(mixed.first { $0.id == "mcp:project:docs" }?.scope, "project")
            XCTAssertEqual(mixed.first { $0.id == "mcp:project:docs" }?.detail, "http · docs.example")
            XCTAssertEqual(mixed.first { $0.id == "mcp:user:local" }?.scope, "user")
            XCTAssertEqual(mixed.first { $0.id == "mcp:user:local" }?.detail, "stdio")
            XCTAssertEqual(mixed.first { $0.id == "hook:project:linter" }?.detail, "PostToolUse · 1 handler (command)")
            XCTAssertEqual(mixed.first { $0.id == "hook:project:safety-gate" }?.detail, "PreToolUse · 1 handler · disabled")
        }

        withLanguage(.spanish) {
            let items = inventory(records: [], present: ["AGENTS.md"])
            XCTAssertEqual(items.first?.detail, "archivo de instrucciones presente")
        }

        let output = [
            "CONFIG_PRESENT project AGENTS.md",
            "CONFIG_PRESENT project AGENTS.md",
            "CONFIG_PRESENT user AGENTS.md",
            "CONFIG_PRESENT project other.md",
            record("project", "AGENTS.md", "ignored content")
        ].joined(separator: "\n")
        let parsed = AntigravityConfigParser.parseRecords(output: output, nonce: nonce)
        XCTAssertEqual(parsed.presentInstructions, ["AGENTS.md"])
        let parsedItems = AntigravityConfigParser.inventory(output: output, nonce: nonce)
        XCTAssertEqual(parsedItems.map(\.id), ["instructions:AGENTS.md"])
    }

    // MARK: - 4. Records, caps and presence

    func testConfigRecordsCapsAndPresentLine() {
        let output = [
            "CONFIG_USER_AGENT helper.md",
            "CONFIG_PRESENT project AGENTS.md",
            "CONFIG_PRESENT project AGENTS.md",
            "CONFIG_PRESENT user AGENTS.md",
            "CONFIG_PRESENT project other.md",
            "CONFIG_FILE project 4 broken",
            record("project", "notes with spaces.txt", "hello"),
            record("user", "~/.gemini/config/hooks.json", "wrong", nonce: "ffffffffffffffff"),
            record("project", "mcp_config.json", #"{"mcpServers":{"docs":{"url":"https://docs.example"}}}"#)
        ].joined(separator: "\n")
        let bundle = AntigravityConfigParser.parseRecords(output: output, nonce: nonce)
        XCTAssertEqual(bundle.presentInstructions, ["AGENTS.md"])
        XCTAssertEqual(bundle.records.map(\.label), ["notes with spaces.txt", "mcp_config.json"])
        XCTAssertEqual(bundle.records.map(\.scope), [.project, .project])
        XCTAssertEqual(bundle.records[0].content, "hello")
        XCTAssertEqual(bundle.records[0].declaredBytes, 5)
        XCTAssertFalse(bundle.records.contains { $0.content == "wrong" })

        let huge = String(repeating: "a", count: 70000)
        let capped = AntigravityConfigParser.parseRecords(
            output: record("project", "mcp_config.json", huge, declared: 70000),
            nonce: nonce
        )
        XCTAssertEqual(capped.records.count, 1)
        XCTAssertEqual(capped.records[0].content.utf8.count, AntigravityHarnessLimits.maxConfigFileBytes)
        XCTAssertEqual(capped.records[0].declaredBytes, 70000)

        let budgetRecords = (0..<4).map { index in
            record("project", "file\(index).txt", String(repeating: "b", count: 60000))
        } + [
            record("project", "file4.txt", String(repeating: "c", count: 30000)),
            record("project", "file5.txt", "small")
        ]
        let budgetBundle = AntigravityConfigParser.parseRecords(output: budgetRecords.joined(separator: "\n"), nonce: nonce)
        XCTAssertEqual(budgetBundle.records.count, 4)
        XCTAssertEqual(budgetBundle.records.map(\.label), ["file0.txt", "file1.txt", "file2.txt", "file3.txt"])
        XCTAssertEqual(AntigravityHarnessLimits.maxConfigFileBytes, 65536)
        XCTAssertEqual(AntigravityHarnessLimits.maxConfigTotalBytes, 262144)
        XCTAssertEqual(AntigravityHarnessLimits.maxSkillFiles, 50)
        XCTAssertTrue(AntigravityConfigParser.inventory(AntigravityConfigBundle(records: [], presentInstructions: [])).isEmpty)
        XCTAssertTrue(AntigravityConfigParser.inventory(output: "", nonce: nonce).isEmpty)
    }

    // MARK: - 5. Config script

    func testConfigScriptAllowedPathsQuotesBoundsAndNoOtherHomeDirs() {
        let directory = "/tmp/a b'c;$(id)"
        let script = AntigravityHarnessCommandBuilder.config(directory: directory, nonce: nonce)
        XCTAssertTrue(script.hasPrefix("# qc:antigravity-config"))
        XCTAssertFalse(script.hasSuffix("\n"))
        let tokens = [
            "dir='/tmp/a b'\\''c;$(id)'",
            "CONFIG_PRESENT project AGENTS.md",
            "[ -f \"$dir/AGENTS.md\" ]",
            ".agents/hooks.json",
            "mcp_config.json",
            "$HOME/.gemini/config/hooks.json",
            "$HOME/.gemini/config/mcp_config.json",
            "\"$dir\"/.agents/skills/*/SKILL.md",
            "$HOME/.gemini/config/skills/*/SKILL.md",
            "$HOME/.agents/skills/*/SKILL.md",
            "SKILL.md",
            "CONFIG_FILE",
            "CONFIG_END \(nonce)",
            "65536",
            "262144",
            "head -c",
            "wc -c",
            "basename",
            "dirname",
            "budget=$((budget - size))",
            "[ \"$size\" -gt \"$budget\" ] && return 0",
            "__QC_DONE_\(nonce) 0"
        ]
        for token in tokens {
            XCTAssertTrue(script.contains(token), "Config script missing \(token)")
        }
        XCTAssertEqual(script.components(separatedBy: "[ \"$count\" -ge 50 ]").count - 1, 3)
        XCTAssertEqual(script.components(separatedBy: "count=0").count - 1, 3)
        for banned in [
            "~/.gemini/antigravity", ".claude", ".codex", "auth", "find ", "CONFIG_USER_AGENT",
            "--dangerously-skip-permissions", "--sandbox", "--continue", "--conversation",
            "--project", "--input-format", "--trust", "--full-auto", "--approve-for-me",
            "--danger-full-access", "--yolo", "AskUserQuestion"
        ] {
            XCTAssertFalse(script.contains(banned), "Config script must not contain \(banned)")
        }
    }

    // MARK: - 6. Capability matrix and copy

    func testCapabilityMatrixAndLimitationCopy() {
        XCTAssertEqual(
            AntigravityHarness.capabilities,
            AntigravityCapabilities(
                supportsNativeSessions: false,
                supportsStructuredStream: true,
                supportsConfigInventory: true,
                supportsHeadlessPrompt: true,
                supportsResume: false,
                supportsQuestions: true,
                supportsMultiSelectQuestions: true
            )
        )
        let kindCapabilities = HarnessKind.antigravity.capabilities
        XCTAssertNotNil(kindCapabilities)
        if let kindCapabilities {
            XCTAssertFalse(kindCapabilities.supportsNativeSessions)
            XCTAssertTrue(kindCapabilities.supportsStructuredStream)
            XCTAssertTrue(kindCapabilities.supportsHeadlessPrompt)
            XCTAssertFalse(kindCapabilities.supportsResume)
            XCTAssertTrue(kindCapabilities.supportsQuestions)
            XCTAssertTrue(kindCapabilities.supportsMultiSelectQuestions)
            XCTAssertEqual(kindCapabilities.defaultCommand, "agy")
            XCTAssertEqual(kindCapabilities.postures, [.readOnly, .workspaceWrite])
        }
        XCTAssertEqual(
            AntigravityHarness.limitationES,
            "Las conversaciones usan `agy acp`: las preguntas llegan como formularios ACP y se responden en la app. Las aprobaciones de herramientas se rechazan automáticamente (no son preguntas). `agy -p` no puede responder `ask_question`. No se listan sesiones nativas."
        )
        XCTAssertEqual(
            AntigravityHarness.limitationEN,
            "Conversations use `agy acp`: questions arrive as ACP forms and are answered in the app. Tool approvals are rejected automatically (they are not questions). `agy -p` cannot answer `ask_question`. Native sessions are not listed."
        )
        XCTAssertEqual(
            AntigravityHarness.headlessQuestionNoticeES,
            "En modo headless `agy` no puede responder `ask_question` (se descarta sola)."
        )
        XCTAssertEqual(
            AntigravityHarness.headlessQuestionNoticeEN,
            "In headless mode `agy` cannot answer `ask_question` (it dismisses it on its own)."
        )
        withLanguage(.spanish) {
            XCTAssertEqual(
                AntigravityPromptError.promptStartsWithDash.message,
                "El mensaje no puede empezar por «-»."
            )
            XCTAssertEqual(
                HarnessChatFailure.invalidPrompt.message,
                "El mensaje no puede empezar por «-»."
            )
        }
        withLanguage(.english) {
            XCTAssertEqual(
                AntigravityPromptError.promptStartsWithDash.message,
                "The message cannot start with “-”."
            )
            XCTAssertEqual(
                HarnessChatFailure.invalidPrompt.message,
                "The message cannot start with “-”."
            )
        }
        XCTAssertEqual(HarnessChatFailure.invalidPrompt.persistenceCode, "invalidPrompt")
    }
}
