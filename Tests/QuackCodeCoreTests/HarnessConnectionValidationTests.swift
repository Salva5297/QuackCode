import Foundation
import XCTest
@testable import QuackCodeCore

final class HarnessConnectionValidationTests: XCTestCase {
    private func validate(
        name: String = "Work",
        kind: HarnessKind = .claudeCode,
        host: String = "mac.local",
        port: Int = 22,
        username: String = "ana",
        directory: String = "/tmp/project",
        command: String = "claude",
        model: String? = nil,
        posture: HarnessPosture = .readOnly,
        isDemo: Bool = false,
        id: UUID = UUID()
    ) -> Result<HarnessConnection, HarnessConnectionError> {
        HarnessConnection.validate(
            name: name,
            kind: kind,
            host: host,
            port: port,
            username: username,
            directory: directory,
            command: command,
            model: model,
            posture: posture,
            isDemo: isDemo,
            id: id
        )
    }

    private func assertFailure(
        _ result: Result<HarnessConnection, HarnessConnectionError>,
        _ expected: HarnessConnectionError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch result {
        case .success(let connection):
            XCTFail("Expected \(expected), got \(connection)", file: file, line: line)
        case .failure(let error):
            XCTAssertEqual(error, expected, file: file, line: line)
        }
    }

    // MARK: - 1. Valid normalization

    func testValidConnectionNormalizesFields() throws {
        let id = UUID(uuidString: "00000000-0000-4000-8000-0000000000D1")!
        let result = validate(
            name: "  Work  ",
            host: " mac.local ",
            port: 2222,
            username: " ana ",
            directory: "/tmp/project/",
            command: " /usr/local/bin/claude ",
            model: " claude-sonnet-4-5 ",
            posture: .workspaceWrite,
            id: id
        )
        let connection = try result.get()
        XCTAssertEqual(connection.id, id)
        XCTAssertEqual(connection.name, "Work")
        XCTAssertEqual(connection.kind, .claudeCode)
        XCTAssertEqual(connection.host, "mac.local")
        XCTAssertEqual(connection.port, 2222)
        XCTAssertEqual(connection.username, "ana")
        XCTAssertEqual(connection.directory, "/tmp/project")
        XCTAssertEqual(connection.command, "/usr/local/bin/claude")
        XCTAssertEqual(connection.model, "claude-sonnet-4-5")
        XCTAssertEqual(connection.posture, .workspaceWrite)
        XCTAssertFalse(connection.isDemo)
        XCTAssertNil(connection.lastChecked)
        XCTAssertNil(connection.lastVersion)
        XCTAssertEqual(connection.keychainAccount, "harness-\(id.uuidString)")
        XCTAssertTrue(connection.isCLIKind)
        XCTAssertEqual(connection.sshProfile.id, id)
        XCTAssertEqual(connection.sshProfile.host, "mac.local")
        XCTAssertEqual(connection.sshProfile.port, 2222)
        XCTAssertEqual(connection.sshProfile.username, "ana")
        XCTAssertEqual(connection.displayName, "Work")

        let root = try validate(directory: "/").get()
        XCTAssertEqual(root.directory, "/")

        let unnamed = try validate(name: "   ", host: "mac.local", username: "ana").get()
        XCTAssertEqual(unnamed.name, "")
        XCTAssertEqual(unnamed.displayName, "Claude Code · ana@mac.local")

        let noModel = try validate(model: "   ").get()
        XCTAssertNil(noModel.model)
    }

    // MARK: - 2. Invalid fields and bilingual messages

