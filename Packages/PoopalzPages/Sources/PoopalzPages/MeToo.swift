#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Me too!, or what a 🚨 turned out to be: the wheel again, and its middle sends it once you've picked. It goes back saying
/// the `kind`, or nothing when you change your mind.
struct MeToo: Page {
    /// It was brewing, and your pals have been told that already.
    private let isLanding: Bool
    /// How many you tell.
    private let pals: Int
    private var kind = PooType.goodOl
    /// One stray tap on the middle would tell everybody, so it waits for a pick, even of the one it's on.
    private var isPicked = false
    private var go: Go?

    init(given: Value, now: Date) {
        isLanding = given["landing"]?.flag ?? false
        pals = given["pals"]?.number.flatMap { Int(exactly: $0) } ?? 2
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        guard event.id == "metoo-wheel" else { return nil }
        if event.name == "pick", let kind = PooType(picked: event) { (self.kind, isPicked) = (kind, true) }
        if event.name == "send", isPicked { go = .back(said: .fields(["kind": .text(kind.rawValue)])) }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    func page(now: Date) -> Node {
        Node("Stack", "metoo", ["gap": "medium"], [
            Node("Heading", "metoo-title", ["text": isLanding ? "What is it?" : pals == 1 ? "Tell your pal" : "Tell all your pals", "level": 1]),
            wheelOfKinds("metoo-wheel", on: kind, action: isLanding ? "That's it" : "Send it", prompt: isPicked ? nil : "Pick one"),
            Node("Screen.Button", "back", ["label": "Never mind", "variant": "plain"]),
        ])
    }
}
