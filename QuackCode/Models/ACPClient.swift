import Foundation

enum ACPMessage: Equatable, Sendable {
    case request(id: JSONValue, method: String, params: JSONValue?)
    case notification(method: String, params: JSONValue?)
    case response(id: JSONValue, result: JSONValue)
    case error(id: JSONValue, code: Int, message: String, data: JSONValue?)
}

enum ACPCodec {
    static let methodNotFoundCode = -32601
    static let invalidParamsCode = -32602

    static func encodeRequest(id: JSONValue, method: String, params: JSONValue?) -> Data {
        var object: [String: JSONValue] = [
            "jsonrpc": .string("2.0"),
            "id": id,
            "method": .string(method)
        ]
        if let params {
            object["params"] = params
        }
        return encodedLine(.object(object))
    }

    static func encodeNotification(method: String, params: JSONValue?) -> Data {
        var object: [String: JSONValue] = [
            "jsonrpc": .string("2.0"),
            "method": .string(method)
        ]
        if let params {
            object["params"] = params
        }
        return encodedLine(.object(object))
    }

    static func encodeResult(id: JSONValue, result: JSONValue) -> Data {
        encodedLine(.object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "result": result
        ]))
    }

    static func encodeError(id: JSONValue, code: Int, message: String) -> Data {
        encodedLine(.object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object([
                "code": .number(Double(code)),
                "message": .string(message)
            ])
        ]))
    }

    static func decode(_ value: JSONValue) -> ACPMessage? {
        guard let object = value.objectValue else { return nil }
        if let method = object["method"]?.stringValue {
            if let rawID = object["id"], rawID != .null {
                guard validID(rawID) else { return nil }
                return .request(id: rawID, method: method, params: object["params"])
            }
            return .notification(method: method, params: object["params"])
        }
        guard let rawID = object["id"], rawID != .null, validID(rawID) else {
            return nil
        }
        if let result = object["result"] {
            return .response(id: rawID, result: result)
        }
        if let error = object["error"]?.objectValue,
           let code = integralInt(error["code"]),
           let message = error["message"]?.stringValue
        {
            return .error(
                id: rawID,
                code: code,
                message: message,
                data: error["data"]
            )
        }
        return nil
    }

    private static func encodedLine(_ value: JSONValue) -> Data {
        guard let data = try? JSONEncoder().encode(value) else { return Data() }
        return data + Data([0x0A])
    }

    private static func validID(_ value: JSONValue) -> Bool {
        switch value {
        case .string:
            return true
        case .number(let number):
            return integralInt(.number(number)) != nil
        default:
            return false
        }
    }

    fileprivate static func integralInt(_ value: JSONValue?) -> Int? {
        guard let value, case .number(let number) = value,
              number.isFinite,
              number == number.rounded(),
              number >= Double(Int.min),
              number < 9_223_372_036_854_775_808.0
        else {
            return nil
        }
        return Int(number)
    }
}

enum ACPWriteError {
    static func map(_ error: Error) -> HarnessRunError {
        if let runError = error as? HarnessRunError {
            return runError
        }
        if error is CancellationError {
            return .cancelled
        }
        return .connectionClosed
    }
}

struct ACPLineFramer: Equatable, Sendable {
    private var buffer = Data()
    private(set) var malformedLineCount = 0

    init() {}

    mutating func consume(_ data: Data) -> [ACPMessage] {
        guard !data.isEmpty else { return [] }
        buffer.append(data)
        let bytes = [UInt8](buffer)
        var messages: [ACPMessage] = []
        var cursor = 0
        while cursor < bytes.count {
            guard let newlineIndex = bytes[cursor...].firstIndex(of: 10) else { break }
            var end = newlineIndex
            if end > cursor, bytes[end - 1] == 13 {
                end -= 1
            }
            processLine(Data(bytes[cursor..<end]), into: &messages)
            cursor = newlineIndex + 1
        }
        if cursor > 0 {
            buffer = cursor < bytes.count ? Data(bytes[cursor...]) : Data()
        }
        return messages
    }

    mutating func finish() -> [ACPMessage] {
        guard !buffer.isEmpty else { return [] }
        let bytes = [UInt8](buffer)
        buffer.removeAll(keepingCapacity: false)
        var end = bytes.count
        if end > 0, bytes[end - 1] == 13 {
            end -= 1
        }
        var messages: [ACPMessage] = []
        processLine(Data(bytes[0..<end]), into: &messages)
        return messages
    }

    private mutating func processLine(_ data: Data, into messages: inout [ACPMessage]) {
        let text = String(decoding: data, as: UTF8.self)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let value = JSONValue.parse(data),
              let message = ACPCodec.decode(value)
        else {
            malformedLineCount += 1
            return
        }
        messages.append(message)
    }
}

enum ACPFailure: Equatable, Sendable {
    case startup(String)
    case protocolMismatch(String)
    case authRequired(String)
    case prompt(String)
}

