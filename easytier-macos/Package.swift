// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EasyTierMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "EasyTierMac", targets: ["EasyTierMac"])],
    targets: [
        .target(name: "EasyTierKit"),
        .executableTarget(name: "EasyTierMac", dependencies: ["EasyTierKit"], resources: [.process("Resources")]),
        .testTarget(name: "EasyTierKitTests", dependencies: ["EasyTierKit"]),
        .testTarget(name: "EasyTierMacTests", dependencies: ["EasyTierMac", "EasyTierKit"])
    ],
    swiftLanguageModes: [.v5]
)
