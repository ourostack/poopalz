import Foundation

/// Reads and writes the private log as JSON in one file, encrypted at rest by the system until first unlock.
public struct GutLogFile: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// The default place: Application Support/Poopalz/gut-log.json. Never sync it with CloudKit, and keep it
    /// out of iCloud Backup: App Review 5.1.3(ii) bars health data in iCloud. ``LogBackup`` takes it to a new phone.
    public static func standard() throws -> GutLogFile {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return GutLogFile(url: outOfBackup(base.appendingPathComponent("Poopalz", isDirectory: true)).appendingPathComponent("gut-log.json"))
    }

    /// Marked on the folder, because each save replaces the file and its mark. If iOS won't take the mark, the log still
    /// has to open, and the next launch tries again.
    static func outOfBackup(_ folder: URL) -> URL {
        var marked = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? marked.setResourceValues(values)
        return folder
    }

    /// Where another person's log waits while someone else is signed in on this phone.
    public func shelf(for accountID: String) -> GutLogFile {
        GutLogFile(url: url.deletingLastPathComponent().appendingPathComponent("gut-log-\(accountID).json"))
    }

    /// Everyone with a shelf here.
    public var shelved: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
        return names.filter { $0.hasPrefix("gut-log-") && $0.hasSuffix(".json") }.map { String($0.dropFirst("gut-log-".count).dropLast(".json".count)) }
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func load() throws -> GutLog {
        guard exists else { return GutLog() }
        let data = try Data(contentsOf: url)
        return try JSONDecoder.poopalz.decode(GutLog.self, from: data)
    }

    public func save(_ log: GutLog) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder.poopalz.encode(log)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    public func delete() throws {
        if exists { try FileManager.default.removeItem(at: url) }
    }
}
