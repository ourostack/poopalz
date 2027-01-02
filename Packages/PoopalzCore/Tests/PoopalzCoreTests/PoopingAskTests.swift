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

    private func poos(_ dates: [Date]) -> [GutLogEntry] { dates.map { GutLogEntry(type: .coffee, at: $0) } }

    private func asks(_ now: Date, after dates: [Date] = [], _ asked: PoopingAsks = PoopingAsks()) -> Bool {
        if case .ask = asked.verdict(at: now, log: poos(dates), calendar: calendar) { true } else { false }
    }

    private func why(_ now: Date, after dates: [Date] = [], _ asked: PoopingAsks = PoopingAsks()) -> PoopingAsks.Quiet? {
        if case .quiet(let why) = asked.verdict(at: now, log: poos(dates), calendar: calendar) { why } else { nil }
    }

    private func asked(_ dates: [Date], _ howOften: PoopingAsks.HowOften = .upToThree, nowAndThen: Bool = false) -> PoopingAsks {
        var asked = PoopingAsks()
        asked.howOften = howOften
        for date in dates { asked.asked(at: date, nowAndThen: nowAndThen, log: []) }
        return asked
    }

    /// Five mornings at eight.
    private var mornings: [Date] { (10...14).map { june($0, 8) } }
    private var nights: [Date] { (10...14).map { june($0, 23, 30) } }

    @Test func firstRunOffersItOnlyWhereItCanWorkStraightAway() {
        func offers(_ dropDown: PingsDropDown) -> Bool { dropDown.offersPooping(isNew: true, hasReadyMade: true) }
        #expect(offers(.shows) && offers(.neverAsked))
        #expect(!offers(.off) && !offers(.noBanners) && !offers(.inSummary))
        #expect(!PingsDropDown.shows.offersPooping(isNew: false, hasReadyMade: true))
        #expect(!PingsDropDown.shows.offersPooping(isNew: true, hasReadyMade: false))
    }

    @Test func asksUpToThreeTimesADayHalfAnHourApart() {
        var asked = asked([june(15, 7)])
        #expect(why(june(15, 7, 29), asked) == .justAsked(at: june(15, 7), until: june(15, 7, 30)))
        #expect(asks(june(15, 7, 30), asked))
        asked.asked(at: june(15, 7, 30), nowAndThen: false, log: [])
        #expect(asks(june(15, 23, 59), asked))
        asked.asked(at: june(15, 23, 50), nowAndThen: false, log: [])
        // Three in the morning is still that night.
        #expect(why(june(16, 3, 59), after: nights.map { $0 + 4 * 3600 }, asked) == .askedToday(times: 3, at: june(15, 23, 50), until: june(16, 4), easedOff: false))
        #expect(asks(june(16, 4), after: nights.map { $0 + 4 * 3600 }, asked))
        // A date the phone's clock was wrong about doesn't stop it for days.
        #expect(asks(june(15, 9), self.asked([june(25, 9)])))
    }

    @Test func onceADayAndOffAreKept() {
        #expect(why(june(15, 9), asked([june(15, 7)], .onceADay)) == .askedToday(times: 1, at: june(15, 7), until: june(16, 3), easedOff: false))
        #expect(asks(june(16, 7), asked([june(15, 9)], .onceADay)))
        #expect(why(june(15, 9), asked([], .off)) == .off)
        // Near midnight it's one night.
        #expect(why(june(16, 6), after: nights, asked([june(15, 23, 55)], .onceADay)) == .askedToday(times: 1, at: june(15, 23, 55), until: june(16, 7, 55), easedOff: false))
        #expect(asks(june(16, 23, 30), after: nights, asked([june(15, 23, 55)], .onceADay)))
    }

    @Test func aSteadyTimeIsAskedAboutEveryDay() {
        for hour in 0..<24 {
            let usual = (9...13).map { june($0, hour) }
            #expect(asks(june(15, hour) - 600, after: usual, asked([june(14, hour) + 600], .onceADay)), "\(hour)")
        }
    }

    @Test func aFlightDoesNotBringTwoAsksTogether() {
        // 00:30 in New York is still the evening before in Los Angeles.
        let asked = asked([june(14, 23, 30)], .onceADay)
        #expect(!asks(june(15, 7), asked))
        #expect(asks(june(15, 7, 30), asked))
    }

    @Test func easesOffWhenNobodyAnswersAndComesBackAtOnce() throws {
        // One a day, so the days before don't matter.
        let days = (0..<30).map { june(1, 12) + Double($0) * 86_400 }
        let (nine, ten, thirty) = (asked(Array(days.prefix(9))), asked(Array(days.prefix(10))), asked(days))
        #expect(asks(days[8] + 3600, nine))
        #expect(why(days[9] + 3600, ten) == .askedToday(times: 1, at: days[9], until: june(11, 4), easedOff: true))
        #expect(asks(days[10], ten))
        let last = days[29]
        #expect(why(last + 5 * 86_400, thirty) == .onceAWeek(until: last + 7 * 86_400 - 7200))
        #expect(asks(last + 7 * 86_400, thirty))

        // A tap, maybe days later.
        var tapped = thirty
        tapped.tapped(last)
        #expect(asks(last + 3600, tapped))
        // Tapping an older one helps only as far as it goes.
        var older = ten
        older.tapped(days[4])
        #expect(asks(days[9] + 3600, older))
        // A poo in the half hour after is an answer, whenever they add it.
        #expect(asks(last + 5 * 3600, after: [last + 30 * 60], thirty))
        #expect(!asks(last + 5 * 3600, after: [last + 31 * 60], thirty))
        #expect(!asks(last + 5 * 3600, after: [last - 60], thirty))

        let saved = try JSONDecoder().decode(PoopingAsks.self, from: JSONEncoder().encode(tapped))
        #expect(saved == tapped)
    }

    @Test func saysOnceThatItEasedOff() {
        let days = (0..<30).map { june(1, 12) + Double($0) * 86_400 }
        var asked = asked(days)
        #expect(self.asked(Array(days.prefix(29))).moment(at: days[28] + 3600, log: []) != .easingOff)
        func ask(_ at: Date) {
            asked.asked(at: at, nowAndThen: false, log: [])
        }
        #expect(asked.moment(at: days[29] + 7 * 86_400, log: []) == .easingOff)
        ask(days[29] + 7 * 86_400)
        asked.said(.easingOff)
        for week in 2...60 {
            #expect(asked.moment(at: days[29] + Double(week * 7) * 86_400, log: []) != .easingOff)
            ask(days[29] + Double(week * 7) * 86_400)
        }
        // Answered, and then ignored again.
        asked.tapped(days[29] + 420 * 86_400)
        for day in 0..<30 { ask(days[29] + Double(421 + day) * 86_400) }
        #expect(asked.moment(at: days[29] + 460 * 86_400, log: []) == .easingOff)
    }

    @Test func aWeekWithoutPoopalzIsNoticedOnce() {
        var asked = PoopingAsks()
        #expect(asked.moment(at: june(1, 12), log: []) == .any)
        asked.openedPoopalz(at: june(1, 12))
        #expect(asked.moment(at: june(8, 11), log: []) == .any)
        #expect(asked.moment(at: june(8, 12), log: []) == .away)
        asked.said(.away)
        #expect(asked.moment(at: june(9, 12), log: []) == .any)
        asked.openedPoopalz(at: june(10, 12))
        #expect(asked.moment(at: june(17, 12), log: []) == .away)
    }

    @Test func anAskThatIsTakenBackIsFree() {
        var asked = asked([june(15, 7), june(15, 8), june(15, 9)])
        #expect(!asks(june(15, 12), asked))
        asked.takeBack(june(15, 9))
        #expect(asks(june(15, 12), asked))
    }

    @Test func theLastAskFromBeforeStillCounts() {
        let asked = PoopingAsks(lastAsked: june(15, 8))
        #expect(!asks(june(15, 8, 20), asked))
        #expect(asks(june(15, 8, 30), asked))
    }

    @Test func aClockChangeKeepsTheHour() {
        for (month, day) in [(3, 8), (11, 1)] {
            let change = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 8))!
            let before = (1...6).map { calendar.date(byAdding: .day, value: -$0, to: change)! }
            #expect(asks(change, after: before, asked([before[0]], .onceADay)))
            #expect(asks(change - 45 * 60, after: before))
            #expect(!asks(change - 46 * 60, after: before))
        }
    }

    @Test func staysQuietForFourHoursAfterAPoo() {
        #expect(why(june(15, 11, 59), after: [june(15, 8)]) == .went(at: june(15, 8), until: june(15, 12)))
        #expect(asks(june(15, 12), after: [june(15, 8)]))
        // However usual the time is.
        #expect(!asks(june(15, 8), after: mornings + [june(15, 5)]))
    }

    @Test func beforeItKnowsYouItWaitsForSixInTheMorning() {
        #expect(why(june(15, 5, 59)) == .early(until: june(15, 6)))
        #expect(asks(june(15, 6)))
        #expect(asks(june(15, 22), after: Array(mornings.prefix(4))))
    }

    @Test func onceItKnowsYouItAsksWithinFortyFiveMinutesOfAUsualTime() {
        #expect(why(june(15, 7, 14), after: mornings) == .notTheirTime)
        #expect(asks(june(15, 7, 15), after: mornings))
        #expect(asks(june(15, 8, 45), after: mornings))
        #expect(!asks(june(15, 8, 46), after: mornings))
    }

    @Test func aUsualTimeCrossesMidnight() {
        #expect(asks(june(16, 0, 15), after: nights))
        #expect(!asks(june(16, 0, 16), after: nights))
    }

    @Test func aUsualTimeIsAFifthOfThemAndAtLeastTwo() {
        let eight = (6...13).map { june($0, 8) }, two = [june(12, 3), june(13, 3, 20)]
        #expect(asks(june(15, 3), after: eight + two))
        #expect(!asks(june(15, 3), after: eight + [june(5, 8)] + two))
        #expect(!asks(june(15, 3), after: Array(mornings.prefix(4)) + [june(12, 3)]))
    }

    /// One of the day's asks can come at a time they've gone just once, by day, if they haven't been yet.
    @Test func aNowAndThenTimeIsAskedAboutOnceADay() {
        let usual = mornings + [june(12, 15), june(13, 23, 15), june(11, 9)]
        func verdict(_ now: Date, _ log: [Date], _ asked: PoopingAsks = PoopingAsks()) -> PoopingAsks.Verdict { asked.verdict(at: now, log: poos(log), calendar: calendar) }
        #expect(verdict(june(15, 15, 45), usual) == .ask(nowAndThen: true))
        #expect(verdict(june(15, 15, 46), usual) == .quiet(.notTheirTime))
        #expect(verdict(june(15, 15), usual + [june(15, 8)]) == .quiet(.notTheirTime), "been today")
        #expect(verdict(june(15, 15), usual, asked([june(15, 10)], nowAndThen: true)) == .quiet(.notTheirTime))
        #expect(verdict(june(15, 15), usual, asked([june(15, 8)])) == .ask(nowAndThen: true))
        #expect(verdict(june(15, 15), usual, asked([june(14, 15)], nowAndThen: true)) == .ask(nowAndThen: true))
        #expect(verdict(june(15, 22, 59), usual) == .ask(nowAndThen: true))
        #expect(verdict(june(15, 23), usual) == .quiet(.notTheirTime))
    }

    @Test func oneSittingCountsOnce() {
        // Three in one bad night are neither a habit nor three towards the five.
        let night = [june(12, 3), june(12, 3, 20), june(12, 3, 40)]
        #expect(!asks(june(15, 3), after: mornings + night))
        #expect(asks(june(15, 13), after: Array(mornings.prefix(3)) + night))
    }

    @Test func aWarningIsNotAPoo() {
        let warnings = (10...14).map { GutLogEntry(type: .warning, at: june($0, 3)) }
        #expect(PoopingAsks().verdict(at: june(15, 3), log: warnings + poos(mornings), calendar: calendar) == .quiet(.notTheirTime))
        // They've said they're on their way, so there's nothing to ask.
        #expect(PoopingAsks().verdict(at: june(15, 9), log: [GutLogEntry(type: .warning, at: june(15, 8))], calendar: calendar) == .quiet(.warned(at: june(15, 8), until: june(15, 12))))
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
        func asks(_ now: Date, _ calendar: Calendar) -> Bool { PoopingAsks().verdict(at: now, log: poos(home + away), zones: zones, calendar: calendar) == .ask(nowAndThen: false) }
        #expect(!asks(inTokyo(18, 1), tokyo))
        #expect(asks(inTokyo(18, 8), tokyo))
        zones = ZoneStay.noting("America/Los_Angeles", at: june(18, 12), in: zones)
        #expect(!asks(june(19, 16), calendar))
        #expect(asks(june(19, 8), calendar))
        // A stay it left over thirty days ago is forgotten.
        #expect(ZoneStay.noting("America/Los_Angeles", at: june(18, 12) + 31 * 86_400, in: zones).map(\.zone) == ["America/Los_Angeles"])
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
