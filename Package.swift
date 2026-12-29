// swift-tools-version: 6.2
import PackageDescription
// Apple's tools have no FoundationEssentials to import by name, so a Mac builds with FULL=1.
let lean: [SwiftSetting] = Context.environment["FULL"] == nil ? [.define("LEAN")] : []
let package = Package(name: "SwiftBrain", platforms: [.macOS(.v15)], targets: [
    .target(name: "Rules", swiftSettings: lean),
    .executableTarget(name: "Speed", dependencies: ["Rules"], swiftSettings: lean),
    .executableTarget(name: "KeepTry", dependencies: ["Rules"], swiftSettings: lean),
    .target(name: "Door", swiftSettings: [.enableUpcomingFeature("NonisolatedNonsendingByDefault"), .enableExperimentalFeature("Extern")]),
    .executableTarget(name: "DoorTry", dependencies: ["Door"]),
    .executableTarget(name: "DoorWeb", dependencies: ["Door"]),
])
