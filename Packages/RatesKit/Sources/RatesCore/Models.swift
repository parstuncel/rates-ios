import Foundation

public struct Currency: Hashable, Identifiable, Codable, Sendable {
    /// ISO 4217 code, e.g. "EUR".
    public let code: String
    public let name: String

    public var id: String { code }

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }

    /// Flag emoji derived from the code's country prefix ("USD" → 🇺🇸).
    public var flag: String {
        if code == "EUR" { return "🇪🇺" }
        let scalars = code.prefix(2).unicodeScalars.compactMap { Unicode.Scalar(127_397 + $0.value) }
        return String(String.UnicodeScalarView(scalars))
    }
}

/// Exchange rates for one day, quoted against a base currency.
public struct ExchangeRates: Equatable, Codable, Sendable {
    public let base: String
    /// The business day the rates were published for.
    public let date: Date
    /// Units of each currency per one unit of `base`.
    public let rates: [String: Decimal]

    public init(base: String, date: Date, rates: [String: Decimal]) {
        self.base = base
        self.date = date
        self.rates = rates
    }

    public var currencyCodes: Set<String> { Set(rates.keys).union([base]) }

    /// Units of `target` per one unit of `source`, derived through the base
    /// currency, so one download covers every pair.
    public func rate(from source: String, to target: String) -> Decimal? {
        guard let sourcePerBase = units(of: source), let targetPerBase = units(of: target) else { return nil }
        return targetPerBase / sourcePerBase
    }

    public func convert(_ amount: Decimal, from source: String, to target: String) -> Decimal? {
        rate(from: source, to: target).map { amount * $0 }
    }

    private func units(of code: String) -> Decimal? {
        code == base ? 1 : rates[code]
    }
}

public struct RatePoint: Identifiable, Equatable, Sendable {
    public let date: Date
    public let rate: Decimal

    public var id: Date { date }

    public init(date: Date, rate: Decimal) {
        self.date = date
        self.rate = rate
    }
}

extension Decimal {
    /// Rounds half-up to `scale` fractional digits.
    public func rounded(scale: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }

    public var doubleValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}
