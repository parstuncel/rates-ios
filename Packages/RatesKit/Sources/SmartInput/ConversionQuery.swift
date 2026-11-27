import Foundation

/// "Convert `amount` of `source` into `target`."
public struct ConversionQuery: Equatable, Sendable {
    public var amount: Decimal
    /// ISO 4217 code of the currency the user has.
    public var source: String
    /// ISO 4217 code of the currency the user wants.
    public var target: String

    public init(amount: Decimal, source: String, target: String) {
        self.amount = amount
        self.source = source
        self.target = target
    }
}

public enum QueryParsingError: Error, Equatable, Sendable {
    case notUnderstood
    case unsupportedCurrency(String)
    case modelUnavailable
}

/// Turns free text such as "50 quid in lira" into a `ConversionQuery`.
public protocol ConversionQueryParser: Sendable {
    func parse(_ text: String, supportedCurrencies: Set<String>) async throws -> ConversionQuery
}
