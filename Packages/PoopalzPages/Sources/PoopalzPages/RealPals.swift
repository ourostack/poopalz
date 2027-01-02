#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// What My Pals asks our server to change. Made-up people change at once.
enum PalChange: Equatable {
    case yes(Pal), no(Pal)
    case ask(Suggestion), hide(Suggestion)
    case takeBack(InvitedPerson)
    case act(PalMore.Act, Pal)
    case join(code: String)
    case newLink
    /// `isQuiet` is one that didn't get through before, which nobody waits for.
    case findable(Bool, isQuiet: Bool = false)

    /// Two about the same one never wait together.
    fileprivate var about: String {
        switch self {
        case .yes(let pal), .no(let pal), .act(_, let pal): pal.id
        case .ask(let person), .hide(let person): person.id
        case .takeBack(let person): person.id
        case .join: "join"
        case .newLink: "link"
        case .findable: "findable"
        }
    }

    fileprivate func work(token: String) -> Job.Work {
        func ask(_ method: String, _ path: String, _ body: [String: Value]? = nil) -> Job.Work {
            .request(method, "/v1/\(path)", token: token, body: body.flatMap { try? JSONEncoder().encode($0) })
        }
        return switch self {
        case .yes(let pal): ask("POST", "requests/\(pal.id)/accept")
        case .no(let pal): ask("DELETE", "requests/\(pal.id)")
        case .ask(let person): ask("POST", "requests", ["handle": .text(person.handle)])
        case .hide(let person): ask("DELETE", "suggestions/\(person.id)")
        case .takeBack(let person): ask("DELETE", "invites/\(person.invite?.code ?? person.id)")
        case .act(.mute, let pal): ask("PATCH", "pals/\(pal.id)", ["muted": .flag(true)])
        case .act(.unmute, let pal): ask("PATCH", "pals/\(pal.id)", ["muted": .flag(false)])
        case .act(.remove, let pal): ask("DELETE", "pals/\(pal.id)")
        case .act(let act, let pal): ask("POST", "blocks", ["id": .text(pal.id), "report": .flag(act == .report)])
        case .join(let code): ask("POST", "pals", ["inviteCode": .text(code)])
        case .newLink: ask("POST", "me/invite-code")
        // This screen says that people with your number find you too.
        case .findable(let on, _): ask("PATCH", "me", ["findable": .flag(on), "byPhone": .flag(true)])
        }
    }
}

/// What the phone and our server have for My Pals, when somebody is signed in. The page passes on `shown` and the answers, hears
/// in `Heard` what each came to, and returns `next` for as long as there's a job. What the phone has comes first. A change goes
/// before a look at the list, and a list asked for before a change was done is never shown after it.
struct RealPals {
    struct List: Decodable {
        var pals: [Pal], requests: [Pal], invites: [Invite], asked: [Pal]?, suggestions: [Suggestion]
    }

    struct Inviter: Decodable, Equatable { var name: String, handle: String }

    enum Heard {
        case nothing
        /// The phone has said all it has.
        case phone
        case list(List), noList(String)
        case inviter(String, Outcome)
        case done(PalChange, Outcome)
    }

    /// Read once for each person, because from then on only this page changes them.
    private enum Kept: CaseIterable { case account, pals, invited, findable, invite, deadInvite }

    private var mine = YouAndPals()
    /// Nothing until the phone has said.
    private(set) var who: YouAndPals.Who?
    private(set) var isSignedOut = false
    /// As our server sent it, without what has a place of its own.
    private(set) var account = Value.nothing
    /// The pals, the invite and the dead one that the phone had, until the page takes them.
    private var kept: (pals: [Pal]?, invite: String?, isDead: Bool)
    /// Who each invite was for, which only this phone knows. Nothing when it can't be read, and then it's never written over.
    private var invitees: [String: Value]?
    /// What they chose for "Let pals find me" that our server hasn't taken yet.
    private var findableToSend: Bool?

    /// Goes before anything else.
    private var step: Job?
    private var toRead: [Kept] = []
    private var readFor: String?
    private var isReading = false
    private var saves = Saves(id: "pals-save")
    private var savedPals: Data?
    private var changes: [(change: PalChange, button: String)] = []
    private var isChanging = false
    private var jobs = 0
    private var changing = "", listing = "", lookingMeUp = "", lookingUp = ""
    private var wantsList = false, wantsMe = false
    private var invite: String?, inviteAsked = ""

    init() { kept = (nil, nil, false) }

    /// There is somebody, whose pals aren't made up.
    var isReal: Bool { who != nil && who != .nobody }

