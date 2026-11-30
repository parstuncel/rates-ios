import Foundation
import Networking

/// Where the current policy comes from.
public protocol UpdatePolicySource: Sendable {
    func fetchPolicy() async throws -> UpdatePolicy
}

/// Downloads the policy JSON from a fixed URL.
public struct RemoteUpdatePolicySource: UpdatePolicySource {
    private let client: APIClient
    private let path: String

    /// - Parameters:
    ///   - url: the full URL of the policy file.
    ///   - http: the HTTP client; retries transient failures by default.
    public init(url: URL, http: any HTTPClient = URLSessionHTTPClient()) {
        self.client = APIClient(baseURL: url.deletingLastPathComponent(), http: http)
        self.path = url.lastPathComponent
    }

    public func fetchPolicy() async throws -> UpdatePolicy {
        try await client.send(Endpoint<UpdatePolicy>(path: path))
    }
}

/// The last policy the app received, and when.
public struct CachedUpdatePolicy: Codable, Equatable, Sendable {
    public var policy: UpdatePolicy
    public var fetchedAt: Date

    public init(policy: UpdatePolicy, fetchedAt: Date) {
        self.policy = policy
        self.fetchedAt = fetchedAt
    }
}

public protocol UpdatePolicyStore: Sendable {
    func load() async -> CachedUpdatePolicy?
    func save(_ cached: CachedUpdatePolicy) async
}

/// Keeps the last policy in `UserDefaults`. It is a few bytes, and must survive relaunches
/// so a required update still applies when the device is offline.
public actor UserDefaultsUpdatePolicyStore: UpdatePolicyStore {
    private let defaults: UserDefaults
    private let key: String

    public init(suiteName: String? = nil, key: String = "updatePolicy") {
        self.defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        self.key = key
    }

    public func load() -> CachedUpdatePolicy? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(CachedUpdatePolicy.self, from: $0) }
    }

    public func save(_ cached: CachedUpdatePolicy) {
        if let data = try? JSONEncoder().encode(cached) {
            defaults.set(data, forKey: key)
        }
    }
}

public actor InMemoryUpdatePolicyStore: UpdatePolicyStore {
    private var cached: CachedUpdatePolicy?

    public init(_ cached: CachedUpdatePolicy? = nil) {
        self.cached = cached
    }

    public func load() -> CachedUpdatePolicy? { cached }
    public func save(_ cached: CachedUpdatePolicy) { self.cached = cached }
}

/// Decides whether the installed version must or may be updated.
///
/// Caching strategy:
/// - A policy younger than `maxAge` is used without a network call, so frequent
///   launches and foregrounding do not hit the server.
/// - An older policy triggers a fetch. If the fetch fails, the cached policy still
///   applies, however old: a required update stays required offline.
/// - With no policy at all and no network, the app fails open and stays usable.
///   Blocking users because a config file was unreachable would be worse than
///   letting an outdated version run a little longer.
public actor UpdateChecker {
    private let source: any UpdatePolicySource
    private let store: any UpdatePolicyStore
    private let installed: AppVersion
    private let maxAge: Duration
    private let now: @Sendable () -> Date

    public init(
        source: any UpdatePolicySource,
        store: any UpdatePolicyStore,
        installed: AppVersion,
        maxAge: Duration = .seconds(6 * 60 * 60),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.source = source
        self.store = store
        self.installed = installed
        self.maxAge = maxAge
        self.now = now
    }

    public func check() async -> UpdateStatus {
        let cached = await store.load()
        if let cached, isFresh(cached) {
            return cached.policy.status(for: installed)
        }
        do {
            let policy = try await source.fetchPolicy()
            await store.save(CachedUpdatePolicy(policy: policy, fetchedAt: now()))
            return policy.status(for: installed)
        } catch {
            return cached?.policy.status(for: installed) ?? .upToDate
        }
    }

    private func isFresh(_ cached: CachedUpdatePolicy) -> Bool {
        let age = now().timeIntervalSince(cached.fetchedAt)
        let seconds = Double(maxAge.components.seconds)
        // A fetch date in the future (clock changed) counts as stale.
        return age >= 0 && age < seconds
    }
}
