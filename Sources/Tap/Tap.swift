#if LEAN
import FoundationEssentials
#else
import Foundation
#endif
import Rules
import TapJava

// A small Poopalz that OuroApp can run: 50 drops to react to, and a log it can save over and over, in pieces, to a real
// file. Each reaction also changes the log, as logging a drop does.

/// What this needs of a message from the host.
private struct Message: Decodable {
    struct Result: Decodable {
        var ok: Bool, value: String?, error: String?
        enum CodingKeys: CodingKey { case ok, value, error }
        init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            // The bytes themselves in base64, or their place beside the message.
            (ok, value, error) = (try c.decode(Bool.self, forKey: .ok), try? c.decode(String.self, forKey: .value), try c.decodeIfPresent(String.self, forKey: .error))
        }
    }
    var type: String, now: Double, id: String?, result: Result?
}

private struct Pal { var name: String, words: String?, mine = false }

public struct TapBrain {
    private var pals = (0..<50).map { i in Pal(name: "Pal \(i % 9)", words: i % 3 == 0 ? "Ten out of ten. I'd like to thank the porridge." : nil) }
    /// How many reactions there have been. The screen shows it, so a frame can say which tap it answers.
    private var taps = 0
    private var keeper: LogKeeper?, file = "", save: Int?, keepSaving = false, waiting = false
    /// Counts logs opened, so an answer about an earlier one is never taken for this one's.
    private var opened = 0, asked = 0
    public private(set) var saves = 0
    private var jobs: [String] = []
    private var drawn = false
    /// Whether bytes go beside the JSON, as the next host rule says, or in it as base64. A message or a reply here has one lot at most.
    private var beside = false, came: [UInt8]?
    public private(set) var sent: [UInt8]?

    public init() {}
    public var saving: Bool { save != nil }

    public mutating func reply(_ message: [UInt8], bytes: [UInt8]? = nil, beside: Bool = false) -> [UInt8] {
        (self.beside, came, sent) = (beside, bytes, nil)
        defer { came = nil }
        guard let m = try? JSONDecoder().decode(Message.self, from: Data(message)) else { fatalError("a message that can't be read") }
        jobs = []; drawn = false
        switch m.type {
        case "start": drawn = true
        case "event": pressed(m.id ?? "")
        case "answer": if let id = m.id, let r = m.result { answered(id, r) }
        case "wake": if waiting { waiting = false; go(.go) }
        default: break
        }
        if keepSaving, save == nil { start() }
        var out: [UInt8] = Array("{\"v\":\(beside ? 2 : 1)".utf8)
        if drawn { out += Array(",\"tree\":".utf8); tree(&out) }
        if !jobs.isEmpty { out += Array(",\"jobs\":[".utf8); for (i, j) in jobs.enumerated() { if i > 0 { out.append(44) }; out += Array(j.utf8) }; out.append(93) }
        // A pause between two pieces: the host takes anything the person did first.
        if waiting { out += Array(",\"wakeAt\":\(Int64(m.now))".utf8) }
        out.append(125)
        return out
    }

    private mutating func pressed(_ id: String) {
        switch id {
        case "rest": keepSaving = false
        case "save": open("log.json", full: false)
        case "save-full": open("full.json", full: true)
        default:
            guard id.hasPrefix("react-"), let i = Int(id.dropFirst(6)), pals.indices.contains(i) else { return }
            pals[i].mine.toggle(); taps += 1; drawn = true
            guard let one = keeper?.log.entries.first?.id else { return }
            let note = "Tap \(taps)", now = Date()
            keeper!.change { $0.edit(one, now: now) { $0.ateNote = note } }
        }
    }

    private mutating func open(_ name: String, full: Bool) {
        let newest = Date(timeIntervalSince1970: 1.8e9)
        var log = GutLog(entries: (0..<1500).map { i in
            var e = GutLogEntry(type: full ? .stanky : .goodOl, at: newest.addingTimeInterval(-Double(i) * 20000), bristol: full ? .init(rawValue: i % 7 + 1) : nil,
                                notices: full ? [.cramps, .strained, .bloating] : [], dropID: full ? "drop-\(i)-0123456789abcdef" : nil, ate: full ? [.coffee, .spicy, .veg] : [.coffee, .spicy])
            if full { e.ateNote = "Ten out of ten. I'd like to thank the porridge." }
            return e
        })
        if full { for e in log.entries { log.show(e.id, to: ["acct-0123456789", "acct-9876543210"], now: newest) } }
        (keeper, file, save, keepSaving, waiting) = (LogKeeper(log, piece: 50), name, nil, true, false)
        opened += 1; saves = 0
    }

    private mutating func start() { save = keeper?.save(); go(.go) }

    private mutating func go(_ got: LogKeeper.Got) {
        guard let number = save, let want = keeper!.next(got, of: number) else { return }
        switch want {
        case .pause: waiting = true
        case .read: ask("file-read", "")
        case .write(let bytes) where beside:
            sent = bytes
            ask("file-write", ",\"bytes\":0")
        case .write(let bytes): ask("file-write", ",\"bytes\":\"\(Data(bytes).base64EncodedString())\"")
        case .saved: save = nil; saves += 1
        case .failed, .setAside: fatalError("a save stopped")
        }
    }

