import ContactsUI
import MessageUI
import PoopalzCore

/// Texts one person an invite. Apple's contact picker runs outside the app, so there's no permission to ask for and
/// Poopalz gets only the person picked. Then Apple's Messages sheet opens with the text written, and you send it.
@MainActor
final class InviteTexter: NSObject, CNContactPickerDelegate, MFMessageComposeViewControllerDelegate {
    private var model: AppModel?
    private var words = ""
    private var failed: (String) -> Void = { _ in }
    /// The invite in the open Messages sheet, taken back if it isn't sent. Nil for a nudge.
    private var unsent: Invite?

    func start(_ model: AppModel, handle: String, failed: @escaping (String) -> Void) {
        (self.model, words, self.failed) = (model, InviteLink.words(handle: handle), failed)
        let picker = CNContactPickerViewController()
        picker.delegate = self
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey, CNContactEmailAddressesKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count + emailAddresses.@count > 0")
        // With one number there's nothing to choose. Otherwise the picker asks which.
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        present(picker)
    }

    /// Another text for an invite that's still waiting.
    func nudge(_ person: AppModel.Invitee, _ invite: Invite) {
        compose("\(InviteLink.nudge) \(InviteLink.url(for: invite.code, contact: person.contact))", to: person.contact)
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        picked(contact, contact.phoneNumbers.first?.value.stringValue)
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
        picked(property.contact, (property.value as? CNPhoneNumber)?.stringValue ?? property.value as? String)
    }

    private nonisolated func picked(_ contact: CNContact, _ address: String?) {
        guard let address else { return }
        let full = CNContactFormatter.string(from: contact, style: .fullName) ?? address
        let person = AppModel.Invitee(name: contact.givenName.isEmpty ? full : contact.givenName, contact: address)
        Task { @MainActor in await invite(person) }
    }

    private func invite(_ person: AppModel.Invitee) async {
        do {
            guard let invite = try await model?.invite(person) else { return }
            unsent = invite
            while Self.top?.transitionCoordinator != nil || Self.top?.isBeingDismissed == true { try await Task.sleep(for: .milliseconds(50)) }
            compose("\(words) \(InviteLink.url(for: invite.code, contact: person.contact))", to: person.contact)
        } catch { failed(error.localizedDescription) }
    }

    private func compose(_ body: String, to contact: String) {
        guard MFMessageComposeViewController.canSendText() else {
            // No Messages here, such as an iPad without it: whatever handles texts gets it, and we can't tell if it was sent.
            var sms = URLComponents()
            (sms.scheme, sms.path, sms.queryItems) = ("sms", contact, [URLQueryItem(name: "body", value: body)])
            if let link = sms.url { UIApplication.shared.open(link) }
            return finish(sent: true)
        }
        let sheet = MFMessageComposeViewController()
        sheet.recipients = [contact]
        sheet.body = body
        sheet.messageComposeDelegate = self
        present(sheet)
    }

    nonisolated func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
        MainActor.assumeIsolated {
            controller.dismiss(animated: true)
            finish(sent: result == .sent)
        }
    }

    private func finish(sent: Bool) {
        guard let invite = unsent, let model else { return }
        unsent = nil
        if sent { model.inviteSent(invite) } else { Task { try? await model.cancelInvite(invite.code) } }
    }

    private func present(_ controller: UIViewController) { Self.top?.present(controller, animated: true) }

    private static var top: UIViewController? {
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
