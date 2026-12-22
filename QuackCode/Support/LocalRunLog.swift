import Foundation

enum LocalRunLog {
    static let storageKey = "opencode.local.runs.v1"
    static let maxRuns = 100

    static func load(defaults: UserDefaults = .standard) -> [LocalRunRecord] {
        guard let data = defaults.data(forKey: storageKey),
              let runs = try? JSONDecoder().decode([LocalRunRecord].self, from: data)
        else {
            return []
        }
        return runs
    }

    static func save(_ runs: [LocalRunRecord], defaults: UserDefaults = .standard) {
        let trimmed = Array(runs.prefix(maxRuns))
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func append(_ record: LocalRunRecord, to runs: [LocalRunRecord]) -> [LocalRunRecord] {
        var updated = [record] + runs
        if updated.count > maxRuns {
            updated = Array(updated.prefix(maxRuns))
        }
        return updated
    }

    static func summary(_ runs: [LocalRunRecord]) -> LocalUsageSummary {
        let prompt = runs.reduce(0) { $0 + ($1.metrics.promptTokens ?? 0) }
        let completion = runs.reduce(0) { $0 + ($1.metrics.completionTokens ?? 0) }
        let rates = runs.compactMap { $0.metrics.generationTokensPerSecond }.filter { $0.isFinite }
        let average = rates.isEmpty ? nil : rates.reduce(0, +) / Double(rates.count)
        return LocalUsageSummary(
            turns: runs.count,
            promptTokens: prompt,
            completionTokens: completion,
            averageGenerationRate: average
        )
    }

    static func record(
        metrics: LocalTurnMetrics,
        conversation: LocalConversation,
        endpoint: LocalEndpoint,
        modelDisplayName: String?
    ) -> LocalRunRecord? {
        guard let finishedAt = metrics.finishedAt else { return nil }
        return LocalRunRecord(
            id: UUID(),
            conversationID: conversation.id,
            endpointID: endpoint.id,
            endpointName: endpoint.displayName,
            runtimeKind: endpoint.kind,
            modelID: conversation.modelID,
            modelDisplayName: modelDisplayName ?? conversation.modelDisplayName ?? conversation.modelID,
            finishedAt: finishedAt,
            metrics: metrics
        )
    }
}
