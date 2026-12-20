import Testing
@testable import PoopalzCore

@Test func theWheelHasThirteenKinds() {
    #expect(PooType.allCases.count == 13)
    #expect(Set(PooType.allCases.map(\.emoji)).count == 13)
}
