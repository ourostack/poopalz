#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Nobody is signed in on this phone any more, and this erases what the iPhone app would have erased. Then it goes to first run.
/// It's up only for as long as that takes, with nothing under it, so nobody goes back to a page that still shows their things.
///
/// - `signOut`: erases what only the person who was here needs: their account and token, pals, own words and last lines, what they
///   had seen, and their "pooping?" ask. Their log, drops waiting to go, invites and name stay for when they sign back in.
/// - `deleteAccount`: our server deletes the account first, and nothing here goes if it can't. Then everything of theirs goes: what
///   signing out erases, and their log, its pictures and its key, drops waiting to go, invites and name.
/// - `ended`: our server didn't know them (a 401), because they signed out elsewhere or deleted the account on another phone. It
///   asks our server about everybody who has something here, and erases all of it only for those it says are gone. Then it erases
///   what signing out does.
struct Leaving: Page {
    enum Why: String { case signOut, deleteAccount, ended }

    private enum Step: Equatable {
        case account, token, deleteAccount
        /// Something to know before anything can go, by its setting, and the names of the files beside the log.
        case note(String), files
        /// Whatever it says, the rest goes on.
        case work(Job.Work)
        case askAboutEverybody, exists(String)
        /// Everything kept under this account's id.
        case everything(String)
        case backup(String), bowl(String), whereabouts(String)
        case pictures(of: String), log(String), owner(String)
    }

    private static let logOwner = "poopalz.logOwner", looseOwner = "poopalz.looseOwner", lastHere = "poopalz.lastHere",
                       usedAnotherAPI = "poopalz.usedAnotherAPI", rememberWhere = "poopalz.rememberWhere", registeredToken = "poopalz.registeredToken"
    private static let mainLog = "gut-log.json", looseLog = "loose-gut-log.json"

    /// Without it, as when a link names this page, nothing is erased.
    private let why: Why?
    private var left: [Step] = []
    private var doing: Step?
    private var jobs = 0

    private var id: String?
    private var token: String?
    private var notes: [String: Value] = [:]
    private var files: [String] = []
    /// Part of a log is still here, so it keeps its owner and never becomes the next person's.
    private var isLogStuck = false
    /// Why the account couldn't be deleted.
    private var trouble: String?
    private var say: String?, go: Go?

    /// It waits for an answer, and has more to erase after it.
    var isErasing: Bool { doing != nil }

    init(given: Value, now: Date) { why = given["why"]?.text.flatMap(Why.init(rawValue:)) }

