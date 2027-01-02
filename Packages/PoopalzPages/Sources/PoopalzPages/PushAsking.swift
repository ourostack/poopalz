#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Whether to ask about pings, and what was said, for any page that asks. The page passes on `shown`, the presses and the
/// answers, and returns the job each gives back.
///
/// The app asks the phone, as a job called `App.Pings`. Its `do` is `look`, or `ask` for the phone's own question, and both answer
/// `{pings}`: `neverAsked`, `on` or `off`. A browser tab on an iPhone or iPad says `homeScreen`, because pings come only to a page
/// that's on the Home Screen. Where there are none to ask for, it says `unsupported`.
struct PushAsking {
    /// By the names and in the form the iPhone app has always had.
    private enum Kept: String, CaseIterable { case asked = "poopalz.pushAsked", askedAtDrop = "poopalz.pushAskedAtDrop" }
    private enum Step: Equatable { case read(Kept), save(Kept), look, ask }

    /// What the phone has for each. One that can't be read isn't in here, and then nobody is asked.
    private var kept: [Kept: Bool] = [:]
    private var unsaved: [Kept] = []
    private var pings: String?
    private var ask: PushAsk?
    /// The moment that somebody who said "Not now" before is asked at too.
    private var isAfterDrop = false
    private var steps: [Step] = []
    private var doing: Step?

    private static let work = "pings", asking = "pings-ask"

    /// The question to show now.
    var question: String? { question(when: "neverAsked") }

    /// The same question, where the way to a yes is adding Poopalz to the Home Screen. `answered(false)` once they've read how.
    var homeScreenQuestion: String? { question(when: "homeScreen") }

    private func question(when pings: String) -> String? {
        guard let ask, kept[.asked] != nil, kept[isAfterDrop ? .askedAtDrop : .asked] == false, self.pings == pings else { return nil }
        return ask.question
    }

    /// What the phone has isn't known yet, so there may still be something to ask.
    var isLooking: Bool { (steps + [doing].compactMap { $0 }).contains { if case .read = $0 { true } else { $0 == .look } } }

    /// Looks again, because pings may have been turned on or off in the phone's settings.
    mutating func shown() -> Job? {
        steps = Kept.allCases.filter { kept[$0] == nil }.map(Step.read) + [.look] + unsaved.map(Step.save) + steps.filter { $0 == .ask }
        return next()
    }

    /// You're back from a drop. Anyone who said "Not now" before, or was never asked, is asked once more.
    mutating func dropped() { (ask, isAfterDrop) = (.pals, true) }

    /// There's something to hear about before the first drop. Only somebody who was never asked is.
    mutating func happened(_ moment: PushAsk) { (ask, isAfterDrop) = (moment, false) }

    /// "Yes, ping me" or "Not now". The second answer is the last time it's asked.
    mutating func answered(_ isYes: Bool) -> Job? {
        guard question != nil || homeScreenQuestion != nil else { return nil }
        ask = nil
        let said: Kept = kept[.asked] == true ? .askedAtDrop : .asked
        kept[said] = true
        unsaved.append(said)
        // Saved first, because the app can end while the phone's own question is up.
        steps += [.save(said)] + (isYes ? [.ask] : [])
        return next()
    }

    static func isMine(_ id: String) -> Bool { [work, asking].contains(id) }

    /// Whether this is the phone's own question, answered.
    static func isAnswer(_ id: String) -> Bool { id == asking }

    /// The next job, when this was one of its own.
    mutating func answer(_ id: String, _ outcome: Outcome) -> Job? {
        if id == Self.asking {
            look(at: outcome)
            return next()
        }
        guard id == Self.work, let step = doing else { return nil }
        doing = nil
        switch (step, outcome) {
        // An answer given since counts for more.
        case (.read(let key), .value(let value, _)): kept[key] = kept[key] ?? value.flag ?? false
        case (.read(let key), .failed("missing")), (.read(let key), .failed("damaged")), (.read(let key), .failed("unsupported")): kept[key] = kept[key] ?? false
        // Saved again the next time the page shows.
        case (.save(let key), .value): unsaved.removeAll { $0 == key }
        case (.look, _): look(at: outcome)
        default: break
        }
        return next()
    }

    private mutating func look(at outcome: Outcome) {
        guard case .value(let value, _) = outcome else { return pings = nil }
        pings = value["pings"]?.text
    }

    /// One at a time, but nothing waits for the phone's own question: a browser's can stay up for good.
    private mutating func next() -> Job? {
        guard doing == nil, !steps.isEmpty else { return nil }
        let step = steps.removeFirst()
        if step != .ask { doing = step }
        func job(_ id: String, _ kind: String, _ input: [String: Value]) -> Job { Job(id: id, work: .ask(kind: kind, input: .fields(input))) }
        return switch step {
        case .read(let key): job(Self.work, "setting-read", ["key": .text(key.rawValue)])
        case .save(let key): job(Self.work, "setting-write", ["key": .text(key.rawValue), "value": .flag(true)])
        case .look: job(Self.work, "App.Pings", ["do": "look"])
        case .ask: job(Self.asking, "App.Pings", ["do": "ask"])
        }
    }
}
