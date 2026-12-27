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

    @Test func aPageOfAnOpenDuoHeldWideFitsTheHeadingAndTheWheel() {
        // One page of the Duo's inner screen held wide, under its top bar and above the page buttons: about 497 pt.
        // The heading there is about 60 pt tall. The full wheel would end on the page buttons with no gap.
        let page: CGFloat = 497
        let heading: CGFloat = 60
        let slot = WheelScreen.wheelWidth(pageHeight: page, headingHeight: heading)
        #expect(slot == 387)
        #expect(heading + WheelScreen.spacing + slot + 2 * WheelScreen.margin(pageHeight: page) <= page)
    }

    @Test func aTallPageKeepsTheFullWheelUnderItsHeading() {
        #expect(WheelScreen.wheelWidth(pageHeight: 700, headingHeight: 60) == 420)
    }

    @Test func aHeadingInVeryLargeTextKeepsTheFullWheelAndScrolls() {
        // At the largest text size the heading on the open Duo is about 240 pt tall. Shrunk to fit under it, the
        // wheel was 200 pt wide and its Send button spilled out of the middle.
        #expect(WheelScreen.wheelWidth(pageHeight: 497, headingHeight: 240) == 420)
        #expect(WheelScreen.wheelWidth(pageHeight: 497, headingHeight: 400) == 420)
    }

    @Test func theWheelShrinksUnderItsHeadingOnlyWhileItStaysRoomy() {
        // 497 less 32 of margins, 18 of spacing and the heading: 320 pt is the least it shrinks to.
        #expect(WheelScreen.wheelWidth(pageHeight: 497, headingHeight: 127) == 320)
        #expect(WheelScreen.wheelWidth(pageHeight: 497, headingHeight: 128) == 420)
    }

    @Test func aShortPageHasNoHeadingToMakeRoomFor() {
        #expect(WheelScreen.wheelWidth(pageHeight: 330, headingHeight: 60) == WheelScreen.wheelWidth(pageHeight: 330))
    }

    /// Half a Duo held tall: 669 pt wide, with 292 pt of page. Under the wheel, "Something's brewing" left it 207 pt.
    @Test func brewingGoesBesideTheWheelWhereThereIsRoom() {
        let page = CGSize(width: 669, height: 292)
        #expect(WheelScreen.brewsBeside(page: page, needs: 130))
        #expect(WheelScreen.wheelWidth(pageHeight: page.height) - 8 >= 250)
        #expect(!WheelScreen.brewsBeside(page: page, needs: 330), "the largest text needs the room under it")
        #expect(!WheelScreen.brewsBeside(page: CGSize(width: 402, height: 245), needs: 130))
        #expect(!WheelScreen.brewsBeside(page: CGSize(width: 669, height: 700), needs: 130), "taller pages have room under it")
    }

    @Test func aTinyPageKeepsAWheelWideEnoughToTurn() {
        #expect(WheelScreen.wheelWidth(pageHeight: 120) - 8 == 200)
    }
}
