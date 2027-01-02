#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

// The log read, merged and written a few entries at a time, so a tap can be answered in between. What was deleted, and
// a log too unusual to read here, go in one piece.
// Each does the ordinary case by hand. Anything it doesn't expect goes to `JSONDecoder` or `GutLog.merging`,
// so those stay the rules, and these only have to agree with them.

/// Work done a piece at a time.
public protocol InPieces {
    /// Does up to `count` entries more. True once there's nothing left.
    mutating func step(_ count: Int) -> Bool
}

extension UUID {
    package func comesBefore(_ other: UUID) -> Bool {
        withUnsafeBytes(of: uuid) { a in withUnsafeBytes(of: other.uuid) { b in
            for i in 0..<16 where a[i] != b[i] { return a[i] < b[i] }
            return false
        } }
    }
}

/// Dates as the log writes them: UTC, with three decimals.
package enum QuickDate {
    package static func days(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y - 1 : y, era = y / 400, yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
    package static func date(seconds: Int64, ms: Int) -> Date {
        // The same two steps as Foundation's own parser, so both give exactly the same Date.
        Date(timeIntervalSinceReferenceDate: Double(seconds - 978_307_200) + Double(ms) / 1000)
    }
    /// 1900 to 2199. Nil for the rest.
    package static func parts(_ date: Date) -> (y: Int, m: Int, d: Int, s: Int, ms: Int)? {
        let t = date.timeIntervalSinceReferenceDate + 0.000_01 + 978_307_200
        guard t > -2_208_988_800, t < 7_258_118_400 else { return nil }
        let whole = t.rounded(.down), ms = Int(((t - whole) * 1000).rounded(.down))
        let seconds = Int64(whole), day = Int((Double(seconds) / 86400).rounded(.down)), s = Int(seconds - Int64(day) * 86400)
        let z = day + 719_468, era = z / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153, m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1, s, ms)
    }
}

// MARK: Reading

public struct LogReader: InPieces {
    private struct Odd: Error {}
    private enum Place { case top, entries, end }
    private let bytes: [UInt8]
    private var i = 0, place = Place.top, first = true, seen: Set<String> = []
    private var log = GutLog()
    private var result: Result<GutLog, any Error>?
    /// It met something unusual, so `JSONDecoder` read this one.
    public private(set) var fellBack = false

    public init(_ bytes: [UInt8]) { self.bytes = bytes }

    /// The log, once `step` has said it's done. Throws just when `JSONDecoder` does.
    public func get() throws -> GutLog { try result!.get() }

    public mutating func step(_ count: Int) -> Bool {
        if result != nil { return true }
        do {
            var left = count
            if place == .top, first { try open(123) }
            while place != .end {
                if place == .entries {
                    while left > 0 {
                        guard try !closes(93) else { place = .top; first = false; break }
                        log.entries.append(try entry()); left -= 1
                    }
                    if place == .entries { return false }
                } else { try member() }
            }
            blanks()
            guard i == bytes.count, seen.contains("entries") else { throw Odd() }
            result = .success(log)
        } catch {
            fellBack = true
            result = Result { try JSONDecoder.poopalz.decode(GutLog.self, from: Data(bytes)) }
        }
        return true
    }

    private mutating func member() throws {
        if try closes(125) { place = .end; return }
        let name = try key()
        guard seen.insert(name).inserted else { throw Odd() }
        switch name {
        case "entries": try open(91); place = .entries; first = true; log.entries.reserveCapacity(bytes.count / 128)
        case "deleted": log.deleted = try table { try $0.date() }
        case "deletedDrops": log.deletedDrops = try table { try $0.strings() }
        case "forgot": log.forgot = try date()
        case "bowl":
            var at: Date?, pals: Set<String>?
            try fields { r, k in
                switch k {
                case "at" where at == nil: at = try r.date()
                case "pals" where pals == nil: pals = try r.strings()
                default: throw Odd()
                }
            }
            guard let at, let pals else { throw Odd() }
            log.bowl = GutLog.Bowl(pals: pals, at: at)
        default: throw Odd()
        }
    }

