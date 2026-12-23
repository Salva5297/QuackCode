import Foundation
import XCTest
@testable import QuackCodeCore

final class CodexHarnessConfigTests: XCTestCase {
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

    private func inventory(records: [CodexConfigRecord]) -> [HarnessConfigItem] {
        CodexConfigParser.inventory(CodexConfigBundle(records: records))
    }

    // MARK: - 1. Scalars and MCP tables

    func testConfigScalarsAndMCPTables() {
        let full = """
        model = "gpt-5.2-codex"
        model_provider = "openai"
        approval_policy = "on-request"
        sandbox_mode = "read-only"

        [mcp_servers.docs]
        url = "https://mcp.example.com/mcp"
        bearer_token_env_var = "SECRET_ENV"

        [mcp_servers.local]
        command = "npx"
        args = ["-y", "some-mcp"]
        env = { TOKEN = "SECRET" }

        [mcp_servers.local.env]
        TOKEN = "SECRET"
        """
        withLanguage(.english) {
            let items = CodexConfigParser.parseConfig(full, label: "~/.codex/config.toml", scope: "user")
            XCTAssertEqual(
                items.map(\.name),
                ["approval_policy", "model", "model_provider", "sandbox_mode", "docs", "local"]
            )
            let settings = Dictionary(uniqueKeysWithValues: items
                .filter { $0.category == .settings }
                .map { ($0.name, $0) })
            XCTAssertEqual(settings["approval_policy"]?.detail, "on-request")
            XCTAssertEqual(settings["model"]?.detail, "gpt-5.2-codex")
            XCTAssertEqual(settings["model_provider"]?.detail, "openai")
            XCTAssertEqual(settings["sandbox_mode"]?.detail, "read-only")
            for key in ["approval_policy", "model", "model_provider", "sandbox_mode"] {
                XCTAssertEqual(settings[key]?.id, "settings:user:~/.codex/config.toml:\(key)")
                XCTAssertEqual(settings[key]?.path, "~/.codex/config.toml")
                XCTAssertEqual(settings[key]?.scope, "user")
            }
            let mcp = Dictionary(uniqueKeysWithValues: items
                .filter { $0.category == .mcp }
                .map { ($0.name, $0) })
            XCTAssertEqual(mcp["docs"]?.detail, "http")
            XCTAssertEqual(mcp["docs"]?.id, "mcp:user:docs")
            XCTAssertEqual(mcp["local"]?.detail, "stdio")
            XCTAssertEqual(mcp["local"]?.id, "mcp:user:local")

            let fields = allFields(items)
            for token in ["SECRET", "SECRET_ENV", "TOKEN", "npx", "some-mcp", "env", "headers"] {
                XCTAssertFalse(fields.contains(token), "Config leaked \(token)")
            }

            let tolerant = """
            # comment
              model = "gpt-5.2-codex" # inline comment
            unknown_key = "ignored"
            malformed line without equals
            [mcp_servers.remote]
            url = "https://mcp.example.com/mcp"
            [mcp_servers.remote.env]
            TOKEN = "SECRET"
            """
            let tolerantItems = CodexConfigParser.parseConfig(
                tolerant,
                label: ".codex/config.toml",
                scope: "project"
            )
            XCTAssertEqual(tolerantItems.first { $0.name == "model" }?.detail, "gpt-5.2-codex")
            XCTAssertEqual(tolerantItems.first { $0.category == .mcp }?.name, "remote")
            XCTAssertEqual(tolerantItems.first { $0.category == .mcp }?.detail, "http")
            XCTAssertFalse(allFields(tolerantItems).contains("SECRET"))

            let shapes = """
            [mcp_servers.a]
            url = "https://a"
            [mcp_servers.b]
            command = "tool"
            [mcp_servers.c]
            command = "tool"
            url = "https://c"
            [mcp_servers.d]
            args = ["x"]
            """
            let shapeItems = CodexConfigParser.parseConfig(shapes, label: ".codex/config.toml", scope: "project")
                .filter { $0.category == .mcp }
            let details = Dictionary(uniqueKeysWithValues: shapeItems.map { ($0.name, $0.detail ?? "") })
            XCTAssertEqual(details["a"], "http")
            XCTAssertEqual(details["b"], "stdio")
            XCTAssertEqual(details["c"], "stdio")
            XCTAssertEqual(details["d"], "invalid type")

            XCTAssertTrue(CodexConfigParser.parseConfig("", label: "~/.codex/config.toml", scope: "user").isEmpty)
            XCTAssertTrue(CodexConfigParser.parseConfig("  \n# only a comment\n", label: "~/.codex/config.toml", scope: "user").isEmpty)

            let unparsed = CodexConfigParser.parseConfig("not toml here\n", label: "~/.codex/config.toml", scope: "user")
            XCTAssertEqual(unparsed.count, 1)
            XCTAssertEqual(unparsed.first?.category, .settings)
            XCTAssertEqual(unparsed.first?.id, "settings:user:~/.codex/config.toml:unparsed")
            XCTAssertEqual(unparsed.first?.name, "config (unparsed)")
            XCTAssertNil(unparsed.first?.detail)
            XCTAssertEqual(unparsed.first?.path, "~/.codex/config.toml")
            XCTAssertEqual(unparsed.first?.scope, "user")

            let onlyUnknown = CodexConfigParser.parseConfig("foo = \"bar\"\n", label: ".codex/config.toml", scope: "project")
            XCTAssertEqual(onlyUnknown.count, 1)
            XCTAssertEqual(onlyUnknown.first?.name, "config (unparsed)")
        }

        withLanguage(.spanish) {
            let shapes = """
            [mcp_servers.d]
            args = ["x"]
            """
            let invalid = CodexConfigParser.parseConfig(shapes, label: ".codex/config.toml", scope: "project")
            XCTAssertEqual(invalid.first?.detail, "tipo no válido")
            let unparsed = CodexConfigParser.parseConfig("not toml here\n", label: "~/.codex/config.toml", scope: "user")
            XCTAssertEqual(unparsed.first?.name, "config (sin analizar)")
        }
    }

