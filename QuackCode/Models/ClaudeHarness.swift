import Foundation

enum ClaudeHarnessLimits {
    static let maxConfigFileBytes = 64 * 1024
    static let maxConfigTotalBytes = 256 * 1024
    static let maxAgentFiles = 50
    static let maxSessionList = 200
    static let maxSessionPreviews = 30
    static let maxSessionPreviewBytes = 64 * 1024
    static let maxSessionReadBytes = 512 * 1024
    static let maxTranscriptMessages = 200
    static let maxSessionTitleLength = 60
}

struct ClaudeConfigRecord: Equatable, Sendable {
    enum Scope: String, Equatable, Sendable {
        case project
        case user
    }

    let scope: Scope
    let label: String
    let content: String
    let declaredBytes: Int?
}

struct ClaudeConfigBundle: Equatable, Sendable {
    let records: [ClaudeConfigRecord]
    let userAgentNames: [String]
}

enum ClaudeHarnessCommandBuilder {
    static let configTimeout: TimeInterval = 20
    static let sessionsTimeout: TimeInterval = 20
    static let readTimeout: TimeInterval = 20

    static func config(directory: String, nonce: String) -> String {
        let quotedDirectory = ShellQuote.single(directory)
        let lines = [
            "# qc:claude-config",
            "dir=\(quotedDirectory)",
            "budget=262144",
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
            "emit_file project \"CLAUDE.md\" \"$dir/CLAUDE.md\"",
            "emit_file project \"AGENTS.md\" \"$dir/AGENTS.md\"",
            "emit_file project \".mcp.json\" \"$dir/.mcp.json\"",
            "emit_file project \".claude/settings.json\" \"$dir/.claude/settings.json\"",
            "emit_file project \".claude/settings.local.json\" \"$dir/.claude/settings.local.json\"",
            "count=0",
            "for f in \"$dir\"/.claude/agents/*.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  emit_file project \".claude/agents/$(basename \"$f\")\" \"$f\"",
            "done",
            "emit_file user \"~/.claude/settings.json\" \"$HOME/.claude/settings.json\"",
            "count=0",
            "for f in $HOME/.claude/agents/*.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  printf 'CONFIG_USER_AGENT %s\\n' \"$(basename \"$f\")\"",
            "done",
            "printf '\\n__QC_DONE_\(nonce) 0\\n'"
        ]
        return lines.joined(separator: "\n")
    }

    static func sessions(nonce: String) -> String {
        let lines = [
            "# qc:claude-sessions",
            "i=0",
            "ls -t \"$HOME/.claude/projects\"/*.jsonl \"$HOME/.claude/projects\"/*/*.jsonl 2>/dev/null | head -n 200 | while IFS= read -r f; do",
            "  [ -f \"$f\" ] || continue",
            "  printf 'SESSION_PATH %s\\n' \"$f\"",
            "  if [ \"$i\" -lt 30 ]; then",
            "    raw=$(wc -c < \"$f\" 2>/dev/null | tr -d ' ')",
            "    [ -n \"$raw\" ] || raw=0",
            "    size=\"$raw\"",
            "    [ \"$size\" -gt 65536 ] && size=65536",
            "    printf 'SESSION_BEGIN \(nonce) %s\\n' \"$f\"",
            "    head -c \"$size\" \"$f\"",
            "    printf '\\nSESSION_END \(nonce) %s\\n' \"$f\"",
            "  fi",
            "  i=$((i + 1))",
            "done",
            "printf '\\n__QC_DONE_\(nonce) 0\\n'"
        ]
        return lines.joined(separator: "\n")
    }

