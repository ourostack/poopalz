/// The log in memory, and its saves, done in pieces. It never touches a file itself: it says what it wants next, and
/// the app does that and comes back. Between any two calls the app can answer a tap, which may change the log.
///
/// A save reads the file, adds what it holds to the log, and writes the two whole. If the log changes meanwhile it goes
/// round again, so nothing done during a save is left out of the file or out of memory.
///
/// To save, call ``save()``, then ``next(_:of:)`` with that number and `.go`. Do what it asks and tell it how that went,
/// until it says `.saved`, `.failed` or nothing. The app does its file work one job at a time, in the order asked.
public struct LogKeeper {
    /// `.failed`: not everything is in the file yet. The log is still here to save later.
    public enum Want: Equatable, Sendable { case read, write([UInt8]), setAside, pause, saved, failed }
    /// `.file(nil)` means there is no file. One that's there but can't be read is `.refused`, or it would be written over.
    public enum Got: Sendable { case go, file([UInt8]?), done, refused }
    private enum Doing { case nothing, start, readFile, reading, asideFile, merging, writing, writeFile }

    public private(set) var log: GutLog
    /// How many changes there have been, and how many of them the file has.
    public private(set) var changes = 0, kept = 0
    private var number = 0, taken = 0, doing = Doing.nothing
    /// The log as it was when the last write began, or at the start, and each change since. The file's entries are merged into the first, and
    /// the changes made again on that. So clearing the log clears what only the file knew about too.
    private var base: GutLog, since: [(inout GutLog) -> Void] = []
    // Changed where they are: a copy of one would copy the whole log at every piece.
    private var reader: LogReader?, merger: LogMerger?, writer: LogWriter?
    private let piece: Int

    /// `piece` is how many entries to do between two chances for a tap.
    public init(_ log: GutLog, piece: Int) { (self.log, base, self.piece) = (log, log, max(1, piece)) }

    public var saving: Bool { doing != .nothing }

    /// Changes the log. `how` can run twice, the second time on a log that holds more. So change what it's given and never
    /// put another log in its place: for a backup, `$0 = GutLog.merging(phone: $0, server: backup)`. Find entries by id, make
    /// new ids and read the clock before this, and do nothing else in there.
    ///
    /// Only this may write its file. An edit to an entry that something else deleted there would be lost.
    public mutating func change(_ how: @escaping (inout GutLog) -> Void) {
        how(&log); changes += 1
        since.append(how)
    }

    /// The number of a new save, or nil if one is under way, which takes in what's new by itself.
    public mutating func save() -> Int? {
        guard !saving else { return nil }
        number += 1; doing = .start
        return number
    }

    /// Drops the save under way, as when the log is deleted or someone else signs in. A write already handed out has to
    /// finish before its file is deleted, or it would bring the log back.
    public mutating func stop() { end() }

    /// What save number `save` wants next. Nil if it was stopped, or ended already: there's nothing more to do for it.
    public mutating func next(_ got: Got, of save: Int) -> Want? {
        guard saving, save == number else { return nil }
        switch (doing, got) {
        case (.start, .go): return begin()
        case (.readFile, .file(let bytes?)):
            reader = LogReader(bytes); doing = .reading
            return .pause
        case (.readFile, .file(nil)), (.asideFile, .done): return write()
        case (.reading, .go):
            guard reader!.step(piece) else { return .pause }
            let saved = try? reader!.get()
            reader = nil
            // A damaged file is moved aside, never written over.
            guard let saved else { doing = .asideFile; return .setAside }
            merger = LogMerger(phone: base, server: saved); doing = .merging
            return .pause
        case (.merging, .go):
            guard merger!.step(piece * 3) else { return .pause }
            log = merger!.log; merger = nil
            for how in since { how(&log) }
            return write()
        case (.writing, .go):
            guard writer!.step(piece) else { return .pause }
            // Something JSON can't hold. The file stays as it was.
            guard !writer!.failed else { return end(.failed) }
            let bytes = writer!.bytes
            writer = nil; doing = .writeFile
            return .write(bytes)
        case (.writeFile, .done):
            kept = taken
            return taken == changes ? end(.saved) : begin()
        default: return end(.failed) // A file that can't be read or written for now is left alone.
        }
    }

    private mutating func begin() -> Want { doing = .readFile; return .read }

    /// The log as it is now goes to the file.
    private mutating func write() -> Want {
        (base, since, taken) = (log, [], changes)
        writer = LogWriter(log); doing = .writing
        return .pause
    }

    @discardableResult private mutating func end(_ how: Want = .failed) -> Want {
        doing = .nothing; (reader, merger, writer) = (nil, nil, nil)
        return how
    }
}
