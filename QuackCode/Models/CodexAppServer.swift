import Foundation

enum CodexAppServerMessage: Equatable, Sendable {
    case request(id: JSONValue, method: String, params: JSONValue?)
    case notification(method: String, params: JSONValue?)
    case response(id: JSONValue, result: JSONValue)
    case error(id: JSONValue, code: Int, message: String)
}

enum CodexAppServerCodec {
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

    static func decode(_ value: JSONValue) -> CodexAppServerMessage? {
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
            return .error(id: rawID, code: code, message: message)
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

struct CodexAppServerLineFramer: Equatable, Sendable {
    private var buffer = Data()
    private(set) var malformedLineCount = 0

    init() {}

    mutating func consume(_ data: Data) -> [CodexAppServerMessage] {
        guard !data.isEmpty else { return [] }
        buffer.append(data)
        let bytes = [UInt8](buffer)
        var messages: [CodexAppServerMessage] = []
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

    mutating func finish() -> [CodexAppServerMessage] {
        guard !buffer.isEmpty else { return [] }
        let bytes = [UInt8](buffer)
        buffer.removeAll(keepingCapacity: false)
        var end = bytes.count
        if end > 0, bytes[end - 1] == 13 {
            end -= 1
        }
        var messages: [CodexAppServerMessage] = []
        processLine(Data(bytes[0..<end]), into: &messages)
        return messages
    }

    private mutating func processLine(_ data: Data, into messages: inout [CodexAppServerMessage]) {
        let text = String(decoding: data, as: UTF8.self)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let value = JSONValue.parse(data),
              let message = CodexAppServerCodec.decode(value)
        else {
            malformedLineCount += 1
            return
        }
        messages.append(message)
    }
}

struct CodexAppServerStep: Equatable, Sendable {
    var writes: [Data]
    var events: [HarnessStreamEvent]
    var terminal: CodexAppServerTerminal?

    init(
        writes: [Data] = [],
        events: [HarnessStreamEvent] = [],
        terminal: CodexAppServerTerminal? = nil
    ) {
        self.writes = writes
        self.events = events
        self.terminal = terminal
    }
}

enum CodexAppServerTerminal: Equatable, Sendable {
    case completed
    case failed(String)
}

struct CodexAppServerDriver: Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case awaitingInitialize
        case awaitingThread
        case awaitingTurn
        case inTurn
        case finished
    }

    private let connection: HarnessConnection
    private let prompt: String
    private let resumeSessionID: String?
    private var nextClientRequestID = 0
    private var framer = CodexAppServerLineFramer()
    private var startedItemIDs: Set<String> = []
    private var completedAgentItemIDs: Set<String> = []
    private(set) var phase: Phase = .idle
    private(set) var threadID: String?
    private(set) var turnID: String?
    private(set) var sawTurnStarted = false
    private var pendingCompletionEvents: [CompletionSourceEvent] = []

    var malformedLineCount: Int { framer.malformedLineCount }

    init(connection: HarnessConnection, prompt: String, resumeSessionID: String?) {
        self.connection = connection
        self.prompt = prompt
        self.resumeSessionID = resumeSessionID
    }

    mutating func start() -> [Data] {
        guard phase == .idle else { return [] }
        phase = .awaitingInitialize
        let id = nextID()
        return [
            CodexAppServerCodec.encodeRequest(
                id: id,
                method: "initialize",
                params: .object([
                    "clientInfo": .object([
                        "name": .string("QuackCode"),
                        "title": .string("QuackCode"),
                        "version": .string("1")
                    ]),
                    "capabilities": .object([
                        "experimentalApi": .bool(true)
                    ])
                ])
            )
        ]
    }

    mutating func consume(_ data: Data, now: Date = Date(timeIntervalSince1970: 0)) -> CodexAppServerStep {
        var step = CodexAppServerStep()
        guard phase != .finished else { return step }
        let messages = framer.consume(data)
        for message in messages {
            process(message, now: now, into: &step)
            if phase == .finished {
                break
            }
        }
        return step
    }

    mutating func interrupt() -> Data? {
        guard phase == .inTurn,
              let threadID,
              let turnID,
              !threadID.isEmpty,
              !turnID.isEmpty
        else {
            return nil
        }
        phase = .finished
        pendingCompletionEvents.append(.mainCancelled)
        let id = nextID()
        return CodexAppServerCodec.encodeRequest(
            id: id,
            method: "turn/interrupt",
            params: .object([
                "threadId": .string(threadID),
                "turnId": .string(turnID)
            ])
        )
    }

    mutating func drainCompletionEvents() -> [CompletionSourceEvent] {
        let events = pendingCompletionEvents
        pendingCompletionEvents.removeAll()
        return events
    }

    private mutating func nextID() -> JSONValue {
        let value = nextClientRequestID
        nextClientRequestID += 1
        return .number(Double(value))
    }

    private mutating func process(
        _ message: CodexAppServerMessage,
        now: Date,
        into step: inout CodexAppServerStep
    ) {
        switch message {
        case .response(let id, let result):
            handleResponse(id: id, result: result, step: &step)
        case .error(let id, let code, let message):
            let _ = code
            handleResponseError(id: id, message: message, step: &step)
        case .request(let id, let method, let params):
            handleServerRequest(id: id, method: method, params: params, now: now, step: &step)
        case .notification(let method, let params):
            handleNotification(method: method, params: params, step: &step)
        }
    }

    private mutating func handleResponse(
        id: JSONValue,
        result: JSONValue,
        step: inout CodexAppServerStep
    ) {
        guard phase != .finished else { return }
        if matches(id, 0), phase == .awaitingInitialize {
            phase = .awaitingThread
            step.writes.append(
                CodexAppServerCodec.encodeNotification(method: "initialized", params: .object([:]))
            )
            let threadMethod: String
            let threadParams: JSONValue
            if let resume = validResumeID {
                threadMethod = "thread/resume"
                threadParams = .object(["threadId": .string(resume)])
            } else {
                threadMethod = "thread/start"
                threadParams = .object(["cwd": .string(connection.directory)])
            }
            step.writes.append(
                CodexAppServerCodec.encodeRequest(id: nextID(), method: threadMethod, params: threadParams)
            )
            return
        }
        if matches(id, 1), phase == .awaitingThread {
            let method = validResumeID == nil ? "thread/start" : "thread/resume"
            guard let thread = result["thread"]?.objectValue?["id"]?.stringValue,
                  !thread.isEmpty
            else {
                fail("\(method): missing thread id", step: &step)
                return
            }
            threadID = thread
            phase = .awaitingTurn
            sawTurnStarted = true
            step.events.append(.sessionStarted(sessionID: thread, model: nil))
            step.writes.append(
                CodexAppServerCodec.encodeRequest(
                    id: nextID(),
                    method: "turn/start",
                    params: turnStartParams(threadID: thread)
                )
            )
            return
        }
        if matches(id, 2), phase == .awaitingTurn {
            guard let turn = result["turn"]?.objectValue?["id"]?.stringValue,
                  !turn.isEmpty
            else {
                fail("turn/start: missing turn id", step: &step)
                return
            }
            turnID = turn
            phase = .inTurn
            pendingCompletionEvents.append(.mainRunStarted)
        }
    }

    private mutating func handleResponseError(
        id: JSONValue,
        message: String,
        step: inout CodexAppServerStep
    ) {
        guard phase != .finished else { return }
        let method: String
        if matches(id, 0), phase == .awaitingInitialize {
            method = "initialize"
        } else if matches(id, 1), phase == .awaitingThread {
            method = validResumeID == nil ? "thread/start" : "thread/resume"
        } else if matches(id, 2), phase == .awaitingTurn {
            method = "turn/start"
        } else {
            return
        }
        let detail = message.isEmpty ? "error" : message
        fail("\(method): \(detail)", step: &step)
    }

    private mutating func handleServerRequest(
        id: JSONValue,
        method: String,
        params: JSONValue?,
        now: Date,
        step: inout CodexAppServerStep
    ) {
        guard phase != .finished else { return }
        let outcome = CodexQuestionCodec.parseServerRequest(
            .request(id: id, method: method, params: params),
            now: now
        )
        switch outcome {
        case .question(let batch):
            pendingCompletionEvents.append(.questionAsked(batchID: batch.id))
            step.events.append(.questionAsked(batch))
        case .autoDecline(let requestID, let response, let notice):
            let permissionID = CodexQuestionCodec.requestIDString(requestID) ?? "codex-permission"
            pendingCompletionEvents.append(.permissionRequested(id: permissionID))
            pendingCompletionEvents.append(.permissionResolved(id: permissionID))
            step.writes.append(response)
            step.events.append(.notice(notice))
        case .invalidParams(_, let response, let notice):
            step.writes.append(response)
            step.events.append(.notice(notice))
        case .unknownMethod(_, let response, let notice):
            step.writes.append(response)
            step.events.append(.notice(notice))
        case .ignored:
            break
        }
    }

    private mutating func handleNotification(
        method: String,
        params: JSONValue?,
        step: inout CodexAppServerStep
    ) {
        guard phase != .finished else { return }
        let object = params?.objectValue
        switch method {
        case "turn/started":
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            return
        case "item/started", "item/completed":
            guard phase == .inTurn,
                  let item = object?["item"]?.objectValue
            else {
                return
            }
            handleItem(item: item, isCompleted: method == "item/completed", step: &step)
        case "item/agentMessage/delta":
            guard phase == .inTurn,
                  let delta = object?["delta"]?.stringValue,
                  !delta.isEmpty
            else {
                return
            }
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            step.events.append(.textDelta(delta))
        case "turn/completed":
            guard phase == .inTurn else { return }
            handleTurnCompleted(turn: object?["turn"]?.objectValue, step: &step)
        case "turn/failed":
            let turnMessage = object?["turn"]?.objectValue?["error"]?.objectValue?["message"]?.stringValue
            let errorMessage = object?["error"]?.objectValue?["message"]?.stringValue
            fail(nonEmpty(turnMessage) ?? nonEmpty(errorMessage) ?? "turn.failed", step: &step)
        case "error":
            let errorMessage = object?["error"]?.objectValue?["message"]?.stringValue
            let plainMessage = object?["message"]?.stringValue
            fail(nonEmpty(errorMessage) ?? nonEmpty(plainMessage) ?? "error", step: &step)
        case "serverRequest/resolved":
            guard let rawID = object?["requestId"],
                  rawID != .null,
                  let idString = CodexQuestionCodec.requestIDString(rawID)
            else {
                return
            }
            pendingCompletionEvents.append(.questionSettled(batchID: "codex:\(idString)"))
            step.events.append(.questionCancelled(requestID: idString))
        default:
            return
        }
    }

    private mutating func handleItem(
        item: [String: JSONValue],
        isCompleted: Bool,
        step: inout CodexAppServerStep
    ) {
        guard let rawType = item["type"]?.stringValue else { return }
        let normalized = rawType.replacingOccurrences(of: "_", with: "").lowercased()
        let itemID = nonEmpty(item["id"]?.stringValue)
        if normalized.contains("collab") || normalized.contains("subagent") {
            let completionID = itemID ?? "codex-subagent"
            if !isCompleted {
                if let itemID { startedItemIDs.insert(itemID) }
                pendingCompletionEvents.append(.subagentStarted(id: completionID))
            } else if let itemID, startedItemIDs.contains(itemID) {
                pendingCompletionEvents.append(.subagentFinished(id: completionID))
            } else {
                pendingCompletionEvents.append(.subagentStarted(id: completionID))
                pendingCompletionEvents.append(.subagentFinished(id: completionID))
            }
        } else {
            pendingCompletionEvents.append(.stepOrToolCompleted(id: itemID))
        }
        switch normalized {
        case "agentmessage":
            guard isCompleted,
                  let text = item["text"]?.stringValue,
                  !text.isEmpty
            else {
                return
            }
            if let itemID = item["id"]?.stringValue, !itemID.isEmpty {
                guard !completedAgentItemIDs.contains(itemID) else { return }
                completedAgentItemIDs.insert(itemID)
            }
            step.events.append(.assistantText(text))
        case "commandexecution":
            handleTool(type: "command_execution", item: item, isCompleted: isCompleted, step: &step)
        case "filechange":
            handleTool(type: "file_change", item: item, isCompleted: isCompleted, step: &step)
        case "mcptoolcall":
            handleTool(type: "mcp_tool_call", item: item, isCompleted: isCompleted, step: &step)
        case "websearch":
            handleTool(type: "web_search", item: item, isCompleted: isCompleted, step: &step)
        default:
            return
        }
    }

    private mutating func handleTool(
        type: String,
        item: [String: JSONValue],
        isCompleted: Bool,
        step: inout CodexAppServerStep
    ) {
        let summary = toolSummary(type: type, item: item)
        let itemID = item["id"]?.stringValue
        if !isCompleted {
            if let itemID, !itemID.isEmpty {
                startedItemIDs.insert(itemID)
            }
            step.events.append(.toolStarted(name: type, detail: summary))
            return
        }
        let status = toolStatus(item: item)
        if let itemID, !itemID.isEmpty, startedItemIDs.contains(itemID) {
            step.events.append(.toolFinished(name: type, status: status))
        } else {
            step.events.append(.toolStarted(name: type, detail: summary))
            step.events.append(.toolFinished(name: type, status: status))
        }
    }

    private func toolSummary(type: String, item: [String: JSONValue]) -> String? {
        if type == "command_execution" {
            return CodexToolSummary.capped(item["command"]?.stringValue ?? "")
        }
        return CodexToolSummary.itemSummary(type: type, item: item)
    }

    private func toolStatus(item: [String: JSONValue]) -> String {
        let base = nonEmpty(item["status"]?.stringValue) ?? "completed"
        if let code = item["exitCode"]?.intValue ?? item["exit_code"]?.intValue {
            return "\(base) (exit \(code))"
        }
        return base
    }

    private mutating func handleTurnCompleted(
        turn: [String: JSONValue]?,
        step: inout CodexAppServerStep
    ) {
        guard phase != .finished else { return }
        guard let turn, let status = turn["status"]?.stringValue else {
            fail("turn/completed", step: &step)
            return
        }
        switch status {
        case "completed":
            phase = .finished
            pendingCompletionEvents.append(.parentWoke)
            pendingCompletionEvents.append(.mainFinalCompleted(
                outcome: .completed,
                finalAnswerSettled: true
            ))
            step.events.append(.result(text: nil, sessionID: threadID, isError: false))
            step.terminal = .completed
        case "failed":
            let message = nonEmpty(turn["error"]?.objectValue?["message"]?.stringValue) ?? "turn.failed"
            fail(message, step: &step)
        case "interrupted":
            fail("interrupted", step: &step)
        default:
            fail("turn/completed", step: &step)
        }
    }

    private mutating func fail(_ reason: String, step: inout CodexAppServerStep) {
        phase = .finished
        pendingCompletionEvents.append(.mainFailed)
        step.events.append(.failed(reason))
        step.terminal = .failed(reason)
    }

    private func matches(_ id: JSONValue, _ expected: Int) -> Bool {
        guard case .number(let number) = id else { return false }
        return number.isFinite && number == number.rounded() && number == Double(expected)
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }

    private var validResumeID: String? {
        guard let raw = resumeSessionID else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("-"),
              !trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
        else {
            return nil
        }
        return trimmed
    }

    private func turnStartParams(threadID: String) -> JSONValue {
        var params: [String: JSONValue] = [
            "threadId": .string(threadID),
            "input": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(prompt)
                ])
            ]),
            "cwd": .string(connection.directory),
            "approvalPolicy": .string("never"),
            "sandboxPolicy": .object([
                "type": .string(connection.posture == .readOnly ? "readOnly" : "workspaceWrite")
            ])
        ]
        if let rawModel = connection.model {
            let model = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !model.isEmpty {
                params["model"] = .string(model)
            }
        }
        return .object(params)
    }
}

