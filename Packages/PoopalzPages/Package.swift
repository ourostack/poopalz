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
        // On Apple's systems this is CryptoKit itself.
        .package(url: "https://github.com/apple/swift-crypto", exact: "5.4.0"),
    ],
    targets: [
        .target(name: "PoopalzPages", dependencies: [
            .product(name: "PoopalzRules", package: "PoopalzCore"),
            .product(name: "AccountRules", package: "app-services"),
        ]),
        // Raw DEFLATE, from https://github.com/richgel999/miniz/releases/tag/3.1.2 as released.
        .target(name: "Miniz", exclude: ["LICENSE"], cSettings: [
            .define("MINIZ_NO_STDIO"), .define("MINIZ_NO_TIME"), .define("MINIZ_NO_ARCHIVE_APIS"), .define("MINIZ_NO_ZLIB_APIS"),
        ]),
        .target(name: "Locks", dependencies: ["Miniz", .product(name: "Crypto", package: "swift-crypto")]),
        .testTarget(name: "LocksTests", dependencies: ["Locks"]),
        .target(name: "PagesDoorJava"),
        .target(name: "PagesDoor", dependencies: ["PoopalzPages", "PagesDoorJava"]),
        .executableTarget(name: "PagesWeb", dependencies: ["PagesDoor"]),
        .testTarget(name: "PoopalzPagesTests", dependencies: ["PoopalzPages", "PagesDoor"]),
    ]
)
