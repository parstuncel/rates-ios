#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// What the on-device model is asked to produce. Guided generation makes the
/// model fill exactly these typed fields, so there is no free text to parse.
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct ConversionIntent {
    @Guide(description: "The amount of money to convert. Use 1 if the user gives no amount.")
    var amount: Double

    @Guide(description: "Three-letter ISO 4217 code of the currency the user has, for example EUR.")
    var sourceCurrency: String

    @Guide(description: "Three-letter ISO 4217 code of the currency the user wants, for example TRY.")
    var targetCurrency: String
}

/// Parses free-form requests with Apple's on-device foundation model.
/// Nothing leaves the device.
@available(iOS 26.0, macOS 26.0, *)
public struct FoundationModelsQueryParser: ConversionQueryParser {
    public init() {}

    public static var isAvailable: Bool {
        SystemLanguageModel.default.isAvailable
    }

    public func parse(_ text: String, supportedCurrencies: Set<String>) async throws -> ConversionQuery {
        guard Self.isAvailable else { throw QueryParsingError.modelUnavailable }

        let session = LanguageModelSession(instructions: """
            You read a person's request to convert money between currencies and extract it.
            Supported currency codes: \(supportedCurrencies.sorted().joined(separator: ", ")).
            Map currency names, symbols and slang to these codes, for example "quid" is GBP, \
            "lira" is TRY and "bucks" is USD. Write numbers given in words as digits.
            """)
        let intent = try await session.respond(to: text, generating: ConversionIntent.self).content

        let source = intent.sourceCurrency.uppercased()
        let target = intent.targetCurrency.uppercased()
        for code in [source, target] where !supportedCurrencies.contains(code) {
            throw QueryParsingError.unsupportedCurrency(code)
        }
        guard source != target, intent.amount.isFinite, intent.amount > 0,
              let amount = Decimal(string: String(intent.amount), locale: Locale(identifier: "en_US_POSIX"))
        else {
            throw QueryParsingError.notUnderstood
        }
        return ConversionQuery(amount: amount, source: source, target: target)
    }
}
#endif
