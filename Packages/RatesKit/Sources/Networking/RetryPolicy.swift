import Foundation

/// Retries transient `NetworkError`s with exponential backoff.
public struct RetryPolicy: Sendable {
    public var maxAttempts: Int
    public var baseDelay: Duration

    public init(maxAttempts: Int, baseDelay: Duration) {
        precondition(maxAttempts >= 1, "A request needs at least one attempt")
        self.maxAttempts = maxAttempts
        self.baseDelay = baseDelay
    }

    /// Three attempts, waiting 0.3 s and then 0.6 s.
    public static let `default` = RetryPolicy(maxAttempts: 3, baseDelay: .milliseconds(300))
    public static let none = RetryPolicy(maxAttempts: 1, baseDelay: .zero)

    /// Delay before retry number `attempt` (1-based): base, 2 × base, 4 × base, …
    public func delay(beforeRetry attempt: Int) -> Duration {
        baseDelay * (1 << (attempt - 1))
    }

    public func run<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        var attempt = 1
        while true {
            do {
                return try await operation()
            } catch let error as NetworkError where error.isTransient && attempt < maxAttempts {
                try await Task.sleep(for: delay(beforeRetry: attempt))
                attempt += 1
            }
        }
    }
}
