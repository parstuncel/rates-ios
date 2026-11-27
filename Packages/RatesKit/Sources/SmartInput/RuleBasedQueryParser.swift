import Foundation

/// A fast, deterministic parser for the common phrasings:
/// "100 EUR to USD", "€50 in lira", "how many yen is 20 dollars", "2.5k sek to nok".
///
/// It finds one amount and two currencies. The currency next to the amount
/// is the source and the other is the target, so word order does not matter.
public struct RuleBasedQueryParser: ConversionQueryParser {
    public init() {}

    static let aliases: [String: String] = [
        "€": "EUR", "euro": "EUR", "euros": "EUR",
        "$": "USD", "dollar": "USD", "dollars": "USD", "bucks": "USD",
        "£": "GBP", "pound": "GBP", "pounds": "GBP", "quid": "GBP", "sterling": "GBP",
        "₺": "TRY", "lira": "TRY", "liras": "TRY", "tl": "TRY",
        "¥": "JPY", "yen": "JPY",
        "franc": "CHF", "francs": "CHF",
        "zloty": "PLN", "zlotys": "PLN",
        "krona": "SEK", "kronor": "SEK",
        "rupee": "INR", "rupees": "INR",
        "yuan": "CNY", "renminbi": "CNY",
    ]

    /// Lowercase English words that are also currency codes. Only their uppercase form counts.
    static let ambiguousWords: Set<String> = ["try", "all", "top"]

    /// Words that may surround a query with no amount, such as "euro to dollar".
    /// Any other word without a number ("a hundred quid…") means the amount is
    /// spelled out, which the rules cannot read, so they decline.
    static let connectorWords: Set<String> = [
        "to", "in", "into", "convert", "from", "for", "as", "vs", "per", "rate", "rates",
        "exchange", "what", "is", "the", "how", "much", "many", "one",
    ]

    private enum Token {
        case number(Decimal)
        case multiplier(Decimal)
        case currency(String)
        case word(String)
    }

    public func parse(_ text: String, supportedCurrencies: Set<String>) async throws -> ConversionQuery {
        let tokens = tokenize(text, supportedCurrencies: supportedCurrencies)

        var amount: Decimal?
        var amountIndex: Int?
        var currencies: [(code: String, index: Int)] = []

        for (index, token) in tokens.enumerated() {
            switch token {
            case .number(let value) where amount == nil:
                amount = value
                amountIndex = index
            case .multiplier(let factor) where amountIndex == index - 1:
                amount = amount.map { $0 * factor }
            case .currency(let code) where !currencies.contains(where: { $0.code == code }):
                currencies.append((code, index))
            default:
                break
            }
        }

        guard currencies.count == 2 else { throw QueryParsingError.notUnderstood }
        if amount == nil {
            for case .word(let word) in tokens where !Self.connectorWords.contains(word) {
                throw QueryParsingError.notUnderstood
            }
        }

        // The currency closest to the amount is what the user has.
        var ordered = currencies
        if let amountIndex {
            ordered.sort { abs($0.index - amountIndex) < abs($1.index - amountIndex) }
        }
        let source = ordered[0].code
        let target = ordered[1].code

        for code in [source, target] where !supportedCurrencies.contains(code) {
            throw QueryParsingError.unsupportedCurrency(code)
        }
        let value = amount ?? 1
        guard value > 0 else { throw QueryParsingError.notUnderstood }
        return ConversionQuery(amount: value, source: source, target: target)
    }

    private func tokenize(_ text: String, supportedCurrencies: Set<String>) -> [Token] {
        let pattern = /\d+(?:[.,]\d+)*|\p{L}+|[€$£₺¥]/
        return text.matches(of: pattern).map { match in
            let raw = String(match.output)
            let lower = raw.lowercased()
            if raw.first?.isNumber == true {
                return Self.number(from: raw).map(Token.number) ?? .word(lower)
            }
            if lower == "k" { return .multiplier(1_000) }
            if let code = Self.aliases[lower] { return .currency(code) }
            if raw.count == 3 {
                let upper = raw.uppercased()
                let isCode = supportedCurrencies.contains(upper) || upper.allSatisfy(\.isLetter) && raw == upper
                if isCode && (raw == upper || !Self.ambiguousWords.contains(lower)) {
                    return .currency(upper)
                }
            }
            return .word(lower)
        }
    }

    /// Accepts "1,234.56", "1.234,56", "12,5" and "1,000".
    static func number(from raw: String) -> Decimal? {
        var text = raw
        let hasComma = text.contains(",")
        let hasDot = text.contains(".")
        if hasComma && hasDot {
            // The separator that comes last is the decimal one.
            let decimalIsComma = text.lastIndex(of: ",")! > text.lastIndex(of: ".")!
            text = text.replacingOccurrences(of: decimalIsComma ? "." : ",", with: "")
            text = text.replacingOccurrences(of: ",", with: ".")
        } else if hasComma {
            let parts = text.split(separator: ",")
            let isGrouping = parts.count > 2 || parts.last?.count == 3
            text = isGrouping ? parts.joined() : parts.joined(separator: ".")
        } else if hasDot, text.split(separator: ".").count > 2 {
            text = text.replacingOccurrences(of: ".", with: "")
        }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }
}