    // MARK: - 2. Records and inventory order

    func testConfigRecordsAndInventoryOrder() throws {
        let projectSkill = "---\nname: Reviewer\ndescription: Reviews code\n---\nBody\n"
        let userSkill = "---\nname: Helper\ndescription: Helps out\n---\nBody\n"
        let records = [
            record("project", "AGENTS.md", "# Project\n"),
            record("user", "~/.codex/AGENTS.md", "# User\n"),
            record("project", ".codex/config.toml", "model = \"gpt-5.2-codex\"\n[mcp_servers.local]\ncommand = \"npx\"\n"),
            record("user", "~/.codex/config.toml", "approval_policy = \"on-request\"\nmodel = \"gpt-5.2-codex\"\n[mcp_servers.docs]\nurl = \"https://mcp.example.com/mcp\"\n"),
            record("project", ".agents/skills/reviewer/SKILL.md", projectSkill),
            record("user", "~/.agents/skills/helper/SKILL.md", userSkill),
            record("project", "notes with spaces.txt", "unknown label"),
            record("user", "AGENTS.md", "wrong nonce", nonce: "ffffffffffffffff"),
            "CONFIG_FILE project 4 broken",
            "CONFIG_USER_AGENT helper.md"
        ]
        let output = records.joined(separator: "\n")
        let bundle = CodexConfigParser.parseRecords(output: output, nonce: nonce)
        XCTAssertEqual(bundle.records.count, 7)
        XCTAssertFalse(bundle.records.contains { $0.content == "wrong nonce" })
        XCTAssertEqual(bundle.records.map(\.label), [
            "AGENTS.md",
            "~/.codex/AGENTS.md",
            ".codex/config.toml",
            "~/.codex/config.toml",
            ".agents/skills/reviewer/SKILL.md",
            "~/.agents/skills/helper/SKILL.md",
            "notes with spaces.txt"
        ])
        XCTAssertEqual(bundle.records.map(\.scope), [.project, .user, .project, .user, .project, .user, .project])
        XCTAssertEqual(bundle.records[0].declaredBytes, "# Project\n".utf8.count)

        let items = CodexConfigParser.inventory(output: output, nonce: nonce)
        XCTAssertEqual(items.map(\.id), [
            "instructions:AGENTS.md",
            "instructions:~/.codex/AGENTS.md",
            "settings:project:.codex/config.toml:model",
            "settings:user:~/.codex/config.toml:approval_policy",
            "settings:user:~/.codex/config.toml:model",
            "mcp:project:local",
            "mcp:user:docs",
            "skill:project:reviewer",
            "skill:user:helper"
        ])
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        XCTAssertEqual(byID["settings:project:.codex/config.toml:model"]?.detail, "gpt-5.2-codex")
        XCTAssertEqual(byID["settings:user:~/.codex/config.toml:approval_policy"]?.detail, "on-request")
        XCTAssertEqual(byID["mcp:project:local"]?.detail, "stdio")
        XCTAssertEqual(byID["mcp:project:local"]?.scope, "project")
        XCTAssertEqual(byID["mcp:user:docs"]?.detail, "http")
        XCTAssertEqual(byID["mcp:user:docs"]?.scope, "user")
        XCTAssertEqual(byID["skill:project:reviewer"]?.scope, "project")
        XCTAssertEqual(byID["skill:user:helper"]?.path, "~/.agents/skills/helper/SKILL.md")
        XCTAssertFalse(byID["instructions:AGENTS.md"] == nil)
        XCTAssertEqual(byID["instructions:AGENTS.md"]?.detail, "10 bytes")

        let huge = String(repeating: "a", count: 70000)
        let capped = CodexConfigParser.parseRecords(
            output: record("project", "AGENTS.md", huge, declared: 70000),
            nonce: nonce
        )
        XCTAssertEqual(capped.records.count, 1)
        XCTAssertEqual(capped.records[0].content.utf8.count, CodexHarnessLimits.maxConfigFileBytes)
        XCTAssertEqual(capped.records[0].declaredBytes, 70000)

        let budgetRecords = (0..<4).map { index in
            record("project", "file\(index).txt", String(repeating: "b", count: 60000))
        } + [
            record("project", "file4.txt", String(repeating: "c", count: 30000)),
            record("project", "file5.txt", "small")
        ]
        let budgetBundle = CodexConfigParser.parseRecords(output: budgetRecords.joined(separator: "\n"), nonce: nonce)
        XCTAssertEqual(budgetBundle.records.count, 4)
        XCTAssertEqual(budgetBundle.records.map(\.label), ["file0.txt", "file1.txt", "file2.txt", "file3.txt"])
        XCTAssertEqual(CodexHarnessLimits.maxConfigFileBytes, 65536)
        XCTAssertEqual(CodexHarnessLimits.maxConfigTotalBytes, 262144)
    }

