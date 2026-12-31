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
        /// Where the app is now, in a `life` message.
        var state: String?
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
        /// Whether it has been told who is signed in now.
        var begun = false
    }

    /// The page on the screen, last, over the ones it goes back to.
    private var open: [Opened] = []
    private var opened = 0
    /// What the host is doing for us, for which page, and what that page calls it. A host does each id once, so ids go on
    /// for as long as this lives.
    private var working: [String: (job: Job, page: Int)] = [:]
    private var jobs = 0
    private var kept = Kept()
    /// Invite links that came before the device said who is signed in, and the errands that brought them.
    private var links: [URL] = []
    private var errands: [String] = []
    /// Whether what's kept of the invite has changed.
    private var leftInvite = false

    public init() {}

    /// For a page that asks the host for nothing.
    public mutating func reply(to message: Data) throws -> Data { try reply(to: Packet(json: message)).json }

    public mutating func reply(to packet: Packet) throws -> Packet {
        let message = try JSONDecoder().decode(Message.self, from: packet.json)
        let now = Date(timeIntervalSince1970: message.now / 1000)
        var bytes: [Data] = []
        var written: [Job.Written] = []
        if message.type == "start" {
            (open, working, kept, links, errands) = ([], [:], Kept(), [], [])
            for name in Kept.Name.allCases { keep(name, in: &written, &bytes) }
        } else if message.type != "answer" {
            for name in kept.takeAgain() { keep(name, in: &written, &bytes) }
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
        if invite, let url { links.append(url) } else if let name = url?.path.dropFirst(), name != open.last?.name ?? "" { start(String(name), now: now) }
        if message.type == "errand", link != nil, let id = message.id { errands.append(id) }
        if open.isEmpty { start(Pages.first, now: now) }

        var job: Job?
        var at = open.count - 1
        switch (message.type, message.id) {
        case ("event", "back"?) where message.event == "press", ("device", _) where message.change == "back":
            if (open[at].page as? Invite)?.isAdding != true { go(.back(), from: at, now: now) }
        case ("event", let id?):
            job = open[at].page.hear(Event(id: id, name: message.event ?? "", value: message.value ?? .nothing), now: now)
        case ("answer", let id?):
            let before = (known: kept.isKnown, token: kept.session.token, invite: kept.invite)
            if kept.hear(id, message.result?.value, error: message.result?.error, packet.bytes) {
                if kept.isKnown {
                    if kept.session.token != before.token, before.known { letIn(now: now) }
                    if !before.known || kept.invite != before.invite { openKeptInvite(now: now) }
                }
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
            if let session = (open[at].page as? SignIn)?.session {
                kept.signIn(session)
                for name in [Kept.Name.token, .account, .own] { keep(name, in: &written, &bytes) }
                letIn(now: now)
            } else if let go = open[at].page.takeGo() { self.go(go, from: at, now: now) }
        }
        var done: [String] = []
        if kept.isKnown {
            for link in links { self.invite(InviteLink.code(from: link), now: now) }
            links = []
            (done, errands) = (errands, [])
        }
        // An invite can always be left.
        if open.first?.page is Invite, let toilet = page("toilet", .nothing, now) { open.insert(toilet, at: 0) }
        let reached = message.type == "life" && message.state == "foreground" || message.change == "network" && message.value?.text == "online"
        for place in open.indices where kept.isKnown {
            let begins = !open[place].begun
            guard begins || reached else { continue }
            open[place].begun = true
            if let job = begins ? open[place].page.begin(kept.session, now: now) : open[place].page.reach(now: now) { ask(job, for: open[place].number, in: &written, &bytes) }
        }
        if let invite = open.lazy.compactMap({ ($0.page as? Invite)?.kept }).first, kept.hold(invite) { leftInvite = true }
        if leftInvite { keep(.invite, in: &written, &bytes) }
        leftInvite = false
        let focus = open[open.count - 1].page.takeFocus()
        let wakeAt = open.compactMap { $0.page.nextChange(after: now) }.min().map(Self.milliseconds)
        return try Packet(json: JSONEncoder().encode(Reply(tree: tree(now: now), jobs: written.isEmpty ? nil : written, wakeAt: wakeAt,
                                                         errandsDone: done.isEmpty ? nil : done, focus: focus, canBack: open.count > 1)), bytes: bytes)
    }

    private mutating func ask(_ job: Job, for page: Int, in written: inout [Job.Written], _ bytes: inout [Data]) {
        jobs += 1
        let id = "job-\(jobs)"
        working[id] = (job, page)
        written.append(Job(id: id, work: job.work).written(bytes: &bytes))
    }

    // MARK: What outlives the app

    private mutating func keep(_ name: Kept.Name, in written: inout [Job.Written], _ bytes: inout [Data]) {
        jobs += 1
        let id = "job-\(jobs)"
        written.append(Job(id: id, work: kept.work(for: name, id: id)).written(bytes: &bytes))
    }

    /// Somebody is signed in, also when the device can't keep it. They go back to what asked them to sign in.
    private mutating func letIn(now: Date) {
        open.removeAll { $0.page is SignIn }
        for place in open.indices { open[place].begun = false }
        if open.isEmpty { start("toilet", now: now) }
        openKeptInvite(now: now)
    }

    /// Opens the invite that still wants an answer, unless it's open.
    private mutating func openKeptInvite(now: Date) {
        guard kept.invite != .nothing, !open.contains(where: { ($0.page as? Invite)?.kept != nil }) else { return }
        guard let page = page("invite", kept.invite, now) else { return }
        // A sign-in opened by a link stays on top, and the invite is there once they're in.
        open.insert(page, at: open.last?.page is SignIn ? open.count - 1 : open.count)
    }

    /// Opens an invite link over what's there, which stays as it was. No code means no pal is behind it.
    private mutating func invite(_ code: String?, now: Date) {
        // Your own link leaves a pal's invite where it is.
        let isOwn = code != nil && code == kept.session.own
        let given = Value.fields(isOwn ? ["own": .flag(true)] : code.map { ["code": .text($0)] } ?? ["dead": .flag(true)])
        open.removeAll { opened in (opened.page as? Invite).map { $0.kept == nil || !isOwn && $0.kept != given } ?? false }
        // The same link again changes nothing, such as when they're halfway through signing up for it.
        guard isOwn || !open.contains(where: { $0.page is Invite }) else { return }
        if let page = page("invite", given, now) { open.append(page) }
    }

    // MARK: Pages

    /// Opens a page with nothing under it. A name that is no page's changes nothing.
    private mutating func start(_ name: String, now: Date) {
        if raiseSignIn(name) { return }
        if let next = page(name, .nothing, now) { open = [next] }
    }

    /// Brings a sign-in that's under something back to the top, with what was typed in it and the code it sent.
    private mutating func raiseSignIn(_ name: String) -> Bool {
        guard name == "signin", let place = open.firstIndex(where: { $0.page is SignIn }) else { return false }
        open.append(open.remove(at: place))
        return true
    }

    private mutating func page(_ name: String, _ given: Value, _ now: Date) -> Opened? {
        guard let page = Pages.open(name, given: given, now: now) else { return nil }
        opened += 1
        return Opened(number: opened, name: name, page: page)
    }

    private mutating func go(_ go: Go, from place: Int, now: Date) {
        switch go {
        case .to(let name, let given): if let next = page(name, given, now) { open = open.prefix(place) + [next] }
        case .open(let name, let given):
            if raiseSignIn(name) { return }
            if let next = page(name, given, now) { open.append(next) }
        case .back(let said):
            guard place > 0 else { return }
            let left = open[place].name
            // Leaving an invite is a no.
            if (open[place].page as? Invite)?.kept != nil, kept.hold(.nothing) { leftInvite = true }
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
