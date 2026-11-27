import Foundation
import RatesCore
import SmartInput
import SwiftUI

/// Offline sample data for SwiftUI previews and screenshots.
public struct SampleRatesAPI: RatesAPI {
    public init() {}

    public func latest(base: String) async throws -> ExchangeRates {
        ExchangeRates(base: "EUR", date: Date(), rates: [
            "USD": 1.0975, "GBP": 0.83755, "TRY": 55.6177, "CHF": 0.9153, "JPY": 174.79,
            "PLN": 4.4838, "SEK": 11.2025, "NOK": 10.718, "DKK": 7.4737, "CAD": 1.5617,
        ])
    }

    public func history(base: String, target: String, from start: Date, to end: Date) async throws -> [RatePoint] {
        let days = max(Int(end.timeIntervalSince(start) / 86_400), 2)
        return (0...days).map { day in
            let wave = sin(Double(day) / 6) * 0.012 + Double(day) * 0.0004
            return RatePoint(
                date: start.addingTimeInterval(Double(day) * 86_400),
                rate: Decimal(1.09 * (1 + wave)).rounded(scale: 4)
            )
        }
    }
}

extension ConverterViewModel {
    public static func sample() -> ConverterViewModel {
        ConverterViewModel(
            repository: RatesRepository(api: SampleRatesAPI(), cache: InMemoryRatesCache()),
            parser: SmartQueryParser(model: nil)
        )
    }
}

#Preview {
    ConverterView(model: .sample())
}
