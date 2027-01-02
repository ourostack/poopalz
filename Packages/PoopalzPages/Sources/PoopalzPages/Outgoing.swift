#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Your poos on their way to your pals, for the page that sends them. The page passes on what it hears and returns the job each
/// of `save`, `send` and the answers gives back.
///
/// Each is saved before it's sent, in the file and form the iPhone app has always had, so one that couldn't go is still there
/// when either app opens next. Its key goes with it, so our server never makes two of one.
struct Outgoing {
    private struct Shelf {
        var box = Outbox()
        var isRead = false
        /// What's there couldn't be read this time, so nothing is saved over it.
        var isStuck = false
        var isDirty = false
        /// The last save didn't work. It's tried again with the next change, or when the page next shows.
        var isUnsaved = false

        mutating func change(_ change: (inout Outbox) -> Void) {
            change(&box)
            isDirty = true
        }
    }

    /// One whose loo may still want to hear about it.
    private struct Poo {
        var key: String, path: String, at: Date
        /// What our server calls it, once it's there.
        var sent: String?
        /// Nobody was to hear of it, or our server wouldn't pass it on.
        var isPrivate = false
        var isLanding = false
    }

    private enum PhoneStep { case read(String), save(String), delete, handOver }
    private enum SendStep { case clock, drop(OutboxDrop, String, token: String) }
    private enum Ending { case sent(Int?), waiting(String), kept(String) }

    private static let phone = "out-phone", sending = "out-send", mark = "out-"
    /// For one that goes before the phone has said who you are. It's never a file.
    private static let unnamed = ""
    /// Where the iPhone app keeps those it couldn't say whose they were.
    private static let loose = "outbox.json"

    private var shelves: [String: Shelf] = [:]
    /// Nothing until the phone has said.
    private var who: YouAndPals.Who?
    private var poos: [String: Poo] = [:]
    private var count = 0
    private var onPhone: PhoneStep?
    private var onWay: SendStep?
    /// Those to try now, in order.
    private var pass: [String] = []
    /// On their way for the first time, so they aren't waiting yet.
    private var fresh: Set<String> = []
    /// What each 🚨 became while it was on its way, by its key.
    private var turned: [String: (own: OutboxDrop, at: Date)] = [:]
    private var clock = DeviceClock()
    private var timed: Set<Date> = []
    /// Deleted on another page, so they never go, also when the file still has them as it's read.
    private var deleted: Set<String> = []
    private var errands: [(id: String, value: Value)] = []
    private var errandsDone: [String] = []
    private var news: [Value] = []
    /// What iOS was last given to send, and whether it does that here.
    private var handed: [OutboxDrop]?
    private var iOSSends: Bool?
    private(set) var isOffline = false
    /// The token our server last said it doesn't know. They may have signed in again since, with another.
    private(set) var refused: String?
    /// The phone hasn't said yet whether the last save worked.
    var isSaving: Bool { onPhone != nil }
    private var tooOld = 0
    /// A link asked to see how it is with no signal. It's only for the made-up person, whose poos go nowhere.
    private var hasNoSignal = false

    static func isMine(_ id: String) -> Bool { id.hasPrefix(mark) }

    private var isPretend: Bool { hasNoSignal && who == .nobody }

    private var path: String? {
        switch who {
        case .you(let you): "outbox-\(you.id).json"
        case .unclear: Self.loose
        case .nobody: isPretend ? Self.unnamed : nil
        case nil: Self.unnamed
        }
    }

    private var box: Outbox { path.flatMap { shelves[$0]?.box } ?? Outbox() }

    // MARK: What the page tells it

    /// Starts afresh, as the page comes up.
    mutating func shown(noSignal: Bool) {
        if noSignal { hasNoSignal = true }
        tooOld = 0
        again()
    }

    /// Everything that waits is tried again, with what couldn't be read or saved.
    mutating func again() {
        for path in shelves.keys {
            shelves[path]?.isStuck = false
            if shelves[path]?.isUnsaved == true { shelves[path]?.isDirty = true }
        }
        (handed, isOffline) = (nil, isPretend)
        tryAll()
    }

    mutating func due(now: Date) { pass += box.due(now: now).map(\.id) }

    /// Whether our server could be reached for something else.
    mutating func reached(_ isReached: Bool) { isOffline = !isReached }

