import CoreGraphics
import Testing
@testable import Poopalz

/// How the wheel's page is laid out for its size, so who gets it and what it says are on the screen before you tap.
struct WheelSizeTests {
    private func fit(_ width: CGFloat, _ height: CGFloat, voice: CGFloat = 77, under: CGFloat = 148) -> WheelScreen.Fit {
        WheelScreen.fit(page: CGSize(width: width, height: height), voice: voice, under: under)
    }
    /// What it all comes to, with the margins.
    private func height(_ fit: WheelScreen.Fit, on page: CGFloat, voice: CGFloat = 77, under: CGFloat = 148) -> CGFloat {
        fit.wheel + (fit.isBeside ? 0 : voice + under + 2 * WheelScreen.spacing) + 2 * WheelScreen.margin(pageHeight: page)
    }

    @Test func anOrdinaryIPhoneHasRoomForTheWholeWheel() {
        #expect(fit(402, 660) == .init(wheel: 362))
    }

    @Test func theWheelGivesWayBeforeAnythingIsPushedOffThePage() {
        // An iPhone SE, one page of a Duo open wide, and a Duo shut, which has the newest drop under it too. Shut, there's room
        // as well for the one that's waiting for a signal, or for a question and its buttons. "Your idea" takes two lines, and a frame
        // where the page is tall enough.
        for (page, under) in [(CGSize(width: 375, height: 540), 202), (CGSize(width: 440, height: 497), 188), (CGSize(width: 466, height: 530), 196), (CGSize(width: 466, height: 530), 218), (CGSize(width: 466, height: 530), 224)] as [(CGSize, CGFloat)] {
            let fit = fit(page.width, page.height, under: under)
            #expect(fit.wheel >= WheelScreen.smallestWheel)
            #expect(height(fit, on: page.height, under: under) <= page.height)
        }
    }

    @Test func theWheelStaysWideEnoughToTurnWithALotUnderIt() {
        #expect(fit(440, 497, under: 300).wheel == WheelScreen.smallestWheel)
    }

    @Test func halfAnOpenDuoPutsTheRestBesideTheWheel() {
        let fit = fit(669, 292)
        #expect(fit == .init(wheel: 280, isBeside: true))
        #expect(height(fit, on: 292) <= 292)
        #expect(!self.fit(402, 292).isBeside, "there's no room beside it on a phone")
        #expect(self.fit(669, 292, voice: 120, under: .infinity) == fit, "in the largest text too: under the wheel nobody would see it")
    }

    @Test func veryLargeTextKeepsTheFullWheelAndScrolls() {
        #expect(fit(402, 660, voice: 120, under: .infinity) == .init(wheel: 362))
    }

    @Test func aTinyPageKeepsAWheelWideEnoughToTurn() {
        #expect(fit(402, 120).wheel == 208)
    }
}