enum CodexServerRequestOutcome: Equatable, Sendable {
    case question(HarnessQuestionBatch)
    case autoDecline(id: JSONValue, response: Data, notice: String)
    case invalidParams(id: JSONValue, response: Data, notice: String)
    case unknownMethod(id: JSONValue, response: Data, notice: String)
    case ignored
}

enum CodexAppServerCopy {
    static let invalidRequestNoticeES = "La solicitud del servidor no es válida; se rechazó."
    static let invalidRequestNoticeEN = "The server request is invalid; it was rejected."
    static let unsupportedRequestNoticeES = "El servidor pidió una operación no compatible; se rechazó."
    static let unsupportedRequestNoticeEN = "The server requested an unsupported operation; it was rejected."
}

enum CodexQuestionCodec {
    static func parseServerRequest(
        _ message: CodexAppServerMessage,
        now: Date = Date(timeIntervalSince1970: 0)
    ) -> CodexServerRequestOutcome {
        guard case .request(let id, let method, let params) = message else {
            return .ignored
        }
        switch method {
        case "item/tool/requestUserInput":
            if let batch = parseRequestUserInput(id: id, params: params ?? .null, now: now) {
                return .question(batch)
            }
            return .invalidParams(
                id: id,
                response: CodexAppServerCodec.encodeError(
                    id: id,
                    code: CodexAppServerCodec.invalidParamsCode,
                    message: "Invalid params"
                ),
                notice: L(
                    CodexAppServerCopy.invalidRequestNoticeES,
                    CodexAppServerCopy.invalidRequestNoticeEN
                )
            )
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            return .autoDecline(
                id: id,
                response: CodexAppServerCodec.encodeResult(
                    id: id,
                    result: .object(["decision": .string("decline")])
                ),
                notice: permissionNotice
            )
        case "item/permissions/requestApproval":
            return .autoDecline(
                id: id,
                response: CodexAppServerCodec.encodeResult(
                    id: id,
                    result: .object([
                        "permissions": .object([:]),
                        "scope": .string("turn")
                    ])
                ),
                notice: permissionNotice
            )
        case "mcpServer/elicitation/request":
            return .autoDecline(
                id: id,
                response: CodexAppServerCodec.encodeResult(
                    id: id,
                    result: .object(["action": .string("decline")])
                ),
                notice: permissionNotice
            )
        default:
            return .unknownMethod(
                id: id,
                response: CodexAppServerCodec.encodeError(
                    id: id,
                    code: CodexAppServerCodec.methodNotFoundCode,
                    message: "Method not found"
                ),
                notice: L(
                    CodexAppServerCopy.unsupportedRequestNoticeES,
                    CodexAppServerCopy.unsupportedRequestNoticeEN
                )
            )
        }
    }