    func testInvalidFieldsAndBilingualMessages() {
        assertFailure(validate(kind: .localModel), .unsupportedKind)

        assertFailure(validate(host: ""), .emptyHost)
        assertFailure(validate(host: "bad host"), .invalidHost)
        assertFailure(validate(host: "bad\nhost"), .invalidHost)

        assertFailure(validate(username: ""), .emptyUser)
        assertFailure(validate(username: "bad user"), .invalidUser)
        assertFailure(validate(username: "bad\nuser"), .invalidUser)

        assertFailure(validate(port: 0), .invalidPort)
        assertFailure(validate(port: 65536), .invalidPort)

        for directory in ["", "relative", "../x", "/tmp/\n", "/tmp/\u{7F}"] {
            assertFailure(validate(directory: directory), .invalidDirectory)
        }

        for command in ["", "claude --x", "claude; rm", "bad\tcmd"] {
            assertFailure(validate(command: command), .invalidCommand)
        }

        assertFailure(validate(model: "bad model"), .invalidModel)
        assertFailure(validate(model: "x;y"), .invalidModel)

        let messages: [(HarnessConnectionError, String, String)] = [
            (.unsupportedKind, "Tipo de arnés no compatible con SSH.", "This harness kind does not support SSH connections."),
            (.emptyHost, "Escribe la IP o el nombre del equipo.", "Type the device's IP or host name."),
            (.invalidHost, "La IP o el nombre del equipo no es válido.", "The device's IP or host name is not valid."),
            (.emptyUser, "Escribe el usuario SSH.", "Type the SSH user."),
            (.invalidUser, "El usuario SSH no es válido.", "The SSH user is not valid."),
            (.invalidPort, "El puerto tiene que estar entre 1 y 65535.", "The port must be between 1 and 65535."),
            (.invalidDirectory, "La carpeta debe ser una ruta absoluta.", "The directory must be an absolute path."),
            (.invalidCommand, "El comando no es válido. Usa letras, números y . _ / -.", "The command is not valid. Use letters, numbers and . _ / -."),
            (.invalidModel, "El modelo no es válido. Usa letras, números y . _ : / -.", "The model is not valid. Use letters, numbers and . _ : / -.")
        ]
        for (error, spanish, english) in messages {
            withLanguage(.spanish) {
                XCTAssertEqual(error.message, spanish)
                XCTAssertEqual(error.errorDescription, spanish)
            }
            withLanguage(.english) {
                XCTAssertEqual(error.message, english)
                XCTAssertEqual(error.errorDescription, english)
            }
        }
    }

    // MARK: - 3. Demo validation

    func testDemoValidationIgnoresSSHFields() throws {
        let id = UUID(uuidString: "00000000-0000-4000-8000-0000000000D2")!
        for kind in HarnessKind.cliKinds {
            let result = validate(
                name: "  ",
                kind: kind,
                host: "bad host\n",
                port: 0,
                username: "",
                directory: "relative",
                command: "bad;cmd",
                model: "bad model",
                posture: .workspaceWrite,
                isDemo: true,
                id: id
            )
            let connection = try result.get()
            XCTAssertEqual(connection.id, id)
            XCTAssertEqual(connection.name, "Demo \(kind.displayName)")
            XCTAssertEqual(connection.kind, kind)
            XCTAssertEqual(connection.host, "demo")
            XCTAssertEqual(connection.port, 22)
            XCTAssertEqual(connection.username, "demo")
            XCTAssertEqual(connection.directory, "/demo")
            XCTAssertEqual(connection.command, kind.defaultCommand)
            XCTAssertNil(connection.model)
            XCTAssertEqual(connection.posture, .workspaceWrite)
            XCTAssertTrue(connection.isDemo)
        }

        let named = try validate(name: "  Sample  ", isDemo: true).get()
        XCTAssertEqual(named.name, "Sample")
        XCTAssertEqual(named.displayName, "Sample")

        assertFailure(validate(kind: .localModel, isDemo: true), .unsupportedKind)
    }

    // MARK: - 4. Kind raw values, capabilities, postures and check failure copy

