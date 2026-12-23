import Foundation

enum ClaudeControlRequestOutcome: Equatable, Sendable {
    case question(HarnessQuestionBatch)
    case cancel(requestID: String)
    case autoDeny(requestID: String, response: Data, notice: String)
    case ignored
}

enum HarnessQuestionCopy {
    static let secretMask = "••••"
    static let declinedMessage = "The user declined to answer."
    static let toolApprovalUnavailableMessage = "Tool approval is not available in this client."
    static let permissionDeniedNoticeES = "La aprobación de herramientas no está disponible; se denegó la petición."
    static let permissionDeniedNoticeEN = "Tool approval is not available; the request was denied."
    static let questionsUnavailableES = "Preguntas no disponibles en esta versión; usando el modo de un solo paso."
    static let questionsUnavailableEN = "Questions unavailable in this version; using one-shot mode."
    static let writeFailedES = "No se pudo enviar la respuesta. Inténtalo de nuevo."
    static let writeFailedEN = "Could not send the answer. Try again."
    static let sendFailedES = "No se pudo enviar la respuesta."
    static let sendFailedEN = "Could not send the answer."
}

enum ClaudeQuestionCodec {
    static let askUserQuestionToolName = "AskUserQuestion"

    static func parseControlRequest(
        _ value: JSONValue,
        now: Date = Date(timeIntervalSince1970: 0)
    ) -> ClaudeControlRequestOutcome {
        guard let record = value.objectValue,
              let type = record["type"]?.stringValue
        else {
            return .ignored
        }

        switch type {
        case "control_cancel_request":
            guard let requestID = requestID(from: record["request_id"]) else {
                return .ignored
            }
            return .cancel(requestID: requestID)

        case "control_request":
            guard let requestID = requestID(from: record["request_id"]),
                  let request = record["request"]?.objectValue,
                  let subtype = request["subtype"]?.stringValue
            else {
                return .ignored
            }
            guard subtype == "can_use_tool" else {
                return .ignored
            }
            guard let rawToolName = request["tool_name"]?.stringValue,
                  !rawToolName.isEmpty
            else {
                return .ignored
            }
            if rawToolName == askUserQuestionToolName {
                guard let inputValue = request["input"],
                      let input = inputValue.objectValue
                else {
                    return .ignored
                }
                let questions = parseQuestions(input["questions"])
                guard !questions.isEmpty else {
                    return .ignored
                }
                let batch = HarnessQuestionBatch(
                    id: "claude:\(requestID)",
                    source: .claudeControlRequest(requestID: requestID, originalInput: inputValue),
                    questions: questions,
                    message: nil,
                    createdAt: now
                )
                return .question(batch)
            }

            let response = encodeAutoDeny(requestID: requestID)
            let notice = L(
                HarnessQuestionCopy.permissionDeniedNoticeES,
                HarnessQuestionCopy.permissionDeniedNoticeEN
            )
            return .autoDeny(requestID: requestID, response: response, notice: notice)

        default:
            return .ignored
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

    static func encodeAllow(batch: HarnessQuestionBatch, response: HarnessQuestionResponse) -> Data {
        guard case .claudeControlRequest(let requestID, let originalInput) = batch.source,
              let originalObject = originalInput.objectValue
        else {
            return Data()
        }
        var updatedInput = originalObject
        var answers: [String: JSONValue] = [:]
        for question in batch.questions {
            let value = answerValue(question: question, answer: response.answer(for: question.id))
            answers[question.question] = .string(value)
        }
        updatedInput["answers"] = .object(answers)
        let envelope = responseEnvelope(
            requestID: requestID,
            payload: .object([
                "behavior": .string("allow"),
                "updatedInput": .object(updatedInput)
            ])
        )
        return encodedLine(envelope)
    }

    static func encodeDeny(batch: HarnessQuestionBatch) -> Data {
        guard case .claudeControlRequest(let requestID, _) = batch.source else {
            return Data()
        }
        let envelope = responseEnvelope(
            requestID: requestID,
            payload: .object([
                "behavior": .string("deny"),
                "message": .string(HarnessQuestionCopy.declinedMessage)
            ])
        )
        return encodedLine(envelope)
    }

    static func encodeAutoDeny(requestID: String) -> Data {
        let envelope = responseEnvelope(
            requestID: requestID,
            payload: .object([
                "behavior": .string("deny"),
                "message": .string(HarnessQuestionCopy.toolApprovalUnavailableMessage)
            ])
        )
        return encodedLine(envelope)
    }

    private static func parseQuestions(_ value: JSONValue?) -> [HarnessQuestion] {
        guard let entries = value?.arrayValue else { return [] }
        var questions: [HarnessQuestion] = []
        for entry in entries {
            guard let object = entry.objectValue,
                  let rawQuestion = object["question"]?.stringValue,
                  !rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                continue
            }
            let header = parseHeader(object["header"])
            let options = parseOptions(object["options"])
            let multiSelect = object["multiSelect"]?.boolValue ?? false
            questions.append(HarnessQuestion(
                id: rawQuestion,
                header: header,
                question: rawQuestion,
                options: options,
                allowsMultiple: multiSelect,
                allowsOther: true,
                isSecret: false,
                isRequired: true
            ))
        }
        return questions
    }

    private static func parseHeader(_ value: JSONValue?) -> String? {
        guard let raw = value?.stringValue else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(12))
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

    private static func requestID(from value: JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let string):
            return string.isEmpty ? nil : string
        case .number(let number):
            guard number.isFinite, number == number.rounded() else { return nil }
            let upper = 9_223_372_036_854_775_808.0
            guard number >= Double(Int.min), number < upper else { return nil }
            return String(Int(number))
        default:
            return nil
        }
    }

    private static func responseEnvelope(requestID: String, payload: JSONValue) -> JSONValue {
        .object([
            "type": .string("control_response"),
            "response": .object([
                "subtype": .string("success"),
                "request_id": .string(requestID),
                "response": payload
            ])
        ])
    }

    private static func encodedLine(_ value: JSONValue) -> Data {
        guard let data = try? JSONEncoder().encode(value) else { return Data() }
        return data + Data([0x0A])
    }
}

