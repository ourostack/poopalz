import Foundation

/// When to ask "pooping?", which the ready-made shortcut lets Poopalz do as somebody opens an app they scroll. Worked out on the
/// phone from the private log and its own last asks: a few times a day, close to when they usually go, and never just after
/// they've been. It eases off by itself when nobody answers.
public struct PoopingAsks: Codable, Equatable, Sendable {
    /// What they picked in Settings.
    public enum HowOften: String, Codable, CaseIterable, Sendable { case upToThree, onceADay, off }

    private struct Ask: Codable, Equatable, Sendable {
        let at: Date
        /// Asked at a time they've only gone now and then.
        var nowAndThen = false
        var tapped = false
    }

    public var howOften: HowOften = .upToThree
    private var asks: [Ask] = []
    /// When they last opened Poopalz, and whether "New phone, who poo?" has come since.
    private var opened: Date?
    private var saidAway = false
    /// It has said that it only asks once a week now.
    private var saidWeekly = false
    /// The shortcut has run here, so it's set up.
    public private(set) var hasRun = false

    /// `lastAsked` is from before it kept more than that.
    public init(lastAsked: Date? = nil) { (asks, hasRun) = (lastAsked.map { [Ask(at: $0)] } ?? [], lastAsked != nil) }

    /// How long after a poo it stays quiet. Before one too, for a poo dated by a clock that runs fast.
    private static let quiet: TimeInterval = 4 * 3600
    /// The least time between two asks.
    private static let between: TimeInterval = 30 * 60
    /// How soon a poo has to follow to count as an answer.
    public static let answers: TimeInterval = 30 * 60
    /// How far from a time of day still counts as near it, in minutes.
    private static let near = 45
    /// Poos closer together than this are one sitting, in minutes.
    private static let oneSitting = 90
    /// How far back "usually" looks, and how many sittings it takes to know.
    static let lookBack: TimeInterval = 30 * 86_400
    private static let enough = 5
    /// How many unanswered in a row before it asks once a day, and then once a week.
    private static let tired = 10, worn = 30
    /// A little under a week, so somebody who scrolls at the same time each day is asked on the same day of the week.
    private static let aWeek: TimeInterval = 7 * 86_400 - 2 * 3600
    private static let away: TimeInterval = 7 * 86_400
    /// More than easing off ever looks back at.
    private static let kept = 40
    /// When its day begins. Somebody asked just before midnight is still on the same night after it.
    private static let dayBegins = 4
    /// Until it knows them, it waits for the morning.
    private static let morning = 6
    /// The hours for a time they've only gone now and then.
    private static let daytime = 9..<23

    /// Why it isn't asking, so Settings can say.
    public enum Quiet: Equatable, Sendable {
        case off
        /// It has had its asks for today, the last one `at`. `easedOff` when that's one because nobody has answered for a while.
        case askedToday(times: Int, at: Date, until: Date, easedOff: Bool)
        case onceAWeek(until: Date)
        case went(at: Date, until: Date)
        /// The same after a 🚨.
        case warned(at: Date, until: Date)
        case justAsked(at: Date, until: Date)
        /// It doesn't know their times yet, and it's the middle of the night.
        case early(until: Date)
        case notTheirTime
    }

    public enum Verdict: Equatable, Sendable {
        case ask(nowAndThen: Bool)
        case quiet(Quiet)
    }

    /// Whether to ask now. `zones` is where the phone's clock has been.
    public func verdict(at now: Date, log: [GutLogEntry], zones: [ZoneStay] = [], calendar: Calendar = .current) -> Verdict {
        guard howOften != .off else { return .quiet(.off) }
        let unanswered = unanswered(log)
        if unanswered >= Self.worn, let last = asks.last?.at, abs(now.timeIntervalSince(last)) < Self.aWeek {
            return .quiet(.onceAWeek(until: last + Self.aWeek))
        }
        let isOnce = howOften == .onceADay || unanswered >= Self.tired
        let today = asks.filter { isToday($0.at, now, isOnce: isOnce, calendar) }
        if let last = today.last?.at, today.count >= (isOnce ? 1 : 3) {
            return .quiet(.askedToday(times: today.count, at: last, until: Self.nextAsk(after: last, now, isOnce: isOnce, calendar), easedOff: howOften != .onceADay && isOnce))
        }

        let poo = log.filter { abs(now.timeIntervalSince($0.at)) < Self.quiet }.max { $0.at < $1.at }
        let ask = asks.last.flatMap { abs(now.timeIntervalSince($0.at)) < Self.between ? $0.at : nil }
        if let poo {
            let until = poo.at + Self.quiet
            return .quiet(poo.type == .warning ? .warned(at: poo.at, until: until) : .went(at: poo.at, until: until))
        }
        if let ask { return .quiet(.justAsked(at: ask, until: ask + Self.between)) }

        // A 🚨 is only a poo once it lands, and then the log says which kind.
        let poos = log.filter { $0.type != .warning }.map(\.at)
        let sittings = Self.sittings(poos.filter { (0...Self.lookBack).contains(now.timeIntervalSince($0)) })
        let hour = calendar.component(.hour, from: now)
        guard sittings.count >= Self.enough else {
            guard hour < Self.morning else { return .ask(nowAndThen: false) }
            return .quiet(.early(until: calendar.date(bySettingHour: Self.morning, minute: 0, second: 0, of: now) ?? now))
        }
        let minute = Self.minuteOfDay(now, calendar)
        let close = sittings.filter { Self.apart(Self.minuteOfDay($0, ZoneStay.calendar(calendar, at: $0, zones)), minute) <= Self.near }.count
        // At least two, and a fifth of them all.
        if close >= 2, close * 5 >= sittings.count { return .ask(nowAndThen: false) }
        let day = Self.day(of: now, calendar)
        guard close > 0, Self.daytime.contains(hour), !today.contains(where: \.nowAndThen), !poos.contains(where: { Self.day(of: $0, calendar) == day }) else { return .quiet(.notTheirTime) }
        return .ask(nowAndThen: true)
    }

