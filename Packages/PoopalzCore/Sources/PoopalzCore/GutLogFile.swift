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

    /// Where drops logged by nobody in particular wait, when ``url`` is already someone's.
    public var loose: GutLogFile { GutLogFile(url: url.deletingLastPathComponent().appendingPathComponent("loose-gut-log.json")) }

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

    /// Saves `log` along with whatever the file already holds, and returns the two together. A damaged file is moved
    /// aside, never written over. One that can't be read for now, as before the phone's first unlock, makes this throw.
    public func add(_ log: GutLog) throws -> GutLog {
        guard exists else {
            try save(log)
            return log
        }
        let data = try Data(contentsOf: url)
        var both = log
        if let saved = try? JSONDecoder.poopalz.decode(GutLog.self, from: data) {
            both = GutLog.merging(phone: log, server: saved)
        } else {
            try FileManager.default.moveItem(at: url, to: url.appendingPathExtension(Self.damaged + UUID().uuidString))
        }
        try save(both)
        return both
    }

    private static let damaged = "damaged-"

    /// Deletes the log, and any damaged one moved aside from here.
    public func delete() throws {
        let folder = url.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix("\(url.lastPathComponent).\(Self.damaged)") { try FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        if exists { try FileManager.default.removeItem(at: url) }
    }
}
