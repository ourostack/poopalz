import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct MeTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theLogSaysWhatTheAppSaysAboutIt() {
        let words = words(Me(given: .nothing, now: now))
        #expect(find("me-pal", in: Me(given: .nothing, now: now).page(now: now))?.props["pose"] == "proud")
        let bars = find("me-mixes", in: Me(given: .nothing, now: now).page(now: now))?.props
        #expect(bars?["titles"] == ["This week", "Your usual"] && bars?["mixes"] == ["0,1,4", "0,11,0"])
        #expect(bars?["words"] == ["This week: 0 hard, 1 middle, 4 loose", "Your usual: 0 hard, 11 middle, 0 loose"])
        for said in ["💩 16", "🔥 5", "See all 16 drops", "5 drops this week, about your usual.", "Mostly on the loose side this week, where you're usually in the comfy middle.",
                     "You noted blood recently.", "Source: NIDDK: symptoms and causes of GI bleeding",
                     "Things have been on the loose side for more than a few days, which isn't your usual.", "Source: American Cancer Society: signs of colorectal cancer",
                     "🎩 Hat Trick", "🔮 Called It"] {
            #expect(words.contains(said), "no “\(said)”")
        }
    }

    @Test func withNothingDroppedItOnlySaysHowToStart() {
        var page = Me(given: .nothing, now: now), phone = FakePhone()
        serve(&phone, page.hear(Event(id: "me", name: "shown", value: .fields(["show": "empty"])), now: now), &page)
        let words = words(page)
        #expect(words.contains("💩 0") && words.contains("🔥 0") && words.contains { $0.hasPrefix("Drop your first one") })
        #expect(find("me-pal", in: page.page(now: now))?.props["pose"] == "stand")
        for gone in ["Your 2026", "Worth getting checked", "Badges"] { #expect(!words.contains(gone)) }
        #expect(!words.contains { $0.hasPrefix("See ") })
        #expect(find("me-export", in: page.page(now: now))?.props["disabled"] == .flag(true))
        _ = press(&page, "me-export")
        #expect(page.takeGo() == nil)
    }

    @Test func exportGetsThisLogAndName() throws {
        var page = Me(given: .nothing, now: now)
        _ = press(&page, "me-export")
        guard case .open("export", let given)? = page.takeGo() else { Issue.record("it stayed"); return }
        #expect(given["name"] == "Sam")
        #expect(words(Export(given: given, now: now).page(now: now)).contains { $0.hasPrefix("16 drops, ") })
    }

    @Test func yourLogGetsThisLog() throws {
        var page = Me(given: .nothing, now: now)
        _ = press(&page, "me-log")
        guard case .open("log", let given)? = page.takeGo() else { Issue.record("it stayed"); return }
        #expect(LogBook(given: given, now: now).log?.count == 16)
    }

    @Test(arguments: [("neverAsked", true), ("off", true), ("noBanners", false), ("inSummary", false), ("shows", false)])
    func itOffersPingsOnlyWhileTheyreOff(dropDown: String, offers: Bool) {
        var page = Me(given: .nothing, now: now), phone = FakePhone()
        // Settings may have turned them on.
        let look = serve(&phone, page.hear(Event(id: "settings", name: "returned"), now: now), &page)
        #expect(!words(page).contains("Turn on pings"))
        _ = page.answer(look?.id ?? "", .value(.fields(["dropDown": .text(dropDown)]), bytes: []), now: now)
        #expect(words(page).contains("Turn on pings") == offers)
    }

    @Test(arguments: [("x", "At least 3 characters."), ("two words", "Letters, numbers, - and _ only."), ("-sam", "Start and end with a letter or number."),
                      ("samsamsamsamsamsamsam", "20 characters at most.")])
    func aBadHandleSaysWhyAfterAPauseAndCantBeSaved(handle: String, why: String) {
        var page = EditProfile(given: .nothing, now: now)
        type(&page, "editprofile-handle", handle)
        #expect(find("editprofile-handle", in: page.page(now: now))?.props["error"] == nil)
        let later = page.nextChange(after: now)
        #expect(later == now.addingTimeInterval(0.7))
        #expect(find("editprofile-handle", in: page.page(now: later ?? now))?.props["error"] == .text(why))
        #expect(page.nextChange(after: later ?? now) == nil)
        _ = press(&page, "editprofile-save")
        #expect(page.takeGo() == nil)
    }

    @Test func aNameHasToFit() {
        var page = EditProfile(given: .nothing, now: now)
        type(&page, "editprofile-name", String(repeating: "a", count: 25))
        #expect(find("editprofile-name", in: page.page(now: now))?.props["error"] == "Keep it to 24 characters.")
        type(&page, "editprofile-name", " \u{200B}", edit: 2)
        #expect(find("editprofile-save", in: page.page(now: now))?.props["disabled"] == .flag(true))
        type(&page, "editprofile-name", " \(String(repeating: "a", count: 24)) ", edit: 3)
        #expect(find("editprofile-save", in: page.page(now: now))?.props["disabled"] == .flag(false))
    }

    @Test func returnGoesFromTheNameToTheHandleAndThenSaves() {
        var page = EditProfile(given: .nothing, now: now)
        _ = page.hear(Event(id: "editprofile-name", name: "submit"), now: now)
        #expect(page.takeGo() == nil)
        #expect(page.takeFocus() == "editprofile-handle")
        _ = page.hear(Event(id: "editprofile-handle", name: "submit"), now: now)
        #expect(page.takeGo() != nil)
    }

    /// Through the brain, because what Edit profile goes back saying reaches Me through the tabs.
    @Test func whatIsSavedIsOnMe() throws {
        struct Reply: Decodable { struct Job: Decodable { var id: String }; var jobs: [Job]? }
        var brain = Brain()
        func reply(_ message: String) throws -> String {
            var said = try brain.reply(to: Data(#"{"now":1800000000000,\#(message)}"#.utf8))
            while let job = try JSONDecoder().decode(Reply.self, from: said).jobs?.first {
                said = try brain.reply(to: Data(#"{"now":1800000000000,"type":"answer","id":"\#(job.id)","result":{"ok":false,"error":"missing"}}"#.utf8))
            }
            return String(decoding: said, as: UTF8.self)
        }
        func press(_ id: String) throws -> String { try reply(#""type":"event","id":"\#(id)","event":"press""#) }
        func type(_ id: String, _ text: String) throws { _ = try reply(#""type":"event","id":"\#(id)","event":"change","value":{"text":"\#(text)","edit":1}"#) }
        _ = try reply(#""type":"start","link":"poopalz-pages://open/me""#)
        #expect(try press("me-edit").contains("Your profile"))
        try type("editprofile-name", "Nobody")
        let same = try press("back")
        #expect(same.contains("@turd_ferguson") && !same.contains("Nobody"))
        _ = try press("me-edit")
        try type("editprofile-name", " Robin ")
        try type("editprofile-handle", " @Robin_P ")
        let saved = try press("editprofile-save")
        #expect(saved.contains(#""Robin""#) && saved.contains(#""@robin_p""#))
    }

    // MARK: Somebody who's signed in

    @Test func signedInItsYourOwnLogAndNameByYourOwnClock() throws {
        // Ten hours ahead of UTC these are three days running, as the last was after midnight. By UTC they're two.
        var phone = FakePhone("sam", try log(["2027-01-13T10:00:00Z", "2027-01-14T10:00:00Z", "2027-01-14T15:00:00Z"])), page = Me(given: .nothing, now: now)
        let shown = page.hear(Event(id: "me", name: "shown"), now: now)
        #expect(!words(page).contains { $0.hasPrefix("💩") || $0 == "Sam" }, "the phone hasn't said whose")
        serve(&phone, shown, &page, ahead: 600)
        let said = words(page)
        for right in ["Made-up", "@sam", "💩 3", "🔥 3", "See all 3 drops"] { #expect(said.contains(right), "no “\(right)”") }
        #expect(!said.contains("Your 2026"), "no review is due")
        // Ten hours ahead, midnight is at 14:00 by UTC.
        #expect(page.nextChange(after: now) == ISO8601DateFormatter().date(from: "2027-01-15T14:00:00Z"))
    }

    @Test func aReviewThatsDueIsOnMe() throws {
        let february = Date(timeIntervalSince1970: 1_801_500_000)
        var phone = FakePhone("sam", try log((1...5).map { "2027-01-0\($0)T08:00:00Z" })), page = Me(given: .nothing, now: february)
        serve(&phone, page.hear(Event(id: "me", name: "shown"), now: february), &page, at: february)
        #expect(words(page.page(now: february)).contains("See your January"))
    }

    @Test func whatChangedOnAnotherPageIsThereWhenYouComeBack() throws {
        var phone = FakePhone("sam", try log(["2027-01-15T07:00:00Z"])), page = Me(given: .nothing, now: now)
        serve(&phone, page.hear(Event(id: "me", name: "shown"), now: now), &page)
        #expect(words(page).contains("See your 1 drop"))
        phone.files["gut-log.json"] = FakePhone.saved(try log(["2027-01-14T07:00:00Z", "2027-01-15T07:00:00Z"]))
        serve(&phone, page.hear(Event(id: "log", name: "returned"), now: now), &page)
        #expect(words(page).contains("💩 2") && words(page).contains("🔥 2"))
        phone.settings["poopalz.account"] = nil
        serve(&phone, page.hear(Event(id: "settings", name: "returned"), now: now), &page)
        #expect(words(page).contains("💩 16") && words(page).contains("Sam"), "they signed out")
    }

    @Test(arguments: ["log", "export"]) func thePagesItOpensReadYourLogThemselves(name: String) throws {
        var phone = FakePhone("sam", try log(["2027-01-15T07:00:00Z"])), page = Me(given: .nothing, now: now)
        serve(&phone, page.hear(Event(id: "me", name: "shown"), now: now), &page)
        _ = press(&page, "me-\(name)")
        #expect(page.takeGo() == .open(name))
    }

    /// Nor the last person's.
    @Test func aLogThatCantBeReadIsNeverAMadeUpOne() throws {
        var phone = FakePhone("sam", try log(["2027-01-15T07:00:00Z"])), page = Me(given: .nothing, now: now)
        serve(&phone, page.hear(Event(id: "me", name: "shown"), now: now), &page)
        phone.signIn("robin")
        phone.refuses = ["gut-log-robin.json": "locked"]
        serve(&phone, page.hear(Event(id: "me", name: "shown"), now: now), &page)
        #expect(find("me-unread", in: page.page(now: now)) != nil && words(page).contains("@robin"))
        for gone in ["me-stats", "me-log", "me-export", "me-review"] { #expect(find(gone, in: page.page(now: now)) == nil, "\(gone)") }
        phone.refuses = [:]
        serve(&phone, press(&page, "me-retry"), &page)
        #expect(find("me-unread", in: page.page(now: now)) == nil && words(page).contains("💩 0"))
    }

    /// Answers for the phone and its clock, and gives back the first job that's for neither.
    @discardableResult
    private func serve(_ phone: inout FakePhone, _ job: Job?, _ page: inout Me, ahead: Double = 0, at date: Date? = nil) -> Job? {
        var next = job
        while let job = next {
            if let said = phone.answer(job) {
                next = page.answer(job.id, said, now: date ?? now)
            } else if case .ask("App.Export", let input, _) = job.work, let times = input["at"]?.list {
                next = page.answer(job.id, .value(.fields(["minutes": .list(times.map { _ in .number(ahead) })]), bytes: []), now: date ?? now)
            } else { return job }
        }
        return nil
    }

    private func log(_ times: [String]) throws -> GutLog {
        GutLog(entries: try times.map { GutLogEntry(type: .goodOl, at: try #require(ISO8601DateFormatter().date(from: $0))) })
    }

    private func press(_ page: inout some Page, _ id: String) -> Job? { page.hear(Event(id: id, name: "press"), now: now) }
    private func type(_ page: inout some Page, _ id: String, _ text: String, edit: Int = 1) {
        _ = page.hear(Event(id: id, name: "change", value: .fields(["text": .text(text), "edit": .number(Double(edit))])), now: now)
    }

    private func words(_ page: Me) -> [String] { words(page.page(now: now)) }
    private func words(_ node: Node) -> [String] {
        ["text", "label"].compactMap { if case .text(let words)? = node.props[$0] { words } else { nil } } + node.children.flatMap(words)
    }
    private func find(_ id: String, in node: Node) -> Node? {
        node.id == id ? node : node.children.lazy.compactMap { find(id, in: $0) }.first
    }
}
