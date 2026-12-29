import Foundation
import Testing
@testable import Rules

private enum Clock { static let now = Date(timeIntervalSince1970: 1_800_000_000) }

/// The log read, merged and written in pieces has to agree with `JSONDecoder`, `JSONEncoder` and `GutLog.merging`.
/// What's random comes from the seed a failure names, apart from the order inside a set.
private struct Dice: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private let words = ["", "ok", "Ten \"out\" of\\ten/", "line\nbreak\ttab\r", "💩 porridge é", "\u{1}\u{8}\u{c}\u{1f}\u{7f}", "\u{2028}ZWJ 👩‍👩‍👧", String(repeating: "long ", count: 30)]
private let ids = (0..<30).map { k in
    var d = Dice(s: UInt64(k))
    return withUnsafeBytes(of: (d.next(), d.next())) { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
}
/// Dates outside 1900 to 2199, or near 2001, are left to `JSONDecoder`.
private func ordinary(_ t: Double) -> Bool { t >= -2_208_988_800 && t < 7_258_118_399 && abs(t - 978_307_200) > 33_600_000 }
private func allOrdinary(_ l: GutLog) -> Bool {
    var all: [Date?] = [l.bowl?.at, l.forgot]
    for e in l.entries { all += [e.at, e.editedAt, e.shownAt] }
    for gone in (l.deleted ?? [:]).values { all.append(gone) }
    return all.allSatisfy { d in d == nil || ordinary(d!.timeIntervalSince1970) }
}
private func when(_ d: inout Dice) -> Date {
    let near = Date(timeIntervalSince1970: 1.8e9 + Double(Int.random(in: 0..<40, using: &d)) * 0.001)
    let far = Date(timeIntervalSince1970: Double.random(in: -2.3e9...7.2e9, using: &d))
    return Int.random(in: 0..<4, using: &d) == 0 ? far : near
}
private func some(_ from: [String], _ d: inout Dice) -> [String] { from.filter { _ in Bool.random(using: &d) } }
/// A log as JSON, so every field can hold anything the format allows.
private func random(_ d: inout Dice, tidy: Bool = true) -> GutLog {
    let e = JSONEncoder.poopalz
    func j<T: Encodable>(_ v: T) -> String { String(decoding: try! e.encode(v), as: UTF8.self) }
    func maybe(_ s: String, _ d: inout Dice) -> [String] { Int.random(in: 0..<3, using: &d) == 0 ? [s] : [] }
    let picked = ids.filter { _ in Bool.random(using: &d) }
    let entries = picked.map { id -> String in
        var f = ["\"id\":\(j(id))", "\"at\":\(j(when(&d)))", "\"type\":\(j(["goodOl", "fromTheFuture", "stanky"].randomElement(using: &d)!))", "\"notices\":\(j(some(["blood", "cramps"], &d)))"]
        f += maybe("\"bristol\":\(Int.random(in: 1...7, using: &d))", &d) + maybe("\"noticed\":\(j(some(["strained", "new"], &d)))", &d)
        f += maybe("\"dropID\":\(j(["d1", "d2", "d3"].randomElement(using: &d)!))", &d) + maybe("\"earlierDrops\":\(j(some(["d1", "d2", "d3"], &d)))", &d)
        f += maybe("\"editedAt\":\(j(when(&d)))", &d) + maybe("\"badges\":\(j(some(["elbowThigh", "x"], &d)))", &d) + maybe("\"ate\":\(j(some(["spicy", "kale"], &d)))", &d)
        f += maybe("\"ateNote\":\(j(words.randomElement(using: &d)!))", &d) + maybe("\"spot\":[\(Double.random(in: -90...90, using: &d)),\(Int.random(in: -180...180, using: &d))]", &d)
        f += maybe("\"shown\":\(j(some(["p1", "p2"], &d)))", &d) + maybe("\"shownAt\":\(j(when(&d)))", &d)
        return "{" + f.shuffled(using: &d).joined(separator: ",") + "}"
    }
    func gone(_ v: (inout Dice) -> String, _ d: inout Dice) -> String { "{" + ids.filter { _ in Int.random(in: 0..<5, using: &d) == 0 }.map { "\(j($0)):\(v(&d))" }.joined(separator: ",") + "}" }
    var all = ["\"entries\":[" + entries.joined(separator: ",") + "]"]
    all += maybe("\"deleted\":" + gone({ j(when(&$0)) }, &d), &d) + maybe("\"deletedDrops\":" + gone({ j(some(["d1", "d2"], &$0)) }, &d), &d)
    all += maybe("\"bowl\":{\"at\":\(j(when(&d))),\"pals\":\(j(some(["p1", "p2"], &d)))}", &d) + maybe("\"forgot\":\(j(when(&d)))", &d)
    let log = try! JSONDecoder.poopalz.decode(GutLog.self, from: Data(("{" + all.shuffled(using: &d).joined(separator: ", ") + "}").utf8))
    // The app always keeps its entries in order.
    return tidy ? GutLog.merging(phone: GutLog(), server: log) : log
}
private func run<P: InPieces>(_ p: P, _ n: Int) -> P { var p = p; while !p.step(n) {}; return p }
private func slow(_ b: [UInt8]) -> GutLog? { try? JSONDecoder.poopalz.decode(GutLog.self, from: Data(b)) }

@Suite struct TheLogInPieces {
    @Test func aRandomLogReadsWritesAndMergesAsBefore() throws {
        for seed in 0..<200 {
            var d = Dice(s: UInt64(seed)); let n = [1, 2, 7, 1000].randomElement(using: &d)!
            let a = random(&d, tidy: seed % 5 != 0), b = random(&d, tidy: seed % 7 != 0)
            let plain = Array(try JSONEncoder.poopalz.encode(a)), fast = run(LogWriter(a), n).bytes
            // Apple's encoder may put ids in another order, so what counts is the size and what it means.
            #expect(fast.count == plain.count && slow(fast) == slow(plain), "seed \(seed)")
            let read = run(LogReader(plain), n)
            #expect(try read.get() == slow(plain), "seed \(seed)")
            #expect(!read.fellBack || !allOrdinary(a), "seed \(seed)")
            let both = run(LogMerger(phone: a, server: b), n)
            #expect(both.log == GutLog.merging(phone: a, server: b) && !both.fellBack, "seed \(seed)")
            #expect(run(LogMerger(phone: a, server: a), n).log == GutLog.merging(phone: a, server: a), "seed \(seed)")
        }
    }

    @Test func aDamagedFileIsReadOrRefusedAsBefore() throws {
        for seed in 0..<200 {
            var d = Dice(s: UInt64(seed) &+ 5000)
            let plain = Array(try JSONEncoder.poopalz.encode(random(&d)))
            for _ in 0..<6 {
                var c = plain
                let k = Int.random(in: 0..<c.count, using: &d)
                switch Int.random(in: 0..<5, using: &d) {
                case 0: c = Array(c[..<k])
                case 1: c[k] = UInt8.random(in: 0...255, using: &d)
                case 2: c[k] = Array("{}[],:\"\\0123456789.-eEnull \u{0}".utf8).randomElement(using: &d)!
                case 3: c.remove(at: k)
                default: c.insert(contentsOf: c[k..<min(c.count, k + 40)], at: k)
                }
                #expect((try? run(LogReader(c), 3).get()) == slow(c), "seed \(seed): \(String(decoding: c, as: UTF8.self))")
            }
        }
    }

    @Test func aDateIsTheSameToTheLastBit() throws {
        var d = Dice(s: 7)
        for _ in 0..<2000 {
            let log = GutLog(entries: [GutLogEntry(type: .goodOl, at: Date(timeIntervalSince1970: Double.random(in: -2.2e9...7.2e9, using: &d)))])
            let text = Array(try JSONEncoder.poopalz.encode(log))
            #expect(run(LogWriter(log), 9).bytes == text)
            #expect(try run(LogReader(text), 9).get().entries[0].at == slow(text)!.entries[0].at)
        }
    }

    @Test func anIdTwiceInOneCopyMergesAsBefore() throws {
        for seed in 0..<100 {
            var d = Dice(s: UInt64(seed) &+ 900)
            var a = random(&d), b = random(&d)
            if let e = a.entries.randomElement(using: &d) { a.add(e) }
            if seed % 2 == 0, let e = b.entries.randomElement(using: &d) { b.add(e) }
            #expect(run(LogMerger(phone: a, server: b), 5).log == GutLog.merging(phone: a, server: b), "seed \(seed)")
        }
    }

    @Test func numbersThatDontFitAreRefusedAsBefore() throws {
        let entry = GutLogEntry(type: .goodOl, at: Clock.now)
        var log = GutLog(entries: [entry]); log.setSpot([1, 2.5], on: entry.id)
        let text = String(decoding: try JSONEncoder.poopalz.encode(log), as: UTF8.self)
        #expect(text.contains("[1,2.5]"))
        for number in ["1" + String(repeating: "0", count: 400), "0." + String(repeating: "0", count: 400) + "1", "-0", "01", "1.", "1e3"] {
            let odd = Array(text.replacingOccurrences(of: "[1,2.5]", with: "[1,\(number)]").utf8)
            #expect((try? run(LogReader(odd), 1).get()) == slow(odd), "\(number.prefix(9))")
        }
        for number in [Double.nan, .infinity] {
            var log = GutLog(entries: [entry]); log.setSpot([1, number], on: entry.id)
            #expect(run(LogWriter(log), 1).failed)
            #expect(throws: (any Error).self) { try JSONEncoder.poopalz.encode(log) }
        }
    }

    /// Drops logged, changed, deleted and cleared, the app closed and the file refusing, between any two steps of a save.
    @Test func aSaveInPiecesKeepsEveryChange() throws {
        /// What the person did, and what each finished save has to have kept.
        struct Person { var drops: Set<UUID> = [], gone: Set<UUID> = [], notes: [UUID: String] = [:] }
        var seen: [String: Int] = [:]
        for seed in 0..<400 {
            var d = Dice(s: UInt64(seed) &+ 99_999), serial = 0
            var disk: [UInt8]? = Array(try JSONEncoder.poopalz.encode(random(&d)))
            let damaged = seed % 6 == 0
            if damaged { disk!.removeLast(3) }
            var now = Person(drops: Set((slow(disk!) ?? GutLog()).entries.map(\.id))), kept = now, waiting: [(Person, Int)] = []
            // Every third time the log couldn't be opened, so memory starts with nothing.
            var keeper = LogKeeper(seed % 3 == 0 ? GutLog() : slow(disk!) ?? GutLog(), piece: Int.random(in: 1...9, using: &d))
            func act(_ d: inout Dice) {
                serial += 1
                // Later than anything in the log, and still a date the fast reader takes.
                let at = Date(timeIntervalSince1970: 7.21e9 + Double(serial)), one = keeper.log.entries.randomElement(using: &d)?.id
                switch Int.random(in: 0..<10, using: &d) {
                case 0:
                    keeper.change { $0.removeAll(now: at) }
                    now.gone.formUnion(now.drops); (now.drops, now.notes) = ([], [:]); seen["cleared", default: 0] += 1
                case 1, 2:
                    guard let one else { return }
                    keeper.change { $0.remove(one, now: at) }
                    now.gone.insert(one); now.drops.remove(one); now.notes[one] = nil; seen["deleted", default: 0] += 1
                case 3, 4:
                    guard let one else { return }
                    let note = "note \(serial)"
                    keeper.change { $0.edit(one, now: at) { $0.ateNote = note } }
                    now.notes[one] = note; seen["edited", default: 0] += 1
                default:
                    let e = GutLogEntry(type: .stanky, at: Date(timeIntervalSince1970: 1.8e9 + Double(Int.random(in: 0..<9999, using: &d))))
                    keeper.change { $0.add(e) }
                    now.drops.insert(e.id); seen["logged", default: 0] += 1
                }
                waiting.append((now, keeper.changes))
            }
            func has(_ log: GutLog, _ p: Person) -> Bool {
                let ids = log.entries.map(\.id)
                return Set(ids).count == ids.count && p.drops.isSubset(of: ids)
            }
            for _ in 0..<3 {
                act(&d)
                var save = keeper.save()!, want = keeper.next(.go, of: save)!, steps = 0
                let another = keeper.save()
                #expect(another == nil)
                while want != .saved, want != .failed {
                    steps += 1
                    if steps < 300, Int.random(in: 0..<20, using: &d) == 0 { act(&d) }
                    if Int.random(in: 0..<150, using: &d) == 0 {
                        // Closed: what's in memory is gone, and the next launch opens the file.
                        seen["closed", default: 0] += 1
                        let whole = disk.flatMap(slow) ?? GutLog()
                        keeper = LogKeeper(whole, piece: 4); waiting = []
                        // A write can have landed that the save hadn't heard of yet. Either way the file is what counts now.
                        now = Person(drops: Set(whole.entries.map(\.id)), gone: kept.gone, notes: Dictionary(uniqueKeysWithValues: whole.entries.compactMap { e in e.ateNote.map { (e.id, $0) } }))
                        kept = now
                        act(&d)
                        save = keeper.save()!; want = keeper.next(.go, of: save)!
                        continue
                    }
                    var got = LogKeeper.Got.go
                    let refuses = Int.random(in: 0..<20, using: &d) == 0
                    switch want {
                    case .write(let bytes) where refuses:
                        // Some land all the same.
                        if Bool.random(using: &d) { disk = bytes; seen["landed", default: 0] += 1 }
                        got = .refused
                    case .read where refuses, .setAside where refuses: got = .refused; seen["refused", default: 0] += 1
                    case .read: got = .file(disk)
                    case .write(let bytes): disk = bytes; got = .done
                    case .setAside: disk = nil; got = .done; seen["set aside", default: 0] += 1
                    default: break
                    }
                    want = keeper.next(got, of: save)!
                    if let last = waiting.last(where: { $0.1 <= keeper.kept }) { kept = last.0 }
                    waiting.removeAll { $0.1 <= keeper.kept }
                    // The file is a whole log with everything kept, unless it was damaged from the start and is still there.
                    if let bytes = disk {
                        let log = slow(bytes)
                        #expect(log != nil || damaged, "seed \(seed)")
                        // Later changes may be in it as well: a write lands before the save hears of it.
                        if let log { #expect(has(log, Person(drops: kept.drops.subtracting(now.gone))), "seed \(seed)") }
                    }
                }
                #expect(!keeper.saving)
                #expect(has(keeper.log, now) || want == .failed, "seed \(seed)")
                if want == .saved {
                    let log = slow(disk!)!
                    #expect(waiting.isEmpty && log == keeper.log, "seed \(seed)")
                    #expect(has(log, now) && now.gone.isDisjoint(with: log.entries.map(\.id)), "seed \(seed)")
                    for (id, note) in now.notes { #expect(log.entries.first { $0.id == id }?.ateNote == note, "seed \(seed)") }
                }
            }
        }
        for what in ["logged", "edited", "deleted", "cleared", "closed", "refused", "landed", "set aside"] { #expect(seen[what, default: 0] > 20, "\(what)") }
    }

    private func write(_ keeper: inout LogKeeper, _ save: Int, _ file: [UInt8]?) -> [UInt8]? {
        var want = keeper.next(.go, of: save)
        while let now = want {
            switch now {
            case .read: want = keeper.next(.file(file), of: save)
            case .pause: want = keeper.next(.go, of: save)
            case .write(let bytes): return bytes
            default: return nil
            }
        }
        return nil
    }

    @Test func aStoppedSaveWantsNothingMoreAndCantAnswerForTheNext() {
        var keeper = LogKeeper(GutLog(), piece: 1)
        keeper.change { $0.add(GutLogEntry(type: .goodOl, at: Clock.now)) }
        let first = keeper.save()!, one = write(&keeper, first, nil)
        #expect(one != nil)
        keeper.stop()
        #expect(!keeper.saving && keeper.kept == 0)
        let afterStop = keeper.next(.done, of: first)
        #expect(afterStop == nil, "or it would write a deleted log back")
        keeper.change { $0.add(GutLogEntry(type: .stanky, at: Clock.now)) }
        let second = keeper.save()!, two = write(&keeper, second, nil)
        #expect(two != nil)
        let late = keeper.next(.done, of: first)
        #expect(late == nil && keeper.kept == 0, "the first save's file isn't the second's")
        let done = keeper.next(.done, of: second)
        #expect(done == .saved && keeper.kept == 2)
    }

    @Test func aLogThatCouldntBeOpenedCanStillBeCleared() throws {
        let old = GutLog(entries: [GutLogEntry(type: .goodOl, at: Clock.now)])
        var keeper = LogKeeper(GutLog(), piece: 1)
        keeper.change { $0.removeAll(now: Clock.now) }
        let save = keeper.save()!
        let file = Array(try JSONEncoder.poopalz.encode(old)), written = write(&keeper, save, file)
        let bytes = try #require(written)
        #expect(slow(bytes)?.entries == [] && keeper.log.entries.isEmpty)
        #expect(slow(bytes)?.deleted?.keys.contains(old.entries[0].id.uuidString) == true)
    }

    @Test func aSpotThatIsntANumberLeavesTheFileAlone() {
        let entry = GutLogEntry(type: .goodOl, at: Clock.now)
        var keeper = LogKeeper(GutLog(entries: [entry]), piece: 1)
        keeper.change { $0.setSpot([.nan, 1], on: entry.id) }
        let save = keeper.save()!
        let written = write(&keeper, save, nil)
        #expect(written == nil)
        #expect(!keeper.saving && keeper.kept == 0)
    }
}
