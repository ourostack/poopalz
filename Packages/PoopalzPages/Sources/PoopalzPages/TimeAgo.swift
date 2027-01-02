#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Whole minutes gone by. A clock can wake a hair short of the minute.
func minutesGone(since date: Date, now: Date) -> Double {
    max(0, ((now.timeIntervalSince(date) + 0.5) / 60).rounded(.down))
}

/// The iPhone app's words for how long ago, in English. There they come from Apple's Date.AnchoredRelativeFormatStyle,
/// which Android and the web don't have, so this follows its rules: hours go to the nearest, and from a day on it's the
/// calendar's days, weeks, months and years that count. In `isBrief` it's such as "6m ago", for where there's little room.
func timeAgo(_ date: Date, now: Date, calendar: Calendar, isBrief: Bool = false) -> String {
    let minutes = minutesGone(since: date, now: now)
    if minutes < 1 { return "just now" }
    let now = date.addingTimeInterval(minutes * 60)
    var gone = largest(from: date, to: now, calendar)
    switch gone.unit {
    case .minute: break
    case .hour:
        let hours = Int((minutes / 60).rounded(.toNearestOrAwayFromZero))
        // 23 and a half hours round to 24, which can be a day.
        let rounded = largest(from: date, to: date.addingTimeInterval(Double(hours) * 3600), calendar)
        gone = rounded.unit == .hour ? (.hour, hours) : rounded
    default:
        if let whole = calendar.dateInterval(of: gone.unit, for: now) {
            gone = largest(from: date, to: whole.end.addingTimeInterval(-1), calendar)
        }
    }
    if gone.count == 1, gone.unit == .day { return "yesterday" }
    let (name, short, last) = names[gone.unit] ?? ("minute", "m", "")
    if gone.count == 1, gone.unit != .hour, gone.unit != .minute { return "last \(isBrief ? last : name)" }
    if isBrief { return "\(gone.count)\(short) ago" }
    return "\(gone.count) \(name)\(gone.count == 1 ? "" : "s") ago"
}

/// Each unit, then how it's cut short after a number and after "last".
private let names: [Calendar.Component: (String, String, String)] = [
    .year: ("year", "y", "yr."), .month: ("month", "mo", "mo."), .weekOfMonth: ("week", "w", "wk."), .day: ("day", "d", ""),
    .hour: ("hour", "h", ""), .minute: ("minute", "m", ""),
]

/// The biggest unit with at least one gone by, counted back from now as Apple's does.
private func largest(from date: Date, to now: Date, _ calendar: Calendar) -> (unit: Calendar.Component, count: Int) {
    let parts = calendar.dateComponents([.year, .month, .weekOfMonth, .day, .hour, .minute, .second], from: now, to: date)
    let counts: [(Calendar.Component, Int?)] = [
        (.year, parts.year), (.month, parts.month), (.weekOfMonth, parts.weekOfMonth),
        (.day, parts.day), (.hour, parts.hour), (.minute, parts.minute),
    ]
    for case let (unit, count?) in counts where count != 0 { return (unit, abs(count)) }
    return (.minute, 0)
}
