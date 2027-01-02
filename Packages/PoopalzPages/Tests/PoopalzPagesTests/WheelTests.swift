import Foundation
@testable import PoopalzRules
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
        #expect(wheel.takeGo() == .open("loo", given: .fields(["kind": .text("stanky"), "pals": .number(5), "name": "Sam"])))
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
        #expect(wheel.takeGo() == .open("loo", given: .fields(["kind": .text("warning"), "pals": .number(5), "name": "Sam"])))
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

    @Test func aLinkPicksAKindThatIsOnTheWheel() {
        var wheel = Wheel(name: "Sam", pals: five)
        for (kind, then) in [("coffee", "coffee"), ("warning", "coffee"), ("nonsense", "coffee"), ("gassy", "gassy")] {
            _ = wheel.hear(Event(id: "drop", name: "shown", value: .fields(["kind": .text(kind)])), now: now)
            #expect(said("drop-wheel", wheel, "chosen") == then)
        }
        _ = wheel.hear(Event(id: "drop", name: "shown"), now: now)
        #expect(said("drop-wheel", wheel, "chosen") == "gassy")
    }

    @Test func yourWordsAndLastLinesAreThereTheNextTime() {
        var phone: [String: Value] = [:], first = Wheel(name: "Sam", pals: five)
        serve(shown(&first), &first, &phone)
        serve(first.hear(Event(id: "drop-wheel", name: "send"), now: now), &first, &phone)
        press("drop-write", &first)
        write("Clear the hall", 1, &first)
        serve(first.hear(Event(id: "drop-wheel", name: "send"), now: now), &first, &phone)
        #expect(phone == ["poopalz.ownWords": .list(["Clear the hall"]), "poopalz.lastLines": .fields(["goodOl": .number(0)])])

        var second = Wheel(name: "Sam", pals: five)
        serve(shown(&second), &second, &phone)
        #expect(said("drop-line", second) == said("drop-line", first))
        press("drop-write", &second)
        #expect(offered(second) == ["Clear the hall"])
    }

    /// One sent before the phone has answered goes in front of what was kept, and neither is lost.
    @Test func sendingBeforeItHasReadLosesNothing() {
        var phone: [String: Value] = ["poopalz.ownWords": .list(["One", "Two", "Three"])], wheel = Wheel(name: "Sam", pals: five)
        let asked = shown(&wheel)
        press("drop-write", &wheel)
        write("Two", 1, &wheel)
        let early = wheel.hear(Event(id: "drop-wheel", name: "send"), now: now)
        serve(asked, &wheel, &phone)
        serve(early, &wheel, &phone)
        #expect(phone["poopalz.ownWords"] == .list(["Two", "One", "Three"]))
    }

    @Test func whatCannotBeReadIsNeverSavedOver() {
        var phone: [String: Value] = ["poopalz.ownWords": .list(["One"])], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone, locked: "poopalz.ownWords")
        press("drop-write", &wheel)
        write("Two", 1, &wheel)
        let again = wheel.hear(Event(id: "drop-wheel", name: "send"), now: now)
        #expect(again?.work == .ask(kind: "setting-read", input: .fields(["key": "poopalz.ownWords"])))
        serve(again, &wheel, &phone)
        #expect(phone["poopalz.ownWords"] == .list(["Two", "One"]))
    }

    @Test func aSaveThatFailedIsTriedAgain() {
        var phone: [String: Value] = [:], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone)
        let save = wheel.hear(Event(id: "drop-wheel", name: "send"), now: now)
        #expect(save != nil && wheel.answer(save!.id, .failed("locked"), now: now)?.id != save?.id)
        serve(shown(&wheel), &wheel, &phone)
        #expect(phone["poopalz.lastLines"] == .fields(["goodOl": .number(0)]))
    }

    /// A phone answers a save that worked with null. One message of your own mustn't keep our lines from being saved after it.
    @Test func aPhoneThatSaysItSavedIsBelieved() throws {
        struct Reply: Decodable { struct Job: Decodable { var id, kind: String, input: Value }; var jobs: [Job]? }
        var brain = Brain(), saved: [String] = []
        func tell(_ message: String) throws {
            var message = message
            while let job = try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data(message.utf8))).jobs?.first {
                let isSave = job.kind == "setting-write"
                if isSave { saved.append(job.input["key"]?.text ?? "") }
                message = #"{"type":"answer","now":0,"id":"\#(job.id)","result":\#(isSave ? #"{"ok":true,"value":null}"# : #"{"ok":false,"error":"missing"}"#)}"#
            }
        }
        func does(_ event: String, _ id: String, now: Int = 0, _ value: String = "null") throws {
            try tell(#"{"type":"event","now":\#(now),"event":"\#(event)","id":"\#(id)","value":\#(value)}"#)
        }
        try tell(#"{"type":"start","now":0,"link":"https://app.poopalz.com/drop"}"#)
        try does("press", "drop-write")
        try does("change", "drop-own", #"{"text":"Clear the hall","edit":1}"#)
        try does("send", "drop-wheel")
        try does("press", "back")
        try does("send", "drop-wheel", now: 5000)
        #expect(saved == ["poopalz.ownWords", "poopalz.lastLines"])
    }

    /// The poo in the middle has views on all of this, and only knows what the wheel says.
    @Test func theWheelSaysWhatYoureDoing() throws {
        var phone: [String: Value] = ["pings": "neverAsked"], wheel = Wheel(name: "Sam", pals: five)
        func around() throws -> PooStage.Around { try JSONDecoder().decode(PooStage.Around.self, from: Data(#require(said("drop-wheel", wheel, "around")).utf8)) }
        serve(shown(&wheel), &wheel, &phone)
        #expect(try around() == .init())
        press("drop-another", &wheel)
        press("drop-write", &wheel)
        write("Gone", 1, &wheel)
        #expect(try around() == .init(rolls: 1, letters: 4, hasWords: true))
        press("drop-written", &wheel)
        #expect(try around() == .init(rolls: 1, hasWords: true))
        drop(&wheel, &phone)
        #expect(try around() == .init(isAsking: true))
        _ = wheel.hear(Event(id: "drop-no-ping", name: "press"), now: now)
        #expect(try around() == .init())
    }

    // MARK: What the poo remembers

    private func around(_ wheel: Wheel) throws -> PooStage.Around { try JSONDecoder().decode(PooStage.Around.self, from: Data(#require(said("drop-wheel", wheel, "around")).utf8)) }

    private func remembers(_ keeps: PooStage.Keeps, _ wheel: inout Wheel) throws -> Job? {
        wheel.hear(Event(id: "drop-wheel", name: "remember", value: .fields(["what": .text(String(decoding: try JSONEncoder().encode(keeps), as: UTF8.self))])), now: now)
    }

    private func said(_ lines: [String: [Int]]) -> Show.Memory {
        var memory = Show.Memory()
        memory.said = lines
        return memory
    }

    /// Kept as the iPhone app keeps it, which is JSON as data.
    private func bytes(_ memory: Show.Memory) throws -> Value { .fields(["$bytes": .text(try JSONEncoder().encode(memory).base64EncodedString())]) }

    private func kept(_ phone: [String: Value]) throws -> Show.Memory? {
        try phone["poopalz.show"]?["$bytes"]?.text.flatMap { Data(base64Encoded: $0) }.map { try JSONDecoder().decode(Show.Memory.self, from: $0) }
    }

    @Test func whatThePooRemembersIsThereTheNextTime() throws {
        var phone: [String: Value] = ["poopalz.show": try bytes(said(["quiet": [1]])), "poopalz.showSpecial": "Old"], wheel = Wheel(name: "Sam", pals: five)
        #expect(try around(wheel).isReading)
        serve(shown(&wheel), &wheel, &phone)
        #expect(try around(wheel) == .init(memory: said(["quiet": [1]]), special: "Old"))
        serve(try remembers(.init(memory: said(["quiet": [1, 2]]), special: "New"), &wheel), &wheel, &phone)
        #expect(try kept(phone) == said(["quiet": [1, 2]]) && phone["poopalz.showSpecial"] == "New")
        // He says it again each time he's shown, and that saves nothing.
        #expect(try remembers(.init(memory: said(["quiet": [1, 2]]), special: "New"), &wheel) == nil)
        var next = Wheel(name: "Sam", pals: five)
        serve(shown(&next), &next, &phone)
        #expect(try around(next) == .init(memory: said(["quiet": [1, 2]]), special: "New"))
    }

    @Test func whatCannotBeReadYetIsNotLost() throws {
        var phone: [String: Value] = ["poopalz.show": try bytes(said(["quiet": [1]]))], wheel = Wheel(name: "Sam", pals: five)
        let before = phone
        serve(shown(&wheel), &wheel, &phone, locked: "poopalz.show")
        // He comes in all the same.
        #expect(try around(wheel) == .init())
        serve(try remembers(.init(memory: said(["quiet": [4]])), &wheel), &wheel, &phone, locked: "poopalz.show")
        #expect(phone == before)
        serve(shown(&wheel), &wheel, &phone)
        #expect(try kept(phone) == said(["quiet": [1, 4]]))
        #expect(try around(wheel).memory == said(["quiet": [1, 4]]))
    }

    @Test func whatIsDamagedStartsAgain() throws {
        var phone: [String: Value] = ["poopalz.show": .fields(["$bytes": "AP8="])], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone)
        #expect(try around(wheel) == .init())
        serve(try remembers(.init(memory: said(["quiet": [4]])), &wheel), &wheel, &phone)
        #expect(try kept(phone) == said(["quiet": [4]]))
    }

    @Test func somebodyNewIsNewUntilTheyDropOne() throws {
        var phone: [String: Value] = [:], wheel = Wheel(name: "Sam", pals: five)
        serve(wheel.hear(Event(id: "drop", name: "shown", value: .fields(["first": "yes"])), now: now), &wheel, &phone)
        #expect(try around(wheel).isFirst)
        send(&wheel)
        #expect(try !around(wheel).isFirst)
    }

    // MARK: Pings, and an idea that's in

    @Test func itAsksAboutPingsAfterADropOnceMoreAndThenNeverAgain() {
        var phone: [String: Value] = ["pings": "neverAsked"], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-pings-question", wheel) == nil)
        drop(&wheel, &phone)
        #expect(said("drop-pings-question", wheel) == "Want to know when your pals poo?" && said("drop-how", wheel) == nil)
        serve(wheel.hear(Event(id: "drop-no-ping", name: "press"), now: now), &wheel, &phone)
        #expect(said("drop-pings-question", wheel) == nil && said("drop-how", wheel) != nil)
        #expect(phone["poopalz.pushAsked"] == .flag(true) && phone["poopalz.pushAskedAtDrop"] == nil)

        wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone)
        drop(&wheel, &phone)
        #expect(said("drop-pings-question", wheel) != nil)
        serve(wheel.hear(Event(id: "drop-no-ping", name: "press"), now: now), &wheel, &phone)
        #expect(phone["poopalz.pushAskedAtDrop"] == .flag(true) && phone["pings"] == "neverAsked")
        drop(&wheel, &phone)
        #expect(said("drop-pings-question", wheel) == nil)
    }

    @Test func aYesIsSavedBeforeThePhoneAsks() throws {
        var phone: [String: Value] = ["pings": "neverAsked"], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone)
        drop(&wheel, &phone)
        let saves = wheel.hear(Event(id: "drop-ping", name: "press"), now: now)
        let save = try #require(saves)
        #expect(save.work == .ask(kind: "setting-write", input: .fields(["key": "poopalz.pushAsked", "value": .flag(true)])))
        // It asks even when the save failed, and saves again the next time the page shows.
        let asks = wheel.answer(save.id, .failed("locked"), now: now)
        let ask = try #require(asks)
        #expect(ask.work == .ask(kind: "App.Pings", input: .fields(["do": "ask"])))
        // A browser's question can stay up for good, and what comes after doesn't wait for it.
        serve(shown(&wheel), &wheel, &phone)
        #expect(phone["poopalz.pushAsked"] == .flag(true))
        #expect(wheel.answer(ask.id, .value(.fields(["pings": "on"]), bytes: []), now: now) == nil)
        drop(&wheel, &phone, look: false)
        #expect(said("drop-pings-question", wheel) == nil)
    }

    @Test(arguments: ["on", "off", "unsupported"]) func itAsksOnlyWhereThePhoneNeverHas(pings: String) {
        var phone: [String: Value] = pings == "unsupported" ? [:] : ["pings": .text(pings)], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone)
        drop(&wheel, &phone)
        #expect(said("drop-pings-question", wheel) == nil)
    }

    @Test func theQuestionGoesWhenPingsWereTurnedOnInSettings() {
        var phone: [String: Value] = ["pings": "neverAsked"], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone)
        drop(&wheel, &phone)
        phone["pings"] = "on"
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-pings-question", wheel) == nil)
    }

    @Test func nobodyIsAskedWhileWhatTheySaidCannotBeRead() {
        var phone: [String: Value] = ["pings": "neverAsked"], wheel = Wheel(name: "Sam", pals: five)
        serve(shown(&wheel), &wheel, &phone, locked: "poopalz.pushAskedAtDrop")
        drop(&wheel, &phone, look: false)
        #expect(said("drop-pings-question", wheel) == nil)
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-pings-question", wheel) != nil)
    }

    @Test(arguments: [("yours", "Your idea: a poo with a little hat"), ("wanted", "You wanted this too: a poo with a little hat"), ("new", "New: his little hat")])
    func anIdeaIsSaidUntilYouLeaveAndThenItAsks(link: String, words: String) {
        var phone: [String: Value] = ["pings": "neverAsked"], wheel = Wheel(name: "Sam", pals: five)
        serve(wheel.hear(Event(id: "drop", name: "shown", value: .fields(["idea": .text(link)])), now: now), &wheel, &phone)
        #expect(said("drop-idea", wheel) == words)
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-idea", wheel) == words)
        drop(&wheel, &phone)
        #expect(said("drop-idea", wheel) == nil && said("drop-pings-question", wheel) != nil)
    }

    // MARK: Who is signed in

    /// As today's app saves them: `poopalz.account` and `poopalz.pals` as data, which a phone reads as `$bytes`.
    private func signedIn(_ id: String = "riley", signIns: String = #"["apple"]"#, kept: String? = nil) -> [String: Value] {
        func data(_ json: String) -> Value { .fields(["$bytes": .text(Data(json.utf8).base64EncodedString())]) }
        var phone = ["poopalz.account": data(#"{"findable":false,"handle":"\#(id)","id":"\#(id)","inviteCode":"abc","name":"\#(id.capitalized)","signIns":\#(signIns)}"#), "api-token": "t0ken"]
        phone["poopalz.pals"] = kept.map(data)
        return phone
    }
    private let kimAndLee = #"{"pals":[{"id":"kim","name":"Kim","since":"2026-12-22T14:05:09.120Z","streak":2},{"id":"lee","name":"Lee"}],"requests":[],"invites":[],"suggestions":[]}"#

    @Test func itsYouAndYourPalsOnceYoureSignedIn() {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee)
        #expect(said("drop-who", wheel) == "To all 2 pals" && said("drop-line", wheel)?.contains("Riley") == true)
        press("drop-choose", &wheel)
        #expect(said("drop-pal-kim", wheel) == "Kim" && said("drop-pal-felix", wheel) == nil)
    }

    @Test(arguments: [nil, #"[{"id":"kim","name":"Kim","since":"2026-12-22T14:05:09.120Z"}]"#])
    func untilItKnowsAllYourPalsItNeverSaysYouHaveNoneOrOne(kept: String?) {
        var phone = signedIn(kept: kept), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-who", wheel) == "To all your pals" && said("drop-wheel", wheel, "action") == "Send")
        #expect(said("drop-brewing", wheel) == "One brewing? Warn them\u{00A0}🚨" && said("drop-line", wheel) != nil)
        var sending = wheel
        send(&sending)
        #expect(sending.takeGo() == .open("loo", given: .fields(["kind": "goodOl", "pals": .number(-1), "name": "Riley", "drop": "1"])))
        press("drop-pal-kim", &wheel)
        #expect(said("drop-who", wheel) == (kept == nil ? "To all your pals" : "To Kim"))
        serve(shown(&wheel), &wheel, &phone, server: #"{"pals":[]}"#)
        #expect(said("drop-who", wheel) == "No pals yet. It still goes in your log.")
    }

    @Test func aServerThatCannotBeReachedTakesNoPalsAway() {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee)
        serve(shown(&wheel), &wheel, &phone)
        press("drop-pal-kim", &wheel)
        #expect(said("drop-who", wheel) == "To Kim")
    }

    /// The first one's list is still on its way when the second signs in.
    @Test func nobodyGetsAnotherPersonsPals() throws {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee)
        press("drop-pal-kim", &wheel)
        let late = serve(shown(&wheel), &wheel, &phone, holds: true)
        phone = signedIn("noa")
        func isNoas() -> Bool { said("drop-who", wheel) == "To all your pals" && said("drop-line", wheel)?.contains("Noa") == true }
        serve(shown(&wheel), &wheel, &phone)
        #expect(isNoas())
        serve(wheel.answer(try #require(late).id, answered(kimAndLee), now: now), &wheel, &phone)
        #expect(isNoas())
        phone = [:]
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-who", wheel) == "To all 2 pals" && said("drop-line", wheel)?.contains("Sam") == true)
    }

    @Test func aPhoneThatCannotSayWhoYouAreShowsNobodyMadeUp() {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone, locked: "poopalz.account")
        #expect(said("drop-who", wheel) == "To all your pals" && said("drop-line", wheel)?.contains("Your pal") == true)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee)
        #expect(said("drop-line", wheel)?.contains("Riley") == true)
        serve(shown(&wheel), &wheel, &phone, locked: "poopalz.account")
        #expect(said("drop-line", wheel)?.contains("Riley") == true)
    }

    /// Today's app asks somebody with an account from before sign-in to sign in.
    @Test func anAccountWithNoWayToSignInIsNobody() {
        var phone = signedIn(signIns: "[]"), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-line", wheel)?.contains("Sam") == true)
    }

    // MARK: Pals who have been

    private func feed(_ items: String...) -> String { #"{"items":[\#(items.joined(separator: ","))],"nextBefore":null}"# }
    /// As our server sends it, `minutes` ago.
    private func item(_ who: String, _ minutes: Double, kind: String = "stanky", mine: Bool = false) -> String {
        #"{"id":"\#(who)-\#(minutes)","from":{"id":"\#(who)","name":"\#(who.capitalized)"},"type":"\#(kind)","at":"\#(ISO8601Format.string(now.addingTimeInterval(-minutes * 60)))","mine":\#(mine),"reactions":[]}"#
    }
    private func at(_ minutes: Double) -> Double { ((now.timeIntervalSince1970 - minutes * 60) * 1000).rounded() }
    private func news(_ wheel: Wheel) throws -> [String] { try (around(wheel).news ?? []).map(\.name) }
    private func toldIt(_ minutes: Double) -> PooStage.Keeps { .init(memory: Show.Memory(), told: at(minutes)) }

    @Test func heHearsOfEachPalOnceEver() throws {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        phone["poopalz.showTold"] = .fields(["$date": .number(at(60))])
        let feed = feed(item("riley", 1, mine: true), item("kim", 30), item("lee", 5), item("kim", 10), item("ana", 60), item("bo", 3, kind: "warning"))
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee, feed: feed)
        #expect(try around(wheel).news == [.init(name: "Lee", kind: .stanky, at: at(5)), .init(name: "Kim", kind: .stanky, at: at(10))])
        serve(try remembers(toldIt(5), &wheel), &wheel, &phone)
        #expect(try news(wheel) == [] && phone["poopalz.showTold"] == .fields(["$date": .number(at(5))]))
        #expect(try remembers(toldIt(5), &wheel) == nil)
        var next = Wheel(given: .nothing, now: now)
        serve(shown(&next), &next, &phone, server: kimAndLee, feed: feed)
        #expect(try news(next) == [])
    }

    @Test func nobodyVisitsUntilWhatHeHasToldIsKnown() throws {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        phone["poopalz.showTold"] = .fields(["$date": .number(at(7))])
        let before = phone, feed = feed(item("lee", 5), item("kim", 10))
        serve(shown(&wheel), &wheel, &phone, locked: "poopalz.showTold", server: kimAndLee, feed: feed)
        #expect(try news(wheel) == [] && phone == before)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee, feed: feed)
        #expect(try news(wheel) == ["Lee"])
    }

    @Test func nobodyHearsOfAnotherPersonsPals() throws {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee, feed: feed(item("lee", 5)))
        #expect(try news(wheel) == ["Lee"])
        phone = signedIn("noa")
        let job = shown(&wheel)
        #expect(try news(wheel) == [])
        serve(job, &wheel, &phone)
        #expect(try news(wheel) == [])
        // The first one's, late.
        _ = wheel.answer("visits-1", answered(feed(item("lee", 5))), now: now)
        #expect(try news(wheel) == [])
    }

    @Test func aLateAnswerIsNotForWhoeverSignedInMeanwhile() throws {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee)
        phone = signedIn("noa")
        serve(wheel.hear(Event(id: "drop", name: "again"), now: now), &wheel, &phone)
        _ = wheel.answer("visits-1", answered(feed(item("lee", 5))), now: now)
        #expect(try news(wheel) == [])
    }

    /// A late one may be about whoever was here before.
    @Test func whenTheServerDoesntKnowYouItSignsOnlyYouOut() throws {
        let refused = Outcome.value(.fields(["status": .number(401), "body": .number(0)]), bytes: [Data("{}".utf8)])
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee)
        phone = signedIn("noa")
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee)
        _ = wheel.answer("visits-1", refused, now: now)
        let late = wheel.takeGo()
        _ = wheel.answer("visits-2", refused, now: now)
        let go = wheel.takeGo()
        #expect(late == nil && go == Leaving.go(.ended))
    }

    @Test func aLinkBringsAMadeUpPalOnceAndSavesNothing() throws {
        var phone: [String: Value] = [:], wheel = Wheel(given: .nothing, now: now)
        serve(wheel.hear(Event(id: "drop", name: "shown", value: .fields(["visit": "yes"])), now: now), &wheel, &phone)
        #expect(try news(wheel) == ["Felix"])
        let told = PooStage.Keeps(memory: Show.Memory(), toldMadeUp: at(6))
        serve(try remembers(told, &wheel), &wheel, &phone)
        #expect(try news(wheel) == [])
        phone = signedIn()
        serve(shown(&wheel), &wheel, &phone, server: kimAndLee, feed: feed(item("kim", 30)))
        serve(try remembers(told, &wheel), &wheel, &phone)
        #expect(try news(wheel) == ["Kim"] && phone["poopalz.showTold"] == nil)
    }

    // MARK: On the cover of a shut iPhone Duo

    @Test func aShutDuoShowsTheNewestDropAndATapOpensTheFeed() throws {
        var phone: [String: Value] = [:], wheel = Wheel(given: .nothing, now: now)
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-newest", wheel) == nil)
        wheel.isFoldedShut = true
        #expect(said("drop-newest", wheel) == "Felix dropped a stanky one · 6 minutes ago")
        #expect(wheel.nextChange(after: now) == now.addingTimeInterval(60) && said("drop-newest", wheel, after: 60)?.hasSuffix("7 minutes ago") == true)
        press("drop-newest", &wheel)
        #expect(wheel.takeGo() == .open("toilet"))
        wheel.isFoldedShut = false
        #expect(said("drop-newest", wheel) == nil)
    }

    @Test func shuttingItAsksWhoHasBeenSince() {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        wheel.isFoldedShut = true
        let asked = shown(&wheel)
        // Neither somebody made up nor a second look while it's finding out who you are.
        #expect(said("drop-newest", wheel) == nil && folded(&wheel) == nil)
        serve(asked, &wheel, &phone, server: kimAndLee, feed: feed(item("lee", 1500), item("kim", 20, kind: "warning"), item("riley", 10, mine: true)))
        #expect(said("drop-newest", wheel)?.hasPrefix("You dropped ") == true)
        serve(folded(&wheel), &wheel, &phone, feed: feed(item("kim", 2), item("riley", 10, mine: true)))
        #expect(said("drop-newest", wheel) == "Kim dropped a stanky one · 2 minutes ago")
        // What it had stays when there's no signal.
        serve(folded(&wheel), &wheel, &phone)
        #expect(said("drop-newest", wheel) != nil)
        // Nor does it go and come back as the app comes to the front.
        let again = shown(&wheel)
        #expect(said("drop-newest", wheel) != nil)
        serve(again, &wheel, &phone, server: kimAndLee)
        // Somebody else has signed in since.
        phone[SavedAccount.account] = .nothing
        serve(shown(&wheel), &wheel, &phone)
        #expect(said("drop-newest", wheel)?.hasPrefix("Kim") != true)
        wheel.isFoldedShut = false
        #expect(folded(&wheel) == nil)
    }

    /// 34 hours before 8 in the morning in UTC is two days ago there, and yesterday twelve hours ahead.
    @Test func itsDaysAreThePhones() {
        for (ahead, words) in [(0.0, "2 days ago"), (720, "yesterday")] {
            var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
            phone["ahead"] = .number(ahead)
            wheel.isFoldedShut = true
            serve(shown(&wheel), &wheel, &phone, server: kimAndLee, feed: feed(item("kim", 34 * 60, kind: "brick")))
            #expect(said("drop-newest", wheel) == "Kim dropped a brick · \(words)")
        }
    }

    /// An idea and the question about pings come first, and how yours was unless a pal has been since.
    @Test func oneThingAtATimeShowsOnAShutDuo() {
        var phone = signedIn(), wheel = Wheel(given: .nothing, now: now)
        wheel.isFoldedShut = true
        phone["pings"] = "neverAsked"
        func shows() -> [String] { ["drop-idea", "drop-pings-question", "drop-newest", "drop-how"].filter { said($0, wheel) != nil } }
        func look(_ feed: String, idea: Value = .nothing) { serve(wheel.hear(Event(id: "drop", name: "shown", value: idea), now: now), &wheel, &phone, server: kimAndLee, feed: feed) }
        drop(&wheel, &phone)
        look(feed(item("kim", 30)))
        #expect(shows() == ["drop-pings-question"])
        look(feed(item("kim", 30)), idea: .fields(["idea": "new"]))
        #expect(shows() == ["drop-idea"])
        _ = wheel.hear(Event(id: "ideas", name: "returned"), now: now)
        phone["pings"] = "on"
        look(feed(item("kim", 30)))
        #expect(shows() == ["drop-how"])
        look(feed(item("riley", 0, mine: true), item("kim", 30)))
        #expect(shows() == ["drop-how"])
        look(feed(item("kim", 0), item("riley", 0.1, mine: true)))
        #expect(shows() == ["drop-newest"])
        look(feed(item("riley", 0, mine: true)))
        serve(wheel.hear(Event(id: "how", name: "returned"), now: now), &wheel, &phone, feed: feed(item("riley", 0, mine: true)))
        #expect(shows() == ["drop-newest"])
    }

    private func folded(_ wheel: inout Wheel) -> Job? { wheel.hear(Event(id: "drop", name: "folded"), now: now) }

    private func answered(_ body: String) -> Outcome { .value(.fields(["status": .number(200), "body": .number(0)]), bytes: [Data(body.utf8)]) }

    /// Sends one and comes back from its loo.
    private func drop(_ wheel: inout Wheel, _ phone: inout [String: Value], look: Bool = true) {
        let job = wheel.hear(Event(id: "drop-wheel", name: "send"), now: now.addingTimeInterval(-10))
        if look { serve(job, &wheel, &phone) }
        _ = wheel.hear(Event(id: "loo", name: "returned"), now: now.addingTimeInterval(-5))
    }

    private func shown(_ wheel: inout Wheel) -> Job? { wheel.hear(Event(id: "drop", name: "shown"), now: now) }

    private func offered(_ wheel: Wheel) -> [Prop?] { nodes(wheel.page(now: now)).filter { $0.id.hasPrefix("drop-said-") }.map(\.props["label"]) }

    /// Does what the page asks for, and whatever it asks for next, as a phone that keeps settings would.
    /// With no `server`, there's no signal. One that `holds` its answer back returns the job.
    @discardableResult
    private func serve(_ job: Job?, _ wheel: inout Wheel, _ phone: inout [String: Value], locked: String? = nil, server: String? = nil, feed: String? = nil, holds: Bool = false) -> Job? {
        var next = job
        while let job = next {
            if case .ask("request", let input, _) = job.work {
                if holds { return job }
                let isFeed = input["url"] == "https://api.poopalz.com/v1/feed?limit=30"
                #expect((isFeed || input["url"] == "https://api.poopalz.com/v1/pals") && input["headers"]?["authorization"] == "Bearer t0ken" && input["headers"]?["x-poopalz-kinds"] == "any")
                next = wheel.answer(job.id, (isFeed ? feed : server).map(answered) ?? .failed("offline"), now: now)
                continue
            }
            if case .ask("key-read", let input, _) = job.work, let token = phone[input["key"]?.text ?? ""]?.text {
                next = wheel.answer(job.id, .value(.number(0), bytes: [Data(token.utf8)]), now: now)
                continue
            }
            if case .ask("App.Export", let input, _) = job.work, let times = input["at"]?.list {
                next = wheel.answer(job.id, phone["ahead"].map { ahead in .value(.fields(["minutes": .list(times.map { _ in ahead })]), bytes: []) } ?? .failed("unsupported"), now: now)
                continue
            }
            if case .ask("App.Pings", _, _) = job.work {
                next = wheel.answer(job.id, phone["pings"].map { .value(.fields(["pings": $0]), bytes: []) } ?? .failed("unsupported"), now: now)
                continue
            }
            // `OutgoingTests` has a phone that keeps files.
            if case .ask(let kind, _, _) = job.work, kind.hasPrefix("file-") || ["App.Export", "App.SendAsleep"].contains(kind) {
                next = wheel.answer(job.id, .failed("unsupported"), now: now)
                continue
            }
            guard case .ask(let kind, let input, _) = job.work, let key = input["key"]?.text else { Issue.record("asked for \(job)"); return nil }
            var outcome = Outcome.value(.nothing, bytes: [])
            if kind == "setting-write" { phone[key] = input["value"] } else { outcome = phone[key].map { .value($0, bytes: []) } ?? .failed("missing") }
            if key == locked { outcome = .failed("locked") }
            next = wheel.answer(job.id, outcome, now: now)
        }
        return nil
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
