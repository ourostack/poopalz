import Foundation

/// When to ask "pooping?", which the ready-made shortcut lets Poopalz do as somebody opens an app they scroll. Worked out
/// on the phone from the private log: it asks about once, around when they usually go, and never just after they've been.
public enum PoopingAsk {
    /// How long after a poo it stays quiet.
    static let quiet: TimeInterval = 4 * 3600
    /// How far from a usual time still counts as around it, in minutes.
    static let around = 90
    /// How far back "usually" looks, and how many poos it takes to know.
    static let lookBack: TimeInterval = 30 * 86_400
    static let enough = 5
    /// Until it knows, it waits for the morning.
    static let morning = 6

    /// Whether to ask now. `lastAsked` is the last time it did.
    public static func shouldAsk(at now: Date, log: [GutLogEntry], lastAsked: Date?, calendar: Calendar = .current) -> Bool {
        if let lastAsked, calendar.isDate(lastAsked, inSameDayAs: now) { return false }
        let past = log.map(\.at).filter { $0 <= now }
        guard !past.contains(where: { now.timeIntervalSince($0) < quiet }) else { return false }
        let recent = past.filter { now.timeIntervalSince($0) <= lookBack }
        guard recent.count >= enough else { return calendar.component(.hour, from: now) >= morning }
        let minute = minuteOfDay(now, calendar)
        return usualTimes(recent.map { minuteOfDay($0, calendar) }).contains { apart($0, minute) <= around }
    }

    /// The times of day at least two poos came close to, so one odd night isn't a habit. With no two alike, all of them.
    private static func usualTimes(_ minutes: [Int]) -> [Int] {
        let habits = minutes.indices.filter { this in minutes.indices.contains { $0 != this && apart(minutes[$0], minutes[this]) <= around } }
        return habits.isEmpty ? minutes : habits.map { minutes[$0] }
    }

    private static func minuteOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// Minutes between two times of day, the short way round midnight.
    private static func apart(_ a: Int, _ b: Int) -> Int {
        let gap = abs(a - b)
        return min(gap, 1440 - gap)
    }
}
