import Foundation
import PoopalzCore
import Testing
@testable import Poopalz

/// The private log as a list: a day to a heading, newest first.
struct LogDayTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test func anEmptyLogHasNoDays() {
        #expect(LogDay.days(of: [], calendar: calendar).isEmpty)
    }

    @Test func daysAndTheirDropsRunNewestFirst() {
        let entries = [
            GutLogEntry(type: .goodOl, at: at(20, 8)),
            GutLogEntry(type: .coffee, at: at(22, 7)),
            GutLogEntry(type: .perfect, at: at(22, 19)),
            GutLogEntry(type: .pizza, at: at(21, 23)),
        ]
        let days = LogDay.days(of: entries, calendar: calendar)
        #expect(days.map(\.day) == [at(22, 0), at(21, 0), at(20, 0)])
        #expect(days[0].entries.map(\.type) == [.perfect, .coffee])
        #expect(days[1].entries.map(\.type) == [.pizza])
    }

    @Test func aDropJustBeforeMidnightStaysOnItsOwnDay() {
        let late = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 59))!
        let early = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 0, minute: 1))!
        let days = LogDay.days(of: [GutLogEntry(type: .goodOl, at: late), GutLogEntry(type: .goodOl, at: early)], calendar: calendar)
        #expect(days.count == 2)
    }

    @Test func todayAndYesterdayAreNamed() {
        let now = at(22, 15)
        #expect(LogDay(day: at(22, 0), entries: []).title(asOf: now, calendar: calendar) == "Today")
        #expect(LogDay(day: at(21, 0), entries: []).title(asOf: now, calendar: calendar) == "Yesterday")
    }

    @Test func olderDaysSayTheWeekdayAndDate() {
        let title = LogDay(day: at(19, 0), entries: []).title(asOf: at(22, 15), calendar: calendar)
        #expect(title.contains("Saturday"))
        #expect(title.contains("19"))
    }

    @Test func theLinkCountsTheDrops() {
        #expect(LogDay.linkTitle(count: 1) == "See your 1 drop")
        #expect(LogDay.linkTitle(count: 42) == "See all 42 drops")
    }
}
