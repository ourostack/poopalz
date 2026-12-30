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
    private var nights: [Date] { (10...14).map { june($0, 23, 30) } }

    @Test func firstRunOffersItOnlyWhereItCanWorkStraightAway() {
        func offers(_ dropDown: PoopingAsk.DropDown?) -> Bool { PoopingAsk.offersSetUp(isNew: true, hasReadyMade: true, dropDown: dropDown) }
        #expect(offers(.shows) && offers(.neverAsked) && offers(nil))
        #expect(!offers(.off) && !offers(.noBanners) && !offers(.inSummary))
        #expect(!PoopingAsk.offersSetUp(isNew: false, hasReadyMade: true, dropDown: .shows))
        #expect(!PoopingAsk.offersSetUp(isNew: true, hasReadyMade: false, dropDown: .shows))
    }

    @Test func asksOnceADay() {
        #expect(!asks(june(15, 9), lastAsked: june(15, 7)))
        #expect(!asks(june(15, 23, 59), lastAsked: june(15, 7)))
        #expect(!asks(june(16, 2, 59), after: nights.map { $0 + 3 * 3600 }, lastAsked: june(15, 7)))
        #expect(asks(june(16, 7), lastAsked: june(15, 9)))
        // A date the phone's clock was wrong about doesn't stop it for days.
        #expect(asks(june(15, 9), lastAsked: june(25, 9)))
    }

    @Test func aNightIsOneDay() {
        #expect(!asks(june(16, 0, 5), after: nights, lastAsked: june(15, 23, 55)))
        #expect(asks(june(16, 23, 30), after: nights, lastAsked: june(15, 23, 55)))
        #expect(!asks(june(16, 4, 30), after: nights.map { $0 + 4 * 3600 }, lastAsked: june(15, 23, 55)))
    }

    @Test func aSteadyTimeIsAskedAboutEveryDay() {
        for hour in 0..<24 {
            let usual = (9...13).map { june($0, hour) }
            #expect(asks(june(15, hour) - 600, after: usual, lastAsked: june(14, hour) + 600), "\(hour)")
        }
    }

    @Test func aFlightDoesNotBringTwoAsksTogether() {
        // 00:30 in New York is still the evening before in Los Angeles.
        let asked = june(14, 21, 30)
        #expect(!asks(june(15, 5), lastAsked: asked))
        #expect(asks(june(15, 6), lastAsked: asked))
    }

    @Test func aClockChangeKeepsTheHour() {
        for (month, day) in [(3, 8), (11, 1)] {
            let change = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 8))!
            let before = (1...6).map { calendar.date(byAdding: .day, value: -$0, to: change)! }
            #expect(asks(change, after: before, lastAsked: before[0]))
            #expect(asks(change - 89 * 60, after: before))
            #expect(!asks(change - 91 * 60, after: before))
        }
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
        #expect(asks(june(16, 0, 45), after: nights))
        #expect(!asks(june(16, 1, 1), after: nights))
    }

    @Test func oneOddNightIsNotAHabit() {
        #expect(!asks(june(15, 3), after: mornings + [june(12, 3)]))
        // Two are.
        #expect(asks(june(15, 3), after: mornings + [june(12, 3), june(13, 3, 20)]))
    }

    @Test func oneSittingCountsOnce() {
        // Three in one bad night are neither a habit nor three towards the five.
        let night = [june(12, 3), june(12, 3, 20), june(12, 3, 40)]
        #expect(!asks(june(15, 3), after: mornings + night))
        #expect(asks(june(15, 15), after: Array(mornings.prefix(3)) + night))
    }

    @Test func aWarningIsNotAPoo() {
        let warnings = (10...14).map { GutLogEntry(type: .warning, at: june($0, 3)) }
        #expect(!PoopingAsk.shouldAsk(at: june(15, 3), log: warnings + mornings.map { GutLogEntry(type: .coffee, at: $0) }, lastAsked: nil, calendar: calendar))
        // They've said they're on their way, so there's nothing to ask.
        #expect(!PoopingAsk.shouldAsk(at: june(15, 9), log: [GutLogEntry(type: .warning, at: june(15, 8))], lastAsked: nil, calendar: calendar))
    }

    @Test func eachPooIsReadWhereItHappened() {
        var tokyo = calendar
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        func inTokyo(_ day: Int, _ hour: Int) -> Date { tokyo.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))! }
        let home = (1...10).map { june($0, 8) }, away = (13...17).map { inTokyo($0, 8) }
        var zones = ZoneStay.noting("America/Los_Angeles", at: home[0], in: [])
        zones = ZoneStay.noting("America/Los_Angeles", at: home[5], in: zones)
        zones = ZoneStay.noting("Asia/Tokyo", at: inTokyo(12, 9), in: zones)
        #expect(zones.count == 2)
        let log = (home + away).map { GutLogEntry(type: .coffee, at: $0) }
        #expect(!PoopingAsk.shouldAsk(at: inTokyo(18, 1), log: log, lastAsked: nil, zones: zones, calendar: tokyo))
        #expect(PoopingAsk.shouldAsk(at: inTokyo(18, 8), log: log, lastAsked: nil, zones: zones, calendar: tokyo))
        zones = ZoneStay.noting("America/Los_Angeles", at: june(18, 12), in: zones)
        #expect(!PoopingAsk.shouldAsk(at: june(19, 16), log: log, lastAsked: nil, zones: zones, calendar: calendar))
        #expect(PoopingAsk.shouldAsk(at: june(19, 8), log: log, lastAsked: nil, zones: zones, calendar: calendar))
        // A stay it left over thirty days ago is forgotten.
        #expect(ZoneStay.noting("America/Los_Angeles", at: june(18, 12) + 31 * 86_400, in: zones).map(\.zone) == ["America/Los_Angeles"])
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

    @Test func aPooDatedByAFastClockStillCounts() {
        #expect(!asks(june(15, 9), after: [june(15, 9, 10)]))
        #expect(asks(june(15, 9), after: [june(18, 9)]))
    }
}
