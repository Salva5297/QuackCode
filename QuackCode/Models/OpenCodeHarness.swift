import Foundation

enum OpenCodeHarnessLimits {
    static let maxConfigFileBytes = 64 * 1024
    static let maxConfigTotalBytes = 256 * 1024
    static let maxSkillFiles = 50
}

enum OpenCodeHarness {
    /// The harness connection uses `opencode acp` (the CLI's ACP server mode)
    /// and falls back to `opencode run --format json`; the HTTP server used by
    /// the Servers section (`opencode serve`) is untouched.
    static let limitationES = "Las conversaciones usan `opencode acp`: las preguntas llegan como formularios ACP y se responden en la app. Las aprobaciones de herramientas se rechazan automáticamente (no son preguntas). Si ACP no arranca antes de `session/prompt`, se usa `opencode run --format json` como respaldo, sin tarjeta de preguntas. No se listan sesiones nativas: las sesiones del servidor OpenCode están en Servidores de OpenCode."
    static let limitationEN = "Conversations use `opencode acp`: questions arrive as ACP forms and are answered in the app. Tool approvals are rejected automatically (they are not questions). If ACP cannot start before `session/prompt`, `opencode run --format json` is used as fallback, without a question card. Native sessions are not listed: OpenCode server sessions live in OpenCode servers."
    static let headlessQuestionNoticeES = "En modo headless `opencode run` no muestra preguntas en la app."
    static let headlessQuestionNoticeEN = "In headless mode `opencode run` does not show questions in the app."
}

enum OpenCodePromptError: Error, Equatable, Sendable, LocalizedError {
    case promptStartsWithDash

    var message: String {
        L("El mensaje no puede empezar por «-».", "The message cannot start with “-”.")
    }

    var errorDescription: String? { message }
}

struct OpenCodeConfigRecord: Equatable, Sendable {
    enum Scope: String, Equatable, Sendable {
        case project
        case user
    }

    let scope: Scope
    let label: String
    let content: String
    let declaredBytes: Int?
}

struct OpenCodeConfigBundle: Equatable, Sendable {
    let records: [OpenCodeConfigRecord]
    let presentInstructions: [String]
}

enum OpenCodeHarnessCommandBuilder {
    static let configTimeout: TimeInterval = 20

    static func config(directory: String, nonce: String) -> String {
        let quotedDirectory = ShellQuote.single(directory)
        let lines = [
            "# qc:opencode-config",
            "dir=\(quotedDirectory)",
            "budget=262144",
            "if [ -f \"$dir/AGENTS.md\" ]; then printf 'CONFIG_PRESENT project AGENTS.md\\n'; fi",
            "emit_file() {",
            "  scope=\"$1\"",
            "  label=\"$2\"",
            "  file=\"$3\"",
            "  [ -f \"$file\" ] || return 0",
            "  raw=$(wc -c < \"$file\" 2>/dev/null | tr -d ' ')",
            "  [ -n \"$raw\" ] || return 0",
            "  size=\"$raw\"",
            "  [ \"$size\" -gt 65536 ] && size=65536",
            "  [ \"$size\" -gt \"$budget\" ] && return 0",
            "  printf 'CONFIG_FILE %s %s %s\\n' \"$scope\" \"$size\" \"$label\"",
            "  head -c \"$size\" \"$file\"",
            "  printf '\\nCONFIG_END \(nonce) %s %s\\n' \"$scope\" \"$label\"",
            "  budget=$((budget - size))",
            "}",
            "config_home=\"${XDG_CONFIG_HOME:-$HOME/.config}\"",
            "emit_file project \"opencode.json\" \"$dir/opencode.json\"",
            "emit_file project \"opencode.jsonc\" \"$dir/opencode.jsonc\"",
            "emit_file user \"~/.config/opencode/opencode.json\" \"$config_home/opencode/opencode.json\"",
            "emit_file user \"~/.config/opencode/opencode.jsonc\" \"$config_home/opencode/opencode.jsonc\"",
            "count=0",
            "for f in \"$dir\"/.agents/skills/*/SKILL.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  emit_file project \".agents/skills/$(basename \"$(dirname \"$f\")\")/SKILL.md\" \"$f\"",
            "done",
            "count=0",
            "for f in \"$config_home\"/opencode/skills/*/SKILL.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  emit_file user \"~/.config/opencode/skills/$(basename \"$(dirname \"$f\")\")/SKILL.md\" \"$f\"",
            "done",
            "count=0",
            "for f in $HOME/.agents/skills/*/SKILL.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  emit_file user \"~/.agents/skills/$(basename \"$(dirname \"$f\")\")/SKILL.md\" \"$f\"",
            "done",
            "printf '\\n__QC_DONE_\(nonce) 0\\n'"
        ]
        return lines.joined(separator: "\n")
    }

