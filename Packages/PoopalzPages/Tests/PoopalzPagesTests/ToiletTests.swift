import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct ToiletTests {
    let start = 1_800_000_000_000
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let me = PersonRef(id: "me", name: "You"), maya = PersonRef(id: "maya", name: "Maya")

    @Test func aReactionIsSentAndTakenBack() throws {
        var brain = Brain()
        #expect(try words(&brain, message("start")).prefix(6) == ["Felix", "dropped a stanky one · 6 minutes ago", "😷", "“Open a window. Open them all.”", "🥣 Felix's inner bowl: only pals they picked", "Type 6, in a hurry"])
        #expect(try words(&brain, press(after: 1))[8...9] == ["🙌 You, Maya", "Take back 🙌"])
        #expect(try words(&brain, press(after: 2))[8...9] == ["🙌 Maya", "React 🙌"])
    }

    @Test func theTimeMovesOnWhenAskedTo() throws {
        var brain = Brain()
        let wakeAt = try #require(try reply(&brain, message("start"))["wakeAt"] as? Int)
        #expect(wakeAt == start + 60_000)
        #expect(try words(&brain, message("wake", after: 60))[1] == "dropped a stanky one · 7 minutes ago")
    }

    @Test(arguments: ["🔥", Chosen(picture: "one")])
    func aNewReactionTakesTheOldOnesPlace(old: Chosen) {
        var toilet = holding(FeedItem(id: "d", from: maya, type: .baby, at: now, mine: false, reactions: [sent(old, by: me), sent("🔥", by: maya)]))
        toilet.press("d-react", now: now)
        #expect(toilet.items[0].reactions == [sent("🔥", by: maya), sent("🙌", by: me)])
        toilet.press("d-react", now: now)
        #expect(toilet.items[0].reactions == [sent("🔥", by: maya)])
    }

    @Test func yourOwnIsYoursAndTakesNoReactionFromYou() {
        let own = FeedItem(id: "d", from: PersonRef(id: "me", name: "Sam"), type: .baby, at: now, mine: true, reactions: [sent("🔥", by: maya)])
        var toilet = holding(own)
        let page = toilet.page(now: now)
        #expect(texts(page) == ["You", "dropped \(PooType.baby.one) · just now", own.chosen.emoji, "🔥 Maya"].map(Prop.text))
        #expect(!ids(page).contains("d-react"))
        toilet.press("d-react", now: now)
        #expect(toilet.items == [own])
    }

    /// Our line is only for a drop with no words, and one from before the server kept it has neither.
    @Test(arguments: [("Hi", "Ours", "“Hi”"), ("Hi", nil, "“Hi”"), (nil, "Ours", "Ours"), (nil, nil, nil)] as [(String?, String?, String?)])
    func theirOwnWordsComeBeforeOurs(words: String?, ours: String?, shown: String?) {
        let item = FeedItem(id: "d", from: maya, type: .baby, at: now, mine: false, words: words, ourLine: ours)
        #expect(texts(holding(item).page(now: now)).dropFirst(3) == [shown].compactMap { $0.map(Prop.text) }[...])
    }

    @Test func meTooIsADropOfYourOwnAndCanBeSaidOnce() {
        var toilet = holding(FeedItem(id: "d", from: maya, type: .baby, at: now, mine: false))
        toilet.press("d-metoo", now: now)
        #expect(toilet.takeGo() == .open("metoo", given: .fields(["pals": .number(0)])))
        // Never mind, which brings nothing back.
        _ = toilet.hear(Event(id: "metoo", name: "returned", value: .nothing), now: now)
        #expect(toilet.takeGo() == nil && ids(toilet.page(now: now)).contains("d-metoo"))
        toilet.press("d-metoo", now: now)
        _ = toilet.takeGo()
        _ = toilet.hear(Event(id: "metoo", name: "returned", value: .fields(["kind": "spicy"])), now: now)
        #expect(toilet.takeGo() == .open("loo", given: .fields(["drop": "d-too-1", "kind": "spicy", "pals": .number(0), "name": .text(me.name)])))
        #expect(toilet.items.map(\.type) == [.spicy, .baby] && toilet.items[0].mine)
        #expect(!ids(toilet.page(now: now)).contains("d-metoo"))
    }

    @Test func meTooGoesAfterAnHourAndIsNeverOnYourOwn() {
        let theirs = holding(FeedItem(id: "d", from: maya, type: .baby, at: now, mine: false))
        #expect(ids(theirs.page(now: now.addingTimeInterval(3599))).contains("d-metoo"))
        #expect(!ids(theirs.page(now: now.addingTimeInterval(3600))).contains("d-metoo"))
        let own = ids(holding(FeedItem(id: "d", from: me, type: .baby, at: now, mine: true, here: true)).page(now: now))
        #expect(!own.contains("d-metoo") && !own.contains("d-barge"))
    }

    @Test func bargingInOpensThePalsLooWithThePalInIt() throws {
        var toilet = holding(FeedItem(id: "d", from: maya, type: .baby, at: now, mine: false, here: true))
        toilet.press("d-barge", now: now)
        guard case .open("loo", let given)? = toilet.takeGo() else { Issue.record("It opened no loo"); return }
        let said = texts(Loo(given: given, now: now).page(now: now))
        #expect(said.contains("Maya's loo"))
        #expect(given["people"]?.list?.first?["name"]?.text == "Maya")
        // They've gone.
        toilet.items[0].here = nil
        toilet.press("d-barge", now: now)
        #expect(toilet.takeGo() == nil)
    }

    /// The phone's own back closes the loo without asking it, so the feed hears of your drop when you drop it.
    @Test func meTooInThePalsLooCountsInTheFeed() throws {
        var toilet = holding(FeedItem(id: "d", from: maya, type: .warning, at: now, mine: false, here: true))
        toilet.press("d-barge", now: now)
        guard case .open("loo", let given)? = toilet.takeGo() else { Issue.record("It opened no loo"); return }
        var loo = Loo(given: given, now: now)
        #expect(given["people"]?.list?.first?["poo"]?.flag == false)
        #expect(loo.takeNews() == nil)
        func say(_ kind: Value) throws {
            _ = loo.hear(Event(id: "metoo", name: "returned", value: .fields(["kind": kind])), now: now)
            let news = loo.takeNews()
            _ = toilet.hear(Event(id: "loo", name: "news", value: try #require(news)), now: now)
        }
        try say("warning")
        #expect(toilet.items.map(\.type) == [.warning, .warning] && !ids(toilet.page(now: now)).contains("d-metoo"))
        try say("spicy")
        #expect(toilet.items.map(\.type) == [.spicy, .warning])
        _ = toilet.hear(Event(id: "loo", name: "news", value: .fields(["drop": "d-too-1", "kind": .nothing])), now: now)
        #expect(toilet.items.map(\.id) == ["d"] && !ids(toilet.page(now: now)).contains("d-metoo"))
    }

    @Test func aSecondVisitIsASecondDrop() {
        var toilet = holding(FeedItem(id: "d", from: maya, type: .baby, at: now, mine: false, here: true))
        for kind in ["spicy", "giant"] {
            toilet.press("d-barge", now: now)
            guard case .open("loo", let given)? = toilet.takeGo() else { Issue.record("It opened no loo"); return }
            _ = toilet.hear(Event(id: "loo", name: "news", value: .fields(["drop": given["drop"] ?? .nothing, "kind": .text(kind)])), now: now)
        }
        #expect(toilet.items.map(\.type) == [.giant, .spicy, .baby])
    }

    @Test func anEmptyToiletSendsYouToTheWheel() {
        let duo = Toilet.Duo(pal: maya, since: now)
        for (duos, title) in [([], "All quiet in here"), ([duo], "Who's going first?")] as [([Toilet.Duo], Prop)] {
            var toilet = Toilet(items: [], me: me, calendar: Calendar(identifier: .gregorian), duos: duos)
            #expect(texts(toilet.page(now: now)).contains(title))
            toilet.press("toilet-pick", now: now)
            #expect(toilet.takeGo() == .to("drop"))
        }
    }

    @Test func aDuoSitsAmongTheDropsByItsDay() {
        let drops = [0.0, 7200].map { FeedItem(id: "d\(Int($0))", from: maya, type: .baby, at: now.addingTimeInterval(-$0), mine: false) }
        let toilet = Toilet(items: drops, me: me, calendar: Calendar(identifier: .gregorian), duos: [.init(pal: maya, since: now.addingTimeInterval(-3600))])
        #expect(toilet.page(now: now).children.map(\.id) == ["d0", "duo-maya", "d7200"])
    }

    @Test func everyIdIsItsOwn() {
        let each = ["🙌", "🔥", Chosen(picture: "one"), Chosen(picture: "two")].map { sent($0, by: maya) }
        let items = ["a", "b"].map { FeedItem(id: $0, from: maya, type: .baby, at: now, mine: false, reactions: each) }
        let all = ids(Toilet(items: items, me: maya, calendar: Calendar(identifier: .gregorian)).page(now: now))
        #expect(Set(all).count == all.count)
    }

    private func message(_ type: String, after seconds: Int = 0) -> String {
        #"{"v":2,"type":"\#(type)","now":\#(start + seconds * 1000)\#(type == "start" ? #","link":"https://app.poopalz.com/toilet""# : "")}"#
    }

    private func press(after seconds: Int) -> String {
        #"{"v":2,"type":"event","id":"d1-react","event":"press","now":\#(start + seconds * 1000)}"#
    }

    private func reply(_ brain: inout Brain, _ message: String) throws -> [String: Any] {
        let answer = try brain.reply(to: Data(message.utf8))
        return try #require(try JSONSerialization.jsonObject(with: answer) as? [String: Any])
    }

    private func words(_ brain: inout Brain, _ message: String) throws -> [String] {
        func said(_ node: [String: Any]) -> [String] {
            let props = node["props"] as? [String: Any]
            let own = [props?["title"], props?["description"], props?["text"], props?["label"]].compactMap { $0 as? String }
            return own + (node["children"] as? [[String: Any]] ?? []).flatMap(said)
        }
        let answer = try reply(&brain, message)
        // After the frame's tabs.
        let page = try #require((answer["tree"] as? [String: Any])?["children"] as? [[String: Any]])
        return said(try #require(page.last))
    }

    private func holding(_ item: FeedItem) -> Toilet { Toilet(items: [item], me: me, calendar: Calendar(identifier: .gregorian)) }

    private func sent(_ emoji: Chosen, by person: PersonRef) -> Reaction { Reaction(from: person, emoji: emoji, at: now) }

    private func texts(_ node: Node) -> [Prop] { ["title", "description", "text"].compactMap { node.props[$0] } + node.children.flatMap(texts) }

    private func ids(_ node: Node) -> [String] { [node.id] + node.children.flatMap(ids) }
}
