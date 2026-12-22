import Foundation

enum LocalConversationStore {
    static let storageKey = "opencode.local.conversations.v1"
    static let maxConversations = 30

    static func load(defaults: UserDefaults = .standard) -> [LocalConversation] {
        guard let data = defaults.data(forKey: storageKey),
              let conversations = try? JSONDecoder().decode([LocalConversation].self, from: data)
        else {
            return []
        }
        return conversations
    }

    static func save(_ conversations: [LocalConversation], defaults: UserDefaults = .standard) {
        let trimmed = Array(conversations.prefix(maxConversations))
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func upsert(_ conversation: LocalConversation, in list: [LocalConversation]) -> [LocalConversation] {
        var updated = list.filter { $0.id != conversation.id }
        updated.insert(conversation, at: 0)
        if updated.count > maxConversations {
            updated = Array(updated.prefix(maxConversations))
        }
        return updated
    }

    static func remove(id: UUID, from list: [LocalConversation]) -> [LocalConversation] {
        list.filter { $0.id != id }
    }
}

enum LocalSelectionStore {
    static let storageKey = "opencode.local.selection.v1"

    static func load(defaults: UserDefaults = .standard) -> LocalSelection? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(LocalSelection.self, from: data)
    }

    static func save(_ selection: LocalSelection, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(selection) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
