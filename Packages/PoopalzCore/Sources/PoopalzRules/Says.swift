#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// What your pals get when you send one: a line of ours, or your own words.
public struct Says: Codable, Sendable, Equatable {
    /// Which of our lines, so they get the one you saw. Its place in this build's list, as a newer API may know more.
    public var line: Int?
    public var words: String?

    public init(line: Int? = nil, words: String? = nil) { (self.line, self.words) = (line, words) }

    /// The API's limit. An emoji can be several of these.
    public static let longest = 100
    /// `lines.json`, which the API reads too. It's built into the code, as a web page has no bundle to open.
    private static let lines = (try? JSONDecoder().decode([String: [String]].self, from: Data(PackageResources.lines_json))) ?? [:]

    /// How many there are for a kind.
    public static func count(for type: PooType) -> Int { lines[type.rawValue]?.count ?? 0 }

    /// One of our lines, but not the last one you sent.
    public static func any(for type: PooType, after last: Int?) -> Int {
        (0..<max(1, count(for: type))).filter { $0 != last }.randomElement() ?? 0
    }

    /// A line as your pals see it, with your name in it.
    public static func line(_ number: Int, for type: PooType, name: String) -> String {
        guard let all = lines[type.rawValue], !all.isEmpty else { return "" }
        return all[number % all.count].split(separator: "{name}", omittingEmptySubsequences: false).joined(separator: name)
    }
}
