import Foundation

/// Why the data for a direct SSH terminal cannot be used.
enum SSHProfileError: Error, Equatable {
    case emptyHost
    case invalidHost
    case emptyUser
    case invalidUser
    case invalidPort

    var message: String {
        switch self {
        case .emptyHost:
            return L("Escribe la IP o el nombre del equipo.", "Type the device's IP or host name.")
        case .invalidHost:
            return L("La IP o el nombre del equipo no es válido.", "The device's IP or host name is not valid.")
        case .emptyUser:
            return L("Escribe el usuario.", "Type the username.")
        case .invalidUser:
            return L("El usuario no es válido.", "The username is not valid.")
        case .invalidPort:
            return L("El puerto tiene que estar entre 1 y 65535.", "The port must be between 1 and 65535.")
        }
    }
}

/// Destination of a direct SSH terminal: the device's IP or host name, the
/// port and the username. The password is kept apart, in the Keychain, under
/// `keychainAccount`.
struct SSHProfile: Identifiable, Hashable, Codable {
    let id: UUID
    let host: String
    let port: Int
    let username: String

    init(
        id: UUID = UUID(),
        host: String,
        port: Int = 22,
        username: String
    ) {
        self.id = id
        self.host = host
        self.port = port
        self.username = username
    }

    /// What the tab and the sheet call it: `usuario@equipo`, with the port
    /// only when it is not 22.
    var displayName: String {
        let suffix = port == 22 ? "" : ":\(port)"
        return "\(username)@\(host)\(suffix)"
    }

    /// Entry of this profile's password in the Keychain.
    var keychainAccount: String {
        "ssh-\(id.uuidString)"
    }

    /// Reads the fields of the sheet. An empty port means 22.
    static func parse(
        host: String,
        port: String = "22",
        username: String
    ) -> Result<SSHProfile, SSHProfileError> {
        let hostValue = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hostValue.isEmpty else { return .failure(.emptyHost) }
        guard isValid(hostValue) else { return .failure(.invalidHost) }

        let userValue = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userValue.isEmpty else { return .failure(.emptyUser) }
        guard isValid(userValue) else { return .failure(.invalidUser) }

        let portText = port.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedPort: Int
        if portText.isEmpty {
            parsedPort = 22
        } else {
            guard portText.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let number = Int(portText),
                  (1...65535).contains(number)
            else {
                return .failure(.invalidPort)
            }
            parsedPort = number
        }

        return .success(SSHProfile(host: hostValue, port: parsedPort, username: userValue))
    }

    /// An IP (IPv4 or IPv6), a host name or a Tailscale name: no spaces and
    /// no control characters that would break the connection.
    private static func isValid(_ value: String) -> Bool {
        !value.contains(where: { $0.isWhitespace })
            && !value.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
    }
}

/// Saved SSH servers, kept on the device next to the OpenCode servers.
/// Passwords are not here: each profile keeps its password in the Keychain
/// under `keychainAccount`.
enum SSHProfileStore {
    private static let key = "opencode.ssh.servers.v1"

    static func load(defaults: UserDefaults = .standard) -> [SSHProfile] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SSHProfile].self, from: data)) ?? []
    }

    static func save(_ profiles: [SSHProfile], defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        defaults.set(data, forKey: key)
    }

    /// Saves a server and returns the one kept: one with the same id is
    /// updated, one with the same host, port and user replaces it keeping
    /// its id and password, and a new one is added at the end.
    @discardableResult
    static func upsert(_ profile: SSHProfile, defaults: UserDefaults = .standard) -> SSHProfile {
        var profiles = load(defaults: defaults)

        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
            save(profiles, defaults: defaults)
            return profile
        }

        if let index = profiles.firstIndex(where: {
            $0.host.lowercased() == profile.host.lowercased()
                && $0.port == profile.port
                && $0.username == profile.username
        }) {
            let updated = SSHProfile(
                id: profiles[index].id,
                host: profile.host,
                port: profile.port,
                username: profile.username
            )
            profiles[index] = updated
            save(profiles, defaults: defaults)
            return updated
        }

        profiles.append(profile)
        save(profiles, defaults: defaults)
        return profile
    }

    static func remove(id: UUID, defaults: UserDefaults = .standard) {
        var profiles = load(defaults: defaults)
        profiles.removeAll { $0.id == id }
        save(profiles, defaults: defaults)
    }
}
