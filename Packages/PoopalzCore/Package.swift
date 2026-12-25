// swift-tools-version: 6.2
// Poopalz's pure logic: the poo types, the private log, streaks and the gut report. No UI, so `swift test` proves it on a Mac.
import PackageDescription

let package = Package(
    name: "PoopalzCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "PoopalzCore", targets: ["PoopalzCore"])],
    targets: [
        .target(name: "PoopalzCore", resources: [.process("Resources")]),
        .testTarget(name: "PoopalzCoreTests", dependencies: ["PoopalzCore"]),
    ]
)
