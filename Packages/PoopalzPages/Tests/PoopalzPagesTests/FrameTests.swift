import Foundation
import Testing
@testable import PoopalzPages

struct FrameTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func frame(_ given: Value = .nothing) -> Frame {
        Frame(given: given, now: now) { name, given, _ in Spy(name: name, given: given.text ?? "") }
    }

    private func press(_ id: String) -> Event { Event(id: id, name: "press") }

    /// What the page that's showing has heard.
    private func heard(_ frame: Frame) -> String {
        guard case .text(let heard)? = frame.page(now: now).children.last?.props["heard"] else { return "" }
        return heard
    }

    @Test func aTabStaysAsYouLeftItAndHearsEachTimeItShows() {
        var frame = frame()
        #expect(heard(frame) == "drop:")
        _ = frame.hear(press("one"), now: now)
        _ = frame.hear(press("frame-pals"), now: now)
        #expect(heard(frame) == "pals: shown")
        #expect(frame.takeSay() == "Pals")
        #expect(frame.takeSay() == nil)
        // The one you're on already does nothing.
        #expect(frame.hear(press("frame-pals"), now: now) == nil)
        #expect(heard(frame) == "pals: shown")
        _ = frame.hear(press("frame-drop"), now: now)
        #expect(heard(frame) == "drop: one shown")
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
        #expect(heard(frame) == "drop: ask answer-1/2 shown")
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

    @Test func aTabThatSendsYouToAnotherKeepsTheFrame() {
        var frame = frame()
        _ = frame.hear(press("to-feed"), now: now)
        #expect(frame.tab == .feed)
        #expect(frame.takeGo() == nil)
        #expect(heard(frame) == "toilet: shown")
        _ = frame.hear(press("to-pals-with"), now: now)
        #expect(heard(frame) == "pals+felix: shown")
    }

    /// The reply has room for one job, so the tab it sends you to hears `shown` with the next thing that happens.
    @Test func aTabThatAsksAsItLeavesLosesNeither() {
        var frame = frame()
        #expect(frame.hear(press("ask-to-feed"), now: now)?.id == "drop/1/1/2")
        #expect(frame.takeGo() == nil)
        #expect(frame.tab == .feed)
        #expect(heard(frame) == "toilet:")
        _ = frame.answer("drop/1/1/2", .failed("offline"), now: now)
        #expect(heard(frame) == "toilet: shown")
    }

    /// Brain drops the job of a page that hears `returned`.
    @Test func aTabItReturnsToCanSendYouToAnother() {
        var frame = frame()
        _ = frame.hear(Event(id: "to-feed", name: "returned"), now: now)
        #expect(frame.takeGo() == nil)
        #expect(heard(frame) == "toilet:")
        _ = frame.hear(press("one"), now: now)
        #expect(heard(frame) == "toilet: one shown")
    }

    @Test func anAnswerNeverReachesAPageThatTookItsPlace() {
        var frame = frame()
        _ = frame.hear(press("frame-pals"), now: now)
        let asked = frame.hear(press("ask"), now: now)
        _ = frame.hear(press("to-pals-with"), now: now)
        _ = frame.answer(asked?.id ?? "", .failed("offline"), now: now)
        #expect(heard(frame) == "pals+felix: shown")
    }

    private struct Spy: Page {
        var name: String
        var given: String
        var heard: [String] = []
        var go: Go?

        mutating func hear(_ event: Event, now: Date) -> Job? {
            heard.append(event.name == "press" ? event.id : event.name)
            switch event.id {
            case "open": go = .open("how")
            case "to-feed", "ask-to-feed": go = .to("toilet")
            case "to-pals-with": go = .to("pals", given: "felix")
            default: break
            }
            return event.id.hasPrefix("ask") ? Job(id: "1/2", work: .random(count: 1)) : nil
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
