#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The weekly Gut Report: this week against your own baseline, in plain words. No scores, no diagnosis.
public struct GutReport: Equatable, Sendable {
    /// Drops in the last 7 days.
    public var weekCount: Int
    /// The average drops a week over the 4 weeks before this one, nil until there's at least a week of history.
    public var baselinePerWeek: Double?
    public var weekMix: FormMix
    public var baselineMix: FormMix

    public init(log: GutLog, asOf now: Date) {
        let week = log.entries(lastDays: 7, asOf: now)
        let baseline = log.entries(lastDays: 28, endingDaysAgo: 7, asOf: now)
        weekCount = week.count
        weekMix = FormMix(week)
        baselineMix = FormMix(baseline)
        if let first = log.entries.first, now.timeIntervalSince(first.at) > 7 * 86_400 {
            let weeksOfHistory = min(4, max(1, (now.timeIntervalSince(first.at) / 86_400 - 7) / 7))
            baselinePerWeek = Double(baseline.count) / weeksOfHistory
        } else {
            baselinePerWeek = nil
        }
    }

    /// The report's sentences, friendliest first.
    public var lines: [String] {
        var lines: [String] = []
        let drops = weekCount == 1 ? "1 drop" : "\(weekCount) drops"
        if let baselinePerWeek {
            let usual = Int(baselinePerWeek.rounded())
            let comparison: String
            if Double(weekCount) >= baselinePerWeek * 1.5, weekCount - usual >= 3 {
                comparison = "more than your usual \(usual)"
            } else if Double(weekCount) <= baselinePerWeek * 0.5, usual - weekCount >= 3 {
                comparison = "fewer than your usual \(usual)"
            } else {
                comparison = "about your usual"
            }
            lines.append("\(drops) this week, \(comparison).")
        } else {
            lines.append("\(drops) this week. Keep logging and we'll learn your usual.")
        }
        if let leading = weekMix.leading {
            if let usual = baselineMix.leading, baselineMix.total >= 3, usual != leading {
                lines.append("Mostly \(leading.words) this week, where you're usually \(usual.words).")
            } else {
                lines.append("Mostly \(leading.words).")
            }
        }
        return lines
    }
}
