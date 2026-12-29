#if LEAN
import FoundationEssentials
#else
import Foundation
#endif
import Rules

// The same work as brain-speed.js, in Swift, with today's own log and loo rules.
enum Value { case text(String), number(Double), flag(Bool), list([String]) }
struct Node { var id: String; var component: String; var props: [(String, Value)]; var children: [Node] = [] }
struct Reaction { var emoji: String; var names: [String] }
struct Drop { var id: String; var name: String; var kind: String; var at: Double; var words: String?; var reactions: [Reaction]; var mine: String? }

func quote(_ s: String, _ out: inout [UInt8]) {
    out.append(34)
    for b in s.utf8 {
        switch b {
        case 34: out += [92, 34]
        case 92: out += [92, 92]
        case 0..<32: out += Array("\\u00".utf8) + [b < 16 ? 48 : 49, Array("0123456789abcdef".utf8)[Int(b & 15)]]
        default: out.append(b)
        }
    }
    out.append(34)
}
func write(_ n: Node, _ out: inout [UInt8]) {
    out += Array("{\"id\":".utf8); quote(n.id, &out)
    out += Array(",\"component\":".utf8); quote(n.component, &out)
    out += Array(",\"props\":{".utf8)
    for (i, p) in n.props.enumerated() {
        if i > 0 { out.append(44) }
        quote(p.0, &out); out.append(58)
        switch p.1 {
        case .text(let s): quote(s, &out)
        case .number(let d): out += Array(String(Int64(d)).utf8)
        case .flag(let f): out += Array((f ? "true" : "false").utf8)
        case .list(let l): out.append(91); for (k, s) in l.enumerated() { if k > 0 { out.append(44) }; quote(s, &out) }; out.append(93)
        }
    }
    out += Array("},\"children\":[".utf8)
    for (i, c) in n.children.enumerated() { if i > 0 { out.append(44) }; write(c, &out) }
    out += [93, 125]
}
func row(_ d: Drop, _ i: Int) -> Node {
    let id = d.id
    var body = [Node(id: id + "/name", component: "Text", props: [("text", .text(d.name.uppercased())), ("style", .text("title")), ("tone", .text("onTint"))]),
                Node(id: id + "/what", component: "Text", props: [("text", .text("dropped a " + d.kind + " one")), ("since", .number(d.at)), ("tone", .text("onTint"))])]
    if let words = d.words { body.append(Node(id: id + "/words", component: "Text", props: [("text", .text("\u{201C}" + words + "\u{201D}")), ("style", .text("quote"))])) }
    body.append(Node(id: id + "/buttons", component: "Stack", props: [("direction", .text("row")), ("gap", .text("sm")), ("wrap", .flag(true))], children: [
        Node(id: id + "/too", component: "Button", props: [("label", .text("Me too!")), ("event", .text("meToo")), ("with", .text(id))]),
        Node(id: id + "/in", component: "Button", props: [("label", .text("Barge in")), ("event", .text("visit")), ("with", .text(id))])]))
    body.append(Node(id: id + "/tally", component: "Stack", props: [("direction", .text("row")), ("gap", .text("xs")), ("wrap", .flag(true))], children: d.reactions.enumerated().map { k, r in
        Node(id: id + "/r" + String(k), component: "Badge", props: [("text", .text(r.emoji + " " + String(r.names.count))), ("label", .text(r.names.joined(separator: ", ") + " reacted"))]) }))
    return Node(id: id, component: "Row", props: [("tint", .text("row" + String(i % 5))), ("events", .list(["menu"]))], children: [
        Node(id: id + "/face", component: "Emoji", props: [("emoji", .text("💩")), ("label", .text(d.kind)), ("side", .number(52))]),
        Node(id: id + "/body", component: "Stack", props: [("direction", .text("column")), ("gap", .text("xs")), ("grow", .flag(true))], children: body),
        Node(id: id + "/react", component: "ReactionRing", props: [("label", .text("React to " + d.name)), ("event", .text("react")), ("with", .text(id))])])
}
func draw(_ drops: [Drop]) -> Node {
    Node(id: "app", component: "AppShell", props: [("tab", .text("feed"))], children: [Node(id: "feed", component: "Rows", props: [("refresh", .text("refresh")), ("more", .text("older"))], children: drops.enumerated().map { row($1, $0) })])
}
let clock = ContinuousClock()
func inMs(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
func time(_ name: String, _ times: Int, _ work: (Int) -> Void) { say(name, (0..<times).map { i in inMs(clock.measure { work(i) }) }) }
func say(_ name: String, _ all: [Double]) {
    let took = all.sorted(), times = took.count
    func ms(_ d: Double) -> String { String((d * 100).rounded() / 100) }
    // The slowest 1 in 20 is the 95th in 100: 1 in 20 took that long or longer.
    print("\(name): \(times) times, median \(ms(took[times / 2])) ms, slowest 1 in 20 \(ms(took[(times * 19 + 19) / 20 - 1])) ms, worst \(ms(took[times - 1])) ms")
    #if !LEAN
    fflush(nil)
    #endif
}
let kinds = ["stanky", "coffee", "perfect", "gassy", "brick"]
for n in [50, 200] {
    var drops = (0..<n).map { i in Drop(id: "drop-\(i)", name: "Pal \(i % 9)", kind: kinds[i % 5], at: 1.8e12 - Double(i) * 6e5, words: i % 3 != 0 ? nil : "Ten out of ten. I'd like to thank the porridge.", reactions: [Reaction(emoji: "😂", names: ["Riley", "Maya"]), Reaction(emoji: "🙌", names: ["Jordan"])], mine: nil) }
    var size = 0
    time("  \(n) drops, one tap: change, draw, hand over as text", 200) { i in
        if i >= n { drops[i % n].reactions.removeLast() }
        drops[i % n].reactions.append(Reaction(emoji: "🔥", names: ["You"]))
        var out: [UInt8] = []; write(draw(drops), &out); size = out.count
    }
    print("  \(n) drops, \(size / 1024) KB")
}
// Today's real log: read, merge, write.
let start = Date(timeIntervalSince1970: 1.8e9)
var log = GutLog(entries: (0..<1500).map { GutLogEntry(type: .goodOl, at: start.addingTimeInterval(-Double($0) * 20000), bristol: nil, notices: [], ate: [.coffee, .spicy]) })
let saved = try JSONEncoder.poopalz.encode(log)
print("a log of 1500, \(saved.count / 1024) KB")
time("  read twice, merge, write, with today's code", 100) { _ in
    let a = try! JSONDecoder.poopalz.decode(GutLog.self, from: saved), b = try! JSONDecoder.poopalz.decode(GutLog.self, from: saved)
    _ = try! JSONEncoder.poopalz.encode(GutLog.merging(phone: a, server: b))
}
// A tap that comes just as a save starts, and has to wait for all of it.
var feed = (0..<50).map { i in Drop(id: "drop-\(i)", name: "Pal \(i % 9)", kind: kinds[i % 5], at: 1.8e12 - Double(i) * 6e5, words: i % 3 != 0 ? nil : "Ten out of ten.", reactions: [Reaction(emoji: "😂", names: ["Pal 1"])], mine: nil) }
time("  that save, then one tap with 50 drops", 60) { i in
    let a = try! JSONDecoder.poopalz.decode(GutLog.self, from: saved), b = try! JSONDecoder.poopalz.decode(GutLog.self, from: saved)
    _ = try! JSONEncoder.poopalz.encode(GutLog.merging(phone: a, server: b))
    feed[i % 50].mine = "🔥"
    var out: [UInt8] = []; write(draw(feed), &out)
}
// The same save in pieces, on that log and on one with everything filled in, as today's code and by the new way.
var full = GutLog(entries: (0..<1500).map { i in GutLogEntry(type: .stanky, at: start.addingTimeInterval(-Double(i) * 20000), bristol: .init(rawValue: i % 7 + 1), notices: [.cramps, .strained, .bloating], dropID: "drop-\(i)-0123456789abcdef", ate: [.coffee, .spicy, .veg]) })
full.setBowl(["acct-0123456789", "acct-9876543210"], now: start)
for e in full.entries { full.edit(e.id, now: start) { $0.ateNote = "Ten out of ten. I'd like to thank the porridge." }; full.show(e.id, to: ["acct-0123456789", "acct-9876543210"], now: start) }
let piece = 50
func whole<P: InPieces>(_ p: P) -> P { var p = p; while !p.step(100_000) {}; return p }
for (name, one) in [("that log", log), ("a full log", full)] {
    let bytes = Array(try JSONEncoder.poopalz.encode(one)), reader = whole(LogReader(bytes)), read = try reader.get()
    guard !reader.fellBack, read == one, whole(LogWriter(read)).bytes.count == bytes.count else { fatalError("the new way is wrong") }
    print("\(name), \(bytes.count / 1024) KB")
    time("  \(name): today's read once", 20) { _ in _ = try! JSONDecoder.poopalz.decode(GutLog.self, from: Data(bytes)) }
    time("  \(name): today's merge", 20) { _ in _ = GutLog.merging(phone: one, server: read) }
    time("  \(name): today's write", 20) { _ in _ = try! JSONEncoder.poopalz.encode(one) }
    time("  \(name): new read", 60) { _ in _ = whole(LogReader(bytes)) }
    time("  \(name): new merge", 60) { _ in _ = whole(LogMerger(phone: one, server: read)) }
    time("  \(name): new write", 60) { _ in _ = whole(LogWriter(one)) }
    // Whole saves by the keeper, one drop added each time. A tap lands at a random moment of each, and waits for the piece under way.
    var keeper = LogKeeper(one, piece: piece), file = bytes, all: [Double] = [], longest: [Double] = [], waits: [Double] = [], dice = SystemRandomNumberGenerator()
    for i in 0..<60 {
        let new = GutLogEntry(type: .goodOl, at: start.addingTimeInterval(Double(i)))
        keeper.change { $0.add(new) }
        let save = keeper.save()!
        var got = LogKeeper.Got.go, took: [Double] = [], pick = all.last.map { Double.random(in: 0..<$0, using: &dice) } ?? 0, tapped = false
        while true {
            var want = LogKeeper.Want.pause
            let d = inMs(clock.measure { want = keeper.next(got, of: save)! })
            took.append(d)
            if !tapped, pick < d {
                tapped = true
                waits.append(d - pick + inMs(clock.measure { feed[i % 50].mine = "🔥"; var out: [UInt8] = []; write(draw(feed), &out) }))
            } else { pick -= d }
            if want == .saved { break }
            switch want {
            case .read: got = .file(file)
            case .write(let b): file = b; got = .done
            case .pause: got = .go
            default: fatalError("the save stopped")
            }
        }
        all.append(took.reduce(0, +)); longest.append(took.max()!)
        if i == 0 { print("  \(name): \(took.count) pieces, up to \(piece) entries each") }
    }
    time("  \(name): adding one drop to it mid-save", 20) { i in let other = keeper.log; let new = GutLogEntry(type: .goodOl, at: start.addingTimeInterval(99999 + Double(i))); keeper.change { $0.add(new) }; if other.entries.isEmpty { fatalError() } }
    say("  \(name): new save, all its pieces", all)
    say("  \(name): new save, its longest piece", longest)
    say("  \(name): a tap that lands mid-save, waits, then is done", waits)
}
// Clearing that log. What's deleted is read, merged and written in one piece.
time("  clearing a log of 1500", 20) { _ in var l = log; l.removeAll(now: start) }
var cleared = log; cleared.removeAll(now: start)
var clearedFile = Array(try JSONEncoder.poopalz.encode(cleared)), clearedPieces: [Double] = []
var clearing = LogKeeper(cleared, piece: piece)
for i in 0..<20 {
    let new = GutLogEntry(type: .goodOl, at: start.addingTimeInterval(Double(i)))
    clearing.change { $0.add(new) }
    let save = clearing.save()!
    var got = LogKeeper.Got.go, longest = 0.0
    loop: while true {
        var want = LogKeeper.Want.pause
        longest = max(longest, inMs(clock.measure { want = clearing.next(got, of: save)! }))
        switch want {
        case .read: got = .file(clearedFile)
        case .write(let b): clearedFile = b; got = .done
        case .pause: got = .go
        case .saved: break loop
        default: fatalError("the save stopped")
        }
    }
    clearedPieces.append(longest)
}
say("  1500 deleted: a save's longest piece", clearedPieces)

// Joining a full loo: 120 things, each thrown up to 12 seconds ago.
let things = (0..<120).map { i in PlayThing(id: "thing\(i)", kind: .goodOl, x: 0.1 + Double(i % 8) * 0.1, y: 0.2, vx: Double(i % 5) - 2, vy: -2, age: Double(i % 12)) }
time("  a loo of 120 thrown up to 12 s ago", 20) { _ in
    var field = PlayField(); field.advance(to: 100); for t in things { field.put(t) }; field.advance(to: 100.02)
}
print("streak \(log.streak(asOf: start))")
