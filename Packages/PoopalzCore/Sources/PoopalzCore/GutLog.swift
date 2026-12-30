import Foundation

/// One drop in the private gut log. The API only ever gets the whole log locked, by ``LogSeal``.
public struct GutLogEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var type: PooType {
        get { PooType(rawValue: kind) ?? .goodOl }
        set { kind = newValue.rawValue }
    }
    /// The `type`, by name, so one from a newer app is still itself when this app saves the log.
    var kind: String
    public var at: Date
    /// When they last changed `at`. Its own time, so an edit on a phone that hasn't heard can't undo it.
    public internal(set) var movedAt: Date?
    /// The person's own Bristol pick, if they added details.
    public var bristol: BristolType?
    /// Anything they noticed. Private, but for the pals in `shown`.
    public var notices: Set<GutNotice> {
        get { plainNotices.union((noticed ?? []).compactMap(GutNotice.init)) }
        set {
            plainNotices = newValue.subtracting(GutNotice.newer)
            let names = Set(newValue.intersection(GutNotice.newer).map(\.rawValue)).union((noticed ?? []).filter { GutNotice(rawValue: $0) == nil })
            // Nil until they say, and empty if they took it back.
            if noticed != nil || !names.isEmpty { noticed = names }
        }
    }
    var plainNotices: Set<GutNotice>
    /// The ones an older app doesn't know, by name.
    var noticed: Set<String>?
    /// The shared drop's server id, when it was sent to pals.
    public var dropID: String?
    /// The ones it was before that, as a 🚨 sent again to fewer pals leaves its first drop where it was.
    public internal(set) var earlierDrops: Set<String>?
    /// When its details last changed. Nil until they do.
    public var editedAt: Date?
    /// The ``Badge``s it earned, by name, so a badge from a newer app can't stop an older one reading the log.
    public internal(set) var badges: Set<String>?
    /// What they'd eaten: ``Food``s by name. Nil until they say, and empty if they took it back.
    public var ate: Set<String>?
    /// The same in their own words. Never shown to a pal.
    public var ateNote: String?
    /// Roughly where: latitude and longitude. Nil unless they've turned it on.
    public internal(set) var spot: [Double]?
    /// The pals who can see how it went, by account id. Nil until they pick, and empty if they took it back.
    public internal(set) var shown: Set<String>?
    /// When they last changed `shown`. Its own time, so an edit on a phone that hasn't heard can't undo a take-back.
    public internal(set) var shownAt: Date?

    public init(id: UUID = UUID(), type: PooType, at: Date, bristol: BristolType? = nil, notices: Set<GutNotice> = [], dropID: String? = nil, ate: Set<Food>? = nil) {
        self.id = id
        kind = type.rawValue
        self.at = at.toTheMillisecond
        self.bristol = bristol
        self.plainNotices = []
        self.dropID = dropID
        self.ate = ate.map { Set($0.map(\.rawValue)) }
        self.notices = notices
    }

    /// For a reader to fill in.
    static let blank = GutLogEntry(type: .goodOl, at: Date(timeIntervalSince1970: 0))

    private enum CodingKeys: String, CodingKey {
        case id, kind = "type", at, movedAt, bristol, plainNotices = "notices", noticed, dropID, earlierDrops, editedAt, badges, ate, ateNote, spot, shown, shownAt
    }

    /// Every shared drop it has been.
    public var drops: Set<String> { (earlierDrops ?? []).union([dropID].compactMap(\.self)) }

    public var hasDetails: Bool { bristol != nil || !notices.isEmpty || ate?.isEmpty == false || ateNote?.isEmpty == false }

    /// What to call it in a list for a doctor, where a stand-in would be wrong.
    public var kindName: String { PooType(rawValue: kind)?.name ?? "Other" }

    /// The form band: the person's Bristol pick, else the wheel pick's hint. A kind from a newer app gives none.
    public var form: StoolForm? { bristol?.form ?? PooType(rawValue: kind)?.hint.form }
}