    static func check(connection: HarnessConnection, nonce: String) -> String {
        HarnessCommandBuilder.check(
            kind: .openCode,
            command: connection.command,
            directory: connection.directory,
            nonce: nonce
        )
    }

    static func validatePrompt(_ prompt: String) -> OpenCodePromptError? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("-") {
            return .promptStartsWithDash
        }
        return nil
    }

    /// ACP server mode of the OpenCode CLI (`opencode acp`).
    static func acp(connection: HarnessConnection, nonce: String) -> String {
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        return [
            "# qc:opencode-acp",
            "cd \(directory) && \(command) acp; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ].joined(separator: "\n")
    }

    static func run(prompt: String, connection: HarnessConnection, nonce: String) -> Result<String, OpenCodePromptError> {
        if let error = validatePrompt(prompt) {
            return .failure(error)
        }
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        var commandLine = "cd \(directory) && \(command) run --format json"

        if let rawModel = connection.model {
            let model = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !model.isEmpty {
                commandLine += " --model \(ShellQuote.single(model))"
            }
        }

        commandLine += " \(ShellQuote.single(prompt))"
        let marker = "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        return .success(["# qc:opencode-run", commandLine, marker].joined(separator: "\n"))
    }
}

enum OpenCodeConfigParser {
    static func parseRecords(output: String, nonce: String) -> OpenCodeConfigBundle {
        let lines = output.components(separatedBy: "\n")
        var records: [OpenCodeConfigRecord] = []
        var presentInstructions: [String] = []
        var totalBytes = 0
        var index = 0
        let endPrefix = "CONFIG_END \(nonce) "

        while index < lines.count {
            let line = lines[index].hasSuffix("\r") ? String(lines[index].dropLast()) : lines[index]

            if line.hasPrefix("CONFIG_PRESENT ") {
                let parts = String(line.dropFirst("CONFIG_PRESENT ".count))
                    .split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                    .map(String.init)
                if parts.count == 2, parts[0] == "project", parts[1] == "AGENTS.md",
                   !presentInstructions.contains("AGENTS.md")
                {
                    presentInstructions.append("AGENTS.md")
                }
                index += 1
                continue
            }

            guard line.hasPrefix("CONFIG_FILE ") else {
                index += 1
                continue
            }

            let rest = String(line.dropFirst("CONFIG_FILE ".count))
            guard let scopeEnd = rest.firstIndex(of: " ") else {
                index += 1
                continue
            }
            let scopeText = String(rest[..<scopeEnd])
            let afterScope = rest[rest.index(after: scopeEnd)...]
            guard let bytesEnd = afterScope.firstIndex(of: " ") else {
                index += 1
                continue
            }
            let bytesText = String(afterScope[..<bytesEnd])
            let label = String(afterScope[afterScope.index(after: bytesEnd)...])
            guard let scope = OpenCodeConfigRecord.Scope(rawValue: scopeText),
                  let declared = Int(bytesText),
                  !label.isEmpty
            else {
                index += 1
                continue
            }

            let endLine = endPrefix + scope.rawValue + " " + label
            var contentLines: [String] = []
            var scan = index + 1
            var foundEnd = false
            while scan < lines.count {
                let candidate = lines[scan].hasSuffix("\r") ? String(lines[scan].dropLast()) : lines[scan]
                if candidate == endLine {
                    foundEnd = true
                    break
                }
                contentLines.append(candidate)
                scan += 1
            }
            guard foundEnd else {
                index += 1
                continue
            }

            let joined = contentLines.joined(separator: "\n")
            let bytes = Array(joined.utf8.prefix(OpenCodeHarnessLimits.maxConfigFileBytes))
            let content = String(decoding: bytes, as: UTF8.self)
            if totalBytes + content.utf8.count > OpenCodeHarnessLimits.maxConfigTotalBytes {
                break
            }
            totalBytes += content.utf8.count
            records.append(OpenCodeConfigRecord(
                scope: scope,
                label: label,
                content: content,
                declaredBytes: declared
            ))
            index = scan + 1
        }

        return OpenCodeConfigBundle(records: records, presentInstructions: presentInstructions)
    }

