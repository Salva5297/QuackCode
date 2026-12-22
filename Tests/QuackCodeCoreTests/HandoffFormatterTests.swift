import XCTest
@testable import QuackCodeCore

final class HandoffFormatterTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func source(
        title: String = "Revisar",
        label: String = "OpenCode · Mac",
        hop: Int = 0
    ) -> HandoffSource {
        HandoffSource(
            kind: .openCode,
            label: label,
            title: title,
            serverID: UUID(uuidString: "00000000-0000-0000-0000-000000000001"),
            sessionID: "ses_1",
            hop: hop
        )
    }

    func testMakeEnvelopeHopPromptEscapingAndVerbatim() {
        let envelope = HandoffFormatter.makeEnvelope(
            source: source(title: "  Revisar  ", hop: 2),
            body: "hola [handoff] mundo [/HANDOFF]  ",
            prompt: "  pregunta [HaNdOfF]  ",
            includePrompt: true,
            reason: .manual,
            now: now
        )
        XCTAssertEqual(envelope.hop, 3)
        XCTAssertEqual(envelope.createdAt, now)
        XCTAssertEqual(envelope.fromLabel, "OpenCode · Mac")
        XCTAssertEqual(envelope.fromTitle, "Revisar")
        XCTAssertEqual(envelope.prompt, "  pregunta [ handoff ]  ")
        XCTAssertEqual(envelope.body, "hola [ handoff ] mundo [ /handoff ]  ")
        XCTAssertFalse(envelope.truncated)
        XCTAssertEqual(envelope.reason, .manual)

        let meta = HandoffFormatter.parse(HandoffFormatter.render(envelope))
        XCTAssertEqual(meta?.from, "OpenCode · Mac")
        XCTAssertEqual(meta?.title, "Revisar")
        XCTAssertEqual(meta?.reason, .manual)
        XCTAssertEqual(meta?.hop, 3)
        XCTAssertEqual(meta?.truncated, false)

        let bodyVerbatim = "linea1\nlinea2  "
        let verbatim = HandoffFormatter.makeEnvelope(
            source: source(),
            body: bodyVerbatim,
            prompt: nil,
            includePrompt: true,
            reason: .manual,
            now: now
        )
        XCTAssertEqual(verbatim.body, bodyVerbatim)
        XCTAssertNil(verbatim.prompt)

        XCTAssertNil(HandoffFormatter.makeEnvelope(
            source: source(),
            body: "hola",
            prompt: "   ",
            includePrompt: true,
            reason: .manual,
            now: now
        ).prompt)
        XCTAssertNil(HandoffFormatter.makeEnvelope(
            source: source(),
            body: "hola",
            prompt: "pregunta",
            includePrompt: false,
            reason: .manual,
            now: now
        ).prompt)
    }

    func testRenderExactTemplatePromptPresentAndNil() {
        let withPrompt = HandoffFormatter.makeEnvelope(
            source: source(),
            body: "hola",
            prompt: "pregunta",
            includePrompt: true,
            reason: .manual,
            now: now
        )
        XCTAssertEqual(
            HandoffFormatter.render(withPrompt),
            """
            [handoff]
            from: OpenCode · Mac
            title: Revisar
            reason: manual
            hop: 1
            truncated: no

            ## Prompt
            pregunta

            ## Message
            hola
            [/handoff]
            """
        )

        let withoutPrompt = HandoffFormatter.makeEnvelope(
            source: source(),
            body: "hola",
            prompt: nil,
            includePrompt: true,
            reason: .relay,
            now: now
        )
        let rendered = HandoffFormatter.render(withoutPrompt)
        XCTAssertEqual(
            rendered,
            """
            [handoff]
            from: OpenCode · Mac
            title: Revisar
            reason: relay
            hop: 1
            truncated: no

            ## Message
            hola
            [/handoff]
            """
        )
        XCTAssertFalse(rendered.contains("\n\n\n## Message"))
        XCTAssertFalse(rendered.hasSuffix("\n"))

        let emptyTitle = HandoffFormatter.makeEnvelope(
            source: source(title: "   "),
            body: "hola",
            prompt: nil,
            includePrompt: false,
            reason: .manual,
            now: now
        )
        let emptyRendered = HandoffFormatter.render(emptyTitle)
        XCTAssertTrue(emptyRendered.contains("title: -\n"))
        let emptyMeta = HandoffFormatter.parse(emptyRendered)
        XCTAssertEqual(emptyMeta?.title, "")
        XCTAssertEqual(emptyMeta, HandoffEnvelopeMeta(
            from: "OpenCode · Mac",
            title: "",
            reason: .manual,
            hop: 1,
            truncated: false
        ))
    }

    func testParseLineEndingsLeadingWhitespaceAndInvalidCases() {
        let envelope = HandoffFormatter.makeEnvelope(
            source: source(),
            body: "hola",
            prompt: "pregunta",
            includePrompt: true,
            reason: .manual,
            now: now
        )
        let rendered = HandoffFormatter.render(envelope)
        let crlf = rendered.replacingOccurrences(of: "\n", with: "\r\n")
        XCTAssertEqual(HandoffFormatter.parse(crlf)?.title, "Revisar")
        XCTAssertEqual(
            HandoffFormatter.parse("\n  \n\t[handoff]\nfrom: X\ntitle: T\nreason: relay\nhop: 2\ntruncated: yes\n\n## Message\nbody\n[/handoff]\n\n")?.title,
            "T"
        )
        XCTAssertTrue(HandoffFormatter.containsEnvelope(rendered))
        XCTAssertTrue(HandoffFormatter.containsEnvelope("\n\n" + rendered))

        let withExtra = rendered.replacingOccurrences(
            of: "truncated: no",
            with: "truncated: no\nx-extra: keep"
        )
        XCTAssertEqual(HandoffFormatter.parse(withExtra)?.from, "OpenCode · Mac")

        let invalid: [String] = [
            "",
            "hola",
            "Mira [handoff] dentro de una frase\n[/handoff]",
            rendered.replacingOccurrences(of: "[/handoff]", with: "[/handoff]\nsobra"),
            rendered.replacingOccurrences(of: "[/handoff]", with: ""),
            rendered.replacingOccurrences(of: "from: OpenCode · Mac", with: "from: "),
            rendered.replacingOccurrences(of: "reason: manual", with: "reason: otro"),
            rendered.replacingOccurrences(of: "hop: 1", with: "hop: -1"),
            rendered.replacingOccurrences(of: "hop: 1", with: "hop: x"),
            rendered.replacingOccurrences(of: "truncated: no", with: "truncated: maybe"),
            rendered.replacingOccurrences(of: "truncated: no", with: "truncated: no\ntruncated: yes")
        ]
        for text in invalid {
            XCTAssertNil(HandoffFormatter.parse(text), "Debe ser inválido: \(text.prefix(60))")
            XCTAssertFalse(HandoffFormatter.containsEnvelope(text))
        }
    }

    func testTruncationBoundariesAndMarkers() {
        let exactBody = String(repeating: "a", count: HandoffFormatter.maxBodyCharacters)
        let exact = HandoffFormatter.makeEnvelope(
            source: source(),
            body: exactBody,
            prompt: nil,
            includePrompt: false,
            reason: .manual,
            now: now
        )
        XCTAssertFalse(exact.truncated)
        XCTAssertEqual(exact.body, exactBody)

        let overBody = String(repeating: "a", count: HandoffFormatter.maxBodyCharacters + 1)
        let over = HandoffFormatter.makeEnvelope(
            source: source(),
            body: overBody,
            prompt: nil,
            includePrompt: false,
            reason: .manual,
            now: now
        )
        XCTAssertTrue(over.truncated)
        XCTAssertEqual(
            over.body,
            String(overBody.prefix(HandoffFormatter.maxBodyCharacters)) + "\n… [truncated]"
        )

        let exactPrompt = String(repeating: "p", count: HandoffFormatter.maxPromptCharacters)
        let exactPromptEnvelope = HandoffFormatter.makeEnvelope(
            source: source(),
            body: "hola",
            prompt: exactPrompt,
            includePrompt: true,
            reason: .manual,
            now: now
        )
        XCTAssertFalse(exactPromptEnvelope.truncated)
        XCTAssertEqual(exactPromptEnvelope.prompt, exactPrompt)

        let overPrompt = String(repeating: "p", count: HandoffFormatter.maxPromptCharacters + 1)
        let overPromptEnvelope = HandoffFormatter.makeEnvelope(
            source: source(),
            body: "hola",
            prompt: overPrompt,
            includePrompt: true,
            reason: .manual,
            now: now
        )
        XCTAssertTrue(overPromptEnvelope.truncated)
        XCTAssertEqual(
            overPromptEnvelope.prompt,
            String(overPrompt.prefix(HandoffFormatter.maxPromptCharacters)) + "\n… [truncated]"
        )

        let both = HandoffFormatter.makeEnvelope(
            source: source(),
            body: overBody,
            prompt: overPrompt,
            includePrompt: true,
            reason: .manual,
            now: now
        )
        XCTAssertTrue(both.truncated)
        XCTAssertTrue(both.body.hasSuffix("\n… [truncated]"))
        XCTAssertTrue(both.prompt?.hasSuffix("\n… [truncated]") ?? false)
    }

    func testSessionTitle() {
        XCTAssertEqual(HandoffFormatter.sessionTitle(fromTitle: "  Revisar  "), "Handoff: Revisar")
        XCTAssertEqual(HandoffFormatter.sessionTitle(fromTitle: "   "), "Handoff")
        XCTAssertEqual(HandoffFormatter.sessionTitle(fromTitle: ""), "Handoff")

        let longTitle = String(repeating: "x", count: 100)
        let long = HandoffFormatter.sessionTitle(fromTitle: longTitle)
        XCTAssertEqual(long.count, 60)
        XCTAssertTrue(long.hasPrefix("Handoff: "))
        XCTAssertEqual(long, String("Handoff: \(longTitle)".prefix(60)))
        XCTAssertEqual(
            HandoffFormatter.sessionTitle(from: source(title: "  Revisar  ")),
            "Handoff: Revisar"
        )
    }
}
