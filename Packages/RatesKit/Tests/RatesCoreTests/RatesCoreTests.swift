import Foundation
import Networking
import Testing
@testable import RatesCore

let day = Date(timeIntervalSince1970: 1_795_651_200) // 2026-11-26 00:00 UTC
let sampleRates = ExchangeRates(base: "EUR", date: day, rates: ["USD": 1.1, "TRY": 55, "GBP": 0.85])

struct ExchangeRatesTests {
    @Test func convertsFromTheBase() {
        #expect(sampleRates.convert(100, from: "EUR", to: "USD") == 110)
    }

    @Test func convertsToTheBase() {
        #expect(sampleRates.rate(from: "USD", to: "EUR") == Decimal(1) / Decimal(1.1))
    }

    @Test func derivesCrossRatesThroughTheBase() {
        // 1 USD = 55 / 1.1 = 50 TRY
        #expect(sampleRates.rate(from: "USD", to: "TRY") == 50)
    }

    @Test func unknownCurrenciesHaveNoRate() {
        #expect(sampleRates.rate(from: "EUR", to: "XYZ") == nil)
        #expect(sampleRates.convert(1, from: "XYZ", to: "EUR") == nil)
    }

    @Test func includesTheBaseInTheCodes() {
        #expect(sampleRates.currencyCodes == ["EUR", "USD", "TRY", "GBP"])
    }

    @Test func roundsHalfUp() {
        #expect(Decimal(string: "1.005")!.rounded(scale: 2) == Decimal(string: "1.01")!)
        #expect(Decimal(string: "2.344")!.rounded(scale: 2) == Decimal(string: "2.34")!)
    }

    @Test func flagsComeFromTheCountryCode() {
        #expect(Currency(code: "USD", name: "").flag == "🇺🇸")
        #expect(Currency(code: "TRY", name: "").flag == "🇹🇷")
        #expect(Currency(code: "EUR", name: "").flag == "🇪🇺")
    }
}

/// Serves canned JSON per path, the way Frankfurter does.
final class RoutingHTTPClient: HTTPClient, @unchecked Sendable {
    private let routes: [String: String]
    private let lock = NSLock()
    private var _urls: [URL] = []

    init(_ routes: [String: String]) {
        self.routes = routes
    }

    var urls: [URL] { lock.withLock { _urls } }

    func data(for request: URLRequest) async throws -> Data {
        let url = request.url!
        lock.withLock { _urls.append(url) }
        guard let body = routes[url.lastPathComponent] else { throw NetworkError.httpStatus(404) }
        return Data(body.utf8)
    }
}

