#if DEBUG
import Foundation
import Testing
@testable import PoopalzPages

/// What the phones' presses of a signed-in page stand on.
@Suite struct PressedBrainTests {
    private func tell(_ brain: inout PressedBrain, _ message: [String: Value]) throws -> [String: Value] {
        let whole = message.merging(["v": .number(2), "now": .number(1_800_000_000_000)]) { $1 }
        return try JSONDecoder().decode([String: Value].self, from: brain.reply(to: Packet(json: JSONEncoder().encode(whole))).json)
    }

    private func words(_ reply: [String: Value]) throws -> String { String(decoding: try JSONEncoder().encode(reply["tree"]), as: UTF8.self) }

    /// The phone is only asked for what it does itself, which it says it can't here.
    private func settled(_ brain: inout PressedBrain, _ first: [String: Value]) throws -> [String: Value] {
        var reply = first, waiting = first["jobs"]?.list ?? []
        while let job = waiting.popLast() {
            #expect(job["kind"]?.text.map { $0 != "request" && !$0.hasPrefix("setting-") && !$0.hasPrefix("key-") } == true)
            reply = try tell(&brain, ["type": "answer", "id": job["id"] ?? .nothing, "result": .fields(["ok": .flag(false), "error": "unsupported"])])
            waiting += reply["jobs"]?.list ?? []
        }
        return reply
    }

    @Test func aLinkSignsSamIn() throws {
        var brain = PressedBrain()
        _ = try tell(&brain, ["type": "start"])
        var reply = try tell(&brain, ["type": "device", "change": "link", "value": "poopalz-pages://open/toilet?as=sam"])
        reply = try settled(&brain, reply)
        #expect(try words(reply).contains("Never trust the green salsa.") && !words(reply).contains("Open a window"))
        for (button, seen) in [("toilet-older", "You and Maya"), ("a-react", "🙌 You"), ("refused-react", "Couldn’t send that reaction"), ("a-barge", "Maya's loo")] {
            reply = try settled(&brain, tell(&brain, ["type": "event", "event": "press", "id": .text(button)]))
            #expect(try words(reply).contains(seen), "\(button)")
        }
    }
}
#endif
