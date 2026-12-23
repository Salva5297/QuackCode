import Foundation
import XCTest
@testable import QuackCodeCore

final class HarnessChatModelTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func connectionID() -> UUID {
        UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!
    }

    // MARK: - 1. Construction and Codable tolerance

    func testConversationAndMessageCodableTolerance() throws {
        let emptyUsage = HarnessTokenUsage()
        XCTAssertNil(emptyUsage.input)
        XCTAssertNil(emptyUsage.output)
        XCTAssertNil(emptyUsage.cached)
        XCTAssertNil(emptyUsage.reasoning)
        XCTAssertNil(emptyUsage.summary)

        let minimalMessage = HarnessMessage(role: .user, text: "hola")
        XCTAssertEqual(minimalMessage.role, .user)
        XCTAssertEqual(minimalMessage.text, "hola")
        XCTAssertEqual(minimalMessage.kind, .text)
        XCTAssertEqual(minimalMessage.timestamp, epoch)
        XCTAssertNil(minimalMessage.usage)

        let fixedID = UUID(uuidString: "BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB")!
        let fixedDate = Date(timeIntervalSince1970: 1234)
        let fullMessage = HarnessMessage(
            id: fixedID,
            role: .assistant,
            text: "answer",
            kind: .tool(name: "Read", detail: "src"),
            timestamp: fixedDate,
            usage: HarnessTokenUsage(input: 10, output: 4)
        )
        XCTAssertEqual(fullMessage.id, fixedID)
        XCTAssertEqual(fullMessage.kind, .tool(name: "Read", detail: "src"))
        XCTAssertEqual(fullMessage.timestamp, fixedDate)

        let connection = connectionID()
        let minimalConversation = HarnessConversation(connectionID: connection)
        XCTAssertEqual(minimalConversation.connectionID, connection)
        XCTAssertEqual(minimalConversation.kind, .claudeCode)
        XCTAssertEqual(minimalConversation.title, "")
        XCTAssertTrue(minimalConversation.messages.isEmpty)
        XCTAssertEqual(minimalConversation.createdAt, epoch)
        XCTAssertEqual(minimalConversation.updatedAt, epoch)
        XCTAssertNil(minimalConversation.nativeSessionID)
        XCTAssertNil(minimalConversation.lastFailure)
        XCTAssertNotNil(minimalConversation.id)

        let fullConversation = HarnessConversation(
            id: fixedID,
            connectionID: connection,
            kind: .codex,
            title: "Full",
            nativeSessionID: "native",
            messages: [fullMessage],
            createdAt: fixedDate,
            updatedAt: fixedDate,
            lastFailure: "streamFailed"
        )
        XCTAssertEqual(fullConversation.nativeSessionID, "native")
        XCTAssertEqual(fullConversation.messages.count, 1)
        XCTAssertEqual(fullConversation.lastFailure, "streamFailed")

        let summary = HarnessSessionSummary(id: "s1", title: "Title")
        XCTAssertNil(summary.directory)
        XCTAssertNil(summary.updatedAt)
        XCTAssertNil(summary.path)

        let kinds: [HarnessMessageKind] = [
            .text,
            .tool(name: "Read", detail: "src/login.ts"),
            .tool(name: "X", detail: nil),
            .notice("nota")
        ]
        for kind in kinds {
            let data = try JSONEncoder().encode(kind)
            XCTAssertEqual(try JSONDecoder().decode(HarnessMessageKind.self, from: data), kind)
        }

        let toolData = try JSONEncoder().encode(HarnessMessageKind.tool(name: "Read", detail: "src"))
        let toolObject = try XCTUnwrap(JSONValue.parse(toolData)?.objectValue)
        XCTAssertEqual(toolObject["type"]?.stringValue, "tool")
        XCTAssertEqual(toolObject["name"]?.stringValue, "Read")
        XCTAssertEqual(toolObject["detail"]?.stringValue, "src")

        let nilDetailData = try JSONEncoder().encode(HarnessMessageKind.tool(name: "X", detail: nil))
        let nilDetailObject = try XCTUnwrap(JSONValue.parse(nilDetailData)?.objectValue)
        XCTAssertEqual(nilDetailObject["type"]?.stringValue, "tool")
        XCTAssertEqual(nilDetailObject["name"]?.stringValue, "X")
        XCTAssertNil(nilDetailObject["detail"])

        let noticeData = try JSONEncoder().encode(HarnessMessageKind.notice("nota"))
        let noticeObject = try XCTUnwrap(JSONValue.parse(noticeData)?.objectValue)
        XCTAssertEqual(noticeObject["type"]?.stringValue, "notice")
        XCTAssertEqual(noticeObject["text"]?.stringValue, "nota")
        let textData = try JSONEncoder().encode(HarnessMessageKind.text)
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: textData)["type"]?.stringValue, "text")

        func decodeKind(_ json: String) throws -> HarnessMessageKind {
            try JSONDecoder().decode(HarnessMessageKind.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try decodeKind(#"{"type":"text"}"#), .text)
        XCTAssertEqual(try decodeKind(#"{"type":"tool","name":"Read","detail":"src"}"#), .tool(name: "Read", detail: "src"))
        XCTAssertEqual(try decodeKind(#"{"type":"tool","name":"X"}"#), .tool(name: "X", detail: nil))
        XCTAssertEqual(try decodeKind(#"{"type":"tool"}"#), .tool(name: "", detail: nil))
        XCTAssertEqual(try decodeKind(#"{"type":"notice","text":"nota"}"#), .notice("nota"))
        XCTAssertEqual(try decodeKind(#"{"type":"notice"}"#), .notice(""))
        XCTAssertEqual(try decodeKind(#"{"type":"weird"}"#), .text)
        XCTAssertEqual(try decodeKind(#"{"name":"only"}"#), .text)
        XCTAssertEqual(try decodeKind(#"{}"#), .text)
        XCTAssertEqual(try decodeKind(#""just a string""#), .text)
        XCTAssertEqual(try decodeKind("42"), .text)
        XCTAssertEqual(try decodeKind("[1,2]"), .text)

        let messagesJSON = """
        {"connectionID":"\(connection.uuidString)","messages":[
          {"role":"user","text":"ok"},
          "not-an-object",
          42,
          {"role":"weird","text":5},
          {"kind":{"type":"tool","name":"Read"}}
        ],"extra":"ignored"}
        """
        let decoded = try JSONDecoder().decode(HarnessConversation.self, from: Data(messagesJSON.utf8))
        XCTAssertEqual(decoded.connectionID, connection)
        XCTAssertEqual(decoded.messages.count, 3)
        XCTAssertEqual(decoded.messages[0].role, .user)
        XCTAssertEqual(decoded.messages[0].text, "ok")
        XCTAssertEqual(decoded.messages[1].role, .assistant)
        XCTAssertEqual(decoded.messages[1].text, "")
        XCTAssertEqual(decoded.messages[1].timestamp, epoch)
        XCTAssertEqual(decoded.messages[1].kind, .text)
        XCTAssertEqual(decoded.messages[2].role, .assistant)
        XCTAssertEqual(decoded.messages[2].kind, .tool(name: "Read", detail: nil))

        let defaultsJSON = """
        {"connectionID":"\(connection.uuidString)","messages":[{"role":"odd","kind":{"type":"unknown"}}]}
        """
        let tolerant = try JSONDecoder().decode(HarnessConversation.self, from: Data(defaultsJSON.utf8))
        XCTAssertEqual(tolerant.kind, .claudeCode)
        XCTAssertEqual(tolerant.title, "")
        XCTAssertEqual(tolerant.createdAt, epoch)
        XCTAssertEqual(tolerant.messages.count, 1)
        XCTAssertEqual(tolerant.messages[0].role, .assistant)
        XCTAssertEqual(tolerant.messages[0].kind, .text)

        withLanguage(.english) {
            XCTAssertEqual(HarnessConversation(connectionID: connection).displayTitle, "Harness chat")
            XCTAssertEqual(
                HarnessTokenUsage(input: 2, output: nil).summary,
                "2 input · 0 output tokens"
            )
        }
        withLanguage(.spanish) {
            XCTAssertEqual(HarnessConversation(connectionID: connection).displayTitle, "Charla con arnés")
            XCTAssertEqual(
                HarnessTokenUsage(input: 2, output: 3).summary,
                "2 entrada · 3 salida tokens"
            )
            var conversation = HarnessConversation(connectionID: connection)
            conversation.title = "  "
            XCTAssertEqual(conversation.displayTitle, "Charla con arnés")
        }
        XCTAssertNil(HarnessTokenUsage(cached: 3).summary)
    }

    // MARK: - 2. Store

    func testConversationStoreRoundTripMax30NewestFirstAndNoPassword() throws {
        let defaults = Fixture.defaults(function: #function)
        XCTAssertTrue(HarnessConversationStore.load(defaults: defaults).isEmpty)

        let connection = connectionID()
        let oldID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        let newID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        let older = HarnessConversation(
            id: oldID,
            connectionID: connection,
            title: "Old",
            messages: [HarnessMessage(role: .user, text: "hello")],
            createdAt: Date(timeIntervalSince1970: 10),
            updatedAt: Date(timeIntervalSince1970: 10)
        )
        let newer = HarnessConversation(
            id: newID,
            connectionID: connection,
            title: "New",
            createdAt: Date(timeIntervalSince1970: 20),
            updatedAt: Date(timeIntervalSince1970: 20)
        )
        let nonCLI = HarnessConversation(
            connectionID: connection,
            kind: .openCode,
            title: "OpenCode",
            updatedAt: Date(timeIntervalSince1970: 30)
        )
        HarnessConversationStore.save([older, newer, nonCLI], defaults: defaults)
        let loaded = HarnessConversationStore.load(defaults: defaults)
        XCTAssertEqual(loaded.map(\.id), [newID, oldID])
        XCTAssertEqual(loaded.first?.title, "New")

        let raw = defaults.data(forKey: HarnessConversationStore.storageKey)
        let json = String(decoding: raw ?? Data(), as: UTF8.self)
        XCTAssertFalse(json.contains("password"))
        XCTAssertFalse(json.contains("apiKey"))
        XCTAssertFalse(json.contains("keychainAccount"))

        var list: [HarnessConversation] = []
        for index in 0..<32 {
            let id = UUID(uuidString: String(format: "00000000-0000-4000-9000-%012d", index))!
            list.append(HarnessConversation(
                id: id,
                connectionID: connection,
                title: "C\(index)",
                updatedAt: Date(timeIntervalSince1970: TimeInterval(index))
            ))
        }
        let trimmed = HarnessConversationStore.sorted(list).prefix(30)
        XCTAssertEqual(trimmed.count, 30)
        XCTAssertEqual(trimmed.first?.title, "C31")
        XCTAssertFalse(trimmed.contains { $0.title == "C0" })

        var saved: [HarnessConversation] = []
        for conversation in list {
            saved = HarnessConversationStore.upsert(conversation, in: saved)
        }
        XCTAssertEqual(saved.count, 30)
        let updatedOld = HarnessConversation(
            id: oldID,
            connectionID: connection,
            title: "Renamed",
            updatedAt: Date(timeIntervalSince1970: 99)
        )
        let upserted = HarnessConversationStore.upsert(updatedOld, in: [older, newer])
        XCTAssertEqual(upserted.map(\.id), [oldID, newID])
        XCTAssertEqual(upserted.first?.title, "Renamed")
        let cappedUpsert = HarnessConversationStore.upsert(updatedOld, in: Array(list.prefix(30)))
        XCTAssertEqual(cappedUpsert.count, 30)
        XCTAssertEqual(cappedUpsert.first?.id, oldID)

        let tieA = HarnessConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!,
            connectionID: connection,
            updatedAt: Date(timeIntervalSince1970: 50)
        )
        let tieB = HarnessConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!,
            connectionID: connection,
            updatedAt: Date(timeIntervalSince1970: 50)
        )
        XCTAssertEqual(HarnessConversationStore.sorted([tieB, tieA]).map(\.id), [tieA.id, tieB.id])

        defaults.set(Data("not json".utf8), forKey: HarnessConversationStore.storageKey)
        XCTAssertTrue(HarnessConversationStore.load(defaults: defaults).isEmpty)
    }

    // MARK: - 3. Store cleanup and old JSON

    func testStoreRemoveAndRemoveAllConnection() throws {
        let defaults = Fixture.defaults(function: #function)
        let connectionA = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
        let connectionB = UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!
        let first = HarnessConversation(connectionID: connectionA, title: "A1")
        let second = HarnessConversation(connectionID: connectionA, title: "A2")
        let other = HarnessConversation(connectionID: connectionB, title: "B1")

        let removed = HarnessConversationStore.remove(id: first.id, from: [first, second, other])
        XCTAssertEqual(removed.map(\.id), [second.id, other.id])
        XCTAssertEqual(HarnessConversationStore.remove(id: UUID(), from: [first, other]).map(\.id), [first.id, other.id])

        let remaining = HarnessConversationStore.removeAll(connectionID: connectionA, from: [first, second, other])
        XCTAssertEqual(remaining.map(\.id), [other.id])
        HarnessConversationStore.save(remaining, defaults: defaults)
        XCTAssertEqual(HarnessConversationStore.load(defaults: defaults).map(\.id), [other.id])

        let oldJSON = """
        [{"id":"00000000-0000-4000-8000-0000000000C1","connectionID":"\(connectionA.uuidString)","kind":"claudeCode","title":"Old","messages":[{"role":"user","text":"hi"}],"createdAt":0,"updatedAt":0}]
        """
        defaults.set(Data(oldJSON.utf8), forKey: HarnessConversationStore.storageKey)
        let old = try XCTUnwrap(HarnessConversationStore.load(defaults: defaults).first)
        XCTAssertEqual(old.title, "Old")
        XCTAssertNil(old.nativeSessionID)
        XCTAssertNil(old.lastFailure)
        XCTAssertEqual(old.messages.count, 1)
        XCTAssertNil(old.messages.first?.usage)
        XCTAssertEqual(old.messages.first?.text, "hi")
    }

    // MARK: - 4. Engine begin/apply/complete

    func testEngineBeginApplyAndComplete() {
        let connection = connectionID()
        let start = Date(timeIntervalSince1970: 1000)
        let later = Date(timeIntervalSince1970: 1001)
        var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertFalse(engine.beginTurn(prompt: "   ", now: start))

        let longPrompt = "  " + String(repeating: "a", count: 48) + "b  "
        XCTAssertTrue(engine.beginTurn(prompt: longPrompt, now: start))
        XCTAssertFalse(engine.beginTurn(prompt: "again", now: start))
        XCTAssertEqual(engine.conversation.messages.count, 1)
        XCTAssertEqual(engine.conversation.messages[0].role, .user)
        XCTAssertEqual(engine.conversation.messages[0].text, String(repeating: "a", count: 48) + "b")
        XCTAssertEqual(engine.conversation.title, String(repeating: "a", count: 48))
        XCTAssertEqual(engine.conversation.title.count, 48)
        XCTAssertFalse(engine.conversation.title.hasSuffix("…"))

        var newlineEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(newlineEngine.beginTurn(prompt: "line1\nline2", now: start))
        XCTAssertEqual(newlineEngine.conversation.title, "line1 line2")

        engine.apply(.sessionStarted(sessionID: "s1", model: "m"), now: later)
        XCTAssertEqual(engine.conversation.nativeSessionID, "s1")
        engine.apply(.sessionStarted(sessionID: "s2", model: "m"), now: later)
        XCTAssertEqual(engine.conversation.nativeSessionID, "s1")

        engine.apply(.textDelta("Voy "), now: later)
        engine.apply(.textDelta("a revisar."), now: later)
        XCTAssertEqual(engine.streamingText, "Voy a revisar.")
        engine.apply(.usage(HarnessTokenUsage(input: 1200, output: 80)), now: later)
        engine.apply(.toolStarted(name: "Read", detail: "src/login.ts"), now: later)
        XCTAssertEqual(engine.conversation.messages.count, 3)
        XCTAssertEqual(engine.conversation.messages[1].role, .assistant)
        XCTAssertEqual(engine.conversation.messages[1].text, "Voy a revisar.")
        XCTAssertEqual(engine.conversation.messages[1].usage, HarnessTokenUsage(input: 1200, output: 80))
        XCTAssertEqual(engine.conversation.messages[2].role, .tool)
        XCTAssertEqual(engine.conversation.messages[2].text, "Read › src/login.ts")
        XCTAssertEqual(engine.conversation.messages[2].kind, .tool(name: "Read", detail: "src/login.ts"))

        engine.apply(.assistantText("Listo."), now: later)
        XCTAssertEqual(engine.streamingText, "Listo.")
        engine.apply(.usage(HarnessTokenUsage(input: 5, output: 2)), now: later)
        engine.apply(.result(text: "Listo.", sessionID: "s1", isError: false), now: later)
        let finishTime = Date(timeIntervalSince1970: 1002)
        XCTAssertTrue(engine.finish(exitCode: 0, now: finishTime))
        XCTAssertFalse(engine.isRunning)
        XCTAssertEqual(engine.streamingText, "")
        XCTAssertNil(engine.failure)
        XCTAssertNil(engine.conversation.lastFailure)
        XCTAssertEqual(engine.conversation.updatedAt, finishTime)
        let last = engine.conversation.messages.last
        XCTAssertEqual(last?.role, .assistant)
        XCTAssertEqual(last?.text, "Listo.")
        XCTAssertEqual(last?.usage, HarnessTokenUsage(input: 5, output: 2))
        let countAfterFinish = engine.conversation.messages.count
        XCTAssertFalse(engine.finish(exitCode: 0, now: finishTime))
        XCTAssertFalse(engine.fail(.timedOut, now: finishTime))
        XCTAssertFalse(engine.cancel(now: finishTime))
        XCTAssertEqual(engine.conversation.messages.count, countAfterFinish)

        var fallback = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(fallback.beginTurn(prompt: "x", now: start))
        fallback.apply(.usage(HarnessTokenUsage(input: 1, output: 2)), now: later)
        fallback.apply(.result(text: "Only result", sessionID: "s2", isError: false), now: later)
        XCTAssertTrue(fallback.finish(exitCode: 0, now: finishTime))
        XCTAssertEqual(fallback.conversation.messages.last?.text, "Only result")
        XCTAssertEqual(fallback.conversation.messages.last?.usage, HarnessTokenUsage(input: 1, output: 2))
        XCTAssertEqual(fallback.conversation.nativeSessionID, "s2")

        var existing = HarnessConversation(connectionID: connection, nativeSessionID: "orig")
        var existingEngine = HarnessChatEngine(conversation: existing)
        XCTAssertTrue(existingEngine.beginTurn(prompt: "resume", now: start))
        existingEngine.apply(.sessionStarted(sessionID: "new", model: nil), now: later)
        XCTAssertEqual(existingEngine.conversation.nativeSessionID, "orig")
        existing = existingEngine.conversation
        XCTAssertEqual(existing.nativeSessionID, "orig")
    }

    // MARK: - 5. Engine cancel keeps partial answer

    func testEngineStopKeepsPartialAndCancelStatus() {
        let connection = connectionID()
        let start = Date(timeIntervalSince1970: 100)
        let end = Date(timeIntervalSince1970: 101)
        var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(engine.beginTurn(prompt: "Prompt", now: start))
        engine.apply(.textDelta("Voy "), now: start)
        engine.apply(.textDelta("a revisar."), now: start)

        XCTAssertTrue(engine.cancel(now: end))
        XCTAssertFalse(engine.isRunning)
        XCTAssertEqual(engine.failure, .cancelled)
        XCTAssertEqual(engine.conversation.lastFailure, "cancelled")
        XCTAssertEqual(engine.streamingText, "")
        XCTAssertEqual(engine.conversation.messages.last?.role, .assistant)
        XCTAssertEqual(engine.conversation.messages.last?.text, "Voy a revisar.")
        XCTAssertFalse(engine.finish(exitCode: 0, now: end))
        XCTAssertFalse(engine.fail(.timedOut, now: end))
        XCTAssertFalse(engine.cancel(now: end))

        withLanguage(.english) {
            XCTAssertEqual(HarnessChatFailure.cancelled.message, "The run was stopped.")
        }
        withLanguage(.spanish) {
            XCTAssertEqual(HarnessChatFailure.cancelled.message, "Se detuvo la ejecución.")
        }

        XCTAssertTrue(engine.beginTurn(prompt: "Again", now: end))
        XCTAssertNil(engine.failure)
        XCTAssertNil(engine.conversation.lastFailure)
        engine.apply(.result(text: "Done", sessionID: nil, isError: false), now: end)
        XCTAssertTrue(engine.finish(exitCode: 0, now: end))
        XCTAssertEqual(engine.conversation.messages.last?.text, "Done")
    }

    // MARK: - 6. Failure paths and copy

    func testEngineFailurePathsAndFailureCopy() {
        let connection = connectionID()
        let now = Date(timeIntervalSince1970: 500)
        var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(engine.beginTurn(prompt: "Fail", now: now))
        engine.apply(.result(text: "boom", sessionID: nil, isError: true), now: now)
        XCTAssertTrue(engine.finish(exitCode: 0, now: now))
        XCTAssertEqual(engine.failure, .resultError("boom"))
        XCTAssertEqual(engine.conversation.lastFailure, "resultError")
        XCTAssertEqual(engine.conversation.messages.count, 1)

        let longDetail = String(repeating: "z", count: 201)
        withLanguage(.english) {
            XCTAssertEqual(
                HarnessChatFailure.resultError(longDetail).message,
                "Claude Code returned an error: " + String(repeating: "z", count: 200)
            )
            XCTAssertFalse(HarnessChatFailure.resultError(longDetail).message.hasSuffix("…"))
            XCTAssertEqual(
                HarnessChatFailure.resultError("   ").message,
                "Claude Code returned an error."
            )
            XCTAssertEqual(
                HarnessChatFailure.resultError("  a\n b\tc  ").message,
                "Claude Code returned an error: a b c"
            )
            XCTAssertEqual(HarnessChatFailure.resultError(nil).message, "Claude Code returned an error.")
        }
        withLanguage(.spanish) {
            XCTAssertEqual(
                HarnessChatFailure.resultError("boom").message,
                "Claude Code devolvió un error: boom"
            )
            XCTAssertEqual(
                HarnessChatFailure.resultError("   ").message,
                "Claude Code devolvió un error."
            )
        }

        func failureAfter(_ event: HarnessStreamEvent, exitCode: Int = 0) -> HarnessChatFailure? {
            var local = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
            _ = local.beginTurn(prompt: "p", now: now)
            local.apply(event, now: now)
            _ = local.finish(exitCode: exitCode, now: now)
            return local.failure
        }
        XCTAssertEqual(failureAfter(.failed("exit(2)")), .processExit(2))
        XCTAssertEqual(failureAfter(.failed("empty-stream")), .emptyStream)
        XCTAssertEqual(failureAfter(.failed("missing-result")), .missingResult)
        XCTAssertEqual(failureAfter(.failed("weird")), .streamFailed("weird"))
        XCTAssertEqual(
            failureAfter(.result(text: "ok", sessionID: nil, isError: false), exitCode: 3),
            .processExit(3)
        )

        var partial = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(partial.beginTurn(prompt: "Partial", now: now))
        partial.apply(.textDelta("Partial answer"), now: now)
        partial.apply(.usage(HarnessTokenUsage(input: 3, output: 1)), now: now)
        XCTAssertTrue(partial.fail(.timedOut, now: now))
        XCTAssertEqual(partial.failure, .timedOut)
        XCTAssertEqual(partial.conversation.messages.last?.text, "Partial answer")
        XCTAssertEqual(partial.conversation.messages.last?.usage, HarnessTokenUsage(input: 3, output: 1))
        XCTAssertEqual(partial.conversation.lastFailure, "timedOut")

        let runErrors: [(HarnessRunError, HarnessChatFailure)] = [
            (.connectionClosed, .connectionClosed),
            (.authenticationFailed, .authenticationFailed),
            (.passwordNotSupported, .passwordNotSupported),
            (.unreachable, .unreachable),
            (.timedOut, .timedOut),
            (.invalidChannel, .invalidChannel),
            (.missingPassword, .missingPassword),
            (.missingSentinel, .missingSentinel),
            (.truncated, .truncated),
            (.cancelled, .cancelled),
            (.unsupportedKind, .unsupportedKind),
            (.commandFailed(7), .processExit(7))
        ]
        for (runError, expected) in runErrors {
            XCTAssertEqual(HarnessChatFailure.from(runError), expected)
        }

        let allFailures: [HarnessChatFailure] = [
            .missingConnection,
            .missingPassword,
            .unsupportedKind,
            .cancelled,
            .connectionClosed,
            .authenticationFailed,
            .passwordNotSupported,
            .unreachable,
            .timedOut,
            .invalidChannel,
            .missingSentinel,
            .truncated,
            .emptyStream,
            .missingResult,
            .resultError("detail"),
            .processExit(4),
            .streamFailed("reason")
        ]
        XCTAssertEqual(Set(allFailures.map(\.persistenceCode)).count, allFailures.count)
        var spanish: [String] = []
        var english: [String] = []
        withLanguage(.spanish) { spanish = allFailures.map(\.message) }
        withLanguage(.english) { english = allFailures.map(\.message) }
        XCTAssertEqual(spanish.count, allFailures.count)
        XCTAssertEqual(english.count, allFailures.count)
        for index in allFailures.indices {
            XCTAssertFalse(spanish[index].isEmpty)
            XCTAssertFalse(english[index].isEmpty)
            XCTAssertNotEqual(spanish[index], english[index])
        }
    }
}
