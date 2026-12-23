import ContactsUI
import PoopalzCore
import Testing
@testable import Poopalz

@MainActor struct InviteTexterTests {
    /// A slow iPhone can open Apple's picker twice, one over the other, and close them one after the other
    /// (ourostack/poopalz run 51247442585). The picks used to be lost between the two.
    @Test(.timeLimit(.minutes(1))) func thePicksWaitForBothPickersToClose() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(api: FakePoopalzService(), tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))

        let texter = InviteTexter()
        texter.start(model, handle: "ari") { _ in }
        while page.presentedViewController == nil { try await Task.sleep(for: .milliseconds(20)) }
        await UIViewController.settle()
        let picker = try #require(page.presentedViewController as? CNContactPickerViewController)
        let second = UIViewController()
        picker.present(second, animated: false)

        texter.contactPicker(picker, didSelect: ["Anna", "Kate"].map(Self.contact))
        second.dismiss(animated: false)
        try await Task.sleep(for: .milliseconds(500))
        #expect(texter.picked.isEmpty, "a picker is still open")

        page.dismiss(animated: false)
        while texter.picked.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(texter.picked.map(\.person.name) == ["Anna", "Kate"])
    }

    private static func contact(_ name: String) -> CNContact {
        let contact = CNMutableContact()
        contact.givenName = name
        contact.phoneNumbers = [CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: "555-0100"))]
        return contact
    }
}