    /// The page that deleted them takes them out of the file too, but this has its own copy of it.
    mutating func forget(_ keys: [String]) {
        deleted.formUnion(keys)
        for path in shelves.keys where shelves[path]?.box.items.contains(where: { deleted.contains($0.id) }) == true {
            shelves[path]?.change { box in for key in keys { box.remove(key) } }
        }
    }

    private mutating func tryAll() { pass = box.items.map(\.id) }

    mutating func know(_ now: YouAndPals.Who) {
        let unnamed = who == nil ? shelves.removeValue(forKey: Self.unnamed)?.box.items ?? [] : []
        if who != now { (handed, pass, tooOld) = (nil, [], 0) }
        who = now
        if isPretend { isOffline = true }
        if let path {
            for drop in unnamed { shelves[path, default: Shelf()].change { $0.add(drop) } }
            for handle in poos.keys where poos[handle]?.path == Self.unnamed { poos[handle]?.path = path }
        } else {
            // Nobody's pals were to hear, so its loo says what the made-up person's does.
            for drop in unnamed { tell(drop.id, .sent(2)) }
        }
        tryAll()
    }

    /// Sends one. Gives back what its loo calls it, or nothing when nobody is signed in and it goes nowhere.
    mutating func send(_ kind: PooType, to audience: Audience, says: Says, isReading: Bool, now: Date) -> String? {
        if !isReading, who == nil { who = .nobody }
        guard let path else { return nil }
        count += 1
        let handle = "\(count)", drop = OutboxDrop(type: kind, audience: audience, at: now, says: says)
        poos[handle] = Poo(key: drop.id, path: path, at: now)
        if audience == .pals([]) { tell(drop.id, .kept(Self.privately)) } else { add(drop, to: path) }
        return handle
    }

    /// Whether it's on a 🚨 that your pals hear the end of, so a line goes with that.
    func canLand(_ handle: String) -> Bool { poos[handle].map { !$0.isPrivate && !$0.isLanding } ?? false }

    /// The 🚨 became something, and it's still one poo. Pals who answered the 🚨 hear how it ended.
    mutating func land(_ handle: String, as kind: PooType, says: Says, now: Date) {
        guard let poo = poos[handle], !poo.isLanding else { return }
        poos[handle]?.isLanding = true
        let own = OutboxDrop(type: kind, audience: .pals([]), at: poo.at, says: says, brewed: poo.sent)
        guard !poo.isPrivate, let warning = shelves[poo.path]?.box.items.first(where: { $0.id == poo.key }) else {
            if poo.isPrivate || poo.sent == nil { return tell(poo.key, .kept(Self.privately)) }
            poos[handle]?.key = own.id
            return add(own, to: poo.path)
        }
        // One is saved, never two, or your pals would hear of both. The key tells our server which 🚨 it was.
        var saved = own
        (saved.id, saved.audience) = (warning.id, warning.audience)
        // A line of ours was about the 🚨. Your own words still hold.
        if let before = warning.says, before.words != nil { saved.says = before }
        if case .drop(let drop, _, _) = onWay, drop.id == warning.id { turned[warning.id] = (own, now) }
        shelves[poo.path]?.change { $0.replace(saved.id, with: saved) }
        fresh.insert(saved.id)
        tryAll()
    }

    /// What iOS did while nobody was looking. It's kept until it's known what waits.
    mutating func errand(_ id: String, _ value: Value) {
        guard value["sentAsleep"] != nil, !errands.contains(where: { $0.id == id }) else { return }
        errands.append((id, value))
        runErrands()
    }

    private mutating func runErrands() {
        struct Sent: Decodable { var drop: OutboxDrop; var answer: Drop? }
        guard let path, path != Self.unnamed, shelves[path]?.isRead == true else { return }
        for errand in errands {
            errandsDone.append(errand.id)
            guard let said = errand.value["sentAsleep"], let sent = try? JSONDecoder.poopalz.decode(Sent.self, from: JSONEncoder().encode(said)) else { continue }
            guard let answer = sent.answer else { tryAll(); continue }
            // A 🚨 can have become something else since, under the same key. That still has to go.
            for path in shelves.keys {
                guard let drop = shelves[path]?.box.items.first(where: { Self.isSame($0, sent.drop) }) else { continue }
                shelves[path]?.change { $0.remove(drop.id) }
                went(drop.id, answer)
            }
        }
        errands = []
    }

