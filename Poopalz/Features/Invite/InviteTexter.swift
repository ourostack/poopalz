import ContactsUI
import MessageUI
import PoopalzCore

/// Finds and invites people from your contacts. Apple's picker runs outside the app, so there's no permission to ask for
/// and Poopalz gets only the people picked. Then Apple's Messages sheet opens with the text written, and you send it.
@MainActor @Observable
final class InviteTexter: NSObject, CNContactPickerDelegate, MFMessageComposeViewControllerDelegate {
    /// The people picked, when there's more to do than text one of them.
    var picked: [Picked] = []

    struct Picked: Identifiable, Equatable {
        let id = UUID()
        var person: AppModel.Invitee
        /// Their handle, when they're already here and let pals find them.
        var handle: String?
    }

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
        present(picker)
    }

    /// Another text for an invite that's still waiting.
    func nudge(_ person: AppModel.Invitee, _ invite: Invite) {
        compose("\(InviteLink.nudge) \(InviteLink.url(for: invite.code, contact: person.contact))", to: person.contact)
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
        let people = contacts.compactMap { contact -> (AppModel.Invitee, [String])? in
            let emails = contact.emailAddresses.map { $0.value as String }
            // Their mobile when it's marked as one, since that's the number that gets texts.
            let phones = contact.phoneNumbers
            let phone = phones.first { [CNLabelPhoneNumberiPhone, CNLabelPhoneNumberMobile].contains($0.label) } ?? phones.first
            guard let address = phone?.value.stringValue ?? emails.first else { return nil }
            let full = CNContactFormatter.string(from: contact, style: .fullName) ?? address
            return (AppModel.Invitee(name: contact.givenName.isEmpty ? full : contact.givenName, contact: address, email: emails.first), emails)
        }
        Task { @MainActor in await look(for: people) }
    }

    /// One person who isn't here goes straight to Messages. Otherwise you get a list to add or text them from.
    private func look(for people: [(AppModel.Invitee, [String])]) async {
        let emails = Array(people.flatMap(\.1).prefix(50))
        let found = emails.isEmpty ? [] : (try? await model?.api.findPals(emails: emails)) ?? []
        let list = people.map { person, emails in
            let hashes = emails.map(EmailHash.of)
            return Picked(person: person, handle: found.first { hashes.contains($0.hash) }?.handle)
        }
        if list.count == 1, list[0].handle == nil { return await invite(list[0].person) }
        await UIViewController.settle()
        picked = list
    }

    /// Your one link, any way you like. Unlike `ShareLink`, this hears whether it went anywhere.
    func share(_ model: AppModel, _ account: Account) {
        let sheet = UIActivityViewController(activityItems: [ShareWords(InviteLink.words(handle: account.handle)), InviteLink.url(for: account.inviteCode)], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, sent, _, _ in if sent { model.linkShared() } }
        present(sheet)
    }

    func invite(_ person: AppModel.Invitee) async {
        do {
            guard let invite = try await model?.invite(person) else { return }
            unsent = invite
            await UIViewController.settle()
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

    private func present(_ controller: UIViewController) { UIViewController.top?.present(controller, animated: true) }
}

/// The invite's words, with a subject for mail.
private final class ShareWords: NSObject, UIActivityItemSource {
    private let words: String
    init(_ words: String) { self.words = words }
    func activityViewControllerPlaceholderItem(_: UIActivityViewController) -> Any { words }
    func activityViewController(_: UIActivityViewController, itemForActivityType _: UIActivity.ActivityType?) -> Any? { words }
    func activityViewController(_: UIActivityViewController, subjectForActivityType _: UIActivity.ActivityType?) -> String { "Be my Poopalz pal" }
}