    static func inventory(output: String, nonce: String) -> [HarnessConfigItem] {
        inventory(parseRecords(output: output, nonce: nonce))
    }

    static func inventory(_ bundle: OpenCodeConfigBundle) -> [HarnessConfigItem] {
        var items: [HarnessConfigItem] = []
        for record in bundle.records {
            let scope = record.scope.rawValue
            if isConfigLabel(record.label) {
                items.append(contentsOf: parseConfig(record.content, label: record.label, scope: scope))
            } else if isSkillLabel(record.label) {
                items.append(parseSkill(record.content, label: record.label, scope: scope))
            }
        }
        for label in bundle.presentInstructions where label == "AGENTS.md" {
            items.append(HarnessConfigItem(
                id: "instructions:AGENTS.md",
                category: .instructions,
                name: "AGENTS.md",
                detail: L("archivo de instrucciones presente", "instructions file present"),
                path: "AGENTS.md",
                scope: "project"
            ))
        }
        return items.sorted(by: itemOrder)
    }

    /// Reads `model` and the `mcp` map of `opencode.json`. It shows names and
    /// transports only: headers, environment and tokens never leave the file.
    static func parseConfig(_ content: String, label: String, scope: String) -> [HarnessConfigItem] {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        guard let root = parseJSONObject(trimmed) else {
            return [mutedItem(label: label, scope: scope)]
        }
        var items: [HarnessConfigItem] = []

        if let model = nonEmpty(root["model"]?.stringValue) {
            items.append(HarnessConfigItem(
                id: "settings:\(scope):\(label):model",
                category: .settings,
                name: "model",
                detail: model,
                path: label,
                scope: scope
            ))
        }

        let serverMap = root["mcp"]?.objectValue ?? root["mcpServers"]?.objectValue ?? [:]
        for name in serverMap.keys.sorted() {
            guard let server = serverMap[name]?.objectValue else { continue }
            let detail: String
            if server["command"] != nil {
                detail = "stdio"
            } else if let urlRaw = nonEmpty(server["url"]?.stringValue)
                ?? nonEmpty(server["serverUrl"]?.stringValue)
            {
                let rawType = nonEmpty(server["type"]?.stringValue)?.lowercased() ?? ""
                let transport = rawType == "sse" ? "sse" : "http"
                let host = URLComponents(string: urlRaw)?.host?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                detail = host.isEmpty ? transport : "\(transport) · \(host)"
            } else {
                detail = L("tipo no válido", "invalid type")
            }
            items.append(HarnessConfigItem(
                id: "mcp:\(scope):\(name)",
                category: .mcp,
                name: name,
                detail: detail,
                path: label,
                scope: scope
            ))
        }
        return items
    }