    private mutating func entry() throws -> GutLogEntry {
        var id: UUID?, kind: String?, at: Date?, plain: Set<GutNotice>?, e = GutLogEntry.blank, had: UInt32 = 0
        func once(_ bit: UInt32) throws { guard had & (1 << bit) == 0 else { throw Odd() }; had |= 1 << bit }
        try fields { r, k in
            switch k {
            case "id": try once(0); id = try r.uuid()
            case "type": try once(1); kind = try r.string()
            case "at": try once(2); at = try r.date()
            case "bristol":
                try once(3); r.blanks()
                guard r.i + 1 < r.bytes.count, r.bytes[r.i] >= 48, r.bytes[r.i] <= 57, [44, 125].contains(r.bytes[r.i + 1]), let b = BristolType(rawValue: Int(r.bytes[r.i]) - 48) else { throw Odd() }
                e.bristol = b; r.i += 1
            case "notices":
                try once(4)
                plain = try r.set { guard let n = GutNotice(rawValue: try $0.string()) else { throw Odd() }; return n }
            case "noticed": try once(5); e.noticed = try r.strings()
            case "dropID": try once(6); e.dropID = try r.string()
            case "earlierDrops": try once(7); e.earlierDrops = try r.strings()
            case "editedAt": try once(8); e.editedAt = try r.date()
            case "badges": try once(9); e.badges = try r.strings()
            case "ate": try once(10); e.ate = try r.strings()
            case "ateNote": try once(11); e.ateNote = try r.string()
            case "spot": try once(12); e.spot = try r.numbers()
            case "shown": try once(13); e.shown = try r.strings()
            case "shownAt": try once(14); e.shownAt = try r.date()
            case "movedAt": try once(15); e.movedAt = try r.date()
            default: throw Odd()
            }
        }
        guard let id, let kind, let at, let plain else { throw Odd() }
        (e.id, e.kind, e.at, e.plainNotices) = (id, kind, at, plain)
        return e
    }