    // MARK: - 3. Skills

    func testSkillsDiscoveryAndFrontmatter() {
        let withMeta = "---\nname: Reviewer Pro\ndescription: Reviews pull requests\n---\nBody\n"
        let noMeta = "Just instructions\n"
        let malformed = "---\nnot a pair\n---\nBody\n"
        let items = inventory(records: [
            CodexConfigRecord(scope: .project, label: ".agents/skills/reviewer/SKILL.md", content: withMeta, declaredBytes: withMeta.utf8.count),
            CodexConfigRecord(scope: .project, label: ".agents/skills/plain/SKILL.md", content: noMeta, declaredBytes: nil),
            CodexConfigRecord(scope: .project, label: ".agents/skills/broken/SKILL.md", content: malformed, declaredBytes: nil),
            CodexConfigRecord(scope: .user, label: "~/.agents/skills/helper/SKILL.md", content: "---\ndescription: Helps out\n---\n", declaredBytes: nil)
        ])
        XCTAssertTrue(items.allSatisfy { $0.category == .skills })
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        XCTAssertEqual(byID["skill:project:reviewer"]?.name, "Reviewer Pro")
        XCTAssertEqual(byID["skill:project:reviewer"]?.detail, "Reviews pull requests")
        XCTAssertEqual(byID["skill:project:reviewer"]?.path, ".agents/skills/reviewer/SKILL.md")
        XCTAssertEqual(byID["skill:project:plain"]?.name, "plain")
        XCTAssertNil(byID["skill:project:plain"]?.detail)
        XCTAssertEqual(byID["skill:project:broken"]?.name, "broken")
        XCTAssertNil(byID["skill:project:broken"]?.detail)
        let user = byID["skill:user:helper"]
        XCTAssertEqual(user?.name, "helper")
        XCTAssertEqual(user?.detail, "Helps out")
        XCTAssertEqual(user?.scope, "user")
        XCTAssertEqual(user?.path, "~/.agents/skills/helper/SKILL.md")
        XCTAssertEqual(items.map(\.id), [
            "skill:project:broken",
            "skill:project:plain",
            "skill:project:reviewer",
            "skill:user:helper"
        ])

        let direct = CodexConfigParser.parseSkill(withMeta, label: ".agents/skills/reviewer/SKILL.md", scope: "project")
        XCTAssertEqual(direct, byID["skill:project:reviewer"])
        let directUser = CodexConfigParser.parseSkill("No frontmatter\n", label: "~/.agents/skills/direct/SKILL.md", scope: "user")
        XCTAssertEqual(directUser.id, "skill:user:direct")
        XCTAssertEqual(directUser.name, "direct")
        XCTAssertNil(directUser.detail)
        XCTAssertEqual(CodexHarnessLimits.maxSkillFiles, 50)
    }

