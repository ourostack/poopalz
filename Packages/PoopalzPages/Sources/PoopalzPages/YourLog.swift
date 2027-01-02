#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The private log of whoever is signed in on this phone, for any page that shows or changes it. The page passes on `shown`,
/// each change and the answers, and returns the job each gives back. It can show the log as soon as there is one. Once there's
/// no next job, `isUnsaved` says whether the phone has every change, so say a poo is saved only then. A page that closes
/// before loses the change. Taking a poo out of the log doesn't take it from your pals: see `deletePoo` in `AppModel.swift`.
///
/// Its files and settings are the iPhone app's, and so are its rules for whose each one is: `claimLog` in `AppModel.swift`.
/// Every save reads the file first and adds to what's there, so two pages can each have one of these.
struct YourLog {
    enum State: Equatable {
        /// Nobody is signed in, so the page keeps its made-up log.
        case nobody
        /// The phone hasn't said yet.
        case reading
        case open
        /// It can't be read for now, or the phone can't say who is signed in. Never show a made-up log for it.
        case unread
    }

    private(set) var state = State.nobody
    var log: GutLog? { keeper?.log }
    /// The account id of whoever is signed in.
    var id: String? { who.id }
    /// What whoever is signed in is called.
    var name: String? { if case .you(let you) = who { you.name } else { nil } }
    /// There is a change the phone doesn't have.
    var isUnsaved: Bool { keeper.map { $0.kept != $0.changes } ?? false }
    /// The log here is the one the phone has. It isn't from when the page shows again until the file has been read again, which may
    /// fail, and another page may have changed it.
    var isAsSaved: Bool { isReadAgain && !isUnsaved }
    private var isReadAgain = false
    /// It still has something to ask the phone.
    var isBusy: Bool { doing != nil }

    private enum Step {
        case account, owner, lastHere, looseOwner, isLooseThere, claimMain, claimLoose, sayHere
        case open, shelf, loose
        case read, setAside, write
        case dropShelf, dropLoose, forgetLoose
    }

    /// More poos than any log has, as a page has nothing to do between two pieces.
    private static let all = 100_000_000
    private static let main = "gut-log.json", looseFile = "loose-gut-log.json"
    private static let ownerKey = "poopalz.logOwner", lastHereKey = "poopalz.lastHere", looseOwnerKey = "poopalz.looseOwner"

    private var who = YouAndPals.Who.nobody
    /// The last job has its own number, so a late answer to an older one, maybe about somebody else, changes nothing.
    private var doing: (id: String, step: Step)?
    private var count = 0
    private var owner: String?, lastHere: String?, looseOwner: String?
    private var keeper: LogKeeper?
    /// Whose log the keeper has.
    private var keeps: String?
    private var save = 0
    private var file = ""
    /// What the file held when it was last read, and the damaged one there's a copy of.
    private var held = Data(), copied: Data?
    /// Other files of theirs whose poos are in the log, to delete once it's saved.
    private var foldedShelf = false, foldedLoose = false

    static func isMine(_ id: String) -> Bool { id.hasPrefix("your-log-") }

    /// Looks again, because somebody may have signed in or out, or another page may have changed the log. It also tries again to
    /// save what couldn't be.
    mutating func shown() -> Job {
        keeper?.stop()
        isReadAgain = false
        if keeper == nil, state != .nobody || count == 0 { state = .reading }
        (foldedShelf, foldedLoose) = (false, false)
        return setting("poopalz.account", .account)
    }

    /// Changes the log and saves it. Nil while it's busy, when that takes this in too. `how` can run twice: see `LogKeeper.change`.
    mutating func change(_ how: @escaping (inout GutLog) -> Void) -> Job? {
        guard keeper != nil else { return nil }
        keeper?.change(how)
        return isBusy ? nil : startSaving()
    }

    /// The next job, when this was one of its own.
    mutating func answer(_ id: String, _ outcome: Outcome) -> Job? {
        guard let doing, doing.id == id else { return nil }
        self.doing = nil
        switch doing.step {
        case .account:
            who = .init(outcome, before: who)
            if who.id != keeps { (keeper, keeps, state) = (nil, nil, .reading) }
            switch who {
            case .you: return setting(Self.ownerKey, .owner)
            case .nobody: state = .nobody
            case .unclear: state = .unread
            }
            return nil
        case .owner:
            guard let said = text(outcome) else { return giveUp() }
            owner = said
            return setting(Self.lastHereKey, .lastHere)
        case .lastHere:
            guard let said = text(outcome) else { return giveUp() }
            lastHere = said
            return setting(Self.looseOwnerKey, .looseOwner)
        case .looseOwner:
            guard let said = text(outcome) else { return giveUp() }
            looseOwner = said
            return claim()
        case .isLooseThere:
            if outcome == .failed("missing") { return sayHere() }
            return say(Self.looseOwnerKey, .claimLoose)
        case .claimMain:
            guard case .value = outcome else { return giveUp() }
            owner = who.id
            return claimLoose()
        case .claimLoose:
            guard case .value = outcome else { return giveUp() }
            looseOwner = who.id
            return sayHere()
        case .sayHere:
            guard case .value = outcome else { return giveUp() }
            return openFile()
        case .open:
            guard let found = bytes(outcome) else { return giveUp() }
            // What couldn't be saved is only here, and the save adds what the file holds. A damaged file is moved aside by it too.
            if !isUnsaved { keeper = LogKeeper(found.flatMap(Self.read) ?? GutLog(), piece: Self.all) }
            keeps = who.id
            return owner == who.id ? read(shelf, .shelf) : readLoose()
        case .shelf:
            foldedShelf = fold(outcome)
            return readLoose()
        case .loose:
            foldedLoose = fold(outcome)
            return opened()
        case .read:
            guard let found = bytes(outcome) else { return carryOn(.refused) }
            held = found ?? Data()
            return carryOn(.file(found.map(Array.init)))
        case .setAside:
            guard case .value = outcome else { return carryOn(.refused) }
            copied = held
            return carryOn(.done)
        case .write:
            guard case .value = outcome else { return carryOn(.refused) }
            return carryOn(.done)
        case .dropShelf:
            foldedShelf = false
            return tidy()
        case .dropLoose:
            foldedLoose = false
            // Its owner stays until it's gone, so it never goes to the next person.
            if case .value = outcome { return ask("setting-delete", "key", Self.looseOwnerKey, .forgetLoose) }
            return tidy()
        case .forgetLoose: return tidy()
        }
    }

