import AccountKit
import ContactsUI
import MessageUI
import PoopalzCore

/// Finds and invites people from your contacts. Apple's picker runs outside the app, so there's no permission to ask for
/// and Poopalz gets only the people picked. Then Apple's Messages sheet opens with the text written, and you send it.
@MainActor @Observable
final class InviteTexter: NSObject, CNContactPickerDelegate, MFMessageComposeViewControllerDelegate {
    /// The people picked, when there's more to do than text one of them.
    var picked: [Picked] = []
    /// Why the last text from the list couldn't be started.
    private(set) var problem: String?
    /// The visit to the page the picks were made on; see `AppModel.sheet(_:)`.
    private(set) var visit: Int?

    struct Picked: Identifiable, Equatable {
        let id = UUID()
        var person: AppModel.Invitee
        /// Every number and email they could have signed up with.
        let ways: [String]
        /// Their handle, when they're already here and let pals find them.
        private(set) var handle: String?
        /// No answer came, so they may be here.
        private(set) var unchecked = false

        init(person: AppModel.Invitee, ways: [String], search: PalSearch) {
            (self.person, self.ways) = (person, ways)
            take(search)
        }

        mutating func take(_ search: PalSearch) {
            let hashes = ways.map(EmailHash.of)
            handle = search.found.first { hashes.contains($0.hash) }?.handle
            unchecked = handle == nil && !search.unchecked.isDisjoint(with: ways)
        }
    }

    var model: AppModel?
    /// The page the picker opens over.
    weak var page: UIViewController?
    private var words = ""
    private var failed: (String) -> Void = { _ in }
    /// What to do once the open Messages sheet closes, and whether the text went.
    private var closed: (Bool) -> Void = { _ in }

    func start(_ model: AppModel, handle: String, failed: @escaping (String) -> Void) {
        (self.model, words, self.failed) = (model, InviteLink.words(handle: handle), failed)
        page = UIViewController.top
        pick(animated: true)
    }

    /// Opens Apple's picker. When it isn't up within 10 seconds, as can happen on a phone that just started, iOS gives up
    /// waiting. Then it either never shows (#131), or loads a second time in the same sheet, where Done can hand over the
    /// copy nobody touched: no one, whoever you picked. So a picker that late is swapped for a new one, shown or not, which
    /// mostly opens at once because its process runs by then. Each new one gets 5 seconds longer to show, so a slow start
    /// gets there too. None opens once you've turned the page or opened something else.
    private func pick(animated: Bool, patience: Duration = .seconds(9.5)) {
        let visit = model?.visit
        model?.realApp?.prepare()
        let picker = CNContactPickerViewController()
        picker.delegate = self
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey, CNContactEmailAddressesKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count + emailAddresses.@count > 0")
        UIViewController.top?.present(picker, animated: animated)
        let asked = ContinuousClock.now
        Task { [weak self, weak picker] in
            while let picker, picker.viewIfLoaded?.window == nil, asked.duration(to: .now) < patience { try? await Task.sleep(for: .milliseconds(50)) }
            guard let picker, asked.duration(to: .now) >= .seconds(9.5) else { return }
            picker.delegate = nil
            picker.viewIfLoaded?.isHidden = true
            // One that never showed is still on its way in, and waiting for that to end would take as long as it does.
            if picker.viewIfLoaded?.window != nil { await UIViewController.settle() }
            picker.dismiss(animated: false) {
                guard let self, self.model?.visit == visit, let page = self.page, UIViewController.top === page else { return }
                self.pick(animated: false, patience: patience + .seconds(5))
            }
        }
    }

    /// Another text for someone who hasn't joined or hasn't said yes. You pick who it goes to if this phone doesn't know.
    func nudge(_ person: AppModel.Invited, _ model: AppModel) {
        guard let code = person.invite?.code ?? model.account?.inviteCode else { return }
        let contact = model.invited[person.id].flatMap { $0.contact.isEmpty ? nil : $0.contact }
        let words = person.status == .here ? InviteLink.nudgeHere : InviteLink.nudge
        compose("\(words) \(InviteLink.url(for: code, contact: contact))", to: contact) { sent in
            if sent { model.nudged(person) }
        }
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
        let people = contacts.compactMap { contact -> (AppModel.Invitee, [String])? in
            // Any of their numbers or emails could be the one they signed up with.
            let ways = contact.phoneNumbers.compactMap { AccountContact.surelyPlusOne($0.value.stringValue) } + contact.emailAddresses.map { $0.value as String }
            let emails = contact.emailAddresses.map { $0.value as String }
            // Their mobile when it's marked as one, since that's the number that gets texts.
            let phones = contact.phoneNumbers
            let phone = phones.first { [CNLabelPhoneNumberiPhone, CNLabelPhoneNumberMobile].contains($0.label) } ?? phones.first
            guard let address = phone?.value.stringValue ?? emails.first else { return nil }
            let full = CNContactFormatter.string(from: contact, style: .fullName) ?? address
            return (AppModel.Invitee(name: contact.givenName.isEmpty ? full : contact.givenName, contact: address, email: emails.first), ways)
        }
        Task { @MainActor in await look(for: people) }
    }

