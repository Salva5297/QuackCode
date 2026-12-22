import Foundation

extension Notification.Name {
    static let backgroundServerReachable = Notification.Name("opencode.backgroundServerReachable")
}

/// Lightweight reachability probe used by the existing background refresh
/// task. It reads the active saved server and asks the server for its info;
/// on success it tells the live app that the server can be resynced quietly.
/// It never persists anything or shows an error.
enum BackgroundConnectionProbe {
    static func run() async {
        let bookmarks = ServerBookmarksStorage.load()
        guard let activeID = ServerBookmarksStorage.loadActiveID(),
              let bookmark = bookmarks.first(where: { $0.id == activeID }),
              !bookmark.isDemo
        else {
            return
        }

        let savedPassword = Keychain.load(account: bookmark.keychainAccount)
        guard let client = OpenCodeClient(
            settings: bookmark.connectionSettings,
            password: savedPassword
        ) else {
            return
        }

        do {
            _ = try await client.serverInfo()
            guard !Task.isCancelled else { return }
            NotificationCenter.default.post(
                name: .backgroundServerReachable,
                object: activeID.uuidString
            )
        } catch {
            // Failure and cancellation stay silent; the next foreground resume
            // or background refresh tries again.
        }
    }
}
