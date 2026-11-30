import SwiftUI

/// Runs the update check and holds the result for the UI.
@MainActor
@Observable
public final class UpdateGateModel {
    public private(set) var status: UpdateStatus = .upToDate
    /// The optional-update hint was dismissed for this session.
    public var hintDismissed = false

    private let checker: UpdateChecker?

    /// - Parameter checker: `nil` disables the check (previews, tests, unknown app version).
    public init(checker: UpdateChecker?) {
        self.checker = checker
    }

    public func refresh() async {
        guard let checker else { return }
        status = await checker.check()
    }

    var isBlocked: Bool {
        if case .updateRequired = status { return true }
        return false
    }

    var showsHint: Bool {
        if case .updateAvailable = status { return !hintDismissed }
        return false
    }
}

extension View {
    /// Covers the app with a blocking screen when an update is required, and shows a
    /// dismissible hint when a newer version is available. Re-checks whenever the app
    /// comes back to the foreground, so a policy change reaches long-running sessions.
    public func updateGate(_ model: UpdateGateModel) -> some View {
        modifier(UpdateGateModifier(model: model))
    }
}

struct UpdateGateModifier: ViewModifier {
    let model: UpdateGateModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top) {
                if model.showsHint, case .updateAvailable(let latest, let url) = model.status {
                    UpdateHint(version: latest, storeURL: url) { model.hintDismissed = true }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay {
                if model.isBlocked, case .updateRequired(let minimum, let url) = model.status {
                    UpdateRequiredView(minimum: minimum, storeURL: url)
                        .transition(.opacity)
                }
            }
            .animation(.default, value: model.status)
            .task { await model.refresh() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await model.refresh() }
                }
            }
    }
}

struct UpdateHint: View {
    let version: AppVersion
    let storeURL: URL?
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(.tint)
            Text("Version \(version.description) is available.")
                .font(.subheadline)
            Spacer()
            if let storeURL {
                Link("Update", destination: storeURL)
                    .font(.subheadline.bold())
            }
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
    }
}

struct UpdateRequiredView: View {
    let minimum: AppVersion
    let storeURL: URL?

    var body: some View {
        ContentUnavailableView {
            Label("Update required", systemImage: "arrow.down.app")
        } description: {
            Text("This version of Rates is no longer supported. Please update to version \(minimum.description) or later.")
        } actions: {
            if let storeURL {
                Link("Open the App Store", destination: storeURL)
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}

#Preview("Required") {
    UpdateRequiredView(minimum: AppVersion("2.0")!, storeURL: URL(string: "https://apps.apple.com"))
}

#Preview("Hint") {
    UpdateHint(version: AppVersion("1.1")!, storeURL: URL(string: "https://apps.apple.com")) {}
}
