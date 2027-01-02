import Foundation
import Observation
import PoopalzCore
import UIKit

/// Runs the little show in the middle of the wheel: it keeps the time, tells `Show` what was touched, and says how often it
/// needs drawing. It lives above the layouts, so opening or shutting the Duo doesn't start it again.
@Observable @MainActor final class ShowStage {
    /// How often it needs drawing. Off once he's fast asleep, or nobody can see it, so the phone can rest.
    enum Pace { case full, slow, off }

    private(set) var pace = Pace.off
    /// What he's saying, and how many things he has said.
    private(set) var says = ""
    private(set) var sayings = 0
    /// For VoiceOver.
    private(set) var spoken = "Your poo."
    /// How many times something has landed or been slapped, to feel it.
    private(set) var thumps = 0
    /// Counts up when something was done to a show that's posing, as nothing else would draw it again.
    private(set) var drawn = 0

    @ObservationIgnored private var show: Show
    /// Since when it's been running, and how long it had by then. It stops while nobody can see it.
    @ObservationIgnored private var since: Date?
    @ObservationIgnored private var ran = 0.0
    @ObservationIgnored private var left: Date?
    @ObservationIgnored private var driver: Task<Void, Never>?
    @ObservationIgnored private var wakes = 0.0
    @ObservationIgnored private var turned: Double?
    @ObservationIgnored private var shutAt: Date?
    /// The wheel screens showing it. A fold can put up the new one before it takes down the old.
    @ObservationIgnored private var screens: Set<UUID> = []
    @ObservationIgnored private var saidAt = -1.0
    /// What he still has to say when the wheel stops, until he's said it.
    @ObservationIgnored private var special: String?
    @ObservationIgnored private var saved = 0
    /// Which minute the visitors' "ago"s were worked out in.
    @ObservationIgnored private var minute = 0
    /// A loo was over him when he was last seen, so that's where he's been.
    @ObservationIgnored private var isBehind = false
    /// What's being asked on the page, even if it came or went while nobody could see him.
    @ObservationIgnored private var question: String?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let defaults: UserDefaults
    /// He holds one pose, for a page saved by a test to look the same each time.
    @ObservationIgnored let isPosing: Bool
    /// He stops for good once he says something that starts like this, for a test that may look seconds later.
    @ObservationIgnored private let holds: String?
    @ObservationIgnored private var caughtUp = 0.0
    private static let key = "poopalz.show"
    private static let toldKey = "poopalz.showTold"
    private static let specialKey = "poopalz.showSpecial"
    /// Away for longer than this, he makes an entrance again.
    static let longAway: TimeInterval = 600
    /// Away for less than this, he has the same on.
    static let quickLook: TimeInterval = 30

