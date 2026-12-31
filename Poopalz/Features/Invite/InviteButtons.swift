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
    /// First run keeps `ShareMyLink` behind "Another way".
    var link = true
    @OuroKeptState private var texter = InviteTexter()

    var body: some View {
        VStack(spacing: 10) {
            OuroButton(more ? "Invite more pals" : "Pick your pals", systemImage: "person.2.fill", variant: more ? .soft : .solid, size: .lg, shape: .pill, fullWidth: true) {
                texter.start(model, handle: account.handle) { toast($0, tone: .destructive) }
            }
            .accessibilityIdentifier("invite.text")
            if link { ShareMyLink(account: account) }
            // One link, all of it: a few words inside a sentence are too small to hit.
            Link(destination: Links.findingPals) {
                Text("No text goes out until you press Send. If they join, we ask them to be your pal. To spot them, we keep their number and email, scrambled, for up to 90 days. \(Text("How that works").foregroundStyle(Palette.accent).underline())")
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(.rect)
            }
            .accessibilityIdentifier("invite.how")
        }
        .pickedPals(texter)
    }
}

extension View {
    /// The people you picked to invite, when there's more to do than text one of them.
    func pickedPals(_ texter: InviteTexter) -> some View { modifier(PickedPals(texter: texter)) }
}

private struct PickedPals: ViewModifier {
    @Environment(AppModel.self) private var model
    let texter: InviteTexter

    func body(content: Content) -> some View {
        content.ouroFoldSheet(isPresented: Binding(get: { !texter.picked.isEmpty && texter.visit == model.visit }, set: { if !$0 { texter.picked = [] } }), surface: Palette.cream, closeLabel: nil) { PickedPalsSheet(texter: texter) }
    }
}

/// Your one link, sent any way you like.
struct ShareMyLink: View {
    @Environment(AppModel.self) private var model
    let account: Account
    @OuroKeptState private var texter = InviteTexter()

    var body: some View {
        OuroButton("Share my link", systemImage: "square.and.arrow.up", variant: .soft, size: .lg, shape: .pill, fullWidth: true) {
            texter.share(model, account)
        }
        .accessibilityIdentifier("invite.share")
    }
}

/// Everyone you picked: add the ones already here, text the rest one at a time.
private struct PickedPalsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroFoldSheetClose) private var close
    let texter: InviteTexter
    @State private var looking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Your picks").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                    Spacer()
                    OuroButton("Done", variant: .plain) { close() }.accessibilityIdentifier("picked.done")
                }
                .padding(20)
                if let problem = texter.problem {
                    OuroBanner(problem, tone: .destructive).padding(.horizontal, 20).padding(.bottom, 8)
                }
                if texter.picked.contains(where: { texter.isUnchecked($0) }) {
                    OuroBanner("Couldn't check who's already here", description: "Anyone marked \"not checked\" may be on Poopalz already.", tone: .warning) {
                        OuroButton("Try again", variant: .soft, size: .sm, shape: .pill, loading: looking) {
                            looking = true
                            Task {
                                await texter.lookAgain()
                                looking = false
                            }
                        }
                        .accessibilityIdentifier("picked.again")
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
                ForEach(Array(texter.picked.enumerated()), id: \.element.id) { index, pick in
                    PalRow(index: index, title: pick.person.name, subtitle: subtitle(pick)) {
                        if let handle = pick.handle {
                            if !isPal(handle) { AskButton(name: pick.person.name, handle: handle, person: pick.person) }
                        } else if !texter.invited(pick.person) {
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

    private func subtitle(_ pick: InviteTexter.Picked) -> String {
        guard let handle = pick.handle else { return texter.invited(pick.person) ? "Invited" : pick.person.contact + (texter.isUnchecked(pick) ? " · not checked" : "") }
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
