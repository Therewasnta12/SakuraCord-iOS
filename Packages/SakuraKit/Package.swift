// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SakuraKit",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [.library(name: "SakuraKit", targets: ["SakuraKit"])],
    dependencies: [
        .package(path: "../SakuraCordModels"),
        .package(path: "../DiscordProtocol"),
        .package(path: "../SakuraCordPersistence")
    ],
    targets: [
        .target(
            name: "SakuraKit",
            dependencies: ["SakuraCordModels", "DiscordProtocol", "SakuraCordPersistence"]
        )
    ]
)
