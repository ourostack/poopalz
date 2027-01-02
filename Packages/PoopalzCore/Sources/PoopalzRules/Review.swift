#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
#if canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// Your year, or your month, in a few silly numbers, and what its cards say. Counted on the device from the log.
public struct Review: Equatable, Sendable {
    public struct Spot: Equatable, Sendable, Identifiable {
        public var latitude, longitude: Double
        public var count: Int
        public var id: String { "\(latitude),\(longitude)" }

        public init(latitude: Double, longitude: Double, count: Int) {
            (self.latitude, self.longitude, self.count) = (latitude, longitude, count)
        }

        public func kilometres(to other: Spot) -> Double {
            let (here, there) = (latitude * .pi / 180, other.latitude * .pi / 180)
            let (up, along) = (sin((there - here) / 2), sin((other.longitude - longitude) * .pi / 360))
            return 12_742 * asin(min(1, (up * up + cos(here) * cos(there) * along * along).squareRoot()))
        }
    }

    /// One to swipe to, and to share.
    public struct Card: Equatable, Sendable {
        public var emoji, title, words: String
    }

    /// "2026", or "January".
    public let name: String
    public let count: Int
    public let favourite: PooType
    public let favouriteCount: Int
    /// The hour you go most, 0 to 23.
    public let hour: Int
    /// The most days running.
    public let run: Int
    /// Most used first. Only from people who turned it on. Home and work in one city are one place: two poos that close
    /// sit on top of each other on the map.
    public let spots: [Spot]

    public init(name: String, count: Int, favourite: PooType, favouriteCount: Int, hour: Int, run: Int, spots: [Spot]) {
        (self.name, self.count, self.favourite, self.favouriteCount) = (name, count, favourite, favouriteCount)
        (self.hour, self.run, self.spots) = (hour, run, spots)
    }

    /// Nina's scales: every poo weighs a penny, which is 2.5 grams.
    public var grams: Double { Double(count) * 2.5 }

    /// `much` is the grams, written the way the person's device writes them.
    public func weight(_ much: String) -> String {
        let like = switch grams {
        case ..<40: "a slice of bread"
        case ..<90: "an egg"
        case ..<200: "a banana"
        case ..<500: "a grapefruit"
        case ..<800: "a football"
        default: "a pineapple"
        }
        return "If each weighs as much as a penny, that's \(much). About \(like)."
    }

    /// The ones anybody may see. Where you went is never one of them. `time` is the hour, written as the device writes it.
    public func cards(time: String, weight: String) -> [Card] {
        [
            Card(emoji: "💩", title: "\(count) poos", words: weight),
            Card(emoji: favourite.emoji, title: favourite.name, words: "Your kind of poo. \(favouriteCount) of them."),
            Card(emoji: "⏰", title: time, words: "The hour you're most likely to be on the loo."),
            Card(emoji: "🔥", title: run == 1 ? "Free spirit" : "\(run) days running", words: run == 1 ? "Never two days running. Unpredictable." : "Your longest run."),
        ]
    }

    /// What's under the map.
    public var places: String { spots.count == 1 ? "All in one place" : "\(spots.count) places" }
}

extension Review {
    /// Fewer than this says nothing.
    public static let fewest = 5

    /// The one to show now: this year's from the middle of December, last year's all January, and otherwise last month's
    /// for its first ten days. `name` is what to call the year or month that date is in.
    public static func due(_ log: GutLog, asOf now: Date, calendar: Calendar, name: (_ within: Date, _ isYear: Bool) -> String) -> Review? {
        let today = calendar.dateComponents([.month, .day], from: now)
        let isYear = today.month == 1 || (today.month == 12 && today.day! >= 15)
        guard isYear || today.day! <= 10 else { return nil }
        let within = isYear && today.month == 12 ? now : calendar.date(byAdding: isYear ? .year : .month, value: -1, to: now)!
        guard let span = calendar.dateInterval(of: isYear ? .year : .month, for: within) else { return nil }
        return Review(log.entries.filter { $0.type != .warning && $0.at >= span.start && $0.at < span.end }, name: name(within, isYear), calendar: calendar)
    }

    init?(_ entries: [GutLogEntry], name: String, calendar: Calendar) {
        guard entries.count >= Self.fewest else { return nil }
        let kinds = Dictionary(grouping: entries, by: \.type).mapValues(\.count)
        // The wheel's own order settles a tie, so it's the same each time you look.
        let favourite = PooType.allCases.max { (kinds[$0] ?? 0) < (kinds[$1] ?? 0) }!
        let hours = Dictionary(grouping: entries) { calendar.component(.hour, from: $0.at) }.mapValues(\.count)
        let hour = (0..<24).max { (hours[$0] ?? 0) < (hours[$1] ?? 0) }!
        let days = Set(entries.map { calendar.startOfDay(for: $0.at) }).sorted()
        var (longest, running) = (1, 1)
        for (day, next) in zip(days, days.dropFirst()) {
            running = calendar.date(byAdding: .day, value: 1, to: day) == next ? running + 1 : 1
            longest = max(longest, running)
        }
        let spots = Self.places(Dictionary(grouping: entries.compactMap(\.spot).filter { $0.count == 2 }) { $0 }.map { Spot(latitude: $0[0], longitude: $0[1], count: $1.count) }
            .sorted { ($0.count, $0.id) > ($1.count, $1.id) })
        self.init(name: name, count: entries.count, favourite: favourite, favouriteCount: kinds[favourite] ?? 0, hour: hour, run: longest, spots: spots)
    }

    /// Each place is where you went most, and everywhere within 10 kilometres of it.
    private static func places(_ spots: [Spot]) -> [Spot] {
        spots.reduce(into: [Spot]()) { places, spot in
            if let near = places.firstIndex(where: { $0.kilometres(to: spot) <= 10 }) { places[near].count += spot.count } else { places.append(spot) }
        }
        .sorted { ($0.count, $0.id) > ($1.count, $1.id) }
    }
}
