// swift-tools-version: 6.2
// Your private log's locks, the same on iPhone, Android and the web. api/LOG-FORMAT.md is what they make.
import PackageDescription

let package = Package(
    name: "PoopalzLog",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "Locks", targets: ["Locks"])],
    dependencies: [
        .package(path: "../PoopalzCore"),
        // On Apple's systems this is CryptoKit itself.
        .package(url: "https://github.com/apple/swift-crypto", exact: "5.4.0"),
    ],
    targets: [
        // Raw DEFLATE, from https://github.com/richgel999/miniz/releases/tag/3.1.2 as released.
        .target(name: "Miniz", exclude: ["LICENSE"], cSettings: [
            .define("MINIZ_NO_STDIO"), .define("MINIZ_NO_TIME"), .define("MINIZ_NO_ARCHIVE_APIS"), .define("MINIZ_NO_ZLIB_APIS"),
        ]),
        .target(name: "Locks", dependencies: ["Miniz", .product(name: "Crypto", package: "swift-crypto")]),
        // On a Mac, the iPhone app's own code opens what this locked.
        .testTarget(name: "LogTests", dependencies: ["Locks", .product(name: "PoopalzCore", package: "PoopalzCore", condition: .when(platforms: [.iOS, .macOS]))]),
    ]
)
