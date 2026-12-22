import CoreGraphics
import Testing
@testable import Poopalz

/// How big the wheel is drawn for the height of its page.
struct WheelSizeTests {
    @Test func anOrdinaryIPhoneKeepsTheFullWheel() {
        #expect(WheelScreen.wheelWidth(pageHeight: 700) == 420)
        #expect(WheelScreen.margin(pageHeight: 700) == 16)
    }

    @Test func halfAnOpenDuoFitsTheWheelWithItsMargins() {
        // The lower half of the Duo's inner screen held tall, under its top bar and above the page buttons.
        let page: CGFloat = 330
        let slot = WheelScreen.wheelWidth(pageHeight: page)
        #expect(slot + 2 * WheelScreen.margin(pageHeight: page) <= page)
        #expect(slot - 8 >= 200)
    }

    @Test func theShortestTestedPageStillFits() {
        // An iPhone 17 Pro asked for the tall layout (UI tests): about 245 pt of page.
        let page: CGFloat = 245
        let slot = WheelScreen.wheelWidth(pageHeight: page)
        #expect(slot == 229)
        #expect(slot + 2 * WheelScreen.margin(pageHeight: page) <= page)
    }

    @Test func aTinyPageKeepsAWheelWideEnoughToTurn() {
        #expect(WheelScreen.wheelWidth(pageHeight: 120) - 8 == 200)
    }
}
