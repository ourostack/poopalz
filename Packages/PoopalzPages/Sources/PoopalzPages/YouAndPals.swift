#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Who is signed in on this phone and who their pals are, for any page that says so. The page passes on `shown` and the answers,
/// and returns the job each gives back. What the phone has comes first. Then the page asks for `fetch`, when it has nothing
/// quicker to do, because our server can take a while.
///
/// It only reads. First run saved the account and the token, as the iPhone app does. The last pals heard of are the iPhone app's.
struct YouAndPals {
    struct You: Decodable, Equatable {
        var id, name: String
        var handle: String?
    }

    enum Who: Equatable {
        case nobody, you(You)
        /// The phone couldn't say, so there may be somebody.
        case unclear
    }

    private(set) var who = Who.nobody
    /// The last the phone or our server said. Until `knowsAll`, there may be more.
    private(set) var pals: [PersonRef] = []
    /// The server has sent your whole list. What the phone kept can be part of it.
    private(set) var knowsAll = false
    /// The phone still has something to say.
    private(set) var isReading = false
    /// Our server doesn't know them any more, or this phone has no token of theirs, so the page goes to `Leaving`.
    private(set) var isSignedOut = false

    /// Whether that's the answer to `fetch`.
    func isFetched(_ id: String) -> Bool { id == self.id(.pals) }

    private enum Step: String, CaseIterable { case account, kept, token, pals }
    /// Each look has its own, so a late answer to an older one, maybe about somebody else, changes nothing.
    private var round = 0
    /// The one they signed in with, once the phone has given it.
    private(set) var token: String?
    private var hasFetched = false

    static func isMine(_ id: String) -> Bool { id.hasPrefix("you-") }

    /// Looks again, because somebody may have signed in or out, or made a pal, since.
    mutating func shown() -> Job {
        (round, isReading, isSignedOut, token, hasFetched) = (round + 1, true, false, nil, false)
        return ask(.account)
    }

    /// The next thing to read from the phone, when this was one of its own.
    mutating func answer(_ id: String, _ outcome: Outcome) -> Job? {
        guard let step = Step.allCases.first(where: { self.id($0) == id }) else { return nil }
        switch step {
        case .account:
            take(account: outcome)
            if case .you = who { return ask(knowsAll ? .token : .kept) }
            isReading = false
        case .kept:
            if case .value(let value, _) = outcome, let kept = value.kept([PersonRef].self) { pals = kept }
            return ask(.token)
        case .token:
            isReading = false
            token = outcome.kept.flatMap { String(data: $0, encoding: .utf8) }
            // As on a new phone: its backup has the account, and the token never leaves the old one.
            if case .you = who { isSignedOut = outcome == .failed("missing") }
        case .pals:
            struct List: Decodable { var pals: [PersonRef] }
            isSignedOut = outcome.isSignedOut
            if let list = outcome.read(List.self) { (pals, knowsAll) = (list.pals, true) }
        }
        return nil
    }

    /// Asks our server for your pals, once for each look.
    mutating func fetch() -> Job? {
        guard let token, !hasFetched else { return nil }
        hasFetched = true
        return Job(id: id(.pals), work: .request("GET", "/v1/pals", token: token))
    }

    private mutating func take(account outcome: Outcome) {
        let now = Who(outcome, before: who)
        if now.id != who.id { (pals, knowsAll) = ([], false) }
        who = now
    }

    private func id(_ step: Step) -> String { "you-\(round)-\(step.rawValue)" }

    private func ask(_ step: Step) -> Job {
        let (kind, key) = switch step {
        case .account: ("setting-read", SavedAccount.account)
        case .kept: ("setting-read", "poopalz.pals")
        case .token, .pals: ("key-read", SavedAccount.token)
        }
        return Job(id: id(step), work: .ask(kind: kind, input: .fields(["key": .text(key)])))
    }
}

extension YouAndPals.Who {
    /// What the phone said of `SavedAccount.account`. When it can't say, whoever was here `before` still is.
    init(_ outcome: Outcome, before: Self) {
        /// The iPhone app has nobody signed in when there are no `signIns`, or when it can't make the account out.
        struct Account: Decodable { var signIns: [String]? }
        self = switch outcome {
        case .value(let value, _): value.kept(Account.self)?.signIns?.isEmpty == false ? value.kept(YouAndPals.You.self).map(Self.you) ?? .nobody : .nobody
        case .failed("missing"), .failed("damaged"), .failed("unsupported"): .nobody
        default: before == .nobody ? .unclear : before
        }
    }

    /// Your account's, when you're signed in.
    var id: String? { if case .you(let you) = self { you.id } else { nil } }
}
