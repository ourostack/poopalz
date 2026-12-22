import Foundation

/// What became of one send: the server took it, will never take it (any 4xx), or try again later (a 5xx, offline, or
/// no answer).
public enum DiagnosticsSendOutcome: Equatable, Sendable {
    case accepted
    case rejected
    case retryLater

    public init(status: Int) {
        switch status {
        case 200...299: self = .accepted
        // Too many requests and a timeout pass; the report is still good.
        case 408, 429: self = .retryLater
        case 400...499: self = .rejected
        default: self = .retryLater
        }
    }
}

public struct DiagnosticsFlushResult: Equatable, Sendable {
    public let sent: Int
    public let dropped: Int
    public let remaining: Int
}

/// Reports or product events waiting to reach the server, in a JSON file written atomically, so they survive being
/// offline or the app being killed. It holds the newest 50; older ones fall off.
public actor DiagnosticsQueue<Item: Codable & Identifiable & Sendable> where Item.ID == String {
    private let fileURL: URL
    private let capacity: Int
    private var loaded: [Item]?
    private var isFlushing = false

    public init(fileURL: URL, capacity: Int = 50) {
        self.fileURL = fileURL
        self.capacity = capacity
    }

    public func pending() -> [Item] { items }

    /// Adds items the queue does not already hold, then drops the oldest past capacity.
    public func enqueue(_ added: [Item]) {
        let known = Set(items.map(\.id))
        save(Array((items + added.filter { !known.contains($0.id) }).suffix(capacity)))
    }

    /// Forgets everything waiting, for a person who turned reporting off.
    public func clear() { save([]) }

    /// Sends oldest first. An item the server took or refused for good leaves the queue; the first one to fail for now
    /// stops the flush, and it and everything after wait for the next one. A flush during a flush does nothing.
    @discardableResult
    public func flush(using send: @Sendable (Item) async -> DiagnosticsSendOutcome) async -> DiagnosticsFlushResult {
        var sent = 0
        var dropped = 0
        guard !isFlushing else { return DiagnosticsFlushResult(sent: 0, dropped: 0, remaining: items.count) }
        isFlushing = true
        defer { isFlushing = false }
        // Re-read each time, so an item added or cleared during a send is seen.
        while let item = items.first {
            let outcome = await send(item)
            if outcome == .retryLater { break }
            if outcome == .accepted { sent += 1 } else { dropped += 1 }
            save(items.filter { $0.id != item.id })
        }
        return DiagnosticsFlushResult(sent: sent, dropped: dropped, remaining: items.count)
    }

    private var items: [Item] {
        if let loaded { return loaded }
        // A missing or unreadable file is an empty queue; the next save replaces it.
        let decoded = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
        loaded = decoded
        return decoded
    }

    private func save(_ next: [Item]) {
        loaded = next
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(next) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
