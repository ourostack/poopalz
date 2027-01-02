#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// What says who is signed in on this phone, by the names and in the forms the iPhone app has always had.
enum SavedAccount {
    static let account = "poopalz.account", token = "api-token", onboarded = "poopalz.onboarded", name = "poopalz.name"
    static func findableToSend(_ id: String) -> String { "poopalz.findableToSend.\(id)" }

    /// Saves who has just signed in. `me` is the account as our server sent it. What it says that this version doesn't know is
    /// kept too. The token has a place of its own, and the code that says which ideas are theirs isn't kept.
    static func signedIn(_ me: Value?, token: String) -> [Job.Work] {
        [.save(key: Self.token, Data(token.utf8))] + account(me)
    }

    static func account(_ me: Value?) -> [Job.Work] {
        guard case .fields(var fields)? = me, fields["id"]?.text != nil else { return [] }
        (fields["token"], fields["ideasCode"]) = (nil, nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(Value.fields(fields)) else { return [] }
        return [.save(setting: account, .fields(["$bytes": .text(data.base64EncodedString())]))]
            + (fields["name"].map { [.save(setting: name, $0)] } ?? [])
    }
}

extension Job.Work {
    static func read(setting key: String) -> Job.Work { .ask(kind: "setting-read", input: .fields(["key": .text(key)])) }
    static func save(setting key: String, _ value: Value) -> Job.Work { .ask(kind: "setting-write", input: .fields(["key": .text(key), "value": value])) }
    static func delete(setting key: String) -> Job.Work { .ask(kind: "setting-delete", input: .fields(["key": .text(key)])) }
    static func read(key: String) -> Job.Work { .ask(kind: "key-read", input: .fields(["key": .text(key)])) }
    static func save(key: String, _ data: Data) -> Job.Work { .ask(kind: "key-write", input: .fields(["key": .text(key), "bytes": .number(0)]), bytes: [data]) }
    static func delete(key: String) -> Job.Work { .ask(kind: "key-delete", input: .fields(["key": .text(key)])) }
    static func read(file path: String) -> Job.Work { .ask(kind: "file-read", input: .fields(["path": .text(path)])) }
    static func delete(file path: String) -> Job.Work { .ask(kind: "file-delete", input: .fields(["path": .text(path)])) }
}

extension Outcome {
    /// The bytes that a key or a file holds.
    var kept: Data? {
        guard case .value(let value, let bytes) = self, let place = value.number.flatMap({ Int(exactly: $0) }), bytes.indices.contains(place) else { return nil }
        return bytes[place]
    }

    /// It was never there, or this is somewhere that keeps nothing. Any other failure may hide something.
    var isNotThere: Bool { self == .failed("missing") || self == .failed("unsupported") }
}

extension Value {
    /// What a setting that was saved as JSON data says. The host reads data as `{"$bytes": "<base64>"}`.
    func kept<Saved: Decodable>(_ type: Saved.Type) -> Saved? {
        self["$bytes"]?.text.flatMap { Data(base64Encoded: $0) }.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}

/// Things to save, one at a time, for a page that can only go once they all are. One that can't be saved holds nobody up.
struct Saves {
    /// What their jobs are called, so the page can tell them from its own.
    let id: String
    private var left: [Job.Work] = []
    private var isSaving = false

    init(id: String) { self.id = id }

    var isDone: Bool { left.isEmpty && !isSaving }

    mutating func add(_ works: [Job.Work]) { left += works }

    mutating func next() -> Job? {
        guard !isSaving, !left.isEmpty else { return nil }
        isSaving = true
        return Job(id: id, work: left.removeFirst())
    }

    mutating func answered() -> Job? {
        isSaving = false
        return next()
    }
}
