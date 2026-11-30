import AppUpdate
import ConverterFeature
import Networking
import RatesCore
import SmartInput
import SwiftUI

@main
struct RatesApp: App {
    @State private var model = RatesApp.makeModel()
    @State private var updateGate = UpdateGateModel(checker: RatesApp.makeUpdateChecker())

    var body: some Scene {
        WindowGroup {
            ConverterView(model: model)
                .updateGate(updateGate)
                #if DEBUG
                .task { await runLaunchQuery() }
                #endif
        }
    }

    /// The update policy lives in this repository, so a release can be made mandatory
    /// by editing one JSON file.
    static let updatePolicyURL = URL(string: "https://raw.githubusercontent.com/parstuncel/rates-ios/main/config/update-policy.json")!

    private static func makeUpdateChecker() -> UpdateChecker? {
        #if DEBUG
        // `-update-policy required|available` simulates a policy, for screenshots and demos.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-update-policy"), index + 1 < arguments.count {
            let policy = arguments[index + 1] == "required"
                ? UpdatePolicy(minimumVersion: "99.0", latestVersion: "99.0", storeURL: URL(string: "https://apps.apple.com"))
                : UpdatePolicy(minimumVersion: "1.0", latestVersion: "99.0", storeURL: URL(string: "https://apps.apple.com"))
            return UpdateChecker(source: FixedPolicySource(policy: policy), store: InMemoryUpdatePolicyStore(), installed: AppVersion("1.0")!)
        }
        if arguments.contains("-sample-data") { return nil }
        #endif

        guard let installed = AppVersion.current() else { return nil }
        return UpdateChecker(
            source: RemoteUpdatePolicySource(url: updatePolicyURL),
            store: UserDefaultsUpdatePolicyStore(),
            installed: installed
        )
    }

    #if DEBUG
    /// `-query "<text>"` submits a smart query on launch, for screenshots and demos.
    private func runLaunchQuery() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-query"), index + 1 < arguments.count else { return }
        while model.loadState != .loaded {
            try? await Task.sleep(for: .milliseconds(100))
        }
        model.queryText = arguments[index + 1]
        await model.submitQuery()
    }
    #endif

    /// Composition root: the only place that knows the concrete types.
    private static func makeModel() -> ConverterViewModel {
        #if DEBUG
        // Offline sample data, for screenshots and demos.
        if ProcessInfo.processInfo.arguments.contains("-sample-data") {
            return .sample()
        }
        #endif

        let pinning = PinningSessionDelegate(pinsByHost: ["api.frankfurter.dev": FrankfurterAPI.pins])
        let session = URLSession(configuration: .default, delegate: pinning, delegateQueue: nil)
        let api = FrankfurterAPI(http: URLSessionHTTPClient(session: session))

        return ConverterViewModel(
            repository: RatesRepository(api: api, cache: DiskRatesCache()),
            parser: .automatic()
        )
    }
}

#if DEBUG
/// Returns a fixed policy, for the `-update-policy` launch argument.
private struct FixedPolicySource: UpdatePolicySource {
    let policy: UpdatePolicy
    func fetchPolicy() async throws -> UpdatePolicy { policy }
}
#endif
