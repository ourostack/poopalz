import OuroApp
import UIKit
import UserNotifications

/// What the "pooping?" page asks this iPhone for. Each thing it can ask, and what comes back, is at the top of `PoopingAsk.swift`.
@MainActor enum Pooping {
    static var jobs: OuroAppJobs {
        var jobs = OuroAppJobs()
        // iOS's own question waits for as long as they think about it.
        jobs.kind("App.Pooping", limit: .seconds(600)) { try await answer($0["do"]?.string ?? "") }
        return jobs
    }

    /// The ready-made one, as in the app's `Links`.
    private static let readyMade = "https://www.icloud.com/shortcuts/6a7f225299e84df89d7615f5d7a2e19f"
    private static let run = "shortcuts://x-callback-url/run-shortcut?name=pooping%3F&x-success=\(back("yes"))&x-cancel=\(back("no"))&x-error=\(back("no"))"
    private static func back(_ ran: String) -> String { "poopalz-pages%3A%2F%2Fopen%2Fpooping%3Fran%3D\(ran)" }

    private static var center: UNUserNotificationCenter { .current() }

    private static func answer(_ what: String) async throws -> OuroAppValue {
        var showed: Bool?
        switch what {
        case "look": break
        case "pings":
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
            } else { try await open(UIApplication.openNotificationSettingsURLString) }
        // If pings went off meanwhile, the answer says so.
        case "try": _ = await ask()
        case "add": try await open(readyMade)
        case "run": try await open(run)
        case "shortcuts": try await open("shortcuts://")
        case "ran": showed = await ask()
        default: throw OuroAppFailure.unsupported
        }
        var said: [String: OuroAppValue] = ["dropDown": .string(await dropDown()), "readyMade": .bool(hasReadyMade)]
        if let showed { said["showed"] = .bool(showed) }
        return .object(said)
    }

    private static var hasReadyMade: Bool {
        #if DEBUG
        // `-ReadyMade YES`, for a press on an older iOS.
        if UserDefaults.standard.bool(forKey: "ReadyMade") { return true }
        #endif
        if #available(iOS 27, *) { return true } else { return false }
    }

    /// By the names `PingsDropDown` has.
    private static func dropDown() async -> String {
        let now = await center.notificationSettings()
        return switch now.authorizationStatus {
        case .notDetermined: "neverAsked"
        case .denied: "off"
        case .provisional: "noBanners"
        default: now.alertSetting != .enabled || now.alertStyle == .none ? "noBanners" : now.scheduledDeliverySetting == .enabled ? "inSummary" : "shows"
        }
    }

    private static func open(_ link: String) async throws {
        guard let url = URL(string: link), await UIApplication.shared.open(url) else { throw OuroAppFailure.refused }
    }

    /// Shows one now, without a sound: you're on the loo. Whether it dropped down, or would have.
    private static func ask() async -> Bool {
        guard await dropDown() == "shows" else { return false }
        let content = UNMutableNotificationContent()
        content.title = "pooping?"
        content.body = "Tap to open the wheel."
        return (try? await center.add(UNNotificationRequest(identifier: "pooping", content: content, trigger: nil))) != nil
    }

    // MARK: A tap on it

    private static let taps = Taps()

    /// Hears taps from the start, because one can open the app.
    static func opens(_ page: @escaping @MainActor (URL) -> Void) {
        taps.open = page
        center.delegate = taps
    }

    /// The forms with handlers, because the async ones call UIKit's off the main thread, and it crashes.
    @MainActor private final class Taps: NSObject, UNUserNotificationCenterDelegate {
        var open: (URL) -> Void = { _ in }

        // It drops down over Poopalz too, for "Try it now".
        nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) { done([.banner, .list]) }

        nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping @Sendable () -> Void) {
            Task { @MainActor in
                open(URL(string: "poopalz-pages://open/drop")!)
                done()
            }
        }
    }
}
