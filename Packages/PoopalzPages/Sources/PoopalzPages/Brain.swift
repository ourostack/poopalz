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
        /// The version of these shapes. 3 adds the device's time-zone rules and first day of the week.
        var v: Int?
        var type: String
        /// Milliseconds since 1970.
        var now: Double
        var id: String?
        var event: String?
        var value: Value?
        var link: String?
        /// What changed on the device, in a `device` message.
        var change: String?
        /// What the device is like as the app starts.
        var device: Device?
        /// How a job ended. Bytes are places in the packet's list, and only the job says which kind of value this is.
        var result: Result?
        /// What the app does now, in a `life` message.
        var state: String?

        struct Device: Decodable {
            /// Only said on a phone that folds.
            var foldedShut: Bool?
        }

        struct Result: Decodable {
            var value: Value?
            var error: String?
        }
    }

    private struct Reply: Encodable {
        var v: Int
        var tree: Node
        var jobs: [Job.Written]?
        var wakeAt: Int64?
        var focus: String?
        /// Words for a screen reader.
        var say: String?
        /// Whether the system's back is ours: there is a page to go back to.
        var canBack: Bool
        var errandsDone: [String]?
    }

    private struct Opened {
        /// Its place in the order pages were opened in, so an answer never reaches another one of the same name.
        var number: Int
        var name: String
        var page: any Page
    }

    /// The page on the screen, last, over the ones it goes back to.
    private var open: [Opened] = []
    private var opened = 0
    /// What the host is doing for us, for which page, and what that page calls it. A host does each id once, so ids go on
    /// for as long as this lives.
    private var working: [String: (job: Job, page: Int)] = [:]
    private var jobs = 0
    /// Here rather than in a page, as a link closes every page with a time still on its way.
    private var times = NewTimes()
    /// The frame that was last seen open, so whoever comes with a new one gets theirs sent.
    private var framed = 0
    /// Those a page dealt with in this message, also when it closed by doing so.
    private var errandsDone: [String] = []
    /// One that came while somebody's things were being erased, which a new page would have stopped halfway. It opens after.
    private var held: URL?
    private var isFoldedShut = false
    private var isErasing: Bool { (open.last?.page as? Leaving)?.isErasing == true }
    private var counts = Counts()
    /// Pages are numbered from 1, and 0 is for pals' new times.
    private static let forCounts = -1

    private let find: @Sendable (String, Value, Date) -> (any Page)?

    public init() { self.init { Pages.open($0, given: $1, now: $2) } }

    /// With pages of its own, for a test.
    init(find: @escaping @Sendable (String, Value, Date) -> (any Page)?) { self.find = find }

    /// For a page that asks the host for nothing.
    public mutating func reply(to message: Data) throws -> Data { try reply(to: Packet(json: message)).json }

    public mutating func reply(to packet: Packet) throws -> Packet {
        let message = try JSONDecoder().decode(Message.self, from: packet.json)
        let now = Date(timeIntervalSince1970: message.now / 1000)
        let newest = opened
        var bytes: [Data] = []
        var written: [Job.Written] = []
        if message.type == "start" {
            (open, working, held, times, framed) = ([], [:], nil, NewTimes(), 0)
            counts.started(now: now)
            isFoldedShut = message.device?.foldedShut ?? false
        }
        let isFolding = message.type == "device" && message.change == "foldedShut"
        if isFolding {
            isFoldedShut = message.value == .flag(true)
            for at in open.indices { open[at].page.isFoldedShut = isFoldedShut }
        }
        if message.type == "life" { if message.state == "foreground" { counts.cameUp(now: now) } else { counts.wentAway(now: now) } }
        // A link's path names the page it opens, whether it started the app or came later. One that is open already stays as
        // it is, with what was typed in it.
        var link = (message.type == "device" && message.change == "link" ? message.value?.text : message.link).flatMap { URL(string: $0) }
        if isErasing, let late = link { (held, link) = (late, nil) }
        follow(link, now: now)
        if open.isEmpty { start(Pages.first, now: now) }

        var job: Job?, counting: Job.Work?
        var at = open.count - 1
        switch (message.type, message.id) {
        case ("event", "back"?) where message.event == "press": go(.back(), from: at, &written, &bytes, now: now)
        // The phone's own back leaves the app when there's no page to go back to.
        case ("device", _) where message.change == "back" && open.count > 1: go(.back(), from: at, &written, &bytes, now: now)
        case ("event", let id?):
            job = open[at].page.hear(Event(id: id, name: message.event ?? "", value: message.value ?? .nothing), now: now)
        case ("answer", let id?):
            // The page that asked may be under another by now, or gone.
            guard let asked = working.removeValue(forKey: id) else { break }
            let ended = outcome(of: asked.job.work, message.result, packet.bytes)
            if asked.job.work == .save(setting: SavedAccount.onboarded, .flag(true)), case .value = ended { counts.cameIn(now: now) }
            if asked.page == Self.forCounts {
                counting = counts.answer(ended, now: now)
            } else if asked.page == 0 {
                ask(times.answer(asked.job.id, ended), for: 0, &written, &bytes)
            } else if let place = open.firstIndex(where: { $0.number == asked.page }) {
                at = place
                job = open[at].page.answer(asked.job.id, ended, now: now)
            }
        default: break
        }

        if at < open.count { settle(job, at, &written, &bytes, now: now) }
        if !isErasing, let late = held {
            (link, held) = (late, nil)
            follow(late, now: now)
        }
        let top = open.count - 1
        open[top].page.passed(now: now)
        if let go = open[top].page.takeGo() { self.go(go, from: top, &written, &bytes, now: now) }
        // A link that named no page leaves the one that's open as it was.
        let reached = link.map { Self.name(in: $0) }.map { Frame.Tab(page: $0) != nil || $0 == open[open.count - 1].name } ?? false
        var shown = newest, said = reached ? Self.said(by: link) : .nothing
        if reached { shown = min(shown, open[open.count - 1].number - 1) }
        if message.state == "foreground" {
            // Everything on the screen: the sheets, and the page they're over.
            let under = open.lastIndex { $0.page.page(now: now).component != "Screen.Sheet" } ?? 0
            for number in open[under...].map(\.number) {
                guard let place = open.firstIndex(where: { $0.number == number }) else { continue }
                settle(open[place].page.hear(Event(id: open[place].name, name: "shown"), now: now), place, &written, &bytes, now: now)
            }
        }
        func showNew() {
            while let top = open.last, top.number > shown {
                shown = top.number
                at = open.count - 1
                settle(open[at].page.hear(Event(id: top.name, name: "shown", value: said), now: now), at, &written, &bytes, now: now)
                said = .nothing
            }
        }
        showNew()
        switch (message.type, message.id) {
        case ("wake", _): tell("due", &written, &bytes, now: now)
        case ("life", _) where message.state == "foreground", ("device", _) where message.change == "network" && message.value == "online": tell("again", &written, &bytes, now: now)
        case ("device", _) where isFolding: tell("folded", &written, &bytes, now: now)
        case ("errand", let id?): tell("errand", id: id, saying: message.value ?? .nothing, &written, &bytes, now: now)
        default: break
        }
        // A tab that a page sent you to hears that it's showing, as a page does.
        while let at = open.lastIndex(where: { ($0.page as? Frame)?.isUntold == true }) {
            settle(open[at].page.hear(Event(id: open[at].name, name: "shown"), now: now), at, &written, &bytes, now: now)
        }
        pass(&written, &bytes, now: now)
        // What one heard may have opened another.
        showNew()
        sendTimes(&written, &bytes)
        for at in open.indices { errandsDone += open[at].page.takeErrandsDone() }
        if let work = counting ?? counts.next() { ask(Job(id: "counts", work: work), for: Self.forCounts, &written, &bytes) }
        defer { errandsDone = [] }
        let focus = open[open.count - 1].page.takeFocus(), say = open[open.count - 1].page.takeSay()
        let wakeAt = open.flatMap { [$0.page.nextChange(after: now), $0.page.nextWork(after: now).map { max($0, now.addingTimeInterval(1)) }] }.compactMap { $0 }.min().map(Self.milliseconds)
        // A host takes only its own version, and Apple's is at 3 before Android's and the web's. No page reads what 3 adds.
        return try Packet(json: JSONEncoder().encode(Reply(v: message.v == 3 ? 3 : 2, tree: tree(now: now), jobs: written.isEmpty ? nil : written, wakeAt: wakeAt, focus: focus, say: say, canBack: open.count > 1, errandsDone: errandsDone.isEmpty ? nil : errandsDone)), bytes: bytes)
    }

    /// Hands the host what a page asks for, and goes where it sends the person.
    private mutating func settle(_ job: Job?, _ place: Int, _ written: inout [Job.Written], _ bytes: inout [Data], now: Date) {
        if case .ask("setting-write", .fields(let setting), _)? = job?.work, setting["key"] == .text(Settings.offKey), setting["value"] == .flag(true) { counts.turnedOff() }
        ask(job, for: open[place].number, &written, &bytes)
        counts.add(open[place].page.takeCounts())
        errandsDone += open[place].page.takeErrandsDone()
        if let go = open[place].page.takeGo() { self.go(go, from: place, &written, &bytes, now: now) }
    }

    /// Hands the host a job, for the page with this number. 0 is for pals' new times.
    private mutating func ask(_ job: Job?, for page: Int, _ written: inout [Job.Written], _ bytes: inout [Data]) {
        guard let job else { return }
        jobs += 1
        let id = "job-\(jobs)"
        working[id] = (job, page)
        written.append(Job(id: id, work: job.work).written(bytes: &bytes))
    }

    /// Nothing starts until somebody is past first run, or while their things are being erased.
    private mutating func sendTimes(_ written: inout [Job.Written], _ bytes: inout [Data]) {
        if isErasing { return times.stop() }
        if let frame = open.last(where: { ($0.page as? Frame)?.isPastFirstRun == true }), frame.number != framed {
            framed = frame.number
            times.goThrough()
        }
        if framed > 0 { ask(times.takeJob(), for: 0, &written, &bytes) }
    }

    private struct Teller: Equatable { var number: Int, tab: Frame.Tab? = nil }

    /// Has every open page hear something that isn't about what's on the screen, but for the one it came from.
    private mutating func tell(_ name: String, id: String? = nil, saying value: Value = .nothing, except teller: Teller? = nil, _ written: inout [Job.Written], _ bytes: inout [Data], now: Date) {
        times.hear(Event(id: id ?? "", name: name, value: value))
        for number in open.map(\.number) where Teller(number: number) != teller {
            func place() -> Int? { open.firstIndex { $0.number == number } }
            guard let at = place() else { continue }
            guard var frame = open[at].page as? Frame else {
                settle(open[at].page.hear(Event(id: id ?? open[at].name, name: name, value: value), now: now), at, &written, &bytes, now: now)
                continue
            }
            for tab in Frame.Tab.allCases where Teller(number: number, tab: tab) != teller {
                let job = frame.tell(tab, Event(id: id ?? tab.page, name: name, value: value), now: now)
                open[at].page = frame
                settle(job, at, &written, &bytes, now: now)
                guard place() == at, let same = open[at].page as? Frame else { break }
                frame = same
            }
        }
    }

    /// Passes on what pages have to say to each other. One can answer another's, but never for ever.
    private mutating func pass(_ written: inout [Job.Written], _ bytes: inout [Data], now: Date) {
        for _ in 0..<8 {
            var said: (by: Teller, name: String, news: Value)?
            for at in open.indices where said == nil {
                guard var frame = open[at].page as? Frame else {
                    said = open[at].page.takeNews().map { (Teller(number: open[at].number), open[at].name, $0) }
                    continue
                }
                for tab in Frame.Tab.allCases where said == nil { said = frame.takeNews(of: tab).map { (Teller(number: open[at].number, tab: tab), tab.page, $0) } }
                open[at].page = frame
            }
            guard let said else { return }
            tell("news", id: said.name, saying: said.news, except: said.by, &written, &bytes, now: now)
        }
    }

    private static func name(in link: URL) -> String { String(link.path.dropFirst()) }

    private mutating func follow(_ link: URL?, now: Date) {
        guard let asked = link.map(Self.name) else { return }
        if let tab = Frame.Tab(page: asked) { choose(tab, under: open.count, now: now) } else if asked != open.last?.name ?? "" { start(asked, now: now) }
    }

    /// What a link says after its `?`, each by its name.
    private static func said(by link: URL?) -> Value {
        let items = link.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        return items.isEmpty ? .nothing : .fields(Dictionary(items.map { ($0.name, .text($0.value ?? "")) }) { $1 })
    }

    /// Opens a page with nothing under it. A name that is no page's changes nothing.
    private mutating func start(_ name: String, given: Value = .nothing, now: Date) {
        if let next = page(name, given, now) { open = [next] }
    }

    private mutating func page(_ name: String, _ given: Value, _ now: Date) -> Opened? {
        guard var page = find(name, given, now) else { return nil }
        page.isFoldedShut = isFoldedShut
        opened += 1
        return Opened(number: opened, name: name, page: page)
    }

    /// A tab's page is only seen in the frame. The one under `place` is used, as it was left, and what was over it closes.
    private mutating func choose(_ tab: Frame.Tab, given: Value = .nothing, under place: Int, now: Date) {
        if let at = open.prefix(place).lastIndex(where: { $0.page is Frame }) {
            open.removeSubrange((at + 1)...)
        } else {
            start("frame", given: .fields(["tab": .text(tab.rawValue)]), now: now)
        }
        guard let top = open.indices.last, var frame = open[top].page as? Frame else { return }
        frame.choose(tab, given: given, now: now)
        open[top].page = frame
    }

    private mutating func go(_ go: Go, from place: Int, _ written: inout [Job.Written], _ bytes: inout [Data], now: Date) {
        switch go {
        case .to(let name, let given), .open(let name, let given):
            if let tab = Frame.Tab(page: name) { return choose(tab, given: given, under: place, now: now) }
        case .start(let name, let given):
            if let tab = Frame.Tab(page: name) { return choose(tab, given: given, under: 0, now: now) }
        case .back: break
        }
        switch go {
        case .to(let name, let given): if let next = page(name, given, now) { open = open.prefix(place) + [next] }
        case .open(let name, let given): if let next = page(name, given, now) { open.append(next) }
        case .start(let name, let given): start(name, given: given, now: now)
        case .back(let said):
            // A link opened this page, so its own way back is to the page the app starts with.
            guard place > 0 else {
                if open[0].name != Pages.first { start(Pages.first, now: now) }
                return
            }
            let left = open[place].name
            open.removeSubrange(place...)
            settle(open[place - 1].page.hear(Event(id: left, name: "returned", value: said), now: now), place - 1, &written, &bytes, now: now)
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
        guard let result, result.error == nil else { return .failed(result?.error ?? "refused") }
        // A save that worked answers with null, which decodes as no value.
        let value = result.value ?? .nothing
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
