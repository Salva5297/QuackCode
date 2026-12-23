import Foundation
import XCTest
@testable import QuackCodeCore

final class ClaudeTranscriptTests: XCTestCase {
    private let nonce = "0123456789abcdef"
    private let sessionID = "11111111-1111-4111-8111-111111111111"
    private let sessionPath = "/Users/ana/.claude/projects/-Users-ana-proyecto/11111111-1111-4111-8111-111111111111.jsonl"

    private func jsonLine(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func fixtureLines() -> [String] {
        [
            jsonLine(["type": "summary", "summary": "Revisa el login", "leafUuid": "a2"]),
            jsonLine([
                "type": "user", "uuid": "u1", "parentUuid": NSNull(),
                "sessionId": sessionID, "cwd": "/Users/ana/proyecto",
                "timestamp": "2026-12-22T10:00:00.000Z",
                "message": ["role": "user", "content": "Revisa el login"]
            ]),
            jsonLine([
                "type": "assistant", "uuid": "a1", "parentUuid": "u1",
                "sessionId": sessionID, "cwd": "/Users/ana/proyecto",
                "timestamp": "2026-12-22T10:00:02.000Z",
                "message": [
                    "role": "assistant",
                    "content": [
                        ["type": "text", "text": "Voy a revisar."],
                        ["type": "tool_use", "id": "toolu_1", "name": "Read", "input": ["file_path": "src/login.ts"]]
                    ],
                    "usage": ["input_tokens": 1200, "output_tokens": 80]
                ]
            ]),
            jsonLine([
                "type": "user", "uuid": "u2", "parentUuid": "a1",
                "sessionId": sessionID, "cwd": "/Users/ana/proyecto",
                "timestamp": "2026-12-22T10:00:03.000Z",
                "message": [
                    "role": "user",
                    "content": [["type": "tool_result", "tool_use_id": "toolu_1", "content": "ok"]]
                ]
            ]),
            jsonLine([
                "type": "assistant", "uuid": "a2", "parentUuid": "u2",
                "sessionId": sessionID, "cwd": "/Users/ana/proyecto",
                "timestamp": "2026-12-22T10:00:05.000Z",
                "message": [
                    "role": "assistant",
                    "content": [["type": "text", "text": "Listo: el login usa tokens de sesión."]]
                ]
            ]),
            jsonLine([
                "type": "user", "uuid": "s1", "isSidechain": true,
                "sessionId": sessionID, "timestamp": "2026-12-22T10:00:04.000Z",
                "message": ["role": "user", "content": "side task"]
            ])
        ]
    }

    private func summaryOutput(path: String, content: String, nonce: String? = nil) -> String {
        let value = nonce ?? self.nonce
        return [
            "SESSION_PATH \(path)",
            "SESSION_BEGIN \(value) \(path)",
            content,
            "SESSION_END \(value) \(path)"
        ].joined(separator: "\n")
    }

    // MARK: - 1. Summary and filtering

    func testFixtureSummaryAndFiltering() throws {
        let content = fixtureLines().joined(separator: "\n")
        let summaries = ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: sessionPath, content: content),
            nonce: nonce
        )
        let summary = try XCTUnwrap(summaries.first)
        XCTAssertEqual(summary.id, sessionID)
        XCTAssertEqual(summary.title, "Revisa el login")
        XCTAssertEqual(summary.directory, "/Users/ana/proyecto")
        let expectedDate = try XCTUnwrap(ClaudeSessionParser.parseDate("2026-12-22T10:00:05.000Z"))
        XCTAssertEqual(summary.updatedAt, expectedDate)
        XCTAssertEqual(summary.path, sessionPath)

