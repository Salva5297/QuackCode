import Foundation
import XCTest
@testable import QuackCodeCore

final class CodexRolloutTests: XCTestCase {
    private let nonce = "0123456789abcdef"
    private let sessionID = "33333333-3333-4333-8333-333333333333"
    private let sessionPath = "/Users/ana/.codex/sessions/2026/12/22/rollout-2026-12-22T10-00-00-33333333-3333-4333-8333-333333333333.jsonl"

    private func jsonLine(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func messageLine(
        role: String,
        content: Any,
        timestamp: String? = nil
    ) -> String {
        let payload: [String: Any] = ["type": "message", "role": role, "content": content]
        var record: [String: Any] = ["type": "response_item", "payload": payload]
        if let timestamp { record["timestamp"] = timestamp }
        return jsonLine(record)
    }

    private func eventLine(
        _ payloadType: String,
        _ message: String?,
        timestamp: String? = nil
    ) -> String {
        var payload: [String: Any] = ["type": payloadType]
        if let message { payload["message"] = message }
        var record: [String: Any] = ["type": "event_msg", "payload": payload]
        if let timestamp { record["timestamp"] = timestamp }
        return jsonLine(record)
    }

    private func fixtureLines() -> [String] {
        let arguments = jsonLine(["command": ["bash", "-lc", "ls"]])
        return [
            jsonLine([
                "timestamp": "2026-12-22T10:00:00.000Z",
                "type": "session_meta",
                "payload": [
                    "id": sessionID,
                    "timestamp": "2026-12-22T10:00:00.000Z",
                    "cwd": "/Users/ana/proyecto"
                ]
            ]),
            eventLine("user_message", "Resume el repo", timestamp: "2026-12-22T10:00:01.000Z"),
            messageLine(
                role: "assistant",
                content: [["type": "output_text", "text": "Voy a mirar el README."]],
                timestamp: "2026-12-22T10:00:02.000Z"
            ),
            jsonLine([
                "timestamp": "2026-12-22T10:00:03.000Z",
                "type": "response_item",
                "payload": ["type": "function_call", "name": "shell", "arguments": arguments]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:04.000Z",
                "type": "response_item",
                "payload": ["type": "function_call_output", "call_id": "call_1", "output": "README.md"]
            ]),
            messageLine(
                role: "assistant",
                content: [["type": "output_text", "text": "El repo tiene Sources y README."]],
                timestamp: "2026-12-22T10:00:05.000Z"
            ),
            eventLine("token_count", nil, timestamp: "2026-12-22T10:00:05.500Z")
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

    private func withLanguageReturning(_ language: AppLanguage, _ body: () -> String) -> String {
        var value = ""
        withLanguage(language) { value = body() }
        return value
    }

    // MARK: - 1. Summary and filtering

    func testFixtureSummaryAndFiltering() throws {
        let content = fixtureLines().joined(separator: "\n")
        let summaries = CodexSessionParser.parseSummaries(
            output: summaryOutput(path: sessionPath, content: content),
            nonce: nonce
        )
        XCTAssertEqual(summaries.count, 1)
        let summary = try XCTUnwrap(summaries.first)
        XCTAssertEqual(summary.id, sessionID)
        XCTAssertEqual(summary.title, "Resume el repo")
        XCTAssertEqual(summary.directory, "/Users/ana/proyecto")
        XCTAssertEqual(summary.updatedAt, CodexSessionParser.parseDate("2026-12-22T10:00:05.500Z"))
        XCTAssertEqual(summary.path, sessionPath)

        let metaTitle = [
            jsonLine([
                "timestamp": "2026-12-22T10:00:00.000Z",
                "type": "session_meta",
                "payload": ["id": "meta-id", "cwd": "/repo", "title": "Meta title"]
            ]),
            eventLine("user_message", "User title", timestamp: "2026-12-22T10:00:01.000Z")
        ].joined(separator: "\n")
        let metaSummary = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/meta.jsonl", content: metaTitle),
            nonce: nonce
        ).first)
        XCTAssertEqual(metaSummary.id, "meta-id")
        XCTAssertEqual(metaSummary.title, "Meta title")
        XCTAssertEqual(metaSummary.directory, "/repo")

        let plainString = jsonLine([
            "timestamp": "2026-12-22T10:00:01.000Z",
            "type": "response_item",
            "payload": [
                "type": "message",
                "role": "user",
                "content": "Plain user title"
            ]
        ])
        let plainSummary = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/plain.jsonl", content: plainString),
            nonce: nonce
        ).first)
        XCTAssertEqual(plainSummary.title, "Plain user title")

