#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// "When was it?": the time by the device's clock, and the buttons that change it until core has a part that picks one. The page
/// keeps the time. It returns the job each `ask` gives, and passes on the answers.
struct WhenButtons {
    private static let steps: [(id: String, label: Prop, minutes: Double)] = [
        ("day-back", "Day before", -1440), ("day-on", "Day after", 1440),
        ("hour-back", "1 hour earlier", -60), ("hour-on", "1 hour later", 60),
        ("five-back", "5 min earlier", -5), ("five-on", "5 min later", 5),
    ]

    /// What the ids start with.
    let id: String
    private(set) var clock = DeviceClock()
    /// The last change's question to the clock. What to say waits for it, so it's what the page shows.
    private var changed: String?
    private var say: String?

    init(_ id: String) { self.id = id }

    /// Where the button with this id goes from a time. Nil when it's none of these.
    func time(after button: String, from at: Date, now: Date) -> Date? {
        guard let step = Self.steps.first(where: { "\(id)-\($0.id)" == button }) else { return nil }
        return min(abs(step.minutes) == 1440 ? clock.days(step.minutes / 1440, from: at) : at.addingTimeInterval(step.minutes * 60), now)
    }

    /// It asks about where each button would go too, as a day is longer or shorter when the clocks change. Three days each way, for
    /// taps that come faster than the answers.
    mutating func ask(about at: Date, isNew: Bool = false, now: Date) -> Job {
        let job = clock.ask(about: (-3...3).flatMap { day in [-60, -5, 0, 5, 60].map { at.addingTimeInterval(Double(day * 1440 + $0) * 60) } } + DeviceClock.weekAhead(of: now))
        if isNew { changed = job.id }
        return job
    }

    mutating func answer(_ id: String, _ outcome: Outcome, at: Date, now: Date) {
        clock.answer(id, outcome)
        if id == changed { (changed, say) = (nil, words(at, now: now)) }
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    func words(_ at: Date, now: Date) -> String { "\(clock.title(of: at, asOf: now)), \(clock.time(of: at))" }

    func buttons(at: Date, now: Date) -> [Node] {
        let isNow = now.timeIntervalSince(at) < 60
        return stride(from: 0, to: Self.steps.count, by: 2).map { first in
            Node("Stack", "\(id)-\(Self.steps[first].id)-row", ["direction": "horizontal", "gap": "small"], Self.steps[first...first + 1].map {
                Node("Screen.Button", "\(id)-\($0.id)", ["label": $0.label, "variant": "outline", "size": "sm", "disabled": .flag($0.minutes > 0 && isNow)])
            })
        }
    }
}
