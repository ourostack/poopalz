import Foundation

extension Outbox {
    /// What to do with a queued drop after a send failed.
    public enum Disposition: Equatable, Sendable {
        /// Try again later (offline, server trouble, signed out, rate limited).
        case retry
        /// The API will never take it (stale, not a pal any more, invalid): let it go.
        case drop
    }

    public static func disposition(for error: any Error) -> Disposition {
        guard let error = error as? PoopalzServiceError else { return .retry }
        switch error {
        case .unreachable, .signedOut, .badResponse: return .retry
        case .api(let status, _, _): return status == 401 || status == 408 || status == 429 || status >= 500 ? .retry : .drop
        }
    }
}

/// Reads and writes the outbox as JSON.
public struct OutboxFile: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// Where one account's drops wait, whoever is signed in on this phone.
    public func shelf(for accountID: String) -> OutboxFile {
        OutboxFile(url: url.deletingLastPathComponent().appendingPathComponent("outbox-\(accountID).json"))
    }

    /// Everyone with a shelf here.
    public var shelved: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
        return names.filter { $0.hasPrefix("outbox-") && $0.hasSuffix(".json") }.map { String($0.dropFirst("outbox-".count).dropLast(".json".count)) }
    }

    public func delete() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    public func load() -> Outbox {
        guard let data = try? Data(contentsOf: url) else { return Outbox() }
        return (try? JSONDecoder.poopalz.decode(Outbox.self, from: data)) ?? Outbox()
    }

    public func save(_ outbox: Outbox) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder.poopalz.encode(outbox).write(to: url, options: .atomic)
    }
}