        let blockContent = [
            ["type": "input_text", "text": "Block user title"],
            ["type": "text", "text": "second"]
        ] as [[String: Any]]
        let blockSummary = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(
                path: "/tmp/blocks.jsonl",
                content: messageLine(role: "user", content: blockContent, timestamp: "2026-12-22T10:00:01.000Z")
            ),
            nonce: nonce
        ).first)
        XCTAssertEqual(blockSummary.title, "Block user title")

        let whitespaceTitle = [
            jsonLine([
                "type": "session_meta",
                "payload": ["title": "   ", "cwd": "/repo"]
            ]),
            eventLine("user_message", "Real title")
        ].joined(separator: "\n")
        let fallthroughSummary = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/ws.jsonl", content: whitespaceTitle),
            nonce: nonce
        ).first)
        XCTAssertEqual(fallthroughSummary.title, "Real title")

        let whitespaceOnly = jsonLine([
            "type": "session_meta",
            "payload": ["title": "   "]
        ])
        let untitled = withLanguageReturning(.english) {
            CodexSessionParser.parseSummaries(
                output: summaryOutput(path: "/tmp/untitled.jsonl", content: whitespaceOnly),
                nonce: nonce
            ).first?.title ?? ""
        }
        XCTAssertEqual(untitled, "Untitled session")

        let noSessionMeta = [eventLine("user_message", "prompt title")].joined(separator: "\n")
        let fallback = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/fallback-name.jsonl", content: noSessionMeta),
            nonce: nonce
        ).first)
        XCTAssertEqual(fallback.id, "fallback-name")
        XCTAssertEqual(fallback.title, "prompt title")
        XCTAssertNil(fallback.updatedAt)

        let summariesForFilter = [
            HarnessSessionSummary(id: "1", title: "Keep", directory: "/repo", path: "/a"),
            HarnessSessionSummary(id: "2", title: "Nil", directory: nil, path: "/b"),
            HarnessSessionSummary(id: "3", title: "Empty", directory: "", path: "/c"),
            HarnessSessionSummary(id: "4", title: "Drop", directory: "/other", path: "/d")
        ]
        XCTAssertEqual(
            CodexSessionParser.filter(summariesForFilter, directory: "/repo").map(\.id),
            ["1", "2", "3"]
        )
        let many = (0..<35).map { index in
            HarnessSessionSummary(id: "\(index)", title: "T", directory: "/repo", path: "/\(index)")
        }
        XCTAssertEqual(CodexSessionParser.filter(many, directory: "/repo").count, 30)

        let wrongNonceOutput = summaryOutput(path: sessionPath, content: content, nonce: "ffffffffffffffff")
        var parsedFallback: HarnessSessionSummary?
        withLanguage(.english) {
            parsedFallback = CodexSessionParser.parseSummaries(output: wrongNonceOutput, nonce: nonce).first
        }
        let fallbackSummary = try XCTUnwrap(parsedFallback)
        XCTAssertEqual(fallbackSummary.title, "Untitled session")
        XCTAssertNil(fallbackSummary.directory)
        XCTAssertNil(fallbackSummary.updatedAt)

        let sortedOutput = [
            summaryOutput(path: "/tmp/old.jsonl", content: [
                eventLine("user_message", "old", timestamp: "2026-12-22T09:00:00.000Z")
            ].joined(separator: "\n")),
            summaryOutput(path: "/tmp/new.jsonl", content: [
                eventLine("user_message", "new", timestamp: "2026-12-22T10:00:00.000Z")
            ].joined(separator: "\n")),
            summaryOutput(path: "/tmp/none.jsonl", content: [
                eventLine("user_message", "none")
            ].joined(separator: "\n"))
        ].joined(separator: "\n")
        XCTAssertEqual(
            CodexSessionParser.parseSummaries(output: sortedOutput, nonce: nonce).map(\.path),
            ["/tmp/new.jsonl", "/tmp/old.jsonl", "/tmp/none.jsonl"]
        )

        let duplicatePaths = [
            "SESSION_PATH /tmp/dup.jsonl",
            "SESSION_PATH /tmp/dup.jsonl",
            "SESSION_PATH /tmp/dup.jsonl"
        ].joined(separator: "\n")
        XCTAssertEqual(CodexSessionParser.parseSummaries(output: duplicatePaths, nonce: nonce).count, 1)

        let manyPaths = (0..<205).map { "SESSION_PATH /tmp/path-\($0).jsonl" }.joined(separator: "\n")
        XCTAssertEqual(CodexSessionParser.parseSummaries(output: manyPaths, nonce: nonce).count, 200)
    }

    // MARK: - 2. Transcript and tool summary

    func testFixtureTranscriptMessagesAndTools() throws {
        let transcript = CodexSessionParser.parseTranscript(content: fixtureLines().joined(separator: "\n"))
        XCTAssertFalse(transcript.truncated)
        XCTAssertEqual(transcript.messages.count, 4)
        let messages = transcript.messages
        XCTAssertEqual(messages.map(\.role), [.user, .assistant, .tool, .assistant])
        XCTAssertEqual(messages.map(\.text), [
            "Resume el repo",
            "Voy a mirar el README.",
            "shell › ls",
            "El repo tiene Sources y README."
        ])
        XCTAssertEqual(messages[0].kind, .text)
        XCTAssertEqual(messages[1].kind, .text)
        XCTAssertEqual(messages[2].kind, .tool(name: "shell", detail: "ls"))
        XCTAssertEqual(messages[3].kind, .text)
        XCTAssertEqual(messages[0].timestamp, CodexSessionParser.parseDate("2026-12-22T10:00:01.000Z"))
        XCTAssertEqual(messages[1].timestamp, CodexSessionParser.parseDate("2026-12-22T10:00:02.000Z"))
        XCTAssertEqual(messages[2].timestamp, CodexSessionParser.parseDate("2026-12-22T10:00:03.000Z"))
        XCTAssertEqual(messages[3].timestamp, CodexSessionParser.parseDate("2026-12-22T10:00:05.000Z"))
        XCTAssertFalse(messages.contains { $0.text == "README.md" })

        let arguments = jsonLine(["command": ["bash", "-lc", "ls"]])
        XCTAssertEqual(CodexToolSummary.argumentsSummary(arguments), "ls")
        XCTAssertEqual(CodexToolSummary.argumentsSummary("{\"command\":\"npm   test\"}"), "npm test")
        XCTAssertEqual(CodexToolSummary.argumentsSummary("{\"cmd\":\"ls -la\"}"), "ls -la")
        XCTAssertEqual(CodexToolSummary.argumentsSummary("{\"zeta\":\"fallback\"}"), "fallback")
        XCTAssertEqual(CodexToolSummary.argumentsSummary("{\"count\":3}"), "{\"count\":3}")
        let longRaw = "{\"command\":\"" + String(repeating: "a", count: 100) + "\"}"
        XCTAssertEqual(
            CodexToolSummary.argumentsSummary(longRaw),
            String(repeating: "a", count: 79) + "…"
        )
        XCTAssertEqual(CodexToolSummary.argumentsSummary("not json"), "not json")
        XCTAssertNil(CodexToolSummary.argumentsSummary(nil))
        XCTAssertNil(CodexToolSummary.argumentsSummary("   "))
        XCTAssertEqual(CodexToolSummary.argumentsSummary("{\"command\":[\"bash\",\"\"]}"), "bash")

        XCTAssertEqual(
            CodexToolSummary.itemSummary(
                type: "command_execution",
                item: ["command": .string("  bash -lc ls  ")]
            ),
            "bash -lc ls"
        )
        XCTAssertEqual(
            CodexToolSummary.itemSummary(
                type: "file_change",
                item: ["changes": .array([
                    .object(["path": .string("a.swift")]),
                    .object(["file_path": .string("b.swift")])
                ])]
            ),
            "a.swift, b.swift"
        )
        XCTAssertEqual(
            CodexToolSummary.itemSummary(type: "file_change", item: ["path": .string("single.swift")]),
            "single.swift"
        )
        XCTAssertEqual(
            CodexToolSummary.itemSummary(
                type: "mcp_tool_call",
                item: ["server": .string("docs"), "tool": .string("search")]
            ),
            "docs › search"
        )
        XCTAssertEqual(
            CodexToolSummary.itemSummary(type: "mcp_tool_call", item: ["server": .string("docs")]),
            "docs"
        )
        XCTAssertEqual(
            CodexToolSummary.itemSummary(type: "mcp_tool_call", item: ["name": .string("search")]),
            "search"
        )
        XCTAssertNil(CodexToolSummary.itemSummary(type: "mcp_tool_call", item: [:]))
        XCTAssertEqual(
            CodexToolSummary.itemSummary(type: "web_search", item: ["query": .string("swift testing")]),
            "swift testing"
        )
        XCTAssertNil(CodexToolSummary.itemSummary(type: "unknown", item: ["command": .string("ls")]))
        XCTAssertNil(CodexToolSummary.itemSummary(type: "command_execution", item: [:]))

        XCTAssertEqual(CodexToolSummary.capped("  a   b\n c "), "a b c")
        XCTAssertNil(CodexToolSummary.capped("   "))
        XCTAssertEqual(
            CodexToolSummary.capped(String(repeating: "a", count: 81)),
            String(repeating: "a", count: 79) + "…"
        )
        XCTAssertEqual(CodexToolSummary.capped(String(repeating: "a", count: 80)), String(repeating: "a", count: 80))
    }

    // MARK: - 3. Malformed, unknown and event messages

    func testMalformedUnknownAndEventMessages() throws {
        let lines: [String] = [
            "not json",
            "[]",
            "42",
            "\"just a string\"",
            jsonLine(["type": "unknown_top", "payload": ["type": "message"]]),
            jsonLine(["type": "turn_context", "payload": ["cwd": "/repo"]]),
            jsonLine([
                "type": "response_item",
                "payload": ["type": "reasoning", "summary": "thinking"]
            ]),
            jsonLine([
                "type": "response_item",
                "payload": ["type": "function_call_output", "output": "ignored"]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:00.000Z",
                "type": "response_item",
                "payload": ["type": "message", "role": "user", "content": "Plain user"]
            ]),
            jsonLine([
                "timestamp": "2026-12-22T10:00:01.000Z",
                "type": "response_item",
                "payload": [
                    "type": "message",
                    "role": "assistant",
                    "content": [
                        ["type": "output_text", "text": "Block one"],
                        ["type": "image", "text": "ignored"],
                        ["type": "text", "text": "Block two"]
                    ]
                ]
            ]),
            eventLine("user_message", "Event user", timestamp: "2026-12-22T10:00:02.000Z"),
            eventLine("agent_message", "Event agent", timestamp: "2026-12-22T10:00:03.000Z"),
            eventLine("task_started", nil),
            eventLine("task_complete", nil),
            eventLine("token_count", nil),
            jsonLine([
                "type": "response_item",
                "payload": ["type": "function_call", "arguments": "{\"command\":\"ls\"}"]
            ]),
            jsonLine([
                "type": "response_item",
                "payload": ["type": "function_call", "name": "shell", "arguments": "{\"cmd\":\"ls -la\"}"]
            ]),
            jsonLine([
                "timestamp": "not-a-date",
                "type": "event_msg",
                "payload": ["type": "user_message", "message": "Bad time"]
            ]),
            jsonLine([
                "type": "response_item",
                "payload": [
                    "type": "message",
                    "role": "user",
                    "content": [["type": "input_text", "text": "Input block"]]
                ]
            ])
        ]
        let transcript = CodexSessionParser.parseTranscript(content: lines.joined(separator: "\n"))
        XCTAssertFalse(transcript.truncated)
        let messages = transcript.messages
        XCTAssertEqual(messages.map(\.role), [
            .user, .assistant, .assistant, .user, .assistant, .tool, .tool, .user, .user
        ])
        XCTAssertEqual(messages.map(\.text), [
            "Plain user",
            "Block one",
            "Block two",
            "Event user",
            "Event agent",
            "shell › ls",
            "shell › ls -la",
            "Bad time",
            "Input block"
        ])
        XCTAssertEqual(messages[5].kind, .tool(name: "shell", detail: "ls"))
        XCTAssertEqual(messages[6].kind, .tool(name: "shell", detail: "ls -la"))
        let epoch = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(messages[0].timestamp, CodexSessionParser.parseDate("2026-12-22T10:00:00.000Z"))
        XCTAssertEqual(messages[5].timestamp, epoch)
        XCTAssertEqual(messages[6].timestamp, epoch)
        XCTAssertEqual(messages[7].timestamp, epoch)
        XCTAssertEqual(messages[8].timestamp, epoch)
        XCTAssertFalse(messages.contains { $0.text == "ignored" })
    }

    // MARK: - 4. Caps and truncation

    func testTitleCapMessageByteCapsAndTruncation() throws {
        let title60 = String(repeating: "a", count: 60)
        let title61 = String(repeating: "b", count: 61)
        let content60 = jsonLine(["type": "session_meta", "payload": ["title": title60]])
        let content61 = jsonLine(["type": "session_meta", "payload": ["title": title61]])
        let summary60 = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/t60.jsonl", content: content60),
            nonce: nonce
        ).first)
        let summary61 = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/t61.jsonl", content: content61),
            nonce: nonce
        ).first)
        XCTAssertEqual(summary60.title, title60)
        XCTAssertEqual(summary61.title, String(repeating: "b", count: 59) + "…")

        let multilineTitle = jsonLine([
            "type": "session_meta",
            "payload": ["title": "  Hola\n  mundo  "]
        ])
        let collapsed = try XCTUnwrap(CodexSessionParser.parseSummaries(
            output: summaryOutput(path: "/tmp/tm.jsonl", content: multilineTitle),
            nonce: nonce
        ).first)
        XCTAssertEqual(collapsed.title, "Hola mundo")

        let twoHundred = (0..<200).map { index in
            eventLine("user_message", "m\(index)")
        }.joined(separator: "\n")
        let exactly = CodexSessionParser.parseTranscript(content: twoHundred)
        XCTAssertFalse(exactly.truncated)
        XCTAssertEqual(exactly.messages.count, 200)

        let twoHundredOne = (0..<201).map { index in
            eventLine("user_message", "m\(index)")
        }.joined(separator: "\n")
        let capped = CodexSessionParser.parseTranscript(content: twoHundredOne)
        XCTAssertTrue(capped.truncated)
        XCTAssertEqual(capped.messages.count, 200)
        XCTAssertEqual(capped.messages.first?.text, "m0")
        XCTAssertEqual(capped.messages.last?.text, "m199")

        let prefix = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"user_message\",\"message\":\""
        let suffix = "\"}}\n"
        let payloadLength = CodexHarnessLimits.maxSessionReadBytes - prefix.utf8.count - suffix.utf8.count
        XCTAssertGreaterThan(payloadLength, 0)
        let exactContent = prefix + String(repeating: "x", count: payloadLength) + suffix
        XCTAssertEqual(exactContent.utf8.count, CodexHarnessLimits.maxSessionReadBytes)
        let exactTranscript = CodexSessionParser.parseTranscript(content: exactContent)
        XCTAssertFalse(exactTranscript.truncated)
        XCTAssertEqual(exactTranscript.messages.count, 1)

        let overContent = exactContent + "y"
        XCTAssertEqual(overContent.utf8.count, CodexHarnessLimits.maxSessionReadBytes + 1)
        let overTranscript = CodexSessionParser.parseTranscript(content: overContent)
        XCTAssertTrue(overTranscript.truncated)
        XCTAssertEqual(overTranscript.messages.count, 1)
        XCTAssertEqual(overTranscript.messages.first?.text.count, payloadLength)

        let readScript = CodexHarnessCommandBuilder.readSession(path: "/tmp/session.jsonl", nonce: nonce)
        XCTAssertTrue(readScript.contains("head -c 524289"))
        XCTAssertEqual(CodexHarnessLimits.maxSessionReadBytes, 524288)

        let partialLine = [
            eventLine("user_message", "first", timestamp: "2026-12-22T10:00:00.000Z"),
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"user_message\",\"message\":\"cut"
        ].joined(separator: "\n")
        let partialTranscript = CodexSessionParser.parseTranscript(content: partialLine)
        XCTAssertFalse(partialTranscript.truncated)
        XCTAssertEqual(partialTranscript.messages.map(\.text), ["first"])

        let interleaved = [
            eventLine("user_message", "one", timestamp: "2026-12-22T10:00:00.000Z"),
            jsonLine(["type": "turn_context", "payload": [:]]),
            "not json",
            messageLine(role: "assistant", content: "two", timestamp: "2026-12-22T10:00:01.000Z"),
            jsonLine(["type": "unknown"]),
            eventLine("agent_message", "three", timestamp: "2026-12-22T10:00:02.000Z")
        ].joined(separator: "\n")
        let ordered = CodexSessionParser.parseTranscript(content: interleaved)
        XCTAssertEqual(ordered.messages.map(\.text), ["one", "two", "three"])
        XCTAssertEqual(ordered.messages.map(\.role), [.user, .assistant, .assistant])
    }
}
