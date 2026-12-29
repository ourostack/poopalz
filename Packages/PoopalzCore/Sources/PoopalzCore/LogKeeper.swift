/// The log in memory, and its saves, done in pieces. It never touches a file itself: it says what it wants next, and
/// the app does that and comes back. Between any two calls the app can answer a tap, which may change the log.
///
/// A save takes the log as it was, adds what the file holds, and writes the two whole. If the log changed meanwhile it
/// goes round again, so nothing logged during a save is left out of the file or out of memory.
///
/// To save, call ``next(_:)`` with `.go`, do what it asks and tell it how that went, until it says `.saved` or `.failed`.
/// While ``saving`` is true there's no need to start another: the one under way takes in what's new.
public struct LogKeeper {
    public enum Want: Equatable, Sendable { case read, write([UInt8]), setAside, pause, saved, failed }
    public enum Got: Sendable { case go, file([UInt8]?), done, refused }
    private enum Doing { case nothing, readFile, reading, asideFile, merging, writing, writeFile }

    public private(set) var log: GutLog
    /// How many changes there have been, and how many of them the file has.
    public private(set) var changes = 0, kept = 0
    private var taken = 0, snapshot = GutLog(), doing = Doing.nothing
    // Changed where they are: a copy of one would copy the whole log at every piece.
    private var reader: LogReader?, merger: LogMerger?, writer: LogWriter?
    private let piece: Int

    public var saving: Bool { doing != .nothing }

    public init(_ log: GutLog, piece: Int) { (self.log, self.piece) = (log, piece) }

    public mutating func change(_ how: (inout GutLog) -> Void) { how(&log); changes += 1 }

    public mutating func next(_ got: Got) -> Want {
        switch (doing, got) {
        case (.nothing, _): return begin()
        case (.readFile, .file(let bytes?)):
            reader = LogReader(bytes); doing = .reading
            return .pause
        case (.readFile, .file(nil)), (.asideFile, .done):
            writer = LogWriter(snapshot); doing = .writing
            return .pause
        case (.reading, _):
            guard reader!.step(piece) else { return .pause }
            defer { reader = nil }
            // A damaged file is moved aside, never written over.
            guard let saved = try? reader!.get() else { doing = .asideFile; return .setAside }
            merger = LogMerger(phone: snapshot, server: saved); doing = .merging
            return .pause
        case (.merging, _):
            guard merger!.step(piece * 3) else { return .pause }
            snapshot = merger!.log; merger = nil
            writer = LogWriter(snapshot); doing = .writing
            return .pause
        case (.writing, _):
            guard writer!.step(piece) else { return .pause }
            defer { writer = nil }
            doing = .writeFile
            return .write(writer!.bytes)
        case (.writeFile, .done):
            kept = taken
            guard taken == changes else { return begin() }
            log = snapshot; doing = .nothing
            return .saved
        default: // A file that can't be read or written for now is left alone.
            doing = .nothing
            return .failed
        }
    }

    /// Drops the save under way, as when the log is deleted or someone else signs in. A write already handed out has to
    /// finish before its file is deleted, or it would bring the log back.
    public mutating func stop() { doing = .nothing; (reader, merger, writer) = (nil, nil, nil) }

    private mutating func begin() -> Want {
        (snapshot, taken) = (log, changes)
        doing = .readFile
        return .read
    }
}
