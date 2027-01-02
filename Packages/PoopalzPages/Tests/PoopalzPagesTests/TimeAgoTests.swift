import Foundation
import Testing
@testable import PoopalzPages

@Suite struct TimeAgoTests {
    static let zones = ["America/Los_Angeles", "Europe/London", "Asia/Kolkata", "Pacific/Auckland"]

    @Test(arguments: [
        ("2026-12-28T11:00", "2026-12-28T12:30", "2 hours ago"),
        ("2026-12-28T11:00", "2026-12-29T10:30", "yesterday"),
        ("2026-12-28T11:00", "2026-12-30T10:00", "2 days ago"),
        ("2026-12-20T11:00", "2026-12-27T11:00", "last week"),
        ("2026-12-28T11:00", "2026-12-28T10:58", "just now"),
    ])
    func saysIt(then: String, now: String, words: String) throws {
        let calendar = try calendar("America/Los_Angeles")
        #expect(timeAgo(try date(then, calendar), now: try date(now, calendar), calendar: calendar) == words)
    }

    /// The same words as the iPhone app's timeAgo, which asks Apple's formatter.
    @Test(arguments: zones)
    func saysWhatTheIPhoneSays(zone: String) throws {
        let calendar = try calendar(zone)
        let minute = 60.0, hour = 3600.0, day = 86_400.0
        let ages = Array(stride(from: -2 * minute, to: 3 * day, by: 5 * minute)) + stride(from: 0, to: 2 * hour, by: 20)
            + stride(from: 3 * day, to: 800 * day, by: 7 * hour)
        // Beside a clock change each way, a leap day, a month's end and a year's.
        for start in ["2026-03-07T23:40", "2026-10-31T12:10", "2026-04-04T09:00", "2028-02-28T18:30", "2026-01-31T08:00", "2026-12-28T11:00"] {
            let then = try date(start, calendar)
            var wrong: [String] = []
            for age in ages {
                let now = then.addingTimeInterval(age)
                for isBrief in [false, true] {
                    let ours = timeAgo(then, now: now, calendar: calendar, isBrief: isBrief), apples = iPhones(then, now: now, calendar: calendar, isBrief: isBrief)
                    if ours != apples { wrong.append("\(age / hour) hours: \(ours), not \(apples)") }
                }
            }
            #expect(wrong.isEmpty, "\(start): \(wrong.count) differ, such as \(wrong.prefix(5))")
        }
    }

    private func iPhones(_ date: Date, now: Date, calendar: Calendar, isBrief: Bool = false) -> String {
        let minutes = ((now.timeIntervalSince(date) + 0.5) / 60).rounded(.down)
        guard minutes >= 1 else { return "just now" }
        let style = Date.AnchoredRelativeFormatStyle(anchor: date, presentation: .named, unitsStyle: isBrief ? .narrow : .wide, locale: Locale(identifier: "en_US"), calendar: calendar)
        return style.format(date.addingTimeInterval(minutes * 60))
    }

    private func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    private func date(_ text: String, _ calendar: Calendar) throws -> Date {
        let n = text.split { "-T:".contains($0) }.compactMap { Int($0) }
        return try #require(calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4])))
    }
}