    private mutating func blanks() { while i < bytes.count, bytes[i] == 32 || bytes[i] == 10 || bytes[i] == 13 || bytes[i] == 9 { i += 1 } }
    private mutating func open(_ b: UInt8) throws { blanks(); guard i < bytes.count, bytes[i] == b else { throw Odd() }; i += 1; first = true }
    /// True if the list or object ends here. Otherwise it has moved past the comma to the next thing.
    private mutating func closes(_ b: UInt8) throws -> Bool {
        blanks()
        guard i < bytes.count else { throw Odd() }
        if bytes[i] == b { i += 1; return true }
        if first { first = false } else { guard bytes[i] == 44 else { throw Odd() }; i += 1 }
        return false
    }
    private mutating func key() throws -> String {
        let k = try string(); blanks()
        guard i < bytes.count, bytes[i] == 58 else { throw Odd() }
        i += 1; return k
    }
    private mutating func fields(_ each: (inout LogReader, String) throws -> Void) throws {
        try open(123)
        while try !closes(125) { let k = try key(); try each(&self, k); first = false }
        first = false
    }
    private mutating func table<T>(_ value: (inout LogReader) throws -> T) throws -> [String: T] {
        var all: [String: T] = [:]
        try fields { r, k in guard all.updateValue(try value(&r), forKey: k) == nil else { throw Odd() } }
        return all
    }
    private mutating func set<T: Hashable>(_ value: (inout LogReader) throws -> T) throws -> Set<T> {
        var all: Set<T> = []
        try open(91)
        while try !closes(93) { all.insert(try value(&self)) }
        first = false
        return all
    }
    private mutating func strings() throws -> Set<String> { try set { try $0.string() } }
    private mutating func numbers() throws -> [Double] {
        var all: [Double] = []
        try open(91)
        while try !closes(93) {
            blanks()
            let start = i
            while i < bytes.count, bytes[i] == 45 || bytes[i] == 46 || (bytes[i] >= 48 && bytes[i] <= 57) { i += 1 }
            let digits = bytes[start..<i].drop { $0 == 45 }
            // Only plain numbers such as -0.13. JSON has no 01, .5 or 5., and a very long one can be too big or small for a Double.
            guard digits.count <= 32, let f = digits.first, let l = digits.last, f != 46, l != 46, f != 48 || digits.count == 1 || digits.dropFirst().first == 46,
                  let d = Double(String(decoding: bytes[start..<i], as: UTF8.self)) else { throw Odd() }
            all.append(d)
        }
        first = false
        return all
    }
    private mutating func string() throws -> String {
        blanks()
        guard i < bytes.count, bytes[i] == 34 else { throw Odd() }
        i += 1
        let start = i
        while i < bytes.count, bytes[i] != 34, bytes[i] != 92, bytes[i] >= 32 { i += 1 }
        guard i < bytes.count, bytes[i] >= 32 else { throw Odd() }
        if bytes[i] == 34 {
            guard let s = String(validating: bytes[start..<i], as: UTF8.self) else { throw Odd() }
            i += 1; return s
        }
        var plain = Array(bytes[start..<i])
        while true {
            guard i < bytes.count, bytes[i] >= 32 else { throw Odd() }
            let b = bytes[i]; i += 1
            if b == 34 { break }
            guard b == 92 else { plain.append(b); continue }
            guard i < bytes.count else { throw Odd() }
            let e = bytes[i]; i += 1
            switch e {
            case 34, 92, 47: plain.append(e)
            case 98: plain.append(8)
            case 102: plain.append(12)
            case 110: plain.append(10)
            case 114: plain.append(13)
            case 116: plain.append(9)
            case 117:
                var code = try hex4()
                if code >= 0xD800, code < 0xDC00 {
                    guard i + 1 < bytes.count, bytes[i] == 92, bytes[i + 1] == 117 else { throw Odd() }
                    i += 2
                    let low = try hex4()
                    guard low >= 0xDC00, low < 0xE000 else { throw Odd() }
                    code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
                }
                guard let u = Unicode.Scalar(code) else { throw Odd() }
                plain += Array(String(Character(u)).utf8)
            default: throw Odd()
            }
        }
        guard let s = String(validating: plain, as: UTF8.self) else { throw Odd() }
        return s
    }
    private static func hex(_ b: UInt8) -> UInt8? {
        switch b {
        case 48...57: b - 48
        case 65...70: b - 55
        case 97...102: b - 87
        default: nil
        }
    }
    private mutating func hex4() throws -> UInt32 {
        guard i + 4 <= bytes.count else { throw Odd() }
        var n: UInt32 = 0
        for _ in 0..<4 { guard let h = Self.hex(bytes[i]) else { throw Odd() }; n = n << 4 | UInt32(h); i += 1 }
        return n
    }
    private mutating func uuid() throws -> UUID {
        blanks()
        guard i + 38 <= bytes.count, bytes[i] == 34, bytes[i + 37] == 34 else { throw Odd() }
        var u: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0), at = i + 1
        try withUnsafeMutableBytes(of: &u) { out in
            for k in 0..<16 {
                if k == 4 || k == 6 || k == 8 || k == 10 { guard bytes[at] == 45 else { throw Odd() }; at += 1 }
                guard let h = Self.hex(bytes[at]), let l = Self.hex(bytes[at + 1]) else { throw Odd() }
                out[k] = h << 4 | l; at += 2
            }
        }
        i += 38
        return UUID(uuid: u)
    }
    private mutating func date() throws -> Date {
        blanks()
        // "2026-12-22T14:05:09.120Z"
        guard i + 26 <= bytes.count, bytes[i] == 34, bytes[i + 25] == 34, bytes[i + 5] == 45, bytes[i + 8] == 45, bytes[i + 11] == 84,
              bytes[i + 14] == 58, bytes[i + 17] == 58, bytes[i + 20] == 46, bytes[i + 24] == 90 else { throw Odd() }
        func n(_ from: Int, _ count: Int) throws -> Int {
            var v = 0
            for k in (i + from)..<(i + from + count) { guard bytes[k] >= 48, bytes[k] <= 57 else { throw Odd() }; v = v * 10 + Int(bytes[k] - 48) }
            return v
        }
        let (y, m, d) = (try n(1, 4), try n(6, 2), try n(9, 2)), (h, min, s) = (try n(12, 2), try n(15, 2), try n(18, 2)), ms = try n(21, 3)
        guard y >= 1900, y < 2200, m >= 1, m <= 12, d >= 1, d <= 28 || QuickDate.days(y, m, d) < (m == 12 ? QuickDate.days(y + 1, 1, 1) : QuickDate.days(y, m + 1, 1)), h < 24, min < 60, s < 60 else { throw Odd() }
        let seconds = Int64(QuickDate.days(y, m, d)) * 86400 + Int64(h * 3600 + min * 60 + s)
        // Within a year or so of 2001, where a Date counts from, the last bit can differ from Foundation's.
        guard abs(seconds - 978_307_200) > 1 << 25 else { throw Odd() }
        i += 26
        return QuickDate.date(seconds: seconds, ms: ms)
    }
}

// MARK: Merging

