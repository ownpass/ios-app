// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "OwnPassCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "OwnPassCore", targets: ["OwnPassCore"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0"..<"6.0.0"),
        .package(url: "https://github.com/jedisct1/swift-sodium.git", from: "0.12.0"),
    ],
    targets: [
        .target(
            name: "OwnPassCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "Clibsodium", package: "swift-sodium"),
            ],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "OwnPassCoreTests", dependencies: ["OwnPassCore"]),
    ],
    swiftLanguageModes: [.v5]
)