    /// Whether an invite to someone is out.
    func invited(_ person: AppModel.Invitee) -> Bool {
        guard let model else { return false }
        return model.waiting.contains { model.invited[$0.code]?.contact == person.contact }
    }

    /// Someone you've texted has their invite, so it no longer matters.
    func isUnchecked(_ pick: Picked) -> Bool { pick.unchecked && !invited(pick.person) }

    /// Asks again about everyone no answer came for.
    func lookAgain() async {
        let asked = picked.filter(\.unchecked)
        guard let model, !asked.isEmpty else { return }
        let search = await model.api.findPals(asked.flatMap(\.ways))
        // The list can have closed, or be another one by now.
        for index in picked.indices where asked.contains(where: { $0.id == picked[index].id }) { picked[index].take(search) }
    }

    /// One person who isn't here goes straight to Messages. Otherwise you get a list to add or text them from.
    private func look(for people: [(AppModel.Invitee, [String])]) async {
        let visit = model?.visit
        let ways = people.flatMap(\.1)
        let search = await ways.isEmpty ? PalSearch() : model?.api.findPals(ways) ?? PalSearch()
        let list = people.map { person, ways in Picked(person: person, ways: ways, search: search) }
        // A sheet opened before the picker is gone never shows.
        while page?.presentedViewController != nil { try? await Task.sleep(for: .milliseconds(50)) }
        // They've gone to another page, or tapped "pooping?".
        guard model?.visit == visit else { return }
        if list.count == 1, list[0].handle == nil, !list[0].unchecked { return await invite(list[0].person) }
        (picked, self.visit, problem) = (list, visit, nil)
    }

    /// Your one link, any way you like. Unlike `ShareLink`, this hears whether it went anywhere.
    func share(_ model: AppModel, _ account: Account) {
        let sheet = UIActivityViewController(activityItems: [ShareWords(InviteLink.words(handle: account.handle)), InviteLink.url(for: account.inviteCode)], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, sent, _, _ in if sent { model.linkShared() } }
        present(sheet)
    }

    func invite(_ person: AppModel.Invitee) async {
        problem = nil
        do {
            guard let model else { return }
            let (account, visit) = (model.account?.id, model.visit)
            let invite = try await model.invite(person)
            await UIViewController.settle()
            // Someone else has signed in by now: this isn't theirs to see or send.
            guard model.account?.id == account else { return }
            guard model.visit == visit else { return try await model.cancelInvite(invite.code) }
            compose("\(words) \(InviteLink.url(for: invite.code, contact: person.contact))", to: person.contact) { sent in
                if sent { model.inviteSent(invite) } else { Task { try? await model.cancelInvite(invite.code) } }
            }
        } catch {
            // The list covers the page, so it says so itself.
            if picked.isEmpty { failed(error.localizedDescription) } else { problem = error.localizedDescription }
        }
    }

    private func compose(_ body: String, to contact: String?, closed: @escaping (Bool) -> Void) {
        guard MFMessageComposeViewController.canSendText() else {
            // No Messages here, such as an iPad without it: whatever handles texts gets it, and we can't tell if it was sent.
            var sms = URLComponents()
            (sms.scheme, sms.path, sms.queryItems) = ("sms", contact ?? "", [URLQueryItem(name: "body", value: body)])
            // A test on the fake API stays in the app: a simulator can hang opening Messages, and then no app launches.
            if let link = sms.url, !AppConfig.current().fakeAPI { UIApplication.shared.open(link) }
            return closed(true)
        }
        self.closed = closed
        Self.texting = self
        let sheet = MFMessageComposeViewController()
        sheet.recipients = contact.map { [$0] }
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
        let closed = closed
        self.closed = { _ in }
        closed(sent)
    }

    /// Whoever has a text open.
    private static weak var texting: InviteTexter?

    /// Closes Apple's screens, which sit over the whole app, for somebody who asked for the wheel. An unsent text counts as one you closed.
    static func putAway() {
        texting?.finish(sent: false)
        Task {
            await UIViewController.settle()
            var front = UIViewController.top
            while let screen = front {
                front = screen.presentingViewController
                if screen is CNContactPickerViewController || screen is MFMessageComposeViewController || screen is UIActivityViewController { front?.dismiss(animated: true) }
            }
        }
    }

    private func present(_ controller: UIViewController) { UIViewController.top?.present(controller, animated: true) }
}

/// The invite's words, with a subject for mail.
private final class ShareWords: NSObject, UIActivityItemSource {
    private let words: String
    init(_ words: String) { self.words = words }
    func activityViewControllerPlaceholderItem(_: UIActivityViewController) -> Any { words }
    func activityViewController(_: UIActivityViewController, itemForActivityType _: UIActivity.ActivityType?) -> Any? { words }
    func activityViewController(_: UIActivityViewController, subjectForActivityType _: UIActivity.ActivityType?) -> String { "Join me on Poopalz" }
}
