import Foundation

/// Command history for the Git CLI console. Newest command first; the store
/// only keeps command text, never tokens or API responses.
enum GitCLIHistory {
    static let storageKey = "opencode.git.history.v1"
    static let maxEntries = 50
    static let recentLimit = 5

    static func load(defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: storageKey) ?? []
    }

    static func save(_ entries: [String], defaults: UserDefaults = .standard) {
        defaults.set(entries, forKey: storageKey)
    }

    static func record(_ command: String, into entries: [String]) -> [String] {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        if entries.first == trimmed { return entries }
        var next = entries
        next.insert(trimmed, at: 0)
        if next.count > maxEntries {
            next = Array(next.prefix(maxEntries))
        }
        return next
    }

    static func recent(_ entries: [String]) -> [String] {
        Array(entries.prefix(recentLimit))
    }
}
