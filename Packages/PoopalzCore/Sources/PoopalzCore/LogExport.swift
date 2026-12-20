import Foundation

/// The private log as a CSV "for your doctor". Made on the device and shared only when the person chooses to.
public enum LogExport {
    public static let header = "date,time,kind,bristol_type,form,noticed"

    public static func csv(_ log: GutLog, timeZone: TimeZone = .current) -> String {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = timeZone
        date.dateFormat = "yyyy-MM-dd"
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.timeZone = timeZone
        time.dateFormat = "HH:mm"
        var rows = [header]
        for entry in log.entries {
            let noticed = GutNotice.allCases.filter { entry.notices.contains($0) }.map(\.label).joined(separator: "; ")
            let fields = [
                date.string(from: entry.at),
                time.string(from: entry.at),
                entry.type.name,
                entry.bristol.map { String($0.rawValue) } ?? "",
                entry.form?.rawValue ?? "",
                noticed,
            ]
            rows.append(fields.map(escape).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == ";" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
