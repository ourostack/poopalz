import Foundation
import Testing
@testable import PoopalzPages

@Suite struct SettingsTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(arguments: [("neverAsked", true), ("off", true), ("noBanners", false), ("inSummary", false), ("shows", false)])
    func itOffersPingsOnlyWhileTheyreOff(dropDown: String, offers: Bool) {
        var page = Settings(given: .nothing, now: now)
        let look = looks(&page)
        #expect(!labels(page).contains("Turn on pings"))
        _ = page.answer(look?.id ?? "", phone(dropDown), now: now)
        #expect(labels(page).contains("Turn on pings") == offers)
    }

    @Test func anOlderAnswerAboutPingsDoesntUndoANewerOne() {
        var page = Settings(given: .nothing, now: now)
        let pings = press(&page, "settings-pings"), look = looks(&page)
        _ = page.answer(look?.id ?? "", phone("shows"), now: now)
        let again = page.answer(pings?.id ?? "", phone("neverAsked"), now: now)
        #expect(!labels(page).contains("Turn on pings"))
        #expect(again?.work == .ask(kind: "App.Pooping", input: .fields(["do": "look"])))
    }

    @Test func pingsTurnedOnInPoopingArentOfferedWhenYouComeBack() throws {
        struct Reply: Decodable { struct Job: Decodable { var id: String }; var jobs: [Job]? }
        var brain = Brain()
        func reply(_ message: String) throws -> Data { try brain.reply(to: Data(#"{"now":1800000000000,\#(message)}"#.utf8)) }
        func job(_ data: Data) throws -> String {
            let jobs = try JSONDecoder().decode(Reply.self, from: data).jobs
            return try #require(jobs?.first?.id)
        }
        func answer(_ id: String, _ dropDown: String) throws -> String {
            String(decoding: try reply(#""type":"answer","id":"\#(id)","result":{"value":{"dropDown":"\#(dropDown)","readyMade":true}}"#), as: UTF8.self)
        }
        let chose = try job(reply(#""type":"start","link":"poopalz-pages://open/settings""#))
        let look = try job(reply(#""type":"answer","id":"\#(chose)","result":{"error":"missing"}"#))
        #expect(try answer(look, "neverAsked").contains("Turn on pings"))
        _ = try reply(#""type":"event","id":"settings-pooping","event":"press""#)
        let again = try job(reply(#""type":"event","id":"back","event":"press""#))
        #expect(try !answer(again, "shows").contains("Turn on pings"))
    }

    @Test(arguments: [("backup", "stopBackup", "backup"), ("where", "forgetWhere", "places")])
    func turningOffWhatLosesSomethingAsksFirst(id: String, question: String, what: String) {
        var page = Settings(given: .nothing, now: now)
        _ = press(&page, "settings-\(id)")
        #expect(page.takeGo() == .open("settings", given: .fields(["show": .text(question)])))
        returned(&page, .nothing)
        #expect(labels(page).contains("Turn off \(what)"))
        returned(&page, agreed(to: question))
        #expect(labels(page).contains("Turn on \(what)"))
        _ = press(&page, "settings-\(id)")
        #expect(page.takeGo() == nil && labels(page).contains("Turn off \(what)"))
    }

    @Test func beingFoundTurnsAtOnce() {
        var page = Settings(given: .nothing, now: now)
        _ = press(&page, "settings-findable")
        #expect(page.takeGo() == nil && labels(page).contains("Turn on finding me"))
        _ = press(&page, "settings-findable")
        #expect(labels(page).contains("Turn off finding me"))
    }

    @Test(arguments: [(Outcome.failed("missing"), true), (.value(.flag(false), bytes: []), true),
                      (.value(.flag(true), bytes: []), false), (.failed("damaged"), false)])
    func itSaysWhatYouChoseAboutReports(saved: Outcome, isOn: Bool) {
        var page = Settings(given: .nothing, now: now)
        let read = page.hear(Event(id: "settings", name: "shown"), now: now)
        #expect(read?.work == .ask(kind: "setting-read", input: .fields(["key": "poopalz.countingOff"])))
        #expect(labels(page).allSatisfy { !$0.hasSuffix("reports") })
        _ = page.answer(read?.id ?? "", saved, now: now)
        #expect(labels(page).contains(isOn ? "Turn off reports" : "Turn on reports"))
    }

    /// It can't be read just now, or this place keeps no choice.
    @Test(arguments: ["locked", "timed-out", "unsupported"]) func aChoiceNobodyCanReadIsntShown(trouble: String) {
        var page = Settings(given: .nothing, now: now)
        let read = page.hear(Event(id: "settings", name: "shown"), now: now)
        _ = page.answer(read?.id ?? "", .failed(trouble), now: now)
        #expect(labels(page).allSatisfy { !$0.hasSuffix("reports") })
        #expect(page.hear(Event(id: "settings", name: "shown"), now: now)?.work == read?.work)
    }

    @Test func whatWasLeftWhenTheyWentBackTooSoonIsDeletedTheNextTime() {
        var page = Settings(given: .nothing, now: now)
        let read = page.hear(Event(id: "settings", name: "shown"), now: now)
        let job = page.answer(read?.id ?? "", .value(.flag(true), bytes: []), now: now)
        #expect(job?.work == .ask(kind: "setting-delete", input: .fields(["key": "poopalz.comingBack"])))
        // Having it on again meanwhile doesn't keep the rest.
        _ = press(&page, "settings-telemetry")
        #expect(page.answer(job?.id ?? "", .value(.nothing, bytes: []), now: now)?.work == .ask(kind: "setting-delete", input: .fields(["key": "poopalz.unsentCounts"])))
    }

    @Test func turningReportsOffIsSavedAndForgetsWhatWasCounted() {
        var page = Settings(given: .nothing, now: now)
        _ = looks(&page)
        var job = press(&page, "settings-telemetry"), deleted: [Value?] = []
        #expect(job?.work == .ask(kind: "setting-write", input: .fields(["key": "poopalz.countingOff", "value": .flag(true)])))
        #expect(page.takeGo() == nil && labels(page).contains("Turn on reports"))
        job = page.answer(job?.id ?? "", .value(.nothing, bytes: []), now: now)
        while case .ask("setting-delete", let input, _)? = job?.work {
            deleted.append(input["key"])
            job = page.answer(job?.id ?? "", .failed("missing"), now: now)
        }
        #expect(deleted == ["poopalz.comingBack", "poopalz.unsentCounts", "poopalz.countedOn", "poopalz.poopingLast"])

        job = press(&page, "settings-telemetry")
        #expect(job?.work == .ask(kind: "setting-write", input: .fields(["key": "poopalz.countingOff", "value": .flag(false)])))
        #expect(page.answer(job?.id ?? "", .value(.nothing, bytes: []), now: now) == nil && labels(page).contains("Turn off reports"))
    }

    @Test func aSwitchThatCouldntBeSavedSaysHowItReallyIs() {
        var page = Settings(given: .nothing, now: now)
        _ = looks(&page)
        let early = press(&page, "settings-telemetry"), late = press(&page, "settings-telemetry"), last = press(&page, "settings-telemetry")
        #expect(page.answer(early?.id ?? "", .failed("refused"), now: now) == nil)
        #expect(page.answer(late?.id ?? "", .failed("refused"), now: now) == nil && labels(page).contains("Turn on reports"))
        let read = page.answer(last?.id ?? "", .failed("refused"), now: now)
        _ = page.answer(read?.id ?? "", .failed("missing"), now: now)
        #expect(labels(page).contains("Turn off reports"))
    }

    @Test(arguments: Settings.Question.allCases)
    func nothingHappensUntilTheySayYes(question: Settings.Question) {
        var page = Settings(given: .fields(["show": .text(question.rawValue)]), now: now)
        #expect(page.takeGo() == nil && labels(page).last == "Cancel")
        _ = press(&page, "settings-yes")
        #expect(page.takeGo() == .back(said: agreed(to: question.rawValue)))
    }

    @Test func itSaysOnceThatTheLogIsGone() {
        var page = Settings(given: .nothing, now: now)
        returned(&page, agreed(to: "deleteLog"))
        #expect(page.takeSay() == "Your log is gone. Fresh start!" && page.takeSay() == nil)
        #expect(find("settings-log-gone", in: page.page(now: now)) != nil)
        _ = press(&page, "settings-sign-out")
        #expect(find("settings-log-gone", in: page.page(now: now)) == nil)
    }

    @Test(arguments: [("signOut", Leaving.Why.signOut), ("deleteAccount", .deleteAccount)])
    func leavingErasesWithNoWayBack(question: String, why: Leaving.Why) {
        var page = Settings(given: .nothing, now: now)
        returned(&page, agreed(to: question))
        #expect(page.takeGo() == Leaving.go(why))
    }

    @Test func theSourcesAreAllThere() {
        let page = Settings(given: .fields(["show": "sources"]), now: now).page(now: now)
        guard case .list(let titles)? = find("settings-sources", in: page)?.props["items"] else { Issue.record("no sources"); return }
        #expect(titles.count == 7)
    }

    /// Through the brain, because a question and the sources are this page again, over itself.
    @Test func whatItOpensComesBackToTheSamePage() throws {
        var brain = Brain()
        func reply(_ message: String) throws -> String {
            String(decoding: try brain.reply(to: Data(#"{"now":1800000000000,\#(message)}"#.utf8)), as: UTF8.self)
        }
        func press(_ id: String) throws -> String { try reply(#""type":"event","id":"\#(id)","event":"press""#) }
        _ = try reply(#""type":"start","link":"poopalz-pages://open/settings""#)
        #expect(try press("settings-backup").contains("Stop backing up?"))
        #expect(try press("back").contains("Turn off backup"))
        _ = try press("settings-backup")
        #expect(try press("settings-yes").contains("Turn on backup"))
        #expect(try reply(#""type":"device","change":"link","value":"poopalz-pages://open/settings?show=sources""#).contains("Where our health facts come from"))
        #expect(try press("back").contains("Turn on backup"))
        _ = try press("settings-delete-log")
        #expect(try press("settings-yes").contains(#""say":"Your log is gone. Fresh start!""#))
    }

    /// Opens it on a phone where nobody has chosen anything about reports. What it asks next is about pings.
    private func looks(_ page: inout Settings) -> Job? {
        let read = page.hear(Event(id: "settings", name: "shown"), now: now)
        return page.answer(read?.id ?? "", .failed("missing"), now: now)
    }
    private func press(_ page: inout Settings, _ id: String) -> Job? { page.hear(Event(id: id, name: "press"), now: now) }
    private func returned(_ page: inout Settings, _ said: Value) { _ = page.hear(Event(id: "settings", name: "returned", value: said), now: now) }
    private func agreed(to question: String) -> Value { .fields(["yes": .text(question)]) }
    private func phone(_ dropDown: String) -> Outcome { .value(.fields(["dropDown": .text(dropDown), "readyMade": .flag(true)]), bytes: []) }

    private func labels(_ page: Settings) -> [String] { labels(page.page(now: now)) }
    private func labels(_ node: Node) -> [String] {
        (node.props["label"].map { if case .text(let words) = $0 { [words] } else { [] } } ?? []) + node.children.flatMap(labels)
    }
    private func find(_ id: String, in node: Node) -> Node? {
        node.id == id ? node : node.children.lazy.compactMap { find(id, in: $0) }.first
    }
}
