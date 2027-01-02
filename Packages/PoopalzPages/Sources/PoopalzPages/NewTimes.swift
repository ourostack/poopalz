#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Tells our server when a poo really was, once its owner has changed that, so their pals see it too. Nobody is pinged. What
/// How'd it go? put in `poopalz.toMove` stays there until the server has the time that's in the saved log, as in `sendMoves` in
/// `AppModel.swift`. It only reads the log, so it can go on while a page changes it.
///
/// It goes through the list when the tabs open, when the app comes back or its network does, and when a page says a time changed.
struct NewTimes {
    /// What a page's `news` calls the poo whose time it's saving.
    static let news = "moved"

    private enum Step { case account, list, add, outbox, owner, log, shelf, token, send(Sending), listAgain(String), cross }
    /// One poo's time, and those of its drops that don't have it yet.
    private struct Sending { var poo: String, at: Date, left: [String] }
    private struct Body: Encodable { var at: Date }
    /// What's still on its way to pals, as the iPhone app saves it.
    private struct Waiting: Decodable {
        struct Item: Decodable { var logEntry: UUID? }
        var items: [Item]
    }

    private var doing: (id: String, step: Step)?
    private var count = 0
    private var isWanted = false
    /// The last answer is for somebody who has left.
    private var isStopped = false
    /// Changed since the log was last read. They may not be in the list yet, or a save of it here may just have lost them.
    private var told: Set<String> = []
    private var account = "", token = ""
    private var left: [String] = []
    /// The poos that may still go out with the old time. Nil when the phone couldn't say.
    private var waiting: Set<String>?
    private var logs: [GutLog] = []

    mutating func hear(_ event: Event) {
        if event.name == "again" { goThrough() }
        if event.name == "news", let poo = event.value[Self.news]?.text {
            told.insert(poo)
            goThrough()
        }
    }

    mutating func goThrough() { isWanted = true }

    /// Their things are being erased, so nothing more is read or saved. One on its way still counts as on its way: they may be
    /// back before it ends.
    mutating func stop() {
        (isWanted, told, left, logs) = (false, [], [], [])
        isStopped = doing != nil
    }

    /// Nil while it's at it, and it goes again after that: with two at once, an older time could land on a newer one.
    mutating func takeJob() -> Job? {
        guard isWanted, doing == nil else { return nil }
        (isWanted, left, logs) = (false, [], [])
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
            guard let poos = poos(outcome) else { return nil }
            left = poos + told.subtracting(poos).sorted()
            guard left.count > poos.count else { return startReading() }
            return ask("setting-write", ["key": .text(list), "value": .list(left.map { .text($0) })], .add)
        case .add:
            guard case .value = outcome else { return nil }
            return startReading()
        case .outbox:
            if let file = outcome.kept {
                waiting = (try? JSONDecoder().decode(Waiting.self, from: file)).map { Set($0.items.compactMap { $0.logEntry?.uuidString }) }
            } else {
                waiting = outcome.isNotThere ? [] : nil
            }
            return ask("setting-read", ["key": .text(YourLog.ownerKey)], .owner)
        case .owner:
            guard outcome == .failed("missing") || { if case .value = outcome { true } else { false } }() else { return nil }
            let isMain = if case .value(let owner, _) = outcome { owner.text == account } else { false }
            return isMain ? read(YourLog.main, .log) : read(YourLog.shelf(of: account), .shelf)
        // What was put aside while somebody else was here goes in the main one when a page next opens it.
        case .log: return keep(outcome) ? read(YourLog.shelf(of: account), .shelf) : nil
        case .shelf: return keep(outcome) ? ask("key-read", ["key": .text(SavedAccount.token)], .token) : nil
        case .token:
            guard let said = outcome.kept.flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
            token = said
            return nextPoo()
        case .send(var sending):
            // It's kept, and tried again when the app or its network comes back. A drop that's gone needs nothing.
            guard outcome.read(Value.self) != nil || !outcome.mayPass else { return nil }
            sending.left.removeFirst()
            return send(sending)
        case .listAgain(let poo):
            // It changed again meanwhile, so the server may have the old time.
            guard let poos = poos(outcome), !told.contains(poo) else { return nextPoo() }
            // With what a page is putting there right now, or this save would lose it until the next time through.
            let others = poos.filter { $0 != poo } + told.subtracting(poos).sorted()
            return others.isEmpty ? ask("setting-delete", ["key": .text(list)], .cross) : ask("setting-write", ["key": .text(list), "value": .list(others.map { .text($0) })], .cross)
        case .cross: return nextPoo()
        }
    }

    /// The outbox before the log: a drop that gets there in between is in the log by then, and would be in neither the other way round.
    private mutating func startReading() -> Job? {
        told.subtract(left)
        return left.isEmpty ? nil : read("outbox-\(account).json", .outbox)
    }

    /// False when a log is there and can't be read, as its poos would look deleted.
    private mutating func keep(_ outcome: Outcome) -> Bool {
        guard let file = outcome.kept else { return outcome.isNotThere }
        guard let log = YourLog.read(file) else { return false }
        logs.append(log)
        return true
    }

    private mutating func nextPoo() -> Job? {
        guard !left.isEmpty else { return nil }
        let poo = left.removeFirst()
        guard let entry = logs.lazy.flatMap(\.entries).first(where: { $0.id.uuidString == poo }) else { return crossOff(poo) }
        return send(Sending(poo: poo, at: entry.at, left: entry.drops.sorted()))
    }

    private mutating func send(_ sending: Sending) -> Job? {
        guard let drop = sending.left.first else { return waiting?.contains(sending.poo) == false ? crossOff(sending.poo) : nextPoo() }
        // The rest of its drops get the newer time, which goes next.
        guard !told.contains(sending.poo), let body = try? JSONEncoder.poopalz.encode(Body(at: sending.at)) else { return nextPoo() }
        let path = drop.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? drop
        return ask(.request("PATCH", "/v1/drops/\(path)", token: token, body: body), .send(sending))
    }

    private mutating func crossOff(_ poo: String) -> Job { ask("setting-read", ["key": .text(list)], .listAgain(poo)) }

    private var list: String { "poopalz.toMove.\(account)" }

    /// Nil when the phone can't say.
    private func poos(_ outcome: Outcome) -> [String]? {
        if case .value(let value, _) = outcome { return value.list?.compactMap(\.text) ?? [] }
        return outcome == .failed("missing") ? [] : nil
    }

    private mutating func read(_ path: String, _ step: Step) -> Job { ask("file-read", ["path": .text(path)], step) }

    private mutating func ask(_ kind: String, _ input: [String: Value], _ step: Step) -> Job { ask(.ask(kind: kind, input: .fields(input)), step) }

    private mutating func ask(_ work: Job.Work, _ step: Step) -> Job {
        count += 1
        let id = "new-times-\(count)"
        doing = (id, step)
        return Job(id: id, work: work)
    }
}
