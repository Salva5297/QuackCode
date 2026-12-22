import Foundation

struct LocalTurnMetrics: Equatable, Codable, Sendable {
    var startedAt: Date
    var firstTokenAt: Date?
    var finishedAt: Date?
    var promptTokens: Int?
    var completionTokens: Int?
    var totalTokens: Int?
    var promptTokensPerSecond: Double?
    var generationTokensPerSecond: Double?
    var firstTokenSeconds: Double?
    var elapsedSeconds: Double?
    var finishReason: String?
    var serverTimings: LocalServerTimings?
    var failed: Bool

    init(
        startedAt: Date,
        firstTokenAt: Date? = nil,
        finishedAt: Date? = nil,
        promptTokens: Int? = nil,
        completionTokens: Int? = nil,
        totalTokens: Int? = nil,
        promptTokensPerSecond: Double? = nil,
        generationTokensPerSecond: Double? = nil,
        firstTokenSeconds: Double? = nil,
        elapsedSeconds: Double? = nil,
        finishReason: String? = nil,
        serverTimings: LocalServerTimings? = nil,
        failed: Bool = false
    ) {
        self.startedAt = startedAt
        self.firstTokenAt = firstTokenAt
        self.finishedAt = finishedAt
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.promptTokensPerSecond = promptTokensPerSecond
        self.generationTokensPerSecond = generationTokensPerSecond
        self.firstTokenSeconds = firstTokenSeconds
        self.elapsedSeconds = elapsedSeconds
        self.finishReason = finishReason
        self.serverTimings = serverTimings
        self.failed = failed
    }
}

struct LocalMetricsTracker: Equatable {
    private(set) var metrics: LocalTurnMetrics

    init() {
        metrics = LocalTurnMetrics(startedAt: Date(timeIntervalSince1970: 0))
    }

    mutating func start(at now: Date) {
        metrics = LocalTurnMetrics(startedAt: now)
    }

    mutating func recordDelta(at now: Date) {
        if metrics.firstTokenAt == nil {
            metrics.firstTokenAt = now
            metrics.firstTokenSeconds = max(0, now.timeIntervalSince(metrics.startedAt))
        }
        recomputeRates()
    }

    mutating func recordUsage(promptTokens: Int, completionTokens: Int, totalTokens: Int?) {
        metrics.promptTokens = promptTokens
        metrics.completionTokens = completionTokens
        metrics.totalTokens = totalTokens
        recomputeRates()
    }

    mutating func recordTimings(_ timings: LocalServerTimings) {
        metrics.serverTimings = timings
        if metrics.promptTokens == nil {
            metrics.promptTokens = timings.promptTokens
        }
        if metrics.completionTokens == nil {
            metrics.completionTokens = timings.predictedTokens
        }
        recomputeRates()
    }

    mutating func finish(at now: Date, reason: String?, failed: Bool) {
        metrics.finishedAt = now
        metrics.finishReason = reason
        metrics.failed = failed
        if let firstTokenAt = metrics.firstTokenAt {
            metrics.firstTokenSeconds = max(0, firstTokenAt.timeIntervalSince(metrics.startedAt))
        }
        metrics.elapsedSeconds = max(0, now.timeIntervalSince(metrics.startedAt))
        recomputeRates()
    }

    mutating func cancel(at now: Date) {
        finish(at: now, reason: "cancelled", failed: false)
    }

    private mutating func recomputeRates() {
        metrics.generationTokensPerSecond = generationRate()
        metrics.promptTokensPerSecond = promptRate()
    }

    private func generationRate() -> Double? {
        if let rate = metrics.serverTimings?.predictedPerSecond, rate > 0 {
            return rate
        }
        guard let completion = metrics.completionTokens, completion > 0,
              let first = metrics.firstTokenAt,
              let finished = metrics.finishedAt,
              finished > first
        else {
            return nil
        }
        return Double(completion) / finished.timeIntervalSince(first)
    }

    private func promptRate() -> Double? {
        if let rate = metrics.serverTimings?.promptPerSecond, rate > 0 {
            return rate
        }
        guard let prompt = metrics.promptTokens, prompt > 0,
              let firstSeconds = metrics.firstTokenSeconds,
              firstSeconds > 0
        else {
            return nil
        }
        return Double(prompt) / firstSeconds
    }
}
