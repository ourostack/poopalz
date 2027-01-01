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

    init(_ path: String = "signin") throws { try tell(["type": "start", "link": "https://app.poopalz.com/\(path)"]) }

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
        let asked = (last["jobs"] as? [[String: Any]])?.first
        job = try asked.map { asked in
            let input = try #require(asked["input"] as? [String: Any])
            return Asked(id: try #require(asked["id"] as? String), kind: try #require(asked["kind"] as? String), url: input["url"] as? String,
                         body: (input["body"] as? Int).map { reply.bytes[$0] })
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

    /// Whether it deletes a setting, once the page has nothing more to ask.
    mutating func forgets() throws -> Bool {
        while let asked = job, asked.kind != "setting-delete" { try fail("missing") }
        return job != nil
    }

    func sent() throws -> [String: Value] { try JSONDecoder().decode([String: Value].self, from: try #require(job?.body)) }

    var focus: String? { last["focus"] as? String }
    var wakeAt: Int? { last["wakeAt"] as? Int }
    var nodes: [[String: Any]] { Self.all(tree) }
    var words: [String] { nodes.flatMap { node in ["text", "label", "title"].compactMap { (node["props"] as? [String: Any])?[$0] as? String } } }
    func prop(_ id: String, _ name: String) -> Any? { (nodes.first { $0["id"] as? String == id }?["props"] as? [String: Any])?[name] }

    private static func all(_ node: [String: Any]) -> [[String: Any]] { [node] + (node["children"] as? [[String: Any]] ?? []).flatMap(all) }
}
