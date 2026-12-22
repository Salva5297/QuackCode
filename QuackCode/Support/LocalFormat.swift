import Foundation

/// Human-readable values for local model metadata. Decimal separators follow
/// the app's language except for `parameterCount`, which stays deterministic.
enum LocalFormat {
    private static let posix = Locale(identifier: "en_US_POSIX")

    private static func decimal(_ value: Double, decimals: Int) -> String {
        let text = String(format: "%.\(decimals)f", locale: posix, value)
        return AppLanguage.current.isEnglish
            ? text
            : text.replacingOccurrences(of: ".", with: ",")
    }

    static func bytes(_ value: Int64) -> String {
        let amount = max(0, value)
        if amount < 1_000 {
            return "\(amount) B"
        }
        if amount < 1_000_000 {
            return String(format: "%.0f KB", locale: posix, Double(amount) / 1_000)
        }
        if amount < 1_000_000_000 {
            return String(format: "%.0f MB", locale: posix, Double(amount) / 1_000_000)
        }
        if amount < 1_000_000_000_000 {
            return decimal(Double(amount) / 1_000_000_000, decimals: 1) + " GB"
        }
        return decimal(Double(amount) / 1_000_000_000_000, decimals: 1) + " TB"
    }

    static func tokens(_ value: Int) -> String {
        "\(max(0, value))"
    }

    static func rate(_ value: Double) -> String {
        decimal(value, decimals: 1) + " tok/s"
    }

    static func seconds(_ value: Double, decimals: Int = 1) -> String {
        decimal(value, decimals: decimals) + " s"
    }

    static func parameterCount(_ count: Int64) -> String {
        let value = max(0, count)
        if value >= 1_000_000_000 {
            return String(format: "%.1f", locale: posix, Double(value) / 1_000_000_000) + "B"
        }
        if value >= 1_000_000 {
            return String(format: "%.0f", locale: posix, Double(value) / 1_000_000) + "M"
        }
        return "\(value)"
    }

    static func contextShort(_ tokens: Int) -> String {
        if tokens >= 1024, tokens % 1024 == 0 {
            return "\(tokens / 1024)k"
        }
        return ChatContextUsage.short(tokens)
    }

    static func contextDetail(_ value: Int?) -> String {
        guard let value, value > 0 else { return "—" }
        let plain = tokens(value)
        if value >= 1000 {
            return "\(plain) (\(contextShort(value)))"
        }
        return plain
    }

    static func modelSummary(_ model: LocalModel) -> String? {
        var parts: [String] = []
        if let quantization = model.quantization?.trimmingCharacters(in: .whitespacesAndNewlines),
           !quantization.isEmpty
        {
            parts.append(quantization)
        }
        if let parameterSize = model.parameterSize?.trimmingCharacters(in: .whitespacesAndNewlines),
           !parameterSize.isEmpty
        {
            parts.append(parameterSize)
        }
        if let context = model.contextLength, context > 0 {
            parts.append(contextShort(context))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
