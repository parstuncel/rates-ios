import DesignSystem
import RatesCore
import SwiftUI

struct ConversionCard: View {
    @Bindable var model: ConverterViewModel
    @Binding var picking: ConverterView.Side?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack {
                currencyButton(model.source, side: .source)
                Spacer()
                TextField("Amount", text: $model.amountText)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .accessibilityLabel("Amount in \(model.source)")
            }

            HStack {
                Rectangle().fill(.separator).frame(height: 1)
                Button {
                    withAnimation(.snappy) { model.swap() }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.headline)
                        .frame(width: 40, height: 40)
                        .background(.tint.opacity(0.12), in: Circle())
                }
                .accessibilityLabel("Swap currencies")
                Rectangle().fill(.separator).frame(height: 1)
            }

            HStack {
                currencyButton(model.target, side: .target)
                Spacer()
                Text(model.convertedAmount.map(Self.format) ?? "—")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: model.convertedAmount)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }

            rateLine
        }
        .card()
    }

    private func currencyButton(_ code: String, side: ConverterView.Side) -> some View {
        Button {
            picking = side
        } label: {
            HStack(spacing: 4) {
                CurrencyLabel(code: code, flag: model.flag(for: code))
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose a different currency")
    }

    @ViewBuilder
    private var rateLine: some View {
        HStack {
            if let rate = model.rate {
                Text("1 \(model.source) = \(Self.formatRate(rate)) \(model.target)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            if let offlineSince = model.offlineSince {
                Label("Offline · \(offlineSince.formatted(.relative(presentation: .named)))", systemImage: "wifi.slash")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
        }
    }

    static func format(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(2)))
    }

    static func formatRate(_ value: Decimal) -> String {
        value.formatted(.number.precision(.significantDigits(5)))
    }
}
