import Foundation

/// Last messages read for a chat, kept on disk so its tab shows the thread at
/// once when the app comes back while the server is read again.
///
/// The server is still the truth: this is only the last reading, and a chat
/// that has never been read has no cache. It lives in the caches folder, so it
/// does not travel in a backup or to another device.
struct ChatMessageCache {
    let directory: URL

    init(directory: URL = ChatMessageCache.defaultDirectory()) {
        self.directory = directory
    }

    static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("QuackCode", isDirectory: true)
            .appendingPathComponent("chat-messages", isDirectory: true)
    }

    func load(sessionID: String) -> [JSONValue] {
        guard let data = try? Data(contentsOf: file(for: sessionID)),
              let values = try? JSONDecoder().decode([JSONValue].self, from: data)
        else {
            return []
        }
        return values
    }

    func save(_ values: [JSONValue], sessionID: String) {
        guard !values.isEmpty else {
            remove(sessionID: sessionID)
            return
        }
        guard let data = try? JSONEncoder().encode(values) else { return }
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try? data.write(to: file(for: sessionID), options: .atomic)
    }

    func remove(sessionID: String) {
        try? FileManager.default.removeItem(at: file(for: sessionID))
    }

    private func file(for sessionID: String) -> URL {
        let safe = sessionID
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return directory.appendingPathComponent(safe + ".json")
    }
}
