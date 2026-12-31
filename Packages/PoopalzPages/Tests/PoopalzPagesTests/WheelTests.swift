import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct WheelTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let five = ["Felix", "Maya", "Ana", "Bo", "Cy"].map { PersonRef(id: $0.lowercased(), name: $0) }

    @Test func pickingAKindChangesWhatGoes() {
        var wheel = Wheel(name: "Sam", pals: five)
        #expect(said("drop-kind", wheel) == "💩 \(PooType.goodOl.hashtag)")
        press("drop-kind-stanky", &wheel)
        #expect(said("drop-kind", wheel) == "\(PooType.stanky.emoji) \(PooType.stanky.hashtag)")
        #expect(said("drop-line", wheel) == "“\(Says.line(0, for: .stanky, name: "Sam"))”")
        press("drop-send", &wheel)
        #expect(wheel.takeGo() == .open("loo", given: .fields(["type": .text("stanky")])))
    }

    @Test func itOffersEveryKindOnTheWheelAndNoOther() {
        let kinds = nodes(Wheel(name: "Sam", pals: five).page(now: now)).map(\.id).filter { $0.hasPrefix("drop-kind-") }
        #expect(kinds == PooType.onTheWheel.map { "drop-kind-\($0.rawValue)" })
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
        #expect(said("drop-brewing", wheel) == "One brewing? Warn Maya 🚨")
        press("drop-pal-maya", &wheel)
        #expect(said("drop-who", wheel) == "To all 5 pals")
        #expect(said("drop-brewing", wheel) == "One brewing? Warn them 🚨")
    }

    @Test func withNoPalsItGoesInYourLog() {
        let wheel = Wheel(name: "Sam", pals: [])
        #expect(said("drop-who", wheel) == "No pals yet. It still goes in your log.")
        #expect(said("drop-send", wheel) == "Log it" && said("drop-brewing", wheel) == "One brewing? Log it 🚨")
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

    @Test func theNextOneStartsAfresh() {
        var wheel = Wheel(name: "Sam", pals: five)
        let first = said("drop-line", wheel)
        press("drop-choose", &wheel)
        press("drop-pal-maya", &wheel)
        #expect(said("drop-how", wheel) == nil)
        press("drop-send", &wheel)
        #expect(said("drop-who", wheel) == "To all 5 pals" && said("drop-pal-maya", wheel) == nil)
        #expect(said("drop-line", wheel) != first)
        #expect(said("drop-how", wheel) != nil)
    }

    @Test func aWarningIsNotAPooYet() {
        var wheel = Wheel(name: "Sam", pals: five)
        let line = said("drop-line", wheel)
        press("drop-brewing", &wheel)
        #expect(wheel.takeGo() == .open("loo", given: .fields(["type": .text("warning")])))
        #expect(said("drop-how", wheel) == nil && said("drop-line", wheel) == line)
    }

    private func press(_ id: String, _ wheel: inout Wheel) { _ = wheel.hear(Event(id: id, name: "press", value: .nothing), now: now) }

    private func said(_ id: String, _ wheel: Wheel) -> String? {
        let props = nodes(wheel.page(now: now)).first { $0.id == id }?.props
        guard case .text(let words)? = props?["text"] ?? props?["label"] else { return nil }
        return words
    }

    private func nodes(_ node: Node) -> [Node] { [node] + node.children.flatMap(nodes) }
}
