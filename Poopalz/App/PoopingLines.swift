import ExperimentKit
import Foundation
import PoopalzCore

/// What "pooping?" says this time. `name` is what it's counted under, and one that's only being tried out or has a moment of
/// its own has none.
struct PoopingLine: Equatable {
    let words: String
    var body = "Tap to open the wheel."
    var name: String?

    static let classic = PoopingLine(words: "pooping?")
    static let away = PoopingLine(words: "New phone, who poo?")
    static let easingOff = PoopingLine(words: "Bad timing, us.", body: "We'll ask once a week, until you tap one. Pooping now?")
}

/// Deals the lines "pooping?" is asked in, and works out how each one went: shown, tapped, a poo they told a pal about within
/// half an hour, or pings turned off. That stays here until somebody opens Poopalz, and then goes as totals (`Telemetry`). Never when.
@MainActor final class PoopingLines {
    private static let deckKey = "poopalz.poopingDeck"
    /// The last line, which goes at once when somebody turns our counts off (`Telemetry`).
    static let askedKey = "poopalz.poopingLast"
    private static let metKey = "poopalz.poopingMet"
    /// When `monthly` last showed.
    private static let restedKey = "poopalz.poopingRested"
    /// The biggest laugh, and the first to wear out, so it waits a month between goes.
    static let monthly = "in-the-room"
    private static let month: TimeInterval = 30 * 86_400

    /// The last one that showed, kept so what came of it can be counted later.
    private struct Asked: Codable {
        let line: String
        let at: Date
        /// The pack as it was, for a go that turns out not to count.
        let before: Deck
        var tapped = false
        var went = false
        var settled = false
    }

    private let defaults: UserDefaults
    private let telemetry: Telemetry
    /// `api/experiments/pooping-lines.json`, which the server reads too.
    private let experiment: Experiment?
    /// The pack once the line just dealt has shown.
    private var dealt: Deck?

    init(defaults: UserDefaults, telemetry: Telemetry) {
        (self.defaults, self.telemetry) = (defaults, telemetry)
        experiment = Bundle.main.url(forResource: "pooping-lines", withExtension: "json").flatMap { try? JSONDecoder().decode(Experiment.self, from: Data(contentsOf: $0)) }
    }

    /// Somebody's very first is always the classic and isn't counted, so they learn what it is.
    func next(_ moment: PoopingAsks.Moment, at now: Date) -> PoopingLine {
        dealt = nil
        guard defaults.bool(forKey: Self.metKey), let experiment else { return .classic }
        switch moment {
        case .any: break
        case .away: return .away
        case .easingOff: return .easingOff
        }
        let isResting = (defaults.object(forKey: Self.restedKey) as? Date).map { abs(now.timeIntervalSince($0)) < Self.month } ?? false
        guard let (version, deck) = Self.deal(self.deck, experiment.versions, resting: isResting ? Self.monthly : nil), let words = version.words else { return .classic }
        dealt = deck
        return PoopingLine(words: words, name: version.name)
    }

    /// The next one, and the pack without it. Each comes once before any comes again, never the same twice running, and never two
    /// of a kind in a row if there's a choice. One that's resting stays in the pack.
    static func deal(_ deck: Deck, _ versions: [Experiment.Version], resting: String? = nil) -> (Experiment.Version, Deck)? {
        let named = Dictionary(versions.map { ($0.name, $0) }) { first, _ in first }
        func ready(_ names: [String]) -> [Experiment.Version] { names.filter { $0 != deck.last && $0 != resting }.compactMap { named[$0] } }
        var left = deck.left.filter { named[$0] != nil }
        if ready(left).isEmpty { left += versions.map(\.name).filter { !left.contains($0) }.shuffled() }
        let choice = ready(left), last = deck.last.flatMap { named[$0]?.kind }
        let others = choice.filter { $0.kind == nil || $0.kind != last }
        // A kind with over half of what's left goes now, or it would end up next to itself.
        let most = others.first { this in choice.filter { $0.kind == this.kind }.count * 2 > choice.count }
        guard let next = most ?? others.first ?? choice.first else { return nil }
        return (next, Deck(left: left.filter { $0 != next.name }, last: next.name))
    }

    func showed(_ line: PoopingLine, at now: Date) {
        defaults.set(true, forKey: Self.metKey)
        let before = deck
        if let dealt { save(dealt, Self.deckKey) }
        // It's in the pack too, and mustn't come straight after itself.
        if line == .classic { save(Deck(left: before.left, last: experiment?.compareWith), Self.deckKey) }
        if line.name == Self.monthly { defaults.set(now, forKey: Self.restedKey) }
        asked = telemetry.isOn ? line.name.map { Asked(line: $0, at: now, before: before) } : nil
    }

    /// It turned out to be "Run it once", which is no answer to anything. The line gets its go another time, but not
    /// next, as they've just seen it.
    func takeBack() {
        if let asked { save(Deck(left: asked.before.left, last: asked.line), Self.deckKey) }
        asked = nil
    }

    /// Somebody else may be next.
    func startOver() { [Self.deckKey, Self.askedKey, Self.metKey, Self.restedKey].forEach(defaults.removeObject) }

    /// Tapped, maybe from the list hours later. Tapping one from "Try it now" says nothing.
    func tapped(_ line: String?) {
        guard var last = asked, last.line == line, !last.tapped else { return }
        last.tapped = true
        asked = last
        if last.settled { count(["tapped"], for: last) }
    }

    /// They sent one to a pal. One that only their private log knows about stays out of this.
    func went(at now: Date) {
        guard var last = asked, !last.settled, (0...PoopingAsks.answers).contains(now.timeIntervalSince(last.at)) else { return }
        last.went = true
        asked = last
    }

    /// Counts the last one, once it's had its half an hour.
    func settle(at now: Date) {
        guard telemetry.isOn else { return asked = nil }
        guard var last = asked, !last.settled, now.timeIntervalSince(last.at) >= PoopingAsks.answers else { return }
        last.settled = true
        asked = last
        count(["shown"] + (last.tapped ? ["tapped"] : []) + (last.went ? ["logged"] : []), for: last)
    }

    /// Pings can't drop down any more, so the last line anybody saw takes the blame.
    func turnedOff() {
        guard let last = asked, last.settled else { return }
        count(["off"], for: last)
        asked = nil
    }

    private func count(_ what: [String], for last: Asked) {
        guard let experiment, experiment.isOn(at: last.at) else { return }
        telemetry.keep(what.map { ProductEvent(rawValue: experiment.counts($0, for: last.line)) })
    }

    private var deck: Deck { saved(Self.deckKey) ?? Deck() }
    private var asked: Asked? {
        get { saved(Self.askedKey) }
        set { save(newValue, Self.askedKey) }
    }

    private func saved<T: Decodable>(_ key: String) -> T? { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func save<T: Encodable>(_ value: T?, _ key: String) { defaults.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key) }
}