    /// The phone has given what our server knows them by.
    var canAsk: Bool { mine.token != nil }

    // MARK: Your account

    var code: String { account["inviteCode"]?.text ?? "" }

    /// It says on until our server has said it's off.
    var isFindable: Bool { account["findable"]?.flag == true || findableToSend != nil }

    /// What they signed up with that pals can find them by.
    var findableBy: [String] {
        (account["signIns"]?.list ?? []).compactMap(\.text).filter { $0 != "phone" || account["findable"]?.flag != true || account["byPhone"]?.flag == true }
    }

    func name(for invite: String) -> String? { invitees?[invite]?["name"]?.text }

    // MARK: What to do

    /// Looks again, at who is here too.
    mutating func shown() {
        (step, toRead, isReading, isSignedOut) = (mine.shown(), [], false, false)
    }

    mutating func look() { wantsList = isReal }

    /// Who an invite is from.
    mutating func lookUp(_ code: String) { invite = code }

    mutating func change(_ change: PalChange, from button: String) {
        if case .findable(let on, isQuiet: false) = change, !changes.contains(where: { $0.change == change }) {
            // Off is kept until it works, so nothing older turns it back on. One that fails to turn on leaves what you left on.
            if !on { send(findable: false) } else if findableToSend == false { send(findable: nil) }
            // An older try that's on its way ends first, and what they press goes after it.
            let first = isChanging ? 1 : 0
            changes = changes.prefix(first) + changes.dropFirst(first).filter { $0.change.about != change.about }
        } else if changes.contains(where: { $0.change.about == change.about }) { return }
        changes.append((change, button))
    }

    /// Whether what this button started is still on its way.
    func isBusy(_ button: String) -> Bool { changes.contains { $0.button == button } }

    /// Tries again what our server hasn't taken.
    mutating func sendFindable() {
        if let findableToSend { change(.findable(findableToSend, isQuiet: true), from: "") }
    }

    private mutating func send(findable: Bool?) {
        guard let id = who?.id else { return }
        findableToSend = findable
        let key = SavedAccount.findableToSend(id)
        saves.add([findable.map { .save(setting: key, .flag($0)) } ?? .delete(setting: key)])
    }

    // MARK: What the phone keeps

    mutating func takeKept() -> (pals: [Pal]?, invite: String?, isDead: Bool) {
        defer { kept = (nil, nil, false) }
        return kept
    }

    /// Your whole list, as the iPhone app keeps it to show before our server answers.
    mutating func keep(_ pals: [Pal]) {
        guard isReal, let data = try? JSONEncoder.poopalz.encode(pals), data != savedPals else { return }
        savedPals = data
        saves.add([.save(setting: "poopalz.pals", Self.value(data))])
    }

    /// The invite they opened and haven't answered, or that it's dead.
    mutating func keep(invite: String?, isDead: Bool = false) {
        guard isReal else { return }
        saves.add([invite.map { .save(setting: "poopalz.pendingInvite", .text($0)) } ?? .delete(setting: "poopalz.pendingInvite"),
                   .save(setting: "poopalz.inviteIsDead", .flag(isDead))])
    }

    /// That invite is over, so who it was for goes.
    mutating func forget(_ code: String) {
        guard let id = who?.id, invitees?.removeValue(forKey: code) != nil, let data = try? JSONEncoder().encode(invitees) else { return }
        saves.add([.save(setting: Self.invited(id), Self.value(data))])
    }

    private mutating func take(account new: Value?) {
        guard case .fields(var fields)? = new, let id = fields["id"]?.text, id == who?.id else { return }
        (fields["token"], fields["ideasCode"]) = (nil, nil)
        // It's on, from here or another phone, so there's nothing left to ask for.
        if findableToSend == true, fields["findable"]?.flag == true { send(findable: nil) }
        guard account != .fields(fields) else { return }
        account = .fields(fields)
        saves.add(SavedAccount.account(account))
    }

    private static func invited(_ id: String) -> String { "poopalz.invited.\(id)" }
    private static func value(_ data: Data) -> Value { .fields(["$bytes": .text(data.base64EncodedString())]) }

    // MARK: Jobs

    mutating func next() -> Job? {
        if let step {
            self.step = nil
            return step
        }
        guard !mine.isReading, !isReading else { return nil }
        if let kept = toRead.first {
            isReading = true
            return Job(id: id(of: kept), work: .read(setting: key(of: kept)))
        }
        if let save = saves.next() { return save }
        guard isReal, let token = mine.token else { return nil }
        if !isChanging, let first = changes.first {
            isChanging = true
            return ask(\.changing, first.change.work(token: token))
        }
        if let code = invite {
            (invite, inviteAsked) = (nil, code)
            return ask(\.lookingUp, .request("GET", "/v1/invites/\(code)", token: token))
        }
        if wantsList {
            wantsList = false
            return ask(\.listing, .request("GET", "/v1/pals", token: token))
        }
        if wantsMe {
            wantsMe = false
            return ask(\.lookingMeUp, .request("GET", "/v1/me", token: token))
        }
        return nil
    }

