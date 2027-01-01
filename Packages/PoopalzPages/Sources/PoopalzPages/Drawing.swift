#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A drawing: a reaction you draw with your finger. It's sent as it's drawn, by the page that opened this one, which hears
/// `picture` when this goes back: a `data:image/png;base64,` address. Put away without Done, it brings nothing.
struct Drawing: Page {
    /// The kit keeps what's on each paper by this, so the same one has its lines when you come back, and a new one is blank.
    private let paper: String
    private var next: Go?

    /// `paper` is which one to draw on. Whoever opens this gives a new one once a drawing is on its way, so you can start
    /// another, and the old one again if it couldn't be sent and nothing is on the new one.
    init(given: Value, now: Date) { paper = given["paper"]?.text ?? "drawing-paper" }

    func page(now: Date) -> Node {
        Node("Screen.Sheet", "drawing", ["title": "Draw your own", "height": "full"], [
            Node("Screen.DrawingPad", paper, ["label": "Draw your own", "paper": "#e7e0d5"]),
        ])
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.id, event.name) {
        case ("drawing", "close"): next = .back()
        case (paper, "done"): if let picture = event.value["picture"]?.text { next = .back(said: .fields(["picture": .text(picture)])) }
        default: break
        }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { next = nil }
        return next
    }
}