/// The same as ``GutLog/merging(phone:server:)``. Both copies are nearly always in order already, so this walks them side by side.
public struct LogMerger: InPieces {
    private enum Place { case index, phone, order, done }
    private let phone: GutLog, server: GutLog
    private var place = Place.index, i = 0, j = 0
    private var at: [UUID: Int] = [:], merged: [GutLogEntry], extra: [GutLogEntry] = [], met: Set<UUID> = []
    private var out: [GutLogEntry] = [], inOrder = true
    private var deleted: [String: Date], drops: [String: Set<String>], forgot: Date?
    public private(set) var log = GutLog()
    /// An id was in one copy twice, so `GutLog.merging` did this one.
    public private(set) var fellBack = false

    public init(phone: GutLog, server: GutLog) {
        (self.phone, self.server, merged) = (phone, server, server.entries)
        deleted = (phone.deleted ?? [:]).merging(server.deleted ?? [:], uniquingKeysWith: max)
        drops = (phone.deletedDrops ?? [:]).merging(server.deletedDrops ?? [:]) { $0.union($1) }
        forgot = [server.forgot, phone.forgot].compactMap(\.self).max()
        at.reserveCapacity(server.entries.count); met.reserveCapacity(phone.entries.count)
        out.reserveCapacity(max(phone.entries.count, server.entries.count) + 1)
    }

    /// An id twice in one copy should never happen. The plain rules decide.
    private mutating func giveUp() -> Bool { fellBack = true; log = GutLog.merging(phone: phone, server: server); place = .done; return true }

    public mutating func step(_ count: Int) -> Bool {
        var left = count
        while left > 0 {
            switch place {
            case .done: return true
            case .index:
                guard i < server.entries.count else { place = .phone; i = 0; continue }
                guard at.updateValue(i, forKey: server.entries[i].id) == nil else { return giveUp() }
                i += 1
            case .phone:
                guard i < phone.entries.count else { place = .order; i = 0; continue }
                let mine = phone.entries[i]
                guard met.insert(mine.id).inserted else { return giveUp() }
                if let k = at[mine.id] { if mine != merged[k] || mine.earlierDrops != nil { merged[k] = GutLog.oneOf(mine: mine, theirs: merged[k]) } } else { extra.append(mine) }
                i += 1
            case .order:
                guard i < merged.count || j < extra.count else { finish(); return true }
                let mine = i == merged.count || (j < extra.count && GutLog.inOrder(extra[j], merged[i]))
                var entry = mine ? extra[j] : merged[i]
                if mine { j += 1 } else { i += 1 }
                if !deleted.isEmpty, let gone = deleted[entry.id.uuidString], (entry.editedAt ?? .distantPast) <= gone {
                    drops[entry.id.uuidString]?.formUnion(entry.drops)
                } else {
                    if let forgot, entry.at <= forgot { entry.spot = nil }
                    if let last = out.last, !GutLog.inOrder(last, entry) { inOrder = false }
                    out.append(entry)
                }
            }
            left -= 1
        }
        return place == .done
    }

    private mutating func finish() {
        if !inOrder { out.sort(by: GutLog.inOrder) }
        log.entries = out
        log.deleted = deleted.isEmpty ? nil : deleted
        log.deletedDrops = drops.isEmpty ? nil : drops
        log.bowl = [server.bowl, phone.bowl].compactMap(\.self).max { $0.at < $1.at }
        log.forgot = forgot
        place = .done
    }
}

// MARK: Writing

/// Writes just what `JSONEncoder.poopalz` does. Where that throws, this has ``failed``.
public struct LogWriter: InPieces {
    private let log: GutLog
    private var i = -1
    public private(set) var bytes: [UInt8] = []
    /// A spot that isn't a number, which JSON can't hold. Never save these bytes.
    public private(set) var failed = false

    public init(_ log: GutLog) { self.log = log; bytes.reserveCapacity(log.entries.count * 180 + 256) }

    public mutating func step(_ count: Int) -> Bool {
        if i < 0 {
            put("{")
            if let bowl = log.bowl { put("\"bowl\":{\"at\":"); date(bowl.at); put(",\"pals\":"); strings(bowl.pals); put("},") }
            if let gone = log.deleted { put("\"deleted\":"); table(gone) { $0.date($1) }; put(",") }
            if let drops = log.deletedDrops { put("\"deletedDrops\":"); table(drops) { $0.strings($1) }; put(",") }
            put("\"entries\":["); i = 0
        }
        guard i <= log.entries.count else { return true }
        for _ in 0..<min(count, log.entries.count - i) { if i > 0 { put(",") }; entry(log.entries[i]); i += 1 }
        guard i == log.entries.count else { return false }
        put("]")
        if let forgot = log.forgot { put(",\"forgot\":"); date(forgot) }
        put("}"); i += 1
        return true
    }