    /// The same to your pals, however often each was tried.
    private static func isSame(_ one: OutboxDrop, _ other: OutboxDrop) -> Bool {
        func label(_ drop: OutboxDrop) -> Data? {
            var drop = drop
            (drop.attempts, drop.nextAttempt) = (0, drop.at)
            return try? JSONEncoder.poopalz.encode(drop)
        }
        return one.id == other.id && label(one) == label(other)
    }

    mutating func takeErrandsDone() -> [String] {
        // The host forgets one when the saves asked for so far have worked, so the save has to be asked for first.
        guard !shelves.values.contains(where: \.isDirty) else { return [] }
        defer { errandsDone = [] }
        return errandsDone
    }

    mutating func takeNews() -> Value? { news.isEmpty ? nil : news.removeFirst() }

    // MARK: Saving

    /// The next thing for the phone, one at a time: what waits is read, then what changed is saved, and then iOS gets its copy.
    mutating func save() -> Job? {
        guard onPhone == nil, let path, path != Self.unnamed else { return nil }
        let wanted = [path] + (path == Self.loose ? [] : [Self.loose]) + shelves.filter(\.value.isDirty).keys.sorted()
        func file(_ step: PhoneStep, _ kind: String, _ path: String, _ bytes: Data? = nil) -> Job {
            onPhone = step
            return Job(id: Self.phone, work: .ask(kind: kind, input: .fields(["path": .text(path)].merging(bytes == nil ? [:] : ["bytes": .number(0)]) { $1 }), bytes: bytes.map { [$0] } ?? []))
        }
        for path in wanted where shelves[path]?.isRead != true && shelves[path]?.isStuck != true { return file(.read(path), "file-read", path) }
        if path != Self.loose { adoptLoose(into: path) }
        for path in wanted where shelves[path]?.isDirty == true && shelves[path]?.isRead == true {
            let box = shelves[path]?.box ?? Outbox()
            if path == Self.loose, box.isEmpty {
                // Those in it have to be safe in yours first.
                if shelves.contains(where: { $0.key != path && $0.value.isUnsaved }) { continue }
                shelves[path]?.isDirty = false
                return file(.delete, "file-delete", path)
            }
            shelves[path]?.isDirty = false
            guard let bytes = try? JSONEncoder.poopalz.encode(box) else { continue }
            return file(.save(path), "file-write", path, bytes)
        }
        guard case .you = who, iOSSends != false, shelves[path]?.isRead == true, handed != box.items, let list = try? JSONDecoder().decode(Value.self, from: JSONEncoder.poopalz.encode(box)) else { return nil }
        (handed, onPhone) = (box.items, .handOver)
        return Job(id: Self.phone, work: .ask(kind: "App.SendAsleep", input: list))
    }

    /// Those that waited while the phone couldn't say whose they were are yours, and older than your own.
    private mutating func adoptLoose(into path: String) {
        guard shelves[path]?.isRead == true, shelves[Self.loose]?.isRead == true, let items = shelves[Self.loose]?.box.items, !items.isEmpty else { return }
        shelves[path]?.change { box in box = Outbox(items: items.filter { item in !box.items.contains { $0.id == item.id } } + box.items) }
        shelves[Self.loose]?.change { $0.removeAll() }
        for handle in poos.keys where poos[handle]?.path == Self.loose { poos[handle]?.path = path }
        tryAll()
    }

    private mutating func saved(_ step: PhoneStep, _ outcome: Outcome) {
        var hasWorked = false
        if case .value = outcome { hasWorked = true }
        switch step {
        case .read(let path):
            var shelf = shelves[path] ?? Shelf()
            switch outcome {
            case .value(let value, let bytes):
                let place = value.number.flatMap { Int(exactly: $0) } ?? -1
                let before = bytes.indices.contains(place) ? (try? JSONDecoder.poopalz.decode(Outbox.self, from: bytes[place]))?.items ?? [] : []
                shelf.box = Outbox(items: before.filter { item in !deleted.contains(item.id) && !shelf.box.items.contains { $0.id == item.id } } + shelf.box.items)
                shelf.isRead = true
            case .failed("missing"), .failed("damaged"), .failed("unsupported"): shelf.isRead = true
            default: shelf.isStuck = true
            }
            shelves[path] = shelf
            runErrands()
            tryAll()
        case .save(let path): shelves[path]?.isUnsaved = !hasWorked
        case .delete: shelves[Self.loose]?.isUnsaved = !hasWorked
        case .handOver:
            if hasWorked { iOSSends = true } else if outcome == .failed("unsupported") { iOSSends = false }
        }
    }

    // MARK: Sending

