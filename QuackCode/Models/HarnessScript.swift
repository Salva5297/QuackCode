import Foundation

enum ShellQuote {
    static func single(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum CommandFrameEvent: Equatable, Sendable {
    case output(Data)
    case exited(Int)
}

enum CommandFramingError: Error, Equatable, Sendable {
    case missingSentinel
    case truncated
}

struct CommandOutputFramer {
    static let maxPayloadBytes = 4 * 1024 * 1024
    static let markerReserveBytes = 64

    static func makeNonce() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))
    }

    let nonce: String
    let maxPayloadBytes: Int
    let streaming: Bool

    private var buffer = Data()
    private var finalizedPayload = Data()
    private var markerSeen = false
    private var didTruncate = false
    private var streamingFinished = false
    private(set) var exitCode: Int?

    init(nonce: String, maxPayloadBytes: Int = CommandOutputFramer.maxPayloadBytes, streaming: Bool = false) {
        self.nonce = nonce
        self.maxPayloadBytes = maxPayloadBytes
        self.streaming = streaming
    }

    var payload: Data { finalizedPayload }
    var isFinished: Bool { markerSeen }
    var isTruncated: Bool { didTruncate }

    mutating func consume(_ data: Data) -> [CommandFrameEvent] {
        if streaming {
            return consumeStreaming(data)
        }
        guard !markerSeen, !didTruncate, !data.isEmpty else { return [] }
        buffer.append(data)

        let bytes = [UInt8](buffer)
        let prefix = "__QC_DONE_\(nonce) "
        var lineStart = 0
        while lineStart < bytes.count {
            guard let newlineIndex = bytes[lineStart...].firstIndex(of: 10) else {
                break
            }
            var contentEnd = newlineIndex
            if contentEnd > lineStart, bytes[contentEnd - 1] == 13 {
                contentEnd -= 1
            }
            let line = String(decoding: bytes[lineStart..<contentEnd], as: UTF8.self)
            if let code = markerCode(in: line, prefix: prefix) {
                let before = Data(bytes[0..<lineStart])
                guard finalize(payloadBeforeMarker: before, code: code) else {
                    return []
                }
                var events: [CommandFrameEvent] = []
                if !finalizedPayload.isEmpty {
                    events.append(.output(finalizedPayload))
                }
                events.append(.exited(code))
                return events
            }
            lineStart = newlineIndex + 1
        }

        if buffer.count > maxPayloadBytes + Self.markerReserveBytes {
            didTruncate = true
            buffer.removeAll(keepingCapacity: false)
        }
        return []
    }

    mutating func finish() -> CommandFramingError? {
        if streaming { streamingFinished = true }
        if markerSeen { return nil }
        return didTruncate ? .truncated : .missingSentinel
    }

    // Streaming: emit complete payload lines as they arrive.
    private mutating func consumeStreaming(_ data: Data) -> [CommandFrameEvent] {
        guard !markerSeen, !didTruncate, !streamingFinished, !data.isEmpty else { return [] }
        buffer.append(data)
        let bytes = [UInt8](buffer)
        let prefix = "__QC_DONE_\(nonce) "
        let bufferLimit = maxPayloadBytes + Self.markerReserveBytes
        var events: [CommandFrameEvent] = []
        var cursor = 0

        while cursor < bytes.count {
            guard let newlineIndex = bytes[cursor...].firstIndex(of: 10) else { break }
            var contentEnd = newlineIndex
            if contentEnd > cursor, bytes[contentEnd - 1] == 13 {
                contentEnd -= 1
            }
            let line = String(decoding: bytes[cursor..<contentEnd], as: UTF8.self)
            if let code = markerCode(in: line, prefix: prefix) {
                buffer.removeAll(keepingCapacity: false)
                exitCode = code
                markerSeen = true
                events.append(.exited(code))
                return events
            }
            let lineBytes = Data(bytes[cursor...newlineIndex])
            if finalizedPayload.count + lineBytes.count > maxPayloadBytes {
                didTruncate = true
                buffer.removeAll(keepingCapacity: false)
                return events
            }
            finalizedPayload.append(lineBytes)
            events.append(.output(lineBytes))
            cursor = newlineIndex + 1
        }

        if cursor < bytes.count {
            buffer = Data(bytes[cursor...])
        } else {
            buffer.removeAll(keepingCapacity: false)
        }
        if finalizedPayload.count + buffer.count > bufferLimit {
            didTruncate = true
            buffer.removeAll(keepingCapacity: false)
        }
        return events
    }

    private func markerCode(in line: String, prefix: String) -> Int? {
        guard line.hasPrefix(prefix) else { return nil }
        let rest = line.dropFirst(prefix.count)
        guard !rest.isEmpty,
              rest.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(String(rest))
        else {
            return nil
        }
        return value
    }

    private mutating func finalize(payloadBeforeMarker: Data, code: Int) -> Bool {
        var value = payloadBeforeMarker
        if value.count >= 2, value[value.index(value.endIndex, offsetBy: -2)] == 13,
           value[value.index(before: value.endIndex)] == 10 {
            value.removeLast(2)
        } else if value.count >= 1, value[value.index(before: value.endIndex)] == 10 {
            value.removeLast()
        }
        guard value.count <= maxPayloadBytes else {
            didTruncate = true
            buffer.removeAll(keepingCapacity: false)
            return false
        }
        finalizedPayload = value
        exitCode = code
        markerSeen = true
        buffer.removeAll(keepingCapacity: false)
        return true
    }
}

