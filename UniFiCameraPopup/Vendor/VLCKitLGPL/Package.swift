// swift-tools-version: 5.7
// VLCKit 3.7.5 (libvlc 3.0.24) without GPL modules, built by scripts/vlckit/build-vlckit-lgpl.sh.
// Replaces github.com/tylerjonesio/vlckit-spm: same product and module name (VLCKitSPM), so the
// app keeps `import VLCKitSPM`. VLCKit.xcframework is git-ignored; scripts/vlckit/fetch-vlckit.sh
// puts it here and checks its sha256 list.
import Foundation
import PackageDescription

let xcframework = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("VLCKit.xcframework")
guard FileManager.default.fileExists(atPath: xcframework.appendingPathComponent("Info.plist").path) else {
    fatalError("""
        VLCKit.xcframework is missing in \(xcframework.deletingLastPathComponent().path).
        Run UniFiCameraPopup/scripts/vlckit/fetch-vlckit.sh first (copies the LGPL build from \
        ~/.snackbits/mac/vlckit or $VLCKIT_LGPL_DIR and checks its sha256 list).
        """)
}

let package = Package(
    name: "VLCKitLGPL",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "VLCKitSPM", targets: ["VLCKitSPM"]),
    ],
    targets: [
        .binaryTarget(name: "VLCKit", path: "VLCKit.xcframework"),
        .target(
            name: "VLCKitSPM",
            dependencies: ["VLCKit"],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedLibrary("iconv"),
            ]),
    ]
)
