import XCTest
@testable import QuackCodeCore

/// The checks the app runs in **Settings → Self-checks** have to pass here too:
/// they are the same logic.
#if canImport(Darwin)
final class SelfCheckTests: XCTestCase {
    func testEveryInternalCheckPasses() {
        let results = SelfCheck.run()
        XCTAssertFalse(results.isEmpty, "La app no tiene comprobaciones internas")

        let failures = results.filter { !$0.passed }.map(\.name)
        XCTAssertTrue(failures.isEmpty, "Comprobaciones fallidas: \(failures.joined(separator: ", "))")
    }

    func testResultIdentifiersAreUnique() {
        let ids = SelfCheck.run().map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testMarkdownCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Markdown: títulos, listas y código" }?.passed,
                true,
                "Falta la comprobación de Markdown"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Markdown: headings, lists and code" }?.passed,
                true,
                "Missing Markdown check"
            )
        }
    }

    func testComposerPolicyCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            let check = results.first { $0.name == "Compositor: Return añade línea y la flecha envía" }
            XCTAssertEqual(check?.passed, true, "Falta la comprobación del compositor en español")
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            let check = results.first { $0.name == "Composer: Return adds a line and the arrow sends" }
            XCTAssertEqual(check?.passed, true, "Missing composer check in English")
        }
    }

    func testLocalModelChecksArePresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Endpoint local: normaliza la dirección" }?.passed,
                true,
                "Falta la comprobación de dirección local"
            )
            XCTAssertEqual(
                results.first { $0.name == "Catálogo local: Ollama tags y show" }?.passed,
                true,
                "Falta la comprobación del catálogo local"
            )
            XCTAssertEqual(
                results.first { $0.name == "Detección local: Ollama por sus rutas" }?.passed,
                true,
                "Falta la comprobación de detección local"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Local endpoint: normalizes the address" }?.passed,
                true,
                "Missing local endpoint check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Local catalogue: Ollama tags and show" }?.passed,
                true,
                "Missing local catalogue check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Local detection: Ollama by its routes" }?.passed,
                true,
                "Missing local detection check"
            )
        }
    }

    func testLocalChatChecksArePresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Chat local: decodificador SSE" }?.passed,
                true,
                "Falta la comprobación del decodificador SSE"
            )
            XCTAssertEqual(
                results.first { $0.name == "Chat local: métricas y tok/s" }?.passed,
                true,
                "Falta la comprobación de métricas"
            )
            XCTAssertEqual(
                results.first { $0.name == "Chat local: motor, no leídos y recuperación" }?.passed,
                true,
                "Falta la comprobación del motor"
            )
            XCTAssertEqual(
                results.first { $0.name == "Chat local: lectura y formato" }?.passed,
                true,
                "Falta la comprobación de lectura"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Local chat: SSE decoder" }?.passed,
                true,
                "Missing SSE decoder check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Local chat: metrics and tok/s" }?.passed,
                true,
                "Missing metrics check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Local chat: engine, unread and recovery" }?.passed,
                true,
                "Missing engine check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Local chat: readout and formatting" }?.passed,
                true,
                "Missing readout check"
            )
        }
    }

    func testHarnessBoardCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Tablero de arneses: presencia y orden" }?.passed,
                true,
                "Falta la comprobación del tablero de arneses"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Harness board: presence and order" }?.passed,
                true,
                "Missing harness board check"
            )
        }
    }

    func testHandoffChecksArePresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Arneses: sobre y análisis" }?.passed,
                true,
                "Falta la comprobación del sobre de arneses"
            )
            XCTAssertEqual(
                results.first { $0.name == "Arneses: destinos y origen" }?.passed,
                true,
                "Falta la comprobación de destinos de arneses"
            )
            XCTAssertEqual(
                results.first { $0.name == "Arneses: plan de entrega" }?.passed,
                true,
                "Falta la comprobación del plan de entrega"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Harnesses: envelope and parsing" }?.passed,
                true,
                "Missing harness envelope check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Harnesses: targets and source" }?.passed,
                true,
                "Missing harness targets check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Harnesses: delivery plan" }?.passed,
                true,
                "Missing harness delivery plan check"
            )
        }
    }

    func testRelayChecksArePresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Arneses: retransmisión y bucle" }?.passed,
                true,
                "Falta la comprobación de retransmisión y bucle"
            )
            XCTAssertEqual(
                results.first { $0.name == "Arneses: retransmisión guardada" }?.passed,
                true,
                "Falta la comprobación de retransmisión guardada"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Harnesses: relay and loop guard" }?.passed,
                true,
                "Missing relay and loop guard check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Harnesses: relay store" }?.passed,
                true,
                "Missing relay store check"
            )
        }
    }

    func testSessionChatChecksArePresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Sesión: prompts en cola y reconciliación" }?.passed,
                true,
                "Falta la comprobación de prompts en cola"
            )
            XCTAssertEqual(
                results.first { $0.name == "Sesión: subagentes, estado y orden" }?.passed,
                true,
                "Falta la comprobación de subagentes"
            )
            XCTAssertEqual(
                results.first { $0.name == "Sesión: volver al agente principal" }?.passed,
                true,
                "Falta la comprobación de volver al agente principal"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Session: queued prompts and reconcile" }?.passed,
                true,
                "Missing queued prompts check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Session: subagents, status and order" }?.passed,
                true,
                "Missing subagents check"
            )
            XCTAssertEqual(
                results.first { $0.name == "Session: back to main agent" }?.passed,
                true,
                "Missing back to main agent check"
            )
        }
    }

    func testConnectionChecksArePresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Conexión: fondo y reconexión silenciosa" }?.passed,
                true,
                "Falta la comprobación de conexión en segundo plano"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Connection: background and silent reconnect" }?.passed,
                true,
                "Missing background connection check"
            )
        }
    }

    func testGitCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Git: direcciones y /user por proveedor" }?.passed,
                true,
                "Falta la comprobación de Git"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Git: addresses and /user per provider" }?.passed,
                true,
                "Missing Git check"
            )
        }
    }

    func testGitCLICheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Git CLI: comandos, plan y salida" }?.passed,
                true,
                "Falta la comprobación de Git CLI"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Git CLI: commands, plan and output" }?.passed,
                true,
                "Missing Git CLI check"
            )
        }
    }

    func testGitCLIConsoleCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Git CLI: historial y host de ejemplo" }?.passed,
                true,
                "Falta la comprobación del historial y host de ejemplo de Git CLI"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Git CLI: history and sample host" }?.passed,
                true,
                "Missing Git CLI history and sample host check"
            )
        }
    }

    func testHarnessCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Arneses: comillas, framer y validación" }?.passed,
                true,
                "Falta la comprobación de arneses"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Harnesses: quoting, framer and validation" }?.passed,
                true,
                "Missing harness check"
            )
        }
    }

    func testClaudeHarnessCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Claude Code: configuración, stream y comando" }?.passed,
                true,
                "Falta la comprobación de Claude Code"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Claude Code: config, stream and command" }?.passed,
                true,
                "Missing Claude Code check"
            )
        }
    }

    func testCodexHarnessCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Codex: configuración, rollout y stream" }?.passed,
                true,
                "Falta la comprobación de Codex"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Codex: config, rollout and stream" }?.passed,
                true,
                "Missing Codex check"
            )
        }
    }

    func testOpenCodeHarnessCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "OpenCode: configuración, ACP y modo servidor" }?.passed,
                true,
                "Falta la comprobación de OpenCode"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "OpenCode: config, ACP and server mode" }?.passed,
                true,
                "Missing OpenCode check"
            )
        }
    }

    func testAntigravityHarnessCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Antigravity: configuración, stream y comando" }?.passed,
                true,
                "Falta la comprobación de Antigravity"
            )
        }

        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Antigravity: config, stream and command" }?.passed,
                true,
                "Missing Antigravity check"
            )
        }
    }

    func testClaudeQuestionsCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Preguntas de Claude: codec y cola" }?.passed, true, "Falta la comprobación de preguntas de Claude")
        }
        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Claude questions: codec and queue" }?.passed, true, "Missing Claude questions check")
        }
    }

    func testCodexAppServerQuestionsCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Codex app-server: JSON-RPC y preguntas" }?.passed, true, "Falta la comprobación de preguntas de Codex")
        }
        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Codex app-server: JSON-RPC and questions" }?.passed, true, "Missing Codex app-server questions check")
        }
    }

    func testAntigravityACPQuestionsCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Antigravity ACP: formularios y preguntas" }?.passed, true, "Falta la comprobación de preguntas ACP de Antigravity")
        }
        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Antigravity ACP: forms and questions" }?.passed, true, "Missing Antigravity ACP questions check")
        }
    }

    func testCompletionNotificationCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Notificaciones: solo final completo" }?.passed, true, "Falta la comprobación de notificaciones de final completo")
        }
        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(results.first { $0.name == "Notifications: full completion only" }?.passed, true, "Missing completion notifications check")
        }
    }

    func testLocalAndQuestionNotificationCheckIsPresentAndPasses() {
        withLanguage(.spanish) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Notificaciones: chat local y preguntas de arneses" }?.passed,
                true,
                "Falta la comprobación de notificaciones del chat local y de preguntas"
            )
        }
        withLanguage(.english) {
            let results = SelfCheck.run()
            XCTAssertEqual(
                results.first { $0.name == "Notifications: local chat and harness questions" }?.passed,
                true,
                "Missing local chat and harness question notifications check"
            )
        }
    }
}
#endif

final class LocalizationTests: XCTestCase {
    func testTranslatesWithCurrentLanguage() {
        withLanguage(.spanish) {
            XCTAssertEqual(L("Hola", "Hello"), "Hola")
        }
        withLanguage(.english) {
            XCTAssertEqual(L("Hola", "Hello"), "Hello")
        }
    }

    func testExplicitLanguages() {
        XCTAssertTrue(AppLanguage.english.isEnglish)
        XCTAssertFalse(AppLanguage.spanish.isEnglish)
        XCTAssertEqual(AppLanguage(rawValue: "english"), .english)
        XCTAssertNil(AppLanguage(rawValue: "frances"))
    }

    func testStoredLanguageFallsBackToSystem() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(AppLanguage.stored(defaults: defaults), .system)

        AppLanguage.english.save(defaults: defaults)
        XCTAssertEqual(AppLanguage.stored(defaults: defaults), .english)

        AppLanguage.system.save(defaults: defaults)
        XCTAssertEqual(AppLanguage.stored(defaults: defaults), .system)
    }

    func testLabelsAreAlwaysWritten() {
        for language in AppLanguage.allCases {
            XCTAssertFalse(language.label.isEmpty)
            XCTAssertEqual(language.id, language.rawValue)
        }
    }
}
