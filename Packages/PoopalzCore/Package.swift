// swift-tools-version: 6.2
// Poopalz's pure logic: the poo types, the private log, streaks and the gut report. No UI, so `swift test` proves it on a Mac.
import PackageDescription

let package = Package(
    name: "PoopalzCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "PoopalzCore", targets: ["PoopalzCore"]),
        // The rules the pages drawn on every platform need. Nothing in it may be Apple's alone.
        .library(name: "PoopalzRules", targets: ["PoopalzRules"]),
    ],
    targets: [
        .target(name: "PoopalzRules"),
        .target(name: "PoopalzCore", dependencies: ["PoopalzRules"], resources: [.process("Resources")]),
        .testTarget(name: "PoopalzCoreTests", dependencies: ["PoopalzCore"]),
    ]
)
