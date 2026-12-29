import Foundation
import PoopalzCore
import Testing
@testable import Poopalz

/// How often the little show needs drawing, and what becomes of him while nobody can see him.
@MainActor struct ShowStageTests {
    @MainActor private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private let clock = Clock()
    private let screen = UUID()
    private let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: "show-\(UUID().uuidString)")! }

    private func stage() -> ShowStage { ShowStage(defaults: defaults, seed: 1, now: { [clock] in MainActor.assumeIsolated { clock.now } }) }

    private func look(_ stage: ShowStage, _ isSeen: Bool = true, on id: UUID? = nil, isBehind: Bool = false) {
        stage.seen(on: id ?? screen, isSeen, isBehind: isBehind, kind: .goodOl, isStill: false) {
            var opening = Show.Opening(name: "Ari", hour: 9, day: 3)
            opening.isAlone = true
            return opening
        }
    }

    /// Lets this much time go by, a step at a time as it asks. True if it was still being drawn at the end.
    @discardableResult private func wait(_ stage: ShowStage, _ seconds: Double) -> Bool {
        let end = clock.now.addingTimeInterval(seconds)
        while clock.now < end {
            guard let next = stage.step() else { clock.now = end; break }
            clock.now += max(0.01, min(next, end.timeIntervalSince(clock.now)))
        }
        _ = stage.step()
        return stage.pace != .off
    }

    private func drop(_ name: String, _ ago: Double) -> FeedItem {
        FeedItem(id: name, from: PersonRef(id: name, name: name), type: .goodOl, at: clock.now.addingTimeInterval(-ago), mine: false)
    }

    @Test func itRestsWhenNobodyTouchesHim() {
        let stage = stage()
        #expect(stage.pace == .off)
        look(stage)
        #expect(stage.pace == .full)
        #expect(!wait(stage, 200))
        stage.touch()
        #expect(stage.pace == .full)
        #expect(!wait(stage, 200))
    }

    /// Each of these once left him being drawn for good.
    @Test(arguments: ["warned while writing", "turned and let go of", "pulled and let go of", "asked"]) func itRestsAfter(_ what: String) {
        let stage = stage()
        look(stage)
        wait(stage, 5)
        switch what {
        case "warned while writing": stage.write(true); wait(stage, 2); stage.warn()
        case "turned and let go of": stage.turn(to: .coffee, speed: 600, clockwise: true); wait(stage, 1); stage.land(on: .coffee)
        case "pulled and let go of": stage.grab(at: Show.inside(0, 20)); stage.pull(20, 0); wait(stage, 1); stage.letGo()
        default: stage.ask("Shall I?")
        }
        #expect(!wait(stage, 200))
    }

    @Test func aFoldHandsHimOverAndLeavingStopsHim() {
        let stage = stage(), other = UUID()
        look(stage)
        wait(stage, 3)
        look(stage, on: other)
        look(stage, false)
        #expect(stage.pace != .off, "the new screen has him")
        let said = stage.sayings
        look(stage, false, on: other)
        #expect(stage.pace == .off && stage.step() == nil)
        clock.now += 60
        look(stage)
        #expect(stage.sayings == said, "no second entrance after a minute")
        look(stage, false)
        clock.now += ShowStage.longAway + 1
        look(stage)
        wait(stage, 2)
        #expect(stage.sayings > said)
    }

    /// Notification Centre, pulled down as it sends, isn't the loo.
    @Test func lookingAwayMidSendDoesNotFetchHimBack() {
        let stage = stage()
        look(stage)
        wait(stage, 5)
        stage.send(toNobody: false, waits: false)
        wait(stage, 1.5)
        look(stage, false)
        clock.now += 2
        look(stage)
        let comes = stage.sent(.arrived)
        #expect(comes > 0.5, "he still has to say so and jump")
        wait(stage, comes)
        look(stage, false, isBehind: true)
        // An hour in there, some of it with the phone away.
        look(stage, false, isBehind: true)
        clock.now += 3600
        look(stage)
        wait(stage, 1)
        #expect(!stage.says.isEmpty)
        #expect(stage.sent(.arrived) == 0, "he's out")
    }

    @Test func whatIsAskedWhileHeIsAwayIsAskedWhenHeIsBack() {
        let stage = stage()
        look(stage)
        wait(stage, 5)
        look(stage, false, isBehind: true)
        stage.ask("Shall I?")
        look(stage)
        wait(stage, 1)
        #expect(stage.says == "Shall I?")
        look(stage, false)
        stage.answer("Lovely.")
        look(stage)
        wait(stage, 3)
        #expect(stage.says != "Shall I?")
    }

    @Test func eachDropIsToldOnceAndSaysHowLongAgoAsTimeGoesBy() {
        let stage = stage()
        let feed = [drop("Felix", 30), drop("Maya", 400), drop("Theo", 2 * 86400)]
        let news = stage.news(in: feed)
        #expect(news.map(\.name) == ["Felix", "Maya"], "not one from the day before yesterday")
        #expect(news.first?.when == "just now")
        #expect(stage.news(in: feed).isEmpty)
        look(stage)
        stage.expect(news)
        wait(stage, 12)
        #expect(stage.spoken.contains("Felix"))
        look(stage, false)
        clock.now += 300
        look(stage)
        _ = stage.step()
        #expect(stage.spoken.contains("5 minutes ago"))
    }
}
