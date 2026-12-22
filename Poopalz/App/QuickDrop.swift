import AppIntents
import Foundation
import PoopalzCore

/// The widget's links into the app: poopalz://drop for the wheel, poopalz://drop/coffee to pick that kind too.
enum QuickDrop {
    static func url(_ kind: PooType? = nil) -> URL {
        URL(string: "poopalz://drop" + (kind.map { "/\($0.rawValue)" } ?? ""))!
    }

    static func matches(_ url: URL) -> Bool { url.scheme == "poopalz" && url.host() == "drop" }
    static func kind(in url: URL) -> PooType? { PooType(rawValue: url.lastPathComponent) }
}

/// The control's button: opens the app on the wheel. The app says how, since only it has the wheel.
struct OpenWheelIntent: AppIntent {
    static let title: LocalizedStringResource = "Open the Wheel"
    static let description = IntentDescription("Opens Poopalz on the poo wheel.")
    static let openAppWhenRun = true
    @MainActor static var open: () -> Void = {}

    @MainActor func perform() async throws -> some IntentResult {
        Self.open()
        return .result()
    }
}
