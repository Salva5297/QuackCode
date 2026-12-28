import Foundation

/// Persistent, server-like protocol a CLI harness exposes. QuackCode drives
/// these over the SSH process's stdin/stdout the same way it talks to the
/// OpenCode HTTP server; OpenCode offers both, and its harness connections use
/// ACP while its Servers section keeps using `opencode serve`.
enum HarnessServerMode: String, Codable, Equatable, CaseIterable, Sendable {
    case streamJSON
    case appServer
    case acp
    case http

    var displayName: String {
        switch self {
        case .streamJSON:
            return L("stream-json interactivo", "interactive stream-json")
        case .appServer:
            return L("app-server JSON-RPC", "app-server JSON-RPC")
        case .acp:
            return L("Agent Client Protocol (ACP)", "Agent Client Protocol (ACP)")
        case .http:
            return L("servidor HTTP", "HTTP server")
        }
    }

    /// Subcommand that starts this server mode, when it is a subcommand
    /// (`codex app-server`, `agy acp`, `opencode acp`).
    var subcommand: String? {
        switch self {
        case .appServer:
            return "app-server"
        case .acp:
            return "acp"
        case .streamJSON, .http:
            return nil
        }
    }
}

extension HarnessKind {
    static let cliKinds: [HarnessKind] = [.claudeCode, .codex, .antigravity, .openCode]

    var isCLIKind: Bool {
        switch self {
        case .claudeCode, .codex, .antigravity, .openCode:
            return true
        case .localModel:
            return false
        }
    }

    var displayName: String {
        switch self {
        case .openCode:
            return "OpenCode"
        case .localModel:
            return "Local model"
        case .claudeCode:
            return "Claude Code"
        case .codex:
            return "Codex"
        case .antigravity:
            return "Antigravity"
        }
    }

    var defaultCommand: String? {
        switch self {
        case .claudeCode:
            return "claude"
        case .codex:
            return "codex"
        case .antigravity:
            return "agy"
        case .openCode:
            return "opencode"
        case .localModel:
            return nil
        }
    }

    /// Server modes this harness offers. The chat uses `serverMode` (the
    /// first one); every CLI kind here has one so it can be driven as a
    /// persistent server instead of one-shot commands alone.
    var serverModes: [HarnessServerMode] {
        switch self {
        case .claudeCode:
            return [.streamJSON]
        case .codex:
            return [.appServer]
        case .antigravity:
            return [.acp]
        case .openCode:
            return [.acp, .http]
        case .localModel:
            return []
        }
    }

    var serverMode: HarnessServerMode? {
        serverModes.first
    }

    var capabilities: HarnessCapabilities? {
        switch self {
        case .claudeCode:
            return HarnessCapabilities(
                supportsNativeSessions: true,
                supportsStructuredStream: true,
                supportsHeadlessPrompt: true,
                supportsResume: true,
                supportsQuestions: true,
                supportsMultiSelectQuestions: true,
                defaultCommand: "claude",
                postures: [.readOnly, .workspaceWrite],
                configSources: [
                    "CLAUDE.md",
                    "AGENTS.md",
                    ".claude/settings.json",
                    ".claude/agents",
                    ".mcp.json"
                ]
            )
        case .codex:
            return HarnessCapabilities(
                supportsNativeSessions: true,
                supportsStructuredStream: true,
                supportsHeadlessPrompt: true,
                supportsResume: true,
                supportsQuestions: true,
                supportsMultiSelectQuestions: false,
                defaultCommand: "codex",
                postures: [.readOnly, .workspaceWrite],
                configSources: [
                    "AGENTS.md",
                    ".codex/config.toml",
                    ".agents/skills"
                ]
            )
        case .antigravity:
            return HarnessCapabilities(
                supportsNativeSessions: false,
                supportsStructuredStream: true,
                supportsHeadlessPrompt: true,
                supportsResume: false,
                supportsQuestions: true,
                supportsMultiSelectQuestions: true,
                defaultCommand: "agy",
                postures: [.readOnly, .workspaceWrite],
                configSources: [
                    "AGENTS.md",
                    ".agents/hooks.json",
                    ".gemini/config/mcp_config.json",
                    ".agents/skills"
                ]
            )
        case .openCode:
            return HarnessCapabilities(
                supportsNativeSessions: false,
                supportsStructuredStream: true,
                supportsHeadlessPrompt: true,
                supportsResume: false,
                supportsQuestions: true,
                supportsMultiSelectQuestions: true,
                defaultCommand: "opencode",
                postures: [.readOnly, .workspaceWrite],
                configSources: [
                    "AGENTS.md",
                    "opencode.json",
                    ".config/opencode/opencode.json",
                    ".agents/skills"
                ]
            )
        case .localModel:
            return nil
        }
    }