    func testKindRawValuesCapabilitiesAndPostures() throws {
        for kind in HarnessKind.cliKinds {
            let data = try JSONEncoder().encode(kind)
            XCTAssertEqual(try JSONDecoder().decode(HarnessKind.self, from: data), kind)
            XCTAssertTrue(kind.isCLIKind)
        }
        for (kind, raw) in [
            (HarnessKind.claudeCode, "claudeCode"),
            (.codex, "codex"),
            (.antigravity, "antigravity"),
            (.openCode, "openCode"),
            (.localModel, "localModel")
        ] {
            XCTAssertEqual(kind.rawValue, raw)
            let data = try JSONEncoder().encode(kind)
            XCTAssertEqual(String(decoding: data, as: UTF8.self), "\"\(raw)\"")
            XCTAssertEqual(try JSONDecoder().decode(HarnessKind.self, from: data), kind)
        }

        XCTAssertEqual(HarnessKind.cliKinds, [.claudeCode, .codex, .antigravity, .openCode])
        XCTAssertEqual(HarnessKind.openCode.displayName, "OpenCode")
        XCTAssertEqual(HarnessKind.localModel.displayName, "Local model")
        XCTAssertEqual(HarnessKind.claudeCode.displayName, "Claude Code")
        XCTAssertEqual(HarnessKind.codex.displayName, "Codex")
        XCTAssertEqual(HarnessKind.antigravity.displayName, "Antigravity")
        XCTAssertTrue(HarnessKind.openCode.isCLIKind)
        XCTAssertFalse(HarnessKind.localModel.isCLIKind)
        XCTAssertEqual(HarnessKind.openCode.defaultCommand, "opencode")
        XCTAssertNil(HarnessKind.localModel.capabilities)
        XCTAssertEqual(HarnessKind.openCode.postures, [.readOnly, .workspaceWrite])
        XCTAssertEqual(HarnessKind.localModel.postures, [])
        XCTAssertEqual(HarnessKind.claudeCode.serverModes, [.streamJSON])
        XCTAssertEqual(HarnessKind.codex.serverModes, [.appServer])
        XCTAssertEqual(HarnessKind.antigravity.serverModes, [.acp])
        XCTAssertEqual(HarnessKind.openCode.serverModes, [.acp, .http])
        XCTAssertEqual(HarnessKind.localModel.serverModes, [])
        XCTAssertEqual(HarnessKind.claudeCode.serverMode, .streamJSON)
        XCTAssertEqual(HarnessKind.codex.serverMode, .appServer)
        XCTAssertEqual(HarnessKind.antigravity.serverMode, .acp)
        XCTAssertEqual(HarnessKind.openCode.serverMode, .acp)
        XCTAssertNil(HarnessKind.localModel.serverMode)
        XCTAssertEqual(HarnessServerMode.appServer.subcommand, "app-server")
        XCTAssertEqual(HarnessServerMode.acp.subcommand, "acp")
        XCTAssertNil(HarnessServerMode.streamJSON.subcommand)
        XCTAssertNil(HarnessServerMode.http.subcommand)

        let claude = try XCTUnwrap(HarnessKind.claudeCode.capabilities)
        XCTAssertTrue(claude.supportsNativeSessions)
        XCTAssertTrue(claude.supportsStructuredStream)
        XCTAssertTrue(claude.supportsHeadlessPrompt)
        XCTAssertTrue(claude.supportsResume)
        XCTAssertTrue(claude.supportsQuestions)
        XCTAssertTrue(claude.supportsMultiSelectQuestions)
        XCTAssertEqual(claude.defaultCommand, "claude")
        XCTAssertEqual(claude.postures, [.readOnly, .workspaceWrite])
        XCTAssertEqual(
            claude.configSources,
            ["CLAUDE.md", "AGENTS.md", ".claude/settings.json", ".claude/agents", ".mcp.json"]
        )

        let codex = try XCTUnwrap(HarnessKind.codex.capabilities)
        XCTAssertTrue(codex.supportsNativeSessions)
        XCTAssertTrue(codex.supportsStructuredStream)
        XCTAssertTrue(codex.supportsHeadlessPrompt)
        XCTAssertTrue(codex.supportsResume)
        XCTAssertTrue(codex.supportsQuestions)
        XCTAssertFalse(codex.supportsMultiSelectQuestions)
        XCTAssertEqual(codex.defaultCommand, "codex")
        XCTAssertEqual(codex.postures, [.readOnly, .workspaceWrite])
        XCTAssertEqual(codex.configSources, ["AGENTS.md", ".codex/config.toml", ".agents/skills"])

        let openCode = try XCTUnwrap(HarnessKind.openCode.capabilities)
        XCTAssertFalse(openCode.supportsNativeSessions)
        XCTAssertTrue(openCode.supportsStructuredStream)
        XCTAssertTrue(openCode.supportsHeadlessPrompt)
        XCTAssertFalse(openCode.supportsResume)
        XCTAssertTrue(openCode.supportsQuestions)
        XCTAssertTrue(openCode.supportsMultiSelectQuestions)
        XCTAssertEqual(openCode.defaultCommand, "opencode")
        XCTAssertEqual(openCode.postures, [.readOnly, .workspaceWrite])
        XCTAssertEqual(
            openCode.configSources,
            ["AGENTS.md", "opencode.json", ".config/opencode/opencode.json", ".agents/skills"]
        )

        let antigravity = try XCTUnwrap(HarnessKind.antigravity.capabilities)
        XCTAssertFalse(antigravity.supportsNativeSessions)
        XCTAssertTrue(antigravity.supportsStructuredStream)
        XCTAssertTrue(antigravity.supportsHeadlessPrompt)
        XCTAssertFalse(antigravity.supportsResume)
        XCTAssertTrue(antigravity.supportsQuestions)
        XCTAssertTrue(antigravity.supportsMultiSelectQuestions)
        XCTAssertEqual(antigravity.defaultCommand, "agy")
        XCTAssertEqual(antigravity.postures, [.readOnly, .workspaceWrite])
        XCTAssertEqual(
            antigravity.configSources,
            ["AGENTS.md", ".agents/hooks.json", ".gemini/config/mcp_config.json", ".agents/skills"]
        )

        XCTAssertEqual(
            HarnessPosture.allCases.map(\.rawValue),
            ["readOnly", "workspaceWrite"]
        )
        withLanguage(.spanish) {
            XCTAssertEqual(HarnessPosture.readOnly.displayName, "Solo lectura")
            XCTAssertEqual(HarnessPosture.workspaceWrite.displayName, "Permitir cambios")
        }
        withLanguage(.english) {
            XCTAssertEqual(HarnessPosture.readOnly.displayName, "Read only")
            XCTAssertEqual(HarnessPosture.workspaceWrite.displayName, "Allow workspace edits")
        }

        let failureCases: [(HarnessCheckFailure, String, String)] = [
            (.directoryMissing, "La carpeta no existe en el servidor.", "The directory does not exist on the server."),
            (.commandNotFound, "No se encontró el comando en el servidor.", "The command was not found on the server."),
            (
                .executionFailed(exitCode: 1, line: "error line"),
                "El comando falló (código 1): error line",
                "The command failed (code 1): error line"
            ),
            (
                .executionFailed(exitCode: 2, line: nil),
                "El comando falló (código 2).",
                "The command failed (code 2)."
            ),
            (
                .executionFailed(exitCode: 2, line: ""),
                "El comando falló (código 2).",
                "The command failed (code 2)."
            )
        ]
        for (failure, spanish, english) in failureCases {
            withLanguage(.spanish) {
                XCTAssertEqual(failure.message, spanish)
                XCTAssertEqual(failure.errorDescription, spanish)
            }
            withLanguage(.english) {
                XCTAssertEqual(failure.message, english)
                XCTAssertEqual(failure.errorDescription, english)
            }
        }
    }
}
