#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Hears what happens from the platform's Ouro UI host and answers with the page, both as JSON.
/// The messages are in ouro-ui-core's docs/decisions/2026-12-29-app-host.md.
public struct Brain {
    private struct Message: Decodable {
        struct Value: Decodable {
            var text: String?
            var edit: Int?

            /// What a field says. A `device` message's value can be a word or a number, and says nothing here.
            init(from decoder: any Decoder) throws {
                guard let fields = try? decoder.container(keyedBy: Key.self) else { return }
                text = try? fields.decode(String.self, forKey: .text)
                edit = try? fields.decode(Int.self, forKey: .edit)
            }

            private enum Key: CodingKey { case text, edit }
        }

        var type: String
        /// Milliseconds since 1970.
        var now: Double
        var id: String?
        var event: String?
        var value: Value?
        var link: String?
    }

    /// How a job ended. Bytes are places in the packet's list, and only the job says which kind of value this is.
    private struct Ended<Value: Decodable>: Decodable {
        struct Result: Decodable {
            var value: Value?
            var error: String?
        }

        var result: Result
    }

    private struct Response: Decodable {
        var status: Int
        var body: Int
    }

    private struct Reply: Encodable {
        var v = 2
        var tree: Node
        var jobs: [Job.Written]?
        var wakeAt: Int64?
        var focus: String?
    }

    private var toilet: Toilet?
    /// While somebody is signing in, which is where the link ending in /signin leads for now.
    private var signIn: SignIn?
    /// What the host is doing for us.
    private var working: [String: Job.Work] = [:]

    public init() {}

    /// For a page that asks the host for nothing.
    public mutating func reply(to message: Data) throws -> Data { try reply(to: Packet(json: message)).json }

    public mutating func reply(to packet: Packet) throws -> Packet {
        let message = try JSONDecoder().decode(Message.self, from: packet.json)
        let now = Date(timeIntervalSince1970: message.now / 1000)
        if message.type == "start", let link = message.link, URL(string: link)?.path == "/signin" { signIn = SignIn() }
        guard signIn == nil else { return try signingIn(message, packet, now: now) }

        var toilet = message.type == "start" ? .madeUp(now: now) : self.toilet ?? .madeUp(now: now)
        if message.type == "event", message.event == "press", let id = message.id { toilet.press(id, now: now) }
        self.toilet = toilet
        return try Packet(json: JSONEncoder().encode(Reply(tree: toilet.page(now: now), wakeAt: toilet.nextChange(after: now).map(Self.milliseconds))))
    }

    private mutating func signingIn(_ message: Message, _ packet: Packet, now: Date) throws -> Packet {
        guard var page = signIn else { return packet }
        var job: Job?
        switch (message.type, message.event, message.id) {
        case ("event", "change", let id?): if let text = message.value?.text, let edit = message.value?.edit { job = page.typed(text, edit: edit, in: id, now: now) }
        case ("event", "press", let id?), ("event", "submit", let id?): job = page.press(id, now: now)
        case ("answer", _, let id?): if let work = working.removeValue(forKey: id) { job = page.answer(id, try outcome(of: work, in: packet), now: now) }
        default: break
        }
        if let job { working[job.id] = job.work }
        // The feed is still made up, so being let in shows that.
        if page.token != nil {
            signIn = nil
            let toilet = Toilet.madeUp(now: now)
            self.toilet = toilet
            return try Packet(json: JSONEncoder().encode(Reply(tree: toilet.page(now: now), wakeAt: toilet.nextChange(after: now).map(Self.milliseconds))))
        }
        var bytes: [Data] = []
        let jobs = job.map { [$0.written(bytes: &bytes)] }
        let focus = page.takeFocus()
        signIn = page
        return try Packet(json: JSONEncoder().encode(Reply(tree: page.page(now: now), jobs: jobs, wakeAt: page.nextChange(after: now).map(Self.milliseconds), focus: focus)), bytes: bytes)
    }

    private func outcome(of work: Job.Work, in packet: Packet) throws -> Outcome {
        func bytes(_ place: Int) -> Data? { packet.bytes.indices.contains(place) ? packet.bytes[place] : nil }
        switch work {
        case .random:
            let result = try JSONDecoder().decode(Ended<Int>.self, from: packet.json).result
            return result.value.flatMap(bytes).map(Outcome.bytes) ?? .failed(result.error ?? "refused")
        case .post:
            let result = try JSONDecoder().decode(Ended<Response>.self, from: packet.json).result
            guard let response = result.value, let body = bytes(response.body) else { return .failed(result.error ?? "refused") }
            return .response(status: response.status, body: body)
        }
    }

    private static func milliseconds(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }
}

extension Toilet {
    /// Made-up pals, until pages read the real feed.
    static func madeUp(now: Date) -> Toilet {
        // The host sends the time zone's name, and Swift has no zone tables here, so days turn over in UTC for now.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let felix = PersonRef(id: "felix", name: "Felix"), maya = PersonRef(id: "maya", name: "Maya")
        return Toilet(items: [
            FeedItem(id: "d1", from: felix, type: .stanky, at: now.addingTimeInterval(-6 * 60), mine: false,
                     reactions: [Reaction(from: maya, emoji: "🙌", at: now.addingTimeInterval(-5 * 60))]),
        ], me: PersonRef(id: "me", name: "You"), calendar: calendar)
    }
}
