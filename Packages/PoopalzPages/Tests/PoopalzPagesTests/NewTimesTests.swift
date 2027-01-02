import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

/// A changed time gets to your pals from Your log.
@Suite struct NewTimesTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let list = "poopalz.toMove.sam"

    @Test func eachDropGetsTheSavedTimeAndIsCrossedOffOnceTheServerHasIt() {
        let one = entry(-60, drop: "drop 1"), two = entry(-120, drop: nil), other = entry(-180, drop: "drop-3")
        var it = Phone([one, two, other], owed: [one, two])
        #expect(it.show() == ["PATCH /v1/drops/drop%201 2027-01-15T07:59:00.000Z"])
        #expect(it.phone.settings[list] == nil)
        #expect(it.show() == [], "nothing is owed any more")
    }

    @Test(arguments: [("offline", true), ("500", true), ("401", true), ("404", false)])
    func itsKeptWhileTryingAgainMayHelp(answer: String, isKept: Bool) {
        let mine = entry(-60, drop: "drop-1")
        var it = Phone([mine], owed: [mine])
        it.server = answer
        #expect(it.show().count == 1)
        #expect((it.phone.settings[list] != nil) == isKept)
        it.server = "200"
        #expect(it.run(it.page.hear(Event(id: "log", name: "again"), now: now)).count == (isKept ? 1 : 0))
        #expect(it.phone.settings[list] == nil)
    }

    /// It may be on its way with the old time.
    @Test(arguments: [false, true]) func oneStillInTheOutboxStaysOwed(isLocked: Bool) {
        let mine = entry(-60, drop: nil)
        var it = Phone([mine], owed: [mine])
        if isLocked { it.phone.refuses["outbox-sam.json"] = "locked" } else { it.phone.files["outbox-sam.json"] = Data(#"{"items":[{"id":"key","logEntry":"\#(mine.id.uuidString)"}]}"#.utf8) }
        _ = it.show()
        #expect(it.phone.settings[list] == .list([.text(mine.id.uuidString)]))
    }

    /// The old time is on its way while it's changed again in How'd it go?
    @Test(arguments: [false, true]) func aTimeChangedMeanwhileGoesToo(isUnreadable: Bool) {
        let mine = entry(-60, drop: "drop-1")
        var it = Phone([mine], owed: [mine])
        guard let sending = it.untilTheServer(it.page.hear(Event(id: "log", name: "shown"), now: now)) else { Issue.record("it sent nothing"); return }
        _ = it.page.hear(Event(id: "log-\(mine.id.uuidString)", name: "press"), now: now)
        _ = it.page.takeGo()
        var log = GutLog(entries: [mine])
        log.move(mine.id, to: now.addingTimeInterval(-3600), now: now)
        it.phone.files["gut-log.json"] = FakePhone.saved(log)
        if isUnreadable { it.phone.refuses["gut-log.json"] = "locked" }
        let looking = it.page.hear(Event(id: "how", name: "returned"), now: now)
        // The server's answer comes before the phone has said anything.
        #expect(it.run(it.page.answer(sending.id, .response(status: 200, body: Data("{}".utf8)), now: now)) == [])
        #expect(it.run(looking) == (isUnreadable ? [] : ["PATCH /v1/drops/drop-1 2027-01-15T07:00:00.000Z"]))
        #expect((it.phone.settings[list] != nil) == isUnreadable)
    }

    /// That page writes in the same list.
    @Test func theListIsLeftAloneWhileAPooIsOpen() {
        let mine = entry(-60, drop: "drop-1")
        var it = Phone([mine], owed: [mine])
        guard let sending = it.untilTheServer(it.page.hear(Event(id: "log", name: "shown"), now: now)) else { Issue.record("it sent nothing"); return }
        _ = it.page.hear(Event(id: "log-\(mine.id.uuidString)", name: "press"), now: now)
        #expect(it.page.answer(sending.id, .response(status: 200, body: Data("{}".utf8)), now: now) == nil)
        #expect(it.page.hear(Event(id: "log", name: "again"), now: now) == nil)
        #expect(it.run(it.page.hear(Event(id: "how", name: "returned"), now: now)).count == 1 && it.phone.settings[list] == nil)
    }

    @Test func somebodyElsesIsLeftAlone() {
        let mine = entry(-60, drop: "drop-1")
        var it = Phone([mine], owed: [mine])
        guard let sending = it.untilTheServer(it.page.hear(Event(id: "log", name: "shown"), now: now)) else { Issue.record("it sent nothing"); return }
        it.phone.signIn("robin")
        #expect(it.run(it.page.hear(Event(id: "log", name: "shown"), now: now)) == [])
        #expect(it.run(it.page.answer(sending.id, .response(status: 200, body: Data("{}".utf8)), now: now)) == [])
        #expect(it.phone.settings[list] != nil)
    }

    private func entry(_ seconds: Double, drop: String?) -> GutLogEntry { GutLogEntry(type: .goodOl, at: now.addingTimeInterval(seconds), dropID: drop) }

    /// Your log on a phone with Sam signed in, and our server.
    private struct Phone {
        var phone: FakePhone, page = LogBook(given: .nothing, now: Date(timeIntervalSince1970: 1_800_000_000))
        var server = "200"
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        init(_ entries: [GutLogEntry], owed: [GutLogEntry]) {
            phone = FakePhone("sam", GutLog(entries: entries))
            phone.keys["api-token"] = Data("made-up".utf8)
            phone.settings["poopalz.toMove.sam"] = .list(owed.map { .text($0.id.uuidString) })
        }

        mutating func show() -> [String] { run(page.hear(Event(id: "log", name: "shown"), now: now)) }

        /// Answers everything, and gives back what the server was asked.
        mutating func run(_ job: Job?) -> [String] {
            var job = job, asked: [String] = []
            while let sending = untilTheServer(job) {
                guard case .ask(_, let input, let bytes) = sending.work, let body = bytes.first.flatMap({ try? JSONDecoder().decode(Value.self, from: $0) }) else { return asked }
                asked.append("\(input["method"]?.text ?? "") \(input["url"]?.text?.replacing("https://api.poopalz.com", with: "") ?? "") \(body["at"]?.text ?? "")")
                job = page.answer(sending.id, Int(server).map { .response(status: $0, body: Data("{}".utf8)) } ?? .failed(server), now: now)
            }
            return asked
        }

        mutating func untilTheServer(_ job: Job?) -> Job? {
            var next = job
            while let job = next {
                if case .ask("request", _, _) = job.work { return job }
                next = page.answer(job.id, phone.answer(job) ?? .failed("unsupported"), now: now)
            }
            return nil
        }
    }
}
