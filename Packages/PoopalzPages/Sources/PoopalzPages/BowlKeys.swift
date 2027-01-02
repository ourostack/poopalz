#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import Locks
import PoopalzRules

/// The keys that open what pals in whose inner bowl you are show you. Each phone has its own, in the place and by the names the
/// iPhone app has always had, and pals get the other half from our server. It asks for one thing at a time, and is done when this
/// phone holds a key that pals have.
struct BowlKeys {
    private enum Step: Equatable { case known, made, key(String), save(String), note, publish }

    static let mark = "bowl-"
    private var id: String?
    private var step: Step?
    private var isOver = false
    /// The ids of those our server has of yours, and of those this phone made.
    private var known: [String] = [], made: [String] = []
    private var toRead: [String] = []
    private var held: [String: Data] = [:]
    private var opened: [String: (locked: [String: String], words: String?)] = [:]

    init() {}
    private init(id: String) { self.id = id }

    mutating func begin(for id: String) {
        if self.id != id { self = BowlKeys(id: id) }
    }

    mutating func next(token: String) -> Job? {
        guard id != nil, step == nil, !isOver else { return nil }
        return ask(.known, .request("GET", "/v1/bowl", token: token))
    }

    /// The next thing to ask for. Nothing when it has all it can get this time.
    mutating func answer(_ outcome: Outcome, token: String?) -> Job? {
        struct Keys: Decodable { var mine: [String] }
        guard let id, let step else { return nil }
        switch step {
        case .known:
            guard let keys = outcome.read(Keys.self) else { return stop() }
            known = keys.mine.compactMap(BowlLock.keyID(ofSent:))
            return ask(.made, .read(setting: "poopalz.bowl.\(id)"))
        case .made:
            if case .value(let value, _) = outcome { made = (value.list ?? []).compactMap(\.text) } else if !outcome.isNotThere { return stop() } else { made = [] }
            toRead = (known + made.filter { !known.contains($0) }).filter { held[$0] == nil }
            return read(token)
        case .key(let key):
            if let bytes = outcome.kept { held[key] = bytes } else if outcome != .failed("missing") { return stop(forGood: outcome == .failed("unsupported")) }
            return read(token)
        case .save(let key):
            // Pals never get the half of one that this phone couldn't keep.
            guard case .value = outcome else {
                held[key] = nil
                return stop()
            }
            made.append(key)
            return ask(.note, .save(setting: "poopalz.bowl.\(id)", .list(made.map { .text($0) })))
        case .note: return publish(token)
        case .publish: return stop(forGood: outcome.isDone)
        }
    }

    private mutating func read(_ token: String?) -> Job? {
        if !toRead.isEmpty {
            let key = toRead.removeFirst()
            return ask(.key(key), .read(key: name(key)))
        }
        if known.contains(where: { held[$0] != nil }) { return stop(forGood: true) }
        if held.isEmpty {
            let key = BowlLock.newKey()
            guard let id = (try? BowlLock.publicText(of: key)).flatMap(BowlLock.keyID(ofSent:)) else { return stop() }
            held[id] = key
            return ask(.save(id), .save(key: name(id), key))
        }
        return publish(token)
    }

    private mutating func publish(_ token: String?) -> Job? {
        // It goes up the next time, when the phone is asking who's here again.
        guard let token, let key = made.last(where: { held[$0] != nil }).flatMap({ held[$0] }), let half = try? BowlLock.publicText(of: key),
              let body = try? JSONEncoder().encode(["key": half]) else { return stop() }
        return ask(.publish, .request("PUT", "/v1/bowl/key", token: token, body: body))
    }

    @discardableResult
    mutating func stop(forGood: Bool = false) -> Job? {
        (step, isOver) = (nil, isOver || forGood)
        return nil
    }

    private mutating func ask(_ step: Step, _ work: Job.Work) -> Job {
        self.step = step
        return Job(id: Self.mark, work: work)
    }

    private func name(_ key: String) -> String { "log-key/\(id ?? "").bowl.\(key)" }

    /// How a pal's poo went, if they picked you to see it.
    mutating func words(of item: FeedItem) -> String? {
        guard let id, let locked = item.details, !item.mine else { return nil }
        // One that didn't open may yet, with a key that comes later.
        if let known = opened[item.id], known.locked == locked, known.words != nil { return known.words }
        var words: String?
        for (key, blob) in locked where words == nil {
            guard let held = held[key], let plain = try? BowlLock.open(blob, key: held, from: item.from.id, to: id, drop: item.id) else { continue }
            words = (try? JSONDecoder.poopalz.decode(ShownDetails.self, from: plain))?.words
        }
        // Empty when all of it is from a newer app.
        opened[item.id] = (locked, words?.isEmpty == true ? nil : words)
        return opened[item.id]?.words
    }
}
