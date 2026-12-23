import Foundation
import XCTest
@testable import QuackCodeCore

final class ClaudeHarnessCommandTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func connection(
        directory: String = "/Users/ana/proyecto",
        command: String = "/usr/local/bin/claude",
        model: String? = "claude-sonnet-4-5",
        posture: HarnessPosture = .readOnly
    ) -> HarnessConnection {
        HarnessConnection(
            name: "Work",
            kind: .claudeCode,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: directory,
            command: command,
            model: model,
            posture: posture,
            isDemo: false,
            lastChecked: nil,
            lastVersion: nil
        )
    }

    private func commandLine(in script: String) -> String {
        script.components(separatedBy: "\n")[1]
    }

    // MARK: - 1. New run script

    func testNewRunScriptExactQuotingAndPosture() {
        let prompt = "revisa 'esto'; rm -rf / && $(id)"
        let script = ClaudeHarnessCommandBuilder.run(
            prompt: prompt,
            connection: connection(),
            resumeSessionID: nil,
            nonce: nonce
        )
        let expectedCommand = "cd '/Users/ana/proyecto' && '/usr/local/bin/claude' -p --output-format stream-json --verbose --include-partial-messages --model 'claude-sonnet-4-5' --permission-mode plan -- 'revisa '\\''esto'\\''; rm -rf / && $(id)'"
        let expectedMarker = "printf '\\n__QC_DONE_0123456789abcdef %d\\n' $?"
        XCTAssertEqual(script, ["# qc:claude-run", expectedCommand, expectedMarker].joined(separator: "\n"))
        XCTAssertFalse(script.hasSuffix("\n"))
        XCTAssertFalse(script.contains("--allowedTools"))
        XCTAssertFalse(script.contains("--continue"))
        XCTAssertTrue(script.contains(" -- '"))

        let noModel = ClaudeHarnessCommandBuilder.run(
            prompt: "hola",
            connection: connection(command: "claude", model: nil),
            resumeSessionID: nil,
            nonce: nonce
        )
        XCTAssertEqual(
            commandLine(in: noModel),
            "cd '/Users/ana/proyecto' && 'claude' -p --output-format stream-json --verbose --include-partial-messages --permission-mode plan -- 'hola'"
        )
        XCTAssertFalse(noModel.contains("--model"))

        let emptyModel = ClaudeHarnessCommandBuilder.run(
            prompt: "hola",
            connection: connection(model: "   "),
            resumeSessionID: nil,
            nonce: nonce
        )
        XCTAssertFalse(emptyModel.contains("--model"))
    }

    // MARK: - 2. Workspace edits and resume

    func testWorkspaceWriteAndResumeScript() {
        let resumeID = "22222222-2222-4222-8222-222222222222"
        let script = ClaudeHarnessCommandBuilder.run(
            prompt: "sigue",
            connection: connection(model: nil, posture: .workspaceWrite),
            resumeSessionID: resumeID,
            nonce: nonce
        )
        XCTAssertEqual(
            commandLine(in: script),
            "cd '/Users/ana/proyecto' && '/usr/local/bin/claude' -p --output-format stream-json --verbose --include-partial-messages --permission-mode acceptEdits --resume '22222222-2222-4222-8222-222222222222' -- 'sigue'"
        )
        XCTAssertFalse(script.contains("--continue"))

        let injected = ClaudeHarnessCommandBuilder.run(
            prompt: "go",
            connection: connection(),
            resumeSessionID: "abc'def",
            nonce: nonce
        )
        XCTAssertTrue(commandLine(in: injected).contains("--resume 'abc'\\''def' -- 'go'"))

        let withNewline = ClaudeHarnessCommandBuilder.run(
            prompt: "go",
            connection: connection(),
            resumeSessionID: "bad\nid",
            nonce: nonce
        )
        XCTAssertFalse(withNewline.contains("--resume"))
        XCTAssertTrue(commandLine(in: withNewline).hasSuffix(" -- 'go'"))

        let emptyResume = ClaudeHarnessCommandBuilder.run(
            prompt: "go",
            connection: connection(),
            resumeSessionID: "   ",
            nonce: nonce
        )
        XCTAssertFalse(emptyResume.contains("--resume"))
    }

    // MARK: - 3. Config script

    func testConfigScriptQuotesDirectoryAndReadsAllowedPaths() {
        let directory = "/tmp/a b'c;$(id)"
        let script = ClaudeHarnessCommandBuilder.config(directory: directory, nonce: nonce)
        XCTAssertTrue(script.hasPrefix("# qc:claude-config"))
        XCTAssertTrue(script.contains("'/tmp/a b'\\''c;$(id)'"))
        for token in [
            "CLAUDE.md", "AGENTS.md", ".mcp.json",
            ".claude/settings.json", ".claude/settings.local.json", ".claude/agents",
            "$HOME/.claude/settings.json", "$HOME/.claude/agents/*.md",
            "CONFIG_FILE", "CONFIG_END \(nonce)", "CONFIG_USER_AGENT",
            "65536", "262144", "head -c", "wc -c", "basename",
            "budget=$((budget - size))",
            "[ \"$size\" -gt \"$budget\" ] && return 0",
            "__QC_DONE_\(nonce) 0"
        ] {
            XCTAssertTrue(script.contains(token), "Missing config script token \(token)")
        }
        XCTAssertEqual(script.components(separatedBy: "[ \"$count\" -ge 50 ]").count - 1, 2)
        XCTAssertEqual(script.components(separatedBy: "count=0").count - 1, 2)
        XCTAssertFalse(script.contains(".claude.json"))
        XCTAssertFalse(script.contains("--continue"))
        XCTAssertFalse(script.contains("bypass"))
    }

    // MARK: - 4. Sessions and read scripts

    func testSessionsAndReadScripts() {
        let sessions = ClaudeHarnessCommandBuilder.sessions(nonce: nonce)
        XCTAssertTrue(sessions.hasPrefix("# qc:claude-sessions"))
        for token in [
            "ls -t \"$HOME/.claude/projects\"/*.jsonl \"$HOME/.claude/projects\"/*/*.jsonl",
            "head -n 200", "-lt 30", "head -c", "SESSION_PATH",
            "SESSION_BEGIN \(nonce)", "SESSION_END \(nonce)",
            "__QC_DONE_\(nonce) 0"
        ] {
            XCTAssertTrue(sessions.contains(token), "Missing sessions script token \(token)")
        }
        XCTAssertFalse(sessions.contains(".claude.json"))
        XCTAssertFalse(sessions.contains("--continue"))

        let path = "/Users/ana/My 'projects'/a.jsonl"
        let read = ClaudeHarnessCommandBuilder.readSession(path: path, nonce: nonce)
        let expected = [
            "# qc:claude-read",
            "head -c 524288 '/Users/ana/My '\\''projects'\\''/a.jsonl' 2>/dev/null",
            "printf '\\n__QC_DONE_0123456789abcdef %d\\n' $?"
        ].joined(separator: "\n")
        XCTAssertEqual(read, expected)
        XCTAssertFalse(read.hasSuffix("\n"))
        XCTAssertFalse(read.contains("--continue"))
    }

    // MARK: - 5. No dangerous flags and option injection

    func testNoBypassOrContinueInAnyBuiltScript() {
        let scripts = [
            ClaudeHarnessCommandBuilder.run(prompt: "hola", connection: connection(), resumeSessionID: nil, nonce: nonce),
            ClaudeHarnessCommandBuilder.run(prompt: "hola", connection: connection(posture: .workspaceWrite), resumeSessionID: "id", nonce: nonce),
            ClaudeHarnessCommandBuilder.config(directory: "/tmp/project", nonce: nonce),
            ClaudeHarnessCommandBuilder.sessions(nonce: nonce),
            ClaudeHarnessCommandBuilder.readSession(path: "/tmp/a.jsonl", nonce: nonce)
        ]
        for script in scripts {
            for token in [
                "--dangerously-skip-permissions",
                "--allow-dangerously-skip-permissions",
                "--full-auto",
                "--allowedTools",
                "--continue",
                "--input-format",
                "AskUserQuestion"
            ] {
                XCTAssertFalse(script.contains(token), "Built script contains \(token)")
            }
        }

        let dangerousPrompt = "--dangerously-skip-permissions"
        let dangerousScript = ClaudeHarnessCommandBuilder.run(
            prompt: dangerousPrompt,
            connection: connection(model: nil),
            resumeSessionID: nil,
            nonce: nonce
        )
        let dangerousLine = commandLine(in: dangerousScript)
        XCTAssertTrue(
            dangerousLine.hasSuffix("--permission-mode plan -- '--dangerously-skip-permissions'"),
            "Unexpected option-injection script: \(dangerousLine)"
        )
        XCTAssertFalse(dangerousLine.contains("-p --dangerously-skip-permissions"))

        let modelPrompt = ClaudeHarnessCommandBuilder.run(
            prompt: "--model evil",
            connection: connection(model: nil),
            resumeSessionID: nil,
            nonce: nonce
        )
        XCTAssertTrue(commandLine(in: modelPrompt).hasSuffix("--permission-mode plan -- '--model evil'"))
        XCTAssertFalse(commandLine(in: modelPrompt).contains(" --model evil"))

        let dashPrompt = ClaudeHarnessCommandBuilder.run(
            prompt: "-p",
            connection: connection(model: nil),
            resumeSessionID: nil,
            nonce: nonce
        )
        XCTAssertTrue(commandLine(in: dashPrompt).hasSuffix("--permission-mode plan -- '-p'"))

        XCTAssertEqual(ClaudeHarnessCommandBuilder.configTimeout, 20)
        XCTAssertEqual(ClaudeHarnessCommandBuilder.sessionsTimeout, 20)
        XCTAssertEqual(ClaudeHarnessCommandBuilder.readTimeout, 20)
    }
}
