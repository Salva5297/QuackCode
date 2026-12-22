import Foundation

extension AppModel {
    func localAPIKey(for endpoint: LocalEndpoint) -> String {
        Keychain.load(account: endpoint.keychainAccount)
    }

    func checkLocalEndpoint(
        baseURL: String,
        forcedKind: LocalRuntimeKind?,
        apiKey: String
    ) async -> LocalProbeResult {
        let normalized: String
        switch LocalEndpointURL.validate(baseURL) {
        case .success(let value):
            normalized = value
        case .failure(let error):
            return .failure(error)
        }

        let endpoint = LocalEndpoint(
            name: "",
            kind: forcedKind ?? .openAICompatible,
            baseURL: normalized
        )
        return await LocalEndpointClient(endpoint: endpoint, apiKey: apiKey)
            .check(forcedKind: forcedKind)
    }

    @discardableResult
    func addLocalEndpoint(
        name: String,
        kind: LocalRuntimeKind,
        baseURL: String,
        apiKey: String,
        outcome: LocalProbeOutcome
    ) -> LocalEndpoint? {
        _ = kind

        let normalized: String
        switch LocalEndpointURL.validate(baseURL) {
        case .success(let value):
            normalized = value
        case .failure:
            return nil
        }

        let candidate = LocalEndpoint(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: outcome.kind,
            baseURL: normalized,
            isDemo: false,
            lastUsed: Date()
        )
        let (updated, id) = LocalEndpointStore.upsert(candidate, in: localEndpoints)
        guard let saved = updated.first(where: { $0.id == id }) else { return nil }

        if apiKey.isEmpty {
            Keychain.delete(account: saved.keychainAccount)
        } else {
            Keychain.save(apiKey, account: saved.keychainAccount)
        }

        localEndpoints = updated
        LocalEndpointStore.save(updated)
        localCatalogs[saved.id] = outcome
        localEndpointErrors.removeValue(forKey: saved.id)
        return saved
    }

    func removeLocalEndpoint(id: UUID) {
        guard let endpoint = localEndpoints.first(where: { $0.id == id }) else { return }

        Keychain.delete(account: endpoint.keychainAccount)
        let updated = LocalEndpointStore.remove(id: id, from: localEndpoints)
        localEndpoints = updated
        LocalEndpointStore.save(updated)
        localCatalogs.removeValue(forKey: id)
        localEndpointErrors.removeValue(forKey: id)
    }

    func refreshLocalEndpoint(id: UUID) async {
        guard let endpoint = localEndpoints.first(where: { $0.id == id }) else { return }

        let result = await LocalEndpointClient(
            endpoint: endpoint,
            apiKey: localAPIKey(for: endpoint)
        ).models()

        switch result {
        case .success(let outcome):
            localCatalogs[id] = outcome
            localEndpointErrors.removeValue(forKey: id)
            if let index = localEndpoints.firstIndex(where: { $0.id == id }) {
                localEndpoints[index].lastUsed = Date()
                LocalEndpointStore.save(localEndpoints)
            }
        case .failure(let error):
            localEndpointErrors[id] = error
        }
    }

    func setOllamaModelLoaded(endpointID: UUID, modelID: String, loaded: Bool) async {
        guard let endpoint = localEndpoints.first(where: { $0.id == endpointID }),
              endpoint.kind == .ollama
        else {
            return
        }

        let client = LocalEndpointClient(
            endpoint: endpoint,
            apiKey: localAPIKey(for: endpoint)
        )
        if await client.setOllamaLoaded(loaded, modelID: modelID) {
            await refreshLocalEndpoint(id: endpointID)
        }
    }
}
