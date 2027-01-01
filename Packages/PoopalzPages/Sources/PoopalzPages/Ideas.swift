#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Got an idea?: the suggestion board. The board is Ouro UI's own, drawn by each platform's kit as `App.IdeaBoard`. It opens on a
/// question that's waiting, or goes straight to an idea of yours that's in. Here are only its title, the way back, and where
/// "Show me" goes.
struct Ideas: Page {
    /// "Is this what you meant?", or your own words handed back to change.
    private var isOnYours = false
    private var go: Go?

    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.id, event.name) {
        case ("ideas-board", "turn"): isOnYours = event.value["yours"]?.flag ?? false
        case ("ideas-board", "open"):
            switch event.value["place"]?.text.flatMap(IdeaPlace.init) {
            case .wheel: go = .to("drop")
            case nil: break
            }
        default: break
        }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    func page(now: Date) -> Node {
        Node("Stack", "ideas", ["gap": "medium"], [
            Node("Screen.Button", "back", ["label": "Back", "variant": "plain"]),
            Node("Heading", "ideas-title", ["text": isOnYours ? "Your idea" : "Got an idea?", "level": 1]),
            Node("App.IdeaBoard", "ideas-board", [
                "label": "Idea board", "app": .text(IdeaBoard.app), "questions": .list(IdeaBoard.questions), "readBy": .list(IdeaBoard.readBy),
                "places": .list(IdeaPlace.allCases.map(\.rawValue)),
                "missing": "The idea board isn’t here yet. It’s in Poopalz on iPhone, under Me.",
            ]),
        ])
    }
}
