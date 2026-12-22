import Foundation

struct LocalReadout: Equatable {
    var rate: String?
    var firstToken: String?
    var prompt: String?
    var output: String?
    var context: String?
    var elapsed: String?

    static func make(metrics: LocalTurnMetrics?, contextLength: Int?, now: Date) -> LocalReadout {
        guard let metrics else {
            return LocalReadout(
                rate: nil,
                firstToken: nil,
                prompt: nil,
                output: nil,
                context: nil,
                elapsed: nil
            )
        }

        let rate = metrics.generationTokensPerSecond.flatMap { value in
            value > 0 ? LocalFormat.rate(value) : nil
        }
        let firstToken = metrics.firstTokenSeconds.map {
            LocalFormat.seconds($0, decimals: 2)
        }
        let prompt = metrics.promptTokens.map(LocalFormat.tokens)
        let output = metrics.completionTokens.map(LocalFormat.tokens)

        let used: Int?
        if let promptTokens = metrics.promptTokens, let completionTokens = metrics.completionTokens {
            used = promptTokens + completionTokens
        } else {
            used = metrics.totalTokens
        }

        var context: String?
        if let used {
            if let limit = contextLength, limit > 0 {
                context = "\(LocalFormat.contextShort(used)) / \(LocalFormat.contextShort(limit))"
            } else {
                context = LocalFormat.contextShort(used)
            }
        }

        let elapsedSeconds: Double
        if let finishedAt = metrics.finishedAt {
            elapsedSeconds = metrics.elapsedSeconds ?? max(0, finishedAt.timeIntervalSince(metrics.startedAt))
        } else {
            elapsedSeconds = max(0, now.timeIntervalSince(metrics.startedAt))
        }
        let elapsed = LocalFormat.seconds(elapsedSeconds)

        return LocalReadout(
            rate: rate,
            firstToken: firstToken,
            prompt: prompt,
            output: output,
            context: context,
            elapsed: elapsed
        )
    }
}
