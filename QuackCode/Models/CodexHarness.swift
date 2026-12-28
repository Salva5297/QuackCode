import Foundation

enum CodexHarnessLimits {
    static let maxConfigFileBytes = 64 * 1024
    static let maxConfigTotalBytes = 256 * 1024
    static let maxSkillFiles = 50
    static let maxSessionList = 200
    static let maxSessionPreviews = 30
    static let maxSessionPreviewBytes = 64 * 1024
    static let maxSessionReadBytes = 512 * 1024
    static let maxTranscriptMessages = 200
    static let maxSessionTitleLength = 60
}

struct CodexConfigRecord: Equatable, Sendable {
    enum Scope: String, Equatable, Sendable {
        case project
        case user
    }

    let scope: Scope
    let label: String
    let content: String
    let declaredBytes: Int?
}

struct CodexConfigBundle: Equatable, Sendable {
    let records: [CodexConfigRecord]
}

enum CodexPromptError: Error, Equatable, Sendable, LocalizedError {
    case promptStartsWithDash

    var message: String {
        L("El mensaje no puede empezar por «-».", "The message cannot start with “-”.")
    }

    var errorDescription: String? { message }
}

enum CodexHarnessCommandBuilder {
    static let configTimeout: TimeInterval = 20
    static let sessionsTimeout: TimeInterval = 20
    static let readTimeout: TimeInterval = 20

