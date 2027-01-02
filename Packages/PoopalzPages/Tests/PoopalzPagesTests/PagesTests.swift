import Foundation
import Testing
@testable import PoopalzPages

@Suite struct PagesTests {
    /// Each page draws with ids of its own, and asks to be woken only later.
    @Test(arguments: Pages.names) func aPageDraws(name: String) throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let page = try #require(Pages.open(name, now: now))
        func ids(_ node: Node) -> [String] { [node.id] + node.children.flatMap(ids) }
        let all = ids(page.page(now: now))
        #expect(Set(all).count == all.count)
        if let next = page.nextChange(after: now) { #expect(next > now) }
    }

    /// A host opens no page whose answer isn't in its own version, and the three kits move up at different times.
    @Test(arguments: [(2, #""Europe/Oslo""#), (3, #"{"name":"Europe/Oslo","from":0,"until":1,"offsetSeconds":3600,"transitions":[]}"#)])
    func aHostIsAnsweredInItsOwnVersion(version: Int, zone: String) throws {
        struct Reply: Decodable { var v: Int }
        var brain = Brain()
        for message in [#""type":"start","device":{"timeZone":\#(zone)}"#, #""type":"device","change":"timeZone","value":\#(zone)"#] {
            let reply = try brain.reply(to: Data(#"{"v":\#(version),"now":0,\#(message)}"#.utf8))
            #expect(try JSONDecoder().decode(Reply.self, from: reply).v == version)
        }
    }

    @Test func aLinkOpensAPageWheneverItComes() throws {
        #expect(try drawn(start(at: "https://app.poopalz.com/signin")) == ["signin"])
        #expect(try drawn(start(), later("poopalz-pages://open/signin"), wake) == ["frame", "signin", "signin"])
        #expect(try drawn(start(at: "https://app.poopalz.com/nowhere")) == ["frame"])
        #expect(try drawn(start(), #"{"type":"device","now":0,"change":"textScale","value":1.5}"#) == ["frame", "frame"])
    }

    @Test(arguments: ["https://app.poopalz.com/signin", "https://app.poopalz.com/nowhere", "https://app.poopalz.com/"])
    func aLinkInTheMiddleOfSigningInKeepsWhatYouTyped(link: String) throws {
        var brain = Brain()
        func page(_ message: String) throws -> String { String(decoding: try brain.reply(to: Data(message.utf8)), as: UTF8.self) }
        _ = try page(start(at: "https://app.poopalz.com/signin"))
        #expect(try page(#"{"type":"event","now":0,"event":"change","id":"signin-address","value":{"text":"sam@example.com","edit":1}}"#).contains("sam@example.com"))
        #expect(try page(later(link)).contains("sam@example.com"))
    }

    @Test func aSheetGoesInThePageItIsOver() {
        let sheet = Node("Screen.Sheet", "sheet"), page = Node("Screen.Page", "page", [:], [Node("Text", "words")])
        #expect(page.holding([sheet]).children.map(\.id) == ["words", "sheet"])
        #expect(page.holding([]) == page)
        let tabs = Node("Screen.TabView", "tabs", [:], [Node("Screen.Tab", "feed"), Node("Screen.Tab", "me", [:], [page]), Node("Screen.Tab", "pals")])
        let over = tabs.holding([sheet])
        #expect(over.children.map(\.id) == ["feed", "me", "pals"])
        #expect(over.children[1].children[0].children.map(\.id) == ["words", "sheet"])
    }

    @Test func aPageALinkOpenedGoesBackToTheFirst() throws {
        let press = #"{"type":"event","now":0,"event":"press","id":"back"}"#, back = #"{"type":"device","now":0,"change":"back"}"#
        #expect(try drawn(start(at: "poopalz-pages://open/settings"), back, press, press) == ["settings", "settings", "frame", "frame"])
    }

    /// The loo says it aloud and closes by itself, whether the host wakes it in time or something else comes first.
    @Test(arguments: [#"{"type":"wake","now":6500}"#, #"{"type":"device","now":9000,"change":"textScale","value":1.5}"#])
    func aPageSpeaksAndActsWhenItsTimeComes(next: String) throws {
        struct Reply: Decodable { struct Tree: Decodable { var id: String }; var tree: Tree; var say: String?; var wakeAt: Int? }
        var brain = Brain()
        func tell(_ message: String) throws -> Reply { try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(message.utf8))) }
        #expect(try tell(start(at: "https://app.poopalz.com/loo")).say == "Dropped. Sent to 2 pals.")
        #expect(try tell(wake).say == nil)
        let flushed = try tell(#"{"type":"event","now":5000,"event":"press","id":"loo-flush"}"#)
        #expect(flushed.tree.id == "loo" && flushed.say == "Flushed!" && flushed.wakeAt == 6400)
        #expect(try tell(next).tree.id == "frame")
    }

    /// A host does a job's id only once, so signing in again after leaving halfway has to use new ones.
    @Test func noJobHasAnIdTwice() throws {
        struct Reply: Decodable { struct Job: Decodable { var id: String }; var jobs: [Job]? }
        var brain = Brain()
        func jobs(_ message: String) throws -> [String] { try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(message.utf8))).jobs?.map(\.id) ?? [] }
        func send() throws -> [String] {
            _ = try jobs(#"{"type":"event","now":0,"event":"change","id":"signin-address","value":{"text":"sam@example.com","edit":1}}"#)
            return try jobs(#"{"type":"event","now":0,"event":"press","id":"signin-send"}"#)
        }
        _ = try jobs(start(at: "https://app.poopalz.com/signin"))
        let first = try send()
        _ = try jobs(later("https://app.poopalz.com/me"))
        _ = try jobs(later("https://app.poopalz.com/signin"))
        let again = try send()
        #expect(first.count == 1 && again.count == 1 && first != again)
    }

    /// What a page hears as it's shown goes to the right one, each time. `Spy` writes down what it heard.
    @Test func aPageHearsWhenItsShown() throws {
        var brain = Brain { name, given, _ in Spy(name: name, given: given) }
        func heard(_ message: String) throws -> [String] {
            struct Reply: Decodable { struct Job: Decodable { var kind: String }; var jobs: [Job]? }
            return try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(message.utf8))).jobs?.map(\.kind) ?? []
        }
        #expect(try heard(start(at: "poopalz-pages://open/a?ran=worked&x=%26")).first == "a shown ran=worked x=&")
        #expect(try heard(wake) == [])
        #expect(try heard(#"{"type":"life","now":0,"state":"foreground"}"#) == ["a shown"])
        #expect(try heard(#"{"type":"life","now":0,"state":"background"}"#) == [])
        #expect(try heard(later("poopalz-pages://open/a?ran=failed")) == ["a shown ran=failed"])
        #expect(try heard(later("poopalz-pages://open/b?c=1")) == ["b shown c=1"])
        // The page that was pressed asks first, then the one it opens, and that one only hears of its own coming.
        #expect(try heard(#"{"type":"event","now":0,"event":"open","id":"c"}"#) == ["b open", "c shown"])
        #expect(try heard(#"{"type":"event","now":0,"event":"press","id":"back"}"#) == ["b returned"])
        // Under a sheet a page is still on the screen.
        #expect(try heard(#"{"type":"event","now":0,"event":"open","id":"sheet"}"#) == ["b open", "sheet shown"])
        #expect(try heard(#"{"type":"life","now":0,"state":"foreground"}"#) == ["b shown", "sheet shown"])
        #expect(try heard(later("poopalz-pages://open/nowhere?c=1")) == [])
    }

    /// Signing out starts again: neither the phone's back nor a button reaches what was open.
    @Test(arguments: [("x", ["x"]), ("drop", ["frame"]), ("nowhere", ["a", "b"])])
    func aPageCanStartAgainWithNothingUnderIt(name: String, left: [String]) throws {
        struct Reply: Decodable { struct Tree: Decodable { var id: String }; var tree: Tree; var canBack: Bool }
        var brain = Brain { name, given, now in if name == "frame" { Frame(given: given, now: now) } else { Spy(name: name, given: given) } }
        func tell(_ message: String) throws -> Reply { try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(message.utf8))) }
        _ = try tell(start(at: "poopalz-pages://open/a"))
        _ = try tell(#"{"type":"event","now":0,"event":"open","id":"b"}"#)
        let started = try tell(#"{"type":"event","now":0,"event":"start","id":"\#(name)"}"#)
        #expect(started.tree.id == left.last && started.canBack == (left.count > 1))
    }

    /// Sending goes on under another page and behind another tab, so those hear of it too, and what one page knows the others can.
    @Test func everyOpenPageHearsWhatItsWorkNeeds() throws {
        struct Reply: Decodable { struct Job: Decodable { var kind: String }; var jobs: [Job]?; var wakeAt: Int?; var errandsDone: [String]? }
        var brain = Brain { name, given, now in
            if name == "frame" { Frame(given: given, now: now) { name, _, _ in Worker(name: name) } } else { Worker(name: name) }
        }
        func tell(_ message: String) throws -> Reply { try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(message.utf8))) }
        func heard(_ message: String) throws -> [String] { try tell(message).jobs?.map(\.kind) ?? [] }
        _ = try tell(start(at: "poopalz-pages://open/drop"))
        _ = try tell(#"{"type":"event","now":0,"event":"press","id":"frame-pals"}"#)
        _ = try tell(#"{"type":"event","now":0,"event":"open","id":"a"}"#)
        #expect(try heard(#"{"type":"device","now":0,"change":"network","value":"online"}"#) == ["drop again drop", "pals again pals", "a again a"])
        #expect(try heard(#"{"type":"device","now":0,"change":"network","value":"offline"}"#) == [])
        #expect(try heard(#"{"type":"life","now":0,"state":"foreground"}"#) == ["drop again drop", "pals again pals", "a again a"])
        #expect(try heard(wake) == ["drop due drop", "pals due pals", "a due a"])
        // The one that tells it knows it already, and so does nobody who isn't open.
        #expect(try heard(#"{"type":"event","now":0,"event":"tell","id":"b"}"#) == ["drop news a", "pals news a"])
        let errand = try tell(#"{"type":"errand","now":0,"id":"e1","value":{"sentAsleep":{}}}"#)
        #expect(errand.jobs?.map(\.kind) == ["drop errand e1", "pals errand e1", "a errand e1"] && errand.errandsDone == ["e1"])
        #expect(errand.wakeAt == 60_000)
        // What's overdue is asked about again in a moment, never at once.
        let after = try tell(#"{"type":"wake","now":60000}"#)
        #expect(after.errandsDone == nil && after.wakeAt == 61_000)
        // A tab hears the next one, as do the pages over it.
        _ = try tell(#"{"type":"event","now":0,"event":"press","id":"back"}"#)
        #expect(try heard(#"{"type":"event","now":0,"event":"tell","id":"b"}"#) == ["drop news pals"])
    }

    /// Only Drop does the errands and has work for later.
    private struct Worker: Page {
        var name: String
        var go: Go?
        var news: Value?
        var done: [String] = []

        mutating func hear(_ event: Event, now: Date) -> Job? {
            if event.name == "open" { go = .open(event.id) }
            if event.name == "tell" { news = "told" }
            if event.name == "errand", name == "drop" { done.append(event.id) }
            return ["again", "due", "news", "errand"].contains(event.name) ? Job(id: "1", work: .ask(kind: "\(name) \(event.name) \(event.id)", input: .nothing)) : nil
        }

        mutating func takeGo() -> Go? {
            defer { go = nil }
            return go
        }
        mutating func takeNews() -> Value? {
            defer { news = nil }
            return news
        }
        mutating func takeErrandsDone() -> [String] {
            defer { done = [] }
            return done
        }

        func nextWork(after now: Date) -> Date? { name == "drop" ? Date(timeIntervalSince1970: 60) : nil }
        func page(now: Date) -> Node { Node("Stack", name) }
    }

    private struct Spy: Page {
        var name: String
        var go: Go?

        init?(name: String, given: Value) {
            if name == "nowhere" { return nil }
            self.name = name
        }

        mutating func hear(_ event: Event, now: Date) -> Job? {
            // What every open page hears is `Worker`'s.
            if ["again", "due"].contains(event.name) { return nil }
            if event.name == "open" { go = .open(event.id) }
            if event.name == "start" { go = .start(event.id) }
            let said = if case .fields(let fields) = event.value { fields.sorted { $0.key < $1.key }.map { " \($0.key)=\($0.value.text ?? "")" }.joined() } else { "" }
            return Job(id: "1", work: .ask(kind: "\(name) \(event.name)\(said)", input: .nothing))
        }

        mutating func takeGo() -> Go? {
            defer { go = nil }
            return go
        }

        func page(now: Date) -> Node { Node(name == "sheet" ? "Screen.Sheet" : "Stack", name) }
    }

    @Test func whatAPartSaysReachesThePageWhole() throws {
        let value = try JSONDecoder().decode(Value.self, from: Data(#"{"tab":"me","order":["b","a"],"on":true,"count":2,"none":null}"#.utf8))
        #expect(value["tab"]?.text == "me" && value["on"]?.flag == true && value["count"]?.number == 2 && value["none"] == .nothing)
        #expect(value["order"]?.list?.compactMap(\.text) == ["b", "a"])
        #expect(String(decoding: try JSONEncoder().encode(Value.fields(["count": .number(2)])), as: UTF8.self) == #"{"count":2}"#)
    }

    @Test func aPartIsGivenAListAsAList() throws {
        let row = Node("Screen.Item", "row", ["actions": ["react", "more"]])
        #expect(String(decoding: try JSONEncoder().encode(row), as: UTF8.self).contains(#""actions":["react","more"]"#))
    }

    @Test func aPageCanAskForAnyJob() throws {
        let job = Job(id: "1", work: .ask(kind: "save", input: .fields(["file": "log", "bytes": .number(0)]), bytes: [Data([7])]))
        var bytes: [Data] = []
        let written = job.written(bytes: &bytes)
        #expect(written.kind == "save" && written.input["file"]?.text == "log" && bytes == [Data([7])])
        // The next ones in the same reply name theirs after it.
        #expect(job.written(bytes: &bytes).input["bytes"]?.number == 1)
        #expect(Job(id: "2", work: .post(path: "/", body: Data([8]))).written(bytes: &bytes).input["body"]?.number == 2)
        #expect(bytes == [Data([7]), Data([7]), Data([8])])
    }

    private let wake = #"{"type":"wake","now":0}"#
    private func start(at link: String? = nil) -> String { #"{"type":"start","now":0\#(link.map { #","link":"\#($0)""# } ?? "")}"# }
    private func later(_ link: String) -> String { #"{"type":"device","now":0,"change":"link","value":"\#(link)"}"# }

    private func drawn(_ messages: String...) throws -> [String] {
        struct Reply: Decodable { struct Tree: Decodable { var id: String }; var tree: Tree }
        var brain = Brain()
        return try messages.map { try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data($0.utf8))).tree.id }
    }
}
