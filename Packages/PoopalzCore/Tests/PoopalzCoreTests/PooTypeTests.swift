import Foundation
import Testing
@testable import PoopalzCore

@Test func everyKindLooksDifferent() {
    #expect(PooType.onTheWheel.count == 13)
    #expect(Set(PooType.allCases.map(\.emoji)).count == 15)
}

@Test func everyKindHasItsLines() {
    for kind in PooType.allCases { #expect(Says.count(for: kind) == 5, "\(kind)") }
}

/// It came off the wheel. The ones already sent, and any from an older app, are still 🍕.
@Test func anOldPizzaIsStillAPizza() throws {
    #expect(!PooType.onTheWheel.contains(.pizza))
    #expect(try JSONDecoder().decode([PooType].self, from: Data(#"["pizza"]"#.utf8)).map(\.emoji) == ["🍕"])
    #expect(Says.line(0, for: .pizza, name: "Ari") != "")
}
