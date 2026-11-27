import DesignSystem
import RatesCore
import SwiftUI

public struct ConverterView: View {
    @Bindable private var model: ConverterViewModel
    @State private var picking: Side?

    enum Side: String, Identifiable {
        case source, target
        var id: String { rawValue }
    }

    public init(model: ConverterViewModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.medium) {
                    switch model.loadState {
                    case .loading:
                        ProgressView("Loading rates…")
                            .frame(maxWidth: .infinity, minHeight: 300)
                    case .failed(let message):
                        ContentUnavailableView("No rates", systemImage: "wifi.exclamationmark", description: Text(message))
                    case .loaded:
                        SmartQueryField(model: model)
                        ConversionCard(model: model, picking: $picking)
                        HistoryCard(model: model)
                        footer
                    }
                }
                .padding()
            }
            .background(Color.groupedBackground)
            .navigationTitle("Rates")
            .refreshable { await model.refresh() }
            .task { await model.load() }
            .sheet(item: $picking) { side in
                CurrencyPicker(
                    currencies: model.currencies,
                    selected: side == .source ? model.source : model.target
                ) { code in
                    side == .source ? model.setSource(code) : model.setTarget(code)
                }
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let snapshot = model.snapshot {
            Text("European Central Bank reference rates for \(snapshot.rates.date.formatted(date: .abbreviated, time: .omitted)), via frankfurter.dev.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, Spacing.small)
        }
    }
}
