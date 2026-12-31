import ExperimentKit
import Foundation
import PoopalzCore

/// What "pooping?" says this time. `name` is what it's counted under, and one that's only being tried out has none.
struct PoopingLine: Equatable {
    let words: String
    var name: String?

    static let classic = PoopingLine(words: "pooping?")
}

/// Deals the lines "pooping?" is asked in, and works out how each one went: shown, tapped, a poo they told a pal about within
/// half an hour, or pings turned off. That stays here until somebody opens Poopalz, and then goes as totals (`Telemetry`). Never when.
@MainActor final class PoopingLines {
    private static let deckKey = "poopalz.poopingDeck"
    /// The last line, which goes at once when somebody turns our counts off (`Telemetry`).
    static let askedKey = "poopalz.poopingLast"
    private static let metKey = "poopalz.poopingMet"
    /// How soon a poo has to follow to count as an answer.
    static let answers: TimeInterval = 30 * 60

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
    func next() -> PoopingLine {
        dealt = nil
        guard defaults.bool(forKey: Self.metKey), let experiment else { return .classic }
        var deck = deck
        guard let version = deck.deal(experiment.versions), let words = version.words else { return .classic }
        dealt = deck
        return PoopingLine(words: words, name: version.name)
    }

    func showed(_ line: PoopingLine, at now: Date) {
        defaults.set(true, forKey: Self.metKey)
        let before = deck
        if let dealt { save(dealt, Self.deckKey) }
        asked = telemetry.isOn ? line.name.map { Asked(line: $0, at: now, before: before) } : nil
    }

    /// It turned out to be "Run it once", which is no answer to anything. The line gets its go another time.
    func takeBack() {
        if let before = asked?.before { save(before, Self.deckKey) }
        asked = nil
    }

    /// Somebody else may be next.
    func startOver() { [Self.deckKey, Self.askedKey, Self.metKey].forEach(defaults.removeObject) }

    /// Tapped, maybe from the list hours later. Tapping one from "Try it now" says nothing.
    func tapped(_ line: String?) {
        guard var last = asked, last.line == line, !last.tapped else { return }
        last.tapped = true
        asked = last
        if last.settled { count(["tapped"], for: last) }
    }

    /// They sent one to a pal. One that only their private log knows about stays out of this.
    func went(at now: Date) {
        guard var last = asked, !last.settled, (0...Self.answers).contains(now.timeIntervalSince(last.at)) else { return }
        last.went = true
        asked = last
    }

    /// Counts the last one, once it's had its half an hour.
    func settle(at now: Date) {
        guard telemetry.isOn else { return asked = nil }
        guard var last = asked, !last.settled, now.timeIntervalSince(last.at) >= Self.answers else { return }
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
