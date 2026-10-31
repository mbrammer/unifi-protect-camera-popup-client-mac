// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AppCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AppCore", targets: ["AppCore"])
    ],
    targets: [
        .target(name: "AppCore"),
        // Test tool for android/scripts/transfer-e2e.sh: builds a transfer blob from an envelope fixture.
        .executableTarget(name: "transfer-blob", dependencies: ["AppCore"]),
        // Fixtures are read from the source tree (and written there once by the known-vector test).
        .testTarget(name: "AppCoreTests", dependencies: ["AppCore"], exclude: ["Fixtures"])
    ]
)
