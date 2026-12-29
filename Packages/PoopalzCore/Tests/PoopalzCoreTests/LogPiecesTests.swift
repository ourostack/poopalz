import Foundation
import Testing
@testable import PoopalzCore

/// The log read, merged and written in pieces has to agree with `JSONDecoder`, `JSONEncoder` and `GutLog.merging`.
/// What's random comes from the seed a failure names.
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
    let far = Date(timeIntervalSince1970: Double.random(in: -2.3e9...7.4e9, using: &d))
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
            #expect(run(LogMerger(phone: a, server: b), n).log == GutLog.merging(phone: a, server: b), "seed \(seed)")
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

    /// Drops logged, the app closed and the file refusing, between any two steps of a save.
    @Test func aSaveInPiecesLosesNothing() throws {
        var meanwhile = 0, closed = 0, aside = 0, refused = 0
        for seed in 0..<400 {
            var d = Dice(s: UInt64(seed) &+ 99_999)
            var disk: [UInt8]? = Array(try JSONEncoder.poopalz.encode(random(&d)))
            // Every drop whose save has ended.
            var promised = Set(slow(disk!)!.entries.map(\.id)), waiting: [(UUID, Int)] = []
            // The log couldn't be opened, so memory starts with nothing.
            var keeper = LogKeeper(GutLog(), piece: Int.random(in: 1...9, using: &d))
            func drop(_ d: inout Dice) {
                let e = GutLogEntry(type: .stanky, at: Date(timeIntervalSince1970: 1.8e9 + Double(Int.random(in: 0..<9999, using: &d))))
                keeper.change { $0.add(e) }
                waiting.append((e.id, keeper.changes))
            }
            if seed % 6 == 0 { disk!.removeLast(3); promised = [] }
            for _ in 0..<3 {
                drop(&d)
                var want = keeper.next(.go), got = LogKeeper.Got.go, steps = 0
                while want != .saved, want != .failed {
                    steps += 1
                    if steps < 400, Int.random(in: 0..<25, using: &d) == 0 { drop(&d); meanwhile += 1 }
                    if Int.random(in: 0..<120, using: &d) == 0 {
                        // Closed: what's in memory is gone, and the next launch reads the file.
                        closed += 1
                        keeper = LogKeeper(disk.flatMap(slow) ?? GutLog(), piece: 4); waiting = []
                        drop(&d)
                        want = keeper.next(.go); continue
                    }
                    let refuses = Int.random(in: 0..<20, using: &d) == 0
                    switch want {
                    case .read where refuses, .write where refuses: got = .refused; refused += 1
                    case .read: got = .file(disk)
                    case .write(let bytes): disk = bytes; got = .done
                    case .setAside: disk = nil; aside += 1; got = .done
                    default: got = .go
                    }
                    want = keeper.next(got)
                    promised.formUnion(waiting.filter { $0.1 <= keeper.kept }.map(\.0))
                    waiting.removeAll { $0.1 <= keeper.kept }
                    // The file is always a whole log with everything promised, or one that was damaged from the start.
                    #expect(promised.isSubset(of: Set((disk.flatMap(slow) ?? GutLog()).entries.map(\.id))), "seed \(seed)")
                }
                #expect(!keeper.saving)
                if want == .saved {
                    #expect(waiting.isEmpty && slow(disk!) == keeper.log, "seed \(seed)")
                }
            }
        }
        #expect(meanwhile > 100 && closed > 50 && aside > 20 && refused > 50)
    }

    @Test func aSaveThatsDroppedWritesNothingMore() throws {
        var keeper = LogKeeper(GutLog(), piece: 1)
        keeper.change { $0.add(GutLogEntry(type: .goodOl, at: Clock.now)) }
        #expect(keeper.next(.go) == .read)
        #expect(keeper.next(.file(nil)) == .pause)
        #expect(keeper.saving)
        keeper.stop()
        #expect(!keeper.saving && keeper.kept == 0)
        #expect(keeper.next(.go) == .read, "the next save starts from the beginning")
    }
}