    static func go(_ why: Why) -> Go { .start("leaving", given: .fields(["why": .text(why.rawValue)])) }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _):
            guard why != nil else {
                go = .start(Pages.first)
                return nil
            }
            guard jobs == 0 else { return nil }
            return begin()
        case ("press", "leaving-again") where trouble != nil: return begin()
        case ("press", "leaving-stay") where trouble != nil: go = .start("settings")
        default: break
        }
        return nil
    }

    private mutating func begin() -> Job? {
        (trouble, left) = (nil, [.account, .token])
        if why == .deleteAccount { say = Self.deleting }
        return next()
    }

    private mutating func next() -> Job? {
        while !left.isEmpty {
            let step = left.removeFirst()
            guard let work = work(for: step) else { continue }
            doing = step
            jobs += 1
            return Job(id: "leaving-\(jobs)", work: work)
        }
        go = .start("hello", given: why == .deleteAccount ? .nothing : .fields(["signIn": .flag(true)]))
        // Nothing waits for it: this phone has forgotten them, whether or not our server hears.
        guard why == .signOut, let token else { return nil }
        jobs += 1
        // It names this phone, so nothing for them comes here any more.
        let device = notes[Self.registeredToken]?.text.map { "?device=\($0)" } ?? ""
        return Job(id: "leaving-\(jobs)", work: .request("DELETE", "/v1/session\(device)", token: token))
    }

    /// What a step asks the phone or our server. One that asks nothing puts what it stands for next.
    private mutating func work(for step: Step) -> Job.Work? {
        switch step {
        case .account: return .read(setting: SavedAccount.account)
        case .token: return .read(key: SavedAccount.token)
        case .deleteAccount: return .request("DELETE", "/v1/me", token: token)
        case .note(let key): return .read(setting: key)
        case .files: return .ask(kind: "file-list", input: .fields(["folder": ""]))
        case .work(let work): return work
        case .exists(let id): return .request("GET", "/v1/accounts/\(id)")
        case .backup(let id): return .read(setting: "poopalz.backup.\(id)")
        case .bowl(let id): return .read(setting: "poopalz.bowl.\(id)")
        case .whereabouts: return .read(setting: Self.rememberWhere)
        case .pictures(let path): return .read(file: path)
        case .log(let path): return .delete(file: path)
        case .askAboutEverybody:
            // On another server, a no isn't proof enough to erase a log that can't be brought back.
            guard notes[Self.usedAnotherAPI]?.flag != true else { return nil }
            let owners = [id] + [Self.logOwner, Self.looseOwner, Self.lastHere].map { notes[$0]?.text }
            let shelves = files.flatMap { name in ["gut-log-", "outbox-"].map { Self.owner(of: name, after: $0) } }
            left = Set((owners + shelves).compactMap(\.self)).subtracting([""]).sorted().map(Step.exists) + left
        case .everything(let id): left = everything(of: id) + left
        case .owner(let id):
            guard !isLogStuck else { return nil }
            left = (notes[Self.logOwner]?.text == id ? [.work(.delete(setting: Self.logOwner))] : [])
                + (notes[Self.lastHere]?.text == id ? [.work(.save(setting: Self.lastHere, ""))] : []) + left
        }
        return nil
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        guard let step = doing, id == "leaving-\(jobs)" else { return nil }
        doing = nil
        switch step {
        case .account:
            if case .value(let value, _) = outcome { self.id = value.kept(Whose.self)?.id }
            // Without it nobody knows which account to delete.
            if why == .deleteAccount, self.id == nil, !outcome.isNotThere { return fail(outcome.trouble) }
        case .token:
            token = outcome.kept.flatMap { String(data: $0, encoding: .utf8) }
            // Without it our server can't tell who's asking, and would seem not to know them.
            if why == .deleteAccount, token == nil, self.id != nil || !outcome.isNotThere {
                return fail(outcome.isNotThere ? "Sign out and back in, then delete it." : outcome.trouble)
            }
            plan()
        case .deleteAccount:
            // One it doesn't know is gone already.
            guard outcome.isSignedOut || outcome.isDone else { return fail(outcome.trouble) }
        case .note(let key): if case .value(let value, _) = outcome { notes[key] = value }
        case .files:
            if case .value(let value, _) = outcome { files = value.list?.compactMap(\.text) ?? [] } else { isLogStuck = !outcome.isNotThere }
        case .exists(let id):
            if let found = outcome.read(Exists.self) {
                if !found.exists { left.insert(.everything(id), at: 0) }
            } else if case .failed = outcome {
                // Our server can't be reached, so the others would only keep them waiting.
                left.removeAll { if case .exists = $0 { true } else { false } }
            }
        case .backup(let id):
            if case .value(let value, _) = outcome, let key = value.kept(Backup.self)?.keyID { left.insert(.work(.delete(key: "log-key/\(id).\(key)")), at: 0) }
        case .bowl(let id):
            if case .value(let value, _) = outcome { left = (value.list ?? []).compactMap(\.text).map { .work(.delete(key: "log-key/\(id).bowl.\($0)")) } + left }
        case .whereabouts(let id):
            if case .value(.fields(var all), _) = outcome, all.removeValue(forKey: id) != nil { left.insert(.work(.save(setting: Self.rememberWhere, .fields(all))), at: 0) }
        case .pictures:
            let log = outcome.kept.flatMap { try? JSONDecoder().decode(Log.self, from: $0) }
            left = (log?.entries ?? []).map { .work(.delete(file: "pictures/\($0.id.uppercased()).jpg")) } + left
        case .log: if case .failed = outcome, !outcome.isNotThere { isLogStuck = true }
        case .work, .askAboutEverybody, .everything, .owner: break
        }
        return next()
    }

    private mutating func fail(_ words: String) -> Job? {
        (trouble, left) = (words, [])
        say = trouble
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    // MARK: What goes

    private mutating func plan() {
        let lookAround: [Step] = [.note(Self.logOwner), .note(Self.looseOwner), .note(Self.lastHere), .files]
        left = switch why {
        case .signOut: [.note(Self.registeredToken)] + Self.settings(["inviteIsDead"]) + Self.signedOut
        case .ended: lookAround + [.note(Self.usedAnotherAPI), .askAboutEverybody] + Self.signedOut
        case .deleteAccount:
            (id == nil ? [] : [.deleteAccount]) + lookAround + (id.map { [.everything($0)] } ?? [])
                + Self.settings(["pendingInvite", "inviteIsDead", "name", "pushAsked", "pushAskedAtDrop", "askedPooping"])
                + [.work(.delete(file: "outbox.json"))] + Self.signedOut
        case nil: []
        }
    }

    /// iOS gives up its copy of the drops waiting to go while they're still signed in, or one could go as whoever signs in next. Then
    /// the token goes before what says they're through first run, and the account last. If the app is closed halfway, it opens next on
    /// somebody whose token is gone, and that starts this again as `ended`.
    private static let signedOut: [Step] = settings(["registeredToken", "sawReactions", "sawStreaks", "ownWords", "lastLines", "pals", "ranPooping", "poopingDeck", "poopingLast", "poopingMet", "poopingOffer"])
        + [.work(.ask(kind: "App.SendAsleep", input: .fields(["items": .list([])]))), .work(.ask(kind: "App.Export", input: .fields(["do": "forget"]))), .work(.delete(key: SavedAccount.token)), .work(.delete(setting: SavedAccount.onboarded)), .work(.delete(setting: SavedAccount.account))]

    private func everything(of id: String) -> [Step] {
        let logs = (notes[Self.logOwner]?.text == id ? [Self.mainLog] : []) + ["gut-log-\(id).json"] + (notes[Self.looseOwner]?.text == id ? [Self.looseLog] : [])
        let kept: [Step] = [.backup(id), .work(.delete(setting: "poopalz.backup.\(id)")), .bowl(id), .work(.delete(setting: "poopalz.bowl.\(id)")), .whereabouts(id)]
        return kept + Self.settings(["toShow", "toDelete", "findableToSend", "toMove", "zones", "invited", "tooOld"].map { "\($0).\(id)" })
            + [.work(.delete(file: "outbox-\(id).json"))]
            + logs.flatMap { path in [.pictures(of: path)] + files.filter { $0.hasPrefix("\(path).damaged-") }.map(Step.log) + [.log(path)] }
            + [.owner(id)]
    }

    private static func settings(_ names: [String]) -> [Step] { names.map { .work(.delete(setting: "poopalz.\($0)")) } }

    private static func owner(of file: String, after start: String) -> String? {
        file.hasPrefix(start) && file.hasSuffix(".json") ? String(file.dropFirst(start.count).dropLast(".json".count)) : nil
    }

    private struct Whose: Decodable { var id: String }
    private struct Exists: Decodable { var exists: Bool }
    private struct Backup: Decodable { var keyID: String? }
    private struct Log: Decodable {
        struct Entry: Decodable { var id: String }
        var entries: [Entry]
    }

    // MARK: The page

    private var words: String? {
        switch why {
        case .deleteAccount: Self.deleting
        case .ended: "Signing you out"
        case .signOut, nil: nil
        }
    }

    private static let deleting = "Deleting your account"

    /// Empty while signing out, because only the phone works then and words would flash by.
    func page(now: Date) -> Node {
        guard let trouble else {
            return Node("Stack", "leaving", [:], words.map { [Node("Text", "leaving-words", ["text": .text($0), "tone": "muted"])] } ?? [])
        }
        return Node("Stack", "leaving", ["gap": "large"], [
            Node("Heading", "leaving-title", ["text": "Your account is still here", "level": 1]),
            Node("Alert", "leaving-trouble", ["title": .text(trouble), "tone": "danger"]),
            Node("Screen.Button", "leaving-again", ["label": "Try again", "size": "lg", "tone": "destructive"]),
            Node("Screen.Button", "leaving-stay", ["label": "Keep my account", "variant": "plain", "size": "lg"]),
        ])
    }
}