    // MARK: - 4. AGENTS presence and caps

    func testAgentsPresenceAndCaps() {
        let items = inventory(records: [
            CodexConfigRecord(scope: .project, label: "AGENTS.md", content: "abc", declaredBytes: nil),
            CodexConfigRecord(scope: .user, label: "~/.codex/AGENTS.md", content: "12345", declaredBytes: 5)
        ])
        XCTAssertEqual(items.map(\.id), ["instructions:AGENTS.md", "instructions:~/.codex/AGENTS.md"])
        XCTAssertEqual(items[0].detail, "3 bytes")
        XCTAssertEqual(items[0].name, "AGENTS.md")
        XCTAssertEqual(items[0].scope, "project")
        XCTAssertEqual(items[1].detail, "5 bytes")
        XCTAssertEqual(items[1].name, "~/.codex/AGENTS.md")
        XCTAssertEqual(items[1].scope, "user")

        let zeroByte = inventory(records: [
            CodexConfigRecord(scope: .project, label: "AGENTS.md", content: "", declaredBytes: 0)
        ])
        XCTAssertEqual(zeroByte.count, 1)
        XCTAssertEqual(zeroByte.first?.id, "instructions:AGENTS.md")
        XCTAssertEqual(zeroByte.first?.detail, "0 bytes")
        XCTAssertEqual(zeroByte.first?.category, .instructions)

        let missing = inventory(records: [
            CodexConfigRecord(scope: .project, label: "AGENTS.md", content: "present", declaredBytes: nil)
        ])
        XCTAssertEqual(missing.count, 1)
        XCTAssertNil(missing.first { $0.id == "instructions:~/.codex/AGENTS.md" })

        let emptyConfig = inventory(records: [
            CodexConfigRecord(scope: .project, label: ".codex/config.toml", content: "# only comments\n", declaredBytes: nil)
        ])
        XCTAssertTrue(emptyConfig.isEmpty)

        let oversized = String(repeating: "x", count: 70000)
        let capped = inventory(records: [
            CodexConfigRecord(scope: .user, label: "~/.codex/AGENTS.md", content: oversized, declaredBytes: 65536)
        ])
        XCTAssertEqual(capped.first?.detail, "65536 bytes")

        let parsed = CodexConfigParser.parseRecords(
            output: record("project", "AGENTS.md", "", declared: 0),
            nonce: nonce
        )
        XCTAssertEqual(parsed.records.count, 1)
        XCTAssertEqual(parsed.records.first?.declaredBytes, 0)
        XCTAssertEqual(parsed.records.first?.content, "")
    }

