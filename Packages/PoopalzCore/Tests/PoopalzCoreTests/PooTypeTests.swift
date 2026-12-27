import Testing
@testable import PoopalzCore

@Test func everyKindLooksDifferent() {
    #expect(PooType.onTheWheel.count == 14)
    #expect(Set(PooType.allCases.map(\.emoji)).count == 15)
}

@Test func everyKindHasItsLines() {
    for kind in PooType.allCases { #expect(Says.count(for: kind) == 5, "\(kind)") }
}
