import OuroHX
import PoopalzCore
import SwiftUI

/// Text one pal an invite made for them, or share your one link any other way. First run and My Pals both use it.
struct InviteButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    let account: Account
    @State private var texter = InviteTexter()

    var body: some View {
        VStack(spacing: 10) {
            OuroButton("Text a pal", systemImage: "message.fill", size: .lg, shape: .pill, fullWidth: true) {
                texter.start(model, handle: account.handle) { toast($0, tone: .destructive) }
            }
            .accessibilityIdentifier("invite.text")
            ShareLink(item: InviteLink.url(for: account.inviteCode), subject: Text("Be my Poopalz pal"), message: Text(InviteLink.words(handle: account.handle))) {
                Label("Share my link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(.ouro(.soft, size: .lg, shape: .pill, fullWidth: true))
            .simultaneousGesture(TapGesture().onEnded { model.telemetry.count(.inviteSent) })
            .accessibilityIdentifier("invite.share")
        }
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
