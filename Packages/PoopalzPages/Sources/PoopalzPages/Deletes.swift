#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Tells our server which of your drops you've deleted, so they leave your pals' feeds too. What How'd it go? put in
/// `poopalz.toDelete` stays there until the server has heard, as in `sendDeletes` in `AppModel.swift`. A key can be one that a drop
/// was sent with and nobody heard back about: the server then refuses it if it comes later.
///
/// It goes through the list when the tabs open, when the app comes back or its network does, and when a page says one was deleted.
struct Deletes {
    /// What a page's `news` calls the keys of the drops it deleted, once they're in the list.
    static let news = "deleted"

    static func list(of account: String) -> String { "poopalz.toDelete.\(account)" }
    static func keys(in news: Value) -> [String] { news[Self.news]?.list?.compactMap(\.text) ?? [] }

    private enum Step { case account, list, add, token, send(String), listAgain(String), cross }

    private var doing: (id: String, step: Step)?
    private var count = 0
    private var isWanted = false
    /// The last answer is for somebody who has left.
    private var isStopped = false
    /// Deleted since the list was last read. Crossing another off here may just have lost them.
    private var told: Set<String> = []
    private var account = "", token = ""
    private var left: [String] = []

    mutating func hear(_ event: Event) {
        if event.name == "again" { goThrough() }
        let keys = event.name == "news" ? Self.keys(in: event.value) : []
        if !keys.isEmpty {
            told.formUnion(keys)
            goThrough()
        }
    }

    mutating func goThrough() { isWanted = true }

    /// Their things are being erased, so nothing more is read or saved.
    mutating func stop() {
        (isWanted, told, left) = (false, [], [])
        isStopped = doing != nil
    }

    mutating func takeJob() -> Job? {
        guard isWanted, doing == nil else { return nil }
        (isWanted, left) = (false, [])
        return ask("setting-read", ["key": .text(SavedAccount.account)], .account)
    }

    /// Nil when it's done, or can't go on for now.
    mutating func answer(_ id: String, _ outcome: Outcome) -> Job? {
        guard let doing, doing.id == id else { return nil }
        self.doing = nil
        guard !isStopped else {
            isStopped = false
            return takeJob()
        }
        return next(doing.step, outcome) ?? takeJob()
    }

    private mutating func next(_ step: Step, _ outcome: Outcome) -> Job? {
        switch step {
        case .account:
            guard let id = YouAndPals.Who(outcome, before: .nobody).id else { return nil }
            account = id
            return ask("setting-read", ["key": .text(list)], .list)
        case .list:
            guard let keys = keys(outcome) else { return nil }
            left = keys + told.subtracting(keys).sorted()
            return left.count > keys.count ? save(left, .add) : startSending()
        case .add:
            guard case .value = outcome else { return nil }
            return startSending()
        case .token:
            guard let said = outcome.kept.flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
            token = said
            return send()
        case .send(let key):
            // It's kept, and tried again when the app or its network comes back. One the server doesn't know needs nothing.
            guard outcome.read(Value.self) != nil || !outcome.mayPass else { return nil }
            return ask("setting-read", ["key": .text(list)], .listAgain(key))
        case .listAgain(let key):
            guard let keys = keys(outcome) else { return send() }
            // With what a page is putting there right now, or this save would lose it.
            return save(keys.filter { $0 != key } + told.subtracting(keys).sorted(), .cross)
        case .cross: return send()
        }
    }

    private mutating func startSending() -> Job? {
        told.subtract(left)
        return left.isEmpty ? nil : ask("key-read", ["key": .text(SavedAccount.token)], .token)
    }

    private mutating func send() -> Job? {
        guard !left.isEmpty else { return nil }
        let key = left.removeFirst()
        return ask(.request("DELETE", "/v1/drops/\(key)", token: token), .send(key))
    }

    private var list: String { Self.list(of: account) }

    /// Nil when the phone can't say.
    private func keys(_ outcome: Outcome) -> [String]? {
        if case .value(let value, _) = outcome { return value.list?.compactMap(\.text) ?? [] }
        return outcome == .failed("missing") ? [] : nil
    }

    private mutating func save(_ keys: [String], _ step: Step) -> Job {
        keys.isEmpty ? ask("setting-delete", ["key": .text(list)], step) : ask("setting-write", ["key": .text(list), "value": .list(keys.map { .text($0) })], step)
    }

    private mutating func ask(_ kind: String, _ input: [String: Value], _ step: Step) -> Job { ask(.ask(kind: kind, input: .fields(input)), step) }

    private mutating func ask(_ work: Job.Work, _ step: Step) -> Job {
        count += 1
        let id = "deletes-\(count)"
        doing = (id, step)
        return Job(id: id, work: work)
    }
}
