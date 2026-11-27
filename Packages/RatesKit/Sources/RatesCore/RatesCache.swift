import Foundation

/// Rates plus when this device fetched them.
public struct RatesSnapshot: Equatable, Codable, Sendable {
    public enum Source: String, Codable, Sendable {
        case cache
        case network
    }

    public var rates: ExchangeRates
    public var fetchedAt: Date
    public var source: Source

    public init(rates: ExchangeRates, fetchedAt: Date, source: Source) {
        self.rates = rates
        self.fetchedAt = fetchedAt
        self.source = source
    }
}

public protocol RatesCache: Sendable {
    func load(base: String) async -> RatesSnapshot?
    func save(_ snapshot: RatesSnapshot) async
}

/// Keeps the last rates per base currency as JSON in the Caches directory,
/// so the converter works offline and starts instantly.
public actor DiskRatesCache: RatesCache {
    private let directory: URL

    public init(directory: URL = .cachesDirectory.appending(path: "Rates", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    public func load(base: String) -> RatesSnapshot? {
        guard let data = try? Data(contentsOf: fileURL(base: base)) else { return nil }
        return try? JSONDecoder().decode(RatesSnapshot.self, from: data)
    }

    public func save(_ snapshot: RatesSnapshot) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: fileURL(base: snapshot.rates.base), options: .atomic)
        } catch {
            // A failed cache write only costs a refetch next launch.
        }
    }

    private func fileURL(base: String) -> URL {
        directory.appending(path: "latest-\(base).json")
    }
}

public actor InMemoryRatesCache: RatesCache {
    private var snapshots: [String: RatesSnapshot]

    public init(_ snapshots: [RatesSnapshot] = []) {
        self.snapshots = Dictionary(snapshots.map { ($0.rates.base, $0) }, uniquingKeysWith: { $1 })
    }

    public func load(base: String) -> RatesSnapshot? { snapshots[base] }
    public func save(_ snapshot: RatesSnapshot) { snapshots[snapshot.rates.base] = snapshot }
}
