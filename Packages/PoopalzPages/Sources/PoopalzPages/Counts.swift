#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Adds to each day's totals, as `Telemetry.swift` does in the iPhone app, and keeps what it needs for that under the same names.
/// The server never learns who did it. Nothing is read, kept or told while the person has it off, and a count that can't be sent is lost.
///
/// `Brain` asks for its jobs, because what it counts is no page's own.
struct Counts {
    private enum Asked { case off, account, onboarded, comingBack, told }

    /// Since when the app has been away, or nothing while it's up and that has been counted.
    private var away: Date? = .distantPast
    private var isUp = false
    /// A visit that isn't counted yet, by how long the app had been away.
    private var visit: Date?
    private var events: [ProductEvent] = []
    private var asked: Asked?
    /// They turned it off while the host was still answering, so what comes after needs the choice read again.
    private var isStale = false

    /// What the host is doing for it goes with the host.
    mutating func started(now: Date) {
        self = Counts()
        cameUp(now: now)
    }

    /// A quick look at something else in between isn't another visit.
    mutating func cameUp(now: Date) {
        isUp = true
        guard let since = away else { return }
        away = nil
        if now.timeIntervalSince(since) > 300 { visit = since }
    }

    /// A start doesn't say so when the app never came up, such as for a push. That comes right after it, before anything is counted.
    mutating func wentAway(now: Date) {
        isUp = false
        if away == nil { away = visit ?? now }
        visit = nil
    }

    /// Somebody is through first run, so this is a visit after all. Somebody who never comes back would otherwise never be counted.
    mutating func cameIn(now: Date) { if isUp { cameUp(now: now) } }

    mutating func add(_ happened: [ProductEvent]) { events += happened }

    /// They turned it off, which also deletes what was kept.
    mutating func turnedOff() { (visit, events, isStale) = (nil, [], asked != nil) }

    mutating func next() -> Job.Work? {
        guard asked == nil, visit != nil || !events.isEmpty else { return nil }
        return read(Settings.offKey, .off)
    }

    mutating func answer(_ outcome: Outcome, now: Date) -> Job.Work? {
        let what = asked
        asked = nil
        if isStale {
            isStale = false
            return next()
        }
        switch what {
        case .off:
            // What can't be read may be a no, and somewhere that keeps nothing can't be told one.
            guard outcome == .failed("missing") || outcome == .value(.flag(false), bytes: []) else {
                turnedOff()
                return nil
            }
            return visit == nil ? tell() : read(SavedAccount.account, .account)
        case .account:
            guard visit != nil, case .value(let account, _) = outcome, account != .nothing else { return later() }
            return read(SavedAccount.onboarded, .onboarded)
        case .onboarded:
            guard visit != nil, case .value(let isOnboarded, _) = outcome, isOnboarded != .nothing, isOnboarded != .flag(false) else { return later() }
            return read(Self.key, .comingBack)
        case .comingBack:
            guard visit != nil else { return tell() }
            visit = nil
            events.insert(.opened, at: 0)
            // What's there and can't be read now would be lost by saving over it.
            var comingBack = ComingBack()
            if case .value(let value, _) = outcome { comingBack = value.kept(ComingBack.self) ?? comingBack } else if outcome != .failed("missing"), outcome != .failed("damaged") { return tell() }
            comingBack.used(.app, at: now, wait: .random(in: 600...36_000))
            events += comingBack.due(at: now)
            guard let saved = try? JSONEncoder().encode(comingBack) else { return tell() }
            asked = .told
            return .save(setting: Self.key, .fields(["$bytes": .text(saved.base64EncodedString())]))
        case .told: return tell()
        case nil: return nil
        }
    }

    private static let key = "poopalz.comingBack"

    private mutating func read(_ key: String, _ what: Asked) -> Job.Work {
        asked = what
        return .read(setting: key)
    }

    /// Nobody is signed in and through first run yet.
    private mutating func later() -> Job.Work? {
        if let visit, away == nil { away = visit }
        visit = nil
        return tell()
    }

    /// One at a time, so a choice made meanwhile stops the rest.
    private mutating func tell() -> Job.Work? {
        guard !events.isEmpty, let body = try? JSONEncoder().encode(["name": events.removeFirst().rawValue, "build": "0"]) else { return nil }
        asked = .told
        return .post(path: "/v1/events", body: body)
    }
}
