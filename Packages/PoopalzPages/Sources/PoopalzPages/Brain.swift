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

            /// What a field says, or a `device` message's word, such as a link. Its numbers say nothing here.
            init(from decoder: any Decoder) throws {
                guard let fields = try? decoder.container(keyedBy: Key.self) else {
                    text = try? decoder.singleValueContainer().decode(String.self)
                    return
                }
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
        /// What changed on the device, in a `device` message.
        var change: String?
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

    private var page: (any Page)?
    /// What the host is doing for us.
    private var working: [String: Job.Work] = [:]

    public init() {}

    /// For a page that asks the host for nothing.
    public mutating func reply(to message: Data) throws -> Data { try reply(to: Packet(json: message)).json }

    public mutating func reply(to packet: Packet) throws -> Packet {
        let message = try JSONDecoder().decode(Message.self, from: packet.json)
        let now = Date(timeIntervalSince1970: message.now / 1000)
        // A link's path names the page it opens, whether it started the app or came later.
        let link = message.type == "device" && message.change == "link" ? message.value?.text : message.link
        let named = link.flatMap { URL(string: $0) }.map { String($0.path.dropFirst()) }
        var page = (message.type == "start" || link != nil ? nil : page) ?? Pages.open(named, now: now)

        var job: Job?
        switch (message.type, message.id) {
        case ("event", let id?):
            job = page.hear(Event(id: id, name: message.event ?? "", text: message.value?.text, edit: message.value?.edit), now: now)
        case ("answer", let id?):
            if let work = working.removeValue(forKey: id) { job = page.answer(id, try outcome(of: work, in: packet), now: now) }
        default: break
        }
        if let job { working[job.id] = job.work }
        if let next = page.next { page = Pages.open(next, now: now) }

        var bytes: [Data] = []
        let jobs = job.map { [$0.written(bytes: &bytes)] }
        let focus = page.takeFocus()
        self.page = page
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
