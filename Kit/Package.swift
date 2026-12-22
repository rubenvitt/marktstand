// swift-tools-version: 6.2
import PackageDescription

// Core: Fachlogik, nur Foundation. Store: SQLite und iCloud-Abgleich. Design: SwiftUI-Bausteine.
let package = Package(
    name: "Kit",
    defaultLocalization: "de",
    platforms: [.iOS(.v26), .watchOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "MarktstandCore", targets: ["MarktstandCore"]),
        .library(name: "MarktstandStore", targets: ["MarktstandStore"]),
        .library(name: "MarktstandDesign", targets: ["MarktstandDesign"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.12.1"),
    ],
    targets: [
        .target(name: "MarktstandCore", resources: [.copy("Resources/catalog.json")]),
        .target(
            name: "MarktstandStore",
            dependencies: ["MarktstandCore", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .target(name: "MarktstandDesign", dependencies: ["MarktstandCore"], resources: [.copy("Resources/Icons")]),
        .testTarget(name: "MarktstandCoreTests", dependencies: ["MarktstandCore"]),
        .testTarget(name: "MarktstandDesignTests", dependencies: ["MarktstandDesign"]),
        .testTarget(name: "MarktstandStoreTests", dependencies: ["MarktstandStore"]),
    ],
    swiftLanguageModes: [.v6]
)
