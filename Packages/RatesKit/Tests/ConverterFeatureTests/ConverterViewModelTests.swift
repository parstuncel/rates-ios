import Foundation
import Testing
import RatesCore
import SmartInput
@testable import ConverterFeature

let rates = ExchangeRates(base: "EUR", date: Date(), rates: ["USD": 1.1, "TRY": 55, "GBP": 0.85])

struct StubAPI: RatesAPI {
    var fails = false

    func latest(base: String) async throws -> ExchangeRates {
        if fails { throw URLError(.notConnectedToInternet) }
        return rates
    }

    func history(base: String, target: String, from start: Date, to end: Date) async throws -> [RatePoint] {
        // The first point is 1.0 and the last 1.1: a 10 % rise.
        [RatePoint(date: start, rate: 1), RatePoint(date: end, rate: Decimal(string: "1.1")!)]
    }
}

struct ModelStub: ConversionQueryParser {
    func parse(_ text: String, supportedCurrencies: Set<String>) async throws -> ConversionQuery {
        ConversionQuery(amount: 100, source: "GBP", target: "TRY")
    }
}

@MainActor
struct ConverterViewModelTests {
    func makeModel(api: StubAPI = StubAPI(), cache: InMemoryRatesCache = InMemoryRatesCache()) -> ConverterViewModel {
        ConverterViewModel(
            repository: RatesRepository(api: api, cache: cache),
            parser: SmartQueryParser(model: ModelStub())
        )
    }

    @Test func loadsRatesAndConverts() async {
        let model = makeModel()
        await model.load()
        await model.waitForHistory()

        #expect(model.loadState == .loaded)
        #expect(model.convertedAmount == 110)
        #expect(model.rate == Decimal(string: "1.1"))
        #expect(model.currencies.map(\.code) == ["EUR", "GBP", "TRY", "USD"])
        #expect(model.history.count == 2)
        #expect(model.historyChange.map { abs($0 - 10) < 0.0001 } == true)
    }

    @Test func acceptsACommaAsTheDecimalSeparator() async {
        let model = makeModel()
        await model.load()
        model.amountText = "12,5"
        #expect(model.convertedAmount == Decimal(string: "13.75"))
    }

    @Test func invalidAmountsHaveNoResult() async {
        let model = makeModel()
        await model.load()
        model.amountText = "abc"
        #expect(model.convertedAmount == nil)
    }

    @Test func swapsCurrencies() async {
        let model = makeModel()
        await model.load()
        model.swap()
        #expect(model.source == "USD")
        #expect(model.target == "EUR")
    }

    @Test func choosingTheOtherSidesCurrencySwaps() async {
        let model = makeModel()
        await model.load()
        model.setSource("USD")
        #expect(model.source == "USD")
        #expect(model.target == "EUR")
    }

    @Test func aRulesQueryFillsTheConverter() async {
        let model = makeModel()
        await model.load()
        model.queryText = "20 USD to TRY"
        await model.submitQuery()

        #expect(model.queryFeedback == .understood(.rules))
        #expect(model.amountText == "20")
        #expect(model.source == "USD")
        #expect(model.target == "TRY")
        #expect(model.convertedAmount == 1000)
    }

    @Test func aFreeFormQueryUsesTheModel() async {
        let model = makeModel()
        await model.load()
        model.queryText = "a hundred quid in lira please"
        await model.submitQuery()

        #expect(model.queryFeedback == .understood(.onDeviceModel))
        #expect(model.source == "GBP")
        #expect(model.target == "TRY")
    }

    @Test func showsTheErrorWhenNothingLoads() async {
        let model = makeModel(api: StubAPI(fails: true))
        await model.load()
        guard case .failed = model.loadState else {
            Issue.record("Expected a failure, got \(model.loadState)")
            return
        }
    }

    @Test func keepsCachedRatesWhenOffline() async {
        let fetchedAt = Date().addingTimeInterval(-7200)
        let cache = InMemoryRatesCache([RatesSnapshot(rates: rates, fetchedAt: fetchedAt, source: .network)])
        let model = makeModel(api: StubAPI(fails: true), cache: cache)
        await model.load()

        #expect(model.loadState == .loaded)
        #expect(model.offlineSince == fetchedAt)
        #expect(model.convertedAmount == 110)
    }
}
