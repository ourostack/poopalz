// Only in the builds that are pressed: Xcode's debug build, and Android's with PRESS=1 (pages/android/swift.sh).
#if DEBUG || PRESS
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The brain, with Sam signed in once a link says `?as=sam`, as in `poopalz-pages://open/toilet?as=sam`. From then on it stands
/// in for what the phone keeps and for our server. Sam and the pals are made up. Everything else is the phone's own.
public struct PressedBrain {
    private var brain = Brain()
    private var standIn: StandIn?

    public init() {}

    public mutating func reply(to packet: Packet) throws -> Packet {
        let message = try JSONDecoder().decode([String: Value].self, from: packet.json)
        let link = message["link"]?.text ?? (message["change"] == "link" ? message["value"]?.text : nil)
        if standIn == nil, link?.contains("as=sam") == true {
            standIn = StandIn(now: Date(timeIntervalSince1970: (message["now"]?.number ?? 0) / 1000))
        }
        let first = try brain.reply(to: packet)
        guard standIn != nil else { return first }

        // The newest reply has the page. What only an earlier one said is kept with it.
        var reply: [String: Value] = [:], errands: [Value] = []
        var asked: [(job: Value, bytes: [Data])] = [], left: [Value] = [], bytes: [Data] = []
        func take(_ packet: Packet) throws {
            let newest = try JSONDecoder().decode([String: Value].self, from: packet.json)
            asked += (newest["jobs"]?.list ?? []).map { ($0, packet.bytes) }
            errands += newest["errandsDone"]?.list ?? []
            reply = newest.merging(reply.filter { ["focus", "say"].contains($0.key) }) { new, _ in new }
        }
        try take(first)
        while !asked.isEmpty {
            let (job, sent) = asked.removeFirst()
            guard case .fields(var whole) = job, let id = whole["id"], let kind = whole["kind"]?.text, case .fields(var input)? = whole["input"] else { continue }
            let place = ["bytes", "body"].first { input[$0]?.number != nil }, given = place.flatMap { input[$0]?.number }.map { sent[Int($0)] }
            if let (result, more) = standIn?.answer(kind, input, given) {
                var answer: [String: Value] = ["type": "answer", "id": id, "result": .fields(result)]
                for name in ["v", "now"] { answer[name] = message[name] }
                try take(brain.reply(to: Packet(json: JSONEncoder().encode(answer), bytes: more)))
                continue
            }
            if let place, let given {
                input[place] = .number(Double(bytes.count))
                whole["input"] = .fields(input)
                bytes.append(given)
            }
            left.append(.fields(whole))
        }
        reply["jobs"] = left.isEmpty ? nil : .list(left)
        reply["errandsDone"] = errands.isEmpty ? nil : .list(errands)
        return Packet(json: try JSONEncoder().encode(reply), bytes: bytes)
    }
}

private struct StandIn {
    private var settings: [String: Value] = [SavedAccount.onboarded: .flag(true), SavedAccount.name: "Sam"]
    private var keys = [SavedAccount.token: Data("made-up".utf8)]
    private let newest: Data, older: Data, pals: Data

    init(now: Date) {
        struct List: Encodable { var items: [FeedItem], nextBefore: String? }
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func written(_ value: some Encodable) -> Data { (try? JSONEncoder.poopalz.encode(value)) ?? Data() }
        let sam = PersonRef(id: "SAM", name: "Sam"), maya = PersonRef(id: "MAYA", name: "Maya"), felix = PersonRef(id: "FELIX", name: "Felix")
        settings[SavedAccount.account] = .fields(["$bytes": .text(Data(#"{"handle":"sam","id":"SAM","name":"Sam","signIns":["email"]}"#.utf8).base64EncodedString())])
        newest = written(List(items: [
            FeedItem(id: "a", from: maya, type: .spicy, at: ago(12), mine: false, reactions: [], words: "Never trust the green salsa.", here: true),
            FeedItem(id: "b", from: sam, type: .goodOl, at: ago(130), mine: true, reactions: [Reaction(from: felix, emoji: "🔥", at: ago(120))]),
        ], nextBefore: "older"))
        older = written(List(items: [FeedItem(id: "refused", from: felix, type: .giant, at: ago(3 * 1440), mine: false, reactions: [])], nextBefore: nil))
        struct Duo: Encodable { var id: String, name: String, since: Date }
        pals = written(["pals": [Duo(id: maya.id, name: maya.name, since: ago(3 * 1440 + 60)), Duo(id: felix.id, name: felix.name, since: ago(40 * 1440))]])
    }

    /// The answer as a host gives it, or nothing for what the phone does itself.
    mutating func answer(_ kind: String, _ input: [String: Value], _ sent: Data?) -> ([String: Value], [Data])? {
        func done(_ value: Value = .nothing, _ bytes: [Data] = []) -> ([String: Value], [Data]) { (["ok": .flag(true), "value": value], bytes) }
        let missing: ([String: Value], [Data]) = (["ok": .flag(false), "error": "missing"], [])
        let name = input["key"]?.text ?? ""
        switch kind {
        case "setting-read": return settings[name].map { done($0) } ?? missing
        case "setting-write": settings[name] = input["value"]
        case "setting-delete": settings[name] = nil
        case "key-read": return keys[name].map { done(.number(0), [$0]) } ?? missing
        case "key-write": keys[name] = sent
        case "key-delete": keys[name] = nil
        case "request":
            guard let url = input["url"]?.text, url.hasPrefix(Job.api) else { return nil }
            let (status, body) = says(to: String(url.dropFirst(Job.api.count)))
            return done(.fields(["status": .number(status), "headers": .fields([:]), "body": .number(0)]), [body])
        default: return nil
        }
        return done()
    }

    private func says(to path: String) -> (Double, Data) {
        switch path {
        case "/v1/pals": (200, pals)
        case _ where path.hasPrefix("/v1/feed"): (200, path.hasSuffix("before=older") ? older : newest)
        case "/v1/bowl": (200, Data(#"{"mine":[],"pals":{}}"#.utf8))
        // So a press sees what a person does when a reaction doesn't get there.
        case "/v1/drops/refused/reactions": (503, Data("{}".utf8))
        default: (200, Data("{}".utf8))
        }
    }
}
#endif
