// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SplitPass",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "SplitPass", targets: ["SplitPass"])],
    targets: [
        .target(name: "SplitPassCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "SplitPass", dependencies: ["SplitPassCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "SplitPassCoreTests", dependencies: ["SplitPassCore"]),
    ]
)
