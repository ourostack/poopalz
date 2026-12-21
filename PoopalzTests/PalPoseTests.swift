import Testing
import UIKit
@testable import Poopalz

/// Every pose the app names is in the asset catalog, and the single pals share one frame so swaps never shift layout.
@MainActor
struct PalPoseTests {
    @Test(arguments: PalPose.allCases) func everyPoseIsInTheCatalog(pose: PalPose) {
        #expect(UIImage(named: pose.rawValue) != nil, "missing \(pose.rawValue)")
    }

    @Test func singlePalsShareOneFrame() throws {
        let sizes = try PalPose.allCases.filter { $0 != .highFive }.map { pose in
            try #require(UIImage(named: pose.rawValue)).size
        }
        #expect(Set(sizes.map { "\($0.width)x\($0.height)" }).count == 1, "\(sizes)")
    }

    @Test func highFiveAspectMatchesTheArt() throws {
        let size = try #require(UIImage(named: PalPose.highFive.rawValue)).size
        #expect(abs(size.width / size.height - PalPose.highFiveAspect) < 0.01, "\(size)")
    }

    /// iOS draws the launch image at its point size, centred, and never scales it down, so it has to fit the
    /// narrowest iPhone (the 320pt-wide SE) with room either side.
    @Test func launchArtFitsTheNarrowestPhone() throws {
        let size = try #require(UIImage(named: "LaunchArt")).size
        #expect(size.width <= 320 - 2 * 20, "LaunchArt is \(size.width)pt wide")
        #expect(size.width >= 240, "LaunchArt is \(size.width)pt wide: too small to read as the pals")
    }
}
