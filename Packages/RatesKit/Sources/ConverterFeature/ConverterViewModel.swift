import Foundation
import Observation
import os
import RatesCore
import SmartInput

@MainActor
@Observable
public final class ConverterViewModel {
    public enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    public enum HistoryRange: Int, CaseIterable, Identifiable, Sendable {
        case month = 30
        case quarter = 90
        case year = 365

        public var id: Int { rawValue }
        public var title: String {
            switch self {
            case .month: "1M"
            case .quarter: "3M"
            case .year: "1Y"
            }
        }
    }

    public enum QueryFeedback: Equatable {
        case understood(SmartQueryParser.Engine)
        case failed(String)
    }

    // Input
    public var amountText = "100"
    public var queryText = ""
    public private(set) var source = "EUR"
    public private(set) var target = "USD"
    public private(set) var historyRange: HistoryRange = .month

    // Rates
    public private(set) var snapshot: RatesSnapshot?
    public private(set) var loadState: LoadState = .loading
    /// Set when the last refresh failed and cached rates are on screen.
    public private(set) var offlineSince: Date?

    // History
    public private(set) var history: [RatePoint] = []
    public private(set) var isLoadingHistory = false
    public private(set) var historyFailed = false

    // Smart input
    public private(set) var isInterpreting = false
    public private(set) var queryFeedback: QueryFeedback?
    public var hasOnDeviceModel: Bool { parser.hasOnDeviceModel }

    @ObservationIgnored private let repository: RatesRepository
    @ObservationIgnored private let parser: SmartQueryParser
    /// Rates are downloaded once against this base; every pair is derived from it.
    @ObservationIgnored private let base = "EUR"
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    private static let logger = Logger(subsystem: "RatesKit", category: "Converter")

    public init(repository: RatesRepository, parser: SmartQueryParser) {
        self.repository = repository
        self.parser = parser
    }

    // MARK: Derived values

    public var currencies: [Currency] {
        guard let codes = snapshot?.rates.currencyCodes else { return [] }
        let names = Locale(identifier: "en")
        return codes.sorted().map { Currency(code: $0, name: names.localizedString(forCurrencyCode: $0) ?? $0) }
    }

    public var amount: Decimal? {
        let normalized = amountText
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    public var rate: Decimal? {
        snapshot?.rates.rate(from: source, to: target)
    }

    public var convertedAmount: Decimal? {
        guard let amount, let rate else { return nil }
        return (amount * rate).rounded(scale: 2)
    }

    /// Change over the selected history range, in percent.
    public var historyChange: Double? {
        guard let first = history.first?.rate, let last = history.last?.rate, first != 0 else { return nil }
        return ((last - first) / first).doubleValue * 100
    }

    public func flag(for code: String) -> String {
        Currency(code: code, name: code).flag
    }

    // MARK: Loading

    /// Shows cached rates at once, then fresh ones. Called when the screen appears.
    public func load() async {
        await loadRates(forceRefresh: false)
        reloadHistory()
    }

    /// Pull to refresh: always asks the network.
    public func refresh() async {
        await loadRates(forceRefresh: true)
        reloadHistory()
    }

    private func loadRates(forceRefresh: Bool) async {
        if snapshot == nil {
            loadState = .loading
        }
        do {
            for try await snapshot in repository.latestRates(base: base, forceRefresh: forceRefresh) {
                self.snapshot = snapshot
                loadState = .loaded
                if snapshot.source == .network {
                    offlineSince = nil
                }
            }
        } catch RatesError.offline(let lastUpdated) {
            offlineSince = lastUpdated
        } catch {
            if snapshot == nil {
                loadState = .failed("Couldn't load exchange rates. Check your connection and pull to refresh.")
            }
        }
    }

    // MARK: Editing

    public func setSource(_ code: String) {
        guard code != source else { return }
        if code == target { target = source }
        source = code
        reloadHistory()
    }

    public func setTarget(_ code: String) {
        guard code != target else { return }
        if code == source { source = target }
        target = code
        reloadHistory()
    }

    public func swap() {
        (source, target) = (target, source)
        reloadHistory()
    }

    public func setHistoryRange(_ range: HistoryRange) {
        guard range != historyRange else { return }
        historyRange = range
        reloadHistory()
    }

    // MARK: Smart input

    public func submitQuery() async {
        let text = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let codes = snapshot?.rates.currencyCodes else { return }

        isInterpreting = true
        defer { isInterpreting = false }
        do {
            let interpretation = try await parser.interpret(text, supportedCurrencies: codes)
            let query = interpretation.query
            amountText = NSDecimalNumber(decimal: query.amount).stringValue
            source = query.source
            target = query.target
            queryFeedback = .understood(interpretation.engine)
            reloadHistory()
        } catch QueryParsingError.unsupportedCurrency(let code) {
            queryFeedback = .failed("\(code) isn't in the ECB reference rates.")
        } catch {
            Self.logger.error("Smart query failed: \(String(describing: error), privacy: .public)")
            queryFeedback = .failed("I couldn't read that. Try \"50 euros in dollars\".")
        }
    }

    // MARK: History

    /// Cancels any history request in flight, so a slow response for an old
    /// pair can never overwrite the chart for the current one.
    private func reloadHistory() {
        historyTask?.cancel()
        let (source, target, days) = (source, target, historyRange.rawValue)
        isLoadingHistory = true
        historyTask = Task { [weak self, repository] in
            let points = try? await repository.history(base: source, target: target, days: days)
            guard !Task.isCancelled, let self else { return }
            self.history = points ?? []
            self.historyFailed = points == nil
            self.isLoadingHistory = false
        }
    }

    /// Lets tests wait for the history request started by the last change.
    func waitForHistory() async {
        await historyTask?.value
    }
}