enum HarnessCommandBuilder {
    static let checkTimeout: TimeInterval = 15

    static func check(
        kind: HarnessKind,
        command: String,
        directory: String,
        nonce: String
    ) -> String {
        let quotedDirectory = ShellQuote.single(directory)
        let quotedCommand = ShellQuote.single(command)
        let lines = [
            "cd \(quotedDirectory) >/dev/null 2>&1 && printf 'DIR_OK\\n' || printf 'DIR_MISSING\\n'",
            "CMD_PATH=$(command -v \(quotedCommand) 2>/dev/null || true)",
            "if [ -n \"$CMD_PATH\" ]; then printf 'CMD %s\\n' \"$CMD_PATH\"; else printf 'CMD\\n'; fi",
            "VERSION_OUTPUT=$(\(quotedCommand) --version 2>&1)",
            "VERSION_STATUS=$?",
            "VERSION_LINE=$(printf '%s\\n' \"$VERSION_OUTPUT\" | head -n 1)",
            "printf 'VERSION %s\\n' \"$VERSION_LINE\"",
            "printf '\\n__QC_DONE_\(nonce) %d\\n' \"$VERSION_STATUS\""
        ]
        return lines.joined(separator: "\n")
    }
}

enum HarnessCheckParser {
    static func parse(
        output: String,
        exitCode: Int,
        kind: HarnessKind
    ) -> HarnessCheckResult {
        let lines = output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("__QC_DONE_") }

        let directoryExists = lines.contains("DIR_OK")
        let executablePath = firstValue(in: lines, prefix: "CMD ")
        let version = firstValue(in: lines, prefix: "VERSION ")

        let failure: HarnessCheckFailure?
        if !directoryExists {
            failure = .directoryMissing
        } else if executablePath == nil {
            failure = .commandNotFound
        } else if exitCode != 0 || version == nil {
            failure = .executionFailed(exitCode: exitCode, line: version)
        } else {
            failure = nil
        }

        return HarnessCheckResult(
            kind: kind,
            executablePath: executablePath,
            version: version,
            directoryExists: directoryExists,
            configFound: false,
            failure: failure
        )
    }

    private static func firstValue(in lines: [String], prefix: String) -> String? {
        for line in lines where line.hasPrefix(prefix) {
            let value = String(line.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }
}

struct HarnessCommandRequest: Equatable, Sendable {
    let profile: SSHProfile
    let script: String
    let nonce: String
    /// In-memory SSH password for this run only; never stored, logged or interpolated.
    let password: String
    let timeout: TimeInterval?
    let streaming: Bool

    init(
        profile: SSHProfile,
        script: String,
        nonce: String,
        password: String = "",
        timeout: TimeInterval? = nil,
        streaming: Bool = false
    ) {
        self.profile = profile
        self.script = script
        self.nonce = nonce
        self.password = password
        self.timeout = timeout
        self.streaming = streaming
    }
}

enum HarnessCommandEvent: Equatable, Sendable {
    case output(Data)
    case exited(Int)
    case missingSentinel
}

protocol HarnessCommandTransport: Sendable {
    func run(request: HarnessCommandRequest) -> AsyncThrowingStream<HarnessCommandEvent, Error>
}

enum HarnessRunError: Error, Equatable, Sendable, LocalizedError {
    case connectionClosed
    case authenticationFailed
    case passwordNotSupported
    case unreachable
    case timedOut
    case invalidChannel
    case missingPassword
    case missingSentinel
    case truncated
    case cancelled
    case unsupportedKind
    case commandFailed(Int)

    var message: String {
        switch self {
        case .connectionClosed:
            return L("La conexión SSH se cerró.", "The SSH connection closed.")
        case .authenticationFailed:
            return L("Usuario o contraseña incorrectos.", "Wrong username or password.")
        case .passwordNotSupported:
            return L(
                "El servidor no acepta autenticación por contraseña.",
                "The server does not accept password authentication."
            )
        case .unreachable:
            return L(
                "No se pudo conectar con el servidor SSH.",
                "Could not connect to the SSH server."
            )
        case .timedOut:
            return L(
                "La conexión SSH tardó demasiado.",
                "The SSH connection took too long."
            )
        case .invalidChannel:
            return L(
                "El servidor rechazó la sesión SSH.",
                "The server rejected the SSH session."
            )
        case .missingPassword:
            return L("Escribe la contraseña SSH.", "Type the SSH password.")
        case .missingSentinel:
            return L(
                "La salida del comando no terminó correctamente.",
                "The command output did not finish correctly."
            )
        case .truncated:
            return L(
                "La salida del comando es demasiado grande.",
                "The command output is too large."
            )
        case .cancelled:
            return L(
                "Se canceló la conexión SSH.",
                "The SSH connection was cancelled."
            )
        case .unsupportedKind:
            return L(
                "Este tipo de arnés no está disponible todavía.",
                "This harness kind is not available yet."
            )
        case .commandFailed(let code):
            return L(
                "El comando terminó con código \(code).",
                "The command exited with code \(code)."
            )
        }
    }

    var errorDescription: String? { message }
}
