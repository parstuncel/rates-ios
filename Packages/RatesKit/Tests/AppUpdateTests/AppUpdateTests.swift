import Foundation
import Networking
import Testing
@testable import AppUpdate

struct AppVersionTests {
    @Test(arguments: [
        ("1.0", "1.0.1"),
        ("1.9", "1.10"),
        ("1.2.3", "2.0"),
        ("0.9.9", "1"),
    ])
    func ordersNumerically(lower: String, higher: String) throws {
        let low = try #require(AppVersion(lower))
        let high = try #require(AppVersion(higher))
        #expect(low < high)
        #expect(!(high < low))
    }

    @Test func treatsMissingComponentsAsZero() throws {
        #expect(try #require(AppVersion("1.4")) == #require(AppVersion("1.4.0")))
        #expect(Set([AppVersion("1.4")!, AppVersion("1.4.0")!]).count == 1)
    }

    @Test(arguments: ["", "1..2", "1.2-beta", "v1.2", "1.-1", "1.2.3.4.5", "١.٢"])
    func rejectsMalformedVersions(text: String) {
        #expect(AppVersion(text) == nil)
    }
}

struct UpdatePolicyTests {
    let policy = UpdatePolicy(minimumVersion: "1.2", latestVersion: "1.5", storeURL: URL(string: "https://apps.apple.com"))

    @Test func requiresAnUpdateBelowTheMinimum() {
        #expect(policy.status(for: AppVersion("1.1.9")!) == .updateRequired(minimum: AppVersion("1.2")!, storeURL: policy.storeURL))
    }

    @Test func offersAnUpdateBetweenMinimumAndLatest() {
        #expect(policy.status(for: AppVersion("1.2")!) == .updateAvailable(latest: AppVersion("1.5")!, storeURL: policy.storeURL))
    }

    @Test func isUpToDateAtOrAboveLatest() {
        #expect(policy.status(for: AppVersion("1.5")!) == .upToDate)
        #expect(policy.status(for: AppVersion("2.0")!) == .upToDate)
    }

    @Test func failsOpenOnAMalformedPolicy() {
        let broken = UpdatePolicy(minimumVersion: "two", latestVersion: "?")
        #expect(broken.status(for: AppVersion("0.1")!) == .upToDate)
    }

    @Test func decodesWithoutAStoreURL() throws {
        let json = Data(#"{"minimumVersion":"1.0","latestVersion":"1.1"}"#.utf8)
        let decoded = try JSONDecoder().decode(UpdatePolicy.self, from: json)
        #expect(decoded == UpdatePolicy(minimumVersion: "1.0", latestVersion: "1.1"))
    }
}

// MARK: - Checker and caching

/// A source that returns a scripted result and counts the calls.
actor StubPolicySource: UpdatePolicySource {
    private var result: Result<UpdatePolicy, NetworkError>
    private(set) var fetchCount = 0

    init(_ result: Result<UpdatePolicy, NetworkError>) {
        self.result = result
    }

    func fetchPolicy() async throws -> UpdatePolicy {
        fetchCount += 1
        return try result.get()
    }
}

/// A clock the test moves by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) { current = start }

    var now: Date { lock.withLock { current } }
    func advance(by seconds: TimeInterval) { lock.withLock { current += seconds } }
}

struct UpdateCheckerTests {
    let start = Date(timeIntervalSince1970: 1_795_651_200)
    let required = UpdatePolicy(minimumVersion: "2.0", latestVersion: "2.0")
    let installed = AppVersion("1.0")!

    func makeChecker(source: StubPolicySource, store: InMemoryUpdatePolicyStore, clock: TestClock) -> UpdateChecker {
        UpdateChecker(source: source, store: store, installed: installed, maxAge: .seconds(3600), now: { clock.now })
    }

    @Test func fetchesAndCachesThePolicy() async {
        let source = StubPolicySource(.success(required))
        let store = InMemoryUpdatePolicyStore()
        let checker = makeChecker(source: source, store: store, clock: TestClock(start))

        #expect(await checker.check() == .updateRequired(minimum: AppVersion("2.0")!, storeURL: nil))
        #expect(await store.load() == CachedUpdatePolicy(policy: required, fetchedAt: start))
    }

    @Test func usesAFreshCacheWithoutTheNetwork() async {
        let source = StubPolicySource(.success(UpdatePolicy(minimumVersion: "1.0", latestVersion: "1.0")))
        let store = InMemoryUpdatePolicyStore(CachedUpdatePolicy(policy: required, fetchedAt: start))
        let clock = TestClock(start)
        clock.advance(by: 1800)

        let status = await makeChecker(source: source, store: store, clock: clock).check()

        #expect(status == .updateRequired(minimum: AppVersion("2.0")!, storeURL: nil))
        #expect(await source.fetchCount == 0)
    }

    @Test func refetchesAStaleCache() async {
        let relaxed = UpdatePolicy(minimumVersion: "1.0", latestVersion: "1.0")
        let source = StubPolicySource(.success(relaxed))
        let store = InMemoryUpdatePolicyStore(CachedUpdatePolicy(policy: required, fetchedAt: start))
        let clock = TestClock(start)
        clock.advance(by: 7200)

        let status = await makeChecker(source: source, store: store, clock: clock).check()

        #expect(status == .upToDate)
        #expect(await source.fetchCount == 1)
    }

    @Test func keepsAStaleRequiredUpdateWhenOffline() async {
        let source = StubPolicySource(.failure(.transport(.notConnectedToInternet)))
        let store = InMemoryUpdatePolicyStore(CachedUpdatePolicy(policy: required, fetchedAt: start))
        let clock = TestClock(start)
        clock.advance(by: 30 * 24 * 3600)

        let status = await makeChecker(source: source, store: store, clock: clock).check()

        #expect(status == .updateRequired(minimum: AppVersion("2.0")!, storeURL: nil))
    }

    @Test func failsOpenWithNoCacheAndNoNetwork() async {
        let source = StubPolicySource(.failure(.httpStatus(503)))
        let checker = makeChecker(source: source, store: InMemoryUpdatePolicyStore(), clock: TestClock(start))

        #expect(await checker.check() == .upToDate)
    }

    @Test func treatsAFutureFetchDateAsStale() async {
        let source = StubPolicySource(.success(UpdatePolicy(minimumVersion: "1.0", latestVersion: "1.0")))
        let store = InMemoryUpdatePolicyStore(CachedUpdatePolicy(policy: required, fetchedAt: start + 86_400))

        let status = await makeChecker(source: source, store: store, clock: TestClock(start)).check()

        #expect(status == .upToDate)
        #expect(await source.fetchCount == 1)
    }
}

struct RemoteSourceTests {
    struct StubHTTP: HTTPClient {
        let body: Data
        func data(for request: URLRequest) async throws -> Data {
            #expect(request.url?.absoluteString == "https://example.com/config/update-policy.json")
            return body
        }
    }

    @Test func requestsThePolicyURL() async throws {
        let body = Data(#"{"minimumVersion":"1.0","latestVersion":"1.2"}"#.utf8)
        let source = RemoteUpdatePolicySource(
            url: URL(string: "https://example.com/config/update-policy.json")!,
            http: StubHTTP(body: body)
        )
        #expect(try await source.fetchPolicy() == UpdatePolicy(minimumVersion: "1.0", latestVersion: "1.2"))
    }
}
