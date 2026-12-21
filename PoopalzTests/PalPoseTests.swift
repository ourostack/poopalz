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
}
