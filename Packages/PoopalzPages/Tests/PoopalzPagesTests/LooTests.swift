import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct LooTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aFullOneSaysWhosHereFromTheStart() throws {
        var loo = Loo(given: .nothing, now: now)
        #expect(faces(loo) == ["🔥 You", "☕️ Maya", "👀 Felix", "👀 Priya 💤", "💩 Maya's pal"])
        #expect(said(loo, after: 0) == ["TRIPLE POOP!", "Maya and 2 others are in here with you", "Some names are hidden. Only your pals see your name."])
        #expect(loo.nextChange(after: now) == now + 4)
        #expect(Array(said(loo, after: 4)[...1]) == ["Maya and 2 others are in here with you", "3 pooping, 1 watching"])
        #expect(loo.nextChange(after: now + 4) == nil)
        press(&loo, "loo-flush", after: 5)
        #expect(said(loo, after: 5) == ["Flushed! 🚽"])
        #expect(faces(loo).count == 5)
        #expect(loo.nextChange(after: now + 5) == now + 6.4)
        // It's over, so another press does nothing.
        press(&loo, "loo-flush", after: 6.3)
        loo.passed(now: now + 6.3)
        #expect(loo.takeGo() == nil)
        loo.passed(now: now + 6.4)
        #expect(loo.takeGo() == .back())
    }

    @Test func withNobodyToTellItStillSaysDropped() {
        var loo = Loo(given: .fields(["kind": "giant", "pals": .number(0)]), now: now)
        #expect(loo.takeSay() == "Dropped. Logged and posted to your feed. Invite pals to share the joy.")
    }

    @Test func somebodyWatchingIsSaidAfterWhoItWentTo() {
        let loo = Loo(given: .fields(["kind": "baby", "pals": .number(2), "people": .list([person(1, "Felix", poo: false)])]), now: now)
        #expect(said(loo, after: 0) == ["Dropped! 👶", "Sent to 2 pals."])
        #expect(said(loo, after: 5) == ["Felix is in here with you", "Popped in to keep you company 👀"])
    }

    @Test func othersPoopingAreSaidWhileYoursIsBrewing() {
        let two = [person(1, "Maya", kind: "baby"), person(2, "Sam", kind: "coffee")]
        let loo = Loo(given: .fields(["kind": "warning", "pals": .number(2), "people": .list(two)]), now: now)
        #expect(said(loo, after: 0)[0] == "Poop synced! 👶☕️")
        #expect(buttons(loo) == ["It's happening!", "False alarm"])
    }

    @Test func aCrowdIsCounted() {
        let crowd = (1...9).map { person($0, "Pal \($0)", poo: false) }
        let loo = Loo(given: .fields(["kind": "baby", "people": .list(crowd)]), now: now)
        #expect(faces(loo).count == 8)
        #expect(faces(loo).last == "+3")
    }

    @Test func oneFromANewerAppIsAGoodOne() {
        #expect(faces(Loo(given: .fields(["kind": "sparkly", "pals": .number(2)]), now: now)) == ["💩 You"])
    }

    @Test func whatGoesInTheLooIsSaid() {
        var loo = Loo(given: .nothing, now: now)
        _ = loo.takeSay()
        _ = loo.hear(Event(id: "loo-throwing", name: "scored", value: .fields(["count": .number(3)])), now: now + 6)
        #expect(loo.takeSay() == "3 in the loo" && said(loo, after: 6)[0] == "Maya and 2 others are in here with you")
        _ = loo.hear(Event(id: "loo-throwing", name: "full", value: .fields(["count": .number(25)])), now: now + 7)
        #expect(loo.takeSay() == "25 in the loo!")
        #expect(said(loo, after: 8) == ["25 in the loo! 🚽"] + said(loo, after: 6).dropFirst())
        #expect(said(loo, after: 11.1) == said(Loo(given: .nothing, now: now), after: 11.1))
    }

    @Test func aPressMeantForTheButtonBeforeDoesNothing() {
        var loo = Loo(given: .fields(["kind": "warning", "pals": .number(2)]), now: now)
        _ = loo.hear(Event(id: "metoo", name: "returned", value: .fields(["kind": "giant"])), now: now + 1)
        #expect(buttons(loo) == ["Flush 🚽"])
        press(&loo, "loo-flush", after: 1.9)
        #expect(said(loo, after: 1.9)[0] == "It landed! 🐘")
        press(&loo, "loo-flush", after: 2.1)
        #expect(said(loo, after: 2.1) == ["Flushed! 🚽"])
    }

    @Test func nobodyIsThereUntilTheyAre() {
        let told = Loo(given: .fields(["kind": "baby", "pals": .number(1)]), now: now)
        #expect(said(told, after: 0) == ["Dropped! 👶", "Sent to 1 pal."])
        #expect(said(told, after: 5) == ["Just you and your poo", "If a pal pops in, you'll see their name up there."])
        let alone = Loo(given: .fields(["kind": "baby", "pals": .number(0)]), now: now)
        #expect(said(alone, after: 5) == ["Dropped! 👶", "Logged and posted to your feed. Invite pals to share the joy."])
    }

    @Test func meTooAtAPals() {
        let sam = person(0, "Sam", kind: "coffee")
        var loo = Loo(given: .fields(["pal": "Sam", "pals": .number(3), "people": .list([sam])]), now: now)
        #expect(words(in: "loo-whose", loo.page(now: now)) == ["Sam's loo"])
        #expect(faces(loo) == ["👀 You", "☕️ Sam"])
        #expect(said(loo, after: 0) == ["Sam is in here with you", "Having a coffee one ☕️"])
        #expect(buttons(loo) == ["Me too!", "Bye!"])
        press(&loo, "loo-me-too", after: 2)
        #expect(loo.takeGo() == .open("metoo", given: .fields(["pals": .number(3), "landing": .flag(false)])))
        _ = loo.hear(Event(id: "metoo", name: "returned"), now: now + 3)
        #expect(buttons(loo) == ["Me too!", "Bye!"])
        _ = loo.hear(Event(id: "metoo", name: "returned", value: .fields(["kind": "spicy"])), now: now + 4)
        #expect(faces(loo) == ["🔥 You", "☕️ Sam"])
        #expect(said(loo, after: 4) == ["Poop synced! ☕️🔥", "Sent to 3 pals."])
        #expect(said(loo, after: 8) == ["Sam is in here with you", "Sent to 3 pals."])
        #expect(buttons(loo) == ["Flush 🚽"])
    }

    @Test func aPalWhoIsntThereIsntShown() {
        let loo = Loo(given: .fields(["pal": "Sam", "pals": .number(3)]), now: now)
        #expect(faces(loo) == ["👀 You"])
        #expect(said(loo, after: 0) == ["Just you for now"])
    }

    @Test func oneThatsBrewingLandsOrWasAFalseAlarm() {
        var loo = Loo(given: .fields(["kind": "warning", "pals": .number(2)]), now: now)
        #expect(said(loo, after: 9) == ["Something's brewing… 🚨", "Sent to 2 pals."])
        #expect(buttons(loo) == ["It's happening!", "False alarm"])
        var wrong = loo
        press(&wrong, "loo-false-alarm", after: 9)
        #expect(said(wrong, after: 9) == ["False alarm! 🚨"])
        press(&loo, "loo-landing", after: 9)
        #expect(loo.takeGo() == .open("metoo", given: .fields(["pals": .number(2), "landing": .flag(true)])))
        _ = loo.hear(Event(id: "metoo", name: "returned", value: .fields(["kind": "giant"])), now: now + 10)
        #expect(said(loo, after: 10) == ["It landed! 🐘", "Your pals can see how it ended."])
        #expect(said(loo, after: 15) == ["Just you and your poo", "If a pal pops in, you'll see their name up there."])
        #expect(buttons(loo) == ["Flush 🚽"])
    }

    private func press(_ loo: inout Loo, _ id: String, after seconds: Double) { _ = loo.hear(Event(id: id, name: "press"), now: now + seconds) }

    private func said(_ loo: Loo, after seconds: Double) -> [String] { words(in: "loo-said", loo.page(now: now + seconds)) }
    private func faces(_ loo: Loo) -> [String] { words(in: "loo-here", loo.page(now: now)) }
    private func buttons(_ loo: Loo) -> [String] { words(in: "loo-buttons", loo.page(now: now)) }

    private func person(_ seat: Int, _ name: String, poo: Bool = true, kind: Value = .nothing) -> Value {
        .fields(["seat": .number(Double(seat)), "hue": .number(0), "poo": .flag(poo), "asleep": .flag(false), "name": .text(name), "kind": kind])
    }

    private func words(in id: String, _ page: Node) -> [String] {
        guard let part = page.children.first(where: { $0.id == id }) else { return [] }
        return (part.children.isEmpty ? [part] : part.children).compactMap { part in
            if case .text(let words)? = part.props["text"] ?? part.props["label"] { words } else { nil }
        }
    }
}
