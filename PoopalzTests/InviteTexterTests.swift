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

    @Test(.timeLimit(.minutes(1))) func aFailedCheckKeepsThePersonAvailableToText() async throws {
        let fake = FakePoopalzService()
        await fake.setOffline(true)
        let suite = "poopalz.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent(suite).appendingPathComponent("log.json")
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: log), defaults: defaults)
        let texter = InviteTexter(model: model)

        let person = Self.contact("Anna")
        person.emailAddresses = [CNLabeledValue(label: CNLabelHome, value: "anna@example.com" as NSString)]
        texter.contactPicker(CNContactPickerViewController(), didSelect: [person])
        try await until { !texter.picked.isEmpty }
        #expect(texter.checkFailed)
        #expect(texter.picked.map(\.person.name) == ["Anna"])
        #expect(texter.picked[0].handle == nil)
        #expect(await fake.requestCount == 1, "a failed check must not start a text")
    }

    private func until(_ done: () -> Bool) async throws {
        while !done() { try await Task.sleep(for: .milliseconds(20)) }
    }

    private static func contact(_ name: String) -> CNMutableContact {
        let contact = CNMutableContact()
        contact.givenName = name
        contact.phoneNumbers = [CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: "555-0100"))]
        return contact
    }
}