    var postures: [HarnessPosture] {
        capabilities?.postures ?? []
    }
}

enum HarnessPosture: String, Codable, CaseIterable, Equatable, Sendable {
    case readOnly
    case workspaceWrite

    var displayName: String {
        switch self {
        case .readOnly:
            return L("Solo lectura", "Read only")
        case .workspaceWrite:
            return L("Permitir cambios", "Allow workspace edits")
        }
    }
}

struct HarnessCapabilities: Equatable, Sendable {
    let supportsNativeSessions: Bool
    let supportsStructuredStream: Bool
    let supportsHeadlessPrompt: Bool
    let supportsResume: Bool
    let supportsQuestions: Bool
    let supportsMultiSelectQuestions: Bool
    let defaultCommand: String
    let postures: [HarnessPosture]
    let configSources: [String]
}

struct HarnessConnection: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var kind: HarnessKind
    var host: String
    var port: Int
    var username: String
    var directory: String
    var command: String
    var model: String?
    var posture: HarnessPosture
    var isDemo: Bool
    var lastChecked: Date?
    var lastVersion: String?

    init(
        id: UUID = UUID(),
        name: String = "",
        kind: HarnessKind = .claudeCode,
        host: String = "",
        port: Int = 22,
        username: String = "",
        directory: String = "",
        command: String = "",
        model: String? = nil,
        posture: HarnessPosture = .readOnly,
        isDemo: Bool = false,
        lastChecked: Date? = nil,
        lastVersion: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.host = host
        self.port = port
        self.username = username
        self.directory = directory
        self.command = command
        self.model = model
        self.posture = posture
        self.isDemo = isDemo
        self.lastChecked = lastChecked
        self.lastVersion = lastVersion
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, host, port, username, directory, command, model
        case posture, isDemo, lastChecked, lastVersion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decodeIfPresent(HarnessKind.self, forKey: .kind) ?? .claudeCode
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.kind = kind
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.host = try container.decodeIfPresent(String.self, forKey: .host) ?? ""
        self.port = try container.decodeIfPresent(Int.self, forKey: .port) ?? 22
        self.username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        self.directory = try container.decodeIfPresent(String.self, forKey: .directory) ?? ""
        let decodedCommand = try container.decodeIfPresent(String.self, forKey: .command) ?? ""
        self.command = decodedCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (kind.defaultCommand ?? "")
            : decodedCommand
        self.model = try container.decodeIfPresent(String.self, forKey: .model)
        self.posture = try container.decodeIfPresent(HarnessPosture.self, forKey: .posture) ?? .readOnly
        self.isDemo = try container.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
        self.lastChecked = try container.decodeIfPresent(Date.self, forKey: .lastChecked)
        self.lastVersion = try container.decodeIfPresent(String.self, forKey: .lastVersion)
    }

    var keychainAccount: String {
        "harness-\(id.uuidString)"
    }

    var isCLIKind: Bool {
        kind.isCLIKind
    }

    var serverMode: HarnessServerMode? {
        kind.serverMode
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if isDemo { return "Demo \(kind.displayName)" }
        if !username.isEmpty, !host.isEmpty {
            return "\(kind.displayName) · \(username)@\(host)"
        }
        return kind.displayName
    }

    var sshProfile: SSHProfile {
        SSHProfile(id: id, host: host, port: port, username: username)
    }

    static func validate(
        name: String,
        kind: HarnessKind,
        host: String,
        port: Int,
        username: String,
        directory: String,
        command: String,
        model: String?,
        posture: HarnessPosture = .readOnly,
        isDemo: Bool = false,
        id: UUID = UUID()
    ) -> Result<HarnessConnection, HarnessConnectionError> {
        guard kind.isCLIKind else {
            return .failure(.unsupportedKind)
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)

        if isDemo {
            return .success(HarnessConnection(
                id: id,
                name: trimmedName.isEmpty ? "Demo \(kind.displayName)" : trimmedName,
                kind: kind,
                host: "demo",
                port: 22,
                username: "demo",
                directory: "/demo",
                command: kind.defaultCommand ?? "demo",
                model: nil,
                posture: posture,
                isDemo: true,
                lastChecked: nil,
                lastVersion: nil
            ))
        }

        let hostValue = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hostValue.isEmpty else { return .failure(.emptyHost) }
        guard !hostValue.contains(where: { $0.isWhitespace }), !containsControl(hostValue) else {
            return .failure(.invalidHost)
        }

        let userValue = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userValue.isEmpty else { return .failure(.emptyUser) }
        guard !userValue.contains(where: { $0.isWhitespace }), !containsControl(userValue) else {
            return .failure(.invalidUser)
        }

        guard (1...65535).contains(port) else {
            return .failure(.invalidPort)
        }

        guard !containsControl(directory) else {
            return .failure(.invalidDirectory)
        }
        var directoryValue = directory.trimmingCharacters(in: .whitespaces)
        guard !directoryValue.isEmpty, directoryValue.hasPrefix("/") else {
            return .failure(.invalidDirectory)
        }
        while directoryValue.count > 1, directoryValue.hasSuffix("/") {
            directoryValue.removeLast()
        }

        let commandValue = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !commandValue.isEmpty,
              commandValue.allSatisfy({ commandCharacters.contains($0) })
        else {
            return .failure(.invalidCommand)
        }

        var modelValue: String?
        if let rawModel = model {
            let trimmedModel = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedModel.isEmpty {
                guard trimmedModel.allSatisfy({ modelCharacters.contains($0) }) else {
                    return .failure(.invalidModel)
                }
                modelValue = trimmedModel
            }
        }

        return .success(HarnessConnection(
            id: id,
            name: trimmedName,
            kind: kind,
            host: hostValue,
            port: port,
            username: userValue,
            directory: directoryValue,
            command: commandValue,
            model: modelValue,
            posture: posture,
            isDemo: false,
            lastChecked: nil,
            lastVersion: nil
        ))
    }

    private static let commandCharacters =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_./-"
    private static let modelCharacters =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._:/-"

    private static func containsControl(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }
}