enum ACPTerminal: Equatable, Sendable {
    case completed
    case cancelled
    case failed(ACPFailure)
}

struct ACPStep: Equatable, Sendable {
    var writes: [Data]
    var events: [HarnessStreamEvent]
    var terminal: ACPTerminal?

    init(
        writes: [Data] = [],
        events: [HarnessStreamEvent] = [],
        terminal: ACPTerminal? = nil
    ) {
        self.writes = writes
        self.events = events
        self.terminal = terminal
    }
}

struct ACPClientDriver: Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case awaitingInitialize
        case awaitingSession
        case awaitingMode
        case inPrompt
        case finished
    }

    private let connection: HarnessConnection
    private let prompt: String
    private let resumeSessionID: String?
    private var nextRequestID = 0
    private var framer = ACPLineFramer()
    private var expectedResponseID: Int?
    private var awaitingMethod: String?
    private var savedResumeID: String?
    private var sessionCancelled = false
    private var pendingCompletionEvents: [CompletionSourceEvent] = []
    private(set) var phase: Phase = .idle
    private(set) var sessionID: String?
    private(set) var sawPromptSent = false

    var malformedLineCount: Int { framer.malformedLineCount }

    mutating func drainCompletionEvents() -> [CompletionSourceEvent] {
        let events = pendingCompletionEvents
        pendingCompletionEvents.removeAll()
        return events
    }

    init(connection: HarnessConnection, prompt: String, resumeSessionID: String?) {
        self.connection = connection
        self.prompt = prompt
        self.resumeSessionID = resumeSessionID
    }

    mutating func start() -> [Data] {
        guard phase == .idle else { return [] }
        phase = .awaitingInitialize
        let request = nextRequest()
        expectedResponseID = request.number
        awaitingMethod = "initialize"
        return [
            ACPCodec.encodeRequest(
                id: request.id,
                method: "initialize",
                params: .object([
                    "protocolVersion": .number(1),
                    "clientCapabilities": .object([
                        "elicitation": .object([
                            "form": .object([:])
                        ])
                    ]),
                    "clientInfo": .object([
                        "name": .string("QuackCode"),
                        "title": .string("QuackCode"),
                        "version": .string("1")
                    ])
                ])
            )
        ]
    }

    mutating func consume(_ data: Data, now: Date = Date(timeIntervalSince1970: 0)) -> ACPStep {
        var step = ACPStep()
        if phase == .finished, !sessionCancelled {
            return step
        }
        let messages = framer.consume(data)
        for message in messages {
            if phase == .finished {
                if sessionCancelled,
                   case .request(let id, let method, let params) = message,
                   method == "session/request_permission"
                {
                    handlePermissionCancelRace(id: id, params: params, step: &step)
                }
                continue
            }
            switch message {
            case .response(let id, let result):
                guard let expected = expectedResponseID, matches(id, expected) else { continue }
                handleResponse(result, step: &step)
            case .error(let id, _, let message, let errorData):
                guard let expected = expectedResponseID, matches(id, expected) else { continue }
                handleErrorResponse(message: message, data: errorData, step: &step)
            case .request(let id, let method, let params):
                handleServerRequest(id: id, method: method, params: params, now: now, step: &step)
            case .notification(let method, let params):
                handleNotification(method: method, params: params, step: &step)
            }
            if phase == .finished, !sessionCancelled {
                break
            }
        }
        return step
    }

    mutating func cancel() -> Data? {
        guard !sessionCancelled else { return nil }
        sessionCancelled = true
        phase = .finished
        expectedResponseID = nil
        awaitingMethod = nil
        pendingCompletionEvents.append(.mainCancelled)
        guard let sessionID, !sessionID.isEmpty else { return nil }
        return ACPCodec.encodeNotification(
            method: "session/cancel",
            params: .object(["sessionId": .string(sessionID)])
        )
    }

    private mutating func nextRequest() -> (id: JSONValue, number: Int) {
        let number = nextRequestID
        nextRequestID += 1
        return (.number(Double(number)), number)
    }

    private mutating func handleResponse(_ result: JSONValue, step: inout ACPStep) {
        guard let method = awaitingMethod else { return }
        switch method {
        case "initialize":
            handleInitializeResult(result, step: &step)
        case "session/load":
            handleSessionLoadResult(result, step: &step)
        case "session/new":
            handleSessionNewResult(result, step: &step)
        case "session/set_mode":
            handleSetModeResult(step: &step)
        case "session/prompt":
            handlePromptResult(result, step: &step)
        default:
            return
        }
    }

    private mutating func handleErrorResponse(
        message: String,
        data: JSONValue?,
        step: inout ACPStep
    ) {
        guard let method = awaitingMethod else { return }
        switch method {
        case "initialize":
            let detail = nonEmpty(message) ?? "error"
            failStartup("initialize: \(detail)", step: &step)
        case "session/load":
            noticeSessionNotRestored(step: &step)
            writeSessionNew(step: &step)
        case "session/new":
            if containsAuthRequired(message) || containsAuthRequired(data) {
                failAuth(step: &step)
            } else {
                let detail = nonEmpty(message) ?? "error"
                failStartup("session/new: \(detail)", step: &step)
            }
        case "session/set_mode":
            step.events.append(.notice(L(
                ACPClientCopy.modeUnsupportedES,
                ACPClientCopy.modeUnsupportedEN
            )))
            writePrompt(step: &step)
        case "session/prompt":
            let detail = nonEmpty(message) ?? "prompt error"
            failPrompt(detail, step: &step)
        default:
            return
        }
    }

    private mutating func handleInitializeResult(_ result: JSONValue, step: inout ACPStep) {
        guard ACPCodec.integralInt(result["protocolVersion"]) == 1 else {
            let message = L(
                ACPClientCopy.protocolMismatchES,
                ACPClientCopy.protocolMismatchEN
            )
            phase = .finished
            expectedResponseID = nil
            awaitingMethod = nil
            pendingCompletionEvents.append(.mainFailed)
            step.events.append(.notice(message))
            step.events.append(.failed(message))
            step.terminal = .failed(.protocolMismatch(message))
            return
        }
        let loadSession = strictBool(
            result["agentCapabilities"]?.objectValue?["loadSession"]
        ) ?? false
        let saved = trimmedNonEmpty(resumeSessionID)
        savedResumeID = saved
        if let saved, !saved.isEmpty, loadSession {
            phase = .awaitingSession
            let request = nextRequest()
            expectedResponseID = request.number
            awaitingMethod = "session/load"
            step.writes.append(
                ACPCodec.encodeRequest(
                    id: request.id,
                    method: "session/load",
                    params: .object([
                        "sessionId": .string(saved),
                        "cwd": .string(connection.directory),
                        "mcpServers": .array([])
                    ])
                )
            )
        } else {
            if let saved, !saved.isEmpty {
                noticeSessionNotRestored(step: &step)
            }
            writeSessionNew(step: &step)
        }
    }

    private mutating func handleSessionLoadResult(_ result: JSONValue, step: inout ACPStep) {
        let _ = result
        guard let saved = savedResumeID, !saved.isEmpty else {
            noticeSessionNotRestored(step: &step)
            writeSessionNew(step: &step)
            return
        }
        sessionID = saved
        step.events.append(.sessionStarted(sessionID: saved, model: nil))
        writeSetMode(step: &step)
    }

    private mutating func handleSessionNewResult(_ result: JSONValue, step: inout ACPStep) {
        if resultRequiresAuth(result["auth_required"]) {
            failAuth(step: &step)
            return
        }
        guard let id = result["sessionId"]?.stringValue, !id.isEmpty else {
            failStartup("session/new: missing session id", step: &step)
            return
        }
        sessionID = id
        step.events.append(.sessionStarted(sessionID: id, model: nil))
        writeSetMode(step: &step)
    }

    private mutating func handleSetModeResult(step: inout ACPStep) {
        writePrompt(step: &step)
    }

    private mutating func handlePromptResult(_ result: JSONValue, step: inout ACPStep) {
        guard let stopReason = result["stopReason"]?.stringValue else {
            let message = L(ACPClientCopy.unknownStopES, ACPClientCopy.unknownStopEN)
            failPrompt(message, step: &step)
            return
        }
        switch stopReason {
        case "end_turn":
            phase = .finished
            expectedResponseID = nil
            awaitingMethod = nil
            pendingCompletionEvents.append(.parentWoke)
            pendingCompletionEvents.append(.mainFinalCompleted(
                outcome: .completed,
                finalAnswerSettled: true
            ))
            step.events.append(.result(text: nil, sessionID: sessionID, isError: false))
            step.terminal = .completed
        case "cancelled":
            phase = .finished
            expectedResponseID = nil
            awaitingMethod = nil
            pendingCompletionEvents.append(.mainCancelled)
            step.terminal = .cancelled
        case "refusal":
            failPrompt(L(ACPClientCopy.refusalES, ACPClientCopy.refusalEN), step: &step)
        default:
            failPrompt(L(ACPClientCopy.unknownStopES, ACPClientCopy.unknownStopEN), step: &step)
        }
    }

    private mutating func writeSessionNew(step: inout ACPStep) {
        phase = .awaitingSession
        let request = nextRequest()
        expectedResponseID = request.number
        awaitingMethod = "session/new"
        step.writes.append(
            ACPCodec.encodeRequest(
                id: request.id,
                method: "session/new",
                params: .object([
                    "cwd": .string(connection.directory),
                    "mcpServers": .array([])
                ])
            )
        )
    }

    private mutating func writeSetMode(step: inout ACPStep) {
        guard let sessionID else { return }
        phase = .awaitingMode
        let request = nextRequest()
        expectedResponseID = request.number
        awaitingMethod = "session/set_mode"
        let mode = ACPModePolicy.modeID(kind: connection.kind, posture: connection.posture)
        step.writes.append(
            ACPCodec.encodeRequest(
                id: request.id,
                method: "session/set_mode",
                params: .object([
                    "sessionId": .string(sessionID),
                    "modeId": .string(mode)
                ])
            )
        )
    }

    private mutating func writePrompt(step: inout ACPStep) {
        guard let sessionID else { return }
        let request = nextRequest()
        expectedResponseID = request.number
        awaitingMethod = "session/prompt"
        sawPromptSent = true
        phase = .inPrompt
        pendingCompletionEvents.append(.mainRunStarted)
        step.writes.append(
            ACPCodec.encodeRequest(
                id: request.id,
                method: "session/prompt",
                params: .object([
                    "sessionId": .string(sessionID),
                    "prompt": .array([
                        .object([
                            "type": .string("text"),
                            "text": .string(prompt)
                        ])
                    ])
                ])
            )
        )
    }

    private mutating func noticeSessionNotRestored(step: inout ACPStep) {
        step.events.append(.notice(L(
            ACPClientCopy.sessionNotRestoredES,
            ACPClientCopy.sessionNotRestoredEN
        )))
    }

    private mutating func failStartup(_ reason: String, step: inout ACPStep) {
        phase = .finished
        expectedResponseID = nil
        awaitingMethod = nil
        pendingCompletionEvents.append(.mainFailed)
        step.events.append(.failed(reason))
        step.terminal = .failed(.startup(reason))
    }

    private mutating func failAuth(step: inout ACPStep) {
        let message = L(ACPClientCopy.authRequiredES, ACPClientCopy.authRequiredEN)
        phase = .finished
        expectedResponseID = nil
        awaitingMethod = nil
        pendingCompletionEvents.append(.mainFailed)
        step.events.append(.notice(message))
        step.events.append(.failed(message))
        step.terminal = .failed(.authRequired(message))
    }

    private mutating func failPrompt(_ message: String, step: inout ACPStep) {
        phase = .finished
        expectedResponseID = nil
        awaitingMethod = nil
        pendingCompletionEvents.append(.mainFailed)
        step.events.append(.failed(message))
        step.terminal = .failed(.prompt(message))
    }

    private mutating func handleServerRequest(
        id: JSONValue,
        method: String,
        params: JSONValue?,
        now: Date,
        step: inout ACPStep
    ) {
        if method == "elicitation/complete" { return }
        if sessionCancelled, method == "session/request_permission" {
            handlePermissionCancelRace(id: id, params: params, step: &step)
            return
        }
        guard phase == .inPrompt else { return }
        switch method {
        case "session/request_permission":
            let permissionID = ACPQuestionCodec.requestIDString(id) ?? "acp-permission"
            pendingCompletionEvents.append(.permissionRequested(id: permissionID))
            pendingCompletionEvents.append(.permissionResolved(id: permissionID))
            let selected = selectedRejectOptionID(params: params)
            let result: JSONValue
            if let selected {
                result = .object([
                    "outcome": .object([
                        "outcome": .string("selected"),
                        "optionId": .string(selected)
                    ])
                ])
            } else {
                result = cancelledPermissionOutcome()
            }
            step.writes.append(ACPCodec.encodeResult(id: id, result: result))
            step.events.append(.notice(L(
                ACPClientCopy.permissionAutoRejectedES,
                ACPClientCopy.permissionAutoRejectedEN
            )))
        case "elicitation/create":
            let outcome = ACPQuestionCodec.parseElicitation(
                .request(id: id, method: method, params: params),
                now: now
            )
            switch outcome {
            case .question(let batch):
                pendingCompletionEvents.append(.questionAsked(batchID: batch.id))
                step.events.append(.questionAsked(batch))
            case .decline(_, let response, let notice):
                pendingCompletionEvents.append(.mainIntermediateTaskEnded)
                step.writes.append(response)
                step.events.append(.notice(notice))
            case .invalidParams(_, let response, let notice):
                pendingCompletionEvents.append(.mainIntermediateTaskEnded)
                step.writes.append(response)
                step.events.append(.notice(notice))
            case .ignored:
                break
            }
        default:
            step.writes.append(
                ACPCodec.encodeError(
                    id: id,
                    code: ACPCodec.methodNotFoundCode,
                    message: "Method not found"
                )
            )
        }
    }

    private mutating func handlePermissionCancelRace(
        id: JSONValue,
        params: JSONValue?,
        step: inout ACPStep
    ) {
        let _ = params
        let permissionID = ACPQuestionCodec.requestIDString(id) ?? "acp-permission"
        pendingCompletionEvents.append(.permissionRequested(id: permissionID))
        pendingCompletionEvents.append(.permissionResolved(id: permissionID))
        step.writes.append(
            ACPCodec.encodeResult(id: id, result: cancelledPermissionOutcome())
        )
        step.events.append(.notice(L(
            ACPClientCopy.permissionAutoRejectedES,
            ACPClientCopy.permissionAutoRejectedEN
        )))
    }

    private func cancelledPermissionOutcome() -> JSONValue {
        .object(["outcome": .object(["outcome": .string("cancelled")])])
    }

    private func selectedRejectOptionID(params: JSONValue?) -> String? {
        guard let options = params?.objectValue?["options"]?.arrayValue else { return nil }
        for target in ["reject_once", "reject_always"] {
            for entry in options {
                guard let option = entry.objectValue,
                      option["kind"]?.stringValue == target,
                      let optionID = option["optionId"]?.stringValue,
                      !optionID.isEmpty
                else {
                    continue
                }
                return optionID
            }
        }
        return nil
    }

    private mutating func handleNotification(
        method: String,
        params: JSONValue?,
        step: inout ACPStep
    ) {
        guard method == "session/update", phase == .inPrompt else { return }
        guard let update = params?.objectValue?["update"]?.objectValue,
              let kind = update["sessionUpdate"]?.stringValue
        else {
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            return
        }
        switch kind {
        case "agent_message_chunk":
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            for text in messageChunkTexts(update["content"]) {
                step.events.append(.textDelta(text))
            }
        case "agent_thought_chunk":
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            return
        case "tool_call":
            pendingCompletionEvents.append(.stepOrToolCompleted(
                id: update["toolCallId"]?.stringValue
            ))
            step.events.append(.toolStarted(
                name: toolName(update),
                detail: toolDetail(update)
            ))
        case "tool_call_update":
            pendingCompletionEvents.append(.stepOrToolCompleted(
                id: update["toolCallId"]?.stringValue
            ))
            let rawStatus = (update["status"]?.stringValue ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let status = rawStatus.isEmpty ? "completed" : rawStatus
            let terminal = ["completed", "failed", "cancelled", "canceled"].contains(status)
            if terminal {
                step.events.append(.toolFinished(
                    name: toolName(update),
                    status: status
                ))
            } else {
                step.events.append(.toolStarted(
                    name: toolName(update),
                    detail: toolDetail(update)
                ))
            }
        case "plan":
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            return
        case "usage_update":
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            if let usage = tokenUsage(update) {
                step.events.append(.usage(usage))
            }
        case "subagent_update":
            let subagentID = nonEmpty(update["id"]?.stringValue)
                ?? nonEmpty(update["toolCallId"]?.stringValue)
                ?? nonEmpty(update["agentId"]?.stringValue)
                ?? "acp-subagent"
            pendingCompletionEvents.append(.subagentStarted(id: subagentID))
            pendingCompletionEvents.append(.subagentFinished(id: subagentID))
            return
        default:
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            return
        }
    }

    private func messageChunkTexts(_ value: JSONValue?) -> [String] {
        guard let value else { return [] }
        switch value {
        case .string(let text):
            return text.isEmpty ? [] : [text]
        case .object(let object):
            guard object["type"]?.stringValue == "text",
                  let text = object["text"]?.stringValue,
                  !text.isEmpty
            else {
                return []
            }
            return [text]
        case .array(let entries):
            var texts: [String] = []
            for entry in entries {
                guard let object = entry.objectValue,
                      object["type"]?.stringValue == "text",
                      let text = object["text"]?.stringValue,
                      !text.isEmpty
                else {
                    continue
                }
                texts.append(text)
            }
            return texts
        default:
            return []
        }
    }

    private func toolName(_ update: [String: JSONValue]) -> String {
        let kind = (update["kind"]?.stringValue ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return kind.isEmpty ? "tool" : kind
    }

    private func toolDetail(_ update: [String: JSONValue]) -> String? {
        if let title = update["title"]?.stringValue {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return capped(trimmed)
            }
        }
        let rawInput = update["rawInput"]?.objectValue
        let command = commandText(rawInput?["command"]) ?? commandText(update["command"])
        guard let command else { return nil }
        return capped(command)
    }

    private func commandText(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let command):
            return command
        case .array(let entries):
            let parts = entries.compactMap { $0.stringValue }
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        default:
            return nil
        }
    }

    private func capped(_ raw: String) -> String? {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        if collapsed.count > 80 {
            return String(collapsed.prefix(79)) + "…"
        }
        return collapsed
    }

    private func tokenUsage(_ update: [String: JSONValue]) -> HarnessTokenUsage? {
        let source = update["usage"]?.objectValue ?? update
        let input = source["input_tokens"]?.intValue ?? source["inputTokens"]?.intValue
        let output = source["output_tokens"]?.intValue ?? source["outputTokens"]?.intValue
        let cached = source["cached_input_tokens"]?.intValue
            ?? source["cachedInputTokens"]?.intValue
            ?? source["cache_read_tokens"]?.intValue
        let reasoning = source["reasoning_tokens"]?.intValue
            ?? source["reasoningTokens"]?.intValue
            ?? source["thinking_tokens"]?.intValue
        guard input != nil || output != nil else { return nil }
        return HarnessTokenUsage(
            input: input,
            output: output,
            cached: cached,
            reasoning: reasoning
        )
    }

    private func matches(_ id: JSONValue, _ expected: Int) -> Bool {
        ACPCodec.integralInt(id) == expected
    }

    private func strictBool(_ value: JSONValue?) -> Bool? {
        guard let value, case .bool(let flag) = value else { return nil }
        return flag
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }

    private func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func resultRequiresAuth(_ value: JSONValue?) -> Bool {
        guard let value else { return false }
        switch value {
        case .bool(let flag):
            return flag
        case .string(let text):
            return text.contains("auth_required")
        default:
            return false
        }
    }

    private func containsAuthRequired(_ value: JSONValue?) -> Bool {
        guard let value else { return false }
        switch value {
        case .string(let text):
            return text.contains("auth_required")
        case .array(let entries):
            return entries.contains { containsAuthRequired($0) }
        case .object(let object):
            return object.values.contains { containsAuthRequired($0) }
        default:
            return false
        }
    }

    private func containsAuthRequired(_ text: String) -> Bool {
        text.contains("auth_required")
    }
}

