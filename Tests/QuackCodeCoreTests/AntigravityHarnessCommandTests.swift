import Foundation
import XCTest
@testable import QuackCodeCore

final class AntigravityHarnessCommandTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func connection(
        directory: String = "/Users/ana/proyecto",
        command: String = "/usr/local/bin/agy",
        model: String? = "gemini-3-pro",
        posture: HarnessPosture = .readOnly
    ) -> HarnessConnection {
        HarnessConnection(
            name: "Work",
            kind: .antigravity,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: directory,
            command: command,
            model: model,
            posture: posture
        )
    }

    private func runScript(
        prompt: String,
        connection: HarnessConnection
    ) throws -> String {
        switch AntigravityHarnessCommandBuilder.run(prompt: prompt, connection: connection, nonce: nonce) {
        case .success(let script):
            return script
        case .failure(let error):
            XCTFail("Unexpected failure: \(error)")
            throw error
        }
    }

    private func markerLine() -> String {
        "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
    }

    private let forbiddenRunTokens = [
        "--dangerously-skip-permissions", "--yolo", "--trust", "--full-auto",
        "--approve-for-me", "--danger-full-access", "AskUserQuestion",
        "--continue", "--conversation", "--sandbox", "--project", "--input-format"
    ]

    // MARK: - 1. Check script

    func testCheckScriptReusesGenericBuilderAndAcceptsPathOrName() {
        let named = connection(command: "agy")
        let script = AntigravityHarnessCommandBuilder.check(connection: named, nonce: nonce)
        let expected = HarnessCommandBuilder.check(
            kind: .antigravity,
            command: "agy",
            directory: "/Users/ana/proyecto",
            nonce: nonce
        )
        XCTAssertEqual(script, expected)
        for token in ["cd '/Users/ana/proyecto'", "command -v 'agy'", "'agy' --version", "VERSION", "__QC_DONE_\(nonce)"] {
            XCTAssertTrue(script.contains(token), "Check script missing \(token)")
        }

        let absolute = connection(command: "/Users/ana/.local/bin/agy")
        let absoluteScript = AntigravityHarnessCommandBuilder.check(connection: absolute, nonce: nonce)
        XCTAssertTrue(absoluteScript.contains("command -v '/Users/ana/.local/bin/agy'"))
        XCTAssertTrue(absoluteScript.contains("'/Users/ana/.local/bin/agy' --version"))
        XCTAssertFalse(absoluteScript.contains("~/.local/bin/agy"))
    }

    // MARK: - 2. New run script

    func testRunScriptExactFlagOrderAndQuoting() throws {
        let prompt = "revisa 'esto'; rm -rf / && $(id)"
        let script = try runScript(prompt: prompt, connection: connection())
        let expectedCommand = "cd '/Users/ana/proyecto' && '/usr/local/bin/agy' -p 'revisa '\\''esto'\\''; rm -rf / && $(id)' --mode plan --model 'gemini-3-pro' --output-format stream-json"
        let expected = [
            "# qc:antigravity-run",
            expectedCommand,
            markerLine()
        ].joined(separator: "\n")
        XCTAssertEqual(script, expected)
        XCTAssertFalse(script.hasSuffix("\n"))
        XCTAssertFalse(script.contains(" -- "))

        let noModel = try runScript(prompt: "hola", connection: connection(model: nil))
        XCTAssertEqual(
            noModel,
            [
                "# qc:antigravity-run",
                "cd '/Users/ana/proyecto' && '/usr/local/bin/agy' -p 'hola' --mode plan --output-format stream-json",
                markerLine()
            ].joined(separator: "\n")
        )
        XCTAssertFalse(noModel.contains("--model"))

        let blankModel = try runScript(prompt: "hola", connection: connection(model: "   \n"))
        XCTAssertFalse(blankModel.contains("--model"))
        XCTAssertTrue(blankModel.contains("--mode plan --output-format stream-json"))

        let demo = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .antigravity))
        let demoScript = try runScript(prompt: "hola", connection: demo)
        XCTAssertTrue(demoScript.contains("cd '/demo' && 'agy' -p 'hola' --mode plan --output-format stream-json"))

        let line = script.components(separatedBy: "\n")[1]
        let promptRange = try XCTUnwrap(line.range(of: "-p '"))
        let modeRange = try XCTUnwrap(line.range(of: "--mode plan"))
        let modelRange = try XCTUnwrap(line.range(of: "--model 'gemini-3-pro'"))
        let formatRange = try XCTUnwrap(line.range(of: "--output-format stream-json"))
        XCTAssertLessThan(promptRange.lowerBound, modeRange.lowerBound)
        XCTAssertLessThan(modeRange.lowerBound, modelRange.lowerBound)
        XCTAssertLessThan(modelRange.lowerBound, formatRange.lowerBound)
    }

    // MARK: - 3. Workspace write, model and no resume

    func testWorkspaceWriteModelAndNoResume() throws {
        let base = connection(posture: .workspaceWrite)
        let withModel = try runScript(prompt: "sigue", connection: base)
        XCTAssertTrue(withModel.contains("cd '/Users/ana/proyecto' && '/usr/local/bin/agy' -p 'sigue' --mode accept-edits --model 'gemini-3-pro' --output-format stream-json"))
        XCTAssertFalse(withModel.contains("resume"))

        let noModel = try runScript(prompt: "sigue", connection: connection(model: nil, posture: .workspaceWrite))
        XCTAssertTrue(noModel.contains("cd '/Users/ana/proyecto' && '/usr/local/bin/agy' -p 'sigue' --mode accept-edits --output-format stream-json"))
        XCTAssertFalse(noModel.contains("resume"))
        XCTAssertFalse(noModel.contains("-c "))
        XCTAssertFalse(noModel.contains("--mode auto"))

        for forbidden in forbiddenRunTokens {
            XCTAssertFalse(withModel.contains(forbidden), "Run script contains \(forbidden)")
            XCTAssertFalse(noModel.contains(forbidden), "Run script contains \(forbidden)")
        }
        XCTAssertEqual(AntigravityHarnessCommandBuilder.configTimeout, 20)
    }

    // MARK: - 4. Option injection

    func testOptionInjectionRejectedBeforeRun() throws {
        for prompt in ["--mode auto", "  --model evil", "-c", "--dangerously-skip-permissions", "\n--x"] {
            XCTAssertEqual(
                AntigravityHarnessCommandBuilder.validatePrompt(prompt),
                .promptStartsWithDash,
                "Prompt should be rejected: \(prompt)"
            )
            let result = AntigravityHarnessCommandBuilder.run(
                prompt: prompt,
                connection: connection(),
                nonce: nonce
            )
            switch result {
            case .failure(let error):
                XCTAssertEqual(error, .promptStartsWithDash)
            case .success:
                XCTFail("Flag-shaped prompt was accepted: \(prompt)")
            }
        }
        XCTAssertNil(AntigravityHarnessCommandBuilder.validatePrompt("hola"))
        XCTAssertNil(AntigravityHarnessCommandBuilder.validatePrompt("revisa --mode"))
        XCTAssertNil(AntigravityHarnessCommandBuilder.validatePrompt(""))

        let embedded = "revisa --mode auto ahora"
        let script = try runScript(prompt: embedded, connection: connection(model: nil))
        let commandLine = script.components(separatedBy: "\n")[1]
        let quotedPrompt = "'revisa --mode auto ahora'"
        XCTAssertTrue(commandLine.hasSuffix("\(quotedPrompt) --mode plan --output-format stream-json"))
        let beforePrompt = commandLine.components(separatedBy: quotedPrompt).first ?? ""
        XCTAssertFalse(beforePrompt.contains("--mode auto"))
        XCTAssertEqual(commandLine.components(separatedBy: quotedPrompt).count - 1, 1)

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
        }
        XCTAssertEqual(HarnessChatFailure.invalidPrompt.persistenceCode, "invalidPrompt")
    }

    // MARK: - 5. Config script

    func testConfigScriptPathsBoundsAndNoSessionScripts() {
        let script = AntigravityHarnessCommandBuilder.config(directory: "/Users/ana/proyecto", nonce: nonce)
        XCTAssertTrue(script.hasPrefix("# qc:antigravity-config"))
        XCTAssertFalse(script.hasSuffix("\n"))
        for token in [
            ".agents/hooks.json",
            "mcp_config.json",
            "$HOME/.gemini/config/hooks.json",
            "$HOME/.gemini/config/mcp_config.json",
            "\"$dir\"/.agents/skills/*/SKILL.md",
            "$HOME/.gemini/config/skills/*/SKILL.md",
            "$HOME/.agents/skills/*/SKILL.md",
            "CONFIG_PRESENT project AGENTS.md",
            "65536",
            "262144",
            "__QC_DONE_\(nonce) 0"
        ] {
            XCTAssertTrue(script.contains(token), "Config script missing \(token)")
        }
        XCTAssertEqual(script.components(separatedBy: "[ \"$count\" -ge 50 ]").count - 1, 3)

        let forbidden = [
            "SESSION_PATH", "sessions(", "resume", "--continue", "--conversation",
            "--dangerously-skip-permissions", "--yolo", "--trust", "--full-auto",
            "--approve-for-me", "--danger-full-access", "--sandbox", "--project",
            "--input-format", "AskUserQuestion"
        ]
        for token in forbidden {
            XCTAssertFalse(script.contains(token), "Config script contains \(token)")
        }
        XCTAssertEqual(AntigravityHarnessCommandBuilder.configTimeout, 20)
    }
}
