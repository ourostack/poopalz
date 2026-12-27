import Foundation

/// Your year, or your month, in a few silly numbers. Worked out on the phone from the log.
public struct Review: Equatable, Sendable {
    public struct Spot: Equatable, Sendable, Identifiable {
        public var latitude, longitude: Double
        public var count: Int
        public var id: String { "\(latitude),\(longitude)" }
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
    /// Most used first. Only from people who turned it on.
    public let spots: [Spot]

    /// Fewer than this says nothing.
    static let fewest = 5

    /// The one to show now: this year's from the middle of December, last year's all January, and otherwise last month's
    /// for its first ten days.
    public static func due(_ log: GutLog, asOf now: Date, calendar: Calendar = .current) -> Review? {
        let today = calendar.dateComponents([.month, .day], from: now)
        let isYear = today.month == 1 || (today.month == 12 && today.day! >= 15)
        guard isYear || today.day! <= 10 else { return nil }
        let within = isYear && today.month == 12 ? now : calendar.date(byAdding: isYear ? .year : .month, value: -1, to: now)!
        guard let span = calendar.dateInterval(of: isYear ? .year : .month, for: within) else { return nil }
        var style = isYear ? Date.FormatStyle.dateTime.year() : Date.FormatStyle.dateTime.month(.wide)
        (style.calendar, style.timeZone) = (calendar, calendar.timeZone)
        if let locale = calendar.locale { style.locale = locale }
        return Review(log.entries.filter { $0.type != .warning && $0.at >= span.start && $0.at < span.end }, name: within.formatted(style), calendar: calendar)
    }

    init?(_ entries: [GutLogEntry], name: String, calendar: Calendar) {
        guard entries.count >= Self.fewest else { return nil }
        self.name = name
        count = entries.count
        let kinds = Dictionary(grouping: entries, by: \.type).mapValues(\.count)
        // The wheel's own order settles a tie, so it's the same each time you look.
        favourite = PooType.allCases.max { (kinds[$0] ?? 0) < (kinds[$1] ?? 0) }!
        favouriteCount = kinds[favourite] ?? 0
        let hours = Dictionary(grouping: entries) { calendar.component(.hour, from: $0.at) }.mapValues(\.count)
        hour = (0..<24).max { (hours[$0] ?? 0) < (hours[$1] ?? 0) }!
        let days = Set(entries.map { calendar.startOfDay(for: $0.at) }).sorted()
        var (longest, running) = (1, 1)
        for (day, next) in zip(days, days.dropFirst()) {
            running = calendar.date(byAdding: .day, value: 1, to: day) == next ? running + 1 : 1
            longest = max(longest, running)
        }
        run = longest
        spots = Dictionary(grouping: entries.compactMap(\.spot).filter { $0.count == 2 }) { $0 }.map { Spot(latitude: $0[0], longitude: $0[1], count: $1.count) }
            .sorted { ($0.count, $0.id) > ($1.count, $1.id) }
    }

    /// Nina's scales: every poo weighs a penny, which is 2.5 grams.
    public var weight: String {
        let grams = Double(count) * 2.5
        let like = switch grams {
        case ..<40: "a slice of bread"
        case ..<90: "an egg"
        case ..<200: "a banana"
        case ..<500: "a grapefruit"
        case ..<800: "a football"
        default: "a pineapple"
        }
        let much = Measurement(value: grams, unit: UnitMass.grams).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
        // The number and its unit stay on one line.
        return "If each weighs as much as a penny, that's \(much.replacingOccurrences(of: " ", with: "\u{A0}")). About \(like)."
    }
}
