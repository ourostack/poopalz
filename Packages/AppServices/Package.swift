// swift-tools-version: 6.1
import PackageDescription

// Sign-in and crash reporting with no Poopalz in them, so Spoonjoy and Anyhoo can share this package once it has a
// repository of its own. Keep app names, screens and Ouro UI out of it.
let package = Package(
    name: "AppServices",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "AccountKit", targets: ["AccountKit"]),
        .library(name: "DiagnosticsKit", targets: ["DiagnosticsKit"]),
    ],
    targets: [
        .target(name: "AccountKit"),
        .target(name: "DiagnosticsKit"),
        .testTarget(name: "AccountKitTests", dependencies: ["AccountKit"]),
        .testTarget(name: "DiagnosticsKitTests", dependencies: ["DiagnosticsKit"]),
    ],
    swiftLanguageModes: [.v6]
)