    static func parseSkill(_ content: String, label: String, scope: String) -> HarnessConfigItem {
        let folder = skillFolder(label)
        let frontmatter = parseFrontmatter(content)
        let rawName = frontmatter["name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = rawName.isEmpty ? folder : rawName
        let rawDescription = frontmatter["description"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let detail = rawDescription.isEmpty ? nil : rawDescription
        return HarnessConfigItem(
            id: "skill:\(scope):\(label)",
            category: .skills,
            name: name,
            detail: detail,
            path: label,
            scope: scope
        )
    }

    private static func parseJSONObject(_ content: String) -> [String: JSONValue]? {
        if let value = JSONValue.parse(Data(content.utf8)), value.objectValue != nil {
            return value.objectValue
        }
        let stripped = stripJSONCComments(content)
        return JSONValue.parse(Data(stripped.utf8))?.objectValue
    }

    /// Strips `//` and `/* … */` comments outside strings and trailing commas
    /// before `}` or `]`, so a real `opencode.jsonc` parses like JSON.
    private static func stripJSONCComments(_ content: String) -> String {
        let characters = Array(content)
        var withoutComments = ""
        withoutComments.reserveCapacity(characters.count)
        var index = 0
        var inString = false
        var escaped = false
        while index < characters.count {
            let character = characters[index]
            if inString {
                withoutComments.append(character)
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                index += 1
                continue
            }
            if character == "\"" {
                inString = true
                withoutComments.append(character)
                index += 1
                continue
            }
            if character == "/", index + 1 < characters.count, characters[index + 1] == "/" {
                index += 2
                while index < characters.count, characters[index] != "\n" {
                    index += 1
                }
                continue
            }
            if character == "/", index + 1 < characters.count, characters[index + 1] == "*" {
                index += 2
                while index + 1 < characters.count,
                      !(characters[index] == "*" && characters[index + 1] == "/")
                {
                    index += 1
                }
                index = index + 1 < characters.count ? index + 2 : characters.count
                withoutComments.append(" ")
                continue
            }
            withoutComments.append(character)
            index += 1
        }
        return removeTrailingCommas(withoutComments)
    }

    private static func removeTrailingCommas(_ content: String) -> String {
        let characters = Array(content)
        var result = ""
        result.reserveCapacity(characters.count)
        var index = 0
        var inString = false
        var escaped = false
        while index < characters.count {
            let character = characters[index]
            if inString {
                result.append(character)
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                index += 1
                continue
            }
            if character == "\"" {
                inString = true
                result.append(character)
                index += 1
                continue
            }
            if character == "," {
                var lookahead = index + 1
                while lookahead < characters.count, characters[lookahead].isWhitespace {
                    lookahead += 1
                }
                if lookahead < characters.count,
                   characters[lookahead] == "}" || characters[lookahead] == "]"
                {
                    index += 1
                    continue
                }
            }
            result.append(character)
            index += 1
        }
        return result
    }

    private static func mutedItem(label: String, scope: String) -> HarnessConfigItem {
        HarnessConfigItem(
            id: "settings:\(scope):\(label):unparsed",
            category: .settings,
            name: L("Configuración (ilegible)", "Configuration (unreadable)"),
            detail: nil,
            path: label,
            scope: scope
        )
    }

    private static func isConfigLabel(_ label: String) -> Bool {
        let lower = label.lowercased()
        return lower == "opencode.json"
            || lower == "opencode.jsonc"
            || lower == "~/.config/opencode/opencode.json"
            || lower == "~/.config/opencode/opencode.jsonc"
    }

    private static func isSkillLabel(_ label: String) -> Bool {
        label.contains("/skills/") && label.hasSuffix("/SKILL.md")
    }

    private static func skillFolder(_ label: String) -> String {
        let components = label.split(separator: "/")
        guard components.count >= 2 else { return label }
        return String(components[components.count - 2])
    }

    private static func parseFrontmatter(_ content: String) -> [String: String] {
        let lines = content.components(separatedBy: "\n")
        guard let first = lines.first?.trimmingCharacters(in: .whitespaces),
              first == "---"
        else {
            return [:]
        }
        var result: [String: String] = [:]
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" { break }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            var value = String(trimmed[trimmed.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private static func itemOrder(_ lhs: HarnessConfigItem, _ rhs: HarnessConfigItem) -> Bool {
        let left = (categoryRank(lhs.category), lhs.id)
        let right = (categoryRank(rhs.category), rhs.id)
        return left < right
    }

    private static func categoryRank(_ category: HarnessConfigCategory) -> Int {
        switch category {
        case .instructions: return 0
        case .settings: return 1
        case .hooks: return 2
        case .mcp: return 3
        case .agents: return 4
        case .skills: return 5
        case .other: return 6
        }
    }
}

/// Decoder for the OpenCode CLI's `run --format json` events
/// (`step_start`, `text`, `tool_use`, `step_finish`, `error`). Non-JSON
/// output from older CLI versions is accepted as plain text, like the
/// Antigravity headless decoder.
struct OpenCodeStreamDecoder {
    private var buffer = Data()
    private var plainLines: [String] = []
    private var streamedText = ""
    private var sawStructuredRecord = false
    private var sawJsonAttempt = false
    private var sawFailure = false
    private var sawUsage = false
    private var sawRunStarted = false
    private var streamedTools: Set<String> = []
    private var pendingCompletionEvents: [CompletionSourceEvent] = []
    private(set) var sessionID: String?
    private(set) var malformedLineCount = 0
    private(set) var isFinished = false
    private(set) var sawResult = false
    private var sawSuccessResult = false

    init() {}

    mutating func drainCompletionEvents() -> [CompletionSourceEvent] {
        let events = pendingCompletionEvents
        pendingCompletionEvents.removeAll()
        return events
    }

    mutating func consume(_ data: Data) -> [HarnessStreamEvent] {
        guard !isFinished, !data.isEmpty else { return [] }
        buffer.append(data)
        let bytes = [UInt8](buffer)
        var events: [HarnessStreamEvent] = []
        var cursor = 0
        while cursor < bytes.count {
            guard let newlineIndex = bytes[cursor...].firstIndex(of: 10) else { break }
            var contentEnd = newlineIndex
            if contentEnd > cursor, bytes[contentEnd - 1] == 13 {
                contentEnd -= 1
            }
            let line = String(decoding: bytes[cursor..<contentEnd], as: UTF8.self)
            events.append(contentsOf: processLine(line))
            cursor = newlineIndex + 1
        }
        if cursor > 0 {
            buffer = cursor < bytes.count ? Data(bytes[cursor...]) : Data()
        }
        return events
    }

    mutating func finish(exitCode: Int?, cancelled: Bool = false) -> [HarnessStreamEvent] {
        guard !isFinished else { return [] }
        isFinished = true

        var trailingEvents: [HarnessStreamEvent] = []
        if !buffer.isEmpty {
            var line = String(decoding: buffer, as: UTF8.self)
            if line.hasSuffix("\r") { line.removeLast() }
            buffer.removeAll(keepingCapacity: false)
            trailingEvents = processLine(line)
        }

        var suffix: [HarnessStreamEvent] = []
        if cancelled {
            suffix = [.failed("cancelled")]
        } else if let exitCode, exitCode != 0 {
            suffix = [.failed("exit(\(exitCode))")]
        } else if sawFailure {
            suffix = []
        } else if !sawResult {
            if sawStructuredRecord {
                suffix = [.failed("missing-result")]
            } else if sawJsonAttempt {
                suffix = [.failed("malformed")]
            } else {
                let plain = plainLines.joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if plain.isEmpty {
                    suffix = [.failed("empty-output")]
                } else {
                    suffix = [.textDelta(plain), .result(text: plain, sessionID: sessionID, isError: false)]
                }
            }
        }

        if cancelled {
            pendingCompletionEvents.append(.mainCancelled)
        } else if exitCode == nil || (exitCode ?? 0) != 0 {
            pendingCompletionEvents.append(.mainFailed)
        } else if sawFailure {
            pendingCompletionEvents.append(.mainFailed)
        } else if sawResult {
            if sawSuccessResult {
                pendingCompletionEvents.append(.mainFinalCompleted(
                    outcome: .completed,
                    finalAnswerSettled: true
                ))
            } else {
                pendingCompletionEvents.append(.mainFailed)
            }
        } else if sawStructuredRecord || sawJsonAttempt {
            pendingCompletionEvents.append(.mainFailed)
        } else {
            let plain = plainLines.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if plain.isEmpty {
                pendingCompletionEvents.append(.mainFailed)
            } else {
                pendingCompletionEvents.append(.mainFinalCompleted(
                    outcome: .completed,
                    finalAnswerSettled: true
                ))
            }
        }
        return trailingEvents + suffix
    }

    private mutating func processLine(_ line: String) -> [HarnessStreamEvent] {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if !sawStructuredRecord && !sawJsonAttempt {
                plainLines.append(line)
            }
            return []
        }

        guard let value = JSONValue.parse(Data(line.utf8)) else {
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                sawJsonAttempt = true
                malformedLineCount += 1
            } else if sawStructuredRecord || sawJsonAttempt {
                malformedLineCount += 1
            } else {
                plainLines.append(line)
            }
            return []
        }

        guard let record = value.objectValue else {
            sawJsonAttempt = true
            malformedLineCount += 1
            return []
        }

        if let type = record["type"]?.stringValue {
            sawStructuredRecord = true
            plainLines.removeAll(keepingCapacity: false)
            return processRecord(type: type, record: record)
        }

        // Tolerate records that are only a `part` object (`{"part":{...}}`).
        if let part = record["part"]?.objectValue,
           let partType = part["type"]?.stringValue
        {
            sawStructuredRecord = true
            plainLines.removeAll(keepingCapacity: false)
            return processRecord(type: partType, record: record)
        }

        sawStructuredRecord = true
        plainLines.removeAll(keepingCapacity: false)
        return []
    }

