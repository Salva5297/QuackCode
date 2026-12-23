import Foundation
import XCTest
@testable import QuackCodeCore

final class ACPClientTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func makeConnection(
        directory: String = "/Users/ana/proyecto",
        command: String = "/usr/local/bin/agy",
        posture: HarnessPosture = .readOnly
    ) -> HarnessConnection {
        HarnessConnection(
            name: "Antigravity",
            kind: .antigravity,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: directory,
            command: command,
            model: nil,
            posture: posture
        )
    }

    private func parsed(_ data: Data) throws -> JSONValue {
        XCTAssertTrue(data.last == 0x0A, "Encoded line must end with newline")
        XCTAssertNotEqual(data.dropLast().last, 0x0A, "Encoded line must have exactly one newline")
        return try XCTUnwrap(JSONValue.parse(data))
    }

    private func resultLine(id: JSONValue, result: JSONValue) -> Data {
        ACPCodec.encodeResult(id: id, result: result)
    }

    private func errorLine(
        id: JSONValue,
        code: Int,
        message: String,
        data: JSONValue? = nil
    ) throws -> Data {
        var error: [String: JSONValue] = [
            "code": .number(Double(code)),
            "message": .string(message)
        ]
        if let data {
            error["data"] = data
        }
        let value: JSONValue = .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object(error)
        ])
        return try JSONEncoder().encode(value) + Data([0x0A])
    }

    private func notificationLine(method: String, params: JSONValue) -> Data {
        ACPCodec.encodeNotification(method: method, params: params)
    }

    private func initResult(loadSession: Bool = false) -> JSONValue {
        .object([
            "protocolVersion": .number(1),
            "agentCapabilities": .object(["loadSession": .bool(loadSession)]),
            "agentInfo": .object(["name": .string("antigravity"), "version": .string("1.5.18")]),
            "authMethods": .array([])
        ])
    }

    // MARK: - 1. JSON-RPC codec

    func testJSONRPCEncodeDecodeRequestsNotificationsResponsesErrors() throws {
        let request = ACPCodec.encodeRequest(
            id: .number(7),
            method: "session/prompt",
            params: .object(["sessionId": .string("sess_1")])
        )
        XCTAssertEqual(try parsed(request), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(7),
            "method": .string("session/prompt"),
            "params": .object(["sessionId": .string("sess_1")])
        ]))
        let nilParams = ACPCodec.encodeRequest(id: .string("req_9"), method: "ping", params: nil)
        XCTAssertEqual(try parsed(nilParams), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("req_9"),
            "method": .string("ping")
        ]))

        let notification = ACPCodec.encodeNotification(
            method: "session/cancel",
            params: .object(["sessionId": .string("sess_1")])
        )
        XCTAssertEqual(try parsed(notification), .object([
            "jsonrpc": .string("2.0"),
            "method": .string("session/cancel"),
            "params": .object(["sessionId": .string("sess_1")])
        ]))

        let result = ACPCodec.encodeResult(id: .number(43), result: .null)
        XCTAssertEqual(try parsed(result), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(43),
            "result": .null
        ]))

        let error = ACPCodec.encodeError(id: .number(7), code: -32601, message: "Method not found")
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
            ACPCodec.decode(try parsed(request)),
            .request(id: .number(7), method: "session/prompt", params: .object(["sessionId": .string("sess_1")]))
        )
        XCTAssertEqual(
            ACPCodec.decode(try parsed(notification)),
            .notification(method: "session/cancel", params: .object(["sessionId": .string("sess_1")]))
        )
        XCTAssertEqual(
            ACPCodec.decode(try parsed(result)),
            .response(id: .number(43), result: .null)
        )
        XCTAssertEqual(
            ACPCodec.decode(errorValue),
            .error(id: .number(7), code: -32601, message: "Method not found", data: nil)
        )

        let withData = try parsed(try errorLine(id: .number(1), code: -32000, message: "boom", data: .string("auth_required")))
        XCTAssertEqual(
            ACPCodec.decode(withData),
            .error(id: .number(1), code: -32000, message: "boom", data: .string("auth_required"))
        )
        let withNullData = try parsed(try errorLine(id: .number(1), code: -32000, message: "boom", data: .null))
        XCTAssertEqual(
            ACPCodec.decode(withNullData),
            .error(id: .number(1), code: -32000, message: "boom", data: .null)
        )

        XCTAssertEqual(
            ACPCodec.decode(.object(["jsonrpc": .string("2.0"), "method": .string("x")])),
            .notification(method: "x", params: nil)
        )
        XCTAssertEqual(
            ACPCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": .null,
                "method": .string("x"),
                "params": .null
            ])),
            .notification(method: "x", params: .null)
        )
        XCTAssertEqual(
            ACPCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": .number(1),
                "method": .string("x"),
                "extra": .bool(true)
            ])),
            .request(id: .number(1), method: "x", params: nil)
        )
        XCTAssertEqual(
            ACPCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": .number(1),
                "result": .string("ok"),
                "extra": .object([:])
            ])),
            .response(id: .number(1), result: .string("ok"))
        )

        for invalidID in [JSONValue.number(1.5), .bool(true), .object([:]), .array([])] {
            XCTAssertNil(ACPCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": invalidID,
                "method": .string("x")
            ])))
            XCTAssertNil(ACPCodec.decode(.object([
                "jsonrpc": .string("2.0"),
                "id": invalidID,
                "result": .null
            ])))
        }
        XCTAssertNil(ACPCodec.decode(.null))
        XCTAssertNil(ACPCodec.decode(.array([])))
        XCTAssertNil(ACPCodec.decode(.object(["jsonrpc": .string("2.0")])))
        XCTAssertNil(ACPCodec.decode(.object([
            "jsonrpc": .string("2.0"),
            "id": .number(1),
            "error": .object(["code": .string("bad"), "message": .string("x")])
        ])))
    }

    // MARK: - 2. Incremental framer

    func testIncrementalLineFramerSplitsCRLFUTF8AndMalformedLines() throws {
        var fresh = ACPLineFramer()
        XCTAssertEqual(fresh.malformedLineCount, 0)
        XCTAssertTrue(fresh.consume(Data()).isEmpty)
        XCTAssertTrue(fresh.finish().isEmpty)

        let first = ACPCodec.encodeRequest(
            id: .number(0),
            method: "initialize",
            params: .object(["name": .string("QuackCode")])
        )
        let second = ACPCodec.encodeNotification(
            method: "ping",
            params: .object(["text": .string("Hola ñ 😀")])
        )
        let combined = first + second
        let expected: [ACPMessage] = [
            .request(id: .number(0), method: "initialize", params: .object(["name": .string("QuackCode")])),
            .notification(method: "ping", params: .object(["text": .string("Hola ñ 😀")]))
        ]

        var byteByByte = ACPLineFramer()
        var byteMessages: [ACPMessage] = []
        for byte in combined {
            byteMessages.append(contentsOf: byteByByte.consume(Data([byte])))
        }
        byteMessages.append(contentsOf: byteByByte.finish())
        XCTAssertEqual(byteMessages, expected)
        XCTAssertEqual(byteByByte.malformedLineCount, 0)

        var sevenBytes = ACPLineFramer()
        var sevenMessages: [ACPMessage] = []
        var offset = 0
        while offset < combined.count {
            let end = min(offset + 7, combined.count)
            sevenMessages.append(contentsOf: sevenBytes.consume(combined.subdata(in: offset..<end)))
            offset = end
        }
        sevenMessages.append(contentsOf: sevenBytes.finish())
        XCTAssertEqual(sevenMessages, expected)
        XCTAssertEqual(sevenBytes.malformedLineCount, 0)

        let crlf = Data(String(decoding: combined, as: UTF8.self).replacingOccurrences(of: "\n", with: "\r\n").utf8)
        var crlfFramer = ACPLineFramer()
        let crlfMessages = crlfFramer.consume(crlf) + crlfFramer.finish()
        XCTAssertEqual(crlfMessages, expected)
        XCTAssertEqual(crlfFramer.malformedLineCount, 0)

        let trailing = ACPCodec.encodeNotification(method: "ping", params: .object(["text": .string("final")]))
        var trailingFramer = ACPLineFramer()
        let trailingMessages = trailingFramer.consume(trailing.dropLast())
        XCTAssertTrue(trailingMessages.isEmpty)
        XCTAssertEqual(trailingFramer.malformedLineCount, 0)
        XCTAssertEqual(
            trailingFramer.finish(),
            [.notification(method: "ping", params: .object(["text": .string("final")]))]
        )
        XCTAssertTrue(trailingFramer.finish().isEmpty)

        let malformed = Data("""
        not json

        {"jsonrpc":"2.0","id":1.5,"method":"bad"}

        """.utf8)
        var malformedFramer = ACPLineFramer()
        XCTAssertTrue(malformedFramer.consume(malformed).isEmpty)
        XCTAssertEqual(malformedFramer.malformedLineCount, 2)
        XCTAssertTrue(malformedFramer.finish().isEmpty)
    }

    // MARK: - 3. Handshake, session and cancel

    func testInitializeSessionNewSetModePromptAndCancelExactMessages() throws {
        let connection = makeConnection()
        let script = AntigravityHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
        XCTAssertEqual(
            script,
            "# qc:antigravity-acp\ncd '/Users/ana/proyecto' && '/usr/local/bin/agy' acp; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        )
        XCTAssertFalse(script.contains("-p"))
        XCTAssertEqual(script.components(separatedBy: "\n").count, 2)

        let prompt = "hola \"mundo\""
        var driver = ACPClientDriver(connection: connection, prompt: prompt, resumeSessionID: nil)
        XCTAssertEqual(driver.phase, .idle)
        let initialize = driver.start()
        XCTAssertEqual(initialize.count, 1)
        XCTAssertTrue(driver.start().isEmpty)
        XCTAssertEqual(driver.phase, .awaitingInitialize)
        XCTAssertEqual(try parsed(initialize[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(0),
            "method": .string("initialize"),
            "params": .object([
                "protocolVersion": .number(1),
                "clientCapabilities": .object([
                    "elicitation": .object(["form": .object([:])])
                ]),
                "clientInfo": .object([
                    "name": .string("QuackCode"),
                    "title": .string("QuackCode"),
                    "version": .string("1")
                ])
            ])
        ]))

        let initStep = driver.consume(resultLine(id: .number(0), result: initResult(loadSession: false)))
        XCTAssertTrue(initStep.events.isEmpty)
        XCTAssertNil(initStep.terminal)
        XCTAssertEqual(initStep.writes.count, 1)
        XCTAssertEqual(try parsed(initStep.writes[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(1),
            "method": .string("session/new"),
            "params": .object([
                "cwd": .string("/Users/ana/proyecto"),
                "mcpServers": .array([])
            ])
        ]))
        XCTAssertEqual(driver.phase, .awaitingSession)

        let sessionStep = driver.consume(
            resultLine(id: .number(1), result: .object(["sessionId": .string("sess_1")]))
        )
        XCTAssertEqual(sessionStep.events, [.sessionStarted(sessionID: "sess_1", model: nil)])
        XCTAssertNil(sessionStep.terminal)
        XCTAssertEqual(sessionStep.writes.count, 1)
        XCTAssertEqual(try parsed(sessionStep.writes[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(2),
            "method": .string("session/set_mode"),
            "params": .object([
                "sessionId": .string("sess_1"),
                "modeId": .string("plan")
            ])
        ]))
        XCTAssertEqual(driver.sessionID, "sess_1")
        XCTAssertEqual(driver.phase, .awaitingMode)

        let modeStep = driver.consume(resultLine(id: .number(2), result: .object([:])))
        XCTAssertTrue(modeStep.events.isEmpty)
        XCTAssertEqual(modeStep.writes.count, 1)
        XCTAssertEqual(try parsed(modeStep.writes[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(3),
            "method": .string("session/prompt"),
            "params": .object([
                "sessionId": .string("sess_1"),
                "prompt": .array([
                    .object(["type": .string("text"), "text": .string(prompt)])
                ])
            ])
        ]))
        XCTAssertTrue(driver.sawPromptSent)
        XCTAssertEqual(driver.phase, .inPrompt)

        let cancel = driver.cancel()
        XCTAssertNotNil(cancel)
        if let cancel {
            XCTAssertEqual(try parsed(cancel), .object([
                "jsonrpc": .string("2.0"),
                "method": .string("session/cancel"),
                "params": .object(["sessionId": .string("sess_1")])
            ]))
        }
        XCTAssertEqual(driver.phase, .finished)
        XCTAssertNil(driver.cancel())

        let workspace = makeConnection(posture: .workspaceWrite)
        var workspaceDriver = ACPClientDriver(connection: workspace, prompt: "hola", resumeSessionID: nil)
        _ = workspaceDriver.start()
        let workspaceInit = workspaceDriver.consume(resultLine(id: .number(0), result: initResult()))
        _ = workspaceInit
        let workspaceSession = workspaceDriver.consume(
            resultLine(id: .number(1), result: .object(["sessionId": .string("sess_2")]))
        )
        XCTAssertEqual(workspaceSession.writes.count, 1)
        XCTAssertEqual(try parsed(workspaceSession.writes[0])["params"]?["modeId"], .string("accept-edits"))

        var earlyCancel = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        _ = earlyCancel.start()
        XCTAssertNil(earlyCancel.cancel())
        XCTAssertEqual(earlyCancel.phase, .finished)
    }

    // MARK: - 4. Capability JSON and tolerance

    func testCapabilityJSONOnlyElicitationFormAndResponseTolerance() throws {
        let connection = makeConnection()
        var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        let initialize = try XCTUnwrap(driver.start().first)
        let initializeValue = try parsed(initialize)
        let params = try XCTUnwrap(initializeValue["params"]?.objectValue)
        let capabilities = try XCTUnwrap(params["clientCapabilities"]?.objectValue)
        XCTAssertEqual(Set(capabilities.keys), ["elicitation"])
        let elicitation = try XCTUnwrap(capabilities["elicitation"]?.objectValue)
        XCTAssertEqual(Set(elicitation.keys), ["form"])
        XCTAssertEqual(elicitation["form"], .object([:]))
        let initializeText = String(decoding: initialize, as: UTF8.self)
        for forbidden in ["\"fs\"", "\"terminal\"", "\"auth\"", "\"url\""] {
            XCTAssertFalse(initializeText.contains(forbidden), "initialize capability must not contain \(forbidden)")
        }

        let tolerant = JSONValue.object([
            "protocolVersion": .number(1),
            "agentCapabilities": .object(["loadSession": .bool(false), "extra": .bool(true)]),
            "extra": .string("ignored")
        ])
        let step = driver.consume(resultLine(id: .number(0), result: tolerant))
        XCTAssertTrue(step.events.isEmpty)
        XCTAssertNil(step.terminal)
        XCTAssertEqual(step.writes.count, 1)
        XCTAssertEqual(try parsed(step.writes[0])["method"], .string("session/new"))

        var authDriver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        _ = authDriver.start()
        let authInit = JSONValue.object([
            "protocolVersion": .number(1),
            "agentCapabilities": .object(["loadSession": .bool(false)]),
            "authMethods": .array([.object(["id": .string("login")])])
        ])
        let authStep = authDriver.consume(resultLine(id: .number(0), result: authInit))
        XCTAssertNil(authStep.terminal)
        XCTAssertEqual(authStep.writes.count, 1)
        let authSession = authDriver.consume(
            resultLine(id: .number(1), result: .object(["sessionId": .string("sess_auth")]))
        )
        XCTAssertTrue(authSession.events.contains(.sessionStarted(sessionID: "sess_auth", model: nil)))
        XCTAssertNil(authSession.terminal)
    }

    // MARK: - 5. Protocol mismatch and auth required

    func testProtocolVersionMismatchAndAuthRequiredFailures() throws {
        try withLanguage(.spanish) {
            let connection = makeConnection()
            let mismatchMessage = L(ACPClientCopy.protocolMismatchES, ACPClientCopy.protocolMismatchEN)
            let protocolValues: [JSONValue?] = [
                nil,
                .number(2),
                .string("1"),
                .number(1.5),
                .bool(true)
            ]
            for protocolValue in protocolValues {
                var result: [String: JSONValue] = ["agentCapabilities": .object(["loadSession": .bool(false)])]
                if let protocolValue {
                    result["protocolVersion"] = protocolValue
                }
                var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
                _ = driver.start()
                let step = driver.consume(resultLine(id: .number(0), result: .object(result)))
                XCTAssertEqual(step.events, [.notice(mismatchMessage), .failed(mismatchMessage)])
                XCTAssertEqual(step.terminal, .failed(.protocolMismatch(mismatchMessage)))
                XCTAssertEqual(driver.phase, .finished)
                XCTAssertTrue(step.writes.isEmpty)
            }

            let authMessage = L(ACPClientCopy.authRequiredES, ACPClientCopy.authRequiredEN)
            var authCases: [Data] = []
            authCases.append(try errorLine(id: .number(1), code: -32000, message: "auth_required"))
            authCases.append(try errorLine(id: .number(1), code: -32000, message: "failed", data: .string("auth_required")))
            authCases.append(try errorLine(id: .number(1), code: -32000, message: "failed", data: .object(["detail": .string("auth_required")])))
            authCases.append(try errorLine(id: .number(1), code: -32000, message: "failed", data: .array([.string("auth_required")])))
            authCases.append(resultLine(id: .number(1), result: .object(["auth_required": .bool(true)])))
            authCases.append(resultLine(id: .number(1), result: .object(["auth_required": .string("auth_required")])))
            for line in authCases {
                var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
                _ = driver.start()
                _ = driver.consume(resultLine(id: .number(0), result: initResult()))
                let step = driver.consume(line)
                XCTAssertEqual(step.events, [.notice(authMessage), .failed(authMessage)])
                XCTAssertEqual(step.terminal, .failed(.authRequired(authMessage)))
                XCTAssertEqual(driver.phase, .finished)
                XCTAssertNil(driver.sessionID)
                XCTAssertTrue(step.writes.isEmpty)
                XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
                    sawPromptSent: driver.sawPromptSent,
                    cancelled: false,
                    askedQuestion: false,
                    alreadyFellBack: false,
                    failure: .authRequired(authMessage)
                ))
            }
        }
    }

    // MARK: - 6. Session load fallback and set_mode tolerance

    func testSessionLoadFallbackAndSetModeErrorTolerance() throws {
        try withLanguage(.spanish) {
            let connection = makeConnection()
            let restoredNotice = L(ACPClientCopy.sessionNotRestoredES, ACPClientCopy.sessionNotRestoredEN)

            var noLoad = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: "saved_1")
            _ = noLoad.start()
            let noLoadStep = noLoad.consume(resultLine(id: .number(0), result: initResult(loadSession: false)))
            XCTAssertEqual(noLoadStep.events, [.notice(restoredNotice)])
            XCTAssertEqual(noLoadStep.writes.count, 1)
            XCTAssertEqual(try parsed(noLoadStep.writes[0])["method"], .string("session/new"))
            XCTAssertEqual(try parsed(noLoadStep.writes[0])["id"], .number(1))
            XCTAssertEqual(noLoad.phase, .awaitingSession)

            var load = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: "saved_1")
            _ = load.start()
            let loadStep = load.consume(resultLine(id: .number(0), result: initResult(loadSession: true)))
            XCTAssertTrue(loadStep.events.isEmpty)
            XCTAssertEqual(loadStep.writes.count, 1)
            XCTAssertEqual(try parsed(loadStep.writes[0]), .object([
                "jsonrpc": .string("2.0"),
                "id": .number(1),
                "method": .string("session/load"),
                "params": .object([
                    "sessionId": .string("saved_1"),
                    "cwd": .string("/Users/ana/proyecto"),
                    "mcpServers": .array([])
                ])
            ]))
            XCTAssertEqual(load.phase, .awaitingSession)

            let replay = notificationLine(
                method: "session/update",
                params: .object([
                    "sessionId": .string("saved_1"),
                    "update": .object([
                        "sessionUpdate": .string("agent_message_chunk"),
                        "content": .object(["type": .string("text"), "text": .string("replay")])
                    ])
                ])
            )
            let replayStep = load.consume(replay)
            XCTAssertTrue(replayStep.events.isEmpty)
            XCTAssertTrue(replayStep.writes.isEmpty)
            XCTAssertNil(replayStep.terminal)
            XCTAssertEqual(load.phase, .awaitingSession)

            let loadSuccess = load.consume(resultLine(id: .number(1), result: .object([:])))
            XCTAssertEqual(loadSuccess.events, [.sessionStarted(sessionID: "saved_1", model: nil)])
            XCTAssertEqual(loadSuccess.writes.count, 1)
            XCTAssertEqual(try parsed(loadSuccess.writes[0])["id"], .number(2))
            XCTAssertEqual(try parsed(loadSuccess.writes[0])["method"], .string("session/set_mode"))
            XCTAssertEqual(try parsed(loadSuccess.writes[0])["params"]?["sessionId"], .string("saved_1"))

            var loadFailed = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: "saved_1")
            _ = loadFailed.start()
            _ = loadFailed.consume(resultLine(id: .number(0), result: initResult(loadSession: true)))
            let failedStep = loadFailed.consume(try errorLine(id: .number(1), code: -32600, message: "load failed"))
            XCTAssertEqual(failedStep.events, [.notice(restoredNotice)])
            XCTAssertEqual(failedStep.writes.count, 1)
            XCTAssertEqual(try parsed(failedStep.writes[0])["id"], .number(2))
            XCTAssertEqual(try parsed(failedStep.writes[0])["method"], .string("session/new"))
            XCTAssertEqual(loadFailed.phase, .awaitingSession)

            let newStep = loadFailed.consume(
                resultLine(id: .number(2), result: .object(["sessionId": .string("sess_new")]))
            )
            XCTAssertEqual(newStep.events, [.sessionStarted(sessionID: "sess_new", model: nil)])
            XCTAssertEqual(try parsed(try XCTUnwrap(newStep.writes.first))["id"], .number(3))
            XCTAssertEqual(try parsed(try XCTUnwrap(newStep.writes.first))["method"], .string("session/set_mode"))
            let modeError = loadFailed.consume(try errorLine(id: .number(3), code: -32601, message: "unsupported mode"))
            XCTAssertEqual(modeError.events, [.notice(L(ACPClientCopy.modeUnsupportedES, ACPClientCopy.modeUnsupportedEN))])
            XCTAssertEqual(modeError.writes.count, 1)
            let promptLine = try parsed(modeError.writes[0])
            XCTAssertEqual(promptLine["id"], .number(4))
            XCTAssertEqual(promptLine["method"], .string("session/prompt"))
            XCTAssertEqual(promptLine["params"]?["sessionId"], .string("sess_new"))
            XCTAssertTrue(loadFailed.sawPromptSent)
            XCTAssertEqual(loadFailed.phase, .inPrompt)

            var tolerance = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
            _ = tolerance.start()
            _ = tolerance.consume(resultLine(id: .number(0), result: initResult()))
            _ = tolerance.consume(resultLine(id: .number(1), result: .object(["sessionId": .string("sess_t")])))
            let modeErrorStep = tolerance.consume(try errorLine(id: .number(2), code: -32601, message: "unsupported mode"))
            XCTAssertEqual(modeErrorStep.events, [.notice(L(ACPClientCopy.modeUnsupportedES, ACPClientCopy.modeUnsupportedEN))])
            XCTAssertEqual(try parsed(try XCTUnwrap(modeErrorStep.writes.first))["id"], .number(3))
            XCTAssertTrue(tolerance.sawPromptSent)
        }
    }

    // MARK: - 7. Startup errors, prompt errors, unknown ids

    func testStartupErrorsAndPromptJSONRPCError() throws {
        let connection = makeConnection()

        for (message, detail) in [("boom", "boom"), ("", "error")] {
            var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
            _ = driver.start()
            let step = driver.consume(try errorLine(id: .number(0), code: -32603, message: message))
            let failure = "initialize: \(detail)"
            XCTAssertEqual(step.events, [.failed(failure)])
            XCTAssertEqual(step.terminal, .failed(.startup(failure)))
            XCTAssertEqual(driver.phase, .finished)
            XCTAssertTrue(step.writes.isEmpty)
        }

        for (message, detail) in [("nope", "nope"), ("", "error")] {
            var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
            _ = driver.start()
            _ = driver.consume(resultLine(id: .number(0), result: initResult()))
            let step = driver.consume(try errorLine(id: .number(1), code: -32000, message: message))
            let failure = "session/new: \(detail)"
            XCTAssertEqual(step.events, [.failed(failure)])
            XCTAssertEqual(step.terminal, .failed(.startup(failure)))
            XCTAssertEqual(driver.phase, .finished)
            XCTAssertTrue(step.writes.isEmpty)
        }

        for result in [
            JSONValue.object([:]),
            .object(["sessionId": .string("")]),
            .object(["sessionId": .number(7)]),
            .object(["sessionId": .array([])])
        ] {
            var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
            _ = driver.start()
            _ = driver.consume(resultLine(id: .number(0), result: initResult()))
            let step = driver.consume(resultLine(id: .number(1), result: result))
            let failure = "session/new: missing session id"
            XCTAssertEqual(step.events, [.failed(failure)])
            XCTAssertEqual(step.terminal, .failed(.startup(failure)))
            XCTAssertEqual(driver.phase, .finished)
            XCTAssertTrue(step.writes.isEmpty)
        }

        for (message, detail) in [("prompt failed", "prompt failed"), ("", "prompt error")] {
            var driver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
            _ = driver.start()
            _ = driver.consume(resultLine(id: .number(0), result: initResult()))
            _ = driver.consume(resultLine(id: .number(1), result: .object(["sessionId": .string("sess_1")])))
            _ = driver.consume(resultLine(id: .number(2), result: .object([:])))
            let step = driver.consume(try errorLine(id: .number(3), code: -32000, message: message))
            XCTAssertEqual(step.events, [.failed(detail)])
            XCTAssertEqual(step.terminal, .failed(.prompt(detail)))
            XCTAssertEqual(driver.phase, .finished)
        }

        var ignoring = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        _ = ignoring.start()
        let wrongID = ignoring.consume(resultLine(id: .number(9), result: initResult()))
        XCTAssertTrue(wrongID.events.isEmpty)
        XCTAssertTrue(wrongID.writes.isEmpty)
        XCTAssertNil(wrongID.terminal)
        XCTAssertEqual(ignoring.phase, .awaitingInitialize)
        let expected = ignoring.consume(resultLine(id: .number(0), result: initResult()))
        XCTAssertEqual(expected.writes.count, 1)
        XCTAssertEqual(try parsed(expected.writes[0])["method"], .string("session/new"))
    }

    // MARK: - Sprint 11 completion signals

    private func driveToPrompt(_ driver: inout ACPClientDriver, sessionID: String = "sess_1") {
        _ = driver.start()
        _ = driver.consume(resultLine(id: .number(0), result: initResult()))
        _ = driver.consume(resultLine(id: .number(1), result: .object(["sessionId": .string(sessionID)])))
        _ = driver.consume(resultLine(id: .number(2), result: .object([:])))
    }

    private func acpElicitationRequest(id: JSONValue) -> Data {
        let value: JSONValue = .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "method": .string("elicitation/create"),
            "params": .object([
                "sessionId": .string("sess_1"),
                "mode": .string("form"),
                "message": .string("Elige"),
                "requestedSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "choice": .object([
                            "type": .string("string"),
                            "title": .string("Elección"),
                            "description": .string("¿Cuál?"),
                            "enum": .array([.string("a"), .string("b")])
                        ])
                    ]),
                    "required": .array([.string("choice")])
                ])
            ])
        ])
        return (try! JSONEncoder().encode(value)) + Data([0x0A])
    }

    private func acpPermissionRequest(id: JSONValue) -> Data {
        let value: JSONValue = .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "method": .string("session/request_permission"),
            "params": .object([
                "sessionId": .string("sess_1"),
                "toolCall": .object(["toolCallId": .string("t1"), "title": .string("run")]),
                "options": .array([
                    .object(["optionId": .string("rej1"), "name": .string("Reject"), "kind": .string("reject_once")])
                ])
            ])
        ])
        return (try! JSONEncoder().encode(value)) + Data([0x0A])
    }

    func testCompletionSignalsPromptEndTurnQuestionPermissionAndUpdates() throws {
        var driver = ACPClientDriver(connection: makeConnection(), prompt: "hola", resumeSessionID: nil)
        _ = driver.start()
        _ = driver.consume(resultLine(id: .number(0), result: initResult()))
        _ = driver.consume(resultLine(id: .number(1), result: .object(["sessionId": .string("sess_1")])))
        XCTAssertTrue(driver.drainCompletionEvents().isEmpty)
        _ = driver.consume(resultLine(id: .number(2), result: .object([:])))
        let promptEvents = driver.drainCompletionEvents()
        XCTAssertEqual(promptEvents, [.mainRunStarted])

        let key = CompletionTurnKey.antigravityACP(
            conversationID: UUID(uuidString: "AB000000-0000-4000-8000-000000000011")!,
            sessionID: "sess_1",
            promptID: 1
        )
        var gate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "AB000000-0000-4000-8000-000000000011")!,
            kind: .antigravity
        ))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        var decisions: [CompletionNotificationDecision] = []
        func apply(_ events: [CompletionSourceEvent]) {
            for event in events {
                decisions.append(gate.apply(event.signal(turnKey: key)))
            }
        }

        _ = driver.consume(notificationLine(
            method: "session/update",
            params: .object([
                "sessionId": .string("sess_1"),
                "update": .object([
                    "sessionUpdate": .string("agent_message_chunk"),
                    "content": .object(["type": .string("text"), "text": .string("Hola")])
                ])
            ])
        ))
        let messageEvents = driver.drainCompletionEvents()
        XCTAssertEqual(messageEvents, [.mainIntermediateTaskEnded])
        apply(messageEvents)
        XCTAssertFalse(decisions.contains { $0.shouldNotify })

        _ = driver.consume(notificationLine(
            method: "session/update",
            params: .object([
                "sessionId": .string("sess_1"),
                "update": .object([
                    "sessionUpdate": .string("tool_call"),
                    "toolCallId": .string("tool_1"),
                    "title": .string("read"),
                    "kind": .string("read")
                ])
            ])
        ))
        let toolEvents = driver.drainCompletionEvents()
        XCTAssertEqual(toolEvents, [.stepOrToolCompleted(id: "tool_1")])
        apply(toolEvents)
        XCTAssertFalse(decisions.contains { $0.shouldNotify })

        _ = driver.consume(notificationLine(
            method: "session/update",
            params: .object([
                "sessionId": .string("sess_1"),
                "update": .object([
                    "sessionUpdate": .string("subagent_update"),
                    "id": .string("sub_1")
                ])
            ])
        ))
        let subagentEvents = driver.drainCompletionEvents()
        XCTAssertEqual(subagentEvents, [.subagentStarted(id: "sub_1"), .subagentFinished(id: "sub_1")])
        apply(subagentEvents)
        let woke = gate.apply(.parentWoke(turnKey: key))
        XCTAssertFalse(woke.shouldNotify)
        XCTAssertEqual(woke.suppression, .intermediate)

        _ = driver.consume(acpPermissionRequest(id: .string("perm_1")))
        let permissionEvents = driver.drainCompletionEvents()
        XCTAssertEqual(permissionEvents, [
            .permissionRequested(id: "perm_1"),
            .permissionResolved(id: "perm_1")
        ])
        apply(permissionEvents)
        XCTAssertFalse(decisions.contains { $0.shouldNotify })

        _ = driver.consume(acpElicitationRequest(id: .string("req_q")))
        let questionEvents = driver.drainCompletionEvents()
        XCTAssertEqual(questionEvents, [.questionAsked(batchID: "acp:req_q")])
        apply(questionEvents)
        let blocked = gate.apply(.mainFinalCompleted(
            turnKey: key,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertFalse(blocked.shouldNotify)
        XCTAssertEqual(blocked.suppression, .pendingQuestion)
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)
        let settled = gate.apply(.questionSettled(turnKey: key, batchID: "acp:req_q"))
        XCTAssertFalse(settled.shouldNotify)
        XCTAssertEqual(settled.suppression, .intermediate)

        let endStep = driver.consume(resultLine(id: .number(3), result: .object(["stopReason": .string("end_turn")])))
        XCTAssertEqual(endStep.terminal, .completed)
        let finalEvents = driver.drainCompletionEvents()
        XCTAssertEqual(finalEvents, [
            .parentWoke,
            .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
        ])
        apply(finalEvents)
        XCTAssertEqual(decisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(decisions.last?.shouldNotify, true)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
        XCTAssertTrue(driver.drainCompletionEvents().isEmpty)
    }

    func testCompletionSignalsCancelRefusalErrorAndStartupFailure() throws {
        let connection = makeConnection()
        let key = CompletionTurnKey.openCode(sessionID: "ses_acp_fail", turnToken: 1)

        func assertNoNotify(_ events: [CompletionSourceEvent], file: StaticString = #filePath, line: UInt = #line) {
            var gate = CompletionNotificationGate(source: .openCode(sessionID: "ses_acp_fail"))
            _ = gate.apply(.mainRunStarted(turnKey: key))
            for event in events {
                let decision = gate.apply(event.signal(turnKey: key))
                XCTAssertFalse(decision.shouldNotify, file: file, line: line)
            }
            XCTAssertTrue(gate.notifiedTurnKeys.isEmpty, file: file, line: line)
            XCTAssertFalse(gate.hasPendingWork, file: file, line: line)
        }

        var cancelDriver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        driveToPrompt(&cancelDriver)
        _ = cancelDriver.drainCompletionEvents()
        XCTAssertNotNil(cancelDriver.cancel())
        let cancelEvents = cancelDriver.drainCompletionEvents()
        XCTAssertEqual(cancelEvents, [.mainCancelled])
        assertNoNotify(cancelEvents)

        var cancelledPrompt = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        driveToPrompt(&cancelledPrompt)
        _ = cancelledPrompt.drainCompletionEvents()
        let cancelledStep = cancelledPrompt.consume(resultLine(
            id: .number(3),
            result: .object(["stopReason": .string("cancelled")])
        ))
        XCTAssertEqual(cancelledStep.terminal, .cancelled)
        let cancelledPromptEvents = cancelledPrompt.drainCompletionEvents()
        XCTAssertEqual(cancelledPromptEvents, [.mainCancelled])
        assertNoNotify(cancelledPromptEvents)

        for (stopReason, detail) in [("refusal", "refusal"), ("weird", "unknownStop")] {
            var refusalDriver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
            driveToPrompt(&refusalDriver)
            _ = refusalDriver.drainCompletionEvents()
            let step = refusalDriver.consume(resultLine(
                id: .number(3),
                result: .object(["stopReason": .string(stopReason)])
            ))
            XCTAssertNotNil(step.terminal)
            if case .failed = step.terminal {} else {
                XCTFail("Expected prompt failure for \(stopReason)")
            }
            let events = refusalDriver.drainCompletionEvents()
            XCTAssertEqual(events, [.mainFailed])
            assertNoNotify(events)
        }

        var errorDriver = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        driveToPrompt(&errorDriver)
        _ = errorDriver.drainCompletionEvents()
        let errorStep = errorDriver.consume(try errorLine(id: .number(3), code: -32000, message: "prompt failed"))
        XCTAssertEqual(errorStep.terminal, .failed(.prompt("prompt failed")))
        let errorEvents = errorDriver.drainCompletionEvents()
        XCTAssertEqual(errorEvents, [.mainFailed])
        assertNoNotify(errorEvents)

        var startupError = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        _ = startupError.start()
        _ = startupError.consume(resultLine(id: .number(0), result: initResult()))
        _ = startupError.consume(try errorLine(id: .number(1), code: -32000, message: "nope"))
        let startupErrorEvents = startupError.drainCompletionEvents()
        XCTAssertEqual(startupErrorEvents, [.mainFailed])
        assertNoNotify(startupErrorEvents)

        var mismatch = ACPClientDriver(connection: connection, prompt: "hola", resumeSessionID: nil)
        _ = mismatch.start()
        let mismatchStep = mismatch.consume(resultLine(
            id: .number(0),
            result: .object(["protocolVersion": .number(2)])
        ))
        XCTAssertNotNil(mismatchStep.terminal)
        let mismatchEvents = mismatch.drainCompletionEvents()
        XCTAssertEqual(mismatchEvents, [.mainFailed])
        assertNoNotify(mismatchEvents)
    }

}
