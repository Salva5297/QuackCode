import Foundation

/// How the event stream retries after its connection drops.
///
/// A stream that the server closes cleanly at once —a 200 that ends with no
/// events— used to reset the retry counter immediately and reconnected every
/// two seconds forever. A connection only counts as healthy after it has stayed
/// open for a while, so an immediate close keeps growing the wait up to ten
/// seconds.
enum EventStreamBackoff {
    /// How long a connection has to last to reset the retry counter.
    static let healthyConnection: TimeInterval = 30
    static let maximumDelay: TimeInterval = 10

    /// Wait before the retry with this attempt number (1 is the first retry).
    static func delay(forAttempt attempt: Int) -> TimeInterval {
        min(maximumDelay, pow(2.0, Double(max(0, attempt))))
    }

    /// The retry counter to use next. A connection that lasted at least
    /// `healthyConnection` resets it to the first retry; any other connection
    /// or a failed attempt keeps growing it.
    static func nextAttempt(attempt: Int, connectedFor duration: TimeInterval?) -> Int {
        if let duration, duration >= healthyConnection { return 1 }
        return max(0, attempt) + 1
    }
}
