// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TapDeck",
    platforms: [.macOS(.v13)],
    targets: [
        // Thin C shim that loads Apple's MultitouchSupport framework at runtime (dlopen),
        // so no private framework has to be linked at build time.
        .target(
            name: "CMultitouch",
            path: "Sources/CMultitouch",
            linkerSettings: [.linkedFramework("CoreFoundation"), .linkedFramework("IOKit"), .linkedFramework("CoreGraphics")]
        ),
        .executableTarget(
            name: "TapDeck",
            dependencies: ["CMultitouch"],
            path: "Sources/TapDeck"
        ),
    ]
)