    /// Older ones go before it, so your pals hear in the order things happened.
    private mutating func add(_ drop: OutboxDrop, to path: String) {
        shelves[path, default: Shelf()].change { $0.add(drop) }
        fresh.insert(drop.id)
        tryAll()
    }

    /// The next one to our server, one at a time and never before it's saved. `token` is yours, once the phone has given it.
    mutating func send(token: String?, isReading: Bool, now: Date) -> Job? {
        guard onWay == nil, !isReading, who != nil, let path, let shelf = shelves[path] else { return nil }
        if isPretend {
            if !shelf.box.isEmpty, !pass.isEmpty { noReply(path, now: now) }
            return nil
        }
        guard shelf.isRead || shelf.isStuck, !shelf.isDirty || shelf.isStuck else { return nil }
        switch onPhone {
        case .read, .save: return nil
        default: break
        }
        pass = pass.filter { key in shelf.box.items.contains { $0.id == key } }
        let next = shelf.box.items.filter { pass.contains($0.id) }
        guard let drop = next.first else { return nil }
        guard let token else {
            fail(next.map(\.id), path, Self.soon, now: now)
            pass = []
            return nil
        }
        let times = Set(next.map(\.at)).subtracting(timed)
        if !times.isEmpty {
            timed.formUnion(times)
            onWay = .clock
            let asked = clock.ask(about: times.sorted())
            // The page has a clock of its own, and both count from 1.
            return Job(id: Self.mark + asked.id, work: asked.work)
        }
        pass.removeAll { $0 == drop.id }
        let day = Date(timeIntervalSince1970: drop.at.timeIntervalSince1970 + clock.minutes(at: drop.at) * 60).formatted(.iso8601.year().month().day())
        let isFirst = fresh.contains(drop.id)
        // A prompt one leaves the time to our server, whose clock is right even when the phone's isn't. So does a 🚨 that took
        // over a day, which the server would refuse.
        let at = (10..<Outbox.maxAge).contains(now.timeIntervalSince(drop.at)) ? drop.at : nil
        let body = isFirst ? DropBody(type: drop.type, to: drop.audience, clientID: drop.id, at: at, day: day, loo: .anyone, says: drop.says ?? Says(), brewed: drop.brewed) : DropBody(drop, day: day)
        guard let bytes = try? JSONEncoder.poopalz.encode(body) else { return nil }
        onWay = .drop(drop, path, token: token)
        return Job(id: Self.sending, work: .request("POST", "/v1/drops", token: token, body: bytes))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) {
        if id == Self.phone {
            guard let step = onPhone else { return }
            onPhone = nil
            return saved(step, outcome)
        }
        let step = onWay
        onWay = nil
        if id.hasPrefix(Self.mark + "clock-") { return clock.answer(String(id.dropFirst(Self.mark.count)), outcome) }
        guard case .drop(let drop, let path, let token)? = step else { return }
        let sent = outcome.read(DropResponse.self, by: .poopalz)?.drop, became = turned.removeValue(forKey: drop.id)
        if outcome.hasReply { isOffline = false }
        if outcome.isSignedOut { refused = token }
        // Crossed off meanwhile, because iOS got it there, or a 🚨 that became something.
        let isHere = shelves[path]?.box.items.contains(drop) == true
        if let became, shelves[path]?.box.items.contains(where: { $0.id == drop.id }) == true, sent != nil || !outcome.mayPass {
            // If iOS may have sent its copy by now, a second key would make a second poo.
            guard iOSSends != true || now.timeIntervalSince(became.at) < 20 else { return pass.insert(drop.id, at: 0) }
            var own = became.own
            own.brewed = sent?.id
            shelves[path]?.change { $0.replace(drop.id, with: own) }
            for handle in poos.keys where poos[handle]?.key == drop.id { poos[handle]?.key = own.id }
            fresh.remove(drop.id)
            fresh.insert(own.id)
            pass.insert(own.id, at: 0)
        } else if let sent {
            guard isHere else { return }
            shelves[path]?.change { $0.remove(drop.id) }
            went(drop.id, sent)
        } else if !outcome.hasReply {
            noReply(path, now: now)
        } else if outcome.isSignedOut {
            fail(shelves[path]?.box.items.map(\.id) ?? [], path, Self.signedOut, now: now)
            pass = []
        } else if outcome.mayPass {
            pass.removeAll { $0 == drop.id }
            if isHere { fail([drop.id], path, Self.busy, now: now) } else if became != nil { pass.insert(drop.id, at: 0) }
        } else if isHere {
            shelves[path]?.change { $0.remove(drop.id) }
            let isStale = outcome.refusal?.code == "stale_drop"
            if isStale, !fresh.contains(drop.id) { tooOld += 1 }
            tell(drop.id, .kept(isStale ? Self.stale : [Self.privately, outcome.refusal?.message].compactMap { $0 }.joined(separator: " ")))
        }
    }

