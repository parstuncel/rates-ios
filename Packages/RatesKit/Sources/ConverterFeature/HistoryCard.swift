import Charts
import DesignSystem
import RatesCore
import SwiftUI

struct HistoryCard: View {
    let model: ConverterViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack {
                Text("\(model.source) → \(model.target)")
                    .font(.headline)
                Spacer()
                if let change = model.historyChange {
                    ChangeBadge(percent: change)
                }
            }

            Picker("Range", selection: Binding(get: { model.historyRange }, set: { model.setHistoryRange($0) })) {
                ForEach(ConverterViewModel.HistoryRange.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)

            chart
                .frame(height: 180)
        }
        .card()
    }

    @ViewBuilder
    private var chart: some View {
        if model.history.count >= 2 {
            Chart(model.history) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Low", yDomain.lowerBound),
                    yEnd: .value("Rate", point.rate.doubleValue)
                )
                .foregroundStyle(.linearGradient(
                    colors: [.accentColor.opacity(0.3), .accentColor.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                LineMark(x: .value("Date", point.date), y: .value("Rate", point.rate.doubleValue))
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: yDomain)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) {
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .opacity(model.isLoadingHistory ? 0.4 : 1)
            .animation(.default, value: model.history)
            .accessibilityLabel("\(model.source) to \(model.target) rate history")
        } else if model.isLoadingHistory {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView(
                model.historyFailed ? "History unavailable" : "No history",
                systemImage: "chart.xyaxis.line"
            )
        }
    }

    private var yDomain: ClosedRange<Double> {
        let values = model.history.map(\.rate.doubleValue)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let padding = max((high - low) * 0.15, high * 0.001)
        return (low - padding)...(high + padding)
    }
}
