#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A gentle "worth getting checked" nudge. Track and nudge, never diagnose: most of these have harmless causes
/// (ACS, "Signs and symptoms of colon cancer"), but a doctor should be the one to say so.
public enum RedFlag: Equatable, Sendable, Hashable {
    /// Blood, black stool or pale stool noticed recently.
    case noticed(GutNotice)
    /// A change from your own baseline that has lasted more than a few days.
    case persistentChange(StoolForm)

    public var words: String {
        switch self {
        case .noticed(let notice): "You noted \(notice.label.lowercased()) recently."
        case .persistentChange(let form): "Things have been \(form.words) for more than a few days, which isn't your usual."
        }
    }

    /// The red flags in the log as of now: red-flag notices in the last 30 days, and a persistent change in form
    /// (ACS: "a change in bowel habits ... that lasts for more than a few days").
    public static func check(_ log: GutLog, asOf now: Date, calendar: Calendar = .current) -> [RedFlag] {
        var flags: [RedFlag] = []
        let recent = log.entries(lastDays: 30, asOf: now)
        for notice in GutNotice.allCases where notice.isRedFlag {
            if recent.contains(where: { $0.notices.contains(notice) }) { flags.append(.noticed(notice)) }
        }
        if let change = persistentChange(log, asOf: now, calendar: calendar) { flags.append(.persistentChange(change)) }
        return flags
    }

    /// Hard or loose on at least 3 different days in the last 7, at least three quarters of the week's forms,
    /// when that band was under half of the 4 weeks before. Needs a baseline of at least 4 forms.
    static func persistentChange(_ log: GutLog, asOf now: Date, calendar: Calendar) -> StoolForm? {
        let week = log.entries(lastDays: 7, asOf: now)
        let baseline = FormMix(log.entries(lastDays: 28, endingDaysAgo: 7, asOf: now))
        guard baseline.total >= 4 else { return nil }
        let mix = FormMix(week)
        for form in [StoolForm.hard, .loose] {
            let days = Set(week.filter { $0.form == form }.map { calendar.startOfDay(for: $0.at) })
            if days.count >= 3, mix.share(form) >= 0.75, baseline.share(form) < 0.5 { return form }
        }
        return nil
    }
}

extension RedFlag {
    /// The source behind the nudge.
    public var source: HealthSource {
        switch self {
        case .noticed(.pale): .paleStool
        case .noticed: .bleeding
        case .persistentChange: .warningSigns
        }
    }
}
