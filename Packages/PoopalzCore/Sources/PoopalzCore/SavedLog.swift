import Foundation

/// Owns the saves for one file. Changes must be repeatable, as described by `LogKeeper.change`.
@MainActor public final class SavedLog {
    public enum EraseError: Error { case alreadyErasing }
    public let file: GutLogFile
    private var keeper: LogKeeper
    private var task: Task<Void, Never>?
    private(set) var erasing = false
    private var duringErase: [(inout GutLog) -> Void] = []
    private let io: IO
    private let onLog: @MainActor (GutLog) -> Void
    private let onSaving: @MainActor (Bool, Bool) -> Void
    private let onStep: @MainActor (LogKeeper.Want) async -> Void

    public private(set) var failed = false
    public var log: GutLog { keeper.log }
    public var saving: Bool { task != nil }

    public convenience init(file: GutLogFile, log: GutLog = GutLog(), piece: Int,
                            onLog: @escaping @MainActor (GutLog) -> Void = { _ in },
                            onSaving: @escaping @MainActor (Bool, Bool) -> Void = { _, _ in }) {
        self.init(file: file, log: log, piece: piece, io: IO(file), onLog: onLog, onSaving: onSaving)
    }

    struct IO: Sendable {
        var read: @Sendable () async throws -> [UInt8]?
        var write: @Sendable ([UInt8]) async throws -> Void
        var setAside: @Sendable () async throws -> Void
        var delete: @Sendable () async throws -> Void

        init(_ file: GutLogFile) {
            read = {
                do { return Array(try Data(contentsOf: file.url)) }
                catch {
                    let error = error as NSError
                    if error.domain == NSCocoaErrorDomain && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) { return nil }
                    throw error
                }
            }
            write = { bytes in
                try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                #if os(iOS)
                try Data(bytes).write(to: file.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                #else
                try Data(bytes).write(to: file.url, options: .atomic)
                #endif
            }
            setAside = {
                try FileManager.default.moveItem(at: file.url, to: file.url.appendingPathExtension("damaged-" + UUID().uuidString))
            }
            delete = { try file.delete() }
        }
    }

    init(file: GutLogFile, log: GutLog, piece: Int, io: IO,
         onLog: @escaping @MainActor (GutLog) -> Void = { _ in },
         onSaving: @escaping @MainActor (Bool, Bool) -> Void = { _, _ in },
         onStep: @escaping @MainActor (LogKeeper.Want) async -> Void = { _ in }) {
        self.file = file
        keeper = LogKeeper(log, piece: piece)
        self.io = io
        self.onLog = onLog
        self.onSaving = onSaving
        self.onStep = onStep
        self.piece = piece
    }

    private let piece: Int

    public func change(_ how: @escaping (inout GutLog) -> Void) {
        keeper.change(how)
        if erasing { duringErase.append(how) }
        onLog(keeper.log)
        if !erasing { start() }
    }

    public func retry() { if !erasing { start() } }

    private func start() {
        guard task == nil, let number = keeper.save() else { return }
        onSaving(true, failed)
        task = Task { await run(number) }
    }

    private func run(_ number: Int) async {
        var got = LogKeeper.Got.go
        while let want = keeper.next(got, of: number) {
            onLog(keeper.log)
            switch want {
            case .saved, .failed:
                failed = want == .failed
                task = nil
                onSaving(false, failed)
                return
            default: break
            }
            await onStep(want)
            guard keeper.saving else { break }
            switch want {
            case .pause:
                await Task.yield()
                got = .go
            case .read:
                let io = io
                do { got = .file(try await Task.detached { try await io.read() }.value) }
                catch { got = .refused }
            case .write(let bytes):
                let io = io
                do { try await Task.detached { try await io.write(bytes) }.value; got = .done }
                catch { got = .refused }
            case .setAside:
                let io = io
                do { try await Task.detached { try await io.setAside() }.value; got = .done }
                catch { got = .refused }
            case .saved, .failed: break
            }
        }
        task = nil
        onSaving(false, failed)
    }

    /// Waits for the current save, including changes made while it is running.
    public func saved() async -> Bool {
        while let task { await task.value }
        return !erasing && !failed
    }

    /// Waits for any handed-out write before deleting the file.
    public func erase() async throws {
        guard !erasing else { throw EraseError.alreadyErasing }
        erasing = true
        keeper.stop()
        if let task { await task.value }
        let io = io
        do {
            try await Task.detached { try await io.delete() }.value
            keeper = LogKeeper(GutLog(), piece: piece)
            failed = false
            let changes = duringErase
            duringErase = []
            erasing = false
            for change in changes { keeper.change(change) }
            onLog(keeper.log)
            if !changes.isEmpty { start() }
        } catch {
            let kept = keeper.log
            keeper = LogKeeper(kept, piece: piece)
            duringErase = []
            erasing = false
            failed = true
            start()
            throw error
        }
    }
}
