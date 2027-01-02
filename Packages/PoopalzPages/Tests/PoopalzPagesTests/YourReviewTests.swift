import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct YourReviewTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func cards(_ changes: [String: Value] = [:]) throws -> [String: Prop] {
        let given: [String: Value] = ["name": "January", "count": .number(5), "favourite": "pizza", "favouriteCount": .number(3), "hour": .number(0), "run": .number(1)]
        let page = YourReview(given: .fields(given.merging(changes) { $1 }), now: now).page(now: now)
        #expect(page.children.first?.props["text"] == "Your January")
        return try #require(page.children.first { $0.id == "review-cards" }).props
    }

    private func spot(_ latitude: Double, _ longitude: Double, _ count: Double) -> Value {
        .fields(["latitude": .number(latitude), "longitude": .number(longitude), "count": .number(count)])
    }

    @Test func aMonthWithNowhereHasNoPlaces() throws {
        let cards = try cards()
        #expect(cards["titles"] == ["5 poos", "Pizza", "12:00\u{A0}AM", "Free spirit"])
        #expect(cards["words"] == ["If each weighs as much as a penny, that's 12\u{A0}g. About a slice of bread.", "Your kind of poo. 3 of them.",
                                   "The hour you're most likely to be on the loo.", "Never two days running. Unpredictable."])
        #expect(cards["footer"] == "January on Poopalz" && cards["picture"] == "My January on Poopalz")
        #expect(cards["places"] == nil && cards["spots"] == nil && cards["private"] == nil)
    }

    @Test func bigNumbersAndAnAfternoon() throws {
        let cards = try cards(["count": .number(500), "hour": .number(15), "run": .number(12)])
        #expect(cards["titles"] == ["500 poos", "Pizza", "3:00\u{A0}PM", "12 days running"])
        guard case .list(let words) = cards["words"] else { return #expect(Bool(false)) }
        #expect(words[0].contains("1,250\u{A0}g. About a pineapple") && words[3] == "Your longest run.")
    }

    @Test func wherePlacesAreSaidWithoutAMap() throws {
        let one = try cards(["spots": .list([spot(51.51, -0.13, 5)])])
        #expect(one["places"] == "All in one place" && one["spotWords"] == ["Where you go most: 5 poos"])
        let two = try cards(["spots": .list([spot(51.51, -0.13, 4), spot(48.86, 2.35, 1)])])
        #expect(two["places"] == "2 places" && two["spots"] == ["51.51,-0.13", "48.86,2.35"])
        #expect(two["spotTags"] == ["4 poos", ""] && two["spotNames"] == ["4 here", "1 here"])
        #expect(two["spotWords"] == ["Where you go most: 4 poos", "343\u{A0}km from there: 1 poo"])
    }

    /// A card that can be shared never says where.
    @Test func placesAreOnNoCardYouCanShare() throws {
        let with = try cards(["spots": .list([spot(51.51, -0.13, 5)])]), without = try cards()
        for part in ["marks", "titles", "words", "footer", "picture"] { #expect(with[part] == without[part]) }
    }

    @Test func nonsenseShowsTheMadeUpOne() {
        for given in [Value.nothing, .fields(["name": "January"])] {
            #expect(YourReview(given: given, now: now).page(now: now).children.first?.props["text"] == "Your 2026")
        }
    }

    // MARK: Somebody who's signed in

    @Test func signedInItsCountedFromYourOwnLogByYourOwnClock() throws {
        // Ten hours ahead: these are 7 in the morning on four days running, one evening two days later, and one already next year.
        let times = ["2026-12-09T21:00:00Z", "2026-12-10T21:00:00Z", "2026-12-11T21:00:00Z", "2026-12-12T21:00:00Z", "2026-12-15T10:00:00Z", "2026-12-31T15:00:00Z"]
        var phone = FakePhone("sam", try log(times)), page = YourReview(given: .nothing, now: now)
        let asked = page.hear(Event(id: "review", name: "shown"), now: now)
        #expect(title(page) == "Your review" && props(page, "review-cards") == nil, "the phone hasn't said whose")
        let clock = asPhone(&phone, asked, &page)
        #expect(props(page, "review-cards") == nil, "its hours could be wrong until the clock has answered")
        answer(&page, clock, ahead: 600, words: "15 Jan 2027, 18:00")
        #expect(title(page) == "Your 2026")
        #expect(props(page, "review-cards")?["titles"] == ["5 poos", "Good ol'", "07:00", "4 days running"])
        #expect(props(page, "review-cards")?["spots"] == nil)
    }

    @Test func aMonthIsCalledByItsName() throws {
        let february = Date(timeIntervalSince1970: 1_801_500_000)
        var phone = FakePhone("sam", try log((1...5).map { "2027-01-0\($0)T08:00:00Z" })), page = YourReview(given: .nothing, now: february)
        answer(&page, asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: february), &page), at: february)
        #expect(title(page) == "Your January" && props(page, "review-cards")?["titles"] == ["5 poos", "Good ol'", "8:00\u{A0}AM", "5 days running"])
    }

    @Test func withNoneDueItSaysWhenOneComes() throws {
        var phone = FakePhone("sam", try log(["2026-12-10T08:00:00Z"])), page = YourReview(given: .nothing, now: now)
        answer(&page, asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: now), &page))
        #expect(title(page) == "Your review" && props(page, "review-none") != nil && props(page, "review-cards") == nil)
    }

    @Test func aLogThatCantBeReadIsNeverAMadeUpReview() {
        var phone = FakePhone("sam", GutLog()), page = YourReview(given: .nothing, now: now)
        phone.refuses = ["gut-log.json": "locked"]
        #expect(asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: now), &page) == nil)
        #expect(props(page, "review-unread") != nil && props(page, "review-cards") == nil && props(page, "review-none") == nil)
    }

    @Test func theNextPersonNeverSeesTheLastOnesReview() throws {
        var phone = FakePhone("sam", try log((1...5).map { "2026-12-0\($0)T08:00:00Z" })), page = YourReview(given: .nothing, now: now)
        answer(&page, asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: now), &page))
        #expect(title(page) == "Your 2026")
        phone.signIn("robin")
        phone.refuses = ["gut-log-robin.json": "locked"]
        _ = asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: now), &page)
        #expect(props(page, "review-unread") != nil && props(page, "review-cards") == nil)
    }

    /// For our totals, which never say whose it was.
    @Test func seeingItIsCountedOnceEachTimeItOpens() throws {
        var phone = FakePhone("sam", try log((1...5).map { "2026-12-0\($0)T08:00:00Z" })), page = YourReview(given: .nothing, now: now)
        let clock = asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: now), &page)
        #expect(page.takeCounts().isEmpty, "nothing is on the page yet")
        answer(&page, clock)
        #expect(page.takeCounts() == [.sawReview])
        answer(&page, asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: now), &page))
        #expect(title(page) == "Your 2026" && page.takeCounts().isEmpty, "the app only came back to the front")
    }

    @Test func withNoReviewOfTheirOwnNothingIsCounted() throws {
        for (who, times) in [("sam", ["2026-12-10T08:00:00Z"]), (nil, [])] as [(String?, [String])] {
            var phone = FakePhone(who, try log(times)), page = YourReview(given: .nothing, now: now)
            if let clock = asPhone(&phone, page.hear(Event(id: "review", name: "shown"), now: now), &page) { answer(&page, clock) }
            #expect(page.takeCounts().isEmpty)
        }
    }

    private func log(_ times: [String]) throws -> GutLog {
        GutLog(entries: try times.map { GutLogEntry(type: .goodOl, at: try #require(ISO8601DateFormatter().date(from: $0))) })
    }

    private func props(_ page: YourReview, _ id: String) -> [String: Prop]? { page.page(now: now).children.first { $0.id == id }?.props }
    private func title(_ page: YourReview) -> Prop? { props(page, "review-title")?["text"] }

    /// Answers the jobs for settings and files, and gives back the first that's for the clock.
    private func asPhone(_ phone: inout FakePhone, _ job: Job?, _ page: inout YourReview) -> Job? {
        var next = job
        while let job = next, let outcome = phone.answer(job) { next = page.answer(job.id, outcome, now: now) }
        return next
    }

    private func answer(_ page: inout YourReview, _ job: Job?, at date: Date? = nil, ahead: Double = 0, words: String = "Jan 15, 2027 at 8:00\u{202F}AM") {
        guard let job, case .ask("App.Export", let input, _) = job.work, let times = input["at"]?.list else { Issue.record("it never asked the clock"); return }
        _ = page.answer(job.id, .value(.fields(["minutes": .list(times.map { _ in .number(ahead) }), "words": .list(times.map { _ in .text(words) })]), bytes: []), now: date ?? now)
    }
}
