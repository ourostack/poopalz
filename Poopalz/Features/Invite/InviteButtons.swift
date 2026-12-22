import OuroHX
import PoopalzCore
import SwiftUI

/// Pick pals from your contacts to add or text, or share your one link any other way. First run and My Pals both use it.
struct InviteButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    let account: Account
    /// Some are out already, so this is for the next one.
    var more = false
    @State private var texter = InviteTexter()

    var body: some View {
        VStack(spacing: 10) {
            OuroButton(more ? "Invite more pals" : "Pick your pals", systemImage: "person.2.fill", variant: more ? .soft : .primary, size: .lg, shape: .pill, fullWidth: true) {
                texter.start(model, handle: account.handle) { toast($0, tone: .destructive) }
            }
            .accessibilityIdentifier("invite.text")
            ShareLink(item: InviteLink.url(for: account.inviteCode), subject: Text("Join me on Poopalz"), message: Text(InviteLink.words(handle: account.handle))) {
                Label("Share my link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(.ouro(.soft, size: .lg, shape: .pill, fullWidth: true))
            .simultaneousGesture(TapGesture().onEnded { model.telemetry.count(.inviteSent) })
            .accessibilityIdentifier("invite.share")
            Text("You choose who from your contacts. We never see the rest, and nothing is sent until you send it.")
                .font(.poopalz(.footnote, weight: .regular))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(isPresented: Binding(get: { !texter.picked.isEmpty }, set: { if !$0 { texter.picked = [] } })) { PickedPalsSheet(texter: texter) }
    }
}

/// Everyone you picked: add the ones already here, text the rest one at a time.
private struct PickedPalsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let texter: InviteTexter

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Your picks").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                    Spacer()
                    OuroButton("Done", variant: .plain) { dismiss() }.accessibilityIdentifier("picked.done")
                }
                .padding(20)
                ForEach(Array(texter.picked.enumerated()), id: \.element.id) { index, pick in
                    PalRow(index: index, title: pick.person.name, subtitle: subtitle(pick)) {
                        if let handle = pick.handle {
                            if !isPal(handle) { AskButton(name: pick.person.name, handle: handle, person: pick.person) }
                        } else if !invited(pick.person) {
                            OuroButton("Text", variant: .soft, shape: .pill) { Task { await texter.invite(pick.person) } }
                                .accessibilityLabel("Text \(pick.person.name) an invite")
                                .accessibilityIdentifier("picked.text")
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.cream)
        .presentationCornerRadius(32)
    }

    private func isPal(_ handle: String) -> Bool { model.pals.contains { $0.handle == handle } }
    private func invited(_ person: AppModel.Invitee) -> Bool { model.waiting.contains { model.invited[$0.code] == person } }

    private func subtitle(_ pick: InviteTexter.Picked) -> String {
        guard let handle = pick.handle else { return invited(pick.person) ? "Invited" : pick.person.contact }
        return isPal(handle) ? "Already your pal" : "Already here as @\(handle)"
    }
}

/// Your link as a QR code, for a pal who's right there.
struct InviteCodeSheet: View {
    let account: Account

    var body: some View {
        VStack(spacing: 16) {
            Text("Point their camera here").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let code = Self.qr(InviteLink.url(for: account.inviteCode).absoluteString) {
                Image(uiImage: code).interpolation(.none).resizable().scaledToFit()
                    .padding(16)
                    .background(.white, in: .rect(cornerRadius: 24))
                    .frame(maxWidth: 280)
                    .accessibilityLabel("QR code for your invite link")
                    .accessibilityIdentifier("invite.qr")
            }
            Text("@\(account.handle)").font(.poopalz(.headline, weight: .semibold)).foregroundStyle(Palette.muted)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.cream)
        .presentationCornerRadius(32)
    }

    private static func qr(_ text: String) -> UIImage? {
        let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(text.utf8), "inputCorrectionLevel": "M"])
        guard let image = filter?.outputImage, let drawn = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: drawn)
    }
}
