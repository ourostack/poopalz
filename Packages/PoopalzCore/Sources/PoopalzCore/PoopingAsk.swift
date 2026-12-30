import Foundation

/// When to ask "pooping?", which the ready-made shortcut lets Poopalz do as somebody opens an app they scroll. Worked out
/// on the phone from the private log: it asks about once a day, around when they usually go, and never just after they've been.
public enum PoopingAsk {
    /// How long after a poo it stays quiet. Before one too, for a poo dated by a clock that runs fast.
    static let quiet: TimeInterval = 4 * 3600
    /// The least time between two asks, so a flight or a late night can't bring two together.
    static let between: TimeInterval = 8 * 3600
    /// After this long it's another day, whatever the date. Somebody who goes at four is asked at ten past, then at ten to.
    static let aDay: TimeInterval = 20 * 3600
    /// When its day begins. Somebody asked just before midnight is still on the same night after it.
    static let dayBegins = 4
    /// How far from a usual time still counts as around it, in minutes. Poos closer together than this are one sitting.
    static let around = 90
    /// How far back "usually" looks, and how many sittings it takes to know.
    static let lookBack: TimeInterval = 30 * 86_400
    static let enough = 5
    /// Until it knows, it waits for the morning.
    static let morning = 6

    /// Whether a notification would drop down over another app. They can be allowed and still only wait in the list.
    public enum DropDown: Sendable { case shows, neverAsked, off, noBanners, inSummary }

    /// Whether first run ends on a page that offers to set it up. Only for an account just made, and only where a ready-made
    /// shortcut brings its automation along. Pings have to work or be there to ask for: anything else means a trip to the phone's
    /// own settings, which first run doesn't send anybody on. `dropDown` is nil until the phone has said.
    public static func offersSetUp(isNew: Bool, hasReadyMade: Bool, dropDown: DropDown?) -> Bool {
        guard isNew, hasReadyMade else { return false }
        return switch dropDown {
        case .shows, .neverAsked, nil: true
        case .off, .noBanners, .inSummary: false
        }
    }

    /// Whether to ask now. `lastAsked` is the last time it did, and `zones` is where the phone's clock has been.
    public static func shouldAsk(at now: Date, log: [GutLogEntry], lastAsked: Date?, zones: [ZoneStay] = [], calendar: Calendar = .current) -> Bool {
        if let lastAsked {
            let gap = abs(now.timeIntervalSince(lastAsked))
            if gap < between || (gap < aDay && day(of: lastAsked, calendar) == day(of: now, calendar)) { return false }
        }
        guard !log.contains(where: { abs(now.timeIntervalSince($0.at)) < quiet }) else { return false }
        // A 🚨 is only a poo once it lands, and then the log says which kind.
        let sittings = sittings(log.filter { $0.type != .warning }.map(\.at).filter { (0...lookBack).contains(now.timeIntervalSince($0)) })
        guard sittings.count >= enough else { return calendar.component(.hour, from: now) >= morning }
        let minute = minuteOfDay(now, calendar)
        return usualTimes(sittings.map { ($0, minuteOfDay($0, ZoneStay.calendar(calendar, at: $0, zones))) }).contains { apart($0, minute) <= around }
    }

    /// When each sitting began. Three poos in half an hour are one.
    private static func sittings(_ poos: [Date]) -> [Date] {
        var (starts, last): ([Date], Date?) = ([], nil)
        for poo in poos.sorted() {
            if last.map({ poo.timeIntervalSince($0) > Double(around) * 60 }) ?? true { starts.append(poo) }
            last = poo
        }
        return starts
    }

    /// The times of day that came round again on another day, so one odd night isn't a habit. With no two alike, all of them.
    private static func usualTimes(_ sittings: [(at: Date, minute: Int)]) -> [Int] {
        let habits = sittings.filter { this in
            sittings.contains { abs($0.at.timeIntervalSince(this.at)) >= 12 * 3600 && apart($0.minute, this.minute) <= around }
        }
        return (habits.isEmpty ? sittings : habits).map(\.minute)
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
        let left = all.dropFirst().prefix { now.timeIntervalSince($0.since) > PoopingAsk.lookBack }.count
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
