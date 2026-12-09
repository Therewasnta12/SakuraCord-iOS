// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SakuraSigner",
    platforms: [.iOS(.v27)],
    products: [.library(name: "SakuraSigner", targets: ["SakuraSigner"])],
    targets: [
        // Built by `build.sh`.
        .binaryTarget(name: "CSakuraSigner", path: "SakuraSigner.xcframework"),
        .target(
            name: "SakuraSigner",
            dependencies: ["CSakuraSigner"],
            // The Rust TLS stack verifies certificates through the system trust store.
            linkerSettings: [.linkedFramework("Security"), .linkedFramework("CoreFoundation")]
        ),
    ]
)
