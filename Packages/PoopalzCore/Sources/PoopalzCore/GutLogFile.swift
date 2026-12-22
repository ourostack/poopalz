import Foundation

/// Reads and writes the private log as JSON in one file, encrypted at rest by the system until first unlock.
public struct GutLogFile: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// The default place: Application Support/Poopalz/gut-log.json. It must stay in the iPhone's own backup, which is
    /// how the log reaches a new phone. Never sync it with CloudKit: App Review 5.1.3(ii) bars health data in iCloud.
    public static func standard() throws -> GutLogFile {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return GutLogFile(url: base.appendingPathComponent("Poopalz", isDirectory: true).appendingPathComponent("gut-log.json"))
    }

    public func load() throws -> GutLog {
        guard FileManager.default.fileExists(atPath: url.path) else { return GutLog() }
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
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
