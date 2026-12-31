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

    /// The page on the screen, last, over the ones it goes back to.
    private var open: [(name: String, page: any Page)] = []
    /// What the host is doing for us, and for which page.
    private var working: [String: (work: Job.Work, for: String)] = [:]

    public init() {}

    /// For a page that asks the host for nothing.
    public mutating func reply(to message: Data) throws -> Data { try reply(to: Packet(json: message)).json }

    public mutating func reply(to packet: Packet) throws -> Packet {
        let message = try JSONDecoder().decode(Message.self, from: packet.json)
        let now = Date(timeIntervalSince1970: message.now / 1000)
        if message.type == "start" { (open, working) = ([], [:]) }
        // A link's path names the page it opens, whether it started the app or came later. One that is open already stays as
        // it is, with what was typed in it.
        let link = message.type == "device" && message.change == "link" ? message.value?.text : message.link
        if let name = link.flatMap({ URL(string: $0) })?.path.dropFirst(), name != open.last?.name ?? "" { start(String(name), now: now) }
        if open.isEmpty { start(Pages.first, now: now) }

        var job: Job?
        var at = open.count - 1
        switch (message.type, message.id) {
        case ("event", let id?):
            job = open[at].page.hear(Event(id: id, name: message.event ?? "", text: message.value?.text, edit: message.value?.edit), now: now)
        case ("answer", let id?):
            // The page that asked may be under another by now, or gone.
            if let (work, name) = working.removeValue(forKey: id), let asked = open.lastIndex(where: { $0.name == name }) {
                at = asked
                job = open[at].page.answer(id, try outcome(of: work, in: packet), now: now)
            }
        default: break
        }
        if let job { working[job.id] = (job.work, open[at].name) }
        let focus = open[at].page.takeFocus()
        if let go = open[at].page.takeGo() { self.go(go, from: at, now: now) }

        var bytes: [Data] = []
        let jobs = job.map { [$0.written(bytes: &bytes)] }
        let wakeAt = open.compactMap { $0.page.nextChange(after: now) }.min().map(Self.milliseconds)
        return try Packet(json: JSONEncoder().encode(Reply(tree: tree(now: now), jobs: jobs, wakeAt: wakeAt, focus: focus)), bytes: bytes)
    }

    /// Opens a page with nothing under it. A name that is no page's changes nothing.
    private mutating func start(_ name: String, now: Date) {
        if let page = Pages.open(name, now: now) { open = [(name, page)] }
    }

    private mutating func go(_ go: Go, from place: Int, now: Date) {
        switch go {
        case .to(let name): if let page = Pages.open(name, now: now) { open = open.prefix(place) + [(name, page)] }
        case .open(let name): if let page = Pages.open(name, now: now) { open.append((name, page)) }
        case .back: if place > 0 { open.removeSubrange(place...) }
        }
    }

    /// The page on the screen. A sheet goes in the page it is over.
    private func tree(now: Date) -> Node {
        var sheets: [Node] = []
        for (_, page) in open.reversed() {
            let node = page.page(now: now)
            guard node.component == "Screen.Sheet" else { return node.holding(sheets) }
            sheets.insert(node, at: 0)
        }
        // A sheet opened by a link has nothing under it.
        return Node("Stack", "under", [:], sheets)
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

extension Node {
    /// This page with sheets over it. The tabs hold only pages, so there they go in the one that is showing.
    func holding(_ sheets: [Node]) -> Node {
        guard !sheets.isEmpty else { return self }
        var node = self
        if component == "Screen.TabView" || component == "Screen.Tab", let shown = children.lastIndex(where: { !$0.children.isEmpty }) {
            node.children[shown] = children[shown].holding(sheets)
        } else {
            node.children += sheets
        }
        return node
    }
}
