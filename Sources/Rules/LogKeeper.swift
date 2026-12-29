/// The log in memory, and its saves, done in pieces. It never touches a file itself: it says what it wants next, and
/// the brain does that and comes back. Between any two calls the brain can answer a tap, which may change the log.
///
/// A save takes the log as it was, adds what the file holds, and writes the two whole. If the log changed meanwhile it
/// goes round again, so nothing logged during a save is left out of the file or out of memory.
public struct LogKeeper {
    public enum Want: Equatable, Sendable { case read, write([UInt8]), setAside, pause, saved, failed }
    public enum Got: Sendable { case go, file([UInt8]?), done, refused }
    private enum Doing { case nothing, readFile, reading(LogReader), asideFile, merging(LogMerger), writing(LogWriter, GutLog), writeFile(GutLog) }

    public private(set) var log: GutLog
    /// How many changes there have been, and how many of them the file has.
    public private(set) var changes = 0, kept = 0
    private var taken = 0, snapshot = GutLog(), doing = Doing.nothing
    private let piece: Int

    public init(_ log: GutLog, piece: Int) { (self.log, self.piece) = (log, piece) }

    public mutating func change(_ how: (inout GutLog) -> Void) { how(&log); changes += 1 }

    public mutating func next(_ got: Got) -> Want {
        // Moved out and put back, so a piece never copies the whole log.
        let now = doing
        doing = .nothing
        switch (now, got) {
        case (.nothing, _):
            (snapshot, taken) = (log, changes)
            doing = .readFile
            return .read
        case (.readFile, .file(let bytes?)): doing = .reading(LogReader(bytes)); return .pause
        case (.readFile, .file(nil)), (.asideFile, .done): doing = .writing(LogWriter(snapshot), snapshot); return .pause
        case (.reading(var reader), _):
            guard reader.step(piece) else { doing = .reading(reader); return .pause }
            // A damaged file is moved aside, never written over.
            guard let saved = try? reader.get() else { doing = .asideFile; return .setAside }
            doing = .merging(LogMerger(phone: snapshot, server: saved)); return .pause
        case (.merging(var merger), _):
            guard merger.step(piece * 3) else { doing = .merging(merger); return .pause }
            doing = .writing(LogWriter(merger.log), merger.log); return .pause
        case (.writing(var writer, let both), _):
            guard writer.step(piece) else { doing = .writing(writer, both); return .pause }
            doing = .writeFile(both); return .write(writer.bytes)
        case (.writeFile(let both), .done):
            kept = taken
            if taken == changes { log = both; return .saved }
            (snapshot, taken) = (log, changes)
            doing = .readFile
            return .read
        default: return .failed // A file that can't be read for now is left alone.
        }
    }
}
