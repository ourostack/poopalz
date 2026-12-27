import Foundation
import Testing
@testable import PoopalzCore

@Suite struct ReviewTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        (calendar.timeZone, calendar.locale) = (TimeZone(identifier: "UTC")!, Locale(identifier: "en_GB"))
        return calendar
    }()

    private func day(_ text: String) -> Date { ISO8601Format.parse("\(text):00:00.000Z")! }

    @Test func showsTheYearAroundNewYearAndLastMonthOtherwise() {
        let log = GutLog(entries: ["2026-12-01T08", "2026-12-02T08", "2026-12-03T08", "2026-12-05T21", "2026-12-06T08", "2027-01-01T00", "2027-01-02T09", "2027-01-03T09", "2027-01-04T09", "2027-01-05T09"].map { GutLogEntry(type: .goodOl, at: day($0)) })
        func due(_ now: String) -> String? { Review.due(log, asOf: day(now), calendar: calendar).map { "\($0.name) \($0.count)" } }
        #expect(due("2026-12-09T12") == nil)
        #expect(due("2026-12-14T12") == nil)
        #expect(due("2026-12-15T12") == "2026 5")
        #expect(due("2027-01-31T12") == "2026 5")
        #expect(due("2027-02-10T12") == "January 5")
        #expect(due("2027-02-11T12") == nil)
        #expect(due("2027-03-01T12") == nil, "Nothing in February")
    }

    @Test func countsWhatItSays() throws {
        var entries = ["01T08", "02T08", "03T08", "05T21", "06T08"].enumerated().map { GutLogEntry(type: $0 < 3 ? .pizza : .goodOl, at: day("2026-12-\($1)")) }
        entries[0].spot = [51.51, -0.13]
        entries[1].spot = [51.51, -0.13]
        entries[2].spot = [48.86, 2.35]
        entries.append(GutLogEntry(type: .warning, at: day("2026-12-04T08")))
        let review = try #require(Review.due(GutLog(entries: entries), asOf: day("2026-12-20T12"), calendar: calendar))
        #expect((review.count, review.favourite, review.favouriteCount) == (5, .pizza, 3))
        #expect((review.hour, review.run) == (8, 3))
        #expect(review.spots.map(\.count) == [2, 1])
        #expect(review.weight.contains("slice of bread"))
    }

    @Test func twoEndsOfOneCityAreOnePlace() throws {
        func places(_ spots: [[Double]]) throws -> [String] {
            let entries = spots.enumerated().map { index, spot in
                var entry = GutLogEntry(type: .pizza, at: day("2026-12-0\(index + 1)T08"))
                entry.spot = spot
                return entry
            }
            return try #require(Review.due(GutLog(entries: entries), asOf: day("2026-12-20T12"), calendar: calendar)).spots.map { "\($0.id) \($0.count)" }
        }
        let (home, work, paris) = ([51.51, -0.13], [51.45, -0.10], [48.86, 2.35])
        #expect(try places([work, home, home, paris, work, home]) == ["51.51,-0.13 5", "48.86,2.35 1"])
        // Two poos either side of a whole degree, and of the date line.
        #expect(try places([[52.0, 0.01], [51.99, -0.01], [52.0, 0.01], [-17, 179.99], [-17, -179.99]]) == ["52.0,0.01 3", "-17.0,179.99 2"])
        // 0.1 of a degree east is 11 km at the equator, and 4 km in Iceland.
        #expect(try places([[0, 10], [0, 10.1], [64.14, -21.9], [64.14, -21.8], [64.14, -21.9]]).count == 3)
    }

    @Test func forgetsAPlaceFromAPhoneWhoseClockRunsFast() {
        var fast = GutLogEntry(type: .pizza, at: day("2026-12-20T10"))
        fast.spot = [51.51, -0.13]
        var log = GutLog(entries: [fast])
        let other = log
        log.forgetSpots(now: day("2026-12-20T08"))
        #expect(!log.hasSpots)
        #expect(!GutLog.merging(phone: log, server: other).hasSpots, "another phone's copy can't bring it back")
    }
}
