#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Something we want to know whether people come back to.
public enum Toy: String, CaseIterable, Sendable { case app, loo, drawing }

/// Whether this phone came back to something, worked out here so the server never has to know which phone it is. It keeps
/// the first day of each thing. What it tells is only "somebody used the loo again in week 2", once, and at another time
/// than they did.
public struct ComingBack: Codable, Equatable, Sendable {
    private var first: [String: Date] = [:]
    /// The last day it said "used this week".
    private var week: Date?
    private var said: Set<String> = []
    /// What's still to be said, and from when.
    private var waiting: [String: Date] = [:]

    public init() {}

    /// The app or a toy was used. `wait` is how long to sit on the news.
    public mutating func used(_ toy: Toy, at now: Date, wait: TimeInterval) {
        // A clock that was wrong and has been put right starts again.
        if let start = first[toy.rawValue], start <= now {
            let weeks = Int(now.timeIntervalSince(start) / Self.weekLong)
            if [1, 2, 4, 8].contains(weeks) { say("again_w\(weeks)_\(toy.rawValue)", from: now + wait) }
        } else {
            first[toy.rawValue] = now
            // At once, or somebody who never comes back is never counted.
            say("first_\(toy.rawValue)", from: now)
        }
        if toy == .app, abs(now.timeIntervalSince(week ?? .distantPast)) >= Self.weekLong {
            week = now
            waiting["used_this_week"] = now + wait
        }
    }

    /// What can be told by now. Each is given once.
    public mutating func due(at now: Date) -> [ProductEvent] {
        let names = waiting.filter { $0.value <= now }.keys.sorted()
        names.forEach { waiting[$0] = nil }
        return names.map(ProductEvent.init(rawValue:))
    }

    private mutating func say(_ name: String, from date: Date) {
        if said.insert(name).inserted { waiting[name] = date }
    }

    private static let weekLong: TimeInterval = 7 * 86_400
}
