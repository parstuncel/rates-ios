import SwiftUI

public enum Spacing {
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 16
    public static let large: CGFloat = 24
}

extension Color {
    /// Page background behind cards (systemGroupedBackground on iOS).
    public static var groupedBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// Card surface (secondarySystemGroupedBackground on iOS).
    public static var cardBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

extension View {
    /// The rounded, grouped surface every section of the app sits on.
    public func card() -> some View {
        padding(Spacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// A currency code with its flag, used on buttons and headers.
public struct CurrencyLabel: View {
    let code: String
    let flag: String

    public init(code: String, flag: String) {
        self.code = code
        self.flag = flag
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text(flag)
                .font(.title2)
            Text(code)
                .font(.headline)
                .monospaced()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(code)
    }
}

/// Percentage change with direction, colored green for up and red for down.
public struct ChangeBadge: View {
    let percent: Double

    public init(percent: Double) {
        self.percent = percent
    }

    public var body: some View {
        Label(
            (percent / 100).formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())),
            systemImage: percent >= 0 ? "arrow.up.right" : "arrow.down.right"
        )
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(percent >= 0 ? Color.green : Color.red)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background((percent >= 0 ? Color.green : Color.red).opacity(0.12), in: Capsule())
    }
}
