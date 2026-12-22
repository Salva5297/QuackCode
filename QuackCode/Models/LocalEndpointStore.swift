import Foundation

/// Saved local endpoints. Only the non-secret fields are stored in
/// UserDefaults; API keys live in the Keychain.
enum LocalEndpointStore {
    static let storageKey = "opencode.local.endpoints.v1"

    static func load(defaults: UserDefaults = .standard) -> [LocalEndpoint] {
        guard let data = defaults.data(forKey: storageKey),
              let endpoints = try? JSONDecoder().decode([LocalEndpoint].self, from: data)
        else {
            return []
        }
        return endpoints
    }

    static func save(_ endpoints: [LocalEndpoint], defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(endpoints) else { return }
        defaults.set(data, forKey: storageKey)
    }

    /// Same normalized base URL updates name/kind/lastUsed and keeps the id.
    static func upsert(
        _ endpoint: LocalEndpoint,
        in endpoints: [LocalEndpoint]
    ) -> (endpoints: [LocalEndpoint], id: UUID) {
        let normalized = LocalEndpointURL.normalize(endpoint.baseURL) ?? endpoint.baseURL
        var updated = endpoints

        if let index = updated.firstIndex(where: {
            (LocalEndpointURL.normalize($0.baseURL) ?? $0.baseURL) == normalized
        }) {
            let existingID = updated[index].id
            updated[index].name = endpoint.name
            updated[index].kind = endpoint.kind
            updated[index].lastUsed = endpoint.lastUsed ?? updated[index].lastUsed
            updated[index].baseURL = normalized
            return (updated, existingID)
        }

        var fresh = endpoint
        fresh.baseURL = normalized
        updated.append(fresh)
        return (updated, fresh.id)
    }

    static func remove(id: UUID, from endpoints: [LocalEndpoint]) -> [LocalEndpoint] {
        endpoints.filter { $0.id != id }
    }
}