    static func parseRequestUserInput(
        id: JSONValue,
        params: JSONValue,
        now: Date = Date(timeIntervalSince1970: 0)
    ) -> HarnessQuestionBatch? {
        guard let requestID = requestIDString(id),
              let object = params.objectValue,
              let entries = object["questions"]?.arrayValue
        else {
            return nil
        }
        var questions: [HarnessQuestion] = []
        for entry in entries {
            guard let questionObject = entry.objectValue,
                  let questionID = questionObject["id"]?.stringValue,
                  !questionID.isEmpty,
                  let rawQuestion = questionObject["question"]?.stringValue,
                  !rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                continue
            }
            var header: String?
            if let rawHeader = questionObject["header"]?.stringValue {
                let trimmed = rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    header = trimmed
                }
            }
            let options = parseOptions(questionObject["options"])
            let isOther = strictBool(questionObject["isOther"]) ?? false
            let isSecret = strictBool(questionObject["isSecret"]) ?? false
            questions.append(HarnessQuestion(
                id: questionID,
                header: header,
                question: rawQuestion,
                options: options,
                allowsMultiple: false,
                allowsOther: isOther || options.isEmpty,
                isSecret: isSecret,
                isRequired: true
            ))
        }
        guard !questions.isEmpty else { return nil }
        return HarnessQuestionBatch(
            id: "codex:" + requestID,
            source: .codexServerRequest(
                id: id,
                threadID: object["threadId"]?.stringValue ?? "",
                turnID: object["turnId"]?.stringValue ?? "",
                itemID: object["itemId"]?.stringValue ?? ""
            ),
            questions: questions,
            message: nil,
            createdAt: now
        )
    }

    static func requestIDString(_ value: JSONValue) -> String? {
        switch value {
        case .string(let string):
            return string.isEmpty ? nil : string
        case .number(let number):
            guard let integer = CodexAppServerCodec.integralInt(value) else { return nil }
            _ = number
            return String(integer)
        default:
            return nil
        }
    }

    static func answerValue(question: HarnessQuestion, answer: HarnessQuestionAnswer?) -> String {
        guard let answer else { return "" }
        let selected = Set(answer.selectedOptionIDs)
        var labels: [String] = []
        for option in question.options where selected.contains(option.id) {
            labels.append(option.label)
        }
        let labelText = labels.joined(separator: ", ")
        let other = (answer.otherText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if other.isEmpty {
            return labelText
        }
        if labelText.isEmpty {
            return other
        }
        return labelText + ", " + other
    }

    static func encodeAnswer(batch: HarnessQuestionBatch, response: HarnessQuestionResponse) -> Data {
        guard case .codexServerRequest(let id, _, _, _) = batch.source else {
            return Data()
        }
        var answers: [String: JSONValue] = [:]
        for question in batch.questions {
            let value = answerValue(question: question, answer: response.answer(for: question.id))
            let array: [JSONValue] = value.isEmpty ? [] : [.string(value)]
            answers[question.id] = .object(["answers": .array(array)])
        }
        return CodexAppServerCodec.encodeResult(
            id: id,
            result: .object(["answers": .object(answers)])
        )
    }

    static func encodeSkip(batch: HarnessQuestionBatch) -> Data {
        guard case .codexServerRequest(let id, _, _, _) = batch.source else {
            return Data()
        }
        var answers: [String: JSONValue] = [:]
        for question in batch.questions {
            answers[question.id] = .object(["answers": .array([])])
        }
        return CodexAppServerCodec.encodeResult(
            id: id,
            result: .object(["answers": .object(answers)])
        )
    }

    private static var permissionNotice: String {
        L(
            HarnessQuestionCopy.permissionDeniedNoticeES,
            HarnessQuestionCopy.permissionDeniedNoticeEN
        )
    }

    private static func parseOptions(_ value: JSONValue?) -> [HarnessQuestionOption] {
        guard let entries = value?.arrayValue else { return [] }
        var options: [HarnessQuestionOption] = []
        for entry in entries {
            guard let object = entry.objectValue,
                  let rawLabel = object["label"]?.stringValue
            else {
                continue
            }
            let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            var description: String?
            if let rawDescription = object["description"]?.stringValue {
                let trimmed = rawDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    description = trimmed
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

    private static func strictBool(_ value: JSONValue?) -> Bool? {
        guard let value, case .bool(let flag) = value else { return nil }
        return flag
    }
}