    // MARK: Whose each file is

    private var shelf: String { "gut-log-\(who.id ?? "").json" }

    /// What nobody in particular logged goes to whoever signs in next. That is said before anything moves, so if the app closes
    /// halfway the rest still goes to them.
    private mutating func claim() -> Job {
        guard lastHere == "" || lastHere == nil && owner == nil else { return sayHere() }
        return owner == nil ? say(Self.ownerKey, .claimMain) : claimLoose()
    }

    private mutating func claimLoose() -> Job { looseOwner == nil ? read(Self.looseFile, .isLooseThere) : sayHere() }

    private mutating func sayHere() -> Job { lastHere == who.id ? openFile() : say(Self.lastHereKey, .sayHere) }

    private mutating func openFile() -> Job {
        file = owner == who.id ? Self.main : shelf
        return read(file, .open)
    }

    private mutating func readLoose() -> Job? { looseOwner == who.id ? read(Self.looseFile, .loose) : opened() }

    /// Adds another file of theirs to the log. False when it isn't there, or can't be read and has to wait.
    private mutating func fold(_ outcome: Outcome) -> Bool {
        guard let log, let found = bytes(outcome)?.flatMap(Self.read) else { return false }
        if GutLog.merging(phone: log, server: found) != log { keeper?.change { $0 = GutLog.merging(phone: $0, server: found) } }
        return true
    }

    private mutating func opened() -> Job? {
        (state, isReadAgain) = (.open, true)
        return isUnsaved ? startSaving() : tidy()
    }

    /// What's on the screen already stays there.
    private mutating func giveUp() -> Job? {
        if keeper == nil { state = .unread }
        return nil
    }

    // MARK: Saving

    private mutating func startSaving() -> Job? {
        guard let number = keeper?.save() else { return nil }
        save = number
        return carryOn(.go)
    }

    private mutating func carryOn(_ got: LogKeeper.Got) -> Job? {
        var got = got
        while let want = keeper?.next(got, of: save) {
            switch want {
            case .pause: got = .go
            case .read: return read(file, .read)
            case .write(let bytes): return write(Data(bytes), to: file, .write)
            case .setAside:
                // The phone has no job that moves a file. So it's copied, and only then written over.
                if copied != held { return write(held, to: "\(file).damaged-\(UUID().uuidString)", .setAside) }
                got = .done
            case .saved: return tidy()
            case .failed: return nil
            }
        }
        return nil
    }

    /// Deletes what's in the log by now, then saves what changed meanwhile.
    private mutating func tidy() -> Job? {
        if isUnsaved { return startSaving() }
        if foldedShelf { return ask("file-delete", "path", shelf, .dropShelf) }
        if foldedLoose { return ask("file-delete", "path", Self.looseFile, .dropLoose) }
        return nil
    }

    // MARK: Asking the phone

    private static func read(_ file: Data) -> GutLog? {
        var reader = LogReader(Array(file))
        while !reader.step(all) {}
        return try? reader.get()
    }

    /// What a setting says, or nil inside when there is none. Nil when the phone couldn't say.
    private func text(_ outcome: Outcome) -> String?? {
        switch outcome {
        case .value(let value, _): .some(value.text)
        case .failed("missing"): .some(nil)
        default: nil
        }
    }

    /// What a file holds, or nil inside when there is none. Nil when it can't be read.
    private func bytes(_ outcome: Outcome) -> Data?? {
        switch outcome {
        case .value(let value, let all):
            guard let place = value.number.flatMap({ Int(exactly: $0) }), all.indices.contains(place) else { return nil }
            return .some(all[place])
        case .failed("missing"): return .some(nil)
        default: return nil
        }
    }

    private mutating func setting(_ key: String, _ step: Step) -> Job { ask("setting-read", "key", key, step) }
    private mutating func read(_ path: String, _ step: Step) -> Job { ask("file-read", "path", path, step) }
    private mutating func say(_ key: String, _ step: Step) -> Job { ask("setting-write", "key", key, step, with: ["value": .text(who.id ?? "")]) }
    private mutating func write(_ data: Data, to path: String, _ step: Step) -> Job { ask("file-write", "path", path, step, with: ["bytes": .number(0)], bytes: [data]) }

    private mutating func ask(_ kind: String, _ field: String, _ name: String, _ step: Step, with more: [String: Value] = [:], bytes: [Data] = []) -> Job {
        count += 1
        let id = "your-log-\(count)"
        doing = (id, step)
        return Job(id: id, work: .ask(kind: kind, input: .fields(more.merging([field: .text(name)]) { $1 }), bytes: bytes))
    }
}
