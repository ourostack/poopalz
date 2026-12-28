// swift-tools-version: 6.1
import PackageDescription

// Sign-in, crash reporting and showing a server it's the real app, with no Poopalz in them, so Spoonjoy and Anyhoo can
// share this package once it has a repository of its own. Keep app names, screens and Ouro UI out of it.
let package = Package(
    name: "AppServices",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "AccountKit", targets: ["AccountKit"]),
        .library(name: "AppProofKit", targets: ["AppProofKit"]),
        .library(name: "DiagnosticsKit", targets: ["DiagnosticsKit"]),
    ],
    targets: [
        .target(name: "AccountKit"),
        .target(name: "AppProofKit"),
        .target(name: "DiagnosticsKit"),
        .testTarget(name: "AccountKitTests", dependencies: ["AccountKit"]),
        .testTarget(name: "AppProofKitTests", dependencies: ["AppProofKit"]),
        .testTarget(name: "DiagnosticsKitTests", dependencies: ["DiagnosticsKit"]),
    ],
    swiftLanguageModes: [.v6]
)
