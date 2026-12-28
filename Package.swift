// swift-tools-version: 6.2
import PackageDescription
let lean: [SwiftSetting] = Context.environment["LEAN"] == nil ? [] : [.define("LEAN")]
let package = Package(name: "SwiftBrain", targets: [
    .target(name: "Rules", swiftSettings: lean),
    .executableTarget(name: "Speed", dependencies: ["Rules"], swiftSettings: lean),
    .executableTarget(name: "Empty"),
])
