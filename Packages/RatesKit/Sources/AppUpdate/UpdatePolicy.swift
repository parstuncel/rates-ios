import Foundation

/// The update rules the app downloads at launch. Served as a small JSON file, so a
/// release can be made mandatory without shipping a new build:
///
/// ```json
/// { "minimumVersion": "1.0", "latestVersion": "1.1",
///   "storeURL": "https://apps.apple.com/app/id0000000000" }
/// ```
public struct UpdatePolicy: Codable, Equatable, Sendable {
    /// Versions below this can no longer be used, for example after a breaking API change.
    public var minimumVersion: String
    /// The newest release. Versions below it get a dismissible hint.
    public var latestVersion: String
    /// Where the update button sends the user.
    public var storeURL: URL?

    public init(minimumVersion: String, latestVersion: String, storeURL: URL? = nil) {
        self.minimumVersion = minimumVersion
        self.latestVersion = latestVersion
        self.storeURL = storeURL
    }

    /// What this policy means for an installed version.
    ///
    /// Fails open: if either version in the policy cannot be parsed, the user is not blocked.
    public func status(for installed: AppVersion) -> UpdateStatus {
        if let minimum = AppVersion(minimumVersion), installed < minimum {
            return .updateRequired(minimum: minimum, storeURL: storeURL)
        }
        if let latest = AppVersion(latestVersion), installed < latest {
            return .updateAvailable(latest: latest, storeURL: storeURL)
        }
        return .upToDate
    }
}

public enum UpdateStatus: Equatable, Sendable {
    case upToDate
    /// A newer version exists; the user may keep using this one.
    case updateAvailable(latest: AppVersion, storeURL: URL?)
    /// This version is no longer supported; the app shows a blocking screen.
    case updateRequired(minimum: AppVersion, storeURL: URL?)
}
