import Foundation
import Testing
@testable import SmartInput

let supported: Set<String> = ["EUR", "USD", "GBP", "TRY", "JPY", "CHF", "SEK", "NOK", "PLN", "CAD"]

struct RuleBasedQueryParserTests {
    let parser = RuleBasedQueryParser()

    @Test(arguments: [
        ("100 EUR to USD", "100", "EUR", "USD"),
        ("100eur in usd", "100", "EUR", "USD"),
        ("€50 in lira", "50", "EUR", "TRY"),
        ("50 quid in lira", "50", "GBP", "TRY"),
        ("how many yen is 20 dollars", "20", "USD", "JPY"),
        ("I want lira for 100 euros", "100", "EUR", "TRY"),
        ("convert 12,5 CHF into EUR", "12.5", "CHF", "EUR"),
        ("1,000 USD to EUR", "1000", "USD", "EUR"),
        ("1.234,56 EUR to USD", "1234.56", "EUR", "USD"),
        ("2.5k sek to nok", "2500", "SEK", "NOK"),
        ("euro to dollar", "1", "EUR", "USD"),
        ("100 TRY to EUR", "100", "TRY", "EUR"),
        ("cad 40 to eur", "40", "CAD", "EUR"),
    ])
    func understands(text: String, amount: String, source: String, target: String) async throws {
        let query = try await parser.parse(text, supportedCurrencies: supported)
        #expect(query == ConversionQuery(amount: Decimal(string: amount)!, source: source, target: target))
    }

    @Test func treatsLowercaseTryAsAWord() async throws {
        let query = try await parser.parse("try 30 euros in pounds", supportedCurrencies: supported)
        #expect(query == ConversionQuery(amount: 30, source: "EUR", target: "GBP"))
    }

    @Test(arguments: ["hello", "100 euros", "a hundred quid please", ""])
    func rejectsTextWithoutTwoCurrencies(text: String) async {
        await #expect(throws: QueryParsingError.notUnderstood) {
            try await parser.parse(text, supportedCurrencies: supported)
        }
    }

    @Test func reportsUnsupportedCurrencies() async {
        await #expect(throws: QueryParsingError.unsupportedCurrency("XYZ")) {
            try await parser.parse("100 EUR to XYZ", supportedCurrencies: supported)
        }
    }
}

/// Stands in for the on-device model.
struct FixedParser: ConversionQueryParser {
    let result: Result<ConversionQuery, QueryParsingError>

    func parse(_ text: String, supportedCurrencies: Set<String>) async throws -> ConversionQuery {
        try result.get()
    }
}

struct SmartQueryParserTests {
    let modelAnswer = ConversionQuery(amount: 100, source: "GBP", target: "TRY")

    @Test func usesRulesWhenTheyUnderstand() async throws {
        let parser = SmartQueryParser(model: FixedParser(result: .success(modelAnswer)))
        let interpretation = try await parser.interpret("5 EUR to USD", supportedCurrencies: supported)
        #expect(interpretation.engine == .rules)
        #expect(interpretation.query == ConversionQuery(amount: 5, source: "EUR", target: "USD"))
    }

    @Test func fallsBackToTheModel() async throws {
        let parser = SmartQueryParser(model: FixedParser(result: .success(modelAnswer)))
        let interpretation = try await parser.interpret(
            "off to Istanbul with a hundred quid, how much lira is that",
            supportedCurrencies: supported
        )
        #expect(interpretation.engine == .onDeviceModel)
        #expect(interpretation.query == modelAnswer)
    }

    @Test func withoutAModelTheRulesErrorSurfaces() async {
        let parser = SmartQueryParser(model: nil)
        #expect(!parser.hasOnDeviceModel)
        await #expect(throws: QueryParsingError.notUnderstood) {
            try await parser.interpret("a hundred quid", supportedCurrencies: supported)
        }
    }

    @Test func modelErrorsSurface() async {
        let parser = SmartQueryParser(model: FixedParser(result: .failure(.unsupportedCurrency("BTC"))))
        await #expect(throws: QueryParsingError.unsupportedCurrency("BTC")) {
            try await parser.interpret("some bitcoin in euros", supportedCurrencies: supported)
        }
    }
}

#if canImport(FoundationModels)
/// Runs the real on-device model. Skipped where Apple Intelligence is unavailable,
/// such as CI runners.
struct FoundationModelsQueryParserTests {
    static var modelAvailable: Bool {
        if #available(iOS 26.0, macOS 26.0, *) { FoundationModelsQueryParser.isAvailable } else { false }
    }

    @Test(.enabled(if: modelAvailable), .timeLimit(.minutes(1)))
    func understandsASpelledOutAmount() async throws {
        guard #available(iOS 26.0, macOS 26.0, *) else { return }
        let query = try await FoundationModelsQueryParser().parse(
            "I'm off to Istanbul with a hundred quid, how much lira is that?",
            supportedCurrencies: supported
        )
        #expect(query == ConversionQuery(amount: 100, source: "GBP", target: "TRY"))
    }
}
#endif
