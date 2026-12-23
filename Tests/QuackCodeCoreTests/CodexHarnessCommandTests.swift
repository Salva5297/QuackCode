import Foundation
import XCTest
@testable import QuackCodeCore

final class CodexHarnessCommandTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func connection(
        directory: String = "/Users/ana/proyecto",
        command: String = "/usr/local/bin/codex",
        model: String? = "gpt-5.2-codex",
        posture: HarnessPosture = .readOnly
    ) -> HarnessConnection {
        HarnessConnection(
            name: "Work",
            kind: .codex,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: directory,
            command: command,
            model: model,
            posture: posture
        )
    }

    private func script(
        prompt: String,
        connection: HarnessConnection,
        resumeSessionID: String? = nil
    ) throws -> String {
        switch CodexHarnessCommandBuilder.run(
            prompt: prompt,
            connection: connection,
            resumeSessionID: resumeSessionID,
            nonce: nonce
        ) {
        case .success(let script):
            return script
        case .failure(let error):
            XCTFail("Unexpected failure: \(error)")
            throw error
        }
    }

    private func markerLine(exit: String = "%d") -> String {
        "printf '\\n__QC_DONE_\(nonce) \(exit)\\n' $?"
    }

    // MARK: - 1. New run script

    func testNewRunScriptExactQuotingAndSandbox() throws {
        let prompt = "revisa 'esto'; rm -rf / && $(id)"
        let script = try self.script(prompt: prompt, connection: connection())
        let expectedCommand = "cd '/Users/ana/proyecto' && '/usr/local/bin/codex' exec --json --sandbox read-only -m 'gpt-5.2-codex' 'revisa '\\''esto'\\''; rm -rf / && $(id)'"
        let expected = [
            "# qc:codex-run",
            expectedCommand,
            markerLine()
        ].joined(separator: "\n")
        XCTAssertEqual(script, expected)
        XCTAssertFalse(script.hasSuffix("\n"))
        XCTAssertFalse(script.contains(" -- "))
        for forbidden in [
            "danger-full-access", "--full-auto", "--approve-for-me", "--trust",
            "--skip-git-repo-check", "--continue", "--dangerously-skip-permissions",
            "--allowedTools", "AskUserQuestion"
        ] {
            XCTAssertFalse(script.contains(forbidden), "New run script contains \(forbidden)")
        }

        let noModel = try self.script(prompt: "hola", connection: connection(model: nil))
        XCTAssertFalse(noModel.contains(" -m "))
        XCTAssertTrue(noModel.contains("cd '/Users/ana/proyecto' && '/usr/local/bin/codex' exec --json --sandbox read-only 'hola'"))

        let blankModel = try self.script(prompt: "hola", connection: connection(model: "   \n"))
        XCTAssertFalse(blankModel.contains(" -m "))

        let defaultConnection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .codex))
        let defaultScript = try self.script(prompt: "hola", connection: defaultConnection)
        XCTAssertTrue(defaultScript.contains("cd '/demo' && 'codex' exec --json --sandbox read-only 'hola'"))
    }

    // MARK: - 2. Workspace-write and resume

    func testWorkspaceWriteAndResumeScript() throws {
        let base = connection(posture: .workspaceWrite)
        let prompt = "sigue"
        let resumeID = "33333333-3333-4333-8333-333333333333"
        let resumed = try script(prompt: prompt, connection: base, resumeSessionID: resumeID)
        let expectedResumed = [
            "# qc:codex-run",
            "cd '/Users/ana/proyecto' && '/usr/local/bin/codex' exec --json --sandbox workspace-write -m 'gpt-5.2-codex' resume '\(resumeID)' 'sigue'",
            markerLine()
        ].joined(separator: "\n")
        XCTAssertEqual(resumed, expectedResumed)
        XCTAssertTrue(resumed.contains("--sandbox workspace-write"))

        let quotedResume = try script(prompt: "sigue", connection: base, resumeSessionID: "abc'def")
        XCTAssertTrue(quotedResume.contains(" resume 'abc'\\''def' 'sigue'"))

        let newRun = try script(prompt: prompt, connection: base, resumeSessionID: nil)
        for optionLike in ["--last", "-p", "  --last  "] {
            let result = CodexHarnessCommandBuilder.run(
                prompt: prompt,
                connection: base,
                resumeSessionID: optionLike,
                nonce: nonce
            )
            guard case .success(let script) = result else {
                return XCTFail("Expected success for ignored resume id \(optionLike)")
            }
            XCTAssertEqual(script, newRun, "Option-shaped resume id \(optionLike) must be omitted")
            XCTAssertFalse(script.contains("resume"))
            XCTAssertFalse(script.contains("--last"))
            XCTAssertFalse(script.contains("'-p'"))
        }

        for controlResume in ["abc\ndef", "abc\u{7f}"] {
            let result = CodexHarnessCommandBuilder.run(
                prompt: prompt,
                connection: base,
                resumeSessionID: controlResume,
                nonce: nonce
            )
            guard case .success(let script) = result else {
                return XCTFail("Expected success for control-char resume id")
            }
            XCTAssertEqual(script, newRun)
            XCTAssertFalse(script.contains("resume"))
        }

        let noModelResume = try script(
            prompt: prompt,
            connection: connection(model: nil),
            resumeSessionID: resumeID
        )
        XCTAssertTrue(noModelResume.contains("exec --json --sandbox read-only resume '\(resumeID)' 'sigue'"))
        XCTAssertFalse(noModelResume.contains(" -m "))
        XCTAssertFalse(noModelResume.contains("--continue"))

        let line = noModelResume.components(separatedBy: "\n")[1]
        XCTAssertTrue(line.hasSuffix(" 'sigue'"))
        let jsonRange = try XCTUnwrap(line.range(of: "exec --json"))
        let sandboxRange = try XCTUnwrap(line.range(of: "--sandbox read-only"))
        let resumeRange = try XCTUnwrap(line.range(of: "resume '\(resumeID)'"))
        XCTAssertLessThan(jsonRange.lowerBound, sandboxRange.lowerBound)
        XCTAssertLessThan(sandboxRange.lowerBound, resumeRange.lowerBound)
    }

    // MARK: - 3. Option injection rejected before run

    func testOptionInjectionRejectedBeforeRun() throws {
        for prompt in ["--dangerously-skip-permissions", "  --model evil", "-p", "\n--x"] {
            XCTAssertEqual(
                CodexHarnessCommandBuilder.validatePrompt(prompt),
                .promptStartsWithDash,
                "Prompt should be rejected: \(prompt)"
            )
            let result = CodexHarnessCommandBuilder.run(
                prompt: prompt,
                connection: connection(),
                resumeSessionID: nil,
                nonce: nonce
            )
            switch result {
            case .failure(let error):
                XCTAssertEqual(error, .promptStartsWithDash)
            case .success:
                XCTFail("Flag-shaped prompt was accepted: \(prompt)")
            }
        }
        XCTAssertNil(CodexHarnessCommandBuilder.validatePrompt("hola"))
        XCTAssertNil(CodexHarnessCommandBuilder.validatePrompt("revisa --model"))
        XCTAssertNil(CodexHarnessCommandBuilder.validatePrompt(""))

        let embedded = "revisa --dangerously-skip-permissions ahora"
        let script = try self.script(prompt: embedded, connection: connection())
        let commandLine = script.components(separatedBy: "\n")[1]
        let quotedPrompt = "'revisa --dangerously-skip-permissions ahora'"
        XCTAssertTrue(commandLine.hasSuffix(quotedPrompt))
        let beforePrompt = commandLine.components(separatedBy: quotedPrompt).first ?? ""
        XCTAssertFalse(beforePrompt.contains("dangerously"))
        XCTAssertEqual(commandLine.components(separatedBy: quotedPrompt).count - 1, 1)

        withLanguage(.spanish) {
            XCTAssertEqual(
                CodexPromptError.promptStartsWithDash.message,
                "El mensaje no puede empezar por «-»."
            )
            XCTAssertEqual(
                HarnessChatFailure.invalidPrompt.message,
                "El mensaje no puede empezar por «-»."
            )
        }
        withLanguage(.english) {
            XCTAssertEqual(
                CodexPromptError.promptStartsWithDash.message,
                "The message cannot start with “-”."
            )
            XCTAssertEqual(
                HarnessChatFailure.invalidPrompt.message,
                "The message cannot start with “-”."
            )
        }
        XCTAssertEqual(CodexPromptError.promptStartsWithDash.errorDescription, CodexPromptError.promptStartsWithDash.message)
        XCTAssertEqual(HarnessChatFailure.invalidPrompt.persistenceCode, "invalidPrompt")
    }

    // MARK: - 4. Config script

    func testConfigScriptQuotesAndUsesCodexHome() {
        let script = CodexHarnessCommandBuilder.config(directory: "/Users/ana/proyecto", nonce: nonce)
        XCTAssertTrue(script.hasPrefix("# qc:codex-config"))
        XCTAssertFalse(script.hasSuffix("\n"))
        for token in [
            "dir='/Users/ana/proyecto'",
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
            "head -c \"$size\" \"$file\"",
            "wc -c < \"$file\" 2>/dev/null | tr -d ' '",
            "basename",
            "dirname",
            "budget=$((budget - size))",
            "[ \"$size\" -gt \"$budget\" ] && return 0",
            "__QC_DONE_\(nonce) 0"
        ] {
            XCTAssertTrue(script.contains(token), "Config script missing \(token)")
        }
        XCTAssertEqual(script.components(separatedBy: "[ \"$count\" -ge 50 ]").count - 1, 2)
        XCTAssertEqual(script.components(separatedBy: "count=0").count - 1, 2)
        for banned in ["auth.json", ".ssh", ".claude", ".claude.json", "CONFIG_USER_AGENT", "find "] {
            XCTAssertFalse(script.contains(banned), "Config script must not contain \(banned)")
        }
        for forbidden in [
            "danger-full-access", "--full-auto", "--approve-for-me", "--trust",
            "--skip-git-repo-check", "--continue", "--dangerously-skip-permissions",
            "--allowedTools", "AskUserQuestion"
        ] {
            XCTAssertFalse(script.contains(forbidden), "Config script contains \(forbidden)")
        }
        XCTAssertEqual(CodexHarnessCommandBuilder.configTimeout, 20)
        XCTAssertEqual(CodexHarnessCommandBuilder.sessionsTimeout, 20)
        XCTAssertEqual(CodexHarnessCommandBuilder.readTimeout, 20)
    }

    // MARK: - 5. Sessions and read scripts

    func testSessionsAndReadScriptsAndNoForbiddenFlags() throws {
        let sessions = CodexHarnessCommandBuilder.sessions(nonce: nonce)
        XCTAssertTrue(sessions.hasPrefix("# qc:codex-sessions"))
        XCTAssertFalse(sessions.hasSuffix("\n"))
        for token in [
            "codex_home=\"${CODEX_HOME:-$HOME/.codex}\"",
            "sessions_dir=\"$codex_home/sessions\"",
            "ls -t",
            "\"$sessions_dir\"/*/rollout-*.jsonl",
            "\"$sessions_dir\"/*/*/rollout-*.jsonl",
            "\"$sessions_dir\"/*/*/*/rollout-*.jsonl",
            "\"$sessions_dir\"/*/*/*/*/rollout-*.jsonl",
            "2>/dev/null | head -n 200 | while IFS= read -r f; do",
            "raw=$(wc -c < \"$f\" 2>/dev/null | tr -d ' ')",
            "[ -n \"$raw\" ] || raw=0",
            "size=\"$raw\"",
            "[ \"$size\" -gt 65536 ] && size=65536",
            "head -c \"$size\" \"$f\"",
            "\"$i\" -lt 30",
            "SESSION_PATH",
            "SESSION_BEGIN \(nonce)",
            "SESSION_END \(nonce)",
            "__QC_DONE_\(nonce) 0"
        ] {
            XCTAssertTrue(sessions.contains(token), "Sessions script missing \(token)")
        }
        XCTAssertFalse(sessions.contains("find "))
        XCTAssertFalse(sessions.contains("xargs"))
        XCTAssertFalse(sessions.contains("auth.json"))

        let path = "/tmp/a b'c;$(id).jsonl"
        let read = CodexHarnessCommandBuilder.readSession(path: path, nonce: nonce)
        let expectedRead = [
            "# qc:codex-read",
            "head -c 524289 '/tmp/a b'\\''c;$(id).jsonl' 2>/dev/null",
            "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ].joined(separator: "\n")
        XCTAssertEqual(read, expectedRead)
        XCTAssertFalse(read.hasSuffix("\n"))

        let newScript = try script(prompt: "hola", connection: connection())
        let resumeScript = try script(
            prompt: "hola",
            connection: connection(),
            resumeSessionID: "33333333-3333-4333-8333-333333333333"
        )
        let configScript = CodexHarnessCommandBuilder.config(directory: "/repo", nonce: nonce)
        for text in [newScript, resumeScript, configScript, sessions, read] {
            for forbidden in [
                "danger-full-access", "--full-auto", "--approve-for-me", "--trust",
                "--skip-git-repo-check", "--continue", "--dangerously-skip-permissions",
                "--allowedTools", "AskUserQuestion"
            ] {
                XCTAssertFalse(text.contains(forbidden), "Script contains forbidden token \(forbidden)")
            }
        }
        XCTAssertEqual(CodexHarnessCommandBuilder.configTimeout, 20)
        XCTAssertEqual(CodexHarnessCommandBuilder.sessionsTimeout, 20)
        XCTAssertEqual(CodexHarnessCommandBuilder.readTimeout, 20)
    }
}
