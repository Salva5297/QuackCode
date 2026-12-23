import Foundation

enum AntigravityHarnessLimits {
    static let maxConfigFileBytes = 64 * 1024
    static let maxConfigTotalBytes = 256 * 1024
    static let maxSkillFiles = 50
}

struct AntigravityCapabilities: Equatable, Sendable {
    let supportsNativeSessions: Bool
    let supportsStructuredStream: Bool
    let supportsConfigInventory: Bool
    let supportsHeadlessPrompt: Bool
    let supportsResume: Bool
    let supportsQuestions: Bool
    let supportsMultiSelectQuestions: Bool
}

enum AntigravityHarness {
    static let capabilities = AntigravityCapabilities(
        supportsNativeSessions: false,
        supportsStructuredStream: true,
        supportsConfigInventory: true,
        supportsHeadlessPrompt: true,
        supportsResume: false,
        supportsQuestions: true,
        supportsMultiSelectQuestions: true
    )
    static let limitationES = "Las conversaciones usan `agy acp`: las preguntas llegan como formularios ACP y se responden en la app. Las aprobaciones de herramientas se rechazan automáticamente (no son preguntas). `agy -p` no puede responder `ask_question`. No se listan sesiones nativas."
    static let limitationEN = "Conversations use `agy acp`: questions arrive as ACP forms and are answered in the app. Tool approvals are rejected automatically (they are not questions). `agy -p` cannot answer `ask_question`. Native sessions are not listed."
    static let headlessQuestionNoticeES = "En modo headless `agy` no puede responder `ask_question` (se descarta sola)."
    static let headlessQuestionNoticeEN = "In headless mode `agy` cannot answer `ask_question` (it dismisses it on its own)."
}

enum AntigravityPromptError: Error, Equatable, Sendable, LocalizedError {
    case promptStartsWithDash

    var message: String {
        L("El mensaje no puede empezar por «-».", "The message cannot start with “-”.")
    }

    var errorDescription: String? { message }
}

struct AntigravityConfigRecord: Equatable, Sendable {
    enum Scope: String, Equatable, Sendable {
        case project
        case user
    }

    let scope: Scope
    let label: String
    let content: String
    let declaredBytes: Int?
}

struct AntigravityConfigBundle: Equatable, Sendable {
    let records: [AntigravityConfigRecord]
    let presentInstructions: [String]
}

enum AntigravityHarnessCommandBuilder {
    static let configTimeout: TimeInterval = 20

    static func config(directory: String, nonce: String) -> String {
        let quotedDirectory = ShellQuote.single(directory)
        let lines = [
            "# qc:antigravity-config",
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
            "emit_file project \".agents/hooks.json\" \"$dir/.agents/hooks.json\"",
            "emit_file project \"mcp_config.json\" \"$dir/mcp_config.json\"",
            "emit_file user \"~/.gemini/config/hooks.json\" \"$HOME/.gemini/config/hooks.json\"",
            "emit_file user \"~/.gemini/config/mcp_config.json\" \"$HOME/.gemini/config/mcp_config.json\"",
            "count=0",
            "for f in \"$dir\"/.agents/skills/*/SKILL.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  emit_file project \".agents/skills/$(basename \"$(dirname \"$f\")\")/SKILL.md\" \"$f\"",
            "done",
            "count=0",
            "for f in $HOME/.gemini/config/skills/*/SKILL.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  emit_file user \"~/.gemini/config/skills/$(basename \"$(dirname \"$f\")\")/SKILL.md\" \"$f\"",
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
            kind: .antigravity,
            command: connection.command,
            directory: connection.directory,
            nonce: nonce
        )
    }

    static func validatePrompt(_ prompt: String) -> AntigravityPromptError? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("-") {
            return .promptStartsWithDash
        }
        return nil
    }

    static func acp(connection: HarnessConnection, nonce: String) -> String {
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        return [
            "# qc:antigravity-acp",
            "cd \(directory) && \(command) acp; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ].joined(separator: "\n")
    }

    static func run(prompt: String, connection: HarnessConnection, nonce: String) -> Result<String, AntigravityPromptError> {
        if let error = validatePrompt(prompt) {
            return .failure(error)
        }
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        let mode = connection.posture == .readOnly ? "plan" : "accept-edits"
        var commandLine = "cd \(directory) && \(command) -p \(ShellQuote.single(prompt)) --mode \(mode)"

        if let rawModel = connection.model {
            let model = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !model.isEmpty {
                commandLine += " --model \(ShellQuote.single(model))"
            }
        }

        commandLine += " --output-format stream-json"
        let marker = "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        return .success(["# qc:antigravity-run", commandLine, marker].joined(separator: "\n"))
    }
}

