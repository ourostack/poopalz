import OuroApp
import UserNotifications

/// Whether this iPhone lets Poopalz ping, and iOS's own question. What it's asked and answers is at the top of `PushAsking.swift`.
@MainActor enum Pings {
    static func add(to jobs: inout OuroAppJobs) {
        // iOS's own question waits for as long as they think about it.
        jobs.kind("App.Pings", limit: .seconds(600)) { input in
            switch input["do"]?.string {
            case "look": break
            case "ask": _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
            default: throw OuroAppFailure.unsupported
            }
            return .object(["pings": .string(await now())])
        }
    }

    private static func now() async -> String {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: "neverAsked"
        case .denied: "off"
        default: "on"
        }
    }
}
