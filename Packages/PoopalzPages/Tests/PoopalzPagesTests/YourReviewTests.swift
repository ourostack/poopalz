import Foundation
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
}
