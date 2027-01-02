import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct LogBookTests {
    /// Friday 15 January 2027, 08:00 UTC: midnight in California.
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: The log

    @Test func eachDayIsTheDevicesOwnNewestFirst() throws {
        var page = try book([entry(-60), entry(-61 * 60), entry(3600), entry(-26 * 3600)])
        #expect(!texts(page).contains("Today"), "a day could be the wrong one before the device has said")
        show(&page, ahead: california)
        #expect(texts(page).filter { ["Today", "Yesterday"].contains($0) || $0.contains(", Jan") || $0.hasSuffix("M") } == ["Today", "1:00 AM", "Yesterday", "11:59 PM", "10:59 PM", "Wednesday, Jan 13", "10:00 PM"])
        // Nothing but the clock has changed.
        #expect(page.nextChange(after: now) == now.addingTimeInterval(86_400))
        #expect(texts(page, at: now.addingTimeInterval(86_400)).contains("Thursday, Jan 14"))
    }

    @Test func aLogLeftOpenHasItRightTheNightTheClocksChange() throws {
        // Saturday 6 November 2027, 8 PM. The clocks go back at 2 AM on Sunday.
        let opened = Date(timeIntervalSince1970: 1_825_556_400)
        var page = LogBook(given: try given(GutLog(entries: [GutLogEntry(type: .goodOl, at: opened)])), now: opened)
        show(&page, at: opened, ahead: california)
        let midnight = opened.addingTimeInterval(4 * 3600)
        #expect(page.nextChange(after: opened) == midnight)
        #expect(page.nextChange(after: midnight) == midnight.addingTimeInterval(25 * 3600))
        #expect(texts(page, at: midnight.addingTimeInterval(24.5 * 3600)).contains("Yesterday"))
    }

    @Test func aLogLeftOpenForDaysHasItRightToo() throws {
        // Friday 5 November 2027, noon. The clocks go back on Sunday, which has an hour more.
        let opened = Date(timeIntervalSince1970: 1_825_441_200), sunday = opened.addingTimeInterval(36 * 3600)
        var page = LogBook(given: try given(GutLog(entries: [GutLogEntry(type: .goodOl, at: opened)])), now: opened)
        show(&page, at: opened, ahead: california)
        #expect(page.nextChange(after: sunday) == sunday.addingTimeInterval(25 * 3600))
    }

    @Test(arguments: [1e300, -1e306]) func aDateBeyondAnyCalendarIsNoCrash(at: Double) throws {
        let log = Value.fields(["entries": .list([.fields(["id": .text(UUID().uuidString), "type": "goodOl", "at": .number(at), "notices": .list([])])])])
        var page = LogBook(given: .fields(["log": log]), now: now)
        try #require(page.log?.entries.count == 1)
        // A browser's calendar ends at 8.64e15 milliseconds.
        show(&page) { #expect(abs($0.timeIntervalSince1970) < 8.64e12); return 0 }
        #expect(texts(page).contains("Good ol'"))
    }

    @Test(arguments: [("15 Jan 2027, 08:00", "08:00"), ("15 Jan 2027 at 8:00 am", "8:00 AM"), ("15 ene 2027, 8:00 a. m.", "8:00 AM")])
    func timesReadLikeTheDevices(words: String, time: String) throws {
        var page = try book([entry(0)])
        show(&page, words: words) { _ in 0 }
        #expect(texts(page).contains(time))
    }

    @Test func aDeviceThatCantSayStillShowsTheLog() throws {
        var page = try book([entry(0)])
        var next = page.hear(Event(id: "", name: "shown"), now: now)
        while let job = next { next = page.answer(job.id, .failed("unsupported"), now: now) }
        #expect(texts(page).contains("8:00 AM"))
    }

    @Test func aRowSaysAllYouSaid() throws {
        var one = GutLogEntry(type: .spicy, at: now, bristol: .six, notices: [.rushed, .cramps], dropID: "d", ate: [.coffee])
        one.ateNote = "toast"
        var log = GutLog(entries: [one])
        log.show(one.id, to: ["maya"], now: now)
        var page = LogBook(given: try given(log), now: now)
        show(&page) { _ in 0 }
        #expect(texts(page).contains("8:00 AM · Sent to pals · 🥣 Shown to your inner bowl"))
        #expect(texts(page).contains { $0.hasPrefix("Bristol 6: ") && $0.hasSuffix(" · \(Food.coffee.emoji) · toast") && $0.contains(GutNotice.cramps.label) })
    }

    @Test func anEmptyLogSaysWhatStartsIt() throws {
        let page = try book([])
        #expect(texts(page).contains("Nothing logged yet") && texts(page).contains("Your log is private. Poopalz can't read it."))
    }

    @Test func aLogItCantReadIsNeverAMadeUpOne() {
        var page = LogBook(given: .fields(["log": "what?"]), now: now)
        var phone = FakePhone()
        #expect(asPhone(&phone, page.hear(Event(id: "", name: "shown"), now: now), &page) == nil)
        #expect(texts(page).contains("Your log can’t be read right now."))
        #expect(!ids(page.page(now: now)).contains("log-add"))
    }

    @Test func oneDeletedWhileOpenGoes() throws {
        let gone = entry(-60), stays = entry(-3600)
        var page = try book([gone, stays])
        // Nothing is open, so nothing goes.
        _ = page.hear(Event(id: "how", name: "returned", value: .fields(["deleted": .flag(true)])), now: now)
        #expect(page.log?.entries.count == 2)
        _ = page.hear(Event(id: "log-\(gone.id.uuidString)", name: "press"), now: now)
        guard case .open("how", let given)? = page.takeGo() else { Issue.record("it opened nothing"); return }
        #expect(given["asking"] == .flag(false) && given["entry"]?["id"]?.text == gone.id.uuidString)
        _ = page.hear(Event(id: "how", name: "returned"), now: now)
        #expect(page.log?.entries.count == 2)
        _ = page.hear(Event(id: "log-\(gone.id.uuidString)", name: "press"), now: now)
        _ = page.hear(Event(id: "how", name: "returned", value: .fields(["deleted": .flag(true)])), now: now)
        #expect(page.log?.entries.map(\.id) == [stays.id])
        // So another phone's copy can't bring it back.
        #expect(page.log?.deleted?.count == 1)
    }

    // MARK: One from earlier

    @Test func oneFromEarlierGoesInItsPlace() throws {
        var book = try book([entry(-60)]), page = EarlierPoo(given: .fields(["pals": .number(2)]), now: now)
        show(&book, ahead: california)
        show(&page, ahead: california)
        #expect(texts(page).contains("Yesterday, 11:00 PM"))
        let job = press(&page, "earlier-day-back")
        answer(&page, job, ahead: california)
        #expect(page.takeSay() == "Wednesday, Jan 13, 11:00 PM")
        #expect(texts(page).contains("Wednesday, Jan 13, 11:00 PM"))

        _ = page.hear(Event(id: "earlier-wheel", name: "send"), now: now)
        #expect(page.takeGo() == nil, "one stray tap would add it")
        _ = page.hear(Event(id: "earlier-wheel", name: "pick", value: .fields(["option": .text(PooType.stanky.rawValue)])), now: now)
        _ = press(&page, "earlier-pals")
        _ = page.hear(Event(id: "earlier-wheel", name: "send"), now: now)
        guard case .back(let said)? = page.takeGo() else { Issue.record("it didn't go back"); return }
        _ = book.hear(Event(id: "earlier", name: "returned", value: said), now: now)
        #expect(book.takeSay() == "Added to Wednesday, Jan 13")
        #expect(book.log?.entries.map(\.type) == [.stanky, .goodOl])
        #expect(book.log?.entries.first?.at == now.addingTimeInterval(-25 * 3600) && book.log?.entries.first?.dropID == nil)
    }

    /// Monday 15 March 2027, 12:30 AM, the day after the clocks went forward, and Sunday 7 November, 11:30 PM, when they went back.
    @Test(arguments: [(1_805_095_800, "Sunday, Mar 14, 12:30 AM"), (1_825_659_000, "Saturday, Nov 6, 11:30 PM")])
    func aDayBeforeIsTheSameTimeThatDay(at: Int, before: String) {
        let later = Date(timeIntervalSince1970: Double(at) + 2 * 86_400)
        var page = EarlierPoo(given: .nothing, now: Date(timeIntervalSince1970: Double(at) + 3600))
        show(&page, at: later, ahead: california)
        let job = page.hear(Event(id: "earlier-day-back", name: "press"), now: later)
        answer(&page, job, at: later, ahead: california)
        #expect(page.takeSay() == before)
    }

    @Test func aDayAfterIsNeverTheSameDay() {
        // Saturday 4 September 2027, 12:30 AM in Santiago. Sunday has no 12:30 AM: the clocks go from midnight to 1 AM.
        let at = Date(timeIntervalSince1970: 1_820_032_200), later = at.addingTimeInterval(3 * 86_400)
        var page = EarlierPoo(given: .nothing, now: at.addingTimeInterval(3600))
        let santiago = { (date: Date) in Double(TimeZone(identifier: "America/Santiago")!.secondsFromGMT(for: date)) / 60 }
        show(&page, at: later, ahead: santiago)
        let job = page.hear(Event(id: "earlier-day-on", name: "press"), now: later)
        answer(&page, job, at: later, ahead: santiago)
        #expect(page.takeSay() == "Sunday, Sep 5, 1:30 AM")
    }

    @Test func tapsFasterThanTheAnswersKeepTheTime() {
        // Monday 15 March 2027, noon, the day after the clocks went forward.
        let at = Date(timeIntervalSince1970: 1_805_137_200), later = at.addingTimeInterval(3600)
        var page = EarlierPoo(given: .nothing, now: later)
        show(&page, at: later, ahead: california)
        _ = page.hear(Event(id: "earlier-day-back", name: "press"), now: later)
        let job = page.hear(Event(id: "earlier-day-back", name: "press"), now: later)
        answer(&page, job, at: later, ahead: california)
        #expect(page.takeSay() == "Saturday, Mar 13, 12:00 PM")
    }

    @Test func itIsNeverLaterThanNow() {
        var page = EarlierPoo(given: .nothing, now: now)
        #expect(page.at == now.addingTimeInterval(-3600))
        _ = press(&page, "earlier-day-on")
        #expect(page.at == now)
        let on = all(page.page(now: now)).filter { ["earlier-day-on", "earlier-hour-on", "earlier-five-on"].contains($0.id) }
        #expect(on.count == 3 && on.allSatisfy { $0.props["disabled"] == .flag(true) })
    }

    @Test func aChangeOfMindAddsNothing() throws {
        var page = try book([])
        _ = page.hear(Event(id: "earlier", name: "returned"), now: now)
        #expect(page.log?.entries.isEmpty == true && page.takeSay() == nil)
    }

    @Test func withNoPalsThereIsNobodyToShow() {
        let page = EarlierPoo(given: .fields(["pals": .number(0)]), now: now)
        #expect(!ids(page.page(now: now)).contains("earlier-pals"))
    }

    // MARK: Somebody who's signed in

    @Test func signedInItsYourOwnLogAndNobodyElses() throws {
        let mine = entry(-60)
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = try book([entry(-120)])
        let asked = page.hear(Event(id: "log", name: "shown"), now: now)
        #expect(page.log == nil && !texts(page).contains("Your log can’t be read right now."), "the phone hasn't said whose")
        serve(asked, &page, &phone)
        #expect(page.log?.entries == [mine] && texts(page).contains("Today"))
        phone.refuses = ["gut-log.json": "locked"]
        var second = try book([entry(-120)])
        serve(second.hear(Event(id: "log", name: "shown"), now: now), &second, &phone)
        #expect(second.log == nil && texts(second).contains("Your log can’t be read right now."))
    }

    @Test func itSaysAPooIsAddedOnlyOnceThePhoneHasIt() throws {
        var phone = FakePhone("sam"), page = try book([])
        serve(page.hear(Event(id: "log", name: "shown"), now: now), &page, &phone)
        _ = press(&page, "log-add")
        #expect(page.takeGo() == .open("earlier", given: .fields(["pals": .number(0)])), "nothing goes to pals yet, so it doesn't offer to")
        let job = page.hear(Event(id: "earlier", name: "returned", value: said), now: now)
        #expect(page.takeSay() == nil && !texts(page).contains("Added to Today"))
        serve(job, &page, &phone)
        #expect(page.takeSay() == "Added to Today" && texts(page).contains("Added to Today"))
        #expect(phone.log()?.entries.map(\.type) == [.stanky] && phone.log()?.entries.first?.dropID == nil)
    }

    @Test func aPhoneTooFullToSaveSaysSoAndTriesAgain() throws {
        var phone = FakePhone("sam", GutLog(entries: [entry(-60)])), page = try book([])
        serve(page.hear(Event(id: "log", name: "shown"), now: now), &page, &phone)
        phone.refuses = ["write gut-log.json": "refused"]
        serve(page.hear(Event(id: "earlier", name: "returned", value: said), now: now), &page, &phone)
        #expect(page.takeSay()?.hasPrefix("Not saved. ") == true && texts(page).contains("Not saved") && !texts(page).contains("Added to Today"))
        phone.refuses = [:]
        serve(press(&page, "log-retry"), &page, &phone)
        #expect(page.takeSay() == "Added to Today" && !texts(page).contains("Not saved") && phone.log()?.entries.count == 2)
    }

    /// The page it opens shows a made-up poo, so deleting that one would take the real one.
    @Test func aRealOneOpensByItsIdAndIsReadAgainAfterwards() throws {
        let mine = entry(-60), id = "log-\(mine.id.uuidString)"
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = try book([mine])
        serve(page.hear(Event(id: "log", name: "shown"), now: now), &page, &phone)
        _ = press(&page, id)
        #expect(page.takeGo() == .open("how", given: .fields(["asking": .flag(false), "entry": .text(mine.id.uuidString)])))
        // What How'd it go? saved meanwhile.
        var changed = GutLog(entries: [mine])
        changed.edit(mine.id, now: now) { $0.bristol = .six }
        phone.files["gut-log.json"] = FakePhone.saved(changed)
        serve(page.hear(Event(id: "how", name: "returned", value: .fields(["deleted": .flag(true)])), now: now), &page, &phone)
        #expect(page.log?.entries.map(\.bristol) == [.six] && phone.log() == changed && page.takeSay() == nil)
    }

    @Test func onlyAPooThePhoneHasCanBeOpened() throws {
        let mine = entry(-60), id = "log-\(mine.id.uuidString)"
        var phone = FakePhone("sam", GutLog(entries: [mine])), page = try book([])
        serve(page.hear(Event(id: "log", name: "shown"), now: now), &page, &phone)
        #expect(opens(page, id) == .flag(true))
        phone.refuses = ["write gut-log.json": "full"]
        serve(page.hear(Event(id: "earlier", name: "returned", value: said), now: now), &page, &phone)
        #expect(opens(page, id) == .flag(false))
        _ = press(&page, id)
        #expect(page.takeGo() == nil)
    }

    @Test func whatYouTapOnAMadeUpOneIsInTheLogAfterwards() throws {
        let mine = entry(-60)
        var page = try book([mine, entry(-120)])
        _ = press(&page, "log-\(mine.id.uuidString)")
        guard case .open("how", let given)? = page.takeGo() else { Issue.record("it opened nothing"); return }
        var how = HowItWent(given: given, now: now)
        _ = how.hear(Event(id: "how-shapes", name: "pick", value: .fields(["option": "6"])), now: now)
        _ = press(&how, "how-day-back")
        _ = press(&how, "how-done")
        guard case .back(let said)? = how.takeGo() else { Issue.record("it stayed"); return }
        _ = page.hear(Event(id: "how", name: "returned", value: said), now: now)
        #expect(page.log?.entries.first { $0.id == mine.id }?.bristol == .six && page.log?.entries.map(\.at) == [-86_460, -120].map(now.addingTimeInterval))
    }

    /// What EarlierPoo says.
    private var said: Value { .fields(["kind": "stanky", "at": .number(now.timeIntervalSince1970 * 1000), "minutes": .number(0), "pals": .flag(false)]) }

    // MARK: Helpers

    /// Answers the jobs for settings and files, and gives back the first that's for something else.
    private func asPhone(_ phone: inout FakePhone, _ job: Job?, _ page: inout some Page, at date: Date? = nil) -> Job? {
        var next = job
        while let job = next, let outcome = phone.answer(job) { next = page.answer(job.id, outcome, now: date ?? now) }
        return next
    }

    private func serve(_ job: Job?, _ page: inout some Page, _ phone: inout FakePhone) {
        if let clock = asPhone(&phone, job, &page) { answer(&page, clock) { _ in 0 } }
    }

    private func entry(_ seconds: Double) -> GutLogEntry { GutLogEntry(type: .goodOl, at: now.addingTimeInterval(seconds)) }
    private func book(_ entries: [GutLogEntry]) throws -> LogBook { LogBook(given: try given(GutLog(entries: entries)), now: now) }
    private func given(_ log: GutLog) throws -> Value { .fields(["log": try JSONDecoder().decode(Value.self, from: JSONEncoder.poopalz.encode(log))]) }
    private func press(_ page: inout some Page, _ id: String) -> Job? { page.hear(Event(id: id, name: "press"), now: now) }

    private func show(_ page: inout some Page, at date: Date? = nil, words: String = "Jan 15, 2027 at 1:00\u{202F}AM", ahead: (Date) -> Double) {
        var phone = FakePhone()
        answer(&page, asPhone(&phone, page.hear(Event(id: "", name: "shown"), now: date ?? now), &page, at: date), at: date, words: words, ahead: ahead)
    }

    private func answer(_ page: inout some Page, _ job: Job?, at date: Date? = nil, words: String = "Jan 15, 2027 at 1:00\u{202F}AM", ahead: (Date) -> Double) {
        guard let job, case .ask("App.Export", let input, _) = job.work, let times = input["at"]?.list?.compactMap(\.number) else { Issue.record("it asked nothing"); return }
        _ = page.answer(job.id, .value(.fields(["minutes": .list(times.map { .number(ahead(Date(timeIntervalSince1970: $0 / 1000))) }), "words": .list(times.map { _ in .text(words) })]), bytes: []), now: date ?? now)
    }

    /// California's clock, by the real rules.
    private func california(_ date: Date) -> Double { Double(TimeZone(identifier: "America/Los_Angeles")!.secondsFromGMT(for: date)) / 60 }

    private func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
    private func opens(_ page: LogBook, _ id: String) -> Prop? { all(page.page(now: now)).first { $0.id == id }?.props["pressable"] }
    private func ids(_ node: Node) -> [String] { all(node).map(\.id) }
    private func texts(_ page: some Page, at date: Date? = nil) -> [String] {
        all(page.page(now: date ?? now)).flatMap { node in ["text", "title", "description"].compactMap { node.props[$0] } }.compactMap { if case .text(let text) = $0 { text } else { nil } }
    }
}