enum HarnessConnectionError: Error, Equatable, Sendable, LocalizedError {
    case unsupportedKind
    case emptyHost
    case invalidHost
    case emptyUser
    case invalidUser
    case invalidPort
    case invalidDirectory
    case invalidCommand
    case invalidModel

    var message: String {
        switch self {
        case .unsupportedKind:
            return L(
                "Tipo de arnés no compatible con SSH.",
                "This harness kind does not support SSH connections."
            )
        case .emptyHost:
            return L(
                "Escribe la IP o el nombre del equipo.",
                "Type the device's IP or host name."
            )
        case .invalidHost:
            return L(
                "La IP o el nombre del equipo no es válido.",
                "The device's IP or host name is not valid."
            )
        case .emptyUser:
            return L("Escribe el usuario SSH.", "Type the SSH user.")
        case .invalidUser:
            return L("El usuario SSH no es válido.", "The SSH user is not valid.")
        case .invalidPort:
            return L(
                "El puerto tiene que estar entre 1 y 65535.",
                "The port must be between 1 and 65535."
            )
        case .invalidDirectory:
            return L(
                "La carpeta debe ser una ruta absoluta.",
                "The directory must be an absolute path."
            )
        case .invalidCommand:
            return L(
                "El comando no es válido. Usa letras, números y . _ / -.",
                "The command is not valid. Use letters, numbers and . _ / -."
            )
        case .invalidModel:
            return L(
                "El modelo no es válido. Usa letras, números y . _ : / -.",
                "The model is not valid. Use letters, numbers and . _ : / -."
            )
        }
    }

