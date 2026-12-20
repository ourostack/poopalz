import Foundation
@testable import PoopalzCore

/// A fixed calendar and clock so day maths never depends on where the tests run.
enum Clock {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 2026-12-20 18:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_797_789_600)

    static func daysAgo(_ days: Double, hour: Double = 0) -> Date { now.addingTimeInterval(-days * 86_400 + hour * 3600) }
}

func log(_ entries: [(Double, PooType, BristolType?, Set<GutNotice>)]) -> GutLog {
    GutLog(entries: entries.map { GutLogEntry(type: $0.1, at: Clock.daysAgo($0.0), bristol: $0.2, notices: $0.3) })
}
