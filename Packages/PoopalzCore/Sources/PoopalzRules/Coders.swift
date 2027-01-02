#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension JSONDecoder {
    /// Dates as ISO 8601, with or without fractional seconds, or as Unix seconds or milliseconds.
    public static var poopalz: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: number > 10_000_000_000 ? number / 1000 : number)
            }
            let string = try container.decode(String.self)
            if let date = ISO8601Format.parse(string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(string)")
        }
        return decoder
    }
}

extension JSONEncoder {
    public static var poopalz: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601Format.string(date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

extension Date {
    /// The same moment as it's written down, so a saved time and one in memory compare equal.
    package var toTheMillisecond: Date { asWritten(self) }
}

private func asWritten(_ date: Date) -> Date { ISO8601Format.parse(ISO8601Format.string(date)) ?? date }

package enum ISO8601Format {
    package static func parse(_ string: String) -> Date? {
        if let date = try? Date(string, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)) { return date }
        if let date = try? Date(string, strategy: .iso8601) { return date }
        #if canImport(Darwin)
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: string)
        #else
        return try? Date(string, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .colon))
        #endif
    }

    package static func string(_ date: Date) -> String {
        #if canImport(Darwin)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // The formatter cuts rather than rounds, and a time read from "…120Z" can sit a hair under it.
        return formatter.string(from: date.addingTimeInterval(0.000_01))
        #else
        guard let p = QuickDate.parts(date) else { return date.addingTimeInterval(0.000_01).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
        func padded(_ n: Int, _ digits: Int = 2) -> String { String(repeating: "0", count: digits - String(n).count) + String(n) }
        return "\(padded(p.y, 4))-\(padded(p.m))-\(padded(p.d))T\(padded(p.s / 3600)):\(padded(p.s / 60 % 60)):\(padded(p.s % 60)).\(padded(p.ms, 3))Z"
        #endif
    }
}
