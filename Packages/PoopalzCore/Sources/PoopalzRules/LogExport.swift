#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The private log as a CSV "for your doctor". Made on the device and shared only when the person chooses to.
public enum LogExport {
    public static let header = "date,time,kind,bristol_type,form,noticed,ate"

    public static func csv(_ log: GutLog, timeZone: TimeZone = .current) -> String {
        csv(log) { timeZone.secondsFromGMT(for: $0.at) }
    }

    /// `offset` is how many seconds ahead of UTC the clock was for an entry, from a host that knows the time zones.
    public static func csv(_ log: GutLog, offset: (GutLogEntry) -> Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func padded(_ number: Int?, _ digits: Int = 2) -> String {
            let text = String(number ?? 0)
            return String(repeating: "0", count: max(0, digits - text.count)) + text
        }
        var rows = [header]
        for entry in log.entries {
            let at = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: entry.at.addingTimeInterval(Double(offset(entry))))
            let ate = entry.ateWords
            let fields = [
                "\(padded(at.year, 4))-\(padded(at.month))-\(padded(at.day))",
                "\(padded(at.hour)):\(padded(at.minute))",
                entry.kindName,
                entry.bristol.map { String($0.rawValue) } ?? "",
                entry.form?.rawValue ?? "",
                entry.noticeLabels.joined(separator: "; "),
                // A spreadsheet takes a field that starts like this for a sum.
                ate.first.map { "=+-@".contains($0) } == true ? "'" + ate : ate,
            ]
            rows.append(fields.map(escape).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    package static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == ";" }) else { return field }
        return "\"" + field.replacing("\"", with: "\"\"") + "\""
    }
}

extension GutLogEntry {
    /// What they noticed, in words, always in the same order.
    public var noticeLabels: [String] { GutNotice.allCases.filter(notices.contains).map(\.label) }
}
