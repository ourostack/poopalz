// swift-tools-version: 6.2
// Poopalz's pages, described once here and drawn by Ouro UI's own native parts on iPhone, Android and the web.
import PackageDescription

let package = Package(
    name: "PoopalzPages",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "PoopalzPages", targets: ["PoopalzPages"]),
        .library(name: "PagesDoor", type: .dynamic, targets: ["PagesDoor"]),
        .executable(name: "PagesWeb", targets: ["PagesWeb"]),
    ],
    dependencies: [
        .package(path: "../PoopalzCore"),
        .package(url: "https://github.com/ourostack/app-services", exact: "0.5.0"),
    ],
    targets: [
        .target(name: "PoopalzPages", dependencies: [
            .product(name: "PoopalzRules", package: "PoopalzCore"),
            .product(name: "AccountRules", package: "app-services"),
        ], plugins: ["ListPages"]),
        .executableTarget(name: "PageList"),
        .plugin(name: "ListPages", capability: .buildTool(), dependencies: ["PageList"]),
        .target(name: "PagesDoorJava"),
        .target(name: "PagesDoor", dependencies: ["PoopalzPages", "PagesDoorJava"]),
        .executableTarget(name: "PagesWeb", dependencies: ["PagesDoor"]),
        .testTarget(name: "PoopalzPagesTests", dependencies: ["PoopalzPages", "PagesDoor"]),
    ]
)