enum ClaudeInteractiveCommandBuilder {
    static func interactiveRun(
        connection: HarnessConnection,
        resumeSessionID: String?,
        nonce: String
    ) -> String {
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        var commandLine = "cd \(directory) && \(command) -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages"

        if let rawModel = connection.model {
            let model = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !model.isEmpty {
                commandLine += " --model \(ShellQuote.single(model))"
            }
        }
        let mode = connection.posture == .readOnly ? "plan" : "acceptEdits"
        commandLine += " --permission-mode \(mode)"

        if let rawResume = resumeSessionID {
            let resume = rawResume.trimmingCharacters(in: .whitespacesAndNewlines)
            if !resume.isEmpty, !containsControl(resume) {
                commandLine += " --resume \(ShellQuote.single(resume))"
            }
        }

        let marker = "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        return [
            "# qc:claude-interactive",
            "\(commandLine); \(marker)"
        ].joined(separator: "\n")
    }

    private static func containsControl(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }
}

enum ClaudeInteractiveInput {
    static func userMessage(prompt: String) -> Data {
        let message: JSONValue = .object([
            "type": .string("user"),
            "message": .object([
                "role": .string("user"),
                "content": .array([
                    .object([
                        "type": .string("text"),
                        "text": .string(prompt)
                    ])
                ])
            ]),
            "parent_tool_use_id": .null,
            "session_id": .string("")
        ])
        guard let data = try? JSONEncoder().encode(message) else { return Data() }
        return data + Data([0x0A])
    }
}

enum ClaudeInteractiveFallback {
    static func shouldUseOneShot(
        sawInit: Bool,
        exitCode: Int?,
        failed: Bool,
        cancelled: Bool,
        askedQuestion: Bool,
        alreadyFellBack: Bool
    ) -> Bool {
        !sawInit && !cancelled && !askedQuestion && !alreadyFellBack
    }
}
