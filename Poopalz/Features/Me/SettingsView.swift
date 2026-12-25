import OuroHX
import PoopalzCore
import SwiftUI

/// Behind the Settings button on Me: your backup, who can find you, what we count, and the way out.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var stoppingBackup = false
    @State private var restartingBackup = false
    @State private var confirmDeleteLog = false
    @State private var confirmDeleteAccount = false
    @State private var confirmSignOut = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                switches
                VStack(spacing: 8) {
                    OuroButton("Sign out", systemImage: "rectangle.portrait.and.arrow.right", variant: .soft, shape: .pill, fullWidth: true) { confirmSignOut = true }
                        .accessibilityIdentifier("me.signOut")
                    OuroButton("Delete all log data", systemImage: "trash", tone: .destructive, variant: .outline, shape: .pill, fullWidth: true) {
                        confirmDeleteLog = true
                    }
                    OuroButton("Delete account", systemImage: "person.crop.circle.badge.xmark", tone: .destructive, variant: .plain, fullWidth: true) {
                        confirmDeleteAccount = true
                    }
                    .accessibilityIdentifier("me.deleteAccount")
                }
                .padding(.top, 8)
                HStack(spacing: 24) {
                    Link("Privacy at Poopalz", destination: Links.privacy)
                    Link("Get help", destination: Links.support)
                }
                .font(.poopalz(.footnote, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
        .background(Palette.cream)
        .poopalzTopBar("Settings")
        .ouroConfirmDialog("Sign out?", isPresented: $confirmSignOut,
                           description: "Your pals and handle will be here when you sign back in. Your log will be too.",
                           confirmLabel: "Sign out") {
            await model.signOut()
        }
        .poopalzConfirm("Stop backing up?", isPresented: $stoppingBackup, description: "We'll delete the backup. Your log stays on this phone, but a new phone won't get it.",
                        confirmLabel: "Stop", tone: .destructive) { try await model.turnOffBackup() }
        .poopalzConfirm("Start over?", isPresented: $restartingBackup, description: "This deletes the backup you can't open and backs up this phone's log instead. If your old phone still works, copy its key first.",
                        confirmLabel: "Delete the old backup", tone: .destructive) {
            try await model.turnOnBackup(droppingBackup: true)
        }
        .ouroConfirmDialog("Delete your whole log?", isPresented: $confirmDeleteLog,
                           description: "Every drop and detail goes, on all your phones. Your pals and account stay.",
                           confirmLabel: "Delete log", tone: .destructive) {
            model.deleteLog()
            if model.logUnsaved { toast(AppModel.unsavedWords, tone: .destructive) } else { toast("Your log is gone. Fresh start!", tone: .secondary) }
        }
        .poopalzConfirm("Delete your account?", isPresented: $confirmDeleteAccount,
                           description: "This removes your account, your pals and your drops from Poopalz, and wipes your log from this phone. To wipe it from your other phones too, open the latest Poopalz there while they're online. It can't be undone.",
                           confirmLabel: "Delete account", tone: .destructive) {
            try await model.deleteAccount()
        }
    }

    /// Where your things live, and what Poopalz counts.
    private var switches: some View {
        @Bindable var telemetry = model.telemetry
        return PoopalzCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your log, your business").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                if model.isSignedIn { LogBackupSection(turningOff: $stoppingBackup, startingOver: $restartingBackup) }
                if model.account != nil { FindableToggle() }
                Toggle(isOn: $telemetry.isOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Help fix Poopalz").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                        Text("Sends us crash reports, and totals like how many poos were sent today. Never your name, or anything from your private log.")
                            .font(.poopalz(.footnote, weight: .regular))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .tint(Palette.teal)
                .accessibilityIdentifier("me.telemetry")
            }
        }
    }
}
