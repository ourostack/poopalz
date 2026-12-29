#if LEAN
import FoundationEssentials
#else
import Foundation
#endif
import Testing
@testable import Rules
import Tap

/// A stand-in for the host: does the file jobs, and wakes the brain again after a pause.
private struct Host {
    struct Reply: Decodable {
        struct Job: Decodable { struct Input: Decodable { var path: String; var bytes: Bytes? }
        enum Bytes: Decodable {
            case text(String), place(Int)
            init(from d: any Decoder) throws { let c = try d.singleValueContainer(); self = if let i = try? c.decode(Int.self) { .place(i) } else { .text(try c.decode(String.self)) } }
        }; var id: String, kind: String, input: Input }
        var jobs: [Job]?, wakeAt: Double?
    }
    var beside: Bool, brain = TapBrain(), files: [String: [UInt8]] = [:], todo: [(String, [UInt8]?)] = [], trees = 0
    init(beside: Bool) { self.beside = beside }
    mutating func tell(_ fields: String, _ bytes: [UInt8]? = nil) throws {
        let text = brain.reply(Array("{\"v\":1,\"now\":1800000000000,\(fields)}".utf8), bytes: bytes, beside: beside)
        if String(decoding: text, as: UTF8.self).contains("\"tree\"") { trees += 1 }
        let r = try JSONDecoder().decode(Reply.self, from: Data(text))
        for j in r.jobs ?? [] {
            var result = "{\"ok\":true,\"value\":null}", bytes: [UInt8]?
            if let b = j.input.bytes {
                switch b {
                case .text(let t): files[j.input.path] = Array(try #require(Data(base64Encoded: t))); #expect(!beside)
                case .place(let i): files[j.input.path] = brain.sent; #expect(beside && i == 0 && brain.sent != nil)
                }
            } else if let f = files[j.input.path] {
                result = "{\"ok\":true,\"value\":\(beside ? "0" : "\"\(Data(f).base64EncodedString())\"")}"
                bytes = beside ? f : nil
            } else { result = "{\"ok\":false,\"error\":\"missing\"}" }
            todo.append(("\"type\":\"answer\",\"id\":\"\(j.id)\",\"result\":\(result)", bytes))
        }
        todo.removeAll { $0.0 == "\"type\":\"wake\"" }
        if r.wakeAt != nil { todo.append(("\"type\":\"wake\"", nil)) }
    }
    mutating func press(_ id: String) throws { try tell("\"type\":\"event\",\"id\":\"\(id)\",\"event\":\"press\"") }
    mutating func work(_ n: Int) throws { for _ in 0..<n where !todo.isEmpty { let (fields, bytes) = todo.removeFirst(); try tell(fields, bytes) } }
}

@Test(arguments: [false, true]) func aTapMidSaveIsAnsweredAtOnceAndSaved(beside: Bool) throws {
    var host = Host(beside: beside)
    try host.tell("\"type\":\"start\"")
    try host.press("save")
    try host.work(150)
    for i in 0..<20 {
        let before = host.trees
        try host.press("react-\(i)")
        let after = host.trees, saving = host.brain.saving
        #expect(after == before + 1 && saving)
        try host.work(37)
    }
    try host.press("rest")
    try host.work(5000)
    let left = host.todo.count, saving = host.brain.saving, saves = host.brain.saves
    #expect(left == 0 && !saving && saves > 2)
    let bytes = Data(try #require(host.files["log.json"]))
    let log = try JSONDecoder.poopalz.decode(GutLog.self, from: bytes)
    #expect(log.entries.count == 1500 && log.entries.contains { $0.ateNote == "Tap 20" })
}
