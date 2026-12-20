import Foundation

/// One drop in the private gut log. Lives on the device only; never sent to the API.
public struct GutLogEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var type: PooType
    public var at: Date
    /// The person's own Bristol pick, if they added details.
    public var bristol: BristolType?
    /// Anything they noticed. Private, never shareable.
    public var notices: Set<GutNotice>
    /// The shared drop's server id, when it was sent to pals.
    public var dropID: String?

    public init(id: UUID = UUID(), type: PooType, at: Date, bristol: BristolType? = nil, notices: Set<GutNotice> = [], dropID: String? = nil) {
        self.id = id
        self.type = type
        self.at = at
        self.bristol = bristol
        self.notices = notices
        self.dropID = dropID
    }

    /// The form band: the person's Bristol pick, else the wheel pick's hint.
    public var form: StoolForm? { bristol?.form ?? type.hint.form }
}

/// The whole private log, newest last, and everything computed from it.
public struct GutLog: Codable, Sendable, Equatable {
    public private(set) var entries: [GutLogEntry]

    public init(entries: [GutLogEntry] = []) {
        self.entries = entries.sorted { $0.at < $1.at }
    }

    public mutating func add(_ entry: GutLogEntry) {
        let index = entries.firstIndex { $0.at > entry.at } ?? entries.endIndex
        entries.insert(entry, at: index)
    }

    public mutating func update(_ id: UUID, _ change: (inout GutLogEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
    }

    public mutating func removeAll() { entries.removeAll() }

    /// The Poo Count: every drop ever logged.
    public var count: Int { entries.count }

    /// Days in a row with at least one drop, ending today, or yesterday if today has none yet (so a streak
    /// doesn't look broken before you've been).
    public func streak(asOf now: Date, calendar: Calendar = .current) -> Int {
        let days = Set(entries.map { calendar.startOfDay(for: $0.at) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day), days.contains(yesterday) else { return 0 }
            day = yesterday
        }
        var streak = 0
        while days.contains(day) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    /// Entries from `days` days ago up to now, ending `endingDaysAgo` days before now.
    public func entries(lastDays days: Int, endingDaysAgo: Int = 0, asOf now: Date) -> [GutLogEntry] {
        let end = now.addingTimeInterval(-Double(endingDaysAgo) * 86_400)
        let start = end.addingTimeInterval(-Double(days) * 86_400)
        return entries.filter { $0.at > start && $0.at <= end }
    }
}

/// A count of entries in each form band.
public struct FormMix: Equatable, Sendable {
    public var hard = 0
    public var middle = 0
    public var loose = 0

    public init(hard: Int = 0, middle: Int = 0, loose: Int = 0) {
        self.hard = hard
        self.middle = middle
        self.loose = loose
    }

    public init(_ entries: [GutLogEntry]) {
        for entry in entries {
            switch entry.form {
            case .hard: hard += 1
            case .middle: middle += 1
            case .loose: loose += 1
            case nil: break
            }
        }
    }

    public var total: Int { hard + middle + loose }

    public subscript(form: StoolForm) -> Int {
        switch form {
        case .hard: hard
        case .middle: middle
        case .loose: loose
        }
    }

    /// The share of `form`, 0 when nothing has a form.
    public func share(_ form: StoolForm) -> Double { total == 0 ? 0 : Double(self[form]) / Double(total) }

    /// The band with the most entries, if one leads.
    public var leading: StoolForm? {
        let sorted = StoolForm.allCases.sorted { self[$0] > self[$1] }
        guard let first = sorted.first, self[first] > 0, self[first] > self[sorted[1]] else { return nil }
        return first
    }
}
