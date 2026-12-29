#if LEAN
import FoundationEssentials
#else
import Foundation
#endif
import Rules

// Do the pieces agree with today's code, and does a save in pieces ever lose anything?
struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
let rounds = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1])! : 2000
var wrong = 0, kinds: [String: Int] = [:]
@MainActor func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    if ok { return }
    let w = what(), kind = String(w.prefix { $0 != "," && $0 != ":" }.filter { !$0.isNumber })
    wrong += 1; kinds[kind, default: 0] += 1
    if kinds[kind]! < 4 { print("WRONG", w) }
}

let words = ["", "ok", "Ten \"out\" of\\ten/", "line\nbreak\ttab\r", "💩 porridge é", "\u{1}\u{8}\u{c}\u{1f}\u{7f}", "\u{2028}ZWJ 👩‍👩‍👧", String(repeating: "long ", count: 30)]
let ids = (0..<30).map { _ in UUID() }
/// Dates outside 1900 to 2199, or near 2001, are left to `JSONDecoder`.
func ordinary(_ t: Double) -> Bool { t >= -2_208_988_800 && t < 7_258_118_399 && abs(t - 978_307_200) > 33_600_000 }
func allOrdinary(_ l: GutLog) -> Bool {
    var all: [Date?] = [l.bowl?.at, l.forgot]
    for e in l.entries { all += [e.at, e.editedAt, e.shownAt] }
    for gone in (l.deleted ?? [:]).values { all.append(gone) }
    return all.allSatisfy { d in d == nil || ordinary(d!.timeIntervalSince1970) }
}
func when(_ d: inout Dice) -> Date {
    let near = Date(timeIntervalSince1970: 1.8e9 + Double(Int.random(in: 0..<40, using: &d)) * 0.001)
    let far = Date(timeIntervalSince1970: Double.random(in: -2.3e9...7.4e9, using: &d))
    return Int.random(in: 0..<4, using: &d) == 0 ? far : near
}
func some(_ from: [String], _ d: inout Dice) -> [String] { from.filter { _ in Bool.random(using: &d) } }
/// A log as JSON, so every field can hold anything the format allows.
func random(_ d: inout Dice, tidy: Bool = true) -> GutLog {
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
func run<P: InPieces>(_ p: P, _ n: Int) -> P { var p = p; while !p.step(n) {}; return p }
func slow(_ b: [UInt8]) -> GutLog? { try? JSONDecoder.poopalz.decode(GutLog.self, from: Data(b)) }

var odd = 0, unread = 0, handed = 0
for seed in 0..<rounds {
    var d = Dice(s: UInt64(seed)); let n = [1, 2, 7, 1000].randomElement(using: &d)!
    let a = random(&d, tidy: seed % 5 != 0), b = random(&d, tidy: seed % 7 != 0)
    let fast = run(LogWriter(a), n).bytes, plain = Array(try! JSONEncoder.poopalz.encode(a))
    #if canImport(Darwin)
    // Apple's own encoder may order ids in `deleted` another way. The meaning is what counts there.
    check(slow(fast) == slow(plain) && fast.count == plain.count, "writer, seed \(seed)")
    #else
    check(fast == plain, "writer, seed \(seed)\n\(String(decoding: fast, as: UTF8.self))\n\(String(decoding: plain, as: UTF8.self))")
    #endif
    let read = run(LogReader(plain), n)
    if read.fellBack { handed += 1 }
    check(!read.fellBack || !allOrdinary(a), "reader fell back, seed \(seed)")
    check((try? read.get()) == slow(plain), "reader, seed \(seed)")
    check(run(LogMerger(phone: a, server: b), n).log == GutLog.merging(phone: a, server: b), "merge, seed \(seed)")
    check(run(LogMerger(phone: a, server: a), n).log == GutLog.merging(phone: a, server: a), "merge with itself, seed \(seed)")
    // Damaged and unusual files: cut, changed, repeated, spaced out.
    for _ in 0..<12 {
        var c = plain
        for _ in 0..<Int.random(in: 1...2, using: &d) {
            let k = Int.random(in: 0..<c.count, using: &d)
            switch Int.random(in: 0..<6, using: &d) {
            case 0: c = Array(c[..<k])
            case 1: c[k] = UInt8.random(in: 0...255, using: &d)
            case 2: c[k] = Array("{}[],:\"\\0123456789.-eEnull \u{0}".utf8).randomElement(using: &d)!
            case 3: c.remove(at: k)
            case 4: c.insert(Array(" \n,\"0-.".utf8).randomElement(using: &d)!, at: k)
            default: let m = min(c.count, k + Int.random(in: 1...60, using: &d)); c.insert(contentsOf: c[k..<m], at: k)
            }
            if c.isEmpty { break }
        }
        let r = run(LogReader(c), n), want = slow(c), got = try? r.get()
        if r.fellBack { odd += 1 } else { check(got == want, "damaged file, seed \(seed): \(want == nil ? "JSONDecoder refuses it" : "another log")\n\(String(decoding: c, as: UTF8.self))") }
        if want == nil { unread += 1 }
    }
}
print("same as today's code: \(rounds) logs; of \(rounds * 12) damaged files \(unread) can't be read and \(odd) went to JSONDecoder; so did \(handed) logs with dates out of range")

// Dates, to the last bit.
var dd = Dice(s: 7)
for k in 0..<(rounds * 20) {
    let ms = Int64.random(in: -2_208_988_800_000..<7_258_118_400_000, using: &dd)
    let t = k % 2 == 0 ? Date(timeIntervalSince1970: Double(ms) / 1000) : Date(timeIntervalSince1970: Double.random(in: 1.6e9...2.0e9, using: &dd))
    let e = GutLogEntry(type: .goodOl, at: t), log = GutLog(entries: [e])
    let text = Array(try! JSONEncoder.poopalz.encode(log)), fast = run(LogWriter(log), 9).bytes
    check(text == fast, "date written \(ms)")
    let r = run(LogReader(text), 9)
    let x = try! r.get().entries[0].at.timeIntervalSinceReferenceDate, y = slow(text)!.entries[0].at.timeIntervalSinceReferenceDate
    check((!r.fellBack || !ordinary(e.at.timeIntervalSince1970)) && x.bitPattern == y.bitPattern, "date read \(ms): \(x) not \(y)")
}
print("dates: \(rounds * 20)")

// Saves in pieces, with drops logged between any two of them, the app closed at any moment, and files that fail.
var closed = 0, meanwhile = 0, aside = 0, refusals = 0
for seed in 0..<rounds {
    var d = Dice(s: UInt64(seed) &+ 99999)
    var disk: [UInt8]? = Array(try! JSONEncoder.poopalz.encode(random(&d))), promised: Set<UUID> = Set(slow(disk!)!.entries.map(\.id)), setAside: [[UInt8]] = []
    // The log couldn't be opened, so memory starts empty.
    var keeper = LogKeeper(GutLog(), piece: Int.random(in: 1...9, using: &d)), waiting: [(UUID, Int)] = []
    func log(_ d: inout Dice) { let e = GutLogEntry(type: .stanky, at: Date(timeIntervalSince1970: 1.8e9 + Double(Int.random(in: 0..<9999, using: &d)))); keeper.change { $0.add(e) }; waiting.append((e.id, keeper.changes)) }
    if Int.random(in: 0..<6, using: &d) == 0 { disk!.removeLast(3); promised = [] }
    for _ in 0..<3 {
        log(&d)
        var want = keeper.next(.go), got = LogKeeper.Got.go, steps = 0
        while want != .saved && want != .failed {
            if Int.random(in: 0..<25, using: &d) == 0, steps < 400 { log(&d); meanwhile += 1 }
            if Int.random(in: 0..<120, using: &d) == 0 {
                // Closed. What memory held is gone, and the next launch reads the file.
                closed += 1
                let whole = disk.flatMap(slow)
                check(whole != nil || promised.isEmpty, "file not whole, seed \(seed)")
                keeper = LogKeeper(whole ?? GutLog(), piece: 4); waiting = []; log(&d)
                want = keeper.next(.go); steps += 1; continue
            }
            switch want {
            case .read: if Int.random(in: 0..<20, using: &d) == 0 { got = .refused; refusals += 1 } else { got = .file(disk) }
            case .write(let b):
                if Int.random(in: 0..<20, using: &d) == 0 { got = .refused; refusals += 1 } else {
                    check(slow(b) != nil, "wrote something that isn't a log, seed \(seed)")
                    disk = b; got = .done
                }
            case .setAside: setAside.append(disk!); disk = nil; aside += 1; got = .done
            default: got = .go
            }
            want = keeper.next(got); steps += 1
            for (id, n) in waiting where n <= keeper.kept { promised.insert(id) }
            waiting.removeAll { $0.1 <= keeper.kept }
            if let disk, let now = slow(disk) { check(promised.isSubset(of: Set(now.entries.map(\.id))), "a saved drop went missing, seed \(seed)") } else { check(promised.isEmpty || disk == nil && !setAside.isEmpty, "no whole log, seed \(seed)") }
        }
        if want == .saved {
            check(waiting.isEmpty && keeper.kept == keeper.changes, "said saved too soon, seed \(seed)")
            check(slow(disk!)! == keeper.log, "memory and file differ, seed \(seed)")
        }
    }
}
print("saves: \(rounds * 3), with \(meanwhile) drops logged during one, closed \(closed) times, \(refusals) refused, \(aside) damaged files moved aside")
for (k, n) in kinds { print("  \(n) x \(k)") }
print(wrong == 0 ? "KEEP all right" : "KEEP \(wrong) wrong")
