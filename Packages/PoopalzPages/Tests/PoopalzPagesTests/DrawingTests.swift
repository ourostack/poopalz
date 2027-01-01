import Foundation
import Testing
@testable import PoopalzPages

@Suite struct DrawingTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let picture = Value.text("data:image/png;base64,AAAA")

    @Test func doneTakesThePictureBackToWhoeverAsked() {
        var drawing = Drawing(given: .fields(["paper": "paper-2"]), now: now)
        #expect(drawing.page(now: now).children.map(\.id) == ["paper-2"])
        #expect(drawing.hear(Event(id: "paper-2", name: "done", value: .fields(["picture": picture])), now: now) == nil)
        #expect(drawing.takeGo() == .back(said: .fields(["picture": picture])))
        #expect(drawing.takeGo() == nil)
    }

    @Test func puttingItAwayBringsNothing() {
        var drawing = Drawing(given: .nothing, now: now)
        _ = drawing.hear(Event(id: "drawing", name: "close"), now: now)
        #expect(drawing.takeGo() == .back())
    }

    @Test func aPictureFromAnotherPaperIsNotThisOne() {
        var drawing = Drawing(given: .fields(["paper": "paper-2"]), now: now)
        _ = drawing.hear(Event(id: "paper-1", name: "done", value: .fields(["picture": picture])), now: now)
        #expect(drawing.takeGo() == nil)
    }
}
