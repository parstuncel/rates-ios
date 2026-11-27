import DesignSystem
import RatesCore
import SwiftUI

struct CurrencyPicker: View {
    let currencies: [Currency]
    let selected: String
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List(filtered) { currency in
                Button {
                    onSelect(currency.code)
                    dismiss()
                } label: {
                    HStack {
                        Text(currency.flag).font(.title2)
                        VStack(alignment: .leading) {
                            Text(currency.code).font(.headline).monospaced()
                            Text(currency.name).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if currency.code == selected {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .searchable(text: $search, prompt: "Currency or code")
            .navigationTitle("Currency")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var filtered: [Currency] {
        guard !search.isEmpty else { return currencies }
        return currencies.filter {
            $0.code.localizedCaseInsensitiveContains(search) || $0.name.localizedCaseInsensitiveContains(search)
        }
    }
}
