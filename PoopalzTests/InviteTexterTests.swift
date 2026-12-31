import ContactsUI
import PoopalzCore
import Testing
@testable import Poopalz

@MainActor struct InviteTexterTests {
    /// The list of picks opens over the same page as the picker, and a sheet opened before that's closed never shows.
    @Test(.timeLimit(.minutes(1))) func thePicksWaitForEverySheetToClose() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        // Plain sheets stand in for the picker: a simulator that just started can take a minute to open Apple's.
        let (first, second) = (UIViewController(), UIViewController())
        page.present(first, animated: false)
        try await until { first.view.window != nil && first.transitionCoordinator == nil }
        first.present(second, animated: false)
        try await until { second.view.window != nil && second.transitionCoordinator == nil }

        // The one in front is gone and the one behind isn't yet.
        first.dismiss(animated: false)
        try await until { first.presentedViewController == nil && first.transitionCoordinator == nil }
        let texter = InviteTexter()
        texter.page = page
        texter.contactPicker(CNContactPickerViewController(), didSelect: ["Anna", "Kate"].map(Self.contact))
        for _ in 0..<150 where texter.picked.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(texter.picked.isEmpty, "a picker is still open")

        page.dismiss(animated: false)
        try await until { !texter.picked.isEmpty }
        #expect(texter.picked.map(\.person.name) == ["Anna", "Kate"])
    }

    /// One person nobody could check may be here, so they stay in the list instead of going straight to a text.
    @Test(.timeLimit(.minutes(1)), arguments: [["Kate"], ["Anna", "Kate"]]) func aPickNobodyCouldCheckSaysSoUntilItsChecked(names: [String]) async throws {
        let kate = Pal(id: "pal-kate", name: "Kate", handle: "kate")
        var seed = FakePoopalzService.Seed()
        seed.here = ["kate@example.com": kate]
        let fake = FakePoopalzService(seed: seed)
        let defaults = UserDefaults(suiteName: "poopalz.tests.\(UUID().uuidString)")!
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        let model = AppModel(api: fake, tokens: MemoryTokenStore("t"), logFile: GutLogFile(url: file), defaults: defaults)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        await fake.setOffline(true)

        let texter = InviteTexter()
        let page = UIViewController()
        (texter.model, texter.page) = (model, page)
        texter.contactPicker(CNContactPickerViewController(), didSelect: names.map { Self.contact($0, email: "\($0.lowercased())@example.com") })
        try await until { !texter.picked.isEmpty }
        #expect(texter.picked.map(\.person.name) == names)
        #expect(texter.picked.allSatisfy { $0.unchecked && $0.handle == nil })

        // Still nobody to ask, and no invite to text either. The list stays, and says why.
        await texter.lookAgain()
        #expect(texter.picked.allSatisfy { texter.isUnchecked($0) })
        await texter.invite(texter.picked[0].person)
        #expect(texter.problem == PoopalzServiceError.unreachable.localizedDescription)
        #expect(texter.picked.map(\.person.name) == names)

        await fake.setOffline(false)
        // Someone who has their invite no longer needs checking.
        let invite = try await model.invite(texter.picked[0].person)
        model.inviteSent(invite)
        #expect(texter.picked.map { texter.isUnchecked($0) } == names.indices.map { $0 > 0 })

        await texter.lookAgain()
        #expect(texter.picked.allSatisfy { !$0.unchecked })
        #expect(texter.picked.map(\.handle) == names.map { $0 == "Kate" ? "kate" : nil })
    }

    private func until(_ done: () -> Bool) async throws {
        while !done() { try await Task.sleep(for: .milliseconds(20)) }
    }

    private static func contact(_ name: String) -> CNContact { contact(name, email: nil) }

    private static func contact(_ name: String, email: String?) -> CNContact {
        let contact = CNMutableContact()
        contact.givenName = name
        contact.phoneNumbers = [CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: name == "Kate" ? "555-0101" : "555-0100"))]
        if let email { contact.emailAddresses = [CNLabeledValue(label: CNLabelHome, value: email as NSString)] }
        return contact
    }
}
