import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

/// A poo you delete from your log leaves your pals' feeds too, whatever page is open.
@Suite struct DeletesTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let list = "poopalz.toDelete.sam", outbox = "outbox-sam.json"

    @Test(arguments: [("200", false), ("offline", true), ("500", true), ("401", true), ("404", false)])
    func itLeavesYourLogAndYourPalsOnceTheServerHears(answer: String, isKept: Bool) throws {
        let mine = entry(-60, drop: "drop-1"), other = entry(-120, drop: "drop-2"), picture = "pictures/\(mine.id.uuidString).jpg"
        var app = try NewTimesTests.App([mine, other], owed: []) { $0.files[picture] = Data([1]) }
        try delete(mine, &app)
        #expect(app.phone.log()?.entries == [other] && app.phone.log()?.deleted?.count == 1 && app.phone.files[picture] == nil)
        #expect(app.said.last == "Deleted from your log." && app.asked == ["DELETE /v1/drops/drop-1"])
        try app.answer(answer, to: "DELETE")
        #expect(app.phone.settings[list] == (isKept ? .list(["drop-1"]) : nil))
        try app.again()
        #expect(app.asked.count == (isKept ? 2 : 1))
    }

    /// A try may have got there unheard, so the server is told of it too.
    @Test func oneStillWaitingToGoNeverDoes() throws {
        let mine = entry(-60, drop: nil)
        func waits(_ id: UUID) -> OutboxDrop { OutboxDrop(type: .goodOl, audience: .all, at: now, logEntry: id) }
        let gone = waits(mine.id), other = waits(UUID())
        var app = try NewTimesTests.App([mine], owed: []) { $0.files[outbox] = try? JSONEncoder.poopalz.encode(Outbox(items: [gone, other])) }
        try delete(mine, &app)
        let left = try JSONDecoder.poopalz.decode(Outbox.self, from: #require(app.phone.files[outbox]))
        #expect(left.items.map(\.id) == [other.id] && app.asked == ["DELETE /v1/drops/\(gone.id)"] && app.phone.log()?.entries == [])
    }

    @Test func onePalsNeverHadAsksTheServerNothing() throws {
        let mine = entry(-60, drop: nil)
        var app = try NewTimesTests.App([mine], owed: [])
        try delete(mine, &app)
        #expect(app.phone.log()?.entries == [] && app.asked == [] && !app.phone.asked.contains("setting-write \(list)"))
    }

    /// Two pages write in the same list, so one can save it without what the other just put there.
    @Test func oneThatALaterSaveLostIsPutBack() {
        var phone = phone(owed: []), deletes = Deletes()
        deletes.hear(news("drop-1"))
        var next = deletes.takeJob()
        while let job = next, let answer = phone.answer(job) { next = deletes.answer(job.id, answer) }
        #expect(phone.settings[list] == .list(["drop-1"]))
        #expect(next != nil, "it's asking the server")
    }

    @Test func crossingOneOffKeepsWhatAPageIsPuttingInTheListRightNow() {
        var phone = phone(owed: ["drop-1", "drop-2"]), deletes = Deletes(), isTold = false, asked = 0
        deletes.goThrough()
        var next = deletes.takeJob()
        while let job = next {
            if case .ask("request", _, _) = job.work {
                asked += 1
                if asked == 2 { break }
                next = deletes.answer(job.id, .value(.fields(["status": .number(200), "headers": .fields([:]), "body": .number(0)]), bytes: [Data("{}".utf8)]))
            } else {
                let answer = phone.answer(job)
                if !isTold, phone.asked.filter({ $0 == "setting-read \(list)" }).count == 2 {
                    isTold = true
                    deletes.hear(news("drop-3"))
                }
                next = answer.flatMap { deletes.answer(job.id, $0) }
            }
        }
        #expect(isTold && phone.settings[list] == .list(["drop-2", "drop-3"]))
    }

    /// What they had is being erased, so nothing of it may be written again.
    @Test func nothingGoesOnOnceTheySignOut() throws {
        var app = try NewTimesTests.App([], owed: []) { $0.settings[list] = .list(["drop-1", "drop-2"]) }
        try app.press("sign-out")
        let before = app.phone.asked.count
        try app.answer("200", to: "DELETE")
        #expect(app.asked.count == 1 && app.phone.asked.count == before)
    }

    private func delete(_ poo: GutLogEntry, _ app: inout NewTimesTests.App) throws {
        for id in ["log", "log-\(poo.id.uuidString)", "how-delete", "how-delete-yes"] { try app.press(id) }
    }

    private func news(_ key: String) -> Event { Event(id: "how", name: "news", value: .fields([Deletes.news: .list([.text(key)])])) }

    private func phone(owed: [String]) -> FakePhone {
        var phone = FakePhone("sam", GutLog())
        phone.keys["api-token"] = Data("made-up".utf8)
        if !owed.isEmpty { phone.settings[list] = .list(owed.map { .text($0) }) }
        return phone
    }

    private func entry(_ seconds: Double, drop: String?) -> GutLogEntry { GutLogEntry(type: .goodOl, at: now.addingTimeInterval(seconds), dropID: drop) }
}
