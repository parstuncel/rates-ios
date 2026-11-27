import Foundation

/// Rules first, model second.
///
/// The rule-based parser is instant and deterministic and covers most
/// phrasings. Only text it cannot handle ("I'm off to Istanbul with a hundred
/// quid, how much lira is that?") goes to the on-device model. That keeps
/// common queries fast and makes the app work on devices without Apple Intelligence.
public struct SmartQueryParser: Sendable {
    public enum Engine: Equatable, Sendable {
        case rules
        case onDeviceModel
    }

    public struct Interpretation: Equatable, Sendable {
        public let query: ConversionQuery
        public let engine: Engine
    }

    private let rules: any ConversionQueryParser
    private let model: (any ConversionQueryParser)?

    public init(rules: any ConversionQueryParser = RuleBasedQueryParser(), model: (any ConversionQueryParser)?) {
        self.rules = rules
        self.model = model
    }

    /// Uses the on-device model when this device supports it.
    public static func automatic() -> SmartQueryParser {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), FoundationModelsQueryParser.isAvailable {
            return SmartQueryParser(model: FoundationModelsQueryParser())
        }
        #endif
        return SmartQueryParser(model: nil)
    }

    public var hasOnDeviceModel: Bool { model != nil }

    public func interpret(_ text: String, supportedCurrencies: Set<String>) async throws -> Interpretation {
        do {
            let query = try await rules.parse(text, supportedCurrencies: supportedCurrencies)
            return Interpretation(query: query, engine: .rules)
        } catch {
            guard let model else { throw error }
            let query = try await model.parse(text, supportedCurrencies: supportedCurrencies)
            return Interpretation(query: query, engine: .onDeviceModel)
        }
    }
}
