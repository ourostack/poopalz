// swift-tools-version: 6.2
import PackageDescription
let lean: [SwiftSetting] = [.define("LEAN")]
let package = Package(name: "SwiftBrain", targets: [
    .target(name: "Rules", swiftSettings: lean),
    .executableTarget(name: "Speed", dependencies: ["Rules"], swiftSettings: lean),
    .target(name: "Door", swiftSettings: [.enableUpcomingFeature("NonisolatedNonsendingByDefault"), .enableExperimentalFeature("Extern")]),
    .executableTarget(name: "DoorTry", dependencies: ["Door"]),
    .executableTarget(name: "DoorWeb", dependencies: ["Door"]),
])
