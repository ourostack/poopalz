import Foundation
import Testing
@testable import PoopalzPages

struct FrameTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Nothing is kept from first run, unless a test says so.
    private func frame(_ given: Value = .nothing, offer: Outcome? = .failed("missing")) -> Frame {
        var frame = Frame(given: given, now: now) { name, given, _ in Spy(name: name, given: given.text ?? "") }
        guard given == .nothing else { return frame }
        let asked = frame.hear(Event(id: "frame", name: "shown"), now: now)
        if let offer {
            _ = frame.answer(asked?.id ?? "", offer, now: now)
            _ = frame.answer("frame-account", .value(FakeHost.sam["poopalz.account"] ?? .nothing, bytes: []), now: now)
            _ = frame.answer("frame-welcomed", .value(.flag(true), bytes: []), now: now)
        }
        return frame
    }

    private func press(_ id: String) -> Event { Event(id: id, name: "press") }

    /// What the page that's showing has heard.
    private func heard(_ frame: Frame) -> String {
        guard case .text(let heard)? = frame.page(now: now).children.last?.props["heard"] else { return "" }
        return heard
    }

    @Test func aTabStaysAsYouLeftItAndHearsEachTimeItShows() {
        var frame = frame()
        #expect(heard(frame) == "drop: shown")
        _ = frame.hear(press("one"), now: now)
        _ = frame.hear(press("frame-pals"), now: now)
        #expect(heard(frame) == "pals: shown")
        #expect(frame.takeSay() == "Pals")
        #expect(frame.takeSay() == nil)
        // The one you're on already does nothing.
        #expect(frame.hear(press("frame-pals"), now: now) == nil)
        #expect(heard(frame) == "pals: shown")
        _ = frame.hear(press("frame-drop"), now: now)
        #expect(heard(frame) == "drop: shown one shown")
    }

    /// On the real pages, because the kits refuse a tree with a second title in it.
    @Test(arguments: Frame.Tab.allCases) func theBarHasTheOnlyTitle(tab: Frame.Tab) throws {
        func titles(_ node: Node) -> Int { (node.component == "Heading" && node.props["level"] == 1 ? 1 : 0) + node.children.map(titles).reduce(0, +) }
        let given = Value.fields(["tab": .text(tab.rawValue)])
        func drawn(_ kit: Frame.Kit) -> Node { Frame(given: given, now: now, kit: kit) { Pages.open($0, given: $1, now: $2) }.page(now: now) }

        let web = drawn(.bar)
        #expect(web.component == "Screen.Page")
        #expect(web.props["title"] == .text(tab.title))
        #expect(web.children.count == 2)
        #expect(titles(web) == 0)

        let android = drawn(.barAndTabs)
        #expect(android.component == "Screen.TabView")
        #expect(android.children.filter { !$0.children.isEmpty }.map(\.id) == [tab.id])
        let page = try #require(android.children.flatMap(\.children).first)
        #expect(page.component == "Screen.Page")
        #expect(page.props["title"] == .text(tab.title))
        #expect(!page.children.isEmpty)
        #expect(titles(android) == 0)
    }

    @Test(arguments: [nil, false, true]) func aPageSaysWhetherItCanBePulledDown(isRefreshing: Bool?) {
        let frame = Frame(given: .fields(["tab": "pals"]), now: now, kit: .bar) { name, _, _ in Spy(name: name, given: "", isRefreshing: isRefreshing) }
        let page = frame.page(now: now)
        #expect(page.props["refreshable"] == isRefreshing.map { _ in true })
        #expect(page.props["refreshing"] == isRefreshing.map(Prop.flag))
    }

    @Test func thePlatformsOwnTabsChooseATab() {
        var frame = Frame(given: .fields(["tab": "drop"]), now: now, kit: .barAndTabs) { name, _, _ in Spy(name: name, given: "") }
        func select(_ tab: Value) -> Event { Event(id: "frame", name: "select", value: .fields(["tab": tab])) }
        _ = frame.hear(select("frame-me"), now: now)
        #expect(frame.tab == .me)
        #expect(frame.page(now: now).props["current"] == "frame-me")
        // The platform has said it already.
        #expect(frame.takeSay() == nil)
        #expect(frame.hear(select("frame-me"), now: now) == nil)
        _ = frame.hear(select("nowhere"), now: now)
        #expect(frame.tab == .me)
        // A tab's page may have tabs of its own.
        _ = frame.hear(Event(id: "other", name: "select", value: .fields(["tab": "frame-drop"])), now: now)
        #expect(frame.tab == .me)
    }

    @Test func whatHappensGoesToTheTabThatsShowing() {
        var frame = frame()
        _ = frame.hear(press("frame-feed"), now: now)
        _ = frame.hear(Event(id: "how", name: "returned"), now: now)
        #expect(heard(frame) == "toilet: shown returned")
        #expect(frame.takeGo() == nil)
        _ = frame.hear(press("open"), now: now)
        #expect(frame.takeGo() == .open("how"))
        #expect(frame.takeGo() == nil)
    }

    @Test func anAnswerReachesTheTabThatAsked() {
        var frame = frame()
        let asked = frame.hear(press("ask"), now: now)
        _ = frame.hear(press("frame-me"), now: now)
        #expect(asked?.id == "drop/1/1/2")
        #expect(frame.answer("drop/1/1/2", .failed("offline"), now: now) == nil)
        #expect(heard(frame) == "me: shown")
        _ = frame.hear(press("frame-drop"), now: now)
        #expect(heard(frame) == "drop: shown ask answer-1/2 shown")
    }

    @Test func aLinkPicksATab() {
        var frame = frame()
        let pals = Event(id: "frame", name: "shown", value: .fields(["tab": "pals"]))
        _ = frame.hear(pals, now: now)
        #expect(frame.tab == .pals)
        _ = frame.hear(Event(id: "frame", name: "shown"), now: now)
        #expect(frame.tab == .pals)
        #expect(heard(frame) == "pals: shown shown")
        _ = frame.hear(Event(id: "frame", name: "shown", value: .fields(["tab": "nowhere"])), now: now)
        #expect(frame.tab == .pals)
        #expect(self.frame(.fields(["tab": "me"])).tab == .me)
    }

    @Test func aTabThatSendsYouToAnotherKeepsTheFrame() throws {
        var app = App()
        #expect(try app.press("to-feed") == "toilet: shown")
        #expect(try app.press("to-pals-with") == "pals+felix: shown")
        #expect(try app.press("open-drop") == "drop: to-feed shown")
    }

    /// The tab that leaves asks for its own, and the one it sends you to loads at once.
    @Test func aTabThatAsksAsItLeavesLosesNeither() throws {
        var app = App()
        #expect(try app.press("ask-to-asker") == "me: shown")
        #expect(app.asked == 2)
    }

    @Test func aTabYouComeBackToCanSendYouToAnother() throws {
        var app = App()
        _ = try app.press("open-to-feed")
        #expect(try app.press("back") == "toilet: shown")
    }

    @Test(arguments: ["pals", "frame?tab=pals"]) func aLinkToATabOpensItInTheFrame(link: String) throws {
        var app = App()
        #expect(try app.tell(#"{"type":"start","now":0,"link":"poopalz-pages://open/\#(link)"}"#) == "pals: shown")
    }

    @Test func aLinkToATabKeepsWhatYouDidThereAndClosesWhatsOver() throws {
        var app = App()
        _ = try app.tell(#"{"type":"start","now":0}"#)
        _ = try app.press("one")
        _ = try app.press("open")
        #expect(try app.tell(#"{"type":"device","now":0,"change":"link","value":"poopalz-pages://open/drop?kind=stanky"}"#) == "drop: shown one open shown+stanky")
        #expect(!app.canBack)
    }

    /// As first run does when it's over, and a page over the frame that sends you to the wheel.
    @Test func aPageOutsideTheFrameSendsYouToATabInIt() throws {
        var app = App()
        #expect(try app.tell(#"{"type":"start","now":0,"link":"poopalz-pages://open/hello"}"#) == nil)
        #expect(try app.press("to-pals-with") == "pals+felix: shown")
        #expect(!app.canBack)
        _ = try app.press("open")
        #expect(try app.press("to-feed") == "toilet: shown")
        #expect(!app.canBack)
        #expect(try app.press("frame-pals") == "pals+felix: shown open shown")
    }

    @Test func anAnswerNeverReachesAPageThatTookItsPlace() {
        var frame = frame()
        _ = frame.hear(press("frame-pals"), now: now)
        let asked = frame.hear(press("ask"), now: now)
        _ = frame.hear(press("to-pals-with"), now: now)
        _ = frame.takeGo()
        _ = frame.hear(Event(id: "frame", name: "shown"), now: now)
        _ = frame.answer(asked?.id ?? "", .failed("offline"), now: now)
        #expect(heard(frame) == "pals+felix: shown")
    }

    /// The phone says who's here.
    private func signedIn(_ app: inout FakeHost) throws {
        for key in ["poopalz.account", "poopalz.onboarded"] {
            let value = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FakeHost.sam[key]), options: .fragmentsAllowed)
            #expect(app.words.isEmpty)
            try app.tell(["type": "answer", "id": try #require(app.job).id, "result": ["ok": true, "value": value]])
        }
    }

    @Test func poopingComesBeforeTheTabsUntilItsAnswered() throws {
        for way in ["press", "back", "link"] {
            var app = try FakeHost("", phoneAnswers: false)
            #expect(app.job?.kind == "setting-read" && app.words.isEmpty)
            try app.tell(["type": "answer", "id": try #require(app.job).id, "result": ["ok": true, "value": "beenToShortcuts"]])
            #expect(app.words.contains("Now let it run") && !app.words.contains("Feed"))
            switch way {
            case "press": try app.press("pooping-not-now")
            case "back": try app.tell(["type": "device", "change": "back"])
            default: try app.open("toilet")
            }
            #expect(app.words.contains("Feed") && app.last["canBack"] as? Bool == false)
            // Before anything the tab asks for, or closing the app now would show it again.
            #expect(app.job?.kind == "setting-delete", "after a \(way)")
        }
    }

    /// It can't turn up over the tabs some other day.
    @Test func poopingIsForgottenWhenSomethingElseShowsFirst() throws {
        var link = try FakeHost("pals", phoneAnswers: false), unread = try FakeHost("", phoneAnswers: false)
        #expect(link.words.contains("Feed"))
        #expect(link.job?.kind == "setting-delete")
        try unread.fail("timed-out")
        try signedIn(&unread)
        #expect(unread.words.contains("Feed"))
        #expect(unread.job?.kind == "setting-delete")
    }

    @Test func nobodyWithoutItIsAskedToForgetIt() throws {
        var app = try FakeHost("", phoneAnswers: false)
        try app.fail("missing")
        try signedIn(&app)
        #expect(app.words.contains("Feed"))
        #expect(app.job?.kind != "setting-delete")
    }

    /// Me asks for something as it shows.
    @Test func whatATabAsksForWaitsUntilTheOfferIsForgotten() {
        var frame = frame(.fields(["tab": "me"]))
        let shown = Event(id: "frame", name: "shown", value: .fields(["tab": "me", "kind": "stanky"]))
        #expect(frame.hear(shown, now: now)?.id == "frame-offer-forget")
        #expect(heard(frame) == "me: shown+stanky")
        // It still goes out when another tab shows before the phone has answered.
        #expect(frame.hear(press("frame-pals"), now: now) == nil)
        #expect(frame.answer("frame-offer-forget", .failed("refused"), now: now)?.id == "me/1/1/2")
        // It didn't work, so it's tried again with the next tab.
        #expect(frame.hear(press("frame-feed"), now: now)?.id == "frame-offer-forget")
        #expect(frame.answer("frame-offer-forget", .value(.nothing, bytes: []), now: now) == nil)
        #expect(heard(frame) == "toilet: shown")
        #expect(frame.hear(press("frame-pals"), now: now) == nil)
    }

    @Test func everyPageKnowsWhenADuoIsFoldedShut() throws {
        func start(_ device: String) -> String { #"{"type":"start","now":0,"link":"poopalz-pages://open/drop"\#(device)}"# }
        func folds(_ value: String) -> String { #"{"type":"device","now":0,"change":"foldedShut","value":\#(value)}"# }
        var app = App()
        #expect(try app.tell(start(#","device":{"foldedShut":true}"#)) == "drop: shown-shut")
        // A tab opened later knows it too.
        #expect(try app.press("frame-feed") == "toilet: shown-shut")
        #expect(try app.tell(folds("false")) == "toilet: shown-shut folded")
        #expect(try app.press("frame-drop") == "drop: shown-shut folded shown")
        #expect(try app.tell(folds("true")) == "drop: shown-shut folded shown folded-shut")
        // No other device says so, and the last start's answer is gone.
        for device in ["", #","device":{}"#, #","device":{"foldedShut":false}"#] { #expect(try app.tell(start(device)) == "drop: shown") }
    }

    /// The whole app, with a `Spy` for every page but the frame. Each message answers with what the tab that's showing has
    /// heard, or nil when another page shows. Nothing is kept here, as on the web.
    private struct App {
        private struct Reply: Decodable {
            struct Tree: Decodable { var id: String; var props: [String: Value]?; var children: [Tree]? }
            struct Job: Decodable { var id: String; var kind: String }
            var tree: Tree
            var jobs: [Job]?
            var canBack: Bool
        }

        private var brain = Brain { name, given, now in
            guard name == "frame" else { return Spy(name: name, given: given.text ?? "") }
            return Frame(given: given, now: now) { name, given, _ in Spy(name: name, given: given.text ?? "") }
        }
        private(set) var asked = 0
        private(set) var canBack = false

        mutating func press(_ id: String) throws -> String? { try tell(#"{"type":"event","now":0,"event":"press","id":"\#(id)"}"#) }

        mutating func tell(_ message: String) throws -> String? {
            var reply = try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(message.utf8)))
            asked = 0
            while true {
                let settings = (reply.jobs ?? []).filter { $0.kind.hasPrefix("setting-") }
                asked += (reply.jobs?.count ?? 0) - settings.count
                guard let setting = settings.first else { break }
                let missing = #"{"type":"answer","now":0,"id":"\#(setting.id)","result":{"ok":false,"error":"unsupported"}}"#
                reply = try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(missing.utf8)))
            }
            canBack = reply.canBack
            return reply.tree.id == "frame" ? reply.tree.children?.last?.props?["heard"]?.text : nil
        }
    }

    private struct Spy: Page {
        var name: String
        var given: String
        var isRefreshing: Bool?
        var heard: [String] = []
        var go: Go?
        var isFoldedShut = false

        mutating func hear(_ event: Event, now: Date) -> Job? {
            heard.append(event.name == "press" ? event.id : event.name + (event.value["kind"]?.text.map { "+\($0)" } ?? "") + (isFoldedShut ? "-shut" : ""))
            switch event.id {
            case "open": go = .open("how")
            case "open-to-feed": go = .open("to-feed")
            case "to-feed": go = .to("toilet")
            case "open-drop": go = .open("drop")
            case "ask-to-asker": go = .to("me")
            case "to-pals-with": go = .to("pals", given: "felix")
            default: break
            }
            return event.id.hasPrefix("ask") || name == "me" && event.name == "shown" ? Job(id: "1/2", work: .random(count: 1)) : nil
        }

        mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
            heard.append("answer-\(id)")
            return nil
        }

        mutating func takeGo() -> Go? {
            defer { go = nil }
            return go
        }

        func page(now: Date) -> Node {
            Node("Stack", name, ["heard": .text(([name + (given.isEmpty ? "" : "+\(given)") + ":"] + heard).joined(separator: " "))])
        }
    }
}