    /// With one a day, somebody who goes at four is asked at ten past and then at ten to. A flight or a late night doesn't bring
    /// two together.
    private func isToday(_ ask: Date, _ now: Date, isOnce: Bool, _ calendar: Calendar) -> Bool {
        let (gap, sameDay) = (abs(now.timeIntervalSince(ask)), Self.day(of: ask, calendar) == Self.day(of: now, calendar))
        return isOnce ? gap < 8 * 3600 || (gap < 20 * 3600 && sameDay) : sameDay
    }

    /// When `isToday` stops counting `last`.
    private static func nextAsk(after last: Date, _ now: Date, isOnce: Bool, _ calendar: Calendar) -> Date {
        func nextDay(_ date: Date) -> Date {
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: day(of: date, calendar)) ?? date
            return calendar.date(bySettingHour: dayBegins, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
        return isOnce ? max(last + 8 * 3600, min(last + 20 * 3600, nextDay(last))) : nextDay(now)
    }

    // MARK: What came of them

    /// How many of the last asks in a row nobody tapped, with no poo in the half hour after. Adding that poo later still counts.
    private func unanswered(_ log: [GutLogEntry]) -> Int {
        asks.reversed().prefix { ask in !ask.tapped && !log.contains { (0...Self.answers).contains($0.at.timeIntervalSince(ask.at)) } }.count
    }

    /// Something to say that goes with this moment only.
    public enum Moment: Sendable { case any, away, easingOff }

    public func moment(at now: Date, log: [GutLogEntry]) -> Moment {
        if unanswered(log) >= Self.worn, !saidWeekly { return .easingOff }
        if let opened, !saidAway, now.timeIntervalSince(opened) >= Self.away { return .away }
        return .any
    }

    /// It said so, and once is enough.
    public mutating func said(_ moment: Moment) {
        switch moment {
        case .any: break
        case .away: saidAway = true
        case .easingOff: saidWeekly = true
        }
    }

    public mutating func asked(at now: Date, nowAndThen: Bool, log: [GutLogEntry]) {
        if unanswered(log) < Self.worn { saidWeekly = false }
        asks = (asks + [Ask(at: now, nowAndThen: nowAndThen)]).suffix(Self.kept)
        // Nobody knows when they last opened it, so their week starts now.
        if opened == nil { opened = now }
    }

    /// That ask doesn't count after all.
    public mutating func takeBack(_ at: Date) { asks.removeAll { Self.isSame($0.at, at) } }

    public mutating func tapped(_ at: Date) { for i in asks.indices where Self.isSame(asks[i].at, at) { asks[i].tapped = true } }

    public mutating func ran() { hasRun = true }

    public mutating func openedPoopalz(at now: Date) { (opened, saidAway) = (now, false) }

    private static func isSame(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 1 }

    // MARK: Times of day

    /// When each sitting began. Three poos in half an hour are one.
    private static func sittings(_ poos: [Date]) -> [Date] {
        var (starts, last): ([Date], Date?) = ([], nil)
        for poo in poos.sorted() {
            if last.map({ poo.timeIntervalSince($0) > Double(oneSitting) * 60 }) ?? true { starts.append(poo) }
            last = poo
        }
        return starts
    }

    private static func day(of date: Date, _ calendar: Calendar) -> Date {
        let midnight = calendar.startOfDay(for: date)
        guard calendar.component(.hour, from: date) < dayBegins else { return midnight }
        return calendar.date(byAdding: .day, value: -1, to: midnight) ?? midnight
    }

    private static func minuteOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// Minutes between two times of day, the short way round midnight.
    private static func apart(_ a: Int, _ b: Int) -> Int {
        let gap = abs(a - b)
        return min(gap, 1440 - gap)
    }
}

/// A time zone the phone was in, and since when. Eight in the morning in Tokyo is the middle of the afternoon in Los
/// Angeles, so a poo's time of day is read where it happened. Kept on the phone.
public struct ZoneStay: Codable, Equatable, Sendable {
    public let zone: String
    public let since: Date

    public init(zone: String, since: Date) { (self.zone, self.since) = (zone, since) }

    /// `stays` with where the phone is now, without the ones it left too long ago to matter.
    public static func noting(_ zone: String, at now: Date, in stays: [ZoneStay]) -> [ZoneStay] {
        let all = stays.last?.zone == zone ? stays : stays + [ZoneStay(zone: zone, since: now)]
        let left = all.dropFirst().prefix { now.timeIntervalSince($0.since) > PoopingAsks.lookBack }.count
        return Array(all.dropFirst(left))
    }

    /// Anything from before the first stay is read there, as that's the best guess.
    static func calendar(_ calendar: Calendar, at date: Date, _ stays: [ZoneStay]) -> Calendar {
        guard let stay = stays.last(where: { $0.since <= date }) ?? stays.first, let zone = TimeZone(identifier: stay.zone) else { return calendar }
        var there = calendar
        there.timeZone = zone
        return there
    }
}
