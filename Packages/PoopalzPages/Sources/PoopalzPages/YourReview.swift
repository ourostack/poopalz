#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Your review: your year or your month, a card at a time. You can share any card but where you went, which is only for you.
struct YourReview: Page {
    /// What it shows with nobody signed in.
    private let madeUp: Review
    private var yours = YourLog()
    private var clock = DeviceClock()
    /// The one that's due from their own log, or nil inside when none is. Nil until it's counted, which needs the device's clock.
    /// It stays while the page is open, so a review that ends at midnight doesn't go while they're looking.
    private var counted: Review??
    private var counts: [ProductEvent] = []

    /// `given` is a made-up review, for when nobody is signed in. Without one it has its own.
    init(given: Value, now: Date) { madeUp = Review(given) ?? .madeUp }

    mutating func hear(_ event: Event, now: Date) -> Job? { event.name == "shown" ? yours.shown() : nil }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        guard YourLog.isMine(id) else {
            clock.answer(id, outcome)
            let hadOne = (counted ?? nil) != nil
            counted = yours.log.map { Review.due($0, asOf: now, by: clock) }
            // Once each time the page is opened, as today's app does. It's counted afresh whenever the app comes back to the front.
            if !hadOne, (counted ?? nil) != nil { counts.append(.sawReview) }
            return nil
        }
        let next = yours.answer(id, outcome)
        // Somebody else has signed in, or they signed out.
        if yours.log == nil { counted = nil }
        return next ?? yours.log.map { clock.ask(about: $0.entries.map(\.at) + [now]) }
    }

    mutating func takeCounts() -> [ProductEvent] {
        defer { counts = [] }
        return counts
    }

    func page(now: Date) -> Node {
        let review = yours.state == .nobody ? madeUp : counted ?? nil
        return Node("Stack", "review", ["gap": "medium"], [
            Node("Heading", "review-title", ["text": "Your \(review?.name ?? "review")", "level": 1]),
        ] + (review.map { [cards($0)] } ?? without) + [
            Node("Screen.Button", "back", ["label": "Close", "variant": "plain"]),
        ])
    }

    /// Why there's none to show. Never a made-up one, when somebody is signed in.
    private var without: [Node] {
        if counted != nil {
            return [Node("Text", "review-none", ["text": "There isn’t one right now. Your year comes in the middle of December, and a month in the first ten days of the next. Each needs at least \(Review.fewest) poos.", "tone": "muted"])]
        }
        guard yours.state == .unread else { return [] }
        return [Node("Alert", "review-unread", ["title": "Your log can’t be read right now.", "text": "Nothing in it has been changed. Close this and try again.", "tone": "warning"])]
    }

    private func cards(_ review: Review) -> Node {
        // The hour and its AM stay on one line.
        let cards = review.cards(time: clock.time(hour: review.hour, minute: 0).replacing(" ", with: "\u{A0}"), weight: review.weight(grams(review.grams)))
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

/// To the nearest whole one, such as "1,234".
private func grouped(_ number: Double) -> String {
    let digits = Array(String(Int(number.rounded(.toNearestOrEven))))
    return String(digits.indices.flatMap { $0 > 0 && (digits.count - $0) % 3 == 0 ? [",", digits[$0]] : [digits[$0]] })
}

extension Review {
    /// The one to show now from somebody's own log, by their device's clock, in the iPhone app's words.
    static func due(_ log: GutLog, asOf now: Date, by clock: DeviceClock) -> Review? {
        due(clock.asUTC(log), asOf: clock.asUTC(now), calendar: DeviceClock.calendar) { within, isYear in
            let parts = DeviceClock.calendar.dateComponents([.year, .month], from: within)
            return isYear ? "\(parts.year ?? 0)" : months[(parts.month ?? 1) - 1]
        }
    }

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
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