/// The whole private log, newest last, and everything computed from it.
public struct GutLog: Codable, Sendable, Equatable {
    public internal(set) var entries: [GutLogEntry]
    /// When each deleted entry went, by id, so another phone's copy can't bring it back.
    public internal(set) var deleted: [String: Date]?
    /// The shared drops of each entry deleted by itself, by the entry's id. Those go from everybody's feed, and a phone
    /// may only learn of one after the entry has gone. Emptying the whole log leaves feeds alone, so it adds none.
    public internal(set) var deletedDrops: [String: Set<String>]?
    /// Who's in your inner bowl.
    public internal(set) var bowl: Bowl?
    /// When they last had every place forgotten. Nothing logged up to then keeps one, whichever phone it comes from.
    public internal(set) var forgot: Date?

    public struct Bowl: Codable, Sendable, Equatable {
        /// Account ids.
        public var pals: Set<String>
        public var at: Date
    }

    public init(entries: [GutLogEntry] = []) { self.entries = entries.sorted(by: Self.inOrder) }

    static func inOrder(_ a: GutLogEntry, _ b: GutLogEntry) -> Bool { a.at != b.at ? a.at < b.at : a.id.comesBefore(b.id) }

    public mutating func add(_ entry: GutLogEntry) {
        let index = entries.firstIndex { Self.inOrder(entry, $0) } ?? entries.endIndex
        entries.insert(entry, at: index)
    }

    /// Changes an entry's details. Its time moves on, so this edit beats an older copy on another phone.
    public mutating func edit(_ id: UUID, now: Date = Date(), _ change: (inout GutLogEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
        let next = entries[index].editedAt.map { $0.addingTimeInterval(0.0015).toTheMillisecond }
        entries[index].editedAt = max(now.toTheMillisecond, next ?? .distantPast)
    }

    /// Changes when one was. An edit like any other, so it reaches your other phones.
    public mutating func move(_ id: UUID, to at: Date, now: Date = Date()) {
        guard entries.first(where: { $0.id == id }).map({ $0.at != at.toTheMillisecond }) == true else { return }
        edit(id, now: now) {
            $0.at = at.toTheMillisecond
            $0.movedAt = max(now.toTheMillisecond, $0.movedAt.map { $0.addingTimeInterval(0.0015).toTheMillisecond } ?? .distantPast)
        }
        entries.sort(by: Self.inOrder)
        dropForgotten()
    }

    /// Notes the shared drop an entry became. Not an edit, unless it was another one before, which older copies still say.
    /// Even then its time only just moves on: a drop that waited to be sent mustn't bring back an entry deleted meanwhile.
    public mutating func setDropID(_ dropID: String, on id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].dropID != dropID else { return }
        // A late answer about one that was replaced already. Going back to it would have two phones swap for ever.
        guard entries[index].earlierDrops?.contains(dropID) != true else { return }
        guard let before = entries[index].dropID else { return entries[index].dropID = dropID }
        edit(id, now: entries[index].editedAt ?? entries[index].at) {
            $0.earlierDrops = ($0.earlierDrops ?? []).union([before])
            $0.dropID = dropID
        }
    }