    static func readSession(path: String, nonce: String) -> String {
        let quotedPath = ShellQuote.single(path)
        let lines = [
            "# qc:claude-read",
            "head -c 524288 \(quotedPath) 2>/dev/null",
            "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ]
        return lines.joined(separator: "\n")
    }

    static func run(
        prompt: String,
        connection: HarnessConnection,
        resumeSessionID: String?,
        nonce: String
    ) -> String {
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        var commandLine = "cd \(directory) && \(command) -p --output-format stream-json --verbose --include-partial-messages"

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

        commandLine += " -- \(ShellQuote.single(prompt))"
        let marker = "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        return ["# qc:claude-run", commandLine, marker].joined(separator: "\n")
    }

    private static func containsControl(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }
}

enum ClaudeConfigParser {
    static func parseRecords(output: String, nonce: String) -> ClaudeConfigBundle {
        let lines = output.components(separatedBy: "\n")
        var records: [ClaudeConfigRecord] = []
        var userAgentNames: [String] = []
        var totalBytes = 0
        var index = 0
        let endPrefix = "CONFIG_END \(nonce) "

        while index < lines.count {
            let line = lines[index].hasSuffix("\r") ? String(lines[index].dropLast()) : lines[index]

            if line.hasPrefix("CONFIG_USER_AGENT ") {
                let name = String(line.dropFirst("CONFIG_USER_AGENT ".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty, !userAgentNames.contains(name) {
                    userAgentNames.append(name)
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
            guard let scope = ClaudeConfigRecord.Scope(rawValue: scopeText),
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
            let bytes = Array(joined.utf8.prefix(ClaudeHarnessLimits.maxConfigFileBytes))
            let content = String(decoding: bytes, as: UTF8.self)
            if totalBytes + content.utf8.count > ClaudeHarnessLimits.maxConfigTotalBytes {
                break
            }
            totalBytes += content.utf8.count
            records.append(ClaudeConfigRecord(
                scope: scope,
                label: label,
                content: content,
                declaredBytes: declared
            ))
            index = scan + 1
        }

        return ClaudeConfigBundle(records: records, userAgentNames: userAgentNames)
    }

    static func inventory(output: String, nonce: String) -> [HarnessConfigItem] {
        inventory(parseRecords(output: output, nonce: nonce))
    }

    static func inventory(_ bundle: ClaudeConfigBundle) -> [HarnessConfigItem] {
        var items: [HarnessConfigItem] = []

        for record in bundle.records {
            let scope = record.scope.rawValue
            if record.label == "CLAUDE.md" || record.label == "AGENTS.md" {
                let bytes = record.declaredBytes ?? record.content.utf8.count
                items.append(HarnessConfigItem(
                    id: "instructions:\(record.label)",
                    category: .instructions,
                    name: record.label,
                    detail: "\(bytes) bytes",
                    path: record.label,
                    scope: scope
                ))
            } else if record.label == ".mcp.json" {
                items.append(contentsOf: parseMCP(record.content, label: record.label))
            } else if record.label == ".claude/settings.json"
                || record.label == ".claude/settings.local.json"
                || record.label == "~/.claude/settings.json"
            {
                items.append(contentsOf: parseSettings(record.content, label: record.label, scope: scope))
            } else if record.label.hasPrefix(".claude/agents/"), record.label.hasSuffix(".md") {
                let filename = (record.label as NSString).lastPathComponent
                items.append(HarnessConfigItem(
                    id: "agent:\(scope):\(filename)",
                    category: .agents,
                    name: agentName(record.content, filename: filename),
                    detail: agentDetail(record.content),
                    path: record.label,
                    scope: scope
                ))
            }
        }

        for rawName in bundle.userAgentNames {
            let filename = (rawName as NSString).lastPathComponent
            let stem: String
            if filename.hasSuffix(".md") {
                stem = String(filename.dropLast(3))
            } else {
                stem = filename
            }
            guard !stem.isEmpty else { continue }
            items.append(HarnessConfigItem(
                id: "agent:user:\(stem)",
                category: .agents,
                name: stem,
                detail: nil,
                path: "~/.claude/agents/\(filename)",
                scope: "user"
            ))
        }

        return items.sorted(by: itemOrder)
    }

    static func parseSettings(_ content: String, label: String, scope: String) -> [HarnessConfigItem] {
        guard let value = JSONValue.parse(Data(content.utf8)),
              let root = value.objectValue
        else {
            return [HarnessConfigItem(
                id: "settings:\(scope):\(label):unreadable",
                category: .settings,
                name: L("Ajustes (ilegible)", "Settings (unreadable)"),
                detail: nil,
                path: label,
                scope: scope
            )]
        }

        let settingsName: String
        if scope == "user" || label == "~/.claude/settings.json" {
            settingsName = L("Ajustes de usuario", "User settings")
        } else if label == ".claude/settings.local.json" {
            settingsName = L("Ajustes locales", "Local settings")
        } else {
            settingsName = L("Ajustes del proyecto", "Project settings")
        }

        let model = root["model"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        var items: [HarnessConfigItem] = [HarnessConfigItem(
            id: "settings:\(scope):\(label)",
            category: .settings,
            name: settingsName,
            detail: (model?.isEmpty == false) ? model : nil,
            path: label,
            scope: scope
        )]

        if let hooks = root["hooks"]?.objectValue {
            for event in hooks.keys.sorted() {
                let count = hookHandlers(eventValue: hooks[event] ?? .null)
                let detail = count == 1
                    ? L("1 manejador", "1 handler")
                    : L("\(count) manejadores", "\(count) handlers")
                items.append(HarnessConfigItem(
                    id: "hooks:\(scope):\(label):\(event)",
                    category: .hooks,
                    name: event,
                    detail: detail,
                    path: label,
                    scope: scope
                ))
            }
        }
        return items
    }

    static func parseMCP(_ content: String, label: String = ".mcp.json") -> [HarnessConfigItem] {
        guard let value = JSONValue.parse(Data(content.utf8)),
              let root = value.objectValue
        else {
            return [HarnessConfigItem(
                id: "mcp:unreadable",
                category: .mcp,
                name: L("MCP (ilegible)", "MCP (unreadable)"),
                detail: nil,
                path: label,
                scope: "project"
            )]
        }
        guard let serversValue = root["mcpServers"] else { return [] }
        guard let servers = serversValue.objectValue else {
            return [HarnessConfigItem(
                id: "mcp:unreadable",
                category: .mcp,
                name: L("MCP (ilegible)", "MCP (unreadable)"),
                detail: nil,
                path: label,
                scope: "project"
            )]
        }

        let validTypes: Set<String> = ["stdio", "http", "sse", "ws"]
        var items: [HarnessConfigItem] = []
        for name in servers.keys.sorted() {
            let server = servers[name]?.objectValue ?? [:]
            let detail: String
            if let rawType = server["type"]?.stringValue {
                let explicit = rawType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                detail = validTypes.contains(explicit) ? explicit : L("tipo no válido", "invalid type")
            } else if let command = server["command"]?.stringValue, !command.isEmpty {
                detail = "stdio"
            } else {
                detail = L("tipo no válido", "invalid type")
            }
            items.append(HarnessConfigItem(
                id: "mcp:\(name)",
                category: .mcp,
                name: name,
                detail: detail,
                path: label,
                scope: "project"
            ))
        }
        return items
    }

    static func hookHandlers(eventValue: JSONValue) -> Int {
        switch eventValue {
        case .array(let elements):
            return elements.reduce(0) { $0 + hookHandlers(eventValue: $1) }
        case .object(let dictionary):
            if let hooks = dictionary["hooks"] {
                return hookHandlers(eventValue: hooks)
            }
            return 1
        default:
            return 0
        }
    }

    private static func agentName(_ content: String, filename: String) -> String {
        let frontmatter = parseFrontmatter(content)
        if let name = frontmatter["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        for rawLine in content.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("# ") {
                let heading = String(line.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !heading.isEmpty { return heading }
            }
        }
        if filename.hasSuffix(".md") {
            return String(filename.dropLast(3))
        }
        return filename
    }

    private static func agentDetail(_ content: String) -> String? {
        let frontmatter = parseFrontmatter(content)
        if let description = frontmatter["description"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !description.isEmpty
        {
            return description
        }
        var parts: [String] = []
        if let tools = frontmatter["tools"]?.trimmingCharacters(in: .whitespacesAndNewlines), !tools.isEmpty {
            parts.append("tools: \(tools)")
        }
        if let model = frontmatter["model"]?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
            parts.append("model: \(model)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { values[key] = value }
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

enum ClaudeToolSummary {
    static func summary(input: JSONValue?) -> String? {
        guard let dictionary = input?.objectValue else { return nil }
        let priority = ["file_path", "path", "command", "pattern", "url", "query", "description"]
        var raw: String?
        for key in priority {
            if let value = dictionary[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty
            {
                raw = value
                break
            }
        }
        if raw == nil {
            for key in dictionary.keys.sorted() {
                if let value = dictionary[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !value.isEmpty
                {
                    raw = value
                    break
                }
            }
        }
        guard let raw else { return nil }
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
}

enum ClaudeSessionParser {
    static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: value)
    }

    static func parseSummaries(output: String, nonce: String) -> [HarnessSessionSummary] {
        var paths: [String] = []
        var previews: [String: String] = [:]
        let lines = output.components(separatedBy: "\n").map { line -> String in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
        let beginPrefix = "SESSION_BEGIN \(nonce) "
        let endPrefix = "SESSION_END \(nonce) "
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.hasPrefix("SESSION_PATH ") {
                let path = String(line.dropFirst("SESSION_PATH ".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty, !paths.contains(path), paths.count < ClaudeHarnessLimits.maxSessionList {
                    paths.append(path)
                }
                index += 1
                continue
            }
            if line.hasPrefix(beginPrefix) {
                let path = String(line.dropFirst(beginPrefix.count))
                let endLine = endPrefix + path
                var contentLines: [String] = []
                var scan = index + 1
                var foundEnd = false
                while scan < lines.count {
                    if lines[scan] == endLine {
                        foundEnd = true
                        break
                    }
                    contentLines.append(lines[scan])
                    scan += 1
                }
                if foundEnd {
                    previews[path] = contentLines.joined(separator: "\n")
                    index = scan + 1
                    continue
                }
            }
            index += 1
        }

        var summaries: [HarnessSessionSummary] = []
        for path in paths {
            if let preview = previews[path] {
                summaries.append(summary(content: preview, path: path))
            } else {
                summaries.append(HarnessSessionSummary(
                    id: filenameStem(path),
                    title: L("Sesión sin título", "Untitled session"),
                    directory: nil,
                    updatedAt: nil,
                    path: path
                ))
            }
        }
        summaries.sort { lhs, rhs in
            switch (lhs.updatedAt, rhs.updatedAt) {
            case (.some(let left), .some(let right)):
                if left != right { return left > right }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            return (lhs.path ?? "") < (rhs.path ?? "")
        }
        return Array(summaries.prefix(ClaudeHarnessLimits.maxSessionList))
    }

    static func filter(_ summaries: [HarnessSessionSummary], directory: String) -> [HarnessSessionSummary] {
        let kept = summaries.filter { summary in
            guard let value = summary.directory, !value.isEmpty else { return true }
            return value == directory
        }
        return Array(kept.prefix(30))
    }

    static func parseTranscript(content: String) -> HarnessTranscript {
        var truncated = false
        var working = content
        let bytes = Array(content.utf8)
        if bytes.count > ClaudeHarnessLimits.maxSessionReadBytes {
            let prefix = bytes.prefix(ClaudeHarnessLimits.maxSessionReadBytes)
            if let lastNewline = prefix.lastIndex(of: 10) {
                working = String(decoding: prefix[0...lastNewline], as: UTF8.self)
            } else {
                working = ""
            }
            truncated = true
        }

        var messages: [HarnessMessage] = []
        func appendMessage(_ message: HarnessMessage) {
            if messages.count < ClaudeHarnessLimits.maxTranscriptMessages {
                messages.append(message)
            } else {
                truncated = true
            }
        }
        for rawLine in working.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            guard let value = JSONValue.parse(Data(line.utf8)),
                  let record = value.objectValue
            else {
                continue
            }
            if record["isSidechain"]?.boolValue == true { continue }
            guard let type = record["type"]?.stringValue else { continue }
            let timestamp = parseDate(record["timestamp"]?.stringValue) ?? Date(timeIntervalSince1970: 0)

            if type == "user" {
                guard let message = record["message"]?.objectValue else { continue }
                guard let contentValue = message["content"] else { continue }
                if let text = contentValue.stringValue {
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        appendMessage(HarnessMessage(
                            role: .user,
                            text: text,
                            kind: .text,
                            timestamp: timestamp
                        ))
                    }
                } else if let blocks = contentValue.arrayValue {
                    for blockValue in blocks {
                        guard let block = blockValue.objectValue,
                              block["type"]?.stringValue == "text",
                              let text = block["text"]?.stringValue,
                              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        else {
                            continue
                        }
                        appendMessage(HarnessMessage(
                            role: .user,
                            text: text,
                            kind: .text,
                            timestamp: timestamp
                        ))
                    }
                }
            } else if type == "assistant" {
                guard let message = record["message"]?.objectValue else { continue }
                let usage = tokenUsage(from: message["usage"])
                var usageAttached = false
                func makeUsage(_ candidate: HarnessTokenUsage?) -> HarnessTokenUsage? {
                    guard !usageAttached, let candidate else { return nil }
                    usageAttached = true
                    return candidate
                }
                func appendAssistantMessage(_ message: HarnessMessage) {
                    var withUsage = message
                    if withUsage.usage == nil {
                        withUsage.usage = makeUsage(usage)
                    }
                    appendMessage(withUsage)
                }

                guard let contentValue = message["content"] else { continue }
                if let text = contentValue.stringValue {
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        appendAssistantMessage(HarnessMessage(
                            role: .assistant,
                            text: text,
                            kind: .text,
                            timestamp: timestamp
                        ))
                    }
                } else if let blocks = contentValue.arrayValue {
                    for blockValue in blocks {
                        guard let block = blockValue.objectValue,
                              let blockType = block["type"]?.stringValue
                        else {
                            continue
                        }
                        if blockType == "text" {
                            guard let text = block["text"]?.stringValue,
                                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            else {
                                continue
                            }
                            appendAssistantMessage(HarnessMessage(
                                role: .assistant,
                                text: text,
                                kind: .text,
                                timestamp: timestamp
                            ))
                        } else if blockType == "tool_use" {
                            let name = block["name"]?.stringValue ?? ""
                            guard !name.isEmpty else { continue }
                            let detail = ClaudeToolSummary.summary(input: block["input"])
                            let display = (detail?.isEmpty == false) ? "\(name) › \(detail ?? "")" : name
                            appendAssistantMessage(HarnessMessage(
                                role: .tool,
                                text: display,
                                kind: .tool(name: name, detail: detail),
                                timestamp: timestamp
                            ))
                        }
                    }
                }
            }
        }

        return HarnessTranscript(messages: messages, truncated: truncated)
    }

    private static func summary(content: String, path: String) -> HarnessSessionSummary {
        var summaryText: String?
        var firstUserText: String?
        var sessionID: String?
        var directory: String?
        var latestDate: Date?

        for rawLine in content.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            guard let value = JSONValue.parse(Data(line.utf8)),
                  let record = value.objectValue
            else {
                continue
            }
            if record["isSidechain"]?.boolValue == true { continue }
            if let timestamp = parseDate(record["timestamp"]?.stringValue) {
                if latestDate == nil || timestamp > latestDate! {
                    latestDate = timestamp
                }
            }
            if sessionID == nil,
               let rawID = record["sessionId"]?.stringValue ?? record["session_id"]?.stringValue,
               !rawID.isEmpty
            {
                sessionID = rawID
            }
            if directory == nil,
               let rawCwd = record["cwd"]?.stringValue,
               !rawCwd.isEmpty
            {
                directory = rawCwd
            }
            guard let type = record["type"]?.stringValue else { continue }
            if type == "summary" {
                if summaryText == nil,
                   let text = record["summary"]?.stringValue,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    summaryText = text
                }
            } else if type == "user", firstUserText == nil {
                guard let message = record["message"]?.objectValue,
                      let contentValue = message["content"]
                else {
                    continue
                }
                if let text = contentValue.stringValue,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    firstUserText = text
                } else if let blocks = contentValue.arrayValue {
                    for blockValue in blocks {
                        if let block = blockValue.objectValue,
                           block["type"]?.stringValue == "text",
                           let text = block["text"]?.stringValue,
                           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        {
                            firstUserText = text
                            break
                        }
                    }
                }
            }
        }

        let titleSource = summaryText ?? firstUserText
        let title: String
        if let titleSource, !titleSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            title = cappedTitle(titleSource)
        } else {
            title = L("Sesión sin título", "Untitled session")
        }

        return HarnessSessionSummary(
            id: sessionID ?? filenameStem(path),
            title: title,
            directory: directory,
            updatedAt: latestDate,
            path: path
        )
    }

    private static func cappedTitle(_ raw: String) -> String {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if collapsed.count <= ClaudeHarnessLimits.maxSessionTitleLength {
            return collapsed
        }
        return String(collapsed.prefix(ClaudeHarnessLimits.maxSessionTitleLength - 1)) + "…"
    }

    private static func filenameStem(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        if last.hasSuffix(".jsonl") {
            return String(last.dropLast(6))
        }
        return last
    }

    static func tokenUsage(from value: JSONValue?) -> HarnessTokenUsage? {
        guard let dictionary = value?.objectValue else { return nil }
        let input = dictionary["input_tokens"]?.intValue
        let output = dictionary["output_tokens"]?.intValue
        let cached = dictionary["cache_read_input_tokens"]?.intValue
        guard input != nil || output != nil || cached != nil else { return nil }
        return HarnessTokenUsage(input: input, output: output, cached: cached, reasoning: nil)
    }
}

struct ClaudeStreamDecoder {
    private var buffer = Data()
    private var streamedTextBuffer = ""
    private var initHandled = false
    private var emittedAnyEvent = false
    private(set) var sessionID: String?
    private(set) var lastUsage: HarnessTokenUsage?
    private(set) var sawResult = false
    private(set) var malformedLineCount = 0
    private(set) var isFinished = false
    private(set) var sawInit = false
    private(set) var pendingControlWrites: [Data] = []
    private var pendingCompletionEvents: [CompletionSourceEvent] = []
    private var sawMainSuccessResult = false
    private var sawMainErrorResult = false

    init() {}

    mutating func drainPendingControlWrites() -> [Data] {
        let writes = pendingControlWrites
        pendingControlWrites.removeAll()
        return writes
    }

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

        var failureSuffix: [HarnessStreamEvent] = []
        if cancelled {
            failureSuffix = [.failed("cancelled")]
        } else if let exitCode, exitCode != 0 {
            failureSuffix = [.failed("exit(\(exitCode))")]
        } else if !sawResult {
            if emittedAnyEvent || !trailingEvents.isEmpty {
                failureSuffix = [.failed("missing-result")]
            } else {
                failureSuffix = [.failed("empty-stream")]
            }
        }
        if cancelled {
            pendingCompletionEvents.append(.mainCancelled)
        } else if exitCode == nil || (exitCode ?? 0) != 0 {
            pendingCompletionEvents.append(.mainFailed)
        } else if !sawResult {
            pendingCompletionEvents.append(.mainFailed)
        } else if sawMainSuccessResult && !sawMainErrorResult {
            pendingCompletionEvents.append(.mainFinalCompleted(
                outcome: .completed,
                finalAnswerSettled: true
            ))
        } else {
            pendingCompletionEvents.append(.mainFailed)
        }
        return trailingEvents + failureSuffix
    }

    private mutating func processLine(_ line: String) -> [HarnessStreamEvent] {
        guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        guard let value = JSONValue.parse(Data(line.utf8)) else {
            malformedLineCount += 1
            return []
        }
        guard let record = value.objectValue else { return [] }
        guard let type = record["type"]?.stringValue else { return [] }

        switch type {
        case "system":
            guard record["subtype"]?.stringValue == "init", !initHandled else { return [] }
            let candidate = nonEmptyString(record["session_id"]) ?? nonEmptyString(record["sessionId"])
            guard let candidate else { return [] }
            initHandled = true
            sawInit = true
            sessionID = candidate
            let model = record["model"]?.stringValue
            emittedAnyEvent = true
            pendingCompletionEvents.append(.mainRunStarted)
            return [.sessionStarted(sessionID: candidate, model: model)]

        case "stream_event":
            guard let event = record["event"]?.objectValue,
                  event["type"]?.stringValue == "content_block_delta",
                  let delta = event["delta"]?.objectValue,
                  delta["type"]?.stringValue == "text_delta",
                  let text = delta["text"]?.stringValue,
                  !text.isEmpty
            else {
                return []
            }
            streamedTextBuffer += text
            emittedAnyEvent = true
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            return [.textDelta(text)]

        case "assistant":
            guard let message = record["message"]?.objectValue else { return [] }
            let subagentID = claudeSubagentID(record)
            if let subagentID {
                pendingCompletionEvents.append(.subagentStarted(id: subagentID))
                pendingCompletionEvents.append(.subagentFinished(id: subagentID))
            } else {
                pendingCompletionEvents.append(.parentWoke)
                pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            }
            var events: [HarnessStreamEvent] = []
            if let usage = ClaudeSessionParser.tokenUsage(from: message["usage"]) {
                lastUsage = usage
                events.append(.usage(usage))
            }
            guard let contentValue = message["content"] else {
                streamedTextBuffer = ""
                emittedAnyEvent = emittedAnyEvent || !events.isEmpty
                return events
            }
            if let text = contentValue.stringValue {
                if !text.isEmpty {
                    if !(text == streamedTextBuffer && !streamedTextBuffer.isEmpty) {
                        events.append(.assistantText(text))
                    }
                }
                streamedTextBuffer = ""
            } else if let blocks = contentValue.arrayValue {
                for blockValue in blocks {
                    guard let block = blockValue.objectValue,
                          let blockType = block["type"]?.stringValue
                    else {
                        continue
                    }
                    if blockType == "text" {
                        guard let text = block["text"]?.stringValue, !text.isEmpty else { continue }
                        if !(text == streamedTextBuffer && !streamedTextBuffer.isEmpty) {
                            events.append(.assistantText(text))
                        }
                        streamedTextBuffer = ""
                    } else if blockType == "tool_use" {
                        let name = block["name"]?.stringValue ?? ""
                        guard !name.isEmpty else { continue }
                        if subagentID == nil {
                            pendingCompletionEvents.append(.stepOrToolCompleted(
                                id: block["id"]?.stringValue
                            ))
                        }
                        let detail = ClaudeToolSummary.summary(input: block["input"])
                        events.append(.toolStarted(name: name, detail: detail))
                    }
                }
                streamedTextBuffer = ""
            } else {
                streamedTextBuffer = ""
            }
            emittedAnyEvent = emittedAnyEvent || !events.isEmpty
            return events

        case "control_request", "control_cancel_request":
            switch ClaudeQuestionCodec.parseControlRequest(value) {
            case .question(let batch):
                emittedAnyEvent = true
                pendingCompletionEvents.append(.questionAsked(batchID: batch.id))
                return [.questionAsked(batch)]
            case .cancel(let requestID):
                emittedAnyEvent = true
                pendingCompletionEvents.append(.questionSettled(batchID: "claude:\(requestID)"))
                return [.questionCancelled(requestID: requestID)]
            case .autoDeny(_, let response, let notice):
                pendingControlWrites.append(response)
                emittedAnyEvent = true
                let permissionID = claudeNonEmptyString(record["request_id"]) ?? "claude-permission"
                pendingCompletionEvents.append(.permissionRequested(id: permissionID))
                pendingCompletionEvents.append(.permissionResolved(id: permissionID))
                return [.notice(notice)]
            case .ignored:
                return []
            }

        case "result":
            sawResult = true
            var events: [HarnessStreamEvent] = []
            if let usage = ClaudeSessionParser.tokenUsage(from: record["usage"]) {
                lastUsage = usage
                events.append(.usage(usage))
            }
            let isError = record["is_error"]?.boolValue == true
                || (record["subtype"]?.stringValue?.hasPrefix("error") ?? false)
            let text = record["result"]?.stringValue
            let rawSession = nonEmptyString(record["session_id"])
            if let rawSession { sessionID = rawSession }
            let sid = rawSession ?? sessionID
            if let subagentID = claudeSubagentID(record) {
                pendingCompletionEvents.append(.subagentStarted(id: subagentID))
                pendingCompletionEvents.append(.subagentFinished(id: subagentID))
            } else {
                pendingCompletionEvents.append(.parentWoke)
                sawMainSuccessResult = !isError
                sawMainErrorResult = isError
            }
            events.append(.result(text: text, sessionID: sid, isError: isError))
            emittedAnyEvent = true
            return events

        default:
            return []
        }
    }

    private func nonEmptyString(_ value: JSONValue?) -> String? {
        guard let raw = value?.stringValue, !raw.isEmpty else { return nil }
        return raw
    }

    private func claudeNonEmptyString(_ value: JSONValue?) -> String? {
        guard let raw = value?.stringValue else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func claudeSubagentID(_ record: [String: JSONValue]) -> String? {
        if let parent = claudeNonEmptyString(record["parent_tool_use_id"]) {
            return parent
        }
        if record["isSidechain"]?.boolValue == true || record["sidechain"]?.boolValue == true {
            return "claude-sidechain"
        }
        return nil
    }
}
