import OuroApp
import UserNotifications

/// Whether this iPhone lets Poopalz ping, and iOS's own question. What it's asked and answers is at the top of `PushAsking.swift`.
@MainActor enum Pings: PageJob {
    // iOS's own question waits for as long as they think about it.
    static let limit = Duration.seconds(600)

    static func answer(_ input: OuroAppValue) async throws -> OuroAppValue {
        switch input["do"]?.string {
        case "look": break
        case "ask": _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
        default: throw OuroAppFailure.unsupported
        }
        return .object(["pings": .string(await now())])
    }

    private static func now() async -> String {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: "neverAsked"
        case .denied: "off"
        default: "on"
        }
    }
}
