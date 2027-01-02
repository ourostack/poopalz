#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// How he greets you, and what else he has to say at the big moments.
extension Show {
    /// What he should know as the curtain goes up.
    public struct Opening: Sendable {
        /// Yours.
        public var name: String
        /// The hour of the day, 0 to 23, and which day it is.
        public var hour: Int, day: Int
        /// You've never logged one, so he says who he is.
        public var isFirst = false
        /// You've no pals yet, so there's no news of any.
        public var isAlone = false
        public var isOffline = false
        /// Something he should ask rather than chat, such as whether you want pings. The buttons for it are on the page.
        public var asks: String?
        /// Something you ought to know, said once he has said hello, and before anybody visits.
        public var adds: String?
        /// Pals who have been, newest first.
        public var visitors: [Visitor] = []

        public init(name: String, hour: Int, day: Int) { (self.name, self.hour, self.day) = (name, hour, day) }

        var part: Part {
            switch hour {
            case 6..<12: .morning
            case 12..<18: .day
            case 18..<22: .evening
            default: .night
            }
        }
    }

    /// Curtain up, with whatever matters most said first.
    public mutating func open(at t: Double, _ o: Opening) {
        today = o.day
        change()
        greet(t, o)
        if let asks = o.asks { ask(from: t + 0.6, asks) }
        if let hint = o.adds { say(from: t + 3.4, hint: hint) }
    }

    private mutating func greet(_ t: Double, _ o: Opening) {
        if o.asks != nil { return enter(at: t, saying: "") }
        if o.isFirst { return enter(at: t, saying: "Hi, \(o.name)! I’m your poo. Give me a spin.", for: 2.5) }
        if o.isOffline { return enter(at: t, saying: "No signal. I’ll hold it. So to speak.", for: 6) }
        // With something to tell you, he has stayed up.
        let isAsleep = o.part == .night && o.visitors.isEmpty && !o.isAlone && o.adds == nil
        enter(at: t, saying: pick("hello.\(o.part)", Lines.hello[o.part] ?? Lines.back), for: isAsleep ? 0 : 2.4, asleep: isAsleep)
        if isAsleep { return }
        guard o.visitors.isEmpty else { return expect(o.visitors, at: t + 2.6) }
        // He changes more often than he talks about it.
        if o.adds == nil, let more = Lines.outfits[outfit]?.say, tells(on: o.day) { add(at: t + 3.4, line: more) }
        if !o.isAlone { add(at: t + 7.4, line: pick("quiet", Lines.quiet)) }
    }

    /// What he says about the first spin of the day, if there's anything special about it. The caller sees to it that it's said once.
    public static func special(on date: Date, in calendar: Calendar = .init(identifier: .gregorian)) -> String? {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return day.year == 2027 && day.month == 1 && day.day == 1 ? Lines.firstOf2027 : nil
    }

    /// Asks, and waits for ``answer(at:_:)``. The buttons are on the page. Asleep, he wakes up first.
    public mutating func ask(at t: Double, _ question: String) {
        self.question = question
        if phase == .asleep, touch(at: t) { return }
        say(at: t, question, for: 60)
    }

    /// He has had his answer.
    public mutating func answer(at t: Double, _ line: String) {
        question = nil
        say(at: t, line, for: 1.5)
        touch(at: t)
    }

    /// Another line was asked for. He has views on some of them.
    public mutating func rolled(at t: Double) {
        touch(at: t)
        if pick("rolled", ["yes", "no"]) == "yes" { say(at: t, pick("dice", Lines.dice)) }
    }

    /// The phone was folded shut on a drop you've just had.
    public mutating func shut(at t: Double) { say(at: t, "Lid down. Nicely done.", for: 3) }

    /// Off it goes. ``sent(at:_:)`` says how that went.
    public mutating func send(at t: Double, toNobody: Bool = false, waits: Bool = false) {
        send(at: t, saying: toNobody ? pick("logged", Lines.logged) : waits ? Lines.waits : "", toNobody: toNobody, waits: waits, isSure: toNobody || waits)
    }

    public enum Ending: Sendable { case arrived, waits, onlyLogged }
    /// How it went, and how long until the loo should come up to catch him.
    public mutating func sent(at t: Double, _ ending: Ending) -> Double {
        sent(at: t, saying: ending == .waits ? Lines.waits : ending == .arrived ? pick("sent", Lines.sent) : pick("logged", Lines.logged), waits: ending == .waits)
    }
}
