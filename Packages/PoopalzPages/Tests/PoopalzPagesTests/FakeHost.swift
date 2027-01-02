import Foundation
import Testing
@testable import PoopalzPages

/// A host that only writes down what the page asked it.
struct FakeHost {
    struct Asked {
        var id: String, kind: String
        var url: String?
        var body: Data?
        var path: String? { url?.replacingOccurrences(of: "https://api.poopalz.com", with: "") }
    }

    var brain = Brain()
    var now = 1_800_000_000_000
    var edits = 0
    var last: [String: Any] = [:]
    var tree: [String: Any] = [:]
    var job: Asked?
    /// Every request so far but the counts, also one whose answer no page waits for.
    private(set) var requests: [String] = []
    /// What was counted. Our server never gets it.
    private(set) var counted: [String] = []
    /// The phone's settings, and its `pings`. `says` is what somebody answers to its own question; without it, the question stays up.
    var phone: [String: Value] = [:]
    /// What the phone keeps besides, by name.
    var keys: [String: Data] = [:], files: [String: Data] = [:]
    /// The settings, keys and files it won't let go of or read.
    var locked: Set<String> = []
    /// It has no room for another key.
    var isFull = false
    var hasExport = false
    /// iOS has a copy of the drops waiting to go.
    var hasDropsAsleep = false
    /// Without this, the test answers for the phone too.
    private let phoneAnswers: Bool

    init(_ path: String = "signin", phone: [String: Value] = [:], keys: [String: Data] = [:], phoneAnswers: Bool = true) throws {
        (self.phone, self.keys, self.phoneAnswers) = (phone, keys, phoneAnswers)
        try tell(["type": "start", "link": "https://app.poopalz.com/\(path)"])
    }

