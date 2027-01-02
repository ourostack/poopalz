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
        .package(path: "../PoopalzLog"),
        .package(url: "https://github.com/ourostack/app-services", exact: "0.5.0"),
    ],
    targets: [
        .target(name: "PoopalzPages", dependencies: [
            .product(name: "PoopalzRules", package: "PoopalzCore"),
            .product(name: "Locks", package: "PoopalzLog"),
            .product(name: "AccountRules", package: "app-services"),
        ], plugins: ["ListPages"]),
        .executableTarget(name: "PageList"),
        .plugin(name: "ListPages", capability: .buildTool(), dependencies: ["PageList"]),
        .target(name: "PagesDoorJava"),
        .target(name: "PagesDoor", dependencies: ["PoopalzPages", "PagesDoorJava"]),
        // Here and not on the command line, which would also link PageList with them, for the machine that builds.
        .executableTarget(name: "PagesWeb", dependencies: ["PagesDoor"], linkerSettings: [
            .unsafeFlags(["-Xclang-linker", "-mexec-model=reactor", "-Xlinker", "--export-if-defined=__main_argc_argv", "-Xlinker", "-s"], .when(platforms: [.wasi])),
        ]),
        // Today's app reads what the pages save with PoopalzCore.
        .testTarget(name: "PoopalzPagesTests", dependencies: ["PoopalzPages", "PagesDoor", .product(name: "PoopalzCore", package: "PoopalzCore", condition: .when(platforms: [.macOS]))]),
    ]
)