    // MARK: - 5. Config script

    func testConfigScriptUsesCodexHomeAndAllowedPaths() {
        let directory = "/tmp/a b'c;$(id)"
        let script = CodexHarnessCommandBuilder.config(directory: directory, nonce: nonce)
        XCTAssertTrue(script.hasPrefix("# qc:codex-config"))
        XCTAssertFalse(script.hasSuffix("\n"))
        let tokens = [
            "dir='/tmp/a b'\\''c;$(id)'",
            "codex_home=\"${CODEX_HOME:-$HOME/.codex}\"",
            "$codex_home/config.toml",
            "$codex_home/AGENTS.md",
            ".codex/config.toml",
            "AGENTS.md",
            ".agents/skills",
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
        XCTAssertEqual(script.components(separatedBy: "[ \"$count\" -ge 50 ]").count - 1, 2)
        XCTAssertEqual(script.components(separatedBy: "count=0").count - 1, 2)
        for banned in ["auth.json", ".ssh", ".claude", ".claude.json", "find ", "CONFIG_USER_AGENT"] {
            XCTAssertFalse(script.contains(banned), "Config script must not contain \(banned)")
        }
    }

    // MARK: - 6. Secrets and fallback

    func testConfigSecretSentinelNeverRendered() {
        withLanguage(.english) {
            let content = """
            model = "gpt-5.2-codex"
            [mcp_servers.a]
            url = "https://mcp.example.com/mcp?token=SECRET_URL"
            bearer_token_env_var = "SECRET_ENV"
            http_headers = { Authorization = "Bearer SECRET" }
            env = { TOKEN = "SECRET" }
            env_vars = ["SECRET"]
            args = ["SECRET_ARG"]
            [mcp_servers.b]
            command = "npx"
            args = ["SECRET_ARG"]
            [mcp_servers.a.env]
            TOKEN = "SECRET"
            """
            let items = CodexConfigParser.parseConfig(content, label: "~/.codex/config.toml", scope: "user")
            XCTAssertEqual(items.filter { $0.category == .mcp }.map(\.name), ["a", "b"])
            XCTAssertEqual(items.first { $0.name == "a" }?.detail, "http")
            XCTAssertEqual(items.first { $0.name == "b" }?.detail, "stdio")
            let fields = allFields(items)
            for token in [
                "SECRET", "SECRET_ENV", "SECRET_URL", "SECRET_ARG",
                "Bearer", "Authorization", "TOKEN", "npx", "env", "headers"
            ] {
                XCTAssertFalse(fields.contains(token), "Secret/config field leaked \(token)")
            }

            let unparsed = CodexConfigParser.parseConfig(
                "not toml here\n",
                label: "~/.codex/config.toml",
                scope: "user"
            )
            XCTAssertEqual(unparsed.first?.name, "config (unparsed)")
            XCTAssertEqual(unparsed.first?.id, "settings:user:~/.codex/config.toml:unparsed")

            XCTAssertTrue(CodexConfigParser.inventory(output: "", nonce: nonce).isEmpty)
            XCTAssertTrue(CodexConfigParser.inventory(CodexConfigBundle(records: [])).isEmpty)
        }

        withLanguage(.spanish) {
            let unparsed = CodexConfigParser.parseConfig(
                "not toml here\n",
                label: "~/.codex/config.toml",
                scope: "user"
            )
            XCTAssertEqual(unparsed.first?.name, "config (sin analizar)")
        }
    }
}
