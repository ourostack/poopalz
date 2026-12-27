import Testing
@testable import PoopalzCore

@Suite struct TheBridge {
    @Test(arguments: [PooType.baby, .brick])
    func hardOnes(type: PooType) {
        #expect(type.hint.bristol == 1...2)
        #expect(type.hint.form == .hard)
    }

    @Test(arguments: [PooType.perfect, .goodOl])
    func theGoodOnesAreInTheMiddle(type: PooType) {
        #expect(type.hint.bristol == 3...4)
        #expect(type.hint.form == .middle)
    }

    @Test func wateryIsLoose() {
        #expect(PooType.watery.hint.bristol == 6...7)
        #expect(PooType.watery.hint.form == .loose)
    }

    @Test(arguments: [PooType.explosive, .warning])
    func urgentOnesMeanUrgency(type: PooType) {
        #expect(type.hint.urgency)
        #expect(type.hint.form == nil)
    }

    @Test func theRestOfTheTable() {
        #expect(PooType.spicy.hint.burning)
        #expect(PooType.giant.hint.largeVolume)
        #expect(PooType.gassy.hint.bloating)
        #expect(PooType.coffee.hint.trigger == .coffee)
        #expect(PooType.pizza.hint.trigger == .food)
        #expect(PooType.beer.hint.trigger == .alcohol)
        #expect(PooType.stanky.hint == GutHint())
        #expect(PooType.splash.hint == GutHint())
    }

    @Test func everyTypeHasAName() {
        #expect(Set(PooType.allCases.map(\.name)).count == PooType.allCases.count)
        #expect(PooType.goodOl.name == "Good ol'")
    }

    @Test func bristolBandsFollowRomeIV() {
        #expect(BristolType.allCases.map(\.form) == [.hard, .hard, .middle, .middle, .middle, .loose, .loose])
        #expect(BristolType.allCases.count == 7)
    }

    @Test func onlyPainIsNotARedFlagOnItsOwn() {
        #expect(GutNotice.allCases.filter(\.isRedFlag) == [.blood, .black, .pale])
    }

    @Test func aBristolPickBeatsTheWheelHint() {
        let entry = GutLogEntry(type: .baby, at: .now, bristol: .six)
        #expect(entry.form == .loose)
        #expect(GutLogEntry(type: .baby, at: .now).form == .hard)
        #expect(GutLogEntry(type: .stanky, at: .now).form == nil)
    }
}
