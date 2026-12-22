import MessageUI
import OuroHX
import PoopalzCore
import SwiftUI

/// Your one invite link, by text or any other way. First run and My Pals both use it.
struct InviteButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let account: Account
    @State private var texting = false

    private var url: URL { InviteLink.url(for: account.inviteCode) }
    private var words: String { InviteLink.words(handle: account.handle) }

    var body: some View {
        VStack(spacing: 10) {
            OuroButton("Text a pal", systemImage: "message.fill", size: .lg, shape: .pill, fullWidth: true, action: text)
                .accessibilityIdentifier("invite.text")
            ShareLink(item: url, subject: Text("Be my Poopalz pal"), message: Text(words)) {
                Label("Share my link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(.ouro(.soft, size: .lg, shape: .pill, fullWidth: true))
            .simultaneousGesture(TapGesture().onEnded { model.telemetry.count(.inviteSent) })
            .accessibilityIdentifier("invite.share")
        }
        .sheet(isPresented: $texting) {
            MessageComposer(body: "\(words) \(url.absoluteString)") { sent in
                texting = false
                if sent { model.telemetry.count(.inviteSent) }
            }
            .ignoresSafeArea()
        }
    }

    private func text() {
        if MFMessageComposeViewController.canSendText() { return texting = true }
        var sms = URLComponents()
        sms.scheme = "sms"
        sms.queryItems = [URLQueryItem(name: "body", value: "\(words) \(url.absoluteString)")]
        if let link = sms.url { openURL(link) }
    }
}

/// Apple's own Messages sheet with the invite already written. You pick who gets it there, so Poopalz never sees
/// your contacts.
private struct MessageComposer: UIViewControllerRepresentable {
    let body: String
    let done: (_ sent: Bool) -> Void

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            done(result == .sent)
        }
    }
}
