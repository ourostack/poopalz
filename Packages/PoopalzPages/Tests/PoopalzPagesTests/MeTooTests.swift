import Foundation
import Testing
@testable import PoopalzPages

@Suite struct MeTooTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func nothingGoesUntilYouPickEvenTheOneItStartsOn() {
        var page = MeToo(given: .fields(["pals": .number(3), "landing": .flag(false)]), now: now)
        #expect(wheel(page)?.props["prompt"] == "Pick one" && wheel(page)?.props["chosen"] == "goodOl")
        send(&page)
        #expect(page.takeGo() == nil)
        pick("nonsense", &page)
        #expect(wheel(page)?.props["prompt"] == "Pick one")
        pick("goodOl", &page)
        #expect(wheel(page)?.props["prompt"] == nil)
        send(&page)
        #expect(page.takeGo() == .back(said: .fields(["kind": "goodOl"])) && page.takeGo() == nil)
    }

    @Test func theLastPickGoes() {
        var page = MeToo(given: .nothing, now: now)
        pick("giant", &page)
        pick("spicy", &page)
        #expect(wheel(page)?.props["chosen"] == "spicy")
        send(&page)
        #expect(page.takeGo() == .back(said: .fields(["kind": "spicy"])))
    }

    @Test(arguments: [(1, false, "Tell your pal", "Send it"), (3, false, "Tell all your pals", "Send it"), (1, true, "What is it?", "That's it")])
    func itSaysWhoHearsOrAsksWhatItWas(pals: Int, landing: Bool, title: String, action: String) {
        let page = MeToo(given: .fields(["pals": .number(Double(pals)), "landing": .flag(landing)]), now: now)
        #expect(page.page(now: now).children.first?.props["text"] == .text(title) && wheel(page)?.props["action"] == .text(action))
    }

    private func wheel(_ page: MeToo) -> Node? { page.page(now: now).children.first { $0.id == "metoo-wheel" } }

    private func pick(_ kind: String, _ page: inout MeToo) {
        _ = page.hear(Event(id: "metoo-wheel", name: "pick", value: .fields(["option": .text(kind)])), now: now)
    }

    private func send(_ page: inout MeToo) { _ = page.hear(Event(id: "metoo-wheel", name: "send"), now: now) }
}