    /// Changes who can see how an entry went. Not an edit.
    public mutating func show(_ id: UUID, to pals: Set<String>, now: Date = Date()) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].shownAt = max(now.toTheMillisecond, entries[index].shownAt.map { $0.addingTimeInterval(0.0015).toTheMillisecond } ?? .distantPast)
        entries[index].shown = pals
    }

    /// Notes where an entry was. Not an edit.
    public mutating func setSpot(_ spot: [Double], on id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].spot == nil else { return }
        entries[index].spot = spot
        dropForgotten()
    }

    public var hasSpots: Bool { entries.contains { $0.spot != nil } }

    /// Forgets where every one was, even one from a phone whose clock runs fast. It edits none of them, so it can't
    /// bring back one that another phone deleted.
    public mutating func forgetSpots(now: Date = Date()) {
        let latest = entries.last { $0.spot != nil }?.at ?? .distantPast
        forgot = max(now.toTheMillisecond, latest, forgot ?? .distantPast)
        dropForgotten()
    }

    private mutating func dropForgotten() {
        guard let forgot else { return }
        for index in entries.indices where entries[index].at <= forgot { entries[index].spot = nil }
    }

    /// Changes who's in your inner bowl. What they've been shown already stays.
    public mutating func setBowl(_ pals: Set<String>, now: Date = Date()) {
        bowl = Bowl(pals: pals, at: max(now.toTheMillisecond, bowl.map { $0.at.addingTimeInterval(0.0015).toTheMillisecond } ?? .distantPast))
    }

    public mutating func removeAll(now: Date = Date()) {
        // All in one go: a copy of `deleted` for each entry would hold up a slow phone.
        if !entries.isEmpty {
            let gone = entries.map { ($0.id.uuidString, max(now.toTheMillisecond, $0.editedAt ?? .distantPast)) }
            deleted = (deleted ?? [:]).merging(gone, uniquingKeysWith: max)
        }
        entries.removeAll()
    }

    /// Deletes one, on every phone. A badge it earned goes with it, and can be earned again.
    public mutating func remove(_ id: UUID, now: Date = Date()) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        deleted = (deleted ?? [:]).merging([id.uuidString: max(now.toTheMillisecond, entry.editedAt ?? .distantPast)], uniquingKeysWith: max)
        deletedDrops = (deletedDrops ?? [:]).merging([id.uuidString: entry.drops]) { $0.union($1) }
        entries.removeAll { $0.id == id }
    }

    /// Every entry it has or had.
    public var ids: Set<String> { Set(entries.map(\.id.uuidString)).union((deleted ?? [:]).keys) }

    /// Takes these out as if they had never been here. Unlike a deletion, that says nothing to another copy.
    public mutating func leaveOut(_ ids: Set<String>) {
        entries.removeAll { ids.contains($0.id.uuidString) }
        deleted = deleted?.filter { !ids.contains($0.key) }
        deletedDrops = deletedDrops?.filter { !ids.contains($0.key) }
    }

    /// One entry out of two copies of it.
    static func oneOf(mine: GutLogEntry, theirs: GutLogEntry) -> GutLogEntry {
        var (kept, other) = (mine.editedAt ?? .distantPast) > (theirs.editedAt ?? .distantPast) ? (mine, theirs) : (theirs, mine)
        let drops = kept.drops.union(other.drops)
        // The other copy's, if it knows that this one's was replaced.
        if let theirs = other.dropID, kept.dropID.map({ other.earlierDrops?.contains($0) == true }) ?? true { kept.dropID = theirs }
        let earlier = drops.subtracting([kept.dropID].compactMap(\.self))
        kept.earlierDrops = earlier.isEmpty ? nil : earlier
        if let badges = other.badges { kept.badges = badges.union(kept.badges ?? []) }
        (kept.ate, kept.ateNote, kept.noticed, kept.spot) = (kept.ate ?? other.ate, kept.ateNote ?? other.ateNote, kept.noticed ?? other.noticed, kept.spot ?? other.spot)
        if (other.movedAt ?? .distantPast) > (kept.movedAt ?? .distantPast) { (kept.at, kept.movedAt) = (other.at, other.movedAt) }
        if (other.shownAt ?? .distantPast) > (kept.shownAt ?? .distantPast) { (kept.shown, kept.shownAt) = (other.shown, other.shownAt) }
        return kept
    }

    /// Two phones' copies as one, by the rules in api/LOG-FORMAT.md.
    public static func merging(phone: GutLog, server: GutLog) -> GutLog {
        let deleted = (phone.deleted ?? [:]).merging(server.deleted ?? [:], uniquingKeysWith: max)
        let entries = Dictionary(phone.entries.map { ($0.id, $0) }, uniquingKeysWith: { $1 }).merging(server.entries.map { ($0.id, $0) }) { mine, theirs in
            oneOf(mine: mine, theirs: theirs)
        }
        var deletedDrops = (phone.deletedDrops ?? [:]).merging(server.deletedDrops ?? [:]) { $0.union($1) }
        var log = GutLog(entries: entries.values.filter { entry in
            guard let gone = deleted[entry.id.uuidString], (entry.editedAt ?? .distantPast) <= gone else { return true }
            deletedDrops[entry.id.uuidString]?.formUnion(entry.drops)
            return false
        })
        log.deletedDrops = deletedDrops.isEmpty ? nil : deletedDrops
        log.deleted = deleted.isEmpty ? nil : deleted
        log.bowl = [server.bowl, phone.bowl].compactMap(\.self).max { $0.at < $1.at }
        log.forgot = [server.forgot, phone.forgot].compactMap(\.self).max()
        log.dropForgotten()
        return log
    }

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