    private mutating func processRecord(type: String, record: [String: JSONValue]) -> [HarnessStreamEvent] {
        let part = record["part"]?.objectValue
        switch type {
        case "step_start", "step-start":
            if !sawRunStarted {
                sawRunStarted = true
                pendingCompletionEvents.append(.mainRunStarted)
            }
            var events: [HarnessStreamEvent] = []
            let id = nonEmpty(record["sessionID"]?.stringValue) ?? nonEmpty(part?["sessionID"]?.stringValue) ?? nonEmpty(record["sessionId"]?.stringValue)
            if let id, sessionID == nil {
                sessionID = id
                events.append(.sessionStarted(sessionID: id, model: nil))
            }
            return events
        case "text":
            guard let text = part?["text"]?.stringValue ?? record["text"]?.stringValue, !text.isEmpty else {
                return []
            }
            streamedText += text
            return [.textDelta(text)]
        case "tool_use", "tool":
            return processTool(part: part, record: record)
        case "step_finish", "step-finish":
            var events: [HarnessStreamEvent] = []
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            if let tokens = part?["tokens"]?.objectValue,
               let usage = tokenUsage(from: tokens),
               !sawUsage
            {
                sawUsage = true
                events.append(.usage(usage))
            }
            let reason = nonEmpty(part?["reason"]?.stringValue) ?? nonEmpty(record["reason"]?.stringValue)
            if reason == "stop", !sawResult {
                sawResult = true
                sawSuccessResult = true
                events.append(.result(text: nil, sessionID: sessionID, isError: false))
            }
            return events
        case "result":
            guard !sawResult else { return [] }
            sawResult = true
            if let isError = record["is_error"]?.boolValue, isError {
                sawFailure = true
                sawSuccessResult = false
                return [.failed(cleanedError(record["error"]?.stringValue ?? "") ?? "error")]
            }
            sawSuccessResult = true
            var events: [HarnessStreamEvent] = []
            if let text = resultText(record), !text.isEmpty, text != streamedText {
                events.append(.assistantText(text))
            }
            events.append(.result(text: nil, sessionID: sessionID, isError: false))
            return events
        case "error":
            sawFailure = true
            let message = errorMessage(record) ?? "error"
            return [.failed(message)]
        default:
            return []
        }
    }