    var errorDescription: String? { message }
}

enum HarnessConnectionStore {
    static let storageKey = "opencode.harness.connections.v1"

    static func load(defaults: UserDefaults = .standard) -> [HarnessConnection] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([HarnessConnection].self, from: data)
        else {
            return []
        }
        return decoded.filter { $0.kind.isCLIKind }
    }

    static func save(_ connections: [HarnessConnection], defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(connections) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func upsert(
        _ connection: HarnessConnection,
        in connections: [HarnessConnection]
    ) -> [HarnessConnection] {
        var updated = connections
        if let index = updated.firstIndex(where: { $0.id == connection.id }) {
            updated[index] = connection
        } else {
            updated.append(connection)
        }
        return updated
    }

    static func remove(id: UUID, from connections: [HarnessConnection]) -> [HarnessConnection] {
        connections.filter { $0.id != id }
    }
}

enum HarnessCheckFailure: Error, Equatable, Sendable, LocalizedError {
    case directoryMissing
    case commandNotFound
    case executionFailed(exitCode: Int, line: String?)

    var message: String {
        switch self {
        case .directoryMissing:
            return L(
                "La carpeta no existe en el servidor.",
                "The directory does not exist on the server."
            )
        case .commandNotFound:
            return L(
                "No se encontró el comando en el servidor.",
                "The command was not found on the server."
            )
        case .executionFailed(let exitCode, let line):
            if let line, !line.isEmpty {
                return L(
                    "El comando falló (código \(exitCode)): \(line)",
                    "The command failed (code \(exitCode)): \(line)"
                )
            }
            return L(
                "El comando falló (código \(exitCode)).",
                "The command failed (code \(exitCode))."
            )
        }
    }

    var errorDescription: String? { message }
}

struct HarnessCheckResult: Equatable, Sendable {
    let kind: HarnessKind
    let executablePath: String?
    let version: String?
    let directoryExists: Bool
    let configFound: Bool
    let failure: HarnessCheckFailure?

    init(
        kind: HarnessKind,
        executablePath: String?,
        version: String?,
        directoryExists: Bool,
        configFound: Bool = false,
        failure: HarnessCheckFailure? = nil
    ) {
        self.kind = kind
        self.executablePath = executablePath
        self.version = version
        self.directoryExists = directoryExists
        self.configFound = configFound
        self.failure = failure
    }

    var succeeded: Bool {
        failure == nil && directoryExists && executablePath != nil && version != nil
    }
}

enum HarnessConfigCategory: String, Codable, CaseIterable, Equatable, Sendable {
    case instructions
    case settings
    case hooks
    case mcp
    case agents
    case skills
    case other
}

struct HarnessConfigItem: Identifiable, Equatable, Sendable {
    let id: String
    let category: HarnessConfigCategory
    let name: String
    let detail: String?
    let path: String?
    let scope: String?

    init(
        id: String,
        category: HarnessConfigCategory,
        name: String,
        detail: String? = nil,
        path: String? = nil,
        scope: String? = nil
    ) {
        self.id = id
        self.category = category
        self.name = name
        self.detail = detail
        self.path = path
        self.scope = scope
    }
}