enum AntigravityConfigParser {
    static func parseRecords(output: String, nonce: String) -> AntigravityConfigBundle {
        let lines = output.components(separatedBy: "\n")
        var records: [AntigravityConfigRecord] = []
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
            guard let scope = AntigravityConfigRecord.Scope(rawValue: scopeText),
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
            let bytes = Array(joined.utf8.prefix(AntigravityHarnessLimits.maxConfigFileBytes))
            let content = String(decoding: bytes, as: UTF8.self)
            if totalBytes + content.utf8.count > AntigravityHarnessLimits.maxConfigTotalBytes {
                break
            }
            totalBytes += content.utf8.count
            records.append(AntigravityConfigRecord(
                scope: scope,
                label: label,
                content: content,
                declaredBytes: declared
            ))
            index = scan + 1
        }

        return AntigravityConfigBundle(records: records, presentInstructions: presentInstructions)
    }

    static func inventory(output: String, nonce: String) -> [HarnessConfigItem] {
        inventory(parseRecords(output: output, nonce: nonce))
    }

    static func inventory(_ bundle: AntigravityConfigBundle) -> [HarnessConfigItem] {
        var items: [HarnessConfigItem] = []
        for record in bundle.records {
            let scope = record.scope.rawValue
            if record.label == ".agents/hooks.json" || record.label == "~/.gemini/config/hooks.json" {
                items.append(contentsOf: parseHooks(record.content, label: record.label, scope: scope))
            } else if record.label == "mcp_config.json" || record.label == "~/.gemini/config/mcp_config.json" {
                items.append(contentsOf: parseMCP(record.content, label: record.label, scope: scope))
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

    static func parseHooks(_ content: String, label: String, scope: String) -> [HarnessConfigItem] {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        guard let value = JSONValue.parse(Data(content.utf8)),
              let root = value.objectValue
        else {
            return [mutedHooksItem(label: label, scope: scope)]
        }
        if root.isEmpty { return [] }

        var items: [HarnessConfigItem] = []
        for name in root.keys.sorted() {
            guard let entryValue = root[name] else { continue }
            let enabled: Bool
            let events: [String]
            let count: Int
            let types: [String]

            if let object = entryValue.objectValue {
                enabled = object["enabled"]?.boolValue ?? true
                let eventKeys = object.keys.sorted().filter { key in
                    key != "enabled" && object[key]?.arrayValue != nil
                }
                events = eventKeys
                var total = 0
                var typeSet = Set<String>()
                for key in eventKeys {
                    guard let array = object[key]?.arrayValue else { continue }
                    let stats = handlerStats(array)
                    total += stats.count
                    typeSet.formUnion(stats.types)
                }
                count = total
                types = typeSet.sorted()
            } else if let array = entryValue.arrayValue {
                enabled = true
                events = []
                let stats = handlerStats(array)
                count = stats.count
                types = stats.types
            } else {
                continue
            }

            let eventsPart = events.isEmpty
                ? L("sin eventos", "no events")
                : events.joined(separator: ", ")
            let handlerBase = count == 1
                ? L("1 manejador", "1 handler")
                : L("\(count) manejadores", "\(count) handlers")
            let typesPart = types.isEmpty ? "" : " (\(types.joined(separator: ", ")))"
            var parts = [eventsPart, handlerBase + typesPart]
            if !enabled {
                parts.append(L("desactivado", "disabled"))
            }
            items.append(HarnessConfigItem(
                id: "hook:\(scope):\(name)",
                category: .hooks,
                name: name,
                detail: parts.joined(separator: " · "),
                path: label,
                scope: scope
            ))
        }

        if items.isEmpty {
            return [mutedHooksItem(label: label, scope: scope)]
        }
        return items
    }

    static func parseMCP(_ content: String, label: String, scope: String) -> [HarnessConfigItem] {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        guard let value = JSONValue.parse(Data(content.utf8)),
              let root = value.objectValue
        else {
            return [mutedMCPItem(label: label, scope: scope)]
        }

        let serverMap: [String: JSONValue]
        if let serversValue = root["mcpServers"] {
            guard let servers = serversValue.objectValue else {
                return [mutedMCPItem(label: label, scope: scope)]
            }
            serverMap = servers
        } else {
            serverMap = root
        }
        if serverMap.isEmpty { return [] }

        var items: [HarnessConfigItem] = []
        for name in serverMap.keys.sorted() {
            guard let server = serverMap[name]?.objectValue else { continue }
            let command = server["command"]?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let detail: String
            if !command.isEmpty {
                detail = "stdio"
            } else if let urlRaw = firstNonEmptyString(server["serverUrl"]) ?? firstNonEmptyString(server["url"]) {
                let rawType = server["type"]?.stringValue?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased() ?? ""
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
        if items.isEmpty {
            return [mutedMCPItem(label: label, scope: scope)]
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

    private static func mutedHooksItem(label: String, scope: String) -> HarnessConfigItem {
        HarnessConfigItem(
            id: "hook:\(scope):\(label):unparsed",
            category: .hooks,
            name: L("Hooks (ilegible)", "Hooks (unreadable)"),
            detail: nil,
            path: label,
            scope: scope
        )
    }

    private static func mutedMCPItem(label: String, scope: String) -> HarnessConfigItem {
        HarnessConfigItem(
            id: "mcp:\(scope):\(label):unparsed",
            category: .mcp,
            name: L("MCP (ilegible)", "MCP (unreadable)"),
            detail: nil,
            path: label,
            scope: scope
        )
    }

    private static func handlerStats(_ array: [JSONValue]) -> (count: Int, types: [String]) {
        var count = 0
        var types = Set<String>()
        for element in array {
            guard let object = element.objectValue else { continue }
            if let hooks = object["hooks"]?.arrayValue {
                for hookValue in hooks {
                    guard let hook = hookValue.objectValue else { continue }
                    count += 1
                    if let type = hook["type"]?.stringValue?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                       !type.isEmpty
                    {
                        types.insert(type)
                    }
                }
            } else if let type = object["type"]?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !type.isEmpty
            {
                count += 1
                types.insert(type)
            }
        }
        return (count, types.sorted())
    }

    private static func isSkillLabel(_ label: String) -> Bool {
        guard label.hasSuffix("/SKILL.md") else { return false }
        return label.hasPrefix(".agents/skills/")
            || label.hasPrefix("~/.gemini/config/skills/")
            || label.hasPrefix("~/.agents/skills/")
    }

    private static func skillFolder(_ label: String) -> String {
        let parts = label.components(separatedBy: "/")
        if parts.count >= 2, parts.last == "SKILL.md" {
            return parts[parts.count - 2]
        }
        let last = (label as NSString).lastPathComponent
        return last.isEmpty ? label : last
    }

    private static func firstNonEmptyString(_ value: JSONValue?) -> String? {
        guard let raw = value?.stringValue else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func unquote(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return trimmed }
        let first = trimmed.first!
        if (first == "\"" || first == "'"), trimmed.last == first {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    private static func parseFrontmatter(_ content: String) -> [String: String] {
        let lines = content.components(separatedBy: "\n").map { line -> String in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }
        var values: [String: String] = [:]
        var index = 1
        while index < lines.count {
            let line = lines[index].trimmingCharacters(in: .whitespaces)
            if line == "---" { break }
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...]
                    .trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { values[key] = unquote(value) }
            }
            index += 1
        }
        return values
    }

    private static func itemOrder(_ lhs: HarnessConfigItem, _ rhs: HarnessConfigItem) -> Bool {
        let leftRank = categoryRank(lhs.category)
        let rightRank = categoryRank(rhs.category)
        if leftRank != rightRank { return leftRank < rightRank }
        let leftPath = lhs.path ?? ""
        let rightPath = rhs.path ?? ""
        if leftPath != rightPath { return leftPath < rightPath }
        if lhs.name != rhs.name { return lhs.name < rhs.name }
        return lhs.id < rhs.id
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

struct AntigravityStreamDecoder {
    private var buffer = Data()
    private var plainLines: [String] = []
    private var streamedText = ""
    private var sawNdjsonRecord = false
    private var sawJsonAttempt = false
    private var sawFailure = false
    private var sawUsage = false
    private var initHandled = false
    private var noticeEmitted = false
    private(set) var sessionID: String?
    private(set) var tools: [String] = []
    private(set) var permissionMode: String?
    private(set) var malformedLineCount = 0
    private(set) var isFinished = false
    private(set) var sawResult = false
    private var pendingCompletionEvents: [CompletionSourceEvent] = []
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
            if sawNdjsonRecord {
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
        } else if sawNdjsonRecord || sawJsonAttempt {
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
            if !sawNdjsonRecord && !sawJsonAttempt {
                plainLines.append(line)
            }
            return []
        }

        guard let value = JSONValue.parse(Data(line.utf8)) else {
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                sawJsonAttempt = true
                malformedLineCount += 1
            } else if sawNdjsonRecord || sawJsonAttempt {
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

        sawNdjsonRecord = true
        plainLines.removeAll(keepingCapacity: false)
        guard let event = record["event"]?.stringValue else { return [] }

        switch event {
        case "init":
            return processInit(record)
        case "step_update":
            return processStepUpdate(record)
        case "result":
            return processResult(record)
        case "error":
            sawFailure = true
            return []
        default:
            return []
        }
    }

    private mutating func processInit(_ record: [String: JSONValue]) -> [HarnessStreamEvent] {
        guard !initHandled else { return [] }
        initHandled = true
        pendingCompletionEvents.append(.mainRunStarted)
        let initObject = record["init"]?.objectValue
        if let toolsValue = initObject?["tools"]?.arrayValue ?? record["tools"]?.arrayValue {
            tools = toolsValue.compactMap { $0.stringValue }
        }
        if let rawMode = initObject?["permission_mode"]?.stringValue ?? record["permission_mode"]?.stringValue {
            let trimmedMode = rawMode.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedMode.isEmpty { permissionMode = trimmedMode }
        }
        var events: [HarnessStreamEvent] = []
        let conversation = nonEmptyString(record["conversation_id"])
            ?? nonEmptyString(initObject?["conversation_id"])
        if let conversation, sessionID == nil {
            sessionID = conversation
            events.append(.sessionStarted(sessionID: conversation, model: nil))
        }
        if tools.contains("ask_question"), !noticeEmitted {
            noticeEmitted = true
            events.append(.notice(L(
                AntigravityHarness.headlessQuestionNoticeES,
                AntigravityHarness.headlessQuestionNoticeEN
            )))
        }
        return events
    }

    private mutating func processStepUpdate(_ record: [String: JSONValue]) -> [HarnessStreamEvent] {
        guard let step = record["step_update"]?.objectValue else { return [] }
        pendingCompletionEvents.append(.mainIntermediateTaskEnded)
        let state = nonEmptyString(step["state"])
        let status = nonEmptyString(step["status"])
        if state == "ERROR" || status == "ERROR" {
            sawFailure = true
        }
        let stepType = nonEmptyString(step["step_type"])
        if stepType == "ask_question"
            || nonEmptyString(step["tool_name"]) == "ask_question"
            || nonEmptyString(step["name"]) == "ask_question"
        {
            if noticeEmitted { return [] }
            noticeEmitted = true
            return [.notice(L(
                AntigravityHarness.headlessQuestionNoticeES,
                AntigravityHarness.headlessQuestionNoticeEN
            ))]
        }
        guard stepType == "agent_response" else { return [] }
        guard state == "ACTIVE" || state == "DONE" else { return [] }

        var events: [HarnessStreamEvent] = []
        if let delta = step["text_delta"]?.stringValue, !delta.isEmpty {
            streamedText += delta
            events.append(.textDelta(delta))
        }
        if state == "DONE", let usage = step["usage"]?.objectValue,
           let tokenUsage = tokenUsage(from: usage)
        {
            sawUsage = true
            events.append(.usage(tokenUsage))
        }
        return events
    }

    private mutating func processResult(_ record: [String: JSONValue]) -> [HarnessStreamEvent] {
        guard let result = record["result"]?.objectValue else { return [] }
        guard !sawResult else { return [] }
        sawResult = true

        var events: [HarnessStreamEvent] = []
        let conversation = nonEmptyString(result["conversation_id"])
            ?? nonEmptyString(record["conversation_id"])
        if sessionID == nil, let conversation {
            sessionID = conversation
            events.append(.sessionStarted(sessionID: conversation, model: nil))
        }

        let status = (result["status"]?.stringValue ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let response = result["response"]?.stringValue ?? ""
        let error = result["error"]?.stringValue ?? ""
        if status == "SUCCESS" {
            sawSuccessResult = true
        } else {
            sawFailure = true
        }

        if status == "SUCCESS" {
            if !response.isEmpty, response != streamedText {
                events.append(.assistantText(response))
            }
            if let usage = result["usage"]?.objectValue,
               let tokenUsage = tokenUsage(from: usage),
               !sawUsage
            {
                sawUsage = true
                events.append(.usage(tokenUsage))
            }
            events.append(.result(text: nil, sessionID: sessionID, isError: false))
        } else {
            let message: String
            if let cleaned = cleanedError(error) {
                message = cleaned
            } else if !status.isEmpty {
                message = "status \(status)"
            } else {
                message = "error"
            }
            sawFailure = true
            events.append(.failed(message))
        }
        return events
    }

    private func tokenUsage(from usage: [String: JSONValue]) -> HarnessTokenUsage? {
        let input = usage["input_tokens"]?.intValue
        let output = usage["output_tokens"]?.intValue
        let cached = usage["cache_read_tokens"]?.intValue
        let reasoning = usage["thinking_tokens"]?.intValue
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

    private func nonEmptyString(_ value: JSONValue?) -> String? {
        guard let raw = value?.stringValue else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
