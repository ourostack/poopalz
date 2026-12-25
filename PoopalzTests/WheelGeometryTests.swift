import CoreGraphics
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
        for index in PooType.allCases.indices {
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

    /// Follows the outline round. Only the tip itself may turn sharply.
    @Test func thePointComesSmoothlyOffTheDisc() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 400)
        let outline = Teardrop(tip: 1.2).path(in: rect).cgPath
        var (last, spots) = (CGPoint.zero, [CGPoint]())
        outline.applyWithBlock { element in
            let (kind, p) = (element.pointee.type, element.pointee.points)
            switch kind {
            case .moveToPoint: last = p[0]
            case .addCurveToPoint:
                for step in 0..<50 {
                    let t = CGFloat(step) / 50, u = 1 - t
                    let (a, b, c, d) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                    spots.append(CGPoint(x: a * last.x + b * p[0].x + c * p[1].x + d * p[2].x, y: a * last.y + b * p[0].y + c * p[1].y + d * p[2].y))
                }
                last = p[2]
            default: break
            }
        }
        var sharp = 0
        for i in spots.indices {
            let (a, b, c) = (spots[i], spots[(i + 1) % spots.count], spots[(i + 2) % spots.count])
            var turn = abs(atan2(c.y - b.y, c.x - b.x) - atan2(b.y - a.y, b.x - a.x))
            if turn > .pi { turn = 2 * .pi - turn }
            if turn > 0.2 { sharp += 1; #expect(abs(b.x - 200) < 6 && b.y < 0, "a corner at \(b)") }
        }
        #expect((1...2).contains(sharp), "it still has a point")
    }

    @Test func everyKindHasOneOfAriSColours() {
        #expect(Palette.wheel.count == PooType.allCases.count)
        #expect(Palette.wheel.first == 0x9C9A1E)
        #expect(Palette.wheel.last == 0x704221)
    }

    @Test func anglesAreClockwiseFromTwelve() {
        let centre = CGPoint(x: 100, y: 100)
        #expect(abs(PooWheel.angle(of: CGPoint(x: 100, y: 0), around: centre)) < 0.001)
        #expect(abs(PooWheel.angle(of: CGPoint(x: 200, y: 100), around: centre) - 90) < 0.001)
        #expect(abs(abs(PooWheel.angle(of: CGPoint(x: 100, y: 200), around: centre)) - 180) < 0.001)
    }
}
