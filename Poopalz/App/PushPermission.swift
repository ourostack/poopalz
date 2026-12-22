import UIKit
import UserNotifications

/// iOS's side of notifications, swapped out in tests.
struct PushPermission {
    /// Nobody has answered iOS's own question on this phone yet. It can only be asked once.
    var canAsk: @MainActor () async -> Bool
    /// iOS's question. True when they said yes.
    var ask: @MainActor () async -> Bool
    /// Gets this phone's token when notifications are allowed.
    var register: @MainActor () async -> Void

    static let system = PushPermission(
        canAsk: { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined },
        ask: { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false },
        register: {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            if status == .authorized || status == .provisional { UIApplication.shared.registerForRemoteNotifications() }
        }
    )
}

/// Why notifications are worth a yes, asked at the moment there's something to hear about.
enum PushAsk: Equatable {
    /// You just sent an invite, to this person when we know who.
    case joins(String?)
    /// You asked someone who's already here.
    case saysYes(String)
    /// You just became pals.
    case drops(String)
    /// You're back on a new phone, or you've just dropped your first.
    case pals

    var question: String {
        switch self {
        case .joins(let name): "Want to know when \(name ?? "your pal") joins?"
        case .saysYes(let name): "Want to know when \(name) says yes?"
        case .drops(let name): "Want to know when \(name) drops one?"
        case .pals: "Want a heads-up when your pals go?"
        }
    }
}