        var withLaterSidechain = fixtureLines()
        withLaterSidechain.append(jsonLine([
            "type": "assistant", "isSidechain": true,
            "sessionId": "side-id", "cwd": "/other",
            "timestamp": "2026-12-22T11:00:00.000Z",
            "message": ["role": "assistant", "content": [["type": "text", "text": "side"]]]
        ]))
        let sidechainSummary = try XCTUnwrap(ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: sessionPath, content: withLaterSidechain.joined(separator: "\n")),
            nonce: nonce
        ).first)
        XCTAssertEqual(sidechainSummary.id, sessionID)
        XCTAssertEqual(sidechainSummary.directory, "/Users/ana/proyecto")
        XCTAssertEqual(sidechainSummary.updatedAt, expectedDate)

        let multiID = [
            jsonLine([
                "type": "user", "sessionId": "first-id", "cwd": "/repo",
                "timestamp": "2026-12-22T10:00:00.000Z",
                "message": ["role": "user", "content": "one"]
            ]),
            jsonLine([
                "type": "assistant", "sessionId": "second-id", "cwd": "/other",
                "timestamp": "2026-12-22T10:00:01.000Z",
                "message": ["role": "assistant", "content": [["type": "text", "text": "two"]]]
            ])
        ].joined(separator: "\n")
        let firstID = try XCTUnwrap(ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/fallback-name.jsonl", content: multiID),
            nonce: nonce
        ).first)
        XCTAssertEqual(firstID.id, "first-id")
        XCTAssertEqual(firstID.title, "one")
        XCTAssertEqual(firstID.directory, "/repo")

        let noSessionID = [
            jsonLine([
                "type": "user", "cwd": "/repo",
                "message": ["role": "user", "content": "prompt title"]
            ])
        ].joined(separator: "\n")
        let fallback = try XCTUnwrap(ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/fallback-name.jsonl", content: noSessionID),
            nonce: nonce
        ).first)
        XCTAssertEqual(fallback.id, "fallback-name")
        XCTAssertEqual(fallback.title, "prompt title")
        XCTAssertNil(fallback.updatedAt)

        let onlyUserNoSummary = [
            jsonLine([
                "type": "user", "sessionId": "id", "cwd": "/repo",
                "message": ["role": "user", "content": "user prompt wins"]
            ])
        ].joined(separator: "\n")
        let promptTitle = try XCTUnwrap(ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/a.jsonl", content: onlyUserNoSummary),
            nonce: nonce
        ).first)
        XCTAssertEqual(promptTitle.title, "user prompt wins")

        let summariesForFilter = [
            HarnessSessionSummary(id: "1", title: "Keep", directory: "/repo", path: "/a"),
            HarnessSessionSummary(id: "2", title: "Nil", directory: nil, path: "/b"),
            HarnessSessionSummary(id: "3", title: "Drop", directory: "/other", path: "/c")
        ]
        XCTAssertEqual(
            ClaudeSessionParser.filter(summariesForFilter, directory: "/repo").map(\.id),
            ["1", "2"]
        )
        let many = (0..<35).map { index in
            HarnessSessionSummary(id: "\(index)", title: "T", directory: "/repo", path: "/\(index)")
        }
        XCTAssertEqual(ClaudeSessionParser.filter(many, directory: "/repo").count, 30)

        let wrongNonceOutput = summaryOutput(path: sessionPath, content: content, nonce: "ffffffffffffffff")
        let fallbackSummary = try XCTUnwrap(ClaudeSessionParser.parseSummaries(output: wrongNonceOutput, nonce: nonce).first)
        XCTAssertEqual(fallbackSummary.title, withLanguageReturning(.english) { "Untitled session" })
        XCTAssertNil(fallbackSummary.directory)
        XCTAssertNil(fallbackSummary.updatedAt)

        let sortedOutput = [
            summaryOutput(path: "/tmp/old.jsonl", content: [
                jsonLine(["type": "user", "sessionId": "old", "cwd": "/repo", "timestamp": "2026-12-22T09:00:00.000Z", "message": ["role": "user", "content": "old"]])
            ].joined(separator: "\n")),
            summaryOutput(path: "/tmp/new.jsonl", content: [
                jsonLine(["type": "user", "sessionId": "new", "cwd": "/repo", "timestamp": "2026-12-22T10:00:00.000Z", "message": ["role": "user", "content": "new"]])
            ].joined(separator: "\n"))
        ].joined(separator: "\n")
        XCTAssertEqual(ClaudeSessionParser.parseSummaries(output: sortedOutput, nonce: nonce).map(\.id), ["new", "old"])

        let manyPaths = (0..<205).map { "SESSION_PATH /tmp/path-\($0).jsonl" }.joined(separator: "\n")
        XCTAssertEqual(ClaudeSessionParser.parseSummaries(output: manyPaths, nonce: nonce).count, 200)
    }

    private func withLanguageReturning(_ language: AppLanguage, _ body: () -> String) -> String {
        var value = ""
        withLanguage(language) { value = body() }
        return value
    }

    // MARK: - 2. Transcript and tool summary

    func testFixtureTranscriptMessagesAndToolSummary() throws {
        let transcript = ClaudeSessionParser.parseTranscript(content: fixtureLines().joined(separator: "\n"))
        XCTAssertFalse(transcript.truncated)
        XCTAssertEqual(transcript.messages.count, 4)
        let messages = transcript.messages
        XCTAssertEqual(messages.map(\.role), [.user, .assistant, .tool, .assistant])
        XCTAssertEqual(messages[0].text, "Revisa el login")
        XCTAssertEqual(messages[1].text, "Voy a revisar.")
        XCTAssertEqual(messages[2].text, "Read › src/login.ts")
        XCTAssertEqual(messages[2].kind, .tool(name: "Read", detail: "src/login.ts"))
        XCTAssertEqual(messages[3].text, "Listo: el login usa tokens de sesión.")
        XCTAssertEqual(messages[1].kind, .text)
        XCTAssertEqual(messages[0].timestamp, ClaudeSessionParser.parseDate("2026-12-22T10:00:00.000Z"))
        XCTAssertEqual(messages[1].timestamp, ClaudeSessionParser.parseDate("2026-12-22T10:00:02.000Z"))
        XCTAssertEqual(messages[2].timestamp, ClaudeSessionParser.parseDate("2026-12-22T10:00:02.000Z"))
        XCTAssertEqual(messages[3].timestamp, ClaudeSessionParser.parseDate("2026-12-22T10:00:05.000Z"))
        XCTAssertEqual(messages[1].usage, HarnessTokenUsage(input: 1200, output: 80))
        XCTAssertNil(messages[3].usage)
        XCTAssertFalse(messages.contains { $0.text == "side task" })
        XCTAssertFalse(messages.contains { $0.text == "ok" })

        let priority = ClaudeToolSummary.summary(input: .object([
            "file_path": .string("src/login.ts"),
            "path": .string("ignored"),
            "command": .string("ignored")
        ]))
        XCTAssertEqual(priority, "src/login.ts")
        XCTAssertEqual(
            ClaudeToolSummary.summary(input: .object(["command": .string("  npm   test\n --watch ")])),
            "npm test --watch"
        )
        XCTAssertEqual(
            ClaudeToolSummary.summary(input: .object(["url": .string("https://a"), "query": .string("q")])),
            "https://a"
        )
        XCTAssertEqual(
            ClaudeToolSummary.summary(input: .object(["zeta": .string("fallback")])),
            "fallback"
        )
        XCTAssertNil(ClaudeToolSummary.summary(input: .object(["count": .number(3)])))
        XCTAssertNil(ClaudeToolSummary.summary(input: .string("not-object")))
        XCTAssertNil(ClaudeToolSummary.summary(input: nil))
        let long = String(repeating: "a", count: 81)
        XCTAssertEqual(ClaudeToolSummary.summary(input: .object(["command": .string(long)])), String(repeating: "a", count: 79) + "…")

        let textAndTool = [
            jsonLine([
                "type": "assistant", "sessionId": sessionID,
                "message": [
                    "role": "assistant",
                    "content": [
                        ["type": "text", "text": "First"],
                        ["type": "tool_use", "name": "Bash", "input": ["command": "ls"]],
                        ["type": "text", "text": "Second"]
                    ],
                    "usage": ["input_tokens": 10, "output_tokens": 5]
                ]
            ])
        ].joined(separator: "\n")
        let ordered = ClaudeSessionParser.parseTranscript(content: textAndTool).messages
        XCTAssertEqual(ordered.map(\.text), ["First", "Bash › ls", "Second"])
        XCTAssertEqual(ordered[0].usage, HarnessTokenUsage(input: 10, output: 5))
        XCTAssertNil(ordered[1].usage)
        XCTAssertNil(ordered[2].usage)

        let twoTexts = [
            jsonLine([
                "type": "assistant",
                "message": [
                    "role": "assistant",
                    "content": [["type": "text", "text": "One"], ["type": "text", "text": "Two"]],
                    "usage": ["input_tokens": 7]
                ]
            ])
        ].joined(separator: "\n")
        let two = ClaudeSessionParser.parseTranscript(content: twoTexts).messages
        XCTAssertEqual(two.count, 2)
        XCTAssertEqual(two[0].usage, HarnessTokenUsage(input: 7))
        XCTAssertNil(two[1].usage)

        let toolOnly = [
            jsonLine([
                "type": "assistant",
                "message": [
                    "role": "assistant",
                    "content": [["type": "tool_use", "name": "Read", "input": ["file_path": "a.swift"]]],
                    "usage": ["input_tokens": 3, "output_tokens": 2]
                ]
            ])
        ].joined(separator: "\n")
        let toolMessages = ClaudeSessionParser.parseTranscript(content: toolOnly).messages
        XCTAssertEqual(toolMessages.count, 1)
        XCTAssertEqual(toolMessages[0].usage, HarnessTokenUsage(input: 3, output: 2))

        let usageNoMessages = [
            jsonLine([
                "type": "assistant",
                "message": ["role": "assistant", "content": [], "usage": ["input_tokens": 9]]
            ])
        ].joined(separator: "\n")
        XCTAssertTrue(ClaudeSessionParser.parseTranscript(content: usageNoMessages).messages.isEmpty)
    }

    // MARK: - 3. Malformed, unknown and sidechain

    func testMalformedUnknownAndSidechainExcluded() throws {
        let lines = [
            "{bad json",
            "[]",
            jsonLine(["type": "unknown", "foo": "bar"]),
            jsonLine(["type": "system", "subtype": "init"]),
            jsonLine(["type": "summary", "summary": "summary not transcript"]),
            jsonLine([
                "type": "user",
                "message": ["role": "user", "content": [
                    ["type": "text", "text": "Kept user"],
                    ["type": "tool_result", "tool_use_id": "t", "content": "ignored"]
                ]]
            ]),
            jsonLine(["type": "user", "message": ["role": "user", "content": "   "]]),
            jsonLine(["type": "user", "uuid": "missing"]),
            jsonLine([
                "type": "assistant", "isSidechain": true,
                "timestamp": "2026-12-22T10:00:00.000Z",
                "message": ["role": "assistant", "content": [["type": "text", "text": "side assistant"]]]
            ]),
            jsonLine([
                "type": "user", "isSidechain": true,
                "message": ["role": "user", "content": "side user"]
            ]),
            jsonLine([
                "type": "assistant", "timestamp": "not-a-date",
                "message": [
                    "role": "assistant",
                    "content": [
                        ["type": "thinking", "thinking": "hidden"],
                        ["type": "text", "text": "Final answer"]
                    ]
                ]
            ])
        ].joined(separator: "\n")
        let transcript = ClaudeSessionParser.parseTranscript(content: lines)
        XCTAssertEqual(transcript.messages.map(\.text), ["Kept user", "Final answer"])
        XCTAssertEqual(transcript.messages[1].timestamp, Date(timeIntervalSince1970: 0))
        XCTAssertFalse(transcript.messages.contains { $0.text.contains("side") })

        let sidechainLater = [
            jsonLine([
                "type": "user", "sessionId": "main", "cwd": "/repo",
                "timestamp": "2026-12-22T10:00:00.000Z",
                "message": ["role": "user", "content": "main"]
            ]),
            jsonLine([
                "type": "assistant", "isSidechain": true, "sessionId": "side", "cwd": "/other",
                "timestamp": "2026-12-22T11:00:00.000Z",
                "message": ["role": "assistant", "content": [["type": "text", "text": "side"]]]
            ])
        ].joined(separator: "\n")
        let summary = try XCTUnwrap(ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/main.jsonl", content: sidechainLater),
            nonce: nonce
        ).first)
        XCTAssertEqual(summary.id, "main")
        XCTAssertEqual(summary.directory, "/repo")
        XCTAssertEqual(summary.updatedAt, ClaudeSessionParser.parseDate("2026-12-22T10:00:00.000Z"))
        XCTAssertEqual(summary.title, "main")
    }

    // MARK: - 4. Title cap, byte caps and truncation

    func testTitleCapMessageByteCapsAndTruncation() throws {
        let sixty = String(repeating: "a", count: 60)
        let sixtyOne = String(repeating: "b", count: 61)
        let summary60 = [
            jsonLine(["type": "summary", "summary": sixty])
        ].joined(separator: "\n")
        let summary61 = [
            jsonLine(["type": "summary", "summary": sixtyOne])
        ].joined(separator: "\n")
        let title60 = try XCTUnwrap(ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/a.jsonl", content: summary60),
            nonce: nonce
        ).first?.title)
        XCTAssertEqual(title60, sixty)
        let title61 = try XCTUnwrap(ClaudeSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/a.jsonl", content: summary61),
            nonce: nonce
        ).first?.title)
        XCTAssertEqual(title61, String(repeating: "b", count: 59) + "…")
        XCTAssertEqual(title61.count, 60)

        let whitespaceSummary = [
            jsonLine(["type": "summary", "summary": "  line one\n\nline   two  "])
        ].joined(separator: "\n")
        XCTAssertEqual(
            ClaudeSessionParser.parseSummaries(
                output: summaryOutput(path: "/tmp/a.jsonl", content: whitespaceSummary),
                nonce: nonce
            ).first?.title,
            "line one line two"
        )

        let manyMessages = (0..<201).map { index in
            jsonLine(["type": "user", "message": ["role": "user", "content": "msg \(index)"]])
        }.joined(separator: "\n")
        let capped = ClaudeSessionParser.parseTranscript(content: manyMessages)
        XCTAssertEqual(capped.messages.count, 200)
        XCTAssertTrue(capped.truncated)
        XCTAssertEqual(capped.messages.last?.text, "msg 199")

        let exactMessages = (0..<200).map { index in
            jsonLine(["type": "user", "message": ["role": "user", "content": "m \(index)"]])
        }.joined(separator: "\n")
        let exact = ClaudeSessionParser.parseTranscript(content: exactMessages)
        XCTAssertEqual(exact.messages.count, 200)
        XCTAssertFalse(exact.truncated)

        let filler = String(repeating: "x", count: 1500)
        let hugeContent = (0..<400).map { index in
            jsonLine(["type": "user", "message": ["role": "user", "content": "\(index) \(filler)"]])
        }.joined(separator: "\n")
        XCTAssertGreaterThan(hugeContent.utf8.count, ClaudeHarnessLimits.maxSessionReadBytes)
        let byteCapped = ClaudeSessionParser.parseTranscript(content: hugeContent)
        XCTAssertTrue(byteCapped.truncated)
        XCTAssertLessThanOrEqual(byteCapped.messages.count, 200)
        XCTAssertGreaterThan(byteCapped.messages.count, 0)

        let partial = [
            jsonLine(["type": "user", "message": ["role": "user", "content": "good"]])
        ].joined(separator: "\n") + "\n{\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":\"partial"
        let partialTranscript = ClaudeSessionParser.parseTranscript(content: partial)
        XCTAssertEqual(partialTranscript.messages.map(\.text), ["good"])
        XCTAssertFalse(partialTranscript.truncated)

        let order = [
            jsonLine(["type": "user", "message": ["role": "user", "content": "one"]]),
            jsonLine(["type": "assistant", "isSidechain": true, "message": ["role": "assistant", "content": "side"]]),
            jsonLine(["type": "user", "message": ["role": "user", "content": "two"]])
        ].joined(separator: "\n")
        XCTAssertEqual(ClaudeSessionParser.parseTranscript(content: order).messages.map(\.text), ["one", "two"])
    }
}
