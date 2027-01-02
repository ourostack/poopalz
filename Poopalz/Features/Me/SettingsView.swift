import OuroHX
import PoopalzCore
import SwiftUI

/// Behind the Settings button on Me: your backup, who can find you, what we count, and the way out.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Binding var asking: SettingsQuestion?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PingsRow(id: "settings.pings")
                if model.canChooseIdeasPings { PoopalzCard { IdeasPingsToggle() } }
                PoopingAskRow()
                if model.isSignedIn || model.account != nil { switches }
                VStack(spacing: 8) {
                    OuroButton("Sign out", systemImage: "rectangle.portrait.and.arrow.right", variant: .soft, shape: .pill, fullWidth: true) { asking = .signOut }
                        .accessibilityIdentifier("me.signOut")
                    OuroButton("Delete all log data", systemImage: "trash", tone: .destructive, variant: .outline, shape: .pill, fullWidth: true) {
                        asking = .deleteLog
                    }
                    OuroButton("Delete account", systemImage: "person.crop.circle.badge.xmark", tone: .destructive, variant: .plain, fullWidth: true) {
                        asking = .deleteAccount
                    }
                    .accessibilityIdentifier("me.deleteAccount")
                }
                .padding(.top, 8)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { links }
                    VStack(spacing: 0) { links }
                }
                .font(.poopalz(.footnote, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .padding(.top, 4)
                counting.padding(.bottom, 24)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
        .background(Palette.cream)
        .poopalzTopBar("Settings", pushed: true)
    }

    @ViewBuilder private var links: some View {
        Link(destination: Links.privacy) { Text("Privacy at Poopalz").frame(minHeight: 44) }
        Link(destination: Links.healthPrivacy) { Text("Your health data").frame(minHeight: 44) }
        Link(destination: Links.support) { Text("Get help").frame(minHeight: 44) }
    }

    /// Apple asks for an easy way to stop our counts and crash reports, and this is it. Nothing else in the app points here.
    private var counting: some View {
        @Bindable var telemetry = model.telemetry
        return PoopalzCard {
            Toggle(isOn: $telemetry.isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send crash reports and daily totals").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                    Text("Like how many poos everyone logged. Never your name, or what yours were like.")
                        .font(.poopalz(.footnote, weight: .regular))
                        .foregroundStyle(Palette.muted)
                }
            }
            .tint(Palette.teal)
            .accessibilityIdentifier("me.telemetry")
        }
    }

    /// Where your things live.
    private var switches: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your log, your business").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                if model.isSignedIn { LogBackupSection(asking: $asking) }
                if model.account != nil {
                    FindableToggle()
                    WhereToggle(asking: $asking)
                    // iOS can turn it off by itself, and another phone can add one after you forgot. Those can go too.
                    if !model.remembersWhere, model.log.hasSpots {
                        OuroButton("Forget where I've been", variant: .outline, size: .sm) { asking = .forgetWhere }
                            .accessibilityIdentifier("me.forgetWhere")
                    }
                }
            }
        }
    }
}

/// The switches are views of their own because they read `ouroToast`. When the whole page read that, opening Settings could go round and round,
/// rebuilding itself with no end (#289).
private struct IdeasPingsToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast

    var body: some View {
        Toggle(isOn: Binding(get: { model.account?.ideasPings != false }, set: { on in
            Task { do { try await model.setIdeasPings(on) } catch { toast(error.localizedDescription, tone: .destructive) } }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Pings about your ideas").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                Text("When one has an answer, and when it's in Poopalz.")
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.teal)
        .accessibilityIdentifier("settings.ideasPings")
        .task { await model.learnIdeasPings() }
    }
}

private struct WhereToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Binding var asking: SettingsQuestion?

    var body: some View {
        Toggle(isOn: Binding(get: { model.remembersWhere }, set: { on in
            guard on else { return asking = .forgetWhere }
            Task { if await !model.rememberWhere() { toast("Turn on Location for Poopalz in the iPhone's Settings app first.", tone: .destructive) } }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Remember where").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                Text("Puts a 💩 on a map for your year in review. Roughly where, in your private log. Pals never get it.")
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.muted)
            }
        }
        .tint(Palette.teal)
        .accessibilityIdentifier("me.where")
        if model.stoppedRememberingWhere {
            Text("Your iPhone stopped sharing where you are, so this turned off. To keep it on, turn it on again and choose Allow While Using App.")
                .font(.poopalz(.footnote, weight: .semibold))
                .foregroundStyle(Palette.cocoa)
                .accessibilityIdentifier("me.whereWhy")
                .onAppear { model.sawWhereStopped() }
        }
    }
}

/// What Settings asks before it does it.
enum SettingsQuestion: Equatable {
    /// Another backup may be saved while it asks, so it holds the version it asked about.
    case startBackupOver(losing: Int)
    case stopBackup, forgetWhere, signOut, deleteLog, deleteAccount
}

extension View {
    /// On the page's whole stack, because a confirmation covers only the view it's on, and Back would show above it.
    func settingsQuestions(_ asking: Binding<SettingsQuestion?>) -> some View { modifier(SettingsQuestions(asking: asking)) }
}

private struct SettingsQuestions: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Binding var asking: SettingsQuestion?

    private func asks(_ question: SettingsQuestion) -> Binding<Bool> {
        Binding(get: { asking == question }, set: { if $0 { asking = question } else if asking == question { asking = nil } })
    }

    private var losing: Int? { if case .startBackupOver(let version) = asking { version } else { nil } }

    func body(content: Content) -> some View {
        content
            .ouroConfirmDialog("Sign out?", isPresented: asks(.signOut),
                               description: "Your pals and handle will be here when you sign back in. Your log will be too.",
                               confirmLabel: "Sign out") {
                await model.signOut()
            }
            .poopalzConfirm("Stop backing up?", isPresented: asks(.stopBackup), description: "We'll delete the backup. Your log stays on this phone, but a new phone won't get it.",
                            confirmLabel: "Stop", tone: .destructive) { try await model.turnOffBackup() }
            .poopalzConfirm("Start over?", isPresented: Binding(get: { losing != nil }, set: { if !$0, losing != nil { asking = nil } }), description: "This deletes the backup you can't open and backs up this phone's log instead. If your old phone still works, copy its key first.",
                            confirmLabel: "Delete the old backup", tone: .destructive) {
                guard let losing else { return }
                try await model.startBackupOver(losing: losing)
            }
            .poopalzConfirm("Forget where you've been?", isPresented: asks(.forgetWhere), description: "It takes every place out of your log and stops keeping new ones.",
                            confirmLabel: "Forget", tone: .destructive) {
                model.forgetWhere()
                await model.logSaved()
                if model.logUnsaved { toast(AppModel.unsavedWords, tone: .destructive) }
            }
            .ouroConfirmDialog("Delete your whole log?", isPresented: asks(.deleteLog),
                               description: "Every drop, detail and picture goes, on all your phones. Your pals and account stay.",
                               confirmLabel: "Delete log", tone: .destructive) {
                model.deleteLog()
                await model.logSaved()
                if model.logUnsaved { toast(AppModel.unsavedWords, tone: .destructive) } else { toast("Your log is gone. Fresh start!", tone: .secondary) }
            }
            .poopalzConfirm("Delete your account?", isPresented: asks(.deleteAccount),
                               description: "This removes your account, your pals and your drops from Poopalz, and wipes your log from this phone. To wipe it from your other phones too, open the latest Poopalz there while they're online. It can't be undone.",
                               confirmLabel: "Delete account", tone: .destructive) {
                try await model.deleteAccount()
            }
    }
}
