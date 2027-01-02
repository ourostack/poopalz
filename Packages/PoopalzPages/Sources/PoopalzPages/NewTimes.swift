#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Tells our server when a poo really was, once its owner has changed that, so their pals see it too. Nobody is pinged. The page
/// passes on the answers, and returns the job each gives back. What How'd it go? put in `poopalz.toMove` stays there until the
/// server has the time that's in the saved log, as in `sendMoves` in `AppModel.swift`.
struct NewTimes {
    private enum Step { case list, token, outbox, send(Sending), listAgain(String), cross(String) }
    /// One poo's time, and those of its drops that don't have it yet.
    private struct Sending { var poo: String, at: Date, drops: Set<String>, left: [String] }
    private struct Body: Encodable { var at: Date }
    /// What's still on its way to pals, as the iPhone app saves it.
    private struct Waiting: Decodable {
        struct Item: Decodable { var logEntry: UUID? }
        var items: [Item]
    }

    private var doing: (id: String, step: Step)?
    private var count = 0
    /// Asked for while it was at it.
    private var isWanted = false
    private var account = "", token = ""
    private var left: [String] = []
    /// The poos that may still go out with the old time. Nil when the phone couldn't say.
    private var waiting: Set<String>?

    static func isMine(_ id: String) -> Bool { id.hasPrefix("new-times-") }

    /// Begins once the log is as the phone has it, or goes on afterwards when it's still at it: with two at once, an older time could land on a newer one.
    mutating func send(for yours: YourLog) -> Job? {
        isWanted = true
        return doing == nil ? begin(yours) : nil
    }

    private mutating func begin(_ yours: YourLog) -> Job? {
        guard isWanted, yours.isAsSaved, let id = yours.id else { return nil }
        (isWanted, account, left) = (false, id, [])
        return ask("setting-read", ["key": .text(list)], .list)
    }

    /// Nil when it's done, or can't go on for now. Until it `mayGoOn`, another page may be writing in the list.
    mutating func answer(_ id: String, _ outcome: Outcome, for yours: YourLog, mayGoOn: Bool) -> Job? {
        guard let doing, doing.id == id else { return nil }
        self.doing = nil
        // With a log from before, the old time would go, and the new one would be crossed off.
        guard mayGoOn, yours.isAsSaved else { return nil }
        guard yours.id == account else { return begin(yours) }
        return next(doing.step, outcome, yours) ?? begin(yours)
    }

    private mutating func next(_ step: Step, _ outcome: Outcome, _ yours: YourLog) -> Job? {
        switch step {
        case .list:
            guard case .value(let value, _) = outcome, let poos = value.list?.compactMap(\.text), !poos.isEmpty else { return nil }
            left = poos
            return ask("key-read", ["key": .text(SavedAccount.token)], .token)
        case .token:
            guard let said = outcome.kept.flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
            token = said
            return ask("file-read", ["path": .text("outbox-\(account).json")], .outbox)
        case .outbox:
            if let file = outcome.kept {
                waiting = (try? JSONDecoder().decode(Waiting.self, from: file)).map { Set($0.items.compactMap { $0.logEntry?.uuidString }) }
            } else {
                waiting = outcome.isNotThere ? [] : nil
            }
            return nextPoo(yours)
        case .send(var sending):
            // It's kept, and tried again when the page shows or the network comes back. A drop that's gone needs nothing.
            guard outcome.read(Value.self) != nil || !outcome.mayPass else { return nil }
            sending.left.removeFirst()
            return send(sending, yours)
        case .listAgain(let poo):
            guard case .value(let value, _) = outcome, let poos = value.list else { return nextPoo(yours) }
            let others = poos.filter { $0.text != poo }
            return others.isEmpty ? ask("setting-delete", ["key": .text(list)], .cross(poo)) : ask("setting-write", ["key": .text(list), "value": .list(others)], .cross(poo))
        case .cross: return nextPoo(yours)
        }
    }

    private mutating func nextPoo(_ yours: YourLog) -> Job? {
        guard !left.isEmpty else { return nil }
        let poo = left.removeFirst()
        guard let entry = Self.entry(poo, yours) else { return crossOff(poo) }
        return send(Sending(poo: poo, at: entry.at, drops: entry.drops, left: entry.drops.sorted()), yours)
    }

    private mutating func send(_ sending: Sending, _ yours: YourLog) -> Job? {
        if let drop = sending.left.first {
            guard let body = try? JSONEncoder.poopalz.encode(Body(at: sending.at)) else { return nil }
            let path = drop.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? drop
            return ask(.request("PATCH", "/v1/drops/\(path)", token: token, body: body), .send(sending))
        }
        // It changed again meanwhile, or got another drop.
        if let latest = Self.entry(sending.poo, yours), latest.at != sending.at || latest.drops != sending.drops {
            left.insert(sending.poo, at: 0)
            return nextPoo(yours)
        }
        return waiting?.contains(sending.poo) == false ? crossOff(sending.poo) : nextPoo(yours)
    }

    private mutating func crossOff(_ poo: String) -> Job { ask("setting-read", ["key": .text(list)], .listAgain(poo)) }

    private static func entry(_ poo: String, _ yours: YourLog) -> GutLogEntry? { yours.log?.entries.first { $0.id.uuidString == poo } }

    private var list: String { "poopalz.toMove.\(account)" }

    private mutating func ask(_ kind: String, _ input: [String: Value], _ step: Step) -> Job { ask(.ask(kind: kind, input: .fields(input)), step) }

    private mutating func ask(_ work: Job.Work, _ step: Step) -> Job {
        count += 1
        let id = "new-times-\(count)"
        doing = (id, step)
        return Job(id: id, work: work)
    }
}
