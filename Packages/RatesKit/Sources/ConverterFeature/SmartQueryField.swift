import DesignSystem
import SwiftUI

/// "Ask in your own words" input. Typed text goes through the rule-based
/// parser first and to the on-device model only when the rules give up.
struct SmartQueryField: View {
    @Bindable var model: ConverterViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(spacing: Spacing.small) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                    .symbolEffect(.pulse, isActive: model.isInterpreting)
                TextField("Try \u{201C}a hundred quid in lira\u{201D}", text: $model.queryText)
                    .submitLabel(.go)
                    .onSubmit { Task { await model.submitQuery() } }
                    .disabled(model.isInterpreting)
                if model.isInterpreting {
                    ProgressView()
                }
            }
            .font(.body)

            feedback
                .font(.footnote)
        }
        .card()
    }

    @ViewBuilder
    private var feedback: some View {
        switch model.queryFeedback {
        case .understood(.onDeviceModel):
            Label("Understood by the on-device model", systemImage: "apple.intelligence")
                .foregroundStyle(.secondary)
        case .understood(.rules):
            Label("Understood", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        case .failed(let message):
            Label(message, systemImage: "questionmark.circle")
                .foregroundStyle(.orange)
        case nil:
            Text(model.hasOnDeviceModel
                 ? "Ask in your own words. Runs on device with Apple Intelligence."
                 : "Ask in your own words, like \u{201C}50 EUR to USD\u{201D}.")
                .foregroundStyle(.secondary)
        }
    }
}
