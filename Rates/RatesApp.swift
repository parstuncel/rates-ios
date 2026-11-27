import ConverterFeature
import Networking
import RatesCore
import SmartInput
import SwiftUI

@main
struct RatesApp: App {
    @State private var model = RatesApp.makeModel()

    var body: some Scene {
        WindowGroup {
            ConverterView(model: model)
                #if DEBUG
                .task { await runLaunchQuery() }
                #endif
        }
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
