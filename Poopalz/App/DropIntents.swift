import AppIntents
import enum OuroHX.OuroReports
import PoopalzCore
import UIKit

/// The wheel's kinds and 🚨, for Siri and Shortcuts. App Intents reads these names while the app builds, so they're spelled out here.
enum PooKind: String, AppEnum {
    case warning, gassy, baby, brick, perfect, watery, coffee, beer, stanky, giant, splash, spicy, explosive, goodOl

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kind of Poo"
    static let caseDisplayRepresentations: [PooKind: DisplayRepresentation] = [
        .warning: "Warning", .gassy: "Gassy", .baby: "Baby", .brick: "Brick", .perfect: "Perfect", .watery: "Watery", .coffee: "Coffee",
        .beer: "Beer", .stanky: "Stanky", .giant: "Giant", .splash: "Splash", .spicy: "Spicy", .explosive: "Explosive", .goodOl: "Good Ol'",
    ]

    var type: PooType { PooType(rawValue: rawValue) ?? .goodOl }
}

/// Logs a drop and tells every pal. It checks with you first, because there's no untelling them.
struct DropIntent: AppIntent {
    static let title: LocalizedStringResource = "Drop One"
    static let description = IntentDescription("Logs a drop and tells all your pals.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication
    static var parameterSummary: some ParameterSummary { Summary("Drop a \(\.$kind) one and tell my pals") }

    @Parameter(title: "Kind", description: "Which kind it was, such as Coffee or Perfect.", default: .goodOl) var kind: PooKind
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard model.isOnboarded else { throw DropIntentError.signedOut }
        if !model.pals.isEmpty {
            try await requestConfirmation(dialog: model.pals.count == 1 ? "Tell \(model.pals[0].name)?" : "Tell all \(model.pals.count) of your pals?")
            // You may have been signed out while it asked.
            guard model.isOnboarded else { throw DropIntentError.signedOut }
        }
        let words = model.words(for: await model.drop(kind.type, to: .all).outcome, to: .all, asleep: UIApplication.shared.applicationState == .background)
        return .result(dialog: "\(words)")
    }
}

/// Logs a drop and tells nobody.
struct LogPrivatelyIntent: AppIntent {
    static let title: LocalizedStringResource = "Log One Privately"
    static let description = IntentDescription("Adds a drop to your private log. Your pals aren't told.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication
    static var parameterSummary: some ParameterSummary { Summary("Log a \(\.$kind) one privately") }

    @Parameter(title: "Kind", description: "Which kind it was, such as Coffee or Perfect.", default: .goodOl) var kind: PooKind
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard model.isOnboarded else { throw DropIntentError.signedOut }
        let finish = OuroReports.startActionReport("drop-log")
        model.logPrivately(kind.type)
        await model.logSaved()
        finish(model.logUnsaved ? .failed : .worked)
        return .result(dialog: "\(model.logUnsaved ? AppModel.unsavedWords : "Logged. Just between us.")")
    }
}

/// Asks "pooping?" if it's likely. The ready-made shortcut runs it as somebody opens an app they scroll, and never says which.
/// Every shortcut people have added finds it by this name (`shortcut/make.py`), so it can't be renamed.
struct AskPoopingIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask If I'm Pooping"
    static let description = IntentDescription("Shows a small \"pooping?\" around when you usually go, once a day at most. Tap it to open the wheel.")
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        await model.askIfPooping()
        return .result()
    }
}

enum DropIntentError: Error, CustomLocalizedStringResourceConvertible {
    case signedOut

    var localizedStringResource: LocalizedStringResource { "Open Poopalz and sign in first." }
}

struct PoopalzShortcuts: AppShortcutsProvider {
    static let shortcutTileColor = ShortcutTileColor.orange

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DropIntent(), phrases: [
            "Drop one in \(.applicationName)",
            "Drop a \(\.$kind) one in \(.applicationName)",
            "Tell my \(.applicationName)",
        ], shortTitle: "Drop One", systemImageName: "circle.circle")
        AppShortcut(intent: LogPrivatelyIntent(), phrases: [
            "Log one privately in \(.applicationName)",
            "Log a \(\.$kind) one privately in \(.applicationName)",
        ], shortTitle: "Log Privately", systemImageName: "lock")
        // iOS 26 only finds it for a new automation if it's here (`PoopingAskPage`).
        AppShortcut(intent: AskPoopingIntent(), phrases: [
            "Ask if I'm pooping in \(.applicationName)",
        ], shortTitle: "Ask If I'm Pooping", systemImageName: "questionmark.bubble")
    }
}
