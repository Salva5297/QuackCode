import Foundation

/// Saved Git hosts. Only the non-secret fields are stored in UserDefaults;
/// tokens live in the Keychain under `GitHost.keychainAccount`.
enum GitHostStore {
    static let storageKey = "opencode.git.hosts.v1"
    static let activeKey = "opencode.git.active.v1"

    static func load(defaults: UserDefaults = .standard) -> [GitHost] {
        guard let data = defaults.data(forKey: storageKey),
              let hosts = try? JSONDecoder().decode([GitHost].self, from: data)
        else {
            return []
        }
        return hosts
    }

    static func save(_ hosts: [GitHost], defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(hosts) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func loadActiveID(defaults: UserDefaults = .standard) -> UUID? {
        guard let raw = defaults.string(forKey: activeKey) else { return nil }
        return UUID(uuidString: raw)
    }

    static func saveActiveID(_ id: UUID?, defaults: UserDefaults = .standard) {
        if let id {
            defaults.set(id.uuidString, forKey: activeKey)
        } else {
            defaults.removeObject(forKey: activeKey)
        }
    }

    /// Same provider and normalized base URL updates the existing host keeping
    /// its id; anything else is appended. Account fields are independent: a
    /// non-nil candidate value replaces the old one, nil keeps it.
    static func upsert(
        _ host: GitHost,
        in hosts: [GitHost]
    ) -> (hosts: [GitHost], id: UUID) {
        let normalized = GitHostURL.normalize(host.baseURL) ?? host.baseURL
        let trimmedName = host.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidateKey = GitHostURL.hostKey(baseURL: host.baseURL, provider: host.provider)
        var updated = hosts

        if let key = candidateKey,
           let index = updated.firstIndex(where: {
               GitHostURL.hostKey(baseURL: $0.baseURL, provider: $0.provider) == key
           }) {
            let existingID = updated[index].id
            updated[index].name = trimmedName
            updated[index].provider = host.provider
            updated[index].baseURL = normalized
            if let account = host.account { updated[index].account = account }
            if let accountName = host.accountName { updated[index].accountName = accountName }
            updated[index].isDemo = host.isDemo
            updated[index].lastUsed = host.lastUsed ?? updated[index].lastUsed
            return (updated, existingID)
        }

        var fresh = host
        fresh.name = trimmedName
        fresh.baseURL = normalized
        updated.append(fresh)
        return (updated, fresh.id)
    }

    static func remove(id: UUID, from hosts: [GitHost]) -> [GitHost] {
        hosts.filter { $0.id != id }
    }

    /// Picks the active host after removing `id`. `hosts` is the list before
    /// removal: the current host stays if it survives, otherwise the first
    /// remaining host (nil when none remain).
    static func activeID(
        afterRemoving id: UUID,
        from hosts: [GitHost],
        current: UUID?
    ) -> UUID? {
        let remaining = hosts.filter { $0.id != id }
        if let current, current != id, remaining.contains(where: { $0.id == current }) {
            return current
        }
        return remaining.first?.id
    }
}
