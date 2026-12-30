import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct ToiletTests {
    let start = 1_800_000_000_000

    @Test func aReactionIsSentAndTakenBack() throws {
        var brain = Brain()
        #expect(try words(&brain, message("start")) == ["😷", "Felix", "dropped a stanky one · 6 minutes ago", "🙌 Maya", "React 🙌"])
        #expect(try words(&brain, press(after: 1)).suffix(2) == ["🙌 You, Maya", "Take back 🙌"])
        #expect(try words(&brain, press(after: 2)).suffix(2) == ["🙌 Maya", "React 🙌"])
    }

    @Test func theTimeMovesOnWhenAskedTo() throws {
        var brain = Brain()
        let wakeAt = try #require(try reply(&brain, message("start"))["wakeAt"] as? Int)
        #expect(wakeAt == start + 60_000)
        #expect(try words(&brain, message("wake", after: 60))[2] == "dropped a stanky one · 7 minutes ago")
    }

    static let ages: [(seconds: Double, says: String)] = [
        (0, "just now"), (59, "just now"), (60, "1 minute ago"), (3_540, "59 minutes ago"), (3_600, "1 hour ago"),
        (82_800, "23 hours ago"), (86_400, "yesterday"), (259_200, "3 days ago"), (-90, "just now"),
    ]

    @Test(arguments: ages)
    func howLongAgo(seconds: Double, says: String) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(timeAgo(now.addingTimeInterval(-seconds), now: now) == says)
    }

    @Test func everyIdIsItsOwn() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), pal = PersonRef(id: "p", name: "Pal")
        let sent = ["🙌", "🔥", Chosen(picture: "one"), Chosen(picture: "two")].map { Reaction(from: pal, emoji: $0, at: now) }
        let items = ["a", "b"].map { FeedItem(id: $0, from: pal, type: .baby, at: now, mine: false, reactions: sent) }
        let all = ids(Toilet(items: items, me: pal).page(now: now))
        #expect(Set(all).count == all.count)
    }

    private func message(_ type: String, after seconds: Int = 0) -> String {
        #"{"v":2,"type":"\#(type)","now":\#(start + seconds * 1000)}"#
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
            let own = [props?["text"], props?["label"]].compactMap { $0 as? String }
            return own + (node["children"] as? [[String: Any]] ?? []).flatMap(said)
        }
        let answer = try reply(&brain, message)
        return said(try #require(answer["tree"] as? [String: Any]))
    }

    private func ids(_ node: Node) -> [String] { [node.id] + node.children.flatMap(ids) }
}
