import Foundation
import PoopalzCore
import Testing

struct PoopingAskTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    /// June 2026, clear of any clock change.
    private func june(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func asks(_ now: Date, after poos: [Date] = [], lastAsked: Date? = nil) -> Bool {
        PoopingAsk.shouldAsk(at: now, log: poos.map { GutLogEntry(type: .coffee, at: $0) }, lastAsked: lastAsked, calendar: calendar)
    }

    /// Five mornings at eight.
    private var mornings: [Date] { (10...14).map { june($0, 8) } }

    @Test func asksOnceADay() {
        #expect(!asks(june(15, 9), lastAsked: june(15, 7)))
        #expect(!asks(june(15, 23, 59), lastAsked: june(15, 7)))
        #expect(asks(june(16, 6), lastAsked: june(15, 23, 59)))
    }

    @Test func staysQuietForFourHoursAfterAPoo() {
        #expect(!asks(june(15, 11, 59), after: [june(15, 8)]))
        #expect(asks(june(15, 12), after: [june(15, 8)]))
        // However usual the time is.
        #expect(!asks(june(15, 8), after: mornings + [june(15, 5)]))
    }

    @Test func beforeItKnowsYouItWaitsForSixInTheMorning() {
        #expect(!asks(june(15, 5, 59)))
        #expect(asks(june(15, 6)))
        #expect(asks(june(15, 22), after: Array(mornings.prefix(4))))
    }

    @Test func onceItKnowsYouItAsksWithinNinetyMinutesOfAUsualTime() {
        #expect(!asks(june(15, 6, 29), after: mornings))
        #expect(asks(june(15, 6, 30), after: mornings))
        #expect(asks(june(15, 9, 30), after: mornings))
        #expect(!asks(june(15, 9, 31), after: mornings))
    }

    @Test func aUsualTimeCrossesMidnight() {
        let nights = (10...14).map { june($0, 23, 30) }
        #expect(asks(june(16, 0, 45), after: nights))
        #expect(!asks(june(16, 1, 1), after: nights))
    }

    @Test func oneOddNightIsNotAHabit() {
        #expect(!asks(june(15, 3), after: mornings + [june(12, 3)]))
        // Two are.
        #expect(asks(june(15, 3), after: mornings + [june(12, 3), june(13, 3, 20)]))
    }

    @Test func whenNoTwoAreAlikeEachTimeCounts() {
        let scattered = [june(10, 1), june(11, 6), june(12, 11), june(13, 16), june(14, 20)]
        #expect(asks(june(15, 16), after: scattered))
        #expect(!asks(june(15, 13, 30), after: scattered))
    }

    @Test func forgetsWhatIsOverThirtyDaysOld() {
        let may = (1...5).map { june($0, 8) }
        // Nothing recent to go by, so any time after six will do.
        #expect(asks(calendar.date(byAdding: .day, value: 40, to: june(5, 15))!, after: may))
    }

    @Test func aPooFromAPhoneWithAFastClockDoesNotSilenceIt() {
        #expect(asks(june(15, 9), after: [june(15, 10)]))
    }
}