    private mutating func processTool(
        part: [String: JSONValue]?,
        record: [String: JSONValue]
    ) -> [HarnessStreamEvent] {
        let name = nonEmpty(part?["tool"]?.stringValue)
            ?? nonEmpty(part?["name"]?.stringValue)
            ?? nonEmpty(record["tool"]?.stringValue)
            ?? nonEmpty(record["name"]?.stringValue)
            ?? "tool"
        let callID = nonEmpty(part?["callID"]?.stringValue) ?? nonEmpty(part?["id"]?.stringValue) ?? name
        let state = part?["state"]?.objectValue ?? record["state"]?.objectValue
        let detail = toolDetail(state: state, part: part)
        var events: [HarnessStreamEvent] = []
        if streamedTools.insert(callID).inserted {
            events.append(.toolStarted(name: name, detail: detail))
        }
        let status = nonEmpty(state?["status"]?.stringValue) ?? nonEmpty(part?["status"]?.stringValue)
        if status == "completed" || status == "error" {
            events.append(.toolFinished(name: name, status: status == "completed" ? "completed" : "error"))
        }
        return events
    }

    private func toolDetail(state: [String: JSONValue]?, part: [String: JSONValue]?) -> String? {
        let input = state?["input"]?.objectValue
        let raw = nonEmpty(input?["command"]?.stringValue)
            ?? nonEmpty(input?["filePath"]?.stringValue)
            ?? nonEmpty(input?["path"]?.stringValue)
            ?? nonEmpty(part?["title"]?.stringValue)
        guard let raw else { return nil }
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return collapsed.count > 80 ? String(collapsed.prefix(80)) : collapsed
    }

