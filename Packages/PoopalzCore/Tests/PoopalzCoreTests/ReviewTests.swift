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

    @Test func mostInSyncCountsDistinctOwnPoosAndBreaksTiesByLatestMatch() throws {
        let entries = (1...5).map { GutLogEntry(type: .goodOl, at: day("2026-12-0\($0)T08")) }
        let a = Pal(id: "a", name: "Ada"), b = Pal(id: "b", name: "Bo")
        let feed = [
            FeedItem(id: "a1", from: PersonRef(id: "a", name: "Ada"), type: .goodOl, at: day("2026-12-01T08:10"), mine: false),
            FeedItem(id: "a2", from: PersonRef(id: "a", name: "Ada"), type: .goodOl, at: day("2026-12-01T08:09"), mine: false),
            FeedItem(id: "a3", from: PersonRef(id: "a", name: "Ada"), type: .goodOl, at: day("2026-12-02T08"), mine: false),
            FeedItem(id: "b1", from: PersonRef(id: "b", name: "Bo"), type: .goodOl, at: day("2026-12-03T07:50"), mine: false),
            FeedItem(id: "b2", from: PersonRef(id: "b", name: "Bo"), type: .goodOl, at: day("2026-12-04T08"), mine: false),
            FeedItem(id: "mine", from: PersonRef(id: "a", name: "Ada"), type: .goodOl, at: day("2026-12-05T08"), mine: true),
        ]
        let review = try #require(Review.due(GutLog(entries: entries), pals: [a, b], feed: feed, asOf: day("2026-12-20T12"), calendar: calendar))
        #expect(review.inSync == Review.InSync(palID: "b", name: "Bo", count: 2))
    }

    @Test func matchesAreInclusiveAndDoNotDependOnFeedOrder() throws {
        let entries = (1...5).map { GutLogEntry(type: .goodOl, at: day("2026-12-0\($0)T08")) }
        let pal = Pal(id: "p", name: "Pal")
        let feed = [
            FeedItem(id: "late", from: PersonRef(id: "p", name: "Pal"), type: .goodOl, at: day("2026-12-01T08:10"), mine: false),
            FeedItem(id: "early", from: PersonRef(id: "p", name: "Pal"), type: .goodOl, at: day("2026-12-01T07:50"), mine: false),
            FeedItem(id: "outside", from: PersonRef(id: "p", name: "Pal"), type: .goodOl, at: day("2026-12-02T08:10:01"), mine: false),
        ]
        let review = try #require(Review.due(GutLog(entries: entries), pals: [pal], feed: feed, asOf: day("2026-12-20T12"), calendar: calendar))
        #expect(review.inSync == Review.InSync(palID: "p", name: "Pal", count: 1))
    }

    @Test func noMatchAndRemovedPalsHaveNoPage() throws {
        let entries = (1...5).map { GutLogEntry(type: .goodOl, at: day("2026-12-0\($0)T08")) }
        let log = GutLog(entries: entries)
        let feed = (1...3).map {
            FeedItem(id: "gone\($0)", from: PersonRef(id: "gone", name: "Gone"), type: .goodOl, at: day("2026-12-0\($0)T08"), mine: false)
        }
        let noPals = try #require(Review.due(log, asOf: day("2026-12-20T12"), calendar: calendar))
        let removed = try #require(Review.due(log, pals: [Pal(id: "here", name: "Here")], feed: feed, asOf: day("2026-12-20T12"), calendar: calendar))
        #expect(noPals.inSync == nil)
        #expect(removed.inSync == nil)
    }

    @Test func oldLogsStillSupplyTheOwnPooTimes() throws {
        let oldLog = """
        {"entries":[
          {"id":"00000000-0000-4000-8000-000000000001","type":"goodOl","at":"2026-12-01T08:00:00.000Z","notices":[]},
          {"id":"00000000-0000-4000-8000-000000000002","type":"goodOl","at":"2026-12-02T08:00:00.000Z","notices":[]},
          {"id":"00000000-0000-4000-8000-000000000003","type":"goodOl","at":"2026-12-03T08:00:00.000Z","notices":[]},
          {"id":"00000000-0000-4000-8000-000000000004","type":"goodOl","at":"2026-12-04T08:00:00.000Z","notices":[]},
          {"id":"00000000-0000-4000-8000-000000000005","type":"goodOl","at":"2026-12-05T08:00:00.000Z","notices":[]}
        ]}
        """
        let log = try JSONDecoder.poopalz.decode(GutLog.self, from: Data(oldLog.utf8))
        let pal = Pal(id: "p", name: "Pal")
        let feed = log.entries.map {
            FeedItem(id: UUID().uuidString, from: PersonRef(id: "p", name: "Pal"), type: .goodOl, at: $0.at, mine: false)
        }
        let review = try #require(Review.due(log, pals: [pal], feed: feed, asOf: day("2026-12-20T12"), calendar: calendar))
        #expect(review.inSync == Review.InSync(palID: "p", name: "Pal", count: 5))
    }

    @Test func fewerThanFiveStillHasNoReview() {
        let log = GutLog(entries: (1...4).map { GutLogEntry(type: .goodOl, at: day("2026-12-0\($0)T08")) })
        let pal = Pal(id: "p", name: "Pal")
        let feed = [FeedItem(id: "d", from: PersonRef(id: "p", name: "Pal"), type: .goodOl, at: day("2026-12-01T08"), mine: false)]
        #expect(Review.due(log, pals: [pal], feed: feed, asOf: day("2026-12-20T12"), calendar: calendar) == nil)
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
