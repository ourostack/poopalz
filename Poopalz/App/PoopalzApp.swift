import AppIntents
import OuroHX
import PoopalzCore
import SwiftUI
import UIKit
import UserNotifications

@main
struct PoopalzApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(delegate.model)
                .ouroTheme(.poopalz)
                .ouroToaster()
                .onOpenURL { delegate.model.open($0) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { delegate.model.open(url) }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Made here so a notification tap that launches the app has somewhere to go.
    let model = AppModel.live()

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Held down, a pal's drop offers these. They go without opening the app.
        let few = [ReactionEmoji.raisedHands, .joy, .nauseated, .fire].map { UNNotificationAction(identifier: $0.rawValue, title: $0.rawValue) }
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: "drop", actions: few, intentIdentifiers: [])])
        let model = model
        AppDependencyManager.shared.add(dependency: model)
        // The unit tests run inside the app, and what they do isn't somebody using it.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            OuroReports.onActionReport { report in Task { @MainActor in model.telemetry.did(report) } }
        }
        OpenWheelIntent.open = { [model] in model.openWheel() }
        return true
    }

    /// A pal's drop while the app is open: show the banner and refresh the feed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
        guard notification.request.identifier != PoopingQuestion.id else { return }
        Task { @MainActor in
            await self.model.refreshPals()
            await self.model.refreshFeed()
        }
    }

    /// A tapped notification opens its drop in the feed, or the wheel for "pooping?". One of the reactions under it just goes.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let isPooping = response.notification.request.identifier == PoopingQuestion.id
        let route = PushRoute(userInfo: response.notification.request.content.userInfo)
        let line = response.notification.request.content.userInfo[PoopingQuestion.line] as? String
        let asked = (response.notification.request.content.userInfo[PoopingQuestion.asked] as? Double).map(Date.init(timeIntervalSince1970:))
        let picked = ReactionEmoji(rawValue: response.actionIdentifier)
        Task { @MainActor in
            if isPooping {
                self.model.tappedPooping(line, asked: asked)
                self.model.open(QuickDrop.url())
            } else if let picked, let drop = route?.dropID {
                await self.model.react(toPushed: drop, with: picked)
            } else if let route { self.model.open(push: route) }
            completionHandler()
        }
    }

    /// iOS sent something that was waiting, and woke the app to hear what came of it.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        if let sends = model.iPhoneSends { sends.woken = completionHandler } else { completionHandler() }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in await model.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        // Always, in a build with no aps-environment entitlement. The app works without push.
        Task { @MainActor in model.didFailToRegister(error) }
    }
}
