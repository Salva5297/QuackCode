import Foundation
import XCTest
@testable import QuackCodeCore

final class ClaudeHarnessConfigTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private let settingsJSON = """
    {
      "model": "claude-sonnet-4-5",
      "permissions": {"allow": ["Read", "Bash(npm test)"], "deny": []},
      "hooks": {
        "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "./scripts/check.sh"}]}],
        "Stop": [{"hooks": [{"type": "command", "command": "say done"}]}],
        "SessionStart": [{"hooks": [{"type": "http", "url": "https://example.invalid/hook"}]}]
      }
    }
    """

    private let mcpJSON = """
    {"mcpServers": {
      "docs": {"type": "http", "url": "https://mcp.example.com/sse", "headers": {"Authorization": "Bearer SECRET"}},
      "local-tools": {"command": "npx", "args": ["-y", "some-mcp"], "env": {"TOKEN": "SECRET"}}
    }}
    """

    private let agentMarkdown = """
    ---
    name: reviewer
    description: Reviews pull requests
    tools: Read, Grep
    model: sonnet
    ---
    You review code.
    """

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

    private func inventory(records: [ClaudeConfigRecord], userAgents: [String] = []) -> [HarnessConfigItem] {
        ClaudeConfigParser.inventory(ClaudeConfigBundle(records: records, userAgentNames: userAgents))
    }

    // MARK: - 1. Settings and hooks

    func testSettingsHooksCountsAndUnreadableTolerated() {
        withLanguage(.english) {
            let items = inventory(records: [
                ClaudeConfigRecord(
                    scope: .project,
                    label: ".claude/settings.json",
                    content: settingsJSON,
                    declaredBytes: settingsJSON.utf8.count
                )
            ])
            let hooks = items.filter { $0.category == .hooks }
            XCTAssertEqual(Set(hooks.map(\.name)), ["PreToolUse", "Stop", "SessionStart"])
            XCTAssertEqual(hooks.count, 3)
            for hook in hooks {
                XCTAssertEqual(hook.detail, "1 handler", "Unexpected detail for \(hook.name)")
            }
            let settings = items.first { $0.category == .settings }
            XCTAssertEqual(settings?.name, "Project settings")
            XCTAssertEqual(settings?.detail, "claude-sonnet-4-5")
            XCTAssertFalse(allFields(items).contains("./scripts/check.sh"))
            XCTAssertFalse(allFields(items).contains("example.invalid"))
            XCTAssertFalse(allFields(items).contains("say done"))

            let shapes = """
            {"hooks": {
              "PreToolUse": [{"hooks": [{"type": "command"}, {"type": "http"}]}],
              "Stop": [{"type": "command"}],
              "X": {"hooks": [{"type": "command"}]},
              "Y": "bad",
              "Z": []
            }}
            """
            let shapeItems = ClaudeConfigParser.parseSettings(shapes, label: ".claude/settings.json", scope: "project")
            let counts = Dictionary(uniqueKeysWithValues: shapeItems
                .filter { $0.category == .hooks }
                .map { ($0.name, $0.detail ?? "") })
            XCTAssertEqual(counts["PreToolUse"], "2 handlers")
            XCTAssertEqual(counts["Stop"], "1 handler")
            XCTAssertEqual(counts["X"], "1 handler")
            XCTAssertEqual(counts["Y"], "0 handlers")
            XCTAssertEqual(counts["Z"], "0 handlers")

            let unreadable = ClaudeConfigParser.parseSettings("{bad", label: ".claude/settings.json", scope: "project")
            XCTAssertEqual(unreadable.count, 1)
            XCTAssertEqual(unreadable.first?.category, .settings)
            XCTAssertEqual(unreadable.first?.name, "Settings (unreadable)")
            XCTAssertEqual(unreadable.first?.path, ".claude/settings.json")
            XCTAssertTrue(unreadable.filter { $0.category == .hooks }.isEmpty)

            let nonObject = ClaudeConfigParser.parseSettings("[]", label: ".claude/settings.json", scope: "project")
            XCTAssertEqual(nonObject.count, 1)
            XCTAssertEqual(nonObject.first?.name, "Settings (unreadable)")
        }

        withLanguage(.spanish) {
            let unreadable = ClaudeConfigParser.parseSettings("{bad", label: ".claude/settings.json", scope: "project")
            XCTAssertEqual(unreadable.first?.name, "Ajustes (ilegible)")
            let hooks = ClaudeConfigParser.parseSettings(
                #"{"hooks":{"Stop":[{"hooks":[{"type":"command"}]}]}}"#,
                label: ".claude/settings.json",
                scope: "project"
            )
            let hook = hooks.first { $0.category == .hooks }
            XCTAssertEqual(hook?.detail, "1 manejador")
            let two = ClaudeConfigParser.parseSettings(
                #"{"hooks":{"Stop":[{"hooks":[{"type":"command"},{"type":"http"}]}]}}"#,
                label: ".claude/settings.json",
                scope: "project"
            )
            XCTAssertEqual(two.first { $0.category == .hooks }?.detail, "2 manejadores")
        }
    }

    // MARK: - 2. MCP

    func testMCPNamesTypesAndNoSecrets() {
        withLanguage(.english) {
            let items = ClaudeConfigParser.parseMCP(mcpJSON)
            XCTAssertEqual(items.map(\.name), ["docs", "local-tools"])
            XCTAssertEqual(items.map(\.detail), ["http", "stdio"])
            let fields = allFields(items)
            for secret in ["SECRET", "Authorization", "TOKEN", "npx", "some-mcp", "headers", "env"] {
                XCTAssertFalse(fields.contains(secret), "MCP inventory leaked \(secret)")
            }

            let explicit = ClaudeConfigParser.parseMCP("""
            {"mcpServers": {
              "a": {"type": "sse", "url": "https://a"},
              "b": {"type": "ws", "url": "wss://b"},
              "c": {"type": "grpc", "command": "tool"},
              "d": {"url": "https://d"},
              "e": {"command": "cmd"}
            }}
            """)
            let details = Dictionary(uniqueKeysWithValues: explicit.map { ($0.name, $0.detail ?? "") })
            XCTAssertEqual(details["a"], "sse")
            XCTAssertEqual(details["b"], "ws")
            XCTAssertEqual(details["c"], "invalid type")
            XCTAssertEqual(details["d"], "invalid type")
            XCTAssertEqual(details["e"], "stdio")

            let invalid = ClaudeConfigParser.parseMCP("{bad")
            XCTAssertEqual(invalid.count, 1)
            XCTAssertEqual(invalid.first?.name, "MCP (unreadable)")
            XCTAssertEqual(invalid.first?.category, .mcp)
            XCTAssertTrue(ClaudeConfigParser.parseMCP(#"{"mcpServers":{}}"#).isEmpty)
        }

        withLanguage(.spanish) {
            let invalid = ClaudeConfigParser.parseMCP("{bad")
            XCTAssertEqual(invalid.first?.name, "MCP (ilegible)")
            let badType = ClaudeConfigParser.parseMCP(#"{"mcpServers":{"x":{"url":"https://x"}}}"#)
            XCTAssertEqual(badType.first?.detail, "tipo no válido")
        }
    }

    // MARK: - 3. Agents

    func testAgentFrontmatterAndFallbacks() {
        withLanguage(.english) {
            let items = inventory(records: [
                ClaudeConfigRecord(
                    scope: .project,
                    label: ".claude/agents/reviewer.md",
                    content: agentMarkdown,
                    declaredBytes: agentMarkdown.utf8.count
                ),
                ClaudeConfigRecord(
                    scope: .project,
                    label: ".claude/agents/heading.md",
                    content: "# My Agent\nSome text.\n",
                    declaredBytes: nil
                ),
                ClaudeConfigRecord(
                    scope: .project,
                    label: ".claude/agents/tools.md",
                    content: "---\nname: tools-only\ntools: Read, Grep\nmodel: sonnet\n---\nBody\n",
                    declaredBytes: nil
                ),
                ClaudeConfigRecord(
                    scope: .project,
                    label: ".claude/agents/plain.md",
                    content: "Nothing special here.\n",
                    declaredBytes: nil
                )
            ], userAgents: ["helper.md"])
            let agents = Dictionary(uniqueKeysWithValues: items
                .filter { $0.category == .agents }
                .map { ($0.id, $0) })
            XCTAssertEqual(agents["agent:project:reviewer.md"]?.name, "reviewer")
            XCTAssertEqual(agents["agent:project:reviewer.md"]?.detail, "Reviews pull requests")
            XCTAssertEqual(agents["agent:project:heading.md"]?.name, "My Agent")
            XCTAssertNil(agents["agent:project:heading.md"]?.detail)
            XCTAssertEqual(agents["agent:project:tools.md"]?.name, "tools-only")
            XCTAssertEqual(agents["agent:project:tools.md"]?.detail, "tools: Read, Grep · model: sonnet")
            XCTAssertEqual(agents["agent:project:plain.md"]?.name, "plain")
            XCTAssertNil(agents["agent:project:plain.md"]?.detail)

            let user = agents["agent:user:helper"]
            XCTAssertEqual(user?.name, "helper")
            XCTAssertEqual(user?.scope, "user")
            XCTAssertEqual(user?.path, "~/.claude/agents/helper.md")
            XCTAssertNil(user?.detail)

            let bundle = ClaudeConfigParser.parseRecords(
                output: [
                    "CONFIG_USER_AGENT helper.md",
                    "CONFIG_USER_AGENT other.md",
                    "CONFIG_USER_AGENT helper.md"
                ].joined(separator: "\n"),
                nonce: nonce
            )
            XCTAssertEqual(bundle.userAgentNames, ["helper.md", "other.md"])
        }
    }

    // MARK: - 4. Instructions and caps

    func testInstructionsPresenceAndMissingFiles() {
        withLanguage(.english) {
            let items = inventory(records: [
                ClaudeConfigRecord(scope: .project, label: "CLAUDE.md", content: "12345", declaredBytes: 5),
                ClaudeConfigRecord(scope: .project, label: "AGENTS.md", content: "abc", declaredBytes: nil)
            ])
            XCTAssertEqual(items.count, 2)
            XCTAssertEqual(items.first { $0.name == "CLAUDE.md" }?.detail, "5 bytes")
            XCTAssertEqual(items.first { $0.name == "AGENTS.md" }?.detail, "3 bytes")
            XCTAssertTrue(ClaudeConfigParser.inventory(ClaudeConfigBundle(records: [], userAgentNames: [])).isEmpty)
            let noInstructions = inventory(records: [
                ClaudeConfigRecord(scope: .project, label: ".mcp.json", content: #"{"mcpServers":{}}"#, declaredBytes: 17)
            ])
            XCTAssertTrue(noInstructions.filter { $0.category == .instructions }.isEmpty)

            let huge = String(repeating: "a", count: 70000)
            let output = [
                record("project", "CLAUDE.md", huge, declared: 70000),
                record("project", ".claude/settings.json", huge, declared: 70000),
                record("project", ".mcp.json", huge, declared: 70000),
                record("project", "AGENTS.md", String(repeating: "z", count: 10)),
                "CONFIG_FILE project 4 broken",
                record("project", "CLAUDE.md", "wrong", nonce: "ffffffffffffffff")
            ].joined(separator: "\n")
            let bundle = ClaudeConfigParser.parseRecords(output: output, nonce: nonce)
            let claude = bundle.records.first { $0.label == "CLAUDE.md" }
            XCTAssertEqual(claude?.content.utf8.count, 65536)
            XCTAssertEqual(claude?.declaredBytes, 70000)
            let capped = ClaudeConfigParser.inventory(bundle)
            XCTAssertEqual(capped.first { $0.id == "instructions:CLAUDE.md" }?.detail, "70000 bytes")
            XCTAssertEqual(capped.first { $0.id == "settings:project:.claude/settings.json:unreadable" }?.name, "Settings (unreadable)")
            XCTAssertEqual(capped.first { $0.id == "mcp:unreadable" }?.name, "MCP (unreadable)")

            let full = String(repeating: "x", count: 65536)
            let budgetOutput = (0..<5).map { index in
                record("project", ".claude/agents/agent\(index).md", full, declared: 65536)
            }.joined(separator: "\n")
            let budgetBundle = ClaudeConfigParser.parseRecords(output: budgetOutput, nonce: nonce)
            XCTAssertEqual(budgetBundle.records.count, 4)
        }
    }

    // MARK: - 5. Records, inventory order and hook shapes

    func testConfigRecordsParsingAndInventoryOrder() {
        let spacedLabel = ".claude/agents/review agent.md"
        let spacedAgent = "---\nname: Spaced\ndescription: With space in path\n---\n"
        let output = [
            "CONFIG_USER_AGENT helper.md",
            record("project", "CLAUDE.md", "instructions"),
            record("project", ".claude/settings.json", settingsJSON),
            record("project", ".mcp.json", mcpJSON),
            record("project", ".claude/agents/reviewer.md", agentMarkdown),
            record("project", spacedLabel, spacedAgent),
            record("project", "WRONG.md", "ignored", nonce: "ffffffffffffffff")
        ].joined(separator: "\n")

        let bundle = ClaudeConfigParser.parseRecords(output: output, nonce: nonce)
        XCTAssertEqual(bundle.userAgentNames, ["helper.md"])
        XCTAssertTrue(bundle.records.contains { $0.label == spacedLabel && $0.content.contains("Spaced") })

        let items = ClaudeConfigParser.inventory(bundle)
        let ids = items.map(\.id)
        for expected in [
            "instructions:CLAUDE.md",
            "settings:project:.claude/settings.json",
            "hooks:project:.claude/settings.json:PreToolUse",
            "hooks:project:.claude/settings.json:SessionStart",
            "hooks:project:.claude/settings.json:Stop",
            "mcp:docs",
            "mcp:local-tools",
            "agent:project:reviewer.md",
            "agent:project:review agent.md",
            "agent:user:helper"
        ] {
            XCTAssertTrue(ids.contains(expected), "Missing inventory item \(expected)")
        }
        let user = items.first { $0.id == "agent:user:helper" }
        XCTAssertEqual(user?.name, "helper")
        XCTAssertEqual(user?.path, "~/.claude/agents/helper.md")
        XCTAssertEqual(user?.scope, "user")
        XCTAssertEqual(items.first { $0.id == "settings:project:.claude/settings.json" }?.scope, "project")

        let categories = items.map(\.category)
        let ranks = categories.map { category -> Int in
            switch category {
            case .instructions: return 0
            case .settings: return 1
            case .hooks: return 2
            case .mcp: return 3
            case .agents: return 4
            case .skills: return 5
            case .other: return 6
            }
        }
        XCTAssertEqual(ranks, ranks.sorted())

        XCTAssertEqual(ClaudeConfigParser.hookHandlers(eventValue: .null), 0)
        XCTAssertEqual(ClaudeConfigParser.hookHandlers(eventValue: .string("bad")), 0)
        XCTAssertEqual(ClaudeConfigParser.hookHandlers(eventValue: .array([])), 0)
        XCTAssertEqual(ClaudeConfigParser.hookHandlers(eventValue: .object(["type": .string("command")])), 1)
        XCTAssertEqual(
            ClaudeConfigParser.hookHandlers(eventValue: .object([
                "hooks": .array([
                    .object(["type": .string("command")]),
                    .object(["type": .string("http")])
                ])
            ])),
            2
        )
    }

    // MARK: - 6. Config script

    func testConfigScriptQuotesAndReadsOnlyAllowedPaths() {
        let directory = "/tmp/a b'c;$(id)"
        let script = ClaudeHarnessCommandBuilder.config(directory: directory, nonce: nonce)
        XCTAssertTrue(script.hasPrefix("# qc:claude-config"))
        XCTAssertTrue(script.contains("'/tmp/a b'\\''c;$(id)'"))
        for token in [
            "CLAUDE.md",
            "AGENTS.md",
            ".mcp.json",
            ".claude/settings.json",
            ".claude/settings.local.json",
            ".claude/agents",
            "$HOME/.claude/settings.json",
            "$HOME/.claude/agents/*.md",
            "CONFIG_FILE",
            "CONFIG_END \(nonce)",
            "CONFIG_USER_AGENT",
            "65536",
            "262144",
            "head -c",
            "wc -c",
            "basename",
            "budget=$((budget - size))",
            "[ \"$size\" -gt \"$budget\" ] && return 0",
            "[ \"$count\" -ge 50 ]",
            "count=0",
            "__QC_DONE_\(nonce) 0"
        ] {
            XCTAssertTrue(script.contains(token), "Missing script token \(token)")
        }
        XCTAssertEqual(script.components(separatedBy: "[ \"$count\" -ge 50 ]").count - 1, 2)
        XCTAssertEqual(script.components(separatedBy: "count=0").count - 1, 2)
        XCTAssertFalse(script.contains(".claude.json"))
        XCTAssertFalse(script.contains("find"))
        XCTAssertFalse(script.contains("cat ~/.claude"))
        XCTAssertFalse(script.hasSuffix("\n"))
    }
}