    private mutating func entry(_ e: GutLogEntry) {
        put("{\"at\":"); date(e.at)
        if let v = e.ate { put(",\"ate\":"); strings(v) }
        if let v = e.ateNote { put(",\"ateNote\":"); string(v) }
        if let v = e.badges { put(",\"badges\":"); strings(v) }
        if let v = e.bristol { put(",\"bristol\":"); bytes.append(UInt8(48 + v.rawValue)) }
        if let v = e.dropID { put(",\"dropID\":"); string(v) }
        if let v = e.earlierDrops { put(",\"earlierDrops\":"); strings(v) }
        if let v = e.editedAt { put(",\"editedAt\":"); date(v) }
        put(",\"id\":\""); uuid(e.id); put("\"")
        if let v = e.movedAt { put(",\"movedAt\":"); date(v) }
        if let v = e.noticed { put(",\"noticed\":"); strings(v) }
        put(",\"notices\":["); for (k, n) in e.plainNotices.enumerated() { if k > 0 { put(",") }; string(n.rawValue) }; put("]")
        if let v = e.shown { put(",\"shown\":"); strings(v) }
        if let v = e.shownAt { put(",\"shownAt\":"); date(v) }
        if let v = e.spot {
            put(",\"spot\":[")
            for (k, d) in v.enumerated() {
                if k > 0 { put(",") }
                if !d.isFinite { failed = true }
                let s = d.description
                bytes.append(contentsOf: (s.hasSuffix(".0") ? String(s.dropLast(2)) : s).utf8)
            }
            put("]")
        }
        put(",\"type\":"); string(e.kind); put("}")
    }

    private mutating func put(_ s: StaticString) { s.withUTF8Buffer { bytes.append(contentsOf: $0) } }
    private mutating func table<T>(_ all: [String: T], _ value: (inout LogWriter, T) -> Void) {
        put("{")
        for (k, one) in all.sorted(by: { $0.key < $1.key }).enumerated() { if k > 0 { put(",") }; string(one.key); put(":"); value(&self, one.value) }
        put("}")
    }
    private mutating func strings(_ all: Set<String>) { put("["); for (k, s) in all.enumerated() { if k > 0 { put(",") }; string(s) }; put("]") }
    private static let hex = Array("0123456789ABCDEF".utf8), low = Array("0123456789abcdef".utf8)
    private mutating func string(_ s: String) {
        bytes.append(34)
        for b in s.utf8 {
            switch b {
            case 34, 92, 47: bytes.append(92); bytes.append(b)
            case 8: put("\\b")
            case 9: put("\\t")
            case 10: put("\\n")
            case 12: put("\\f")
            case 13: put("\\r")
            case 0..<32: put("\\u00"); bytes.append(Self.low[Int(b >> 4)]); bytes.append(Self.low[Int(b & 15)])
            default: bytes.append(b)
            }
        }
        bytes.append(34)
    }
    private mutating func uuid(_ id: UUID) {
        withUnsafeBytes(of: id.uuid) { u in
            for k in 0..<16 {
                if k == 4 || k == 6 || k == 8 || k == 10 { bytes.append(45) }
                bytes.append(Self.hex[Int(u[k] >> 4)]); bytes.append(Self.hex[Int(u[k] & 15)])
            }
        }
    }
    private mutating func date(_ date: Date) {
        guard let p = QuickDate.parts(date) else { return string(ISO8601Format.string(date)) }
        func n(_ v: Int, _ digits: Int, _ after: UInt8) {
            var div = digits == 4 ? 1000 : digits == 3 ? 100 : 10
            while div > 0 { bytes.append(UInt8(48 + v / div % 10)); div /= 10 }
            bytes.append(after)
        }
        bytes.append(34); n(p.y, 4, 45); n(p.m, 2, 45); n(p.d, 2, 84); n(p.s / 3600, 2, 58); n(p.s / 60 % 60, 2, 58); n(p.s % 60, 2, 46); n(p.ms, 3, 90); bytes.append(34)
    }
}
