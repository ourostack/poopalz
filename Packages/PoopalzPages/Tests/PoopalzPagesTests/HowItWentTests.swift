import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct HowItWentTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func tappingAShapeAgainTakesItOff() {
        var page = made()
        #expect(words("how-shape-words", page) == "1 is hard, 4 is smooth, 7 is watery. Tap the closest.")
        shape("4", &page)
        #expect(part("how-shapes", page)?.props["chosen"] == "4" && words("how-shape-words", page) == "Type 4: \(BristolType.four.summary.lowercased())")
        shape("9", &page)
        shape("4", &page)
        #expect(part("how-shapes", page)?.props["chosen"] == nil)
    }

    @Test func whatIsNotAskedAnyMoreCanStillComeOff() {
        let food = Food.meat
        #expect(part("how-food-\(food.rawValue)", made()) == nil)
        var page = made { $0.foods = [food] }
        press("how-food-\(food.rawValue)", &page)
        #expect(page.entry.foods.isEmpty && words("how-food-\(food.rawValue)", page) == "\(food.emoji) \(food.label)")
    }

    @Test func onlyAWarningSignSaysToGetItChecked() {
        let red = GutNotice.blood, plain = GutNotice.bloating
        var page = made()
        press("how-notice-\(plain.rawValue)", &page)
        #expect(page.entry.notices == [plain] && part("how-checked", page) == nil)
        press("how-notice-\(red.rawValue)", &page)
        #expect(part("how-checked", page) != nil)
    }

    @Test func itAsksAboutTheDayBeforeOnceTwoHoursHavePassed() throws {
        let page = made()
        #expect(words("how-ate-title", page) == "What've you had since yesterday?")
        let next = try #require(page.nextChange(after: now))
        #expect(words("how-ate-title", page, at: next) == "What'd you have the day before?" && page.nextChange(after: next) == nil)
    }

    @Test func badgesShowOnlyRightAfterwards() {
        #expect(words("how-badges-title", made { $0.earned = [Badge.allCases[0]] }) == "New badge!")
        #expect(words("how-badges-title", made { $0.earned = Array(Badge.allCases.prefix(2)) }) == "2 new badges!")
        #expect(part("how-badges", made(asking: false) { $0.earned = [Badge.allCases[0]] }) == nil)
    }

    @Test func itSaysWhatYourPalsSeeAndWhatTheyDont() {
        #expect(words("how-bowl-words", made())?.hasPrefix("Just this poo.") == true)
        #expect(words("how-bowl-words", made { $0.shown = ["felix"] }) == "There's nothing to see until you fill something in.")
        #expect(words("how-bowl-words", made { ($0.shown, $0.bristol) = (["felix", "maya"], .four) })?.hasPrefix("Felix and Maya can see what you tapped") == true)
        #expect(words("how-bowl-words", made { ($0.shown, $0.bristol, $0.missed) = (["felix"], .four, ["felix"]) }) == "This poo never went to Felix, so there's nothing in their feed to show it on.")
        #expect(part("how-bowl", made { $0.isSent = false }) == nil)
        #expect(part("how-bowl", HowItWent(.init(at: now), asking: true, pals: [])) == nil)
    }

    @Test func takingItBackForgetsWhomItNeverReached() {
        var page = made { ($0.shown, $0.missed) = (["felix"], ["felix"]) }
        press("how-bowl-back", &page)
        #expect(words("how-bowl-words", page)?.hasPrefix("Just this poo.") == true)
    }

    @Test func whoYouPickIsOfferedAgainOnceYouTakeItBack() {
        var page = made()
        press("how-bowl-pick", &page)
        guard case .open("bowl", let given) = page.takeGo() else { return #expect(Bool(false), "the picker didn't open") }
        var picker = InnerBowlPicker(given: given, now: now)
        #expect(find("bowl-show", picker.page(now: now))?.props["disabled"] == .flag(true))
        for id in ["bowl-show", "bowl-pal-priya"] { _ = picker.hear(Event(id: id, name: "press"), now: now) }
        #expect(picker.takeGo() == nil, "a pal on an old app was picked")
        for id in ["bowl-pal-felix", "bowl-pal-maya", "bowl-pal-maya", "bowl-show"] { _ = picker.hear(Event(id: id, name: "press"), now: now) }
        guard case .back(let said) = picker.takeGo() else { return #expect(Bool(false), "the picker stayed") }
        _ = page.hear(Event(id: "bowl", name: "returned", value: said), now: now)
        #expect(page.entry.shown == ["felix"] && words("how-bowl-pick", page) == "🥣 Shown to Felix")
        press("how-bowl-back", &page)
        #expect(page.entry.shown.isEmpty && words("how-bowl-show", page) == "🥣 Show Felix")
        press("how-bowl-show", &page)
        #expect(page.entry.shown == ["felix"])
    }

    @Test func nothingIsDeletedBeforeYouSaySo() {
        var page = made { $0.earned = [Badge.allCases[0]] }
        press("how-delete-yes", &page)
        #expect(page.takeGo() == nil)
        press("how-delete", &page)
        #expect(page.takeGo() == nil && page.takeFocus() == "how-delete-no")
        #expect(words("how-deleting-words", page) == "It goes from your log and your pals' feeds, reactions and all. The badge it earned goes too. A notification they already got stays on their phone.")
        press("how-delete-no", &page)
        #expect(part("how-deleting", page) == nil && page.takeFocus() == "how-delete")
        press("how-delete", &page)
        press("how-delete-yes", &page)
        #expect(page.takeGo() == .back(said: .fields(["deleted": .flag(true)])))
    }

    private func made(asking: Bool = true, _ change: (inout HowItWent.Entry) -> Void = { _ in }) -> HowItWent {
        var entry = HowItWent.Entry(at: now.addingTimeInterval(-360))
        change(&entry)
        return HowItWent(entry, asking: asking, pals: PalWhoSees.madeUp)
    }

    private func find(_ id: String, _ node: Node) -> Node? { node.id == id ? node : node.children.lazy.compactMap { find(id, $0) }.first }
    private func part(_ id: String, _ page: HowItWent, at time: Date? = nil) -> Node? { find(id, page.page(now: time ?? now)) }

    private func words(_ id: String, _ page: HowItWent, at time: Date? = nil) -> String? {
        let props = part(id, page, at: time)?.props
        guard case .text(let words) = props?["text"] ?? props?["label"] else { return nil }
        return words
    }

    private func press(_ id: String, _ page: inout HowItWent) { _ = page.hear(Event(id: id, name: "press"), now: now) }
    private func shape(_ option: String, _ page: inout HowItWent) { _ = page.hear(Event(id: "how-shapes", name: "pick", value: .fields(["option": .text(option)])), now: now) }
}
