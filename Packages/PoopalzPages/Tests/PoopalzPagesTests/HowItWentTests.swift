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
        var page = made { $0.ate = [food.rawValue] }
        press("how-food-\(food.rawValue)", &page)
        #expect(page.entry?.foods.isEmpty == true && words("how-food-\(food.rawValue)", page) == "\(food.emoji) \(food.label)")
    }

    @Test func onlyAWarningSignSaysToGetItChecked() {
        let red = GutNotice.blood, plain = GutNotice.bloating
        var page = made()
        press("how-notice-\(plain.rawValue)", &page)
        #expect(page.entry?.notices == [plain] && part("how-checked", page) == nil)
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
        #expect(words("how-badges-title", made(earned: [Badge.allCases[0]])) == "New badge!")
        #expect(words("how-badges-title", made(earned: Array(Badge.allCases.prefix(2)))) == "2 new badges!")
        #expect(part("how-badges", made(asking: false, earned: [Badge.allCases[0]])) == nil)
    }

    @Test func itSaysWhatYourPalsSeeAndWhatTheyDont() {
        #expect(words("how-bowl-words", made())?.hasPrefix("Just this poo.") == true)
        #expect(words("how-bowl-words", made(shown: ["felix"])) == "There's nothing to see until you fill something in.")
        #expect(words("how-bowl-words", made(shown: ["felix", "maya"]) { $0.bristol = .four })?.hasPrefix("Felix and Maya can see what you tapped") == true)
        #expect(words("how-bowl-words", made(shown: ["felix"], missed: ["felix"]) { $0.bristol = .four }) == "This poo never went to Felix, so there's nothing in their feed to show it on.")
        #expect(part("how-bowl", made(dropID: nil)) == nil)
        #expect(part("how-bowl", HowItWent(GutLogEntry(type: .goodOl, at: now, dropID: "d"), asking: true, pals: [])) == nil)
    }

    @Test func takingItBackForgetsWhomItNeverReached() {
        var page = made(shown: ["felix"], missed: ["felix"])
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
        #expect(page.entry?.shown == ["felix"] && words("how-bowl-pick", page) == "🥣 Shown to Felix")
        press("how-bowl-back", &page)
        #expect(page.entry?.shown?.isEmpty != false && words("how-bowl-show", page) == "🥣 Show Felix")
        press("how-bowl-show", &page)
        #expect(page.entry?.shown == ["felix"])
    }

    @Test func nothingIsDeletedBeforeYouSaySo() {
        var page = made(earned: [Badge.allCases[0]])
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

    // MARK: A real one

    @Test func eachTapOnARealOneReachesItsLog() {
        let mine = real(), other = real()
        var phone = FakePhone("sam", GutLog(entries: [mine, other])), page = open(mine)
        #expect(part("how-shapes", page) == nil && part("how-done", page) != nil, "it shows none before the phone has said")
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        #expect(part("how-bowl", page) == nil, "it can't reach a pal yet")
        for (id, name, value) in [("how-shapes", "pick", Value.fields(["option": "4"])), ("how-notice-bloating", "press", .nothing), ("how-food-\(Food.asked[0].rawValue)", "press", .nothing)] {
            serve(page.hear(Event(id: id, name: name, value: value), now: now), &page, &phone)
        }
        let saved = phone.log()?.entries.first { $0.id == mine.id }
        #expect(saved?.bristol == .four && saved?.notices == [.bloating] && saved?.foods == [Food.asked[0]] && saved == page.entry)
        #expect(phone.log()?.entries.contains(other) == true && phone.settings["poopalz.toShow.sam"] == nil)
        #expect(page.hear(Event(id: "how-done", name: "press"), now: now) == nil && page.takeGo() == .back())
    }

    @Test func doneWaitsForTheSave() {
        let mine = real()
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = open(mine)
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        let saving = page.hear(Event(id: "how-notice-bloating", name: "press"), now: now)
        #expect(page.hear(Event(id: "how-done", name: "press"), now: now) == nil && page.takeGo() == nil)
        serve(saving, &page, &phone)
        #expect(page.takeGo() == .back() && phone.log()?.entries[0].notices == [.bloating])
    }

    @Test func aFullPhoneSaysSoAndTriesAgain() {
        let mine = real()
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = open(mine)
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        phone.refuses = ["write gut-log.json": "full"]
        let saving = page.hear(Event(id: "how-notice-bloating", name: "press"), now: now)
        _ = page.hear(Event(id: "how-done", name: "press"), now: now)
        serve(saving, &page, &phone)
        #expect(page.takeGo() == nil && part("how-unsaved", page) != nil && page.takeSay()?.hasPrefix("Not saved.") == true)
        var leaving = page
        _ = leaving.hear(Event(id: "how-done", name: "press"), now: now)
        #expect(leaving.takeGo() == .back(), "nobody is kept on the page")
        phone.refuses = [:]
        let trying = page.hear(Event(id: "how-retry", name: "press"), now: now)
        _ = page.hear(Event(id: "how-done", name: "press"), now: now)
        #expect(page.takeGo() == nil, "it closed on the save")
        serve(trying, &page, &phone)
        #expect(page.takeGo() == .back() && part("how-unsaved", page) == nil && phone.log()?.entries[0].notices == [.bloating])
    }

    @Test func aRealOneThatIsGoneClosesThePage() {
        for who in ["sam", nil] {
            var phone = FakePhone(who, GutLog(entries: [real()])), page = open(real())
            serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
            #expect(page.takeGo() == .back())
        }
    }

    @Test func aLogItCantReadSaysSo() {
        let mine = real()
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = open(mine)
        phone.refuses = ["gut-log.json": "locked"]
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        #expect(part("how-unread", page) != nil && part("how-shapes", page) == nil)
        _ = page.hear(Event(id: "how-done", name: "press"), now: now)
        #expect(page.takeGo() == .back())
    }

    @Test(arguments: [nil, ["old"], ["old", "mine"]] as [[String]?]) func palsWhoSeeItAreOwedTheChange(before: [String]?) {
        let mine = real()
        var log = GutLog(entries: [mine])
        log.show(mine.id, to: ["felix"], now: now)
        var phone = FakePhone("sam", log), page = open(mine)
        phone.settings["poopalz.toShow.sam"] = before.map { .list($0.map(Value.text)) }
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        #expect(phone.settings["poopalz.toShow.sam"]?.list?.count == before?.count, "looking owes nobody anything")
        let saving = page.hear(Event(id: "how-notice-bloating", name: "press"), now: now)
        _ = page.hear(Event(id: "how-done", name: "press"), now: now)
        serve(saving, &page, &phone)
        #expect(phone.settings["poopalz.toShow.sam"]?.list?.compactMap(\.text) == (before?.contains("old") == true ? ["old", "mine"] : ["mine"]))
        #expect(page.takeGo() == .back())
    }

    @Test func aChangePalsAreOwedIsntForgottenWhenThePhoneCantKeepIt() {
        let mine = real()
        var log = GutLog(entries: [mine])
        log.show(mine.id, to: ["felix"], now: now)
        var phone = FakePhone("sam", log), page = open(mine)
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        phone.refuses = ["poopalz.toShow.sam": "locked"]
        serve(page.hear(Event(id: "how-notice-bloating", name: "press"), now: now), &page, &phone)
        #expect(part("how-unsaved", page) != nil)
        phone.refuses = [:]
        serve(page.hear(Event(id: "how-retry", name: "press"), now: now), &page, &phone)
        #expect(part("how-unsaved", page) == nil && phone.settings["poopalz.toShow.sam"] == .list(["mine"]))
    }

    @Test func aNewTimeIsSavedAndOwedToPals() {
        let mine = real()
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = open(mine)
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        #expect(words("how-when-words", page) == "Today, 7:54 AM" && part("how-hour-back", page) == nil)
        for id in ["how-move", "how-hour-back"] { serve(page.hear(Event(id: id, name: "press"), now: now), &page, &phone) }
        let saved = phone.log()?.entries.first
        #expect(saved?.at == mine.at.addingTimeInterval(-3600) && saved?.movedAt != nil)
        #expect(phone.settings["poopalz.toMove.sam"] == .list([.text(mine.id.uuidString)]) && phone.settings["poopalz.toShow.sam"] == nil)
        #expect(words("how-when-words", page) == "Today, 6:54 AM" && page.takeSay() == "Today, 6:54 AM")
        // Never in the future, and not asked right after a poo.
        for _ in 0..<2 { serve(page.hear(Event(id: "how-hour-on", name: "press"), now: now), &page, &phone) }
        #expect(phone.log()?.entries.first?.at == now && part("how-hour-on", page)?.props["disabled"] == .flag(true))
        #expect(part("how-when", made()) == nil)
    }

    /// Otherwise its pals would keep a poo that your log no longer has.
    @Test(arguments: ["outbox-sam.json", "poopalz.toDelete.sam"]) func nothingIsDeletedWhileThePhoneCantNoteThatPalsLoseItToo(name: String) {
        let mine = real()
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = open(mine)
        phone.files["pictures/\(mine.id.uuidString).jpg"] = Data([1])
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        phone.refuses = [name: "locked"]
        press("how-delete", &page)
        let before = phone.files
        serve(page.hear(Event(id: "how-delete-yes", name: "press"), now: now), &page, &phone)
        #expect(page.takeGo() == nil && page.takeNews() == nil && phone.files == before)
        #expect(part("how-not-deleted", page) != nil && page.takeSay()?.hasPrefix("Not deleted.") == true)
        phone.refuses = [:]
        let trying = page.hear(Event(id: "how-delete-yes", name: "press"), now: now)
        #expect(part("how-not-deleted", page) == nil)
        for id in ["how-delete-yes", "how-delete-no", "how-done"] { #expect(page.hear(Event(id: id, name: "press"), now: now) == nil && page.takeGo() == nil, "it's on its way") }
        serve(trying, &page, &phone)
        #expect(page.takeGo() == .back(said: .fields(["deleted": .flag(true)])) && phone.log()?.entries == [] && phone.files.count == 1)
    }

    @Test func aDeleteAFullPhoneCantSaveSaysSoAndTriesAgain() {
        let mine = real()
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = open(mine)
        serve(page.hear(Event(id: "", name: "shown"), now: now), &page, &phone)
        phone.refuses = ["write gut-log.json": "full"]
        press("how-delete", &page)
        serve(page.hear(Event(id: "how-delete-yes", name: "press"), now: now), &page, &phone)
        #expect(page.takeGo() == nil && part("how-unsaved", page) != nil && page.takeSay()?.hasPrefix("Not saved.") == true && phone.log()?.entries == [mine])
        var leaving = page
        _ = leaving.hear(Event(id: "how-done", name: "press"), now: now)
        #expect(leaving.takeGo() == .back(), "nobody is kept on the page")
        phone.refuses = [:]
        serve(page.hear(Event(id: "how-retry", name: "press"), now: now), &page, &phone)
        #expect(page.takeGo() == .back(said: .fields(["deleted": .flag(true)])) && phone.log()?.entries == [])
    }

    private func real() -> GutLogEntry { GutLogEntry(type: .goodOl, at: now.addingTimeInterval(-360), dropID: "mine") }
    private func open(_ entry: GutLogEntry) -> HowItWent { HowItWent(given: .fields(["entry": .text(entry.id.uuidString), "asking": .flag(false)]), now: now) }
    private func serve(_ job: Job?, _ page: inout HowItWent, _ phone: inout FakePhone) {
        var next = job
        while let job = next { next = page.answer(job.id, phone.answer(job) ?? .failed("unsupported"), now: now) }
    }

    private func made(asking: Bool = true, earned: [Badge] = [], shown: Set<String> = [], missed: Set<String> = [], dropID: String? = "d", _ change: (inout GutLogEntry) -> Void = { _ in }) -> HowItWent {
        var entry = GutLogEntry(type: .goodOl, at: now.addingTimeInterval(-360), dropID: dropID)
        change(&entry)
        var log = GutLog(entries: [entry])
        log.show(entry.id, to: shown, now: now)
        for badge in earned { _ = log.earn(badge, on: entry.id) }
        return HowItWent(log.entries[0], in: log, asking: asking, pals: PalWhoSees.madeUp, missed: missed)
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
