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
        var type: String
        /// Milliseconds since 1970.
        var now: Double
        var id: String?
        var event: String?
        var value: Value?
        var link: String?
        /// What changed on the device, in a `device` message.
        var change: String?
        /// How a job ended. Bytes are places in the packet's list, and only the job says which kind of value this is.
        var result: Result?

        struct Result: Decodable {
            var value: Value?
            var error: String?
        }
    }

    private struct Reply: Encodable {
        var v = 2
        var tree: Node
        var jobs: [Job.Written]?
        var wakeAt: Int64?
        /// What another process left that we've dealt with.
        var errandsDone: [String]?
        var focus: String?
        /// Whether the system's back is ours: there is a page to go back to.
        var canBack: Bool
    }

    private struct Opened {
        /// Its place in the order pages were opened in, so an answer never reaches another one of the same name.
        var number: Int
        var name: String
        var page: any Page
        /// Whether it has been told who is signed in.
        var begun = false
    }

    /// What we ask the host to keep, whichever page is open.
    private enum Kept {
        case token, account, invite
        case save
    }
    private static let tokenKey = "api-token", accountKey = "account-id", inviteKey = "pending-invite"

    /// The page on the screen, last, over the ones it goes back to.
    private var open: [Opened] = []
    private var opened = 0
    /// What the host is doing for us, for which page, and what that page calls it. A host does each id once, so ids go on
    /// for as long as this lives.
    private var working: [String: (job: Job, page: Int)] = [:]
    private var jobs = 0
    /// Jobs of our own, by the host's id.
    private var keeping: [String: Kept] = [:]
    /// Who is signed in, once the device has said. `found` is what it has said so far.
    private var session: Session?
    private var found = Session()
    /// The invite that's saved, once we know: nil inside when none is.
    private var savedInvite: String??

    public init() {}

    /// For a page that asks the host for nothing.
    public mutating func reply(to message: Data) throws -> Data { try reply(to: Packet(json: message)).json }

    public mutating func reply(to packet: Packet) throws -> Packet {
        let message = try JSONDecoder().decode(Message.self, from: packet.json)
        let now = Date(timeIntervalSince1970: message.now / 1000)
        var bytes: [Data] = []
        var written: [Job.Written] = []
        if message.type == "start" {
            (open, working, keeping, session, found, savedInvite) = ([], [:], [:], nil, Session(), nil)
            keep(.token, "key-read", ["key": .text(Self.tokenKey)], in: &written, &bytes)
            keep(.account, "setting-read", ["key": .text(Self.accountKey)], in: &written, &bytes)
            keep(.invite, "setting-read", ["key": .text(Self.inviteKey)], in: &written, &bytes)
        }
        // A link's path names the page it opens, whether it started the app or came later. One that is open already stays as
        // it is, with what was typed in it.
        let link = switch message.type {
        case "device" where message.change == "link": message.value?.text
        case "errand": message.value?["link"]?.text
        default: message.link
        }
        let url = link.flatMap { URL(string: $0) }
        let invite = url.map(InviteLink.isInvite) ?? false
        if !invite, let name = url?.path.dropFirst(), name != open.last?.name ?? "" { start(String(name), now: now) }
        if open.isEmpty { start(Pages.first, now: now) }
        if invite, let url { self.invite(InviteLink.code(from: url), now: now) }

        var job: Job?
        var at = open.count - 1
        switch (message.type, message.id) {
        case ("event", "back"?) where message.event == "press", ("device", _) where message.change == "back":
            go(.back(), from: at, now: now)
        case ("event", let id?):
            job = open[at].page.hear(Event(id: id, name: message.event ?? "", value: message.value ?? .nothing), now: now)
        case ("answer", let id?):
            if let kept = keeping.removeValue(forKey: id) {
                heard(kept, message.result?.value, packet.bytes, now: now)
                break
            }
            // The page that asked may be under another by now, or gone.
            if let asked = working.removeValue(forKey: id), let place = open.firstIndex(where: { $0.number == asked.page }) {
                at = place
                job = open[at].page.answer(asked.job.id, outcome(of: asked.job.work, message.result, packet.bytes), now: now)
            }
        default: break
        }

        if at < open.count {
            if let job { ask(job, for: open[at].number, in: &written, &bytes) }
            if let signIn = open[at].page as? SignIn, let token = signIn.token {
                signedIn(Session(token: token, account: signIn.account), now: now, in: &written, &bytes)
            } else if let go = open[at].page.takeGo() { self.go(go, from: at, now: now) }
        }
        if let session {
            for place in open.indices where !open[place].begun {
                open[place].begun = true
                if let job = open[place].page.begin(session, now: now) { ask(job, for: open[place].number, in: &written, &bytes) }
            }
        }
        saveInvite(in: &written, &bytes)
        let focus = open[open.count - 1].page.takeFocus()
        let wakeAt = open.compactMap { $0.page.nextChange(after: now) }.min().map(Self.milliseconds)
        return try Packet(json: JSONEncoder().encode(Reply(tree: tree(now: now), jobs: written.isEmpty ? nil : written, wakeAt: wakeAt,
                                                         errandsDone: message.type == "errand" && link != nil ? message.id.map { [$0] } : nil, focus: focus, canBack: open.count > 1)), bytes: bytes)
    }

    private mutating func ask(_ job: Job, for page: Int, in written: inout [Job.Written], _ bytes: inout [Data]) {
        jobs += 1
        let id = "job-\(jobs)"
        working[id] = (job, page)
        written.append(Job(id: id, work: job.work).written(bytes: &bytes))
    }

    // MARK: What outlives the app

    private mutating func keep(_ kept: Kept, _ kind: String, _ input: [String: Value], _ given: [Data] = [], in written: inout [Job.Written], _ bytes: inout [Data]) {
        jobs += 1
        let id = "job-\(jobs)"
        keeping[id] = kept
        written.append(Job(id: id, work: .ask(kind: kind, input: .fields(input), bytes: given)).written(bytes: &bytes))
    }

    /// What the device had, or nothing: somebody new, or a browser that can't keep anything yet.
    private mutating func heard(_ kept: Kept, _ value: Value?, _ bytes: [Data], now: Date) {
        switch kept {
        case .token: found.token = value?.number.flatMap { Int(exactly: $0) }.flatMap { bytes.indices.contains($0) ? String(decoding: bytes[$0], as: UTF8.self) : nil }
        case .account: found.account = value?.text
        case .invite where savedInvite == nil:
            savedInvite = .some(value?.text)
            if let code = value?.text { invite(code, now: now) }
        case .invite, .save: break
        }
        // Somebody may have signed in before it answered.
        let waiting = keeping.values.contains { if case .token = $0 { true } else if case .account = $0 { true } else { false } }
        if session == nil, !waiting { session = found }
    }

    /// Lets somebody in, also when the device can't keep it. They go back to what asked them to sign in.
    private mutating func signedIn(_ session: Session, now: Date, in written: inout [Job.Written], _ bytes: inout [Data]) {
        self.session = session
        if let token = session.token { keep(.save, "key-write", ["key": .text(Self.tokenKey), "bytes": .number(0)], [Data(token.utf8)], in: &written, &bytes) }
        keep(.save, "setting-write", ["key": .text(Self.accountKey), "value": session.account.map(Value.text) ?? .nothing], in: &written, &bytes)
        open.removeAll { $0.page is SignIn }
        for place in open.indices { open[place].begun = false }
        if open.isEmpty { start("toilet", now: now) }
    }

    /// Opens a pal's invite over what's there, which stays as it was. No code means no pal is behind it.
    private mutating func invite(_ code: String?, now: Date) {
        // The same link again changes nothing, such as when they're halfway through signing up for it.
        if let code, open.contains(where: { ($0.page as? Invite)?.kept == code }) { return }
        open.removeAll { $0.page is Invite }
        if let page = page("invite", .fields(["code": code.map(Value.text) ?? .nothing]), now) { open.append(page) }
    }

    /// Keeps the open invite until it's answered, so it's still there after signing up or a restart.
    private mutating func saveInvite(in written: inout [Job.Written], _ bytes: inout [Data]) {
        let kept = open.lazy.compactMap { ($0.page as? Invite)?.kept }.first
        // Until the device has said what's saved, no open invite doesn't mean there's none.
        guard savedInvite != .some(kept), savedInvite != nil || kept != nil else { return }
        savedInvite = .some(kept)
        keep(.save, "setting-write", ["key": .text(Self.inviteKey), "value": kept.map(Value.text) ?? .nothing], in: &written, &bytes)
    }

    // MARK: Pages

    /// Opens a page with nothing under it. A name that is no page's changes nothing.
    private mutating func start(_ name: String, now: Date) {
        if let next = page(name, .nothing, now) { open = [next] }
    }

    private mutating func page(_ name: String, _ given: Value, _ now: Date) -> Opened? {
        guard let page = Pages.open(name, given: given, now: now) else { return nil }
        opened += 1
        return Opened(number: opened, name: name, page: page)
    }

    private mutating func go(_ go: Go, from place: Int, now: Date) {
        switch go {
        case .to(let name, let given): if let next = page(name, given, now) { open = open.prefix(place) + [next] }
        case .open(let name, let given): if let next = page(name, given, now) { open.append(next) }
        case .back(let said):
            guard place > 0 else { return }
            let left = open[place].name
            open.removeSubrange(place...)
            // It only hears: a page asks the host for something when a person does something to it.
            _ = open[place - 1].page.hear(Event(id: left, name: "returned", value: said), now: now)
        }
    }

    /// The page on the screen. A sheet goes in the page it is over.
    private func tree(now: Date) -> Node {
        var sheets: [Node] = []
        for opened in open.reversed() {
            let node = opened.page.page(now: now)
            guard node.component == "Screen.Sheet" else { return node.holding(sheets) }
            sheets.insert(node, at: 0)
        }
        // A sheet opened by a link has nothing under it.
        return Node("Stack", "under", [:], sheets)
    }

    private func outcome(of work: Job.Work, _ result: Message.Result?, _ bytes: [Data]) -> Outcome {
        func given(_ place: Value?) -> Data? { place?.number.flatMap { Int(exactly: $0) }.flatMap { bytes.indices.contains($0) ? bytes[$0] : nil } }
        guard let value = result?.value else { return .failed(result?.error ?? "refused") }
        switch work {
        case .random: return given(value).map(Outcome.bytes) ?? .failed("refused")
        case .post:
            guard let status = value["status"]?.number, let body = given(value["body"]) else { return .failed("refused") }
            return .response(status: Int(status), body: body)
        case .ask: return .value(value, bytes: bytes)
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
