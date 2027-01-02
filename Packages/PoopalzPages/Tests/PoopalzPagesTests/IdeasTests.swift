import Foundation
import Testing
@testable import PoopalzPages

@Suite struct IdeasTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func itsTitleFollowsTheBoard() {
        var page = Ideas(given: .nothing, now: now)
        #expect(title(page) == "Got an idea?")
        tell(&page, "turn", ["yours": .flag(true)])
        #expect(title(page) == "Your idea")
        tell(&page, "turn", ["yours": .flag(false)])
        #expect(title(page) == "Got an idea?")
    }

    @Test func showMeGoesToTheWheelAndNowhereItDoesntKnow() {
        var page = Ideas(given: .nothing, now: now)
        tell(&page, "open", ["place": "moon"])
        #expect(page.takeGo() == nil)
        tell(&page, "open", ["place": "wheel"])
        #expect(page.takeGo() == .to("drop") && page.takeGo() == nil)
    }

    private func title(_ page: Ideas) -> Prop? { page.page(now: now).children.first { $0.id == "ideas-title" }?.props["text"] }

    private func tell(_ page: inout Ideas, _ name: String, _ value: [String: Value]) {
        _ = page.hear(Event(id: "ideas-board", name: name, value: .fields(value)), now: now)
    }
}
