import Foundation

/// How the iPhone app says it. What it counts is in PoopalzRules, which the shared pages have too.
extension Review {
    /// The one to show now, named in the calendar's own language.
    public static func due(_ log: GutLog, asOf now: Date, calendar: Calendar = .current) -> Review? {
        due(log, asOf: now, calendar: calendar) { within, isYear in
            var style = isYear ? Date.FormatStyle.dateTime.year() : Date.FormatStyle.dateTime.month(.wide)
            (style.calendar, style.timeZone) = (calendar, calendar.timeZone)
            if let locale = calendar.locale { style.locale = locale }
            return within.formatted(style)
        }
    }

    public var weight: String {
        let much = Measurement(value: grams, unit: UnitMass.grams).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
        // The number and its unit stay on one line.
        return weight(much.replacingOccurrences(of: " ", with: "\u{A0}"))
    }
}
