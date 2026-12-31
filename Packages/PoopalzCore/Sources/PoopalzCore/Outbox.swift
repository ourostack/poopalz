import Foundation

/// A drop waiting to be sent: the kind, who to tell and when it happened. Never any health fields.
public struct OutboxDrop: Codable, Sendable, Equatable, Identifiable {
    /// The idempotency key sent as `clientId`, so a retry never makes a second drop.
    public var id: String
    public var type: PooType
    public var audience: Audience
    public var at: Date
    /// The private log entry this drop came from, so it can be linked once sent.
    public var logEntry: UUID?
    /// What your pals get. Nil in one saved by an older build.
    public var says: Says?
    /// The pal's drop this one answers.
    public var too: String?
    /// Your own 🚨 that this turned out to be.
    public var brewed: String?
    /// One you'd forgotten and added later. It goes in your pals' feeds without a ping, so it's never too old to go.
    public var earlier: Bool?
    public var attempts: Int
    public var nextAttempt: Date

    public init(id: String = UUID().uuidString, type: PooType, audience: Audience, at: Date, logEntry: UUID? = nil, too: String? = nil, says: Says? = nil, brewed: String? = nil, earlier: Bool? = nil) {
        (self.too, self.says, self.brewed, self.earlier) = (too, says, brewed, earlier)
        self.id = id
        self.type = type
        self.audience = audience
        self.at = at
        self.logEntry = logEntry
        attempts = 0
        nextAttempt = at
    }
}


/// Drops that couldn't be sent yet, oldest first, retried with backoff.
public struct Outbox: Codable, Sendable, Equatable {
    public private(set) var items: [OutboxDrop]

    /// The API refuses drops more than a day old, so the outbox lets them go too.
    public static let maxAge: TimeInterval = 86_400 - 300
    /// Backoff after each failure: 5 s, 10 s, 20 s ... up to 15 minutes.
    public static func backoff(attempts: Int) -> TimeInterval { min(5 * pow(2, Double(max(0, attempts - 1))), 15 * 60) }

    public init(items: [OutboxDrop] = []) { self.items = items }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    public mutating func add(_ drop: OutboxDrop) {
        guard !items.contains(where: { $0.id == drop.id }) else { return }
        items.append(drop)
    }

    public mutating func remove(_ id: String) { items.removeAll { $0.id == id } }

    /// Puts one where another was, so it keeps its turn. At the end if that one isn't here.
    public mutating func replace(_ id: String, with drop: OutboxDrop) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return add(drop) }
        items[index] = drop
    }

    public mutating func removeAll() { items.removeAll() }

    /// Changes when a waiting one from earlier was. Any other is news from when it was sent, so it goes as it is, and the
    /// API hears its new time once it's there. Otherwise it could be too old to go, or count for another date in a streak.
    public mutating func move(_ entry: UUID, to at: Date) {
        for index in items.indices where items[index].logEntry == entry && items[index].earlier == true { items[index].at = at }
    }

    /// Lets go of drops too old for the API to take. Returns them.
    @discardableResult
    public mutating func pruneStale(now: Date) -> [OutboxDrop] {
        let isStale = { (drop: OutboxDrop) in drop.earlier != true && now.timeIntervalSince(drop.at) > Self.maxAge }
        defer { items.removeAll(where: isStale) }
        return items.filter(isStale)
    }

    /// What to send now, oldest first: every drop whose backoff has passed, and those before it, so pals hear in order.
    /// `force` ignores the backoff (the network just came back).
    public func due(now: Date, force: Bool = false) -> [OutboxDrop] {
        guard let last = items.lastIndex(where: { force || $0.nextAttempt <= now }) else { return [] }
        return Array(items[...last])
    }

    /// When the next retry is due, if any.
    public var nextAttempt: Date? { items.map(\.nextAttempt).min() }

    public mutating func failed(_ id: String, now: Date) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].attempts += 1
        items[index].nextAttempt = now.addingTimeInterval(Self.backoff(attempts: items[index].attempts))
    }

    /// What to do with a queued drop after a send failed.
    public enum Disposition: Equatable, Sendable {
        /// Try again later (offline, server trouble, signed out, rate limited).
        case retry
        /// The API will never take it (stale, not a pal any more, invalid): let it go.
        case drop
    }

    public static func disposition(for error: any Error) -> Disposition {
        guard let error = error as? PoopalzServiceError else { return .retry }
        switch error {
        case .unreachable, .signedOut, .badResponse: return .retry
        case .api(let status, _, _): return status == 401 || status == 408 || status == 429 || status >= 500 ? .retry : .drop
        }
    }
}

/// Reads and writes the outbox as JSON.
public struct OutboxFile: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// Where one account's drops wait, whoever is signed in on this phone.
    public func shelf(for accountID: String) -> OutboxFile {
        OutboxFile(url: url.deletingLastPathComponent().appendingPathComponent("outbox-\(accountID).json"))
    }

    /// Everyone with a shelf here.
    public var shelved: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
        return names.filter { $0.hasPrefix("outbox-") && $0.hasSuffix(".json") }.map { String($0.dropFirst("outbox-".count).dropLast(".json".count)) }
    }

    public func delete() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    public func load() -> Outbox {
        guard let data = try? Data(contentsOf: url) else { return Outbox() }
        return (try? JSONDecoder.poopalz.decode(Outbox.self, from: data)) ?? Outbox()
    }

    public func save(_ outbox: Outbox) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder.poopalz.encode(outbox).write(to: url, options: .atomic)
    }
}
