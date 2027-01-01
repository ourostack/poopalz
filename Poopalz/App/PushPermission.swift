import PoopalzCore
import UIKit
import UserNotifications

/// iOS's side of notifications, swapped out in tests.
struct PushPermission {
    enum Status { case neverAsked, off, on }
    typealias DropDown = PoopingAsk.DropDown

    /// What this phone says now. iOS's own question can only be asked while it's `neverAsked`.
    var status: @MainActor () async -> Status
    /// iOS's question. True when they said yes.
    var ask: @MainActor () async -> Bool
    /// Gets this phone's token when notifications are allowed.
    var register: @MainActor () async -> Void
    /// Poopalz's notifications in the iPhone's Settings.
    var openSettings: @MainActor () async -> Void
    var dropDown: @MainActor () async -> DropDown
    /// Asks "pooping?" now, in these words, and says whether iOS took it. It's this phone's own, so nothing is sent anywhere.
    var showPooping: @MainActor (PoopingLine) async -> Bool = { (try? await UNUserNotificationCenter.current().add(PoopingQuestion.request($0))) != nil }

    static let system = PushPermission(
        status: {
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .notDetermined: .neverAsked
            case .denied: .off
            default: .on
            }
        },
        ask: { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false },
        register: {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            if status == .authorized || status == .provisional { UIApplication.shared.registerForRemoteNotifications() }
        },
        openSettings: {
            if let page = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(page) }
        },
        dropDown: {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            return dropDown(settings.authorizationStatus, alerts: settings.alertSetting, style: settings.alertStyle, summary: settings.scheduledDeliverySetting)
        }
    )

    static func dropDown(_ status: UNAuthorizationStatus, alerts: UNNotificationSetting, style: UNAlertStyle, summary: UNNotificationSetting) -> DropDown {
        switch status {
        case .notDetermined: .neverAsked
        case .denied: .off
        case .provisional: .noBanners
        default: alerts != .enabled || style == .none ? .noBanners : summary == .enabled ? .inSummary : .shows
        }
    }

    /// A phone for a fake run, which says yes when it's asked.
    @MainActor static func pretend(_ pings: Pings) -> PushPermission {
        var status: Status = switch pings {
        case .neverAsked: .neverAsked
        case .off: .off
        case .on, .broken: .on
        }
        return PushPermission(status: { status }, ask: { status = .on; return true }, register: {}, openSettings: system.openSettings,
                              dropDown: { status == .on ? .shows : status == .off ? .off : .neverAsked })
    }
}

/// The "pooping?" that drops over whatever you're scrolling. A tap opens the wheel.
enum PoopingQuestion {
    static let id = "pooping"
    /// Where the notification says which line it was.
    static let line = "line"

    /// No sound: you're on the loo.
    static func request(_ line: PoopingLine) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = line.words
        content.userInfo = line.name.map { [Self.line: $0] } ?? [:]
        content.body = "Tap to open the wheel."
        return UNNotificationRequest(identifier: id, content: content, trigger: nil)
    }
}

/// Whether this phone hears about your pals.
enum Pings: String {
    case on, off
    case neverAsked = "never_asked"
    /// They're allowed, but Apple gave this phone no token, or our API turned it down.
    case broken

    /// `broken` only counts where Apple should have given a token: a build from Xcode may not be allowed one.
    func event(environment: String) -> ProductEvent? {
        self == .broken && environment != "production" ? nil : ProductEvent(rawValue: "pings_\(rawValue)")
    }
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
        case .pals: "Want to know when your pals poo?"
        }
    }
}
