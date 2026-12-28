import CoreGraphics
import Testing
@testable import Poopalz

/// How the wheel's page is laid out for its size, so who gets it and what it says are on the screen before you tap.
struct WheelSizeTests {
    private func fit(_ width: CGFloat, _ height: CGFloat, heading: CGFloat = 60, under: CGFloat = 189, line: CGFloat = 24) -> WheelScreen.Fit {
        WheelScreen.fit(page: CGSize(width: width, height: height), heading: heading, under: under, line: line)
    }
    /// What it all comes to, with the margins.
    private func height(_ fit: WheelScreen.Fit, on page: CGFloat, heading: CGFloat = 60, under: CGFloat = 189) -> CGFloat {
        (fit.hasHeading ? heading + WheelScreen.spacing : 0) + fit.wheel + (fit.isBeside ? 0 : WheelScreen.spacing + under) + 2 * WheelScreen.margin(pageHeight: page)
    }

    @Test func anOrdinaryIPhoneHasRoomForItAll() {
        #expect(fit(402, 660) == .init(wheel: 343, hasHeading: true))
    }

    @Test func theHeadingStepsAsideBeforeTheWheelGetsSmall() {
        // An iPhone SE, and one page of a Duo open wide.
        for page in [CGSize(width: 375, height: 540), CGSize(width: 440, height: 497)] {
            let fit = fit(page.width, page.height)
            #expect(!fit.hasHeading)
            #expect(fit.wheel >= WheelScreen.smallestWheel)
            #expect(height(fit, on: page.height) <= page.height)
        }
    }

    @Test func theLineUnderTheButtonNeverPushesTheButtonOffThePage() {
        // One page of a Duo open wide. Long names wrap the line, and larger text makes it taller.
        for (under, line) in [(207, 42), (250, 66)] as [(CGFloat, CGFloat)] {
            let fit = fit(440, 497, under: under, line: line)
            #expect(fit.wheel == WheelScreen.smallestWheel)
            #expect(height(fit, on: 497, under: under - line) <= 497, "all but the line fits")
        }
    }

    @Test func halfAnOpenDuoPutsTheRestBesideTheWheel() {
        let fit = fit(669, 292)
        #expect(fit == .init(wheel: 276, isBeside: true))
        #expect(height(fit, on: 292) <= 292)
        #expect(!self.fit(402, 292).isBeside, "there's no room beside it on a phone")
        #expect(self.fit(669, 292, heading: 240, under: 480) == fit, "in the largest text too: under the wheel nobody would see it")
    }

    @Test func veryLargeTextKeepsTheFullWheelAndScrolls() {
        // Shrunk to fit over it, the wheel was too small for its own words.
        #expect(fit(402, 660, heading: 240, under: 480) == .init(wheel: 362))
    }

    @Test func aTinyPageKeepsAWheelWideEnoughToTurn() {
        #expect(fit(402, 120).wheel == 208)
    }
}