/// The mode id each ACP agent understands for the app's postures: OpenCode
/// exposes `plan` and `build`; Antigravity exposes `plan` and `accept-edits`.
enum ACPModePolicy {
    static func modeID(kind: HarnessKind, posture: HarnessPosture) -> String {
        switch kind {
        case .openCode:
            return posture == .readOnly ? "plan" : "build"
        case .antigravity, .claudeCode, .codex, .localModel:
            return posture == .readOnly ? "plan" : "accept-edits"
        }
    }
}

enum ACPStartupFallback {
    static func shouldUseHeadless(
        sawPromptSent: Bool,
        cancelled: Bool,
        askedQuestion: Bool,
        alreadyFellBack: Bool,
        failure: ACPFailure?
    ) -> Bool {
        guard !sawPromptSent, !cancelled, !askedQuestion, !alreadyFellBack else {
            return false
        }
        switch failure {
        case .none:
            return true
        case .some(.startup):
            return true
        case .some(.protocolMismatch), .some(.authRequired), .some(.prompt):
            return false
        }
    }
}

enum ACPNumericRule: Equatable, Sendable {
    case integer
    case number
}

enum ACPQuestionOutcome: Equatable, Sendable {
    case question(HarnessQuestionBatch)
    case decline(id: JSONValue, response: Data, notice: String)
    case invalidParams(id: JSONValue, response: Data, notice: String)
    case ignored
}