    init(defaults: UserDefaults, seed: Int, isStill: Bool = false, isPosing: Bool = false, holds: String? = nil, now: @escaping () -> Date = { .now }) {
        (self.defaults, self.isPosing, self.holds, self.now) = (defaults, isPosing, holds, now)
        let memory = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Show.Memory.self, from: $0) }
        show = Show(seed: seed, isStill: isStill, memory: memory ?? .init())
        saved = show.remembered
    }

    /// `-PoopalzLine` makes a page say the same each time, and him too. `-PoopalzHold "Lift the lid"` keeps him saying that.
    static func live(config: AppConfig = .current()) -> ShowStage {
        let isPosing = UserDefaults.standard.object(forKey: "PoopalzLine") != nil
        var holds: String?
        #if DEBUG
        holds = UserDefaults.standard.string(forKey: "PoopalzHold")
        #endif
        return ShowStage(defaults: config.fakeAPI ? UserDefaults(suiteName: "poopalz.fake") ?? .standard : .standard,
                         seed: isPosing ? 1 : Int(Date.now.timeIntervalSince1970), isPosing: isPosing, holds: holds)
    }

    // MARK: Time

    private func time(at date: Date? = nil) -> Double { ran + (isPosing ? 0 : max(0, since.map((date ?? now()).timeIntervalSince) ?? 0)) }

    /// Which day it is. Always the same one while he's posing.
    var day: Int {
        let calendar = Calendar.current
        return isPosing ? 0 : calendar.dateComponents([.day], from: calendar.startOfDay(for: .distantPast), to: now()).day ?? 0
    }

    /// `points` is how many each of its hundred gets.
    func frame(at date: Date, points: Double) -> Show.Frame {
        let hour = Calendar.current.component(.hour, from: date)
        return show.frame(at: time(at: date), isNight: !isPosing && (hour >= 22 || hour < 6), points: points)
    }

    /// Somebody can see it on this screen, or can't any more, and then maybe because a loo is over it. `opening` is only
    /// asked for when he's to make an entrance, and gives the news with it. Otherwise it's true if he's just back.
    @discardableResult func seen(on screen: UUID, _ isSeen: Bool, isBehind: Bool = false, kind: PooType, isStill: Bool, opening: () -> Show.Opening) -> Bool {
        let now = now()
        if isSeen { screens.insert(screen) } else { screens.remove(screen) }
        show.isStill = isStill
        if screens.isEmpty {
            // Put away with the loo still up, he's still in it.
            self.isBehind = self.isBehind && since == nil || isBehind
            guard since != nil else { return false }
            (ran, since, left, pace) = (time(at: now), nil, now, .off)
            driver?.cancel()
            save()
        } else if since == nil {
            let away = left.map { now.timeIntervalSince($0) } ?? .infinity, isNew = away > Self.longAway, isBack = self.isBehind && show.isInTheLoo
            (since, self.isBehind) = (now, false)
            show.turn(at: time(at: now), to: kind, speed: 0, clockwise: true)
            if isBack {
                // Whoever saw him off left long ago.
                ran += 5
                act { $0.again(at: $1) }
            } else if isNew {
                let opening = opening()
                question = opening.asks
                act { $0.open(at: $1, opening) }
                return false
            }
            // Long enough gone to have changed while you weren't looking.
            if !isBack, away >= Self.quickLook { act { $0.changeWhileAway(at: $1) } }
            retell(now)
            if let question, !show.isWaiting { ask(question) } else if question == nil, show.isWaiting { answer("Where were we?") }
            run()
            return true
        }
        return false
    }

    /// False if that brought him to what he's to hold. He gets there in small steps, so a stall can't skip it.
    private func catchUp(to t: Double) -> Bool {
        guard let holds else {
            show.tick(at: t)
            return true
        }
        repeat {
            caughtUp = min(t, caughtUp + 0.1)
            show.tick(at: caughtUp)
            if show.said(at: caughtUp)?.text.hasPrefix(holds) == true {
                heard(caughtUp)
                (ran, since, pace) = (caughtUp, nil, .off)
                driver?.cancel()
                return false
            }
        } while caughtUp < t
        return true
    }

    private func retell(_ now: Date) {
        minute = Int(now.timeIntervalSince1970 / 60)
        show.retell { at in
            let date = Date(timeIntervalSince1970: at)
            return (timeAgo(date, now: now), timeAgo(date, now: now, isBrief: true))
        }
    }

    /// Tells the show something, and draws it quickly for a while.
    private func act(_ change: (inout Show, Double) -> Void) {
        guard since != nil else { return }
        let t = time()
        guard catchUp(to: t) else { return }
        change(&show, t)
        guard !isPosing else {
            // Straight to where it would have settled.
            ran += 4
            show.tick(at: time())
            heard(time())
            return drawn += 1
        }
        heard(t)
        if pace != .full || show.nextChange < wakes { run() }
    }

    private func run() {
        driver?.cancel()
        guard since != nil, !isPosing else { return }
        pace = .full
        driver = Task { [weak self] in
            while !Task.isCancelled, let wait = self?.step() { try? await Task.sleep(for: .seconds(wait)) }
        }
    }

    /// What's due by now, and how long until there's more. Nil once nothing will happen until he's touched.
    func step() -> Double? {
        guard since != nil else { return nil }
        let t = time(), now = now()
        if show.hasCompany, Int(now.timeIntervalSince1970 / 60) != minute { retell(now) }
        // A finger resting on the ring has stopped it, and iOS says nothing about that.
        if let turned, t - turned > 0.12 {
            self.turned = nil
            show.turn(at: t, to: show.kind, speed: 2, clockwise: true)
        }
        guard catchUp(to: t) else { return nil }
        heard(t)
        guard !show.isFastAsleep(at: t) else {
            pace = .off
            return nil
        }
        let isQuiet = show.isQuiet(at: t), next: Pace = isQuiet ? .slow : .full
        if pace != next { pace = next }
        wakes = min(show.nextChange, t + (isQuiet ? 5 : 0.2))
        return max(0.01, wakes - t)
    }

    /// Only what has changed is told, as each of these draws the screen again.
    private func heard(_ t: Double) {
        if let said = show.said(at: t) {
            if said.since != saidAt { (saidAt, says, sayings) = (said.since, said.text, sayings + 1) }
        } else if !says.isEmpty {
            says = ""
        }
        if let special, show.special == nil {
            defaults.set(special, forKey: Self.specialKey)
            self.special = nil
        }
        if spoken != show.spoken { spoken = show.spoken }
        if thumps != show.thumps { thumps = show.thumps }
        if saved != show.remembered, show.isQuiet(at: t) { save() }
    }

    private func save() {
        guard saved != show.remembered else { return }
        saved = show.remembered
        defaults.set(try? JSONEncoder().encode(show.memory), forKey: Self.key)
    }

    // MARK: What happens to him

    func poke(at point: Show.Point) { act { $0.poke(at: $1, point.x, point.y) } }
    func finger(at point: Show.Point) { act { $0.finger(at: $1, point.x, point.y) } }
    func grab(at point: Show.Point) { act { $0.grab(at: $1, point.x, point.y) } }
    func pull(_ x: Double, _ y: Double) { act { $0.pull(at: $1, x, y) } }
    func letGo() { act { $0.letGo(at: $1) } }
    func touch() { act { $0.touch(at: $1) } }

    /// The ring is turning, this fast in degrees a second.
    func turn(to kind: PooType, speed: Double, clockwise: Bool, by degrees: Double = 0) {
        turned = speed > 2 ? time() : nil
        let day = day
        act {
            $0.today = day
            $0.turn(at: $1, to: kind, speed: speed, clockwise: clockwise, by: degrees)
        }
    }

    /// It has stopped on this one.
    func land(on kind: PooType) {
        turned = nil
        // Said once, and not on a page saved by a test, which has to look the same every day.
        let line = isPosing ? nil : Show.special(on: now())
        special = line == defaults.string(forKey: Self.specialKey) ? nil : line
        show.special = special
        act {
            $0.turn(at: $1, to: kind, speed: 0, clockwise: true)
            $0.land(at: $1)
        }
    }

    func expect(_ visitors: [Show.Visitor]) { if !visitors.isEmpty { act { $0.expect(visitors, at: $1 + 1) } } }
    func warn() { act { $0.warn(at: $1) } }
    func rolled() { act { $0.rolled(at: $1) } }
    func write(_ isWriting: Bool) { act { $0.write(at: $1, isWriting) } }
    func typed(_ count: Int) { act { $0.typed(at: $1, count) } }
    func wrote() { act { $0.wrote(at: $1) } }
    /// The Duo was folded shut on one you'd just had. Once for each time it's shut, however many screens say so.
    func shut(at date: Date) {
        guard since != nil, date != shutAt else { return }
        shutAt = date
        act { $0.shut(at: $1) }
    }
    func ask(_ question: String) {
        self.question = question
        act { $0.ask(at: $1, question) }
    }
    func answer(_ line: String) {
        question = nil
        act { $0.answer(at: $1, line) }
    }

    /// The high five.
    func send(toNobody: Bool, waits: Bool) { act { $0.send(at: $1, toNobody: toNobody, waits: waits) } }

    /// How it went, and he's off to the loo. How long until it should come up to catch him.
    func sent(_ ending: Show.Ending) -> Double {
        var comes = 0.0
        act { comes = $0.sent(at: $1, ending) }
        return isPosing ? 0 : comes
    }

    // MARK: News

    /// Pals who have been since he last told you, newest first, one each. He says each only once, and nothing that's a day old.
    func news(in feed: [FeedItem]) -> [Show.Visitor] {
        let now = now()
        let told = defaults.object(forKey: Self.toldKey) as? Date ?? .distantPast
        var seen: Set<String> = []
        let new = feed.filter { !$0.mine && $0.at > told && now.timeIntervalSince($0.at) < 86400 && PooType.onTheWheel.contains($0.type) }
            .sorted { $0.at > $1.at }
            .filter { seen.insert($0.from.id).inserted }
        if let newest = new.first { defaults.set(newest.at, forKey: Self.toldKey) }
        return new.prefix(3).map { Show.Visitor(name: Self.short($0.from.name), kind: $0.type, when: timeAgo($0.at, now: now), brief: timeAgo($0.at, now: now, isBrief: true), at: $0.at.timeIntervalSince1970) }
    }

    /// There's only a window's width for it.
    static func short(_ name: String) -> String { name.count > 12 ? String((name.split(separator: " ").first ?? "").prefix(12)) : name }
}
