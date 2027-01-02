#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// How the device's own clock reads, in the iPhone app's words. Shared code has no time zones on every platform, so it asks the
/// device with the job `Export` describes, each time a page is shown and for each new time on it.
struct DeviceClock {
    /// How far ahead of UTC it is, by the time asked about.
    private var minutes: [Date: Double] = [:]
    private var hasAMAndPM = true
    private var asked: [String: [Date]] = [:]
    private var count = 0
    /// It has answered, or said it can't. Until then, a day could be the wrong one.
    private(set) var isKnown = false

    static func isMine(_ id: String) -> Bool { id.hasPrefix("clock-") }

    mutating func ask(about dates: [Date]) -> Job {
        count += 1
        let id = "clock-\(count)"
        asked[id] = dates
        return Job(id: id, work: .ask(kind: "App.Export", input: .fields(["do": "times", "at": .list(dates.map { .number((Self.seconds($0) * 1000).rounded()) })])))
    }

    mutating func answer(_ id: String, _ outcome: Outcome) {
        guard let dates = asked.removeValue(forKey: id) else { return }
        isKnown = true
        guard case .value(let said, _) = outcome, let all = said["minutes"]?.list?.compactMap(\.number), all.count == dates.count else { return }
        for (date, ahead) in zip(dates, all) { minutes[date] = ahead }
        if let words = said["words"]?.list?.compactMap(\.text), !words.isEmpty { hasAMAndPM = words.contains(where: Self.saysAMOrPM) }
    }

    /// Such as "6:25 AM", "6:25am" or "6:25 a. m.".
    private static func saysAMOrPM(_ words: String) -> Bool {
        words.lowercased().filter { $0 != "." && !$0.isWhitespace }.split { !$0.isLetter }.contains { $0 == "am" || $0 == "pm" }
    }

    /// Notes what another page heard about one time.
    mutating func note(_ ahead: Double, at date: Date) { minutes[date] = ahead }

    /// What it said about this time, or about the last one before it that it was asked about.
    func minutes(at date: Date) -> Double {
        minutes[date] ?? (minutes.filter { $0.key < date }.max { $0.key < $1.key } ?? minutes.min { $0.key < $1.key })?.value ?? 0
    }

    /// Kept within some 30,000 years, as a log may hold any number for a date, and a browser that's asked about one beyond its
    /// calendar answers about none.
    private static func seconds(_ date: Date) -> Double { min(max(date.timeIntervalSince1970, -1e12), 1e12) }

    private func local(_ date: Date) -> Double { Self.seconds(date) + minutes(at: date) * 60 }

    /// Each half hour of the next week, so a page that stays open has the time right on the night the clocks change.
    static func weekAhead(of now: Date) -> [Date] {
        let half = (now.timeIntervalSince1970 / 1800).rounded(.down)
        return [now] + (1...336).map { Date(timeIntervalSince1970: (half + Double($0)) * 1800) }
    }

    /// The day it was, counted from 1 January 1970.
    func day(of date: Date) -> Int { Int((local(date) / 86_400).rounded(.down)) }

    /// The time whose UTC reading is what the device's clock said then, for rules that count with a UTC calendar.
    func asUTC(_ date: Date) -> Date { Date(timeIntervalSince1970: local(date)) }

    func asUTC(_ log: GutLog) -> GutLog {
        GutLog(entries: log.entries.map { entry in
            var entry = entry
            entry.at = asUTC(entry.at)
            return entry
        })
    }

    /// When the day after this one begins.
    func midnight(after date: Date) -> Date {
        let asItIs = date.addingTimeInterval(Double(day(of: date) + 1) * 86_400 - local(date))
        let changed = asItIs.addingTimeInterval((minutes(at: date) - minutes(at: asItIs)) * 60)
        return changed > date ? changed : asItIs
    }

    /// The same time on another day, when the clocks may have changed in between. If they skipped that time, it's as long after the
    /// skip, which is never the day before.
    func days(_ count: Double, from date: Date) -> Date {
        let same = date.addingTimeInterval(count * 86_400)
        let changed = same.addingTimeInterval((minutes(at: date) - minutes(at: same)) * 60)
        return local(changed) == local(date) + count * 86_400 ? changed : max(same, changed)
    }

    /// Such as "6:25 AM", or "06:25" on a clock without them.
    func time(of date: Date) -> String {
        let minute = Int((local(date) / 60).rounded(.down)) - day(of: date) * 1440
        return time(hour: minute / 60, minute: minute % 60)
    }

    func time(hour: Int, minute: Int) -> String {
        let past = minute < 10 ? "0\(minute)" : "\(minute)"
        guard hasAMAndPM else { return "\(hour < 10 ? "0" : "")\(hour):\(past)" }
        return "\((hour + 11) % 12 + 1):\(past) \(hour < 12 ? "AM" : "PM")"
    }

    /// "Today", "Yesterday", then the weekday and date.
    func title(of date: Date, asOf now: Date) -> String {
        let day = day(of: date)
        switch self.day(of: now) - day {
        case 0: return "Today"
        case 1: return "Yesterday"
        default:
            let parts = Self.calendar.dateComponents([.weekday, .month, .day], from: Date(timeIntervalSince1970: Double(day) * 86_400))
            return "\(Self.weekdays[(parts.weekday ?? 1) - 1]), \(Self.months[(parts.month ?? 1) - 1]) \(parts.day ?? 1)"
        }
    }

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}