struct FrankfurterAPITests {
    @Test func decodesLatestRates() async throws {
        let http = RoutingHTTPClient(["latest": #"{"amount":1.0,"base":"EUR","date":"2026-11-26","rates":{"USD":1.0975,"TRY":55.6177}}"#])
        let rates = try await FrankfurterAPI(http: http).latest(base: "EUR")

        #expect(rates.base == "EUR")
        #expect(rates.date == day)
        #expect(rates.rates["USD"] == Decimal(string: "1.0975"))
        #expect(http.urls.first?.query == "base=EUR")
    }

    @Test func decodesHistoryOldestFirst() async throws {
        let json = #"{"amount":1.0,"base":"EUR","start_date":"2026-11-24","end_date":"2026-11-26","rates":{"2026-11-26":{"USD":1.1},"2026-11-24":{"USD":1.09},"2026-11-25":{"USD":1.095}}}"#
        let http = RoutingHTTPClient(["2026-11-24..2026-11-26": json])
        let points = try await FrankfurterAPI(http: http).history(
            base: "EUR", target: "USD", from: day.addingTimeInterval(-2 * 86_400), to: day
        )

        #expect(points.map(\.rate) == [Decimal(string: "1.09")!, Decimal(string: "1.095")!, Decimal(string: "1.1")!])
        #expect(points.first?.date == day.addingTimeInterval(-2 * 86_400))
        #expect(http.urls.first?.query == "base=EUR&symbols=USD")
    }
}

/// A scripted API that counts calls.
actor ScriptedRatesAPI: RatesAPI {
    var result: Result<ExchangeRates, any Error>
    private(set) var latestCalls = 0

    init(_ result: Result<ExchangeRates, any Error>) {
        self.result = result
    }

    func latest(base: String) async throws -> ExchangeRates {
        latestCalls += 1
        return try result.get()
    }

    func history(base: String, target: String, from start: Date, to end: Date) async throws -> [RatePoint] {
        []
    }
}

struct RatesRepositoryTests {
    let now = day.addingTimeInterval(12 * 3600)

    func collect(_ stream: AsyncThrowingStream<RatesSnapshot, any Error>) async -> ([RatesSnapshot], (any Error)?) {
        var values: [RatesSnapshot] = []
        do {
            for try await value in stream { values.append(value) }
            return (values, nil)
        } catch {
            return (values, error)
        }
    }

    func repository(api: ScriptedRatesAPI, cached: RatesSnapshot?) -> RatesRepository {
        let now = self.now
        return RatesRepository(api: api, cache: InMemoryRatesCache(cached.map { [$0] } ?? []), now: { now })
    }

    @Test func withoutACacheItFetches() async {
        let api = ScriptedRatesAPI(.success(sampleRates))
        let (values, error) = await collect(repository(api: api, cached: nil).latestRates(base: "EUR"))

        #expect(error == nil)
        #expect(values.map(\.source) == [.network])
        #expect(values.first?.fetchedAt == now)
    }

    @Test func freshCacheSkipsTheNetwork() async {
        let api = ScriptedRatesAPI(.success(sampleRates))
        let cached = RatesSnapshot(rates: sampleRates, fetchedAt: now.addingTimeInterval(-600), source: .network)
        let (values, _) = await collect(repository(api: api, cached: cached).latestRates(base: "EUR"))

        #expect(values.map(\.source) == [.cache])
        #expect(await api.latestCalls == 0)
    }

    @Test func staleCacheIsShownThenReplaced() async {
        let api = ScriptedRatesAPI(.success(sampleRates))
        let cached = RatesSnapshot(rates: sampleRates, fetchedAt: now.addingTimeInterval(-7200), source: .network)
        let (values, error) = await collect(repository(api: api, cached: cached).latestRates(base: "EUR"))

        #expect(error == nil)
        #expect(values.map(\.source) == [.cache, .network])
    }

    @Test func forceRefreshIgnoresAFreshCache() async {
        let api = ScriptedRatesAPI(.success(sampleRates))
        let cached = RatesSnapshot(rates: sampleRates, fetchedAt: now.addingTimeInterval(-60), source: .network)
        let (values, _) = await collect(repository(api: api, cached: cached).latestRates(base: "EUR", forceRefresh: true))

        #expect(values.map(\.source) == [.cache, .network])
        #expect(await api.latestCalls == 1)
    }

    @Test func failingWithACacheReportsOffline() async {
        let api = ScriptedRatesAPI(.failure(NetworkError.transport(.notConnectedToInternet)))
        let fetchedAt = now.addingTimeInterval(-7200)
        let cached = RatesSnapshot(rates: sampleRates, fetchedAt: fetchedAt, source: .network)
        let (values, error) = await collect(repository(api: api, cached: cached).latestRates(base: "EUR"))

        #expect(values.map(\.source) == [.cache])
        #expect(error as? RatesError == .offline(lastUpdated: fetchedAt))
    }

    @Test func failingWithoutACacheThrowsTheError() async {
        let api = ScriptedRatesAPI(.failure(NetworkError.httpStatus(500)))
        let (values, error) = await collect(repository(api: api, cached: nil).latestRates(base: "EUR"))

        #expect(values.isEmpty)
        #expect(error as? NetworkError == .httpStatus(500))
    }

    @Test func diskCacheRoundTrips() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = DiskRatesCache(directory: directory)
        let snapshot = RatesSnapshot(rates: sampleRates, fetchedAt: now, source: .network)

        await cache.save(snapshot)

        #expect(await cache.load(base: "EUR") == snapshot)
        #expect(await cache.load(base: "USD") == nil)
    }
}
