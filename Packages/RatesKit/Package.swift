// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RatesKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Networking", targets: ["Networking"]),
        .library(name: "RatesCore", targets: ["RatesCore"]),
        .library(name: "SmartInput", targets: ["SmartInput"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "ConverterFeature", targets: ["ConverterFeature"]),
        .library(name: "AppUpdate", targets: ["AppUpdate"]),
    ],
    targets: [
        // HTTP client, retry with backoff, SPKI certificate pinning. Knows nothing about currencies.
        .target(name: "Networking"),
        // Domain models, Frankfurter API, cache-then-network repository, conversion math.
        .target(name: "RatesCore", dependencies: ["Networking"]),
        // Natural-language conversion queries: on-device Foundation Models with a rule-based fallback.
        .target(name: "SmartInput"),
        // Small shared UI building blocks.
        .target(name: "DesignSystem"),
        // The converter screen: view model and SwiftUI views.
        .target(name: "ConverterFeature", dependencies: ["RatesCore", "SmartInput", "DesignSystem"]),
        // Remote update policy: optional and required (force) updates, cached for offline use.
        .target(name: "AppUpdate", dependencies: ["Networking"]),

        .testTarget(name: "NetworkingTests", dependencies: ["Networking"], resources: [.copy("Fixtures")]),
        .testTarget(name: "RatesCoreTests", dependencies: ["RatesCore", "Networking"]),
        .testTarget(name: "SmartInputTests", dependencies: ["SmartInput"]),
        .testTarget(name: "ConverterFeatureTests", dependencies: ["ConverterFeature", "RatesCore", "SmartInput"]),
        .testTarget(name: "AppUpdateTests", dependencies: ["AppUpdate", "Networking"]),
    ]
)
