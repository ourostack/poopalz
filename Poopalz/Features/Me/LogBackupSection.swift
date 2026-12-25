import OuroHX
import PoopalzCore
import SwiftUI

/// The locked backup of your gut log: on or off, how it's going, and its key when a phone needs one.
struct LogBackupSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    /// The screen asks these, because a confirmation covers only the view it's on.
    @Binding var turningOff: Bool
    @Binding var startingOver: Bool
    @State private var working = false

    private var id: String { model.account?.id ?? "" }
    private var isOn: Bool { model.backup.status == .idle ? !model.backup.isOff(accountID: id) : model.backup.status != .off }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { isOn }, set: { $0 ? restart() : (turningOff = true) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Back up my log").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                    Text("So it's there on your next phone. Your phone locks it first and iCloud Keychain keeps the key. We can't open it.")
                        .font(.poopalz(.footnote, weight: .regular))
                        .foregroundStyle(Palette.muted)
                }
            }
            .tint(Palette.teal)
            .disabled(working)
            .accessibilityIdentifier("me.backup")
            switch model.backup.status {
            case .idle, .off: EmptyView()
            case .saved:
                Menu {
                    Button("Copy my key", systemImage: "key") {
                        guard let key = model.backup.keyToCopy(accountID: id) else { return }
                        // Gone from the clipboard in two minutes, and never sent to your other devices' clipboards.
                        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: key]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                        toast("Copied. Keep it somewhere safe.", tone: .success)
                    }
                } label: {
                    Label("Backed up", systemImage: "lock.fill")
                        .font(.poopalz(.footnote, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityIdentifier("me.backedUp")
            case .needsKey:
                OuroBanner("Your old log is safe, but its key isn't on this phone yet. If iCloud Keychain is on, it should turn up by itself. Or copy the key from your other phone and paste it here.")
                HStack {
                    PasteButton(payloadType: String.self) { pasted in Task { @MainActor in paste(pasted.first ?? "") } }
                        .buttonBorderShape(.capsule)
                        .tint(Palette.accent)
                    OuroButton("Start over", variant: .plain) { startingOver = true }
                }
                .accessibilityIdentifier("me.needsKey")
            case .needsUpdate:
                OuroBanner("A newer Poopalz made your backup. Update the app and your log will catch up.")
            case .failed(let why):
                OuroBanner("Not backed up yet. \(why)")
            }
        }
    }

    private func restart() {
        working = true
        Task {
            defer { working = false }
            do {
                try await model.turnOnBackup()
            } catch { toast(error.localizedDescription, tone: .destructive) }
        }
    }

    private func paste(_ key: String) {
        guard (try? model.backup.paste(key, accountID: id)) == true else {
            toast("That isn't a Poopalz key.", tone: .destructive)
            return
        }
        Task {
            await model.syncLog()
            if model.backup.status == .needsKey { toast("That key is for a different log.", tone: .destructive) }
        }
    }
}

extension LogBackup.Status {
    /// Something only you can put right, or a backup that isn't getting through.
    var needsYou: Bool {
        switch self {
        case .idle, .saved, .off: false
        case .needsKey, .needsUpdate, .failed: true
        }
    }
}
