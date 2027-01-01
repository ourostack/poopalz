import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct WheelTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let five = ["Felix", "Maya", "Ana", "Bo", "Cy"].map { PersonRef(id: $0.lowercased(), name: $0) }

    @Test func pickingAKindChangesWhatGoes() {
        var wheel = Wheel(name: "Sam", pals: five)
        #expect(said("drop-wheel", wheel, "chosen") == "goodOl")
        _ = wheel.hear(Event(id: "drop-wheel", name: "pick", value: .fields(["option": .text("stanky")])), now: now)
        #expect(said("drop-wheel", wheel, "chosen") == "stanky")
        #expect(said("drop-line", wheel) == "“Bada-Bing, Bada-Boom, Sam has cleared the room 😷💩”")
        send(&wheel)
        #expect(wheel.takeGo() == .open("loo", given: .fields(["kind": .text("stanky"), "pals": .number(5)])))
    }

    @Test func theWheelHasEveryKindButTheOnesThatCameOff() throws {
        let wheel = try #require(nodes(Wheel(name: "Sam", pals: five).page(now: now)).first { $0.id == "drop-wheel" })
        #expect(wheel.props["options"] == .list(PooType.onTheWheel.map(\.rawValue)))
        guard case .list(let fills)? = wheel.props["fills"] else { Issue.record("no colours"); return }
        #expect(fills == PooType.onTheWheel.map { String(format: "#%06x", $0.hex) })
    }

    @Test func whoGetsItIsSaidAsYouPick() {
        var wheel = Wheel(name: "Sam", pals: five)
        #expect(said("drop-who", wheel) == "To all 5 pals")
        #expect(said("drop-pal-maya", wheel) == nil)
        press("drop-choose", &wheel)
        var heard: [String?] = []
        for pal in ["maya", "felix", "ana", "bo"] {
            press("drop-pal-\(pal)", &wheel)
            heard.append(said("drop-who", wheel))
        }
        #expect(heard == ["To Maya", "To Felix and Maya", "To Felix, Maya, and Ana", "To Felix, Maya, and 2 more"])
        #expect(said("drop-pal-maya", wheel) == "✓ Maya" && said("drop-pal-cy", wheel) == "Cy")
        press("drop-pal-all", &wheel)
        #expect(said("drop-who", wheel) == "To all 5 pals")
    }

    @Test func unpickingTheLastOneIsEverybodyAgain() {
        var wheel = Wheel(name: "Sam", pals: five)
        press("drop-pal-maya", &wheel)
        #expect(said("drop-brewing", wheel) == "One brewing? Warn Maya\u{00A0}🚨")
        press("drop-pal-maya", &wheel)
        #expect(said("drop-who", wheel) == "To all 5 pals")
        #expect(said("drop-brewing", wheel) == "One brewing? Warn them\u{00A0}🚨")
    }

    @Test func withNoPalsItGoesInYourLog() {
        let wheel = Wheel(name: "Sam", pals: [])
        #expect(said("drop-who", wheel) == "No pals yet. It still goes in your log.")
        #expect(said("drop-wheel", wheel, "action") == "Log it" && said("drop-brewing", wheel) == "One brewing? Log it\u{00A0}🚨")
        #expect(said("drop-line", wheel) == nil && said("drop-another", wheel) == nil && said("drop-choose", wheel) == nil)
    }

    @Test func withOnePalThereIsNobodyElseToPick() {
        let wheel = Wheel(name: "Sam", pals: [five[0]])
        #expect(said("drop-who", wheel) == "To Felix" && said("drop-choose", wheel) == nil)
    }

    @Test func anotherLineComesRoundToTheFirst() {
        var wheel = Wheel(name: "Sam", pals: five), seen: [String?] = []
        for _ in 0...Says.count(for: .goodOl) {
            seen.append(said("drop-line", wheel))
            press("drop-another", &wheel)
        }
        #expect(Set(seen).count == Says.count(for: .goodOl) && seen.first == seen.last)
    }

    /// Without asking for another, and never the same one twice running.
    @Test func everyLineTurnsUp() {
        var wheel = Wheel(name: "Sam", pals: five), sent: [String?] = []
        for _ in 0..<Says.count(for: .goodOl) {
            sent.append(said("drop-line", wheel))
            send(&wheel)
        }
        #expect(Set(sent).count == Says.count(for: .goodOl) && said("drop-line", wheel) == sent[0])
    }

    @Test func theNextOneGoesToEverybody() {
        var wheel = Wheel(name: "Sam", pals: five)
        press("drop-choose", &wheel)
        press("drop-pal-maya", &wheel)
        send(&wheel)
        #expect(said("drop-who", wheel) == "To all 5 pals" && said("drop-pal-maya", wheel) == nil)
    }

    @Test func itAsksHowTheLastOneWasForHalfADay() {
        var wheel = Wheel(name: "Sam", pals: five)
        #expect(said("drop-how", wheel) == nil && wheel.nextChange(after: now) == nil)
        send(&wheel)
        #expect(said("drop-how", wheel) == "How was the one just now?")
        #expect(wheel.nextChange(after: now) == now.addingTimeInterval(60))
        #expect(said("drop-how", wheel, after: 6 * 60) == "How was the one 6 minutes ago?")
        let end = 12.0 * 3600
        #expect(said("drop-how", wheel, after: end - 1) != nil && said("drop-how", wheel, after: end) == nil)
        #expect(wheel.nextChange(after: now.addingTimeInterval(end - 1)) == now.addingTimeInterval(end))
        #expect(wheel.nextChange(after: now.addingTimeInterval(end)) == nil)
    }

    @Test func itStopsAskingOnceYouHaveBeen() {
        var wheel = Wheel(name: "Sam", pals: five)
        send(&wheel)
        _ = wheel.takeGo()
        press("drop-how", &wheel)
        #expect(wheel.takeGo() == .open("how"))
        _ = wheel.hear(Event(id: "how", name: "returned", value: .nothing), now: now)
        #expect(said("drop-how", wheel) == nil)
    }

    @Test func aWarningIsNotAPooYet() {
        var wheel = Wheel(name: "Sam", pals: five)
        send(&wheel)
        let line = said("drop-line", wheel)
        press("drop-brewing", &wheel)
        #expect(wheel.takeGo() == .open("loo", given: .fields(["kind": .text("warning"), "pals": .number(5)])))
        #expect(said("drop-how", wheel) == nil && said("drop-line", wheel) == line)
        send(&wheel)
        #expect(said("drop-how", wheel) != nil)
    }

    @Test(arguments: [1, 4]) func palsWhoHaveGoneAreNobodyAndNeverEverybody(left: Int) {
        var wheel = Wheel(name: "Sam", pals: five)
        press("drop-pal-maya", &wheel)
        wheel.pals = Array(five.filter { $0.id != "maya" }.prefix(left))
        #expect(said("drop-who", wheel) == "To nobody. It still goes in your log.")
        #expect(said("drop-wheel", wheel, "action") == "Log it" && said("drop-brewing", wheel) == "One brewing? Log it\u{00A0}🚨")
        #expect(said("drop-line", wheel) == nil && said("drop-choose", wheel) != nil)
    }

    @Test func unpickingTheLastOneLeftIsEverybodyAgain() {
        var wheel = Wheel(name: "Sam", pals: five)
        press("drop-pal-maya", &wheel)
        press("drop-pal-felix", &wheel)
        wheel.pals.removeAll { $0.id == "maya" }
        #expect(said("drop-who", wheel) == "To Felix")
        press("drop-pal-felix", &wheel)
        #expect(said("drop-who", wheel) == "To all 4 pals")
    }

    @Test(arguments: [("Bartholomew Higginbotham", "Bartholomew"), ("Bartholomewson", "Bartholomews"), ("Al Green", "Al Green")])
    func aLongNameIsShortOnTheButtonOnly(name: String, short: String) {
        let wheel = Wheel(name: "Sam", pals: [PersonRef(id: "b", name: name)])
        #expect(said("drop-brewing", wheel) == "One brewing? Warn \(short)\u{00A0}🚨" && said("drop-who", wheel) == "To \(name)")
    }

    @Test func yourOwnWordsGoInPlaceOfOurs() {
        var wheel = Wheel(name: "Sam", pals: five)
        let ours = said("drop-line", wheel)
        press("drop-write", &wheel)
        #expect(wheel.takeFocus() == "drop-own" && wheel.takeFocus() == nil && said("drop-line", wheel) == nil)
        write("  Worth the wait 🎉 ", 1, &wheel)
        _ = wheel.hear(Event(id: "drop-own", name: "submit"), now: now)
        #expect(said("drop-line", wheel) == "“Worth the wait\u{00A0}🎉”")
        press("drop-another", &wheel)
        #expect(said("drop-line", wheel)?.contains("Worth") == false && said("drop-line", wheel) != ours)
    }

    @Test func itOffersTheLastThreeYouSentAndStartsAgainWithOurs() {
        var wheel = Wheel(name: "Sam", pals: five)
        for (edit, words) in ["One", "Two", "Three", "Four", "Two"].enumerated() {
            press("drop-write", &wheel)
            write(words, edit + 1, &wheel)
            send(&wheel)
            #expect(said("drop-own", wheel) == nil && said("drop-line", wheel)?.contains(words) == false)
        }
        press("drop-write", &wheel)
        let offered = nodes(wheel.page(now: now)).filter { $0.id.hasPrefix("drop-said-") }
        #expect(offered.map(\.props["label"]) == ["Two", "Four", "Three"])
        press(offered[1].id, &wheel)
        #expect(said("drop-line", wheel) == "“Four”")
    }

    @Test func usingWordsAgainNeverMixesThemUpWithOthers() {
        var wheel = Wheel(name: "Sam", pals: five)
        for (edit, words) in ["One", "Two"].enumerated() {
            press("drop-write", &wheel)
            write(words, edit + 1, &wheel)
            send(&wheel)
        }
        func offered() -> [Node] { nodes(wheel.page(now: now)).filter { $0.id.hasPrefix("drop-said-") } }
        press("drop-write", &wheel)
        press(offered()[1].id, &wheel)
        send(&wheel)
        press("drop-write", &wheel)
        #expect(offered().map(\.props["label"]) == ["One", "Two"])
        #expect(Set(offered().map(\.id)).count == 2)
        press(offered()[1].id, &wheel)
        #expect(said("drop-line", wheel) == "“Two”")
    }

    @Test func aTapMeantForTheLooSendsNothingAsItGoes() {
        var wheel = Wheel(name: "Sam", pals: five)
        _ = wheel.hear(Event(id: "loo", name: "returned"), now: now)
        for (id, name) in [("drop-wheel", "send"), ("drop-brewing", "press")] {
            _ = wheel.hear(Event(id: id, name: name), now: now.addingTimeInterval(0.5))
            #expect(wheel.takeGo() == nil)
        }
        _ = wheel.hear(Event(id: "drop-wheel", name: "send"), now: now.addingTimeInterval(1))
        #expect(wheel.takeGo() != nil)
    }

    @Test func wordsStopAtWhatTheServerTakesAndNeverInHalfAnEmoji() {
        var wheel = Wheel(name: "Sam", pals: five)
        press("drop-write", &wheel)
        write(String(repeating: "a", count: Says.longest - 1) + "👨‍👩‍👧", 1, &wheel)
        #expect(said("drop-own", wheel, "text") == String(repeating: "a", count: Says.longest - 1))
    }

    @Test func aWarningTakesYourWordsToo() {
        var wheel = Wheel(name: "Sam", pals: five)
        press("drop-write", &wheel)
        write("Clear the hall", 1, &wheel)
        press("drop-brewing", &wheel)
        #expect(said("drop-line", wheel)?.contains("hall") == false)
        press("drop-write", &wheel)
        #expect(nodes(wheel.page(now: now)).contains { $0.props["label"] == "Clear the hall" })
    }

    private func write(_ words: String, _ edit: Int, _ wheel: inout Wheel) {
        _ = wheel.hear(Event(id: "drop-own", name: "change", value: .fields(["text": .text(words), "edit": .number(Double(edit))])), now: now)
    }

    private func press(_ id: String, _ wheel: inout Wheel) { _ = wheel.hear(Event(id: id, name: "press", value: .nothing), now: now) }

    private func send(_ wheel: inout Wheel) { _ = wheel.hear(Event(id: "drop-wheel", name: "send"), now: now) }

    private func said(_ id: String, _ wheel: Wheel, _ prop: String? = nil, after seconds: TimeInterval = 0) -> String? {
        let props = nodes(wheel.page(now: now.addingTimeInterval(seconds))).first { $0.id == id }?.props
        guard case .text(let words)? = prop.map({ props?[$0] }) ?? props?["text"] ?? props?["label"] else { return nil }
        return words
    }

    private func nodes(_ node: Node) -> [Node] { [node] + node.children.flatMap(nodes) }
}
