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

    /// Where drops logged by nobody in particular wait for whoever signs in, if ``url`` was someone's when the first was logged.
    public var loose: GutLogFile { GutLogFile(url: url.deletingLastPathComponent().appendingPathComponent("loose-gut-log.json")) }

    /// Everyone with a shelf here, even if all that's on it is a damaged log moved aside.
    /// Throws when the folder can't be listed, which is not the same as nobody having one.
    public func shelved() throws -> [String] { try beside().compactMap(Self.shelfOwner) }

    /// Whose shelf this is, if it's one.
    public var shelfOwner: String? { Self.shelfOwner(url.lastPathComponent) }

    private static func shelfOwner(_ name: String) -> String? {
        guard name.hasPrefix("gut-log-"), let end = name.range(of: ".json.\(damaged)") ?? name.range(of: ".json", options: [.anchored, .backwards]) else { return nil }
        return String(name[..<end.lowerBound].dropFirst("gut-log-".count))
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func load() throws -> GutLog {
        guard exists else { return GutLog() }
        let data = try Data(contentsOf: url)
        return try JSONDecoder.poopalz.decode(GutLog.self, from: data)
    }

    public func save(_ log: GutLog) throws { try write(JSONEncoder.poopalz.encode(log)) }

    /// Nil when there's no file. One that's there but can't be read makes this throw.
    func bytes() throws -> [UInt8]? { exists ? Array(try Data(contentsOf: url)) : nil }

    func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    /// Moves a damaged log out of the way, so it's never written over.
    func setAside() throws { try FileManager.default.moveItem(at: url, to: url.appendingPathExtension(Self.damaged + UUID().uuidString)) }

    private static let damaged = "damaged-"

    /// The names of all the files in its folder.
    private func beside() throws -> [String] {
        let folder = url.deletingLastPathComponent().path
        return FileManager.default.fileExists(atPath: folder) ? try FileManager.default.contentsOfDirectory(atPath: folder) : []
    }

    /// The damaged logs moved aside from here.
    private func asides() throws -> [URL] {
        try beside().filter { $0.hasPrefix("\(url.lastPathComponent).\(Self.damaged)") }.map(url.deletingLastPathComponent().appendingPathComponent)
    }

    /// Which of these entries are, or ever were, in this log, and which of those were deleted from it. It looks for their ids
    /// in the text, so a damaged log still says. Throws when a file can't be read at all.
    public func mentions(of ids: Set<String>) throws -> (all: Set<String>, deleted: Set<String>) {
        var (all, deleted): (Set<String>, Set<String>) = ([], [])
        // The log itself first: one moved aside meanwhile is then either read here or among the others.
        var texts = exists ? [try Data(contentsOf: url)] : []
        texts += try asides().map { try Data(contentsOf: $0) }
        for text in texts {
            all.formUnion(ids.subtracting(all).filter { text.range(of: Data($0.utf8)) != nil })
            // Only a deleted one's id is ever a key.
            deleted.formUnion(all.subtracting(deleted).filter { text.range(of: Data("\"\($0)\":".utf8)) != nil })
        }
        return (all, deleted)
    }

    public var isReadable: Bool { (try? mentions(of: [])) != nil }

    /// Deletes the log, and any damaged one moved aside from here.
    public func delete() throws {
        for file in try asides() { try FileManager.default.removeItem(at: file) }
        if exists { try FileManager.default.removeItem(at: url) }
    }
}
