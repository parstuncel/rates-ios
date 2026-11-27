import Foundation
import Networking

/// The remote source of rates. A protocol so the repository can be tested without a network.
public protocol RatesAPI: Sendable {
    func latest(base: String) async throws -> ExchangeRates
    func history(base: String, target: String, from start: Date, to end: Date) async throws -> [RatePoint]
}

/// Client for [Frankfurter](https://frankfurter.dev), a free API serving
/// reference rates published by the European Central Bank.
public struct FrankfurterAPI: RatesAPI {
    public static let baseURL = URL(string: "https://api.frankfurter.dev/v1/")!

    /// SPKI pins for api.frankfurter.dev: the Google Trust Services WE1
    /// intermediate and the GTS Root R4 root.
    public static let pins: Set<String> = [
        "kIdp6NNEd8wsugYyyIYFsi1ylMCED3hZbSR8ZFsa/A4=",
        "mEflZT5enoR1FuXLgYYGqnVEoZvmf9c2bVBpiOjYQ0c=",
    ]

    private let client: APIClient

    public init(http: any HTTPClient) {
        client = APIClient(baseURL: Self.baseURL, http: http)
    }

    public func latest(base: String) async throws -> ExchangeRates {
        let dto = try await client.send(Endpoint<LatestDTO>(
            path: "latest",
            queryItems: [URLQueryItem(name: "base", value: base)]
        ))
        return ExchangeRates(base: dto.base, date: try APIDate.parse(dto.date), rates: dto.rates)
    }

    public func history(base: String, target: String, from start: Date, to end: Date) async throws -> [RatePoint] {
        let dto = try await client.send(Endpoint<TimeSeriesDTO>(
            path: "\(APIDate.format(start))..\(APIDate.format(end))",
            queryItems: [
                URLQueryItem(name: "base", value: base),
                URLQueryItem(name: "symbols", value: target),
            ]
        ))
        return try dto.rates
            .compactMap { day, rates in
                try rates[target].map { RatePoint(date: try APIDate.parse(day), rate: $0) }
            }
            .sorted { $0.date < $1.date }
    }
}

// MARK: - Wire format

struct LatestDTO: Decodable, Sendable {
    let base: String
    let date: String
    let rates: [String: Decimal]
}

struct TimeSeriesDTO: Decodable, Sendable {
    let base: String
    let rates: [String: [String: Decimal]]
}

/// Frankfurter dates are calendar days ("2026-11-26") in UTC.
enum APIDate {
    private static let style = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()

    static func parse(_ string: String) throws -> Date {
        try style.parse(string)
    }

    static func format(_ date: Date) -> String {
        style.format(date)
    }
}