    private mutating func ask(_ kind: String, _ more: String) {
        asked += 1
        jobs.append("{\"id\":\"\(opened)-\(kind)-\(asked)\",\"kind\":\"\(kind)\",\"input\":{\"path\":\"\(file)\"\(more)}}")
    }

    private mutating func answered(_ id: String, _ r: Message.Result) {
        guard id.hasPrefix("\(opened)-") else { return }
        if id.contains("file-write") { return go(r.ok ? .done : .refused) }
        if r.ok, let bytes = came { came = nil; return go(.file(bytes)) }
        if r.ok, let text = r.value, let bytes = Data(base64Encoded: text) { return go(.file(Array(bytes))) }
        go(r.error == "missing" ? .file(nil) : .refused)
    }

    // ---- The screen

    private func tree(_ out: inout [UInt8]) {
        node("page", "App.Page", [("taps", String(taps))], &out) { out in
            node("log", "Stack", [("direction", "horizontal"), ("gap", "small")], &out) { out in
                for (i, b) in [("rest", "Rest"), ("save", "Save"), ("save-full", "Save full")].enumerated() {
                    if i > 0 { out.append(44) }
                    node(b.0, "Screen.Button", [("label", b.1), ("variant", "outline"), ("size", "sm")], &out)
                }
            }
            for (i, p) in pals.enumerated() { out.append(44); row(i, p, &out) }
        }
    }
    private func row(_ i: Int, _ p: Pal, _ out: inout [UInt8]) {
        let id = "drop-\(i)"
        node(id, "App.Drop", [("face", "💩"), ("tint", String(i % 5))], &out) { out in
            node(id + "-name", "Heading", [("text", p.name)], &out); out.append(44)
            node(id + "-what", "Text", [("text", "Dropped a stanky one, \(i * 10 + 1) minutes ago")], &out); out.append(44)
            if let words = p.words { node(id + "-words", "Text", [("text", "\u{201C}\(words)\u{201D}"), ("tone", "muted")], &out); out.append(44) }
            node(id + "-tally", "Stack", [("direction", "horizontal"), ("gap", "small")], &out) { out in
                node(id + "-laugh", "Badge", [("text", "😂 2")], &out); out.append(44)
                node(id + "-hands", "Badge", [("text", "🙌 1")], &out); out.append(44)
                node(id + "-fire", "Badge", [("text", p.mine ? "🔥 2" : "🔥 1")], &out)
            }
            out.append(44)
            node(id + "-buttons", "Stack", [("direction", "horizontal"), ("gap", "small")], &out) { out in
                node("too-\(i)", "Screen.Button", [("label", "Me too!"), ("variant", "soft"), ("size", "sm")], &out); out.append(44)
                node("react-\(i)", "Screen.Button", [("label", "React"), ("variant", "soft"), ("size", "sm")], &out)
            }
        }
    }
    private func node(_ id: String, _ component: String, _ props: [(String, String)], _ out: inout [UInt8], _ children: (inout [UInt8]) -> Void = { _ in }) {
        out += Array("{\"id\":".utf8); quote(id, &out)
        out += Array(",\"component\":".utf8); quote(component, &out)
        out += Array(",\"props\":{".utf8)
        for (i, p) in props.enumerated() { if i > 0 { out.append(44) }; quote(p.0, &out); out.append(58); quote(p.1, &out) }
        out += Array("},\"children\":[".utf8)
        children(&out)
        out += [93, 125]
    }
    private func quote(_ s: String, _ out: inout [UInt8]) {
        out.append(34)
        for b in s.utf8 {
            if b == 34 || b == 92 { out.append(92) }
            out.append(b)
        }
        out.append(34)
    }
}

// The host asks one thing at a time, always on the same thread.
nonisolated(unsafe) private var brain = TapBrain()
nonisolated(unsafe) private var more: UnsafeMutableBufferPointer<UInt8>?
nonisolated(unsafe) private var answer: UnsafeMutableBufferPointer<UInt8> = .allocate(capacity: 1)
@_cdecl("tap_on") public func tapOn(_ message: UnsafePointer<UInt8>, _ count: Int32, _ file: UnsafePointer<UInt8>?, _ fileCount: Int32, _ beside: Int32) -> Int32 {
    let bytes = brain.reply(Array(UnsafeBufferPointer(start: message, count: Int(count))), bytes: file.map { Array(UnsafeBufferPointer(start: $0, count: Int(fileCount))) }, beside: beside != 0)
    more?.deallocate(); more = brain.sent.map { let to = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: $0.count); _ = to.initialize(from: $0); return to }
    answer.deallocate(); answer = .allocate(capacity: bytes.count); _ = answer.initialize(from: bytes)
    return Int32(bytes.count)
}
@_cdecl("tap_reply") public func tapReply() -> UnsafePointer<UInt8> { UnsafePointer(answer.baseAddress!) }
@_cdecl("tap_beside") public func tapBeside() -> UnsafePointer<UInt8>? { more.flatMap { UnsafePointer($0.baseAddress) } }
@_cdecl("tap_beside_count") public func tapBesideCount() -> Int32 { more.map { Int32($0.count) } ?? -1 }
@_cdecl("tap_saving") public func tapSaving() -> Int32 { brain.saving ? 1 : 0 }
@_cdecl("tap_saves") public func tapSaves() -> Int32 { Int32(brain.saves) }
