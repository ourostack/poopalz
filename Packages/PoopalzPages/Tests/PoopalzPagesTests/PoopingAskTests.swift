import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct PoopingAskTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aPhoneWithAReadyMadeOneGetsAllOfIt() {
        var page = opened()
        #expect(texts(page) == ["pooping?"])
        answer(&page, .shows)
        #expect(buttons(page) == ["Back", "Try it now", "Add it in Shortcuts", "Run it once", "Open Shortcuts"])
        #expect(titles(page) == ["pooping?", "A nudge while you scroll", "1. Add the shortcut", "2. Let it run", "How to check"])
    }

    @Test func beforeThatItsMadeByHand() {
        var page = opened()
        answer(&page, .shows, readyMade: false)
        #expect(titles(page).last == "Set it up in Shortcuts")
        #expect(buttons(page) == ["Back", "Try it now", "Open Shortcuts"])
    }

    @Test(arguments: [(PingsDropDown.neverAsked, "First, turn on pings", "Turn on pings"), (.off, "First, turn on pings", "Turn on pings"),
                      (.noBanners, "First, turn on Banners", "Open Settings"), (.inSummary, "First, let it come straight away", "Open Settings")])
    func whatStopsItComesFirst(dropDown: PingsDropDown, title: String, button: String) {
        var page = opened()
        answer(&page, dropDown)
        #expect(titles(page) == ["pooping?", "A nudge while you scroll", title])
        #expect(buttons(page) == ["Back", button])
        #expect(does(press(&page, "pooping-pings")) == "pings")
    }

    @Test func itSaysHowTheRunWent() {
        var page = opened()
        answer(&page, .shows)
        #expect(does(press(&page, "pooping-run")) == "run")
        #expect(does(shown(&page, ran: "no")) == "look")
        #expect(texts(page).contains("That didn’t run."))
        _ = press(&page, "pooping-run")
        #expect(!texts(page).contains("That didn’t run."))
        for (showed, words) in [(false, "The shortcut ran, but “pooping?” didn’t show."), (true, "It runs!")] {
            let job = shown(&page, ran: "yes")
            #expect(does(job) == "ran")
            answer(&page, .shows, job: job, showed: showed)
            #expect(texts(page).contains(words))
        }
    }

    @Test func anOlderAnswerDoesntUndoANewerOne() {
        var page = PoopingAsk(given: .nothing, now: now)
        let first = shown(&page), second = press(&page, "pooping-pings")
        answer(&page, .shows, job: second)
        answer(&page, .neverAsked, job: first)
        #expect(buttons(page).contains("Try it now"))
    }

    @Test func itLooksAgainOnceTheyveAnsweredThePhonesQuestion() {
        var page = opened()
        answer(&page, .neverAsked)
        let pings = press(&page, "pooping-pings"), back = shown(&page)
        answer(&page, .neverAsked, job: back)
        let look = answer(&page, .shows, job: pings)
        #expect(does(look) == "look")
        answer(&page, .shows, job: look)
        #expect(buttons(page).contains("Try it now"))
    }

    @Test func itSaysSoWhenShortcutsDoesntOpen() {
        var page = opened()
        answer(&page, .shows)
        let job = press(&page, "pooping-open")
        _ = page.answer(job?.id ?? "", .failed("refused"), now: now)
        #expect(texts(page).contains("That didn’t open. Try again."))
        _ = press(&page, "pooping-open")
        #expect(!texts(page).contains("That didn’t open. Try again."))
    }

    @Test func aPlatformWithoutShortcutsSaysWhy() {
        var page = PoopingAsk(given: .nothing, now: now), first = PoopingAsk(given: .fields(["firstRun": .flag(true)]), now: now)
        let job = shown(&page), other = shown(&first)
        _ = page.answer(job?.id ?? "", .failed("unsupported"), now: now)
        #expect(titles(page) == ["pooping?", "Only on iPhone"])
        #expect(buttons(page) == ["Back"] && page.takeGo() == nil)
        _ = first.answer(other?.id ?? "", .failed("unsupported"), now: now)
        #expect(first.takeGo() == .to("drop"))
    }

    @Test func firstRunGoesFromPingsToItRunning() {
        var page = opened(firstRun: true)
        #expect(buttons(page) == ["Not now"])
        answer(&page, .neverAsked)
        #expect(buttons(page) == ["Turn on pings", "Not now"])
        answer(&page, .shows, job: press(&page, "pooping-pings"))
        #expect(titles(page) == ["One last thing: “pooping?”", "Set it up"])
        let save = press(&page, "pooping-add")
        #expect(saves(save) == "beenToShortcuts")
        #expect(does(page.answer(save?.id ?? "", .failed("refused"), now: now)) == "add")
        #expect(titles(page)[0] == "One last thing: “pooping?”")
        answer(&page, .shows, job: shown(&page))
        #expect(titles(page) == ["Now let it run", "See it work", "Didn’t get that far?"])
        answer(&page, .shows, job: shown(&page, ran: "yes"), showed: true)
        #expect(titles(page) == ["It runs! Is Automation on?", "How to check"])
        #expect(buttons(page) == ["Open Shortcuts", "It’s on, let’s go"])
        #expect(page.takeGo() == nil)
        _ = press(&page, "pooping-done")
        #expect(page.takeGo() == .to("drop"))
    }

    @Test(arguments: [(PingsDropDown.off, true), (.noBanners, true), (.inSummary, true), (.shows, false), (.neverAsked, false)])
    func firstRunOffersItOnlyWhereItCanWork(dropDown: PingsDropDown, readyMade: Bool) {
        var page = opened(firstRun: true)
        answer(&page, dropDown, readyMade: readyMade)
        #expect(page.takeGo() == .to("drop"))
    }

    /// Before the phone has said how pings are, which can take a while.
    @Test(arguments: [("new", "One last thing: “pooping?”"), ("pings", "First, turn on pings"), ("add", "Set it up"), ("beenToShortcuts", "Now let it run"),
                      ("worked", "It runs! Is Automation on?")])
    func firstRunTakesUpWhereItWas(offer: String, title: String) {
        var page = PoopingAsk(given: .fields(["firstRun": .flag(true), "offer": .text(offer)]), now: now)
        let look = shown(&page)
        #expect(titles(page).contains(title))
        _ = page.answer(look?.id ?? "", .failed("timed-out"), now: now)
        #expect(titles(page).contains(title) && page.takeGo() == nil)
    }

    @Test(arguments: [("pings", "point"), ("add", "point"), ("beenToShortcuts", "cheer"), ("worked", "cheer")])
    func firstRunsPalCheersOnceTheyveBeenToShortcuts(offer: String, pose: String) {
        let page = PoopingAsk(given: .fields(["firstRun": .flag(true), "offer": .text(offer)]), now: now)
        #expect(words(page, "pose") { $0 == "App.Pal" } == [pose])
        #expect(words(opened(), "pose") { $0 == "App.Pal" }.isEmpty)
    }

    @Test func firstRunKeepsHowFarItIs() {
        var page = opened(firstRun: true), settings = opened()
        #expect(saves(answer(&page, .neverAsked)) == "pings")
        #expect(saves(answer(&page, .neverAsked, job: shown(&page))) == nil)
        #expect(saves(answer(&page, .shows, job: shown(&page))) == "add")
        #expect(saves(answer(&page, .shows, job: shown(&page, ran: "yes"), showed: true)) == "worked")
        #expect(saves(answer(&settings, .shows)) == nil)
        #expect(does(press(&settings, "pooping-add")) == "add")
    }

    @Test func shortcutsThatDidntOpenLeavesItToAdd() {
        var page = opened(firstRun: true)
        answer(&page, .shows)
        let add = page.answer(press(&page, "pooping-add")?.id ?? "", .value(.nothing, bytes: []), now: now)
        #expect(saves(page.answer(add?.id ?? "", .failed("refused"), now: now)) == "add")
        #expect(texts(page).contains("That didn’t open. Try again."))
    }

    /// iOS closed the app while they were in Shortcuts, and the link back opens it on this page alone.
    @Test(arguments: [(true, "It runs! Is Automation on?"), (false, "pooping?")]) func aRunThatOpensTheAppGoesOnWithFirstRun(wasOpen: Bool, title: String) {
        var page = PoopingAsk(given: .nothing, now: now)
        let read = shown(&page, ran: "yes")
        #expect(does(read) == nil)
        let run = page.answer(read?.id ?? "", wasOpen ? .value(.text("beenToShortcuts"), bytes: []) : .failed("missing"), now: now)
        #expect(does(run) == "ran")
        answer(&page, .shows, job: run, showed: true)
        #expect(titles(page)[0] == title)
    }

    @Test func aLinkOpensFirstRunsVersion() {
        var page = PoopingAsk(given: .nothing, now: now)
        let job = page.hear(Event(id: "pooping", name: "shown", value: .fields(["firstRun": .text("yes")])), now: now)
        answer(&page, .shows, job: job)
        #expect(titles(page) == ["One last thing: “pooping?”", "Set it up"])
        answer(&page, .shows, job: shown(&page, ran: "yes"), showed: true)
        #expect(titles(page)[0] == "It runs! Is Automation on?")
    }

    private func opened(firstRun: Bool = false) -> PoopingAsk {
        var page = PoopingAsk(given: firstRun ? .fields(["firstRun": .flag(true)]) : .nothing, now: now)
        _ = shown(&page)
        return page
    }

    private func shown(_ page: inout PoopingAsk, ran: String? = nil) -> Job? {
        page.hear(Event(id: "pooping", name: "shown", value: ran.map { .fields(["ran": .text($0)]) } ?? .nothing), now: now)
    }

    private func press(_ page: inout PoopingAsk, _ id: String) -> Job? { page.hear(Event(id: id, name: "press"), now: now) }

    @discardableResult private func answer(_ page: inout PoopingAsk, _ dropDown: PingsDropDown, readyMade: Bool = true, job: Job? = nil, showed: Bool? = nil) -> Job? {
        var said: [String: Value] = ["dropDown": .text(dropDown.rawValue), "readyMade": .flag(readyMade)]
        if let showed { said["showed"] = .flag(showed) }
        return page.answer(job?.id ?? "1 look", .value(.fields(said), bytes: []), now: now)
    }

    private func does(_ job: Job?) -> String? { if case .ask("App.Pooping", let input, _)? = job?.work { input["do"]?.text } else { nil } }

    private func saves(_ job: Job?) -> String? { if case .ask("setting-write", let input, _)? = job?.work { input["value"]?.text } else { nil } }

    private func all(_ page: PoopingAsk) -> [Node] {
        func flat(_ node: Node) -> [Node] { [node] + node.children.flatMap(flat) }
        return flat(page.page(now: now))
    }
    private func words(_ page: PoopingAsk, _ prop: String, _ isOne: (String) -> Bool) -> [String] {
        all(page).filter { isOne($0.component) }.compactMap { if case .text(let words)? = $0.props[prop] { words } else { nil } }
    }
    private func texts(_ page: PoopingAsk) -> [String] { words(page, "title") { _ in true } + words(page, "text") { $0 != "Alert" } }
    private func titles(_ page: PoopingAsk) -> [String] { words(page, "text") { $0 == "Heading" } }
    private func buttons(_ page: PoopingAsk) -> [String] { words(page, "label") { $0 == "Screen.Button" } }
}
