// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LGUtilityCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LGUtilityCore", targets: ["LGUtilityCore"]),
    ],
    targets: [
        .target(name: "LGUtilityCore"),
        .testTarget(name: "LGUtilityCoreTests", dependencies: ["LGUtilityCore"]),
    ],
    swiftLanguageModes: [.v5]
)
