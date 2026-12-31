import Foundation

/// One private log and its file. A change is in `log` at once, and gets saved in pieces with time for a tap between any two.
///
/// Only this may write or delete its file, so never have two for the same one.
@MainActor public final class SavedLog {
    /// How many entries to do between two chances for a tap. At 32, a log of 1,500 holds the main thread for 2 to 3 ms at a time.
    public static let piece = 32

    public let file: GutLogFile
    /// Whether the last try didn't work, so the file isn't what it should be. The next change tries again, and so does ``retry()``.
    public private(set) var failed = false
    /// Whether there's a file that couldn't be read, as before the phone's first unlock. `log` is then without what it holds.
    public private(set) var unread = false
    /// Whether the file still has to be deleted.
    public private(set) var erasing = false

    private var keeper: LogKeeper
    private var task: Task<Void, Never>?
    private var whenErased: (@MainActor () -> Void)?
    private let piece: Int
    private let io: IO
    private let changed: @MainActor (SavedLog) -> Void
    private let onStep: @MainActor (LogKeeper.Want) async -> Void

    public var log: GutLog { keeper.log }
    public var busy: Bool { task != nil }

    /// Opens the file. `changed` hears of a new `log`, and of saves that begin and end. `beforeFile` runs before each time the
    /// file is read, written or deleted, so a test can hold it up.
    public convenience init(_ file: GutLogFile, beforeFile: @escaping @MainActor () async -> Void = {}, changed: @escaping @MainActor (SavedLog) -> Void = { _ in }) {
        self.init(file, piece: Self.piece, io: IO(file, before: beforeFile), changed: changed)
    }

    /// What it does with the file, away from the main thread.
    struct IO: Sendable {
        var read: @Sendable () async throws -> [UInt8]?
        var write: @Sendable ([UInt8]) async throws -> Void
        var setAside: @Sendable () async throws -> Void
        var delete: @Sendable () async throws -> Void

        init(_ file: GutLogFile, before: @escaping @MainActor () async -> Void = {}) {
            read = { await before(); return try file.bytes() }
            write = { await before(); try file.write(Data($0)) }
            setAside = { await before(); try file.setAside() }
            delete = { await before(); try file.delete() }
        }
    }

    init(_ file: GutLogFile, piece: Int, io: IO, changed: @escaping @MainActor (SavedLog) -> Void = { _ in },
         onStep: @escaping @MainActor (LogKeeper.Want) async -> Void = { _ in }) {
        (self.file, self.piece, self.io, self.changed, self.onStep) = (file, piece, io, changed, onStep)
        let saved = try? file.load()
        keeper = LogKeeper(saved ?? GutLog(), piece: piece)
        unread = saved == nil
    }

    /// Changes the log and saves it. `how` can run twice: see ``LogKeeper/change(_:)``.
    public func change(_ how: @escaping (inout GutLog) -> Void) {
        keeper.change(how)
        start()
    }

    /// Empties the log at once, and deletes its file once a write that's already going has ended. A change from here on
    /// starts a new log. If the file can't be deleted, what it holds never comes back into `log`. `then` runs once it has been,
    /// however many tries that takes, and before anything new is written there.
    public func erase(then: (@MainActor () -> Void)? = nil) {
        whenErased = then ?? whenErased
        keeper = LogKeeper(GutLog(), piece: piece)
        (erasing, failed, unread) = (true, false, false)
        start()
    }

    public func retry() { if failed { start() } }

    /// Waits until there's nothing left to do. False when it couldn't be done.
    @discardableResult public func saved() async -> Bool {
        while let task { await task.value }
        return !failed
    }

    private func start() {
        task = task ?? Task {
            repeat { failed = await !work() } while !failed && isBehind
            task = nil
            changed(self)
        }
        changed(self)
    }

    private var isBehind: Bool { erasing || keeper.kept != keeper.changes }

    private func work() async -> Bool {
        while isBehind {
            if erasing {
                let io = io
                guard (try? await Task.detached { try await io.delete() }.value) != nil else { return false }
                erasing = false
                whenErased?()
                whenErased = nil
            } else if let number = keeper.save() {
                guard await save(number) else { return false }
            }
        }
        return true
    }

    /// An erase meanwhile ends this early. That's no failure: what's next is up to `work`.
    private func save(_ number: Int) async -> Bool {
        var got = LogKeeper.Got.go
        while let want = keeper.next(got, of: number) {
            switch want {
            case .saved:
                unread = false
                return true
            case .failed: return false
            // What the file held may be in the log now.
            case .write: changed(self)
            case .read, .setAside, .pause: break
            }
            await onStep(want)
            got = await done(want)
        }
        return true
    }

    private func done(_ want: LogKeeper.Want) async -> LogKeeper.Got {
        let io = io
        do {
            switch want {
            case .read: return .file(try await Task.detached { try await io.read() }.value)
            case .write(let bytes): try await Task.detached { try await io.write(bytes) }.value
            case .setAside: try await Task.detached { try await io.setAside() }.value
            case .pause, .saved, .failed:
                await Task.yield()
                return .go
            }
            return .done
        } catch { return .refused }
    }
}