    static func config(directory: String, nonce: String) -> String {
        let quotedDirectory = ShellQuote.single(directory)
        let lines = [
            "# qc:codex-config",
            "dir=\(quotedDirectory)",
            "codex_home=\"${CODEX_HOME:-$HOME/.codex}\"",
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
            "emit_file project \".codex/config.toml\" \"$dir/.codex/config.toml\"",
            "emit_file project \"AGENTS.md\" \"$dir/AGENTS.md\"",
            "emit_file user \"~/.codex/config.toml\" \"$codex_home/config.toml\"",
            "emit_file user \"~/.codex/AGENTS.md\" \"$codex_home/AGENTS.md\"",
            "count=0",
            "for f in \"$dir\"/.agents/skills/*/SKILL.md; do",
            "  [ -f \"$f\" ] || continue",
            "  [ \"$count\" -ge 50 ] && break",
            "  count=$((count + 1))",
            "  emit_file project \".agents/skills/$(basename \"$(dirname \"$f\")\")/SKILL.md\" \"$f\"",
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

    static func sessions(nonce: String) -> String {
        let lines = [
            "# qc:codex-sessions",
            "codex_home=\"${CODEX_HOME:-$HOME/.codex}\"",
            "sessions_dir=\"$codex_home/sessions\"",
            "i=0",
            "ls -t \"$sessions_dir\"/*/rollout-*.jsonl \"$sessions_dir\"/*/*/rollout-*.jsonl \"$sessions_dir\"/*/*/*/rollout-*.jsonl \"$sessions_dir\"/*/*/*/*/rollout-*.jsonl 2>/dev/null | head -n 200 | while IFS= read -r f; do",
            "  [ -f \"$f\" ] || continue",
            "  printf 'SESSION_PATH %s\\n' \"$f\"",
            "  if [ \"$i\" -lt 30 ]; then",
            #"    raw=$(wc -c < "$f" 2>/dev/null | tr -d ' ')"#,
            "    [ -n \"$raw\" ] || raw=0",
            "    size=\"$raw\"",
            "    [ \"$size\" -gt 65536 ] && size=65536",
            "    printf 'SESSION_BEGIN \(nonce) %s\\n' \"$f\"",
            #"    head -c "$size" "$f""#,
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
            "# qc:codex-read",
            "head -c 524289 \(quotedPath) 2>/dev/null",
            "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ]
        return lines.joined(separator: "\n")
    }

    static func validatePrompt(_ prompt: String) -> CodexPromptError? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("-") {
            return .promptStartsWithDash
        }
        return nil
    }

    static func run(prompt: String, connection: HarnessConnection, resumeSessionID: String?, nonce: String) -> Result<String, CodexPromptError> {
        if let error = validatePrompt(prompt) {
            return .failure(error)
        }
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        let sandbox = connection.posture == .readOnly ? "read-only" : "workspace-write"
        var commandLine = "cd \(directory) && \(command) exec --json --sandbox \(sandbox)"

        if let rawModel = connection.model {
            let model = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !model.isEmpty {
                commandLine += " -m \(ShellQuote.single(model))"
            }
        }

        if let rawResume = resumeSessionID {
            let resume = rawResume.trimmingCharacters(in: .whitespacesAndNewlines)
            if !resume.isEmpty, !resume.hasPrefix("-"), !containsControl(resume) {
                commandLine += " resume \(ShellQuote.single(resume))"
            }
        }

        commandLine += " \(ShellQuote.single(prompt))"
        let marker = "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        return .success(["# qc:codex-run", commandLine, marker].joined(separator: "\n"))
    }

    static func appServer(connection: HarnessConnection, nonce: String) -> String {
        let directory = ShellQuote.single(connection.directory)
        let command = ShellQuote.single(connection.command)
        let commandLine = "cd \(directory) && \(command) app-server; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        return [
            "# qc:codex-app-server",
            commandLine
        ].joined(separator: "\n")
    }

    private static func containsControl(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }
}

enum CodexAppServerFallback {
    static func shouldUseExec(
        sawTurnStarted: Bool,
        cancelled: Bool,
        askedQuestion: Bool,
        alreadyFellBack: Bool
    ) -> Bool {
        !sawTurnStarted && !cancelled && !askedQuestion && !alreadyFellBack
    }
}

enum CodexConfigParser {
    static func parseRecords(output: String, nonce: String) -> CodexConfigBundle {
        let lines = output.components(separatedBy: "\n")
        var records: [CodexConfigRecord] = []
        var totalBytes = 0
        var index = 0
        let endPrefix = "CONFIG_END \(nonce) "

        while index < lines.count {
            let line = lines[index].hasSuffix("\r") ? String(lines[index].dropLast()) : lines[index]

            if line.hasPrefix("CONFIG_USER_AGENT ") {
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
            guard let scope = CodexConfigRecord.Scope(rawValue: scopeText),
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
            let bytes = Array(joined.utf8.prefix(CodexHarnessLimits.maxConfigFileBytes))
            let content = String(decoding: bytes, as: UTF8.self)
            if totalBytes + content.utf8.count > CodexHarnessLimits.maxConfigTotalBytes {
                break
            }
            totalBytes += content.utf8.count
            records.append(CodexConfigRecord(
                scope: scope,
                label: label,
                content: content,
                declaredBytes: declared
            ))
            index = scan + 1
        }

        return CodexConfigBundle(records: records)
    }

    static func inventory(output: String, nonce: String) -> [HarnessConfigItem] {
        inventory(parseRecords(output: output, nonce: nonce))
    }

    static func inventory(_ bundle: CodexConfigBundle) -> [HarnessConfigItem] {
        var items: [HarnessConfigItem] = []
        for record in bundle.records {
            let scope = record.scope.rawValue
            if record.label == ".codex/config.toml" || record.label == "~/.codex/config.toml" {
                items.append(contentsOf: parseConfig(record.content, label: record.label, scope: scope))
            } else if record.label == "AGENTS.md" || record.label == "~/.codex/AGENTS.md" {
                let bytes = record.declaredBytes ?? record.content.utf8.count
                items.append(HarnessConfigItem(
                    id: "instructions:\(record.label)",
                    category: .instructions,
                    name: record.label,
                    detail: "\(bytes) bytes",
                    path: record.label,
                    scope: scope
                ))
            } else if isSkillLabel(record.label) {
                items.append(parseSkill(record.content, label: record.label, scope: scope))
            }
        }
        return items.sorted(by: itemOrder)
    }

    static func parseConfig(_ content: String, label: String, scope: String) -> [HarnessConfigItem] {
        let allowedKeys = ["model", "model_provider", "approval_policy", "sandbox_mode"]
        var settings: [String: String] = [:]
        var servers: [String: (command: String?, url: String?)] = [:]
        var currentServer: String?
        var hadContent = false

        for rawLine in content.components(separatedBy: "\n") {
            let withoutCR = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            let trimmedRaw = withoutCR.trimmingCharacters(in: .whitespaces)
            if trimmedRaw.isEmpty || trimmedRaw.hasPrefix("#") { continue }
            hadContent = true
            let line = stripInlineComment(trimmedRaw).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("["), line.hasSuffix("]") {
                let inner = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                if let serverName = directServerName(inner) {
                    if servers[serverName] == nil {
                        servers[serverName] = (nil, nil)
                    }
                    currentServer = serverName
                } else {
                    currentServer = nil
                }
                continue
            }

            guard let equalsIndex = firstEqualsOutsideQuotes(line) else { continue }
            let key = String(line[..<equalsIndex]).trimmingCharacters(in: .whitespaces)
            let rawValue = String(line[line.index(after: equalsIndex)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }

            if let server = currentServer {
                guard key == "command" || key == "url" else { continue }
                guard let scalar = scalarString(rawValue), !scalar.isEmpty else { continue }
                var entry = servers[server] ?? (nil, nil)
                if key == "command" {
                    entry.command = scalar
                } else {
                    entry.url = scalar
                }
                servers[server] = entry
            } else if allowedKeys.contains(key) {
                guard let scalar = scalarString(rawValue), !scalar.isEmpty else { continue }
                settings[key] = scalar
            }
        }

        var items: [HarnessConfigItem] = []
        for key in allowedKeys.sorted() {
            guard let value = settings[key] else { continue }
            items.append(HarnessConfigItem(
                id: "settings:\(scope):\(label):\(key)",
                category: .settings,
                name: key,
                detail: value,
                path: label,
                scope: scope
            ))
        }
        for name in servers.keys.sorted() {
            let entry = servers[name] ?? (nil, nil)
            let detail: String
            if let command = entry.command, !command.isEmpty {
                detail = "stdio"
            } else if let url = entry.url, !url.isEmpty {
                detail = "http"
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
        if items.isEmpty, hadContent {
            items.append(HarnessConfigItem(
                id: "settings:\(scope):\(label):unparsed",
                category: .settings,
                name: L("config (sin analizar)", "config (unparsed)"),
                detail: nil,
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
        let rawDescription = frontmatter["description"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let detail = rawDescription.isEmpty ? nil : rawDescription
        return HarnessConfigItem(
            id: "skill:\(scope):\(folder)",
            category: .skills,
            name: name,
            detail: detail,
            path: label,
            scope: scope
        )
    }

    private static func isSkillLabel(_ label: String) -> Bool {
        guard label.hasSuffix("/SKILL.md") else { return false }
        return label.hasPrefix(".agents/skills/") || label.hasPrefix("~/.agents/skills/")
    }

    private static func skillFolder(_ label: String) -> String {
        let parts = label.components(separatedBy: "/")
        if parts.count >= 2, parts.last == "SKILL.md" {
            return parts[parts.count - 2]
        }
        let last = (label as NSString).lastPathComponent
        return last.isEmpty ? label : last
    }

    private static func directServerName(_ inner: String) -> String? {
        guard inner.hasPrefix("mcp_servers.") else { return nil }
        let remainder = String(inner.dropFirst("mcp_servers.".count))
        guard !remainder.isEmpty else { return nil }
        var quote: Character?
        for character in remainder {
            if let current = quote {
                if character == current { quote = nil }
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
            } else if character == "." {
                return nil
            }
        }
        let name = unquote(remainder).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private static func scalarString(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") { return nil }
        if trimmed.hasPrefix("\"") || trimmed.hasPrefix("'") {
            guard trimmed.count >= 2 else { return nil }
            let first = trimmed.first!
            let last = trimmed.last!
            guard first == last else { return nil }
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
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

    private static func firstEqualsOutsideQuotes(_ line: String) -> String.Index? {
        var quote: Character?
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if let current = quote {
                if character == current { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "=" {
                return index
            }
            index = line.index(after: index)
        }
        return nil
    }

    private static func stripInlineComment(_ line: String) -> String {
        var quote: Character?
        var result = ""
        for character in line {
            if let current = quote {
                result.append(character)
                if character == current { quote = nil }
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
                result.append(character)
            } else if character == "#" {
                break
            } else {
                result.append(character)
            }
        }
        return result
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

enum CodexToolSummary {
    static func capped(_ raw: String, limit: Int = 80) -> String? {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        if collapsed.count > limit {
            return String(collapsed.prefix(max(0, limit - 1))) + "…"
        }
        return collapsed
    }

    static func argumentsSummary(_ raw: String?) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        if let value = JSONValue.parse(Data(raw.utf8)),
           let object = value.objectValue
        {
            if let command = object["command"]?.arrayValue {
                for element in command.reversed() {
                    if let text = element.stringValue,
                       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    {
                        return capped(text)
                    }
                }
            }
            if let command = object["command"]?.stringValue,
               !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                return capped(command)
            }
            if let cmd = object["cmd"]?.stringValue,
               !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                return capped(cmd)
            }
            for key in object.keys.sorted() {
                if let text = object[key]?.stringValue,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    return capped(text)
                }
            }
        }
        return capped(raw)
    }

    static func itemSummary(type: String, item: [String: JSONValue]) -> String? {
        switch type {
        case "command_execution":
            guard let command = item["command"]?.stringValue else { return nil }
            return capped(command)
        case "file_change":
            if let changes = item["changes"]?.arrayValue {
                var paths: [String] = []
                for change in changes {
                    guard let object = change.objectValue else { continue }
                    let path = object["path"]?.stringValue ?? object["file_path"]?.stringValue
                    if let path, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        paths.append(path)
                    }
                }
                if !paths.isEmpty {
                    return capped(paths.joined(separator: ", "))
                }
            }
            if let path = item["path"]?.stringValue ?? item["file_path"]?.stringValue {
                return capped(path)
            }
            return nil
        case "mcp_tool_call":
            let server = item["server"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            let tool = item["tool"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? item["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasServer = server?.isEmpty == false
            let hasTool = tool?.isEmpty == false
            if hasServer, hasTool {
                return capped("\(server ?? "") › \(tool ?? "")")
            }
            if hasServer { return capped(server ?? "") }
            if hasTool { return capped(tool ?? "") }
            return nil
        case "web_search":
            return capped(item["query"]?.stringValue ?? "")
        default:
            return nil
        }
    }
}

enum CodexSessionParser {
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
                if !path.isEmpty, !paths.contains(path), paths.count < CodexHarnessLimits.maxSessionList {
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
                    let joined = contentLines.joined(separator: "\n")
                    let bytes = Array(joined.utf8.prefix(CodexHarnessLimits.maxSessionPreviewBytes))
                    previews[path] = String(decoding: bytes, as: UTF8.self)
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
        return Array(summaries.prefix(CodexHarnessLimits.maxSessionList))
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
        if bytes.count > CodexHarnessLimits.maxSessionReadBytes {
            let prefix = bytes.prefix(CodexHarnessLimits.maxSessionReadBytes)
            if let lastNewline = prefix.lastIndex(of: 10) {
                working = String(decoding: prefix[0...lastNewline], as: UTF8.self)
            } else {
                working = ""
            }
            truncated = true
        }

        var messages: [HarnessMessage] = []
        func appendMessage(_ message: HarnessMessage) {
            if messages.count < CodexHarnessLimits.maxTranscriptMessages {
                messages.append(message)
            } else {
                truncated = true
            }
        }
        let epoch = Date(timeIntervalSince1970: 0)

        for rawLine in working.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            guard let value = JSONValue.parse(Data(line.utf8)),
                  let record = value.objectValue
            else {
                continue
            }
            let timestamp = parseDate(record["timestamp"]?.stringValue) ?? epoch
            guard let type = record["type"]?.stringValue else { continue }

            if type == "response_item" {
                guard let payload = record["payload"]?.objectValue,
                      let payloadType = payload["type"]?.stringValue
                else {
                    continue
                }
                if payloadType == "message" {
                    let roleText = payload["role"]?.stringValue
                    let role: HarnessMessageRole
                    if roleText == "user" {
                        role = .user
                    } else if roleText == "assistant" {
                        role = .assistant
                    } else {
                        continue
                    }
                    guard let contentValue = payload["content"] else { continue }
                    if let text = contentValue.stringValue {
                        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            appendMessage(HarnessMessage(
                                role: role,
                                text: text,
                                kind: .text,
                                timestamp: timestamp
                            ))
                        }
                    } else if let blocks = contentValue.arrayValue {
                        for blockValue in blocks {
                            guard let block = blockValue.objectValue,
                                  let blockType = block["type"]?.stringValue,
                                  ["input_text", "output_text", "text"].contains(blockType),
                                  let text = block["text"]?.stringValue,
                                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            else {
                                continue
                            }
                            appendMessage(HarnessMessage(
                                role: role,
                                text: text,
                                kind: .text,
                                timestamp: timestamp
                            ))
                        }
                    }
                } else if payloadType == "function_call" {
                    let rawName = payload["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let name = rawName.isEmpty ? "shell" : rawName
                    let detail = CodexToolSummary.argumentsSummary(payload["arguments"]?.stringValue)
                    let display = (detail?.isEmpty == false) ? "\(name) › \(detail ?? "")" : name
                    appendMessage(HarnessMessage(
                        role: .tool,
                        text: display,
                        kind: .tool(name: name, detail: detail),
                        timestamp: timestamp
                    ))
                }
            } else if type == "event_msg" {
                guard let payload = record["payload"]?.objectValue,
                      let payloadType = payload["type"]?.stringValue,
                      payloadType == "user_message" || payloadType == "agent_message",
                      let text = payload["message"]?.stringValue,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else {
                    continue
                }
                appendMessage(HarnessMessage(
                    role: payloadType == "user_message" ? .user : .assistant,
                    text: text,
                    kind: .text,
                    timestamp: timestamp
                ))
            }
        }

        return HarnessTranscript(messages: messages, truncated: truncated)
    }

    private static func summary(content: String, path: String) -> HarnessSessionSummary {
        var sessionID: String?
        var directory: String?
        var titleSource: String?
        var metaTimestamp: Date?
        var latestDate: Date?

        for rawLine in content.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            guard let value = JSONValue.parse(Data(line.utf8)),
                  let record = value.objectValue
            else {
                continue
            }
            let type = record["type"]?.stringValue
            let payload = record["payload"]?.objectValue
            let timestamp = parseDate(record["timestamp"]?.stringValue)
                ?? (type == "session_meta" ? parseDate(payload?["timestamp"]?.stringValue) : nil)
            if let timestamp {
                if latestDate == nil || timestamp > latestDate! {
                    latestDate = timestamp
                }
                if type == "session_meta", metaTimestamp == nil {
                    metaTimestamp = timestamp
                }
            }

            if type == "session_meta", let payload {
                if sessionID == nil,
                   let rawID = payload["id"]?.stringValue,
                   !rawID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    sessionID = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if directory == nil,
                   let rawCwd = payload["cwd"]?.stringValue,
                   !rawCwd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    directory = rawCwd.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if titleSource == nil,
                   let rawTitle = payload["title"]?.stringValue,
                   !rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    titleSource = rawTitle
                }
            }
            if latestDate == nil { latestDate = metaTimestamp }

            guard titleSource == nil else { continue }
            if type == "event_msg", let payload, payload["type"]?.stringValue == "user_message",
               let text = payload["message"]?.stringValue,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                titleSource = text
            } else if type == "response_item", let payload,
                      payload["type"]?.stringValue == "message",
                      payload["role"]?.stringValue == "user"
            {
                guard let contentValue = payload["content"] else { continue }
                if let text = contentValue.stringValue {
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        titleSource = text
                    }
                } else if let blocks = contentValue.arrayValue {
                    for blockValue in blocks {
                        guard let block = blockValue.objectValue,
                              let blockType = block["type"]?.stringValue,
                              ["input_text", "output_text", "text"].contains(blockType),
                              let text = block["text"]?.stringValue,
                              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        else {
                            continue
                        }
                        titleSource = text
                        break
                    }
                }
            }
        }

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
        if collapsed.count <= CodexHarnessLimits.maxSessionTitleLength {
            return collapsed
        }
        return String(collapsed.prefix(CodexHarnessLimits.maxSessionTitleLength - 1)) + "…"
    }

    private static func filenameStem(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        if last.hasSuffix(".jsonl") {
            return String(last.dropLast(6))
        }
        return last
    }
}

struct CodexStreamDecoder {
    private var buffer = Data()
    private var startedItemIDs: Set<String> = []
    private var sawFailure = false
    private var emittedAnyEvent = false
    private(set) var sessionID: String?
    private(set) var malformedLineCount = 0
    private(set) var isFinished = false
    private(set) var sawTurnCompleted = false
    private var pendingCompletionEvents: [CompletionSourceEvent] = []
    private var sawAgentMessage = false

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

        var failureSuffix: [HarnessStreamEvent] = []
        if cancelled {
            failureSuffix = [.failed("cancelled")]
        } else if let exitCode, exitCode != 0 {
            failureSuffix = [.failed("exit(\(exitCode))")]
        } else if sawFailure {
            failureSuffix = []
        } else if !sawTurnCompleted {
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
        } else if sawFailure {
            pendingCompletionEvents.append(.mainFailed)
        } else if !sawTurnCompleted {
            pendingCompletionEvents.append(.mainFailed)
        } else if sawAgentMessage {
            pendingCompletionEvents.append(.parentWoke)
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
        case "thread.started":
            guard sessionID == nil else { return [] }
            let candidate = nonEmptyString(record["thread_id"]) ?? nonEmptyString(record["threadId"])
            guard let candidate else { return [] }
            sessionID = candidate
            emittedAnyEvent = true
            pendingCompletionEvents.append(.mainRunStarted)
            return [.sessionStarted(sessionID: candidate, model: nil)]

        case "turn.started":
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            return []

        case "item.started", "item.completed":
            guard let item = record["item"]?.objectValue,
                  let itemType = item["type"]?.stringValue
            else {
                return []
            }
            let itemID = nonEmptyString(item["id"])
            let isCompleted = type == "item.completed"
            let normalized = itemType
                .replacingOccurrences(of: "_", with: "")
                .lowercased()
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
            switch itemType {
            case "agent_message":
                guard isCompleted,
                      let text = item["text"]?.stringValue,
                      !text.isEmpty
                else {
                    return []
                }
                sawAgentMessage = true
                emittedAnyEvent = true
                return [.assistantText(text)]

            case "reasoning":
                return []

            case "command_execution", "file_change", "mcp_tool_call", "web_search":
                let summary = CodexToolSummary.itemSummary(type: itemType, item: item)
                if !isCompleted {
                    if let itemID { startedItemIDs.insert(itemID) }
                    emittedAnyEvent = true
                    return [.toolStarted(name: itemType, detail: summary)]
                }
                let base = nonEmptyString(item["status"]) ?? "completed"
                let status: String
                if let code = item["exit_code"]?.intValue {
                    status = "\(base) (exit \(code))"
                } else {
                    status = base
                }
                emittedAnyEvent = true
                if let itemID, startedItemIDs.contains(itemID) {
                    return [.toolFinished(name: itemType, status: status)]
                }
                return [
                    .toolStarted(name: itemType, detail: summary),
                    .toolFinished(name: itemType, status: status)
                ]

            default:
                return []
            }

        case "turn.completed":
            guard !sawTurnCompleted else { return [] }
            sawTurnCompleted = true
            emittedAnyEvent = true
            pendingCompletionEvents.append(.mainIntermediateTaskEnded)
            var events: [HarnessStreamEvent] = []
            if let usage = record["usage"]?.objectValue {
                let input = usage["input_tokens"]?.intValue
                let output = usage["output_tokens"]?.intValue
                let cached = usage["cached_input_tokens"]?.intValue
                let reasoning = usage["reasoning_output_tokens"]?.intValue
                if input != nil || output != nil || cached != nil || reasoning != nil {
                    events.append(.usage(HarnessTokenUsage(
                        input: input,
                        output: output,
                        cached: cached,
                        reasoning: reasoning
                    )))
                }
            }
            events.append(.result(text: nil, sessionID: sessionID, isError: false))
            return events

        case "turn.failed":
            let error = record["error"]?.objectValue
            let message = nonEmptyString(error?["message"]) ?? "turn.failed"
            sawFailure = true
            emittedAnyEvent = true
            return [.failed(message)]

        case "error":
            let message = nonEmptyString(record["message"]) ?? "error"
            sawFailure = true
            emittedAnyEvent = true
            return [.failed(message)]

        default:
            return []
        }
    }

    private func nonEmptyString(_ value: JSONValue?) -> String? {
        guard let raw = value?.stringValue, !raw.isEmpty else { return nil }
        return raw
    }
}

enum HarnessStreamDecoderBox {
    case claude(ClaudeStreamDecoder)
    case codex(CodexStreamDecoder)
    case antigravity(AntigravityStreamDecoder)
    case openCode(OpenCodeStreamDecoder)

    mutating func consume(_ data: Data) -> [HarnessStreamEvent] {
        switch self {
        case .claude(var decoder):
            let events = decoder.consume(data)
            self = .claude(decoder)
            return events
        case .codex(var decoder):
            let events = decoder.consume(data)
            self = .codex(decoder)
            return events
        case .antigravity(var decoder):
            let events = decoder.consume(data)
            self = .antigravity(decoder)
            return events
        case .openCode(var decoder):
            let events = decoder.consume(data)
            self = .openCode(decoder)
            return events
        }
    }

    mutating func finish(exitCode: Int?, cancelled: Bool = false) -> [HarnessStreamEvent] {
        switch self {
        case .claude(var decoder):
            let events = decoder.finish(exitCode: exitCode, cancelled: cancelled)
            self = .claude(decoder)
            return events
        case .codex(var decoder):
            let events = decoder.finish(exitCode: exitCode, cancelled: cancelled)
            self = .codex(decoder)
            return events
        case .antigravity(var decoder):
            let events = decoder.finish(exitCode: exitCode, cancelled: cancelled)
            self = .antigravity(decoder)
            return events
        case .openCode(var decoder):
            let events = decoder.finish(exitCode: exitCode, cancelled: cancelled)
            self = .openCode(decoder)
            return events
        }
    }

    mutating func drainPendingControlWrites() -> [Data] {
        switch self {
        case .claude(var decoder):
            let writes = decoder.drainPendingControlWrites()
            self = .claude(decoder)
            return writes
        case .codex, .antigravity, .openCode:
            return []
        }
    }

    mutating func drainCompletionEvents() -> [CompletionSourceEvent] {
        switch self {
        case .claude(var decoder):
            let events = decoder.drainCompletionEvents()
            self = .claude(decoder)
            return events
        case .codex(var decoder):
            let events = decoder.drainCompletionEvents()
            self = .codex(decoder)
            return events
        case .antigravity(var decoder):
            let events = decoder.drainCompletionEvents()
            self = .antigravity(decoder)
            return events
        case .openCode(var decoder):
            let events = decoder.drainCompletionEvents()
            self = .openCode(decoder)
            return events
        }
    }
}