    /// No signal, so the rest wait too. Our server says when one is too old, but with no answer that's worked out here.
    private mutating func noReply(_ path: String, now: Date) {
        (isOffline, pass) = (true, [])
        var old: [OutboxDrop] = []
        shelves[path]?.change { old = $0.pruneStale(now: now) }
        for drop in old { tell(drop.id, .kept(Self.stale)) }
        tooOld += old.count
        fail(shelves[path]?.box.items.map(\.id) ?? [], path, iOSSends == true ? Self.offlineWithHelp : Self.offline, now: now)
    }

    private mutating func fail(_ keys: [String], _ path: String, _ words: String, now: Date) {
        guard !keys.isEmpty else { return }
        shelves[path]?.change { box in for key in keys { box.failed(key, now: now) } }
        let isSafe = shelves[path].map { !$0.isStuck && !$0.isUnsaved } ?? true
        for key in keys { tell(key, .waiting(isSafe ? words : Self.unsaved)) }
    }

    private mutating func went(_ key: String, _ drop: Drop) {
        for handle in poos.keys where poos[handle]?.key == key { poos[handle]?.sent = drop.id }
        isOffline = false
        // A 🚨 over a day old stays one, whatever it became.
        let hasLanded = drop.type != .warning || poos.values.first { $0.key == key }?.isLanding != true
        tell(key, hasLanded ? .sent(drop.recipientCount) : .kept(Self.privately))
    }

    // MARK: What it says

    /// Tells the loo how its poo went.
    private mutating func tell(_ key: String, _ ending: Ending) {
        fresh.remove(key)
        guard let (handle, poo) = poos.first(where: { $0.value.key == key }) else { return }
        var said: [String: Value] = ["drop": .text(handle)]
        switch ending {
        case .waiting(let words): said["told"] = .text(words)
        case .kept(let words):
            poos[handle]?.isPrivate = true
            (said["told"], said["pals"]) = (.text(words), .number(0))
        case .sent(let pals) where poo.isLanding && pals != 0: said["told"] = .text(Loo.ended)
        case .sent(let pals):
            said["told"] = .text(Loo.sent(to: pals ?? Loo.everyone))
            if !poo.isLanding { said["pals"] = .number(Double(pals ?? Loo.everyone)) }
        }
        news.append(.fields(said))
    }

    /// How many your pals will still be told about, and haven't been tried just now.
    private var waiting: Int { box.items.filter { $0.earlier != true && !fresh.contains($0.id) }.count }

    /// What the page says about those that didn't go.
    var words: [String] {
        guard path != nil else { return [] }
        var words: [String] = []
        if tooOld > 0 { words.append(tooOld == 1 ? "One poo waited a day to send, so your pals weren't told. It's still in your log." : "\(tooOld) poos waited a day to send, so your pals weren't told. They're still in your log.") }
        if waiting > 0 { words.append("\(waiting) drop\(waiting == 1 ? "" : "s") waiting to tell your pals") } else if isOffline { words.append("Offline: drops still go in your private log.") }
        return words
    }

    /// When to try again. An answer that's still to come sees to that itself.
    func nextWork(isReading: Bool) -> Date? {
        guard case .you = who, !isReading, onWay == nil, onPhone == nil, pass.isEmpty else { return nil }
        return box.nextAttempt
    }

    private static let privately = "Logged privately."
    private static let stale = "It waited a day to send, so your pals weren't told. It's still in your log."
    private static let signedOut = "Logged. Will tell your pals once you've signed in again."
    private static let offlineWithHelp = "Will tell your pals when you're back online. Just don't swipe Poopalz away."
    private static let offline = "Will tell your pals when you're back online with Poopalz open."
    private static let busy = "Poopalz is busy right now. It'll tell your pals soon, as long as it's open."
    private static let soon = "Will tell your pals soon. Open Poopalz again if it takes a while."
    private static let unsaved = "Your pals haven't heard yet, and your phone couldn't save it. Keep Poopalz open until they have."
}