enum ACPQuestionCodec {
    static func parseElicitation(
        _ message: ACPMessage,
        now: Date = Date(timeIntervalSince1970: 0)
    ) -> ACPQuestionOutcome {
        guard case .request(let id, let method, let params) = message,
              method == "elicitation/create"
        else {
            return .ignored
        }
        return parseElicitation(id: id, params: params ?? .null, now: now)
    }

    static func parseElicitation(
        id: JSONValue,
        params: JSONValue,
        now: Date = Date(timeIntervalSince1970: 0)
    ) -> ACPQuestionOutcome {
        guard let requestID = requestIDString(id) else {
            return .ignored
        }
        guard let paramsObject = params.objectValue else {
            return invalidParamsOutcome(
                id: id,
                notice: L(ACPClientCopy.invalidRequestES, ACPClientCopy.invalidRequestEN)
            )
        }
        guard paramsObject["mode"]?.stringValue == "form" else {
            return invalidParamsOutcome(
                id: id,
                notice: L(ACPClientCopy.urlModeES, ACPClientCopy.urlModeEN)
            )
        }
        guard let schema = paramsObject["requestedSchema"],
              let schemaObject = schema.objectValue,
              schemaObject["type"] == nil || schemaObject["type"]?.stringValue == "object",
              let properties = schemaObject["properties"]?.objectValue,
              !properties.isEmpty
        else {
            return declineOutcome(id: id)
        }
        let required = Set(
            (schemaObject["required"]?.arrayValue ?? [])
                .compactMap { $0.stringValue }
        )
        var questions: [HarnessQuestion] = []
        for key in properties.keys.sorted() {
            guard let property = properties[key],
                  let question = parseProperty(
                      key: key,
                      value: property,
                      isRequired: required.contains(key)
                  )
            else {
                return declineOutcome(id: id)
            }
            questions.append(question)
        }
        let rawMessage = paramsObject["message"]?.stringValue ?? ""
        let trimmedMessage = rawMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let batch = HarnessQuestionBatch(
            id: "acp:" + requestID,
            source: .acpElicitation(
                id: id,
                sessionID: trimmedNonEmpty(paramsObject["sessionId"]?.stringValue),
                toolCallID: trimmedNonEmpty(paramsObject["toolCallId"]?.stringValue),
                message: rawMessage,
                requestedSchema: schema
            ),
            questions: questions,
            message: trimmedMessage.isEmpty ? nil : trimmedMessage,
            createdAt: now
        )
        return .question(batch)
    }

