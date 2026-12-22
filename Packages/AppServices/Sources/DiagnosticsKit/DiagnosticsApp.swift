import Foundation

/// Which app and version is reporting. `installID` is optional and random: an app that promises not to tell installs
/// apart leaves it out.
public struct DiagnosticsApp: Codable, Equatable, Sendable {
    public var platform: String?
    public var appVersion: String?
    public var buildNumber: String?
    public var installID: String?

    public init(platform: String? = nil, appVersion: String? = nil, buildNumber: String? = nil, installID: String? = nil) {
        self.platform = platform
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.installID = installID
    }

    /// The running app, from its bundle, with no install ID.
    public static func current(bundle: Bundle = .main) -> DiagnosticsApp {
        #if os(macOS)
        let platform = "macos"
        #else
        let platform = "ios"
        #endif
        return DiagnosticsApp(
            platform: platform,
            appVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            buildNumber: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        )
    }

    /// 8 to 64 ASCII letters, digits or hyphens. A UUID string fits.
    public static func isValidInstallID(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9-]{8,64}/) != nil
    }
}
