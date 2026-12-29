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
        struct Job: Decodable { struct Input: Decodable { var path: String; var bytes: String? }; var id: String, kind: String, input: Input }
        var jobs: [Job]?, wakeAt: Double?
    }
    var brain = TapBrain(), files: [String: String] = [:], todo: [String] = [], trees = 0
    mutating func tell(_ fields: String) throws {
        let text = brain.reply(Array("{\"v\":1,\"now\":1800000000000,\(fields)}".utf8))
        if String(decoding: text, as: UTF8.self).contains("\"tree\"") { trees += 1 }
        let r = try JSONDecoder().decode(Reply.self, from: Data(text))
        for j in r.jobs ?? [] {
            var result = "{\"ok\":true,\"value\":null}"
            if let bytes = j.input.bytes { files[j.input.path] = bytes } else if let f = files[j.input.path] { result = "{\"ok\":true,\"value\":\"\(f)\"}" } else { result = "{\"ok\":false,\"error\":\"missing\"}" }
            todo.append("\"type\":\"answer\",\"id\":\"\(j.id)\",\"result\":\(result)")
        }
        todo.removeAll { $0 == "\"type\":\"wake\"" }
        if r.wakeAt != nil { todo.append("\"type\":\"wake\"") }
    }
    mutating func press(_ id: String) throws { try tell("\"type\":\"event\",\"id\":\"\(id)\",\"event\":\"press\"") }
    mutating func work(_ n: Int) throws { for _ in 0..<n where !todo.isEmpty { try tell(todo.removeFirst()) } }
}

@Test func aTapMidSaveIsAnsweredAtOnceAndSaved() throws {
    var host = Host()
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
    let bytes = try #require(Data(base64Encoded: host.files["log.json"] ?? ""))
    let log = try JSONDecoder.poopalz.decode(GutLog.self, from: bytes)
    #expect(log.entries.count == 1500 && log.entries.contains { $0.ateNote == "Tap 20" })
}