    /// Only the newest of each kind counts, so the answer to an older one changes nothing.
    private mutating func ask(_ kind: WritableKeyPath<RealPals, String>, _ work: Job.Work) -> Job {
        jobs += 1
        self[keyPath: kind] = "pals-\(jobs)"
        return Job(id: self[keyPath: kind], work: work)
    }

    mutating func answer(_ id: String, _ outcome: Outcome) -> Heard {
        if YouAndPals.isMine(id) { return hearWho(id, outcome) }
        switch id {
        case saves.id: step = saves.answered()
        case listing:
            listing = ""
            isSignedOut = outcome.isSignedOut
            return outcome.read(List.self, by: .poopalz).map(Heard.list) ?? .noList(outcome.trouble)
        case lookingMeUp:
            lookingMeUp = ""
            isSignedOut = outcome.isSignedOut
            take(account: outcome.read(Value.self))
        case lookingUp:
            return .inviter(inviteAsked, outcome)
        case changing:
            return changed(outcome)
        default:
            guard isReading, let kept = toRead.first, id == self.id(of: kept) else { return .nothing }
            isReading = false
            toRead.removeFirst()
            take(outcome, kept)
            guard toRead.isEmpty else { return .nothing }
            readFor = who?.id
            return settled()
        }
        return .nothing
    }

    private mutating func hearWho(_ id: String, _ outcome: Outcome) -> Heard {
        step = mine.answer(id, outcome)
        // A late answer to an older look says nothing.
        guard step != nil || !mine.isReading else { return .nothing }
        if who != mine.who {
            if who?.id != mine.who.id { self.forgetThem() }
            who = mine.who
        }
        guard !mine.isReading else { return .nothing }
        isSignedOut = mine.isSignedOut
        guard let person = who?.id, readFor != person, !isSignedOut else { return settled() }
        toRead = Kept.allCases
        return .nothing
    }

    private mutating func settled() -> Heard {
        (wantsList, wantsMe) = (isReal, isReal)
        sendFindable()
        return .phone
    }

    /// Somebody else is here now, and nothing on its way is theirs.
    private mutating func forgetThem() {
        saves = Saves(id: saves.id)
        (account, kept, invitees, findableToSend, readFor, savedPals) = (.nothing, (nil, nil, false), nil, nil, nil, nil)
        (changes, isChanging, changing, listing, lookingMeUp, lookingUp, invite) = ([], false, "", "", "", "", nil)
    }

    private mutating func changed(_ outcome: Outcome) -> Heard {
        let change = changes.removeFirst().change
        (isChanging, changing, listing, wantsList) = (false, "", "", true)
        isSignedOut = outcome.isSignedOut
        switch change {
        case .newLink where outcome.isDone, .findable where outcome.isDone:
            lookingMeUp = ""
            take(account: outcome.read(Value.self))
            if case .findable(let on, _) = change, findableToSend == on { send(findable: nil) }
        default: break
        }
        return .done(change, outcome)
    }

    private func id(of kept: Kept) -> String { "pals-kept-\(kept)" }

    private func key(of kept: Kept) -> String {
        let id = who?.id ?? ""
        return switch kept {
        case .account: SavedAccount.account
        case .pals: "poopalz.pals"
        case .invited: Self.invited(id)
        case .findable: SavedAccount.findableToSend(id)
        case .invite: "poopalz.pendingInvite"
        case .deadInvite: "poopalz.inviteIsDead"
        }
    }

    private mutating func take(_ outcome: Outcome, _ kept: Kept) {
        guard case .value(let value, _) = outcome else {
            if kept == .invited, outcome.isNotThere { invitees = [:] }
            return
        }
        let data = value["$bytes"]?.text.flatMap { Data(base64Encoded: $0) }
        switch kept {
        case .account: account = value.kept(Value.self) ?? .nothing
        case .pals:
            savedPals = data
            self.kept.pals = data.flatMap { try? JSONDecoder.poopalz.decode([Pal].self, from: $0) }
        case .invited: invitees = value.kept([String: Value].self)
        case .findable: findableToSend = value.flag
        case .invite: self.kept.invite = value.text
        case .deadInvite: self.kept.isDead = value.flag ?? false
        }
    }
}
