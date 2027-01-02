#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Your review: your year or your month, a card at a time. You can share any card but where you went, which is only for you.
struct YourReview: Page {
    private let review: Review

    init(given: Value, now: Date) { review = Review(given) ?? .madeUp }

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node {
        Node("Stack", "review", ["gap": "medium"], [
            Node("Heading", "review-title", ["text": "Your \(review.name)", "level": 1]),
            cards,
            Node("Screen.Button", "back", ["label": "Close", "variant": "plain"]),
        ])
    }

    private var cards: Node {
        let cards = review.cards(time: clock(review.hour), weight: review.weight(grams(review.grams)))
        var props: [String: Prop] = [
            "label": "Your \(review.name), in cards", "marks": .list(cards.map(\.emoji)), "titles": .list(cards.map(\.title)), "words": .list(cards.map(\.words)),
            "fills": .list(zip(cards, Self.rows).map { hex($1) }), "footer": "\(review.name) on Poopalz", "share": "Share this one", "picture": "My \(review.name) on Poopalz",
        ]
        if let most = review.spots.first {
            props["places"] = .text(review.places)
            props["private"] = "This one stays private."
            props["spots"] = .list(review.spots.map(\.id))
            props["spotTags"] = .list(review.spots.map { $0.count == 1 ? "" : poos($0.count) })
            props["spotNames"] = .list(review.spots.map { "\($0.count) here" })
            // Worked out here, so no map company hears where anybody goes.
            props["spotWords"] = .list(["Where you go most: \(poos(most.count))"] + review.spots.dropFirst().map { "\(grouped($0.kilometres(to: most)))\u{A0}km from there: \(poos($0.count))" })
        }
        return Node("App.ReviewCards", "review-cards", props)
    }

    /// The first of Ari's 2019 row colours, as in Poopalz/Borrowed/Palette.swift.
    private static let rows: [UInt32] = [0x4EAC63, 0x6B8166, 0x61AFAE, 0x51554D]
}

private func poos(_ count: Int) -> String { count == 1 ? "1 poo" : "\(count) poos" }

private func grams(_ grams: Double) -> String { "\(grouped(grams))\u{A0}g" }

/// Such as "8:00 AM".
private func clock(_ hour: Int) -> String { "\(hour % 12 == 0 ? 12 : hour % 12):00\u{A0}\(hour < 12 ? "AM" : "PM")" }

/// To the nearest whole one, such as "1,234".
private func grouped(_ number: Double) -> String {
    let digits = Array(String(Int(number.rounded(.toNearestOrEven))))
    return String(digits.indices.flatMap { $0 > 0 && (digits.count - $0) % 3 == 0 ? [",", digits[$0]] : [digits[$0]] })
}

private extension Review {
    static let madeUp = Review(name: "2026", count: 42, favourite: .stanky, favouriteCount: 11, hour: 8, run: 9, spots: [
        Spot(latitude: 51.51, longitude: -0.13, count: 9), Spot(latitude: 48.86, longitude: 2.35, count: 3), Spot(latitude: 64.15, longitude: -21.94, count: 1),
    ])

    /// Nothing unless all of it is there, and makes sense.
    init?(_ given: Value) {
        func whole(_ field: String, in value: Value, _ range: ClosedRange<Int>) -> Int? {
            value[field]?.number.flatMap { Int(exactly: $0) }.flatMap { range.contains($0) ? $0 : nil }
        }
        let some = 1...1_000_000
        guard let name = given["name"]?.text, let count = whole("count", in: given, some), let favourite = given["favourite"]?.text.flatMap(PooType.init(rawValue:)),
              let favouriteCount = whole("favouriteCount", in: given, some), let hour = whole("hour", in: given, 0...23), let run = whole("run", in: given, some) else { return nil }
        let spots = (given["spots"]?.list ?? []).compactMap { spot -> Spot? in
            guard let latitude = spot["latitude"]?.number, let longitude = spot["longitude"]?.number, abs(latitude) <= 90, abs(longitude) <= 180, let count = whole("count", in: spot, some) else { return nil }
            return Spot(latitude: latitude, longitude: longitude, count: count)
        }
        self.init(name: name, count: count, favourite: favourite, favouriteCount: favouriteCount, hour: hour, run: run, spots: spots)
    }
}