    /// Sam, made up, is signed in on this phone and has been through first run.
    static let sam: [String: Value] = [
        "poopalz.account": .fields(["$bytes": .text(Data(#"{"handle":"sam","id":"SAM","inviteCode":"abc","name":"Sam","signIns":["email"]}"#.utf8).base64EncodedString())]),
        "poopalz.onboarded": .flag(true), "poopalz.name": "Sam",
    ]
    static let samsToken = ["api-token": Data("made-up".utf8)]

    /// Asked for a code by email, which has gone.
    static func atCode(_ path: String = "signin") throws -> FakeHost {
        var page = try FakeHost(path)
        try page.askForCode()
        return page
    }

    mutating func askForCode() throws {
        try type("sam@example.com", in: "signin-address")
        try press("signin-send")
        try answer(bytes: Data(count: 32))
        try answer(202)
    }

    /// Somebody new, whose code was right.
    static func atName() throws -> FakeHost {
        var page = try atCode()
        try page.letIn(#"{"proof":"made-up","foundBy":["email"]}"#)
        return page
    }

    /// The right code, and what the server says to it.
    mutating func letIn(_ answer: String) throws {
        try type("123456", in: "signin-code")
        try self.answer(200, answer)
    }

    /// Signs in to the account they have, from first run.
    mutating func comeBack() throws {
        try press("hello-start")
        try askForCode()
        try letIn(#"{"token":"made-up","me":{"id":"a"}}"#)
    }

    /// A link that comes while the app is open.
    mutating func open(_ path: String) throws { try tell(["type": "device", "change": "link", "value": "https://app.poopalz.com/\(path)"]) }

    mutating func tell(_ message: [String: Any], bytes: [Data] = []) throws {
        let json = try JSONSerialization.data(withJSONObject: message.merging(["v": 2, "now": now]) { $1 })
        let reply = try brain.reply(to: Packet(json: json, bytes: bytes))
        last = try #require(try JSONSerialization.jsonObject(with: reply.json) as? [String: Any])
        tree = try #require(last["tree"] as? [String: Any])
        let jobs = last["jobs"] as? [[String: Any]] ?? []
        job = nil
        for asked in jobs {
            let input = try #require(asked["input"] as? [String: Any]), id = try #require(asked["id"] as? String), kind = try #require(asked["kind"] as? String)
            if (input["url"] as? String)?.hasSuffix("/v1/events") == true, let body = input["body"] as? Int {
                counted.append(try #require(JSONDecoder().decode([String: String].self, from: reply.bytes[body])["name"]))
            } else if let url = input["url"] as? String {
                requests.append("\(input["method"] as? String ?? "GET") \(url.replacingOccurrences(of: "https://api.poopalz.com", with: ""))")
            }
            // Answering this one may bring others, but the first that waits for the test stays the one.
            let first = job
            defer { job = first ?? job }
            let said = try phoneAnswers ? keeps(kind, input, reply.bytes) ?? phoneSays(kind, input).map { ($0, []) } : nil
            if let said {
                let focus = focus, say = last["say"]
                try tell(["type": "answer", "id": id, "result": said.result], bytes: said.bytes)
                last["focus"] = last["focus"] ?? focus
                last["say"] = last["say"] ?? say
            } else if job == nil {
                job = Asked(id: id, kind: kind, url: input["url"] as? String, body: (input["body"] as? Int).map { reply.bytes[$0] })
            }
        }
    }

    /// What's kept, pings and counts are answered at once, as a phone does, unless `phoneAnswers` is off. The rest is for the test to answer.
    private mutating func keeps(_ kind: String, _ input: [String: Any], _ bytes: [Data]) throws -> (result: [String: Any], bytes: [Data])? {
        func done(_ value: Any = NSNull(), _ bytes: [Data] = []) -> ([String: Any], [Data]) { (["ok": true, "value": value], bytes) }
        func failed(_ why: String) -> ([String: Any], [Data]) { (["ok": false, "error": why], []) }
        if kind == "App.Export", input["do"] as? String == "forget" {
            hasExport = false
            return done()
        }
        if kind == "App.SendAsleep" {
            // While somebody is still signed in, so the next one can't be who it goes as.
            if (input["items"] as? [Any])?.isEmpty == true, keys["api-token"] != nil { hasDropsAsleep = false }
            return done()
        }
        if kind == "file-list" { return done(files.keys.filter { !$0.contains("/") }.sorted()) }
        guard ["setting", "key", "file"].contains(where: { kind.hasPrefix("\($0)-") }) else { return nil }
        let name = try #require((input["key"] ?? input["path"]) as? String)
        guard !locked.contains(name) else { return failed("locked") }
        let sent = (input["bytes"] as? Int).map { bytes[$0] }
        switch kind {
        case "setting-read":
            return try phone[name].map { done(try JSONSerialization.jsonObject(with: JSONEncoder().encode($0), options: .fragmentsAllowed)) } ?? failed("missing")
        case "setting-write":
            let json = try JSONSerialization.data(withJSONObject: try #require(input["value"]), options: .fragmentsAllowed)
            phone[name] = try JSONDecoder().decode(Value.self, from: json)
        case "setting-delete": return phone.removeValue(forKey: name) == nil ? failed("missing") : done()
        case "key-read": return keys[name].map { done(0, [$0]) } ?? failed("missing")
        case "key-write" where isFull: return failed("full")
        case "key-write": keys[name] = try #require(sent)
        case "key-delete": return keys.removeValue(forKey: name) == nil ? failed("missing") : done()
        case "file-read": return files[name].map { done(0, [$0]) } ?? failed("missing")
        case "file-delete": return files.removeValue(forKey: name) == nil ? failed("missing") : done()
        default: return nil
        }
        return done()
    }

    private mutating func phoneSays(_ kind: String, _ input: [String: Any]) -> [String: Any]? {
        switch kind {
        case "App.Pings":
            guard let pings = phone["pings"]?.text else { return ["ok": false, "error": "unsupported"] }
            guard input["do"] as? String == "ask" else { return ["ok": true, "value": ["pings": pings]] }
            guard let says = phone["says"] else { return nil }
            phone["pings"] = says
            return ["ok": true, "value": ["pings": says.text ?? ""]]
        case "request" where input["url"] as? String == "https://api.poopalz.com/v1/events": return ["ok": false, "error": "offline"]
        default: return nil
        }
    }

    mutating func type(_ text: String, in id: String) throws {
        edits += 1
        try tell(["type": "event", "event": "change", "id": id, "value": ["text": text, "edit": edits]])
    }

    mutating func press(_ id: String, event: String = "press") throws { try tell(["type": "event", "event": event, "id": id]) }

    mutating func answer(bytes: Data) throws { try tell(["type": "answer", "id": try #require(job).id, "result": ["ok": true, "value": 0]], bytes: [bytes]) }

    mutating func answer(_ status: Int, _ body: String = "{}", to asked: Asked? = nil) throws {
        let id = try #require(asked ?? job).id
        try tell(["type": "answer", "id": id, "result": ["ok": true, "value": ["status": status, "headers": [:] as [String: String], "body": 0] as [String: Any]]], bytes: [Data(body.utf8)])
    }

    mutating func fail(_ error: String) throws { try tell(["type": "answer", "id": try #require(job).id, "result": ["ok": false, "error": error]]) }

    func sent() throws -> [String: Value] { try JSONDecoder().decode([String: Value].self, from: try #require(job?.body)) }

    var focus: String? { last["focus"] as? String }
    var wakeAt: Int? { last["wakeAt"] as? Int }
    var nodes: [[String: Any]] { Self.all(tree) }
    var words: [String] { nodes.flatMap { node in ["text", "label", "title"].compactMap { (node["props"] as? [String: Any])?[$0] as? String } } }
    func prop(_ id: String, _ name: String) -> Any? { (nodes.first { $0["id"] as? String == id }?["props"] as? [String: Any])?[name] }

    private static func all(_ node: [String: Any]) -> [[String: Any]] { [node] + (node["children"] as? [[String: Any]] ?? []).flatMap(all) }
}
