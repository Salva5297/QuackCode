import Foundation
import XCTest
@testable import QuackCodeCore

final class CodexAppServerTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func connection(
        directory: String = "/Users/ana/proyecto",
        command: String = "/usr/local/bin/codex",
        model: String? = nil,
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

    private func parsed(_ data: Data) throws -> JSONValue {
        XCTAssertTrue(data.last == 0x0A, "Encoded line must end with newline")
        XCTAssertNotEqual(data.dropLast().last, 0x0A, "Encoded line must have exactly one newline")
        return try XCTUnwrap(JSONValue.parse(data))
    }

    private func responseLine(id: JSONValue, result: JSONValue) -> Data {
        CodexAppServerCodec.encodeResult(id: id, result: result)
    }

    private func notificationLine(_ method: String, _ params: JSONValue) -> Data {
        CodexAppServerCodec.encodeNotification(method: method, params: params)
    }

    private func driveToInTurn(
        _ driver: inout CodexAppServerDriver,
        resumeID: String? = nil,
        completion: (CodexAppServerStep) -> Void = { _ in }
    ) {
        _ = driver.start()
        let initStep = driver.consume(responseLine(id: .number(0), result: .object([:])))
        completion(initStep)
        let threadID = resumeID ?? "thr_1"
        let threadStep = driver.consume(
            responseLine(id: .number(1), result: .object(["thread": .object(["id": .string(threadID)])]))
        )
        completion(threadStep)
        let turnStep = driver.consume(
            responseLine(
                id: .number(2),
                result: .object([
                    "turn": .object([
                        "id": .string("turn_1"),
                        "status": .string("inProgress"),
                        "items": .array([])
                    ])
                ])
            )
        )
        completion(turnStep)
    }

    // MARK: - 1. JSON-RPC codec

    func testJSONRPCEncodeDecodeRequestsNotificationsResponsesErrors() throws {
        let request = CodexAppServerCodec.encodeRequest(
            id: .number(7),
            method: "thread/start",
            params: .object(["cwd": .string("/tmp")])
        )
        XCTAssertEqual(try parsed(request), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(7),
            "method": .string("thread/start"),
            "params": .object(["cwd": .string("/tmp")])
        ]))
        let nilParams = CodexAppServerCodec.encodeRequest(id: .string("req_9"), method: "ping", params: nil)
        XCTAssertEqual(try parsed(nilParams), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("req_9"),
            "method": .string("ping")
        ]))

        let notification = CodexAppServerCodec.encodeNotification(method: "initialized", params: .object([:]))
        XCTAssertEqual(try parsed(notification), .object([
            "jsonrpc": .string("2.0"),
            "method": .string("initialized"),
            "params": .object([:])
        ]))

        let result = CodexAppServerCodec.encodeResult(id: .string("req_9"), result: .null)
        XCTAssertEqual(try parsed(result), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("req_9"),
            "result": .null
        ]))

        let error = CodexAppServerCodec.encodeError(id: .number(7), code: -32601, message: "Method not found")
        let errorValue = try parsed(error)
        XCTAssertEqual(errorValue, .object([
            "jsonrpc": .string("2.0"),
            "id": .number(7),
            "error": .object([
                "code": .number(-32601),
                "message": .string("Method not found")
            ])
        ]))
        XCTAssertNil(errorValue["error"]?["data"])

        XCTAssertEqual(
            CodexAppServerCodec.decode(try parsed(request)),
            .request(id: .number(7), method: "thread/start", params: .object(["cwd": .string("/tmp")]))
        )
        XCTAssertEqual(
            CodexAppServerCodec.decode(try parsed(notification)),
            .notification(method: "initialized", params: .object([:]))
        )
        XCTAssertEqual(
            CodexAppServerCodec.decode(try parsed(result)),
            .response(id: .string("req_9"), result: .null)
        )
        XCTAssertEqual(
            CodexAppServerCodec.decode(errorValue),
            .error(id: .number(7), code: -32601, message: "Method not found")
        )

        XCTAssertEqual(
            CodexAppServerCodec.decode(.object(["jsonrpc": .string("2.0"), "method": .string("x")])),
            .notification(method: "x", params: nil)
        )
        XCTAssertEqual(
            CodexAppServerCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": .null,
                "method": .string("x"),
                "params": .null
            ])),
            .notification(method: "x", params: .null)
        )
        XCTAssertEqual(
            CodexAppServerCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": .number(1),
                "method": .string("x"),
                "extra": .bool(true)
            ])),
            .request(id: .number(1), method: "x", params: nil)
        )
        XCTAssertEqual(
            CodexAppServerCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": .number(1),
                "result": .string("ok"),
                "extra": .object([:])
            ])),
            .response(id: .number(1), result: .string("ok"))
        )

        for invalidID in [
            JSONValue.number(1.5),
            .bool(true),
            .object([:]),
            .array([])
        ] {
            XCTAssertNil(CodexAppServerCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": invalidID,
                "method": .string("x")
            ])))
            XCTAssertNil(CodexAppServerCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": invalidID,
                "result": .null
            ])))
        }
        XCTAssertNil(CodexAppServerCodec.decode(.null))
        XCTAssertNil(CodexAppServerCodec.decode(.array([])))
        XCTAssertNil(CodexAppServerCodec.decode(.object(["jsonrpc": .string("2.0")])))
        XCTAssertNil(CodexAppServerCodec.decode(.object([
            "jsonrpc": .string("2.0"),
            "id": .number(1),
            "error": .object(["code": .string("bad"), "message": .string("x")])
        ])))
    }

    // MARK: - 2. Incremental framer

    func testIncrementalLineFramerSplitsCRLFUTF8AndMalformedLines() throws {
        var fresh = CodexAppServerLineFramer()
        XCTAssertEqual(fresh.malformedLineCount, 0)
        XCTAssertTrue(fresh.consume(Data()).isEmpty)
        XCTAssertTrue(fresh.finish().isEmpty)

        let first = CodexAppServerCodec.encodeRequest(
            id: .number(0),
            method: "initialize",
            params: .object(["name": .string("QuackCode")])
        )
        let second = CodexAppServerCodec.encodeNotification(
            method: "ping",
            params: .object(["text": .string("Hola ñ 😀")])
        )
        let combined = first + second
        let expected: [CodexAppServerMessage] = [
            .request(id: .number(0), method: "initialize", params: .object(["name": .string("QuackCode")])),
            .notification(method: "ping", params: .object(["text": .string("Hola ñ 😀")]))
        ]

        var byteByByte = CodexAppServerLineFramer()
        var byteMessages: [CodexAppServerMessage] = []
        for byte in combined {
            byteMessages.append(contentsOf: byteByByte.consume(Data([byte])))
        }
        byteMessages.append(contentsOf: byteByByte.finish())
        XCTAssertEqual(byteMessages, expected)
        XCTAssertEqual(byteByByte.malformedLineCount, 0)

        let crlf = String(decoding: combined, as: UTF8.self)
            .replacingOccurrences(of: "\n", with: "\r\n") + "\r\n   \r\n"
        var split = CodexAppServerLineFramer()
        var splitMessages: [CodexAppServerMessage] = []
        let data = Data(crlf.utf8)
        var offset = 0
        while offset < data.count {
            let end = min(offset + 7, data.count)
            splitMessages.append(contentsOf: split.consume(data.subdata(in: offset..<end)))
            offset = end
        }
        splitMessages.append(contentsOf: split.finish())
        XCTAssertEqual(splitMessages, expected)
        XCTAssertEqual(split.malformedLineCount, 0)

        var malformed = CodexAppServerLineFramer()
        XCTAssertTrue(malformed.consume(Data("not json\n".utf8)).isEmpty)
        XCTAssertEqual(malformed.malformedLineCount, 1)
        XCTAssertTrue(malformed.consume(Data("{\"jsonrpc\":\"2.0\",\"id\":1.5,\"method\":\"x\"}\n".utf8)).isEmpty)
        XCTAssertEqual(malformed.malformedLineCount, 2)
        XCTAssertTrue(malformed.consume(Data("\n   \n".utf8)).isEmpty)
        XCTAssertEqual(malformed.malformedLineCount, 2)

        let trailing = CodexAppServerCodec.encodeNotification(method: "trailing", params: nil)
        XCTAssertTrue(trailing.last == 0x0A)
        let trailingNoNewline = trailing.dropLast()
        var unfinished = CodexAppServerLineFramer()
        XCTAssertTrue(unfinished.consume(Data(trailingNoNewline)).isEmpty)
        XCTAssertEqual(unfinished.finish(), [.notification(method: "trailing", params: nil)])
        XCTAssertEqual(unfinished.finish(), [])
        XCTAssertEqual(unfinished.malformedLineCount, 0)
    }

    // MARK: - 3. Script and thread/start sequence

    func testAppServerScriptAndHandshakeThreadStartSequence() throws {
        let script = CodexHarnessCommandBuilder.appServer(connection: connection(), nonce: nonce)
        let expectedScript = [
            "# qc:codex-app-server",
            "cd '/Users/ana/proyecto' && '/usr/local/bin/codex' app-server; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ].joined(separator: "\n")
        XCTAssertEqual(script, expectedScript)
        XCTAssertFalse(script.hasSuffix("\n"))
        for forbidden in ["--listen", "ws://", "unix://", "Revisa el repo", "--model", "approval"] {
            XCTAssertFalse(script.contains(forbidden), "App-server script contains \(forbidden)")
        }

        var driver = CodexAppServerDriver(connection: connection(), prompt: "Revisa el repo", resumeSessionID: nil)
        XCTAssertEqual(driver.phase, .idle)
        XCTAssertFalse(driver.sawTurnStarted)
        XCTAssertNil(driver.threadID)
        XCTAssertNil(driver.turnID)

        let initializeWrites = driver.start()
        XCTAssertEqual(initializeWrites.count, 1)
        XCTAssertEqual(driver.phase, .awaitingInitialize)
        XCTAssertEqual(try parsed(initializeWrites[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(0),
            "method": .string("initialize"),
            "params": .object([
                "clientInfo": .object([
                    "name": .string("QuackCode"),
                    "title": .string("QuackCode"),
                    "version": .string("1")
                ]),
                "capabilities": .object(["experimentalApi": .bool(true)])
            ])
        ]))
        XCTAssertTrue(driver.start().isEmpty)

        let initializedStep = driver.consume(
            responseLine(
                id: .number(0),
                result: .object([
                    "userAgent": .string("codex/0.136"),
                    "platformFamily": .string("unix"),
                    "platformOs": .string("macos")
                ])
            )
        )
        XCTAssertTrue(initializedStep.events.isEmpty)
        XCTAssertNil(initializedStep.terminal)
        XCTAssertEqual(initializedStep.writes.count, 2)
        XCTAssertEqual(try parsed(initializedStep.writes[0]), .object([
            "jsonrpc": .string("2.0"),
            "method": .string("initialized"),
            "params": .object([:])
        ]))
        XCTAssertEqual(try parsed(initializedStep.writes[1]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(1),
            "method": .string("thread/start"),
            "params": .object(["cwd": .string("/Users/ana/proyecto")])
        ]))
        XCTAssertEqual(driver.phase, .awaitingThread)
        XCTAssertFalse(driver.sawTurnStarted)

        let threadStep = driver.consume(
            responseLine(
                id: .number(1),
                result: .object(["thread": .object(["id": .string("thr_1")])])
            )
        )
        XCTAssertEqual(threadStep.events, [.sessionStarted(sessionID: "thr_1", model: nil)])
        XCTAssertNil(threadStep.terminal)
        XCTAssertEqual(threadStep.writes.count, 1)
        XCTAssertEqual(try parsed(threadStep.writes[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(2),
            "method": .string("turn/start"),
            "params": .object([
                "threadId": .string("thr_1"),
                "input": .array([
                    .object([
                        "type": .string("text"),
                        "text": .string("Revisa el repo")
                    ])
                ]),
                "cwd": .string("/Users/ana/proyecto"),
                "approvalPolicy": .string("never"),
                "sandboxPolicy": .object(["type": .string("readOnly")])
            ])
        ]))
        XCTAssertEqual(driver.threadID, "thr_1")
        XCTAssertTrue(driver.sawTurnStarted)
        XCTAssertEqual(driver.phase, .awaitingTurn)
    }

    // MARK: - 4. Thread resume variants

    func testHandshakeThreadResumeAndTurnStartVariants() throws {
        let resumeID = "33333333-3333-4333-8333-333333333333"
        var resumed = CodexAppServerDriver(
            connection: connection(model: " gpt-5.2-codex "),
            prompt: "Sigue",
            resumeSessionID: " \(resumeID) "
        )
        _ = resumed.start()
        let initStep = resumed.consume(responseLine(id: .number(0), result: .null))
        XCTAssertEqual(try parsed(initStep.writes[1]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(1),
            "method": .string("thread/resume"),
            "params": .object(["threadId": .string(resumeID)])
        ]))
        let threadStep = resumed.consume(
            responseLine(
                id: .number(1),
                result: .object(["thread": .object(["id": .string(resumeID)])])
            )
        )
        XCTAssertEqual(threadStep.events, [.sessionStarted(sessionID: resumeID, model: nil)])
        let turnParams = try XCTUnwrap(parsed(threadStep.writes[0])["params"]?.objectValue)
        XCTAssertEqual(turnParams["threadId"]?.stringValue, resumeID)
        XCTAssertEqual(turnParams["model"]?.stringValue, "gpt-5.2-codex")

        for invalidResume in ["", "   ", "-x", "abc\ndef", "abc\u{7f}"] {
            var fresh = CodexAppServerDriver(
                connection: connection(),
                prompt: "Hola",
                resumeSessionID: invalidResume
            )
            _ = fresh.start()
            let step = fresh.consume(responseLine(id: .number(0), result: .object([:])))
            XCTAssertEqual(try parsed(step.writes[1])["method"]?.stringValue, "thread/start")
        }

        var missingThread = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = missingThread.start()
        _ = missingThread.consume(responseLine(id: .number(0), result: .object([:])))
        let missingStep = missingThread.consume(
            responseLine(id: .number(1), result: .object(["thread": .object(["id": .string("")])]))
        )
        XCTAssertEqual(missingStep.events, [.failed("thread/start: missing thread id")])
        XCTAssertEqual(missingStep.terminal, .failed("thread/start: missing thread id"))
        XCTAssertTrue(missingStep.writes.isEmpty)
        XCTAssertEqual(missingThread.phase, .finished)
        XCTAssertFalse(missingThread.sawTurnStarted)

        var errorThread = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: resumeID)
        _ = errorThread.start()
        _ = errorThread.consume(responseLine(id: .number(0), result: .object([:])))
        let errorStep = errorThread.consume(
            CodexAppServerCodec.encodeError(id: .number(1), code: -32000, message: "boom")
        )
        XCTAssertEqual(errorStep.events, [.failed("thread/resume: boom")])
        XCTAssertEqual(errorStep.terminal, .failed("thread/resume: boom"))
        XCTAssertEqual(errorThread.phase, .finished)
        XCTAssertFalse(errorThread.sawTurnStarted)

        for blankModel in [nil, "", "   \n"] {
            var fresh = CodexAppServerDriver(connection: connection(model: blankModel), prompt: "Hola", resumeSessionID: nil)
            _ = fresh.start()
            _ = fresh.consume(responseLine(id: .number(0), result: .object([:])))
            let step = fresh.consume(
                responseLine(id: .number(1), result: .object(["thread": .object(["id": .string("thr_1")])]))
            )
            let params = try XCTUnwrap(parsed(step.writes[0])["params"]?.objectValue)
            XCTAssertNil(params["model"])
        }
    }

    // MARK: - 5. Turn start shapes

    func testTurnStartSandboxPoliciesApprovalAndModelParams() throws {
        let prompt = "Revisa \"esto\"\n- y ñ"
        var workspace = CodexAppServerDriver(
            connection: connection(model: " gpt-5.2-codex ", posture: .workspaceWrite),
            prompt: prompt,
            resumeSessionID: nil
        )
        _ = workspace.start()
        _ = workspace.consume(responseLine(id: .number(0), result: .object([:])))
        let startStep = workspace.consume(
            responseLine(id: .number(1), result: .object(["thread": .object(["id": .string("thr_1")])]))
        )
        let startValue = try parsed(startStep.writes[0])
        let params = try XCTUnwrap(startValue["params"]?.objectValue)
        XCTAssertEqual(params["approvalPolicy"]?.stringValue, "never")
        XCTAssertEqual(params["sandboxPolicy"], .object(["type": .string("workspaceWrite")]))
        XCTAssertEqual(params["sandboxPolicy"]?.objectValue?.count, 1)
        XCTAssertEqual(params["model"]?.stringValue, "gpt-5.2-codex")
        XCTAssertEqual(params["cwd"]?.stringValue, "/Users/ana/proyecto")
        XCTAssertEqual(
            params["input"],
            .array([.object(["type": .string("text"), "text": .string(prompt)])])
        )
        XCTAssertFalse(startStep.writes[0].contains(Data("'Revisa".utf8)))

        let turnStep = workspace.consume(
            responseLine(
                id: .number(2),
                result: .object([
                    "turn": .object([
                        "id": .string("turn_1"),
                        "status": .string("inProgress"),
                        "items": .array([]),
                        "error": .null
                    ])
                ])
            )
        )
        XCTAssertTrue(turnStep.events.isEmpty)
        XCTAssertTrue(turnStep.writes.isEmpty)
        XCTAssertNil(turnStep.terminal)
        XCTAssertEqual(workspace.turnID, "turn_1")
        XCTAssertEqual(workspace.phase, .inTurn)

        var readOnly = CodexAppServerDriver(connection: connection(model: nil), prompt: "Hola", resumeSessionID: nil)
        _ = readOnly.start()
        _ = readOnly.consume(responseLine(id: .number(0), result: .object([:])))
        let readOnlyStep = readOnly.consume(
            responseLine(id: .number(1), result: .object(["thread": .object(["id": .string("thr_1")])]))
        )
        let readOnlyParams = try XCTUnwrap(parsed(readOnlyStep.writes[0])["params"]?.objectValue)
        XCTAssertEqual(readOnlyParams["sandboxPolicy"], .object(["type": .string("readOnly")]))
        XCTAssertNil(readOnlyParams["model"])
        XCTAssertEqual(readOnlyParams["approvalPolicy"]?.stringValue, "never")

        var turnError = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = turnError.start()
        _ = turnError.consume(responseLine(id: .number(0), result: .object([:])))
        _ = turnError.consume(
            responseLine(id: .number(1), result: .object(["thread": .object(["id": .string("thr_1")])]))
        )
        let errorStep = turnError.consume(
            CodexAppServerCodec.encodeError(id: .number(2), code: -32000, message: "boom")
        )
        XCTAssertEqual(errorStep.events, [.failed("turn/start: boom")])
        XCTAssertEqual(errorStep.terminal, .failed("turn/start: boom"))
        XCTAssertEqual(turnError.phase, .finished)
        XCTAssertTrue(turnError.sawTurnStarted)

        var turnMissing = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = turnMissing.start()
        _ = turnMissing.consume(responseLine(id: .number(0), result: .object([:])))
        _ = turnMissing.consume(
            responseLine(id: .number(1), result: .object(["thread": .object(["id": .string("thr_1")])]))
        )
        let missingStep = turnMissing.consume(
            responseLine(id: .number(2), result: .object(["turn": .object([:])]))
        )
        XCTAssertEqual(missingStep.events, [.failed("turn/start: missing turn id")])
        XCTAssertEqual(missingStep.terminal, .failed("turn/start: missing turn id"))
        XCTAssertTrue(turnMissing.sawTurnStarted)
    }

    // MARK: - 6. Interrupt, turn completion and omitted usage

    func testTurnInterruptAndTurnCompletedStatusesAndUsageOmission() throws {
        var early = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = early.start()
        _ = early.consume(responseLine(id: .number(0), result: .object([:])))
        _ = early.consume(
            responseLine(id: .number(1), result: .object(["thread": .object(["id": .string("thr_1")])]))
        )
        XCTAssertNil(early.interrupt())

        var active = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        driveToInTurn(&active)
        let interrupt = try XCTUnwrap(active.interrupt())
        XCTAssertEqual(try parsed(interrupt), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(3),
            "method": .string("turn/interrupt"),
            "params": .object([
                "threadId": .string("thr_1"),
                "turnId": .string("turn_1")
            ])
        ]))
        XCTAssertEqual(active.phase, .finished)
        XCTAssertNil(active.interrupt())

        var completed = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        driveToInTurn(&completed)
        let completedStep = completed.consume(
            notificationLine("turn/completed", .object([
                "turn": .object([
                    "id": .string("turn_1"),
                    "status": .string("completed"),
                    "items": .array([]),
                    "error": .null
                ])
            ]))
        )
        XCTAssertEqual(completedStep.events, [.result(text: nil, sessionID: "thr_1", isError: false)])
        XCTAssertEqual(completedStep.terminal, .completed)
        XCTAssertEqual(completed.phase, .finished)
        let duplicate = completed.consume(
            notificationLine("turn/completed", .object([
                "turn": .object(["id": .string("turn_1"), "status": .string("completed")])
            ]))
        )
        XCTAssertTrue(duplicate.events.isEmpty)
        XCTAssertNil(duplicate.terminal)

        for status in ["failed", "interrupted", "unknown", ""] {
            var driver = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
            driveToInTurn(&driver)
            let step = driver.consume(
                notificationLine("turn/completed", .object([
                    "turn": .object([
                        "id": .string("turn_1"),
                        "status": .string(status),
                        "error": .object(["message": .string("boom")])
                    ])
                ]))
            )
            let expected: String
            switch status {
            case "failed": expected = "boom"
            case "interrupted": expected = "interrupted"
            default: expected = "turn/completed"
            }
            XCTAssertEqual(step.events, [.failed(expected)])
            XCTAssertEqual(step.terminal, .failed(expected))
            XCTAssertEqual(driver.phase, .finished)
        }

        var missingError = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        driveToInTurn(&missingError)
        let missingErrorStep = missingError.consume(
            notificationLine("turn/completed", .object([
                "turn": .object(["id": .string("turn_1"), "status": .string("failed")])
            ]))
        )
        XCTAssertEqual(missingErrorStep.terminal, .failed("turn.failed"))

        var turnFailed = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        driveToInTurn(&turnFailed)
        let turnFailedStep = turnFailed.consume(
            notificationLine("turn/failed", .object([
                "turn": .object(["error": .object(["message": .string("tf")])])
            ]))
        )
        XCTAssertEqual(turnFailedStep.events, [.failed("tf")])
        XCTAssertEqual(turnFailedStep.terminal, .failed("tf"))

        var errorFallback = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        driveToInTurn(&errorFallback)
        let errorStep = errorFallback.consume(
            notificationLine("error", .object([
                "error": .object(["message": .string("err")])
            ]))
        )
        XCTAssertEqual(errorStep.events, [.failed("err")])
        XCTAssertEqual(errorStep.terminal, .failed("err"))

        var plainError = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        driveToInTurn(&plainError)
        let plainStep = plainError.consume(
            notificationLine("error", .object(["message": .string("plain")]))
        )
        XCTAssertEqual(plainStep.events, [.failed("plain")])
        XCTAssertEqual(plainStep.terminal, .failed("plain"))

        var usage = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        driveToInTurn(&usage)
        let usageStep = usage.consume(
            notificationLine("thread/tokenUsage/updated", .object([
                "threadId": .string("thr_1"),
                "tokenUsage": .object(["inputTokens": .number(10), "outputTokens": .number(2)])
            ]))
        )
        XCTAssertTrue(usageStep.events.isEmpty)
        XCTAssertTrue(usageStep.writes.isEmpty)
        XCTAssertNil(usageStep.terminal)
        XCTAssertEqual(usage.phase, .inTurn)
    }

    // MARK: - Sprint 11 completion signals

    private func driveCompletionToInTurn() -> (driver: CodexAppServerDriver, events: [CompletionSourceEvent]) {
        var driver = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = driver.start()
        _ = driver.consume(responseLine(id: .number(0), result: .object([:])))
        _ = driver.consume(responseLine(
            id: .number(1),
            result: .object(["thread": .object(["id": .string("thr_1")])])
        ))
        _ = driver.consume(responseLine(
            id: .number(2),
            result: .object([
                "turn": .object([
                    "id": .string("turn_1"),
                    "status": .string("inProgress"),
                    "items": .array([])
                ])
            ])
        ))
        return (driver, driver.drainCompletionEvents())
    }

    private func completionKey() -> String {
        CompletionTurnKey.codex(
            conversationID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            threadID: "thr_1",
            turnID: "turn_1"
        )
    }

    func testCompletionSignalsTurnCompletedQuestionApprovalAndIntermediates() throws {
        let started = driveCompletionToInTurn()
        var driver = started.driver
        XCTAssertEqual(started.events, [.mainRunStarted])
        let key = completionKey()
        var gate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            kind: .codex
        ))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        var decisions: [CompletionNotificationDecision] = []
        func apply(_ events: [CompletionSourceEvent]) {
            for event in events {
                decisions.append(gate.apply(event.signal(turnKey: key)))
            }
        }

        _ = driver.consume(notificationLine("turn/started", .object([:])))
        apply(driver.drainCompletionEvents())
        XCTAssertEqual(decisions.last?.suppression, .intermediate)
        XCTAssertFalse(decisions.contains { $0.shouldNotify })

        _ = driver.consume(notificationLine(
            "item/started",
            .object(["item": .object(["id": .string("i1"), "type": .string("commandExecution")])])
        ))
        apply(driver.drainCompletionEvents())
        XCTAssertTrue(decisions.contains { $0.suppression == .intermediate })
        _ = driver.consume(notificationLine(
            "item/agentMessage/delta",
            .object(["delta": .string("Hola")])
        ))
        apply(driver.drainCompletionEvents())
        XCTAssertFalse(decisions.contains { $0.shouldNotify })

        _ = driver.consume(CodexAppServerCodec.encodeRequest(
            id: .string("req_9"),
            method: "item/tool/requestUserInput",
            params: .object([
                "threadId": .string("thr_1"),
                "turnId": .string("turn_1"),
                "itemId": .string("i2"),
                "questions": .array([
                    .object([
                        "id": .string("q1"),
                        "header": .string("Rama"),
                        "question": .string("¿Rama?"),
                        "options": .array([
                            .object(["label": .string("main")])
                        ]),
                        "isOther": .bool(false),
                        "isSecret": .bool(false)
                    ])
                ])
            ])
        ))
        let questionEvents = driver.drainCompletionEvents()
        XCTAssertEqual(questionEvents, [.questionAsked(batchID: "codex:req_9")])
        apply(questionEvents)
        let blocked = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertEqual(blocked.suppression, .pendingQuestion)
        _ = gate.apply(.questionSettled(turnKey: key, batchID: "codex:req_9"))
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)

        _ = driver.consume(notificationLine(
            "serverRequest/resolved",
            .object(["threadId": .string("thr_1"), "requestId": .string("req_9")])
        ))
        let resolvedEvents = driver.drainCompletionEvents()
        XCTAssertEqual(resolvedEvents, [.questionSettled(batchID: "codex:req_9")])
        apply(resolvedEvents)

        _ = driver.consume(CodexAppServerCodec.encodeRequest(
            id: .string("req_10"),
            method: "item/commandExecution/requestApproval",
            params: .object(["itemId": .string("i1")])
        ))
        let approvalEvents = driver.drainCompletionEvents()
        XCTAssertEqual(approvalEvents, [
            .permissionRequested(id: "req_10"),
            .permissionResolved(id: "req_10")
        ])
        apply(approvalEvents)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)

        let completed = driver.consume(notificationLine(
            "turn/completed",
            .object([
                "turn": .object([
                    "id": .string("turn_1"),
                    "status": .string("completed"),
                    "items": .array([])
                ])
            ])
        ))
        XCTAssertEqual(completed.terminal, .completed)
        let finalEvents = driver.drainCompletionEvents()
        XCTAssertEqual(finalEvents, [
            .parentWoke,
            .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
        ])
        apply(finalEvents)
        XCTAssertEqual(decisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(decisions.last?.shouldNotify, true)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
    }

    func testCompletionSignalsFailedInterruptedCollabInterruptAndExecFallback() {
        // Single consume chunk: turn/start response + turn/completed completed.
        let turnResponse = responseLine(
            id: .number(2),
            result: .object([
                "turn": .object([
                    "id": .string("turn_1"),
                    "status": .string("inProgress"),
                    "items": .array([])
                ])
            ])
        )
        let turnCompleted = notificationLine(
            "turn/completed",
            .object([
                "turn": .object([
                    "id": .string("turn_1"),
                    "status": .string("completed"),
                    "items": .array([])
                ])
            ])
        )
        var chunkDriver = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = chunkDriver.start()
        _ = chunkDriver.consume(responseLine(id: .number(0), result: .object([:])))
        _ = chunkDriver.consume(responseLine(
            id: .number(1),
            result: .object(["thread": .object(["id": .string("thr_1")])])
        ))
        _ = chunkDriver.drainCompletionEvents()
        let chunkStep = chunkDriver.consume(turnResponse + turnCompleted)
        XCTAssertEqual(chunkStep.terminal, .completed)
        XCTAssertEqual(chunkDriver.phase, .finished)
        XCTAssertEqual(chunkDriver.threadID, "thr_1")
        XCTAssertEqual(chunkDriver.turnID, "turn_1")
        let chunkEvents = chunkDriver.drainCompletionEvents()
        XCTAssertEqual(chunkEvents, [
            .mainRunStarted,
            .parentWoke,
            .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
        ])
        let key = completionKey()
        var chunkGate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            kind: .codex
        ))
        _ = chunkGate.apply(.mainRunStarted(turnKey: key))
        for event in chunkEvents {
            _ = chunkGate.apply(event.signal(turnKey: key))
        }
        XCTAssertEqual(chunkGate.notifiedTurnKeys, [key])

        // Collab/subagent item + turn completed: parentWoke clears awaiting wake.
        let collabStarted = driveCompletionToInTurn()
        var collab = collabStarted.driver
        _ = collab.drainCompletionEvents()
        _ = collab.consume(notificationLine(
            "item/started",
            .object(["item": .object([
                "id": .string("c1"),
                "type": .string("collabToolCall")
            ])])
        ))
        let collabStartEvents = collab.drainCompletionEvents()
        XCTAssertEqual(collabStartEvents, [.subagentStarted(id: "c1")])
        _ = collab.consume(notificationLine(
            "item/completed",
            .object(["item": .object([
                "id": .string("c1"),
                "type": .string("collabToolCall")
            ])])
        ))
        let collabEndEvents = collab.drainCompletionEvents()
        XCTAssertEqual(collabEndEvents, [.subagentFinished(id: "c1")])
        _ = collab.consume(turnCompleted)
        let collabFinal = collab.drainCompletionEvents()
        XCTAssertEqual(collabFinal, [
            .parentWoke,
            .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
        ])
        var collabGate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            kind: .codex
        ))
        _ = collabGate.apply(.mainRunStarted(turnKey: key))
        for event in collabStartEvents + collabEndEvents + collabFinal {
            _ = collabGate.apply(event.signal(turnKey: key))
        }
        XCTAssertEqual(collabGate.notifiedTurnKeys, [key])
        XCTAssertEqual(collabGate.activeSubagents, [])
        XCTAssertFalse(collabGate.awaitingWake)

        // Failed and interrupted turns never notify; interrupt emits mainCancelled.
        for status in ["failed", "interrupted"] {
            let failedStart = driveCompletionToInTurn()
            var failed = failedStart.driver
            _ = failed.drainCompletionEvents()
            let step = failed.consume(notificationLine(
                "turn/completed",
                .object([
                    "turn": .object([
                        "id": .string("turn_1"),
                        "status": .string(status),
                        "items": .array([]),
                        "error": .object(["message": .string("bad")])
                    ])
                ])
            ))
            let expectedFailure = status == "interrupted" ? "interrupted" : "bad"
            XCTAssertEqual(step.terminal, .failed(expectedFailure))
            let failedEvents = failed.drainCompletionEvents()
            XCTAssertEqual(failedEvents, [.mainFailed])
            var failedGate = CompletionNotificationGate(source: .openCode(sessionID: "ses_codex"))
            _ = failedGate.apply(.mainRunStarted(turnKey: key))
            for event in failedEvents {
                _ = failedGate.apply(event.signal(turnKey: key))
            }
            XCTAssertTrue(failedGate.notifiedTurnKeys.isEmpty)
            XCTAssertTrue(failedGate.hasPendingWork == false)
        }

        let interruptStart = driveCompletionToInTurn()
        var interrupted = interruptStart.driver
        _ = interrupted.drainCompletionEvents()
        XCTAssertNotNil(interrupted.interrupt())
        XCTAssertEqual(interrupted.drainCompletionEvents(), [.mainCancelled])
        var interruptGate = CompletionNotificationGate(source: .openCode(sessionID: "ses_codex"))
        _ = interruptGate.apply(.mainRunStarted(turnKey: key))
        _ = interruptGate.apply(.mainCancelled(turnKey: key))
        XCTAssertTrue(interruptGate.notifiedTurnKeys.isEmpty)

        // Exec fallback decoder: collab + turn.completed + agent message + exit 0 notifies once.
        var decoder = CodexStreamDecoder()
        let lines = [
            #"{"type":"thread.started","thread_id":"thr_exec"}"#,
            #"{"type":"turn.started"}"#,
            #"{"type":"item.started","item":{"id":"c1","type":"collab_tool_call"}}"#,
            #"{"type":"item.completed","item":{"id":"c1","type":"collab_tool_call"}}"#,
            #"{"type":"item.completed","item":{"id":"i2","type":"agent_message","text":"Listo."}}"#,
            #"{"type":"turn.completed","usage":{"input_tokens":10,"output_tokens":2}}"#
        ].joined(separator: "\n") + "\n"
        _ = decoder.consume(Data(lines.utf8))
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        let execEvents = decoder.drainCompletionEvents()
        XCTAssertTrue(execEvents.contains(.mainRunStarted))
        XCTAssertTrue(execEvents.contains(.subagentStarted(id: "c1")))
        XCTAssertTrue(execEvents.contains(.subagentFinished(id: "c1")))
        XCTAssertEqual(execEvents.suffix(2), [
            .parentWoke,
            .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
        ])
        let execKey = CompletionTurnKey.codexExec(
            conversationID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            nonce: nonce
        )
        var execGate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            kind: .codex
        ))
        _ = execGate.apply(.mainRunStarted(turnKey: execKey))
        for event in execEvents {
            _ = execGate.apply(event.signal(turnKey: execKey))
        }
        XCTAssertEqual(execGate.notifiedTurnKeys, [execKey])
        XCTAssertFalse(execGate.awaitingWake)

        for (line, exitCode) in [
            (#"{"type":"turn.failed","error":{"message":"bad"}}"#, 0),
            (#"{"type":"error","message":"bad"}"#, 0),
            (#"{"type":"turn.completed","usage":{"input_tokens":1}}"#, 1)
        ] {
            var failedDecoder = CodexStreamDecoder()
            _ = failedDecoder.consume(Data((#"{"type":"thread.started","thread_id":"thr_exec"}"# + "\n" + line + "\n").utf8))
            _ = failedDecoder.finish(exitCode: exitCode)
            let events = failedDecoder.drainCompletionEvents()
            XCTAssertEqual(events.last, .mainFailed)
            XCTAssertFalse(events.contains(.mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)))
        }
    }

}