    static func requestIDString(_ value: JSONValue) -> String? {
        switch value {
        case .string(let string):
            return string.isEmpty ? nil : string
        case .number:
            guard let integer = ACPCodec.integralInt(value) else { return nil }
            return String(integer)
        default:
            return nil
        }
    }

    static func numericRule(for questionID: String, in batch: HarnessQuestionBatch) -> ACPNumericRule? {
        guard case .acpElicitation(_, _, _, _, let schema) = batch.source,
              let type = schema.objectValue?["properties"]?.objectValue?[questionID]?.objectValue?["type"]?.stringValue
        else {
            return nil
        }
        switch type {
        case "integer": return .integer
        case "number": return .number
        default: return nil
        }
    }

    static func numericError(for questionID: String, text: String, in batch: HarnessQuestionBatch) -> String? {
        guard let rule = numericRule(for: questionID, in: batch) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch rule {
        case .integer:
            return Int(trimmed) == nil
                ? L(ACPClientCopy.integerErrorES, ACPClientCopy.integerErrorEN)
                : nil
        case .number:
            guard let value = Double(trimmed), value.isFinite else {
                return L(ACPClientCopy.numberErrorES, ACPClientCopy.numberErrorEN)
            }
            return nil
        }
    }

    static func encodeResponse(batch: HarnessQuestionBatch, response: HarnessQuestionResponse) -> Data {
        guard case .acpElicitation(let id, _, _, _, let schema) = batch.source else {
            return Data()
        }
        let properties = schema.objectValue?["properties"]?.objectValue ?? [:]
        var content: [String: JSONValue] = [:]
        for question in batch.questions {
            guard let answer = response.answer(for: question.id) else { continue }
            let type = properties[question.id]?.objectValue?["type"]?.stringValue ?? "string"
            switch type {
            case "array":
                let selected = Set(answer.selectedOptionIDs)
                let labels = question.options
                    .filter { selected.contains($0.id) }
                    .map { JSONValue.string($0.label) }
                content[question.id] = .array(labels)
            case "boolean":
                if answer.selectedOptionIDs.contains("true") {
                    content[question.id] = .bool(true)
                } else if answer.selectedOptionIDs.contains("false") {
                    content[question.id] = .bool(false)
                }
            case "integer":
                let text = (answer.otherText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if let value = Int(text) {
                    content[question.id] = .number(Double(value))
                }
            case "number":
                let text = (answer.otherText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if let value = Double(text), value.isFinite {
                    content[question.id] = .number(value)
                }
            default:
                let selected = Set(answer.selectedOptionIDs)
                if let option = question.options.first(where: { selected.contains($0.id) }) {
                    content[question.id] = .string(option.label)
                } else if question.allowsOther {
                    let other = (answer.otherText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !other.isEmpty {
                        content[question.id] = .string(other)
                    }
                }
            }
        }
        return ACPCodec.encodeResult(
            id: id,
            result: .object([
                "action": .string("accept"),
                "content": .object(content)
            ])
        )
    }

    static func encodeDecline(batch: HarnessQuestionBatch) -> Data {
        encodeAction(batch: batch, action: "decline")
    }

    static func encodeCancel(batch: HarnessQuestionBatch) -> Data {
        encodeAction(batch: batch, action: "cancel")
    }

    private static func encodeAction(batch: HarnessQuestionBatch, action: String) -> Data {
        guard case .acpElicitation(let id, _, _, _, _) = batch.source else {
            return Data()
        }
        return ACPCodec.encodeResult(
            id: id,
            result: .object(["action": .string(action)])
        )
    }

    private static func parseProperty(
        key: String,
        value: JSONValue,
        isRequired: Bool
    ) -> HarnessQuestion? {
        guard let schema = value.objectValue else { return nil }
        for unsupported in ["oneOf", "anyOf", "allOf", "not", "$ref"] where schema[unsupported] != nil {
            return nil
        }
        guard let rawType = schema["type"]?.stringValue else { return nil }
        let type = rawType.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedNonEmpty(schema["title"]?.stringValue)
        let description = trimmedNonEmpty(schema["description"]?.stringValue)
        let header = title ?? key
        let questionText = description ?? title ?? key
        let format = (schema["format"]?.stringValue ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var options: [HarnessQuestionOption] = []
        var allowsMultiple = false
        var allowsOther = false
        var isSecret = false
        switch type {
        case "string":
            isSecret = format == "password"
            if schema["enum"] != nil {
                guard let parsed = parseEnumOptions(
                    schema["enum"],
                    descriptionSources: [schema["enumDescriptions"], schema["enumNames"]]
                ) else {
                    return nil
                }
                options = parsed
            } else {
                allowsOther = true
            }
        case "array":
            guard let items = schema["items"]?.objectValue,
                  items["type"]?.stringValue == "string",
                  let parsed = parseEnumOptions(
                      items["enum"],
                      descriptionSources: [
                          items["enumDescriptions"],
                          items["enumNames"],
                          schema["enumDescriptions"],
                          schema["enumNames"]
                      ]
                  )
            else {
                return nil
            }
            options = parsed
            allowsMultiple = true
        case "boolean":
            isSecret = false
            options = [
                HarnessQuestionOption(id: "true", label: L("Sí", "Yes")),
                HarnessQuestionOption(id: "false", label: L("No", "No"))
            ]
        case "integer", "number":
            allowsOther = true
            isSecret = format == "password"
        default:
            return nil
        }
        return HarnessQuestion(
            id: key,
            header: header,
            question: questionText,
            options: options,
            allowsMultiple: allowsMultiple,
            allowsOther: allowsOther,
            isSecret: isSecret,
            isRequired: isRequired
        )
    }

    private static func parseEnumOptions(
        _ enumValue: JSONValue?,
        descriptionSources: [JSONValue?]
    ) -> [HarnessQuestionOption]? {
        guard let entries = enumValue?.arrayValue, !entries.isEmpty else { return nil }
        var options: [HarnessQuestionOption] = []
        for (index, entry) in entries.enumerated() {
            guard let raw = entry.stringValue else { return nil }
            let label = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { return nil }
            var description: String?
            for source in descriptionSources {
                guard let array = source?.arrayValue,
                      index < array.count,
                      let rawDescription = array[index].stringValue
                else {
                    continue
                }
                let trimmed = rawDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    description = trimmed
                    break
                }
            }
            options.append(HarnessQuestionOption(
                id: String(options.count),
                label: label,
                description: description
            ))
        }
        return options
    }

    private static func declineOutcome(id: JSONValue) -> ACPQuestionOutcome {
        .decline(
            id: id,
            response: ACPCodec.encodeResult(
                id: id,
                result: .object(["action": .string("decline")])
            ),
            notice: L(ACPClientCopy.unsupportedSchemaES, ACPClientCopy.unsupportedSchemaEN)
        )
    }

    private static func invalidParamsOutcome(id: JSONValue, notice: String) -> ACPQuestionOutcome {
        .invalidParams(
            id: id,
            response: ACPCodec.encodeError(
                id: id,
                code: ACPCodec.invalidParamsCode,
                message: "Invalid params"
            ),
            notice: notice
        )
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum ACPClientCopy {
    static let protocolMismatchES = "La versión del protocolo ACP no es compatible; se requiere la versión 1."
    static let protocolMismatchEN = "The ACP protocol version is not supported; version 1 is required."
    static let authRequiredES = "Antigravity requiere iniciar sesión con agy en el equipo."
    static let authRequiredEN = "Antigravity requires signing in with agy on the computer."
    static let modeUnsupportedES = "No se pudo cambiar el modo ACP; se continúa con el modo actual."
    static let modeUnsupportedEN = "Could not switch the ACP mode; continuing with the current mode."
    static let sessionNotRestoredES = "No se pudo cargar la sesión ACP; se inició una sesión nueva sin restaurar el contexto."
    static let sessionNotRestoredEN = "Could not load the ACP session; started a new session without restoring context."
    static let permissionAutoRejectedES = "aprobación de herramienta rechazada automáticamente"
    static let permissionAutoRejectedEN = "tool approval auto-rejected"
    static let unsupportedSchemaES = "El formulario ACP contiene campos no compatibles; se rechazó."
    static let unsupportedSchemaEN = "The ACP form contains unsupported fields; it was declined."
    static let urlModeES = "Se recibió una solicitud ACP en modo URL no compatible; se rechazó."
    static let urlModeEN = "An unsupported ACP URL-mode request was received; it was rejected."
    static let refusalES = "Antigravity rechazó la solicitud."
    static let refusalEN = "Antigravity refused the request."
    static let unknownStopES = "La respuesta ACP terminó con un motivo desconocido."
    static let unknownStopEN = "The ACP response ended with an unknown stop reason."
    static let invalidRequestES = "La solicitud ACP no es válida; se rechazó."
    static let invalidRequestEN = "The ACP request is invalid; it was rejected."
    static let integerErrorES = "Escribe un número entero."
    static let integerErrorEN = "Type a whole number."
    static let numberErrorES = "Escribe un número válido."
    static let numberErrorEN = "Type a valid number."
}
