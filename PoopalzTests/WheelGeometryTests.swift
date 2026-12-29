import CoreGraphics
import OuroFeelCore
import SwiftUI
import Testing
@testable import Poopalz
import PoopalzCore

/// The wheel must turn about its own middle at every size: the ring's slices together make a disc centred in their
/// rect, the teal centre's disc is centred too, and each kind has one of Ari's colours.
struct WheelGeometryTests {
    static let sizes = [CGSize(width: 320, height: 320), CGSize(width: 402, height: 402), CGSize(width: 390, height: 520), CGSize(width: 600, height: 280)]

    @Test(arguments: sizes) func theRingIsCentredInItsRect(size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        var bounds = CGRect.null
        for index in PooWheel.types.indices {
            let angle = Double(index) * PooWheel.segment
            let slice = RingSlice(start: .degrees(angle - PooWheel.segment / 2 - 90), end: .degrees(angle + PooWheel.segment / 2 - 90),
                                  innerRatio: PooWheel.innerRatio)
            bounds = bounds.union(slice.path(in: rect).boundingRect)
        }
        let side = min(size.width, size.height)
        #expect(abs(bounds.midX - rect.midX) < 0.5)
        #expect(abs(bounds.midY - rect.midY) < 0.5)
        #expect(abs(bounds.width - side) < 0.5)
        #expect(abs(bounds.height - side) < 0.5)
    }

    @Test(arguments: sizes) func theCentreDiscSharesTheMiddle(size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        let drop = Teardrop(tip: 1.2).path(in: rect).boundingRect
        let r = min(size.width, size.height) / 2
        #expect(abs(drop.midX - rect.midX) < 0.5)
        // The round part reaches r below the middle; the point reaches 1.2r above it.
        #expect(abs(drop.maxY - (rect.midY + r)) < 0.5)
        #expect(abs(drop.minY - (rect.midY - 1.2 * r)) < 0.5)
    }

    /// The point comes smoothly off the disc, and the slices have no odd corners.
    @Test func curvesMeetSmoothly() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 400)
        let slice = RingSlice(start: .degrees(0), end: .degrees(PooWheel.segment), innerRatio: PooWheel.innerRatio)
        for (name, path) in [("Teardrop", Teardrop(tip: 1.2).path(in: rect)), ("RingSlice", slice.path(in: rect))] {
            let result = FeelOutline.check(path.cgPath, named: name)
            #expect(result.passed, "\(result)")
        }
    }

    @Test func everyKindHasOneOfAriSColours() {
        let colours = PooWheel.types.map { Show.color(of: $0).hex }
        #expect(Set(colours).count == colours.count, "two kinds share a colour")
        // His five friend-row colours are among them.
        for his in [0x4EAC63, 0x6B8166, 0x61AFAE, 0x51554D, 0x9C9B00] as [UInt32] { #expect(colours.contains(his)) }
    }

    @Test func anglesAreClockwiseFromTwelve() {
        let centre = CGPoint(x: 100, y: 100)
        #expect(abs(PooWheel.angle(of: CGPoint(x: 100, y: 0), around: centre)) < 0.001)
        #expect(abs(PooWheel.angle(of: CGPoint(x: 200, y: 100), around: centre) - 90) < 0.001)
        #expect(abs(abs(PooWheel.angle(of: CGPoint(x: 100, y: 200), around: centre)) - 180) < 0.001)
    }
}
