import Foundation

public enum RatesError: Error, Equatable, Sendable {
    /// The network request failed, but rates fetched at `lastUpdated` are on screen.
    case offline(lastUpdated: Date)
}

/// Combines the API and the cache: cached rates first, then fresh ones.
public struct RatesRepository: Sendable {
    private let api: any RatesAPI
    private let cache: any RatesCache
    private let maxAge: Duration
    private let now: @Sendable () -> Date

    /// - Parameter maxAge: Cached rates younger than this are used without a request.
    ///   The ECB publishes once per business day, so an hour is plenty.
    public init(
        api: any RatesAPI,
        cache: any RatesCache,
        maxAge: Duration = .seconds(3600),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.api = api
        self.cache = cache
        self.maxAge = maxAge
        self.now = now
    }

    /// Stale-while-revalidate as a stream:
    /// 1. yields cached rates immediately, if there are any;
    /// 2. stops there if they are fresh enough (unless `forceRefresh`);
    /// 3. otherwise fetches, caches and yields fresh rates.
    ///
    /// If the fetch fails after cached rates were shown, the stream throws
    /// `RatesError.offline` so the UI can keep the rates and show a banner.
    /// With no cache, the original error is thrown.
    public func latestRates(base: String, forceRefresh: Bool = false) -> AsyncThrowingStream<RatesSnapshot, Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: RatesSnapshot.self)
        let task = Task {
            let cached = await cache.load(base: base)
            if var cached {
                cached.source = .cache
                continuation.yield(cached)
                let age = now().timeIntervalSince(cached.fetchedAt)
                if !forceRefresh, age >= 0, age < Double(maxAge.components.seconds) {
                    continuation.finish()
                    return
                }
            }
            do {
                let rates = try await api.latest(base: base)
                let fresh = RatesSnapshot(rates: rates, fetchedAt: now(), source: .network)
                await cache.save(fresh)
                continuation.yield(fresh)
                continuation.finish()
            } catch {
                if let cached {
                    continuation.finish(throwing: RatesError.offline(lastUpdated: cached.fetchedAt))
                } else {
                    continuation.finish(throwing: error)
                }
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func history(base: String, target: String, days: Int) async throws -> [RatePoint] {
        let end = now()
        let start = end.addingTimeInterval(-Double(days) * 86_400)
        return try await api.history(base: base, target: target, from: start, to: end)
    }
}