    private func resultText(_ record: [String: JSONValue]) -> String? {
        if let text = record["result"]?.stringValue { return text }
        if let object = record["result"]?.objectValue {
            return object["result"]?.stringValue
                ?? object["text"]?.stringValue
                ?? object["response"]?.stringValue
        }
        return nonEmpty(record["text"]?.stringValue)
    }

    private func errorMessage(_ record: [String: JSONValue]) -> String? {
        if let raw = record["message"]?.stringValue {
            return cleanedError(raw)
        }
        guard let error = record["error"] else { return nil }
        if let raw = error.stringValue { return cleanedError(raw) }
        if let object = error.objectValue {
            if let data = object["data"]?.objectValue, let raw = data["message"]?.stringValue {
                return cleanedError(raw)
            }
            if let raw = object["message"]?.stringValue { return cleanedError(raw) }
            if let raw = object["name"]?.stringValue { return cleanedError(raw) }
        }
        return nil
    }

    private func tokenUsage(from usage: [String: JSONValue]) -> HarnessTokenUsage? {
        let input = usage["input"]?.intValue ?? usage["input_tokens"]?.intValue
        let output = usage["output"]?.intValue ?? usage["output_tokens"]?.intValue
        let reasoning = usage["reasoning"]?.intValue
        let cached = usage["cache"]?.objectValue?["read"]?.intValue
            ?? usage["cache_read_tokens"]?.intValue
        guard input != nil || output != nil || cached != nil || reasoning != nil else {
            return nil
        }
        return HarnessTokenUsage(
            input: input,
            output: output,
            cached: cached,
            reasoning: reasoning
        )
    }

    private func cleanedError(_ raw: String) -> String? {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        if collapsed.count > 200 {
            return String(collapsed.prefix(200))
        }
        return collapsed
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }
}
