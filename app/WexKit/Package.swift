// swift-tools-version: 6.2
import PackageDescription

// WexKit: the Wex app's core, shared by the iOS app and tests.
//
// - WexProtocol: wire types (pure Swift, builds everywhere).
// - Ghostty: Swift wrapper over libghostty-vt's C API.
// - WexClient: the app's view of a server: block mirrors fed by the data channel.
//
// libghostty-vt comes from scripts/build-libghostty.sh at the pinned Ghostty commit:
// an xcframework on Apple platforms, a static library on Linux (for running tests there).

#if os(Linux)
let ghosttyVt: Target = .target(
    name: "GhosttyVt",
    path: "Vendor/linux",
    exclude: ["lib"],
    publicHeadersPath: "include",
    linkerSettings: [
        .unsafeFlags(["-L\(Context.packageDirectory)/Vendor/linux/lib"]),
        .linkedLibrary("ghostty-vt"),
    ]
)
#else
let ghosttyVt: Target = .binaryTarget(name: "GhosttyVt", path: "Vendor/GhosttyVt.xcframework")
#endif

let package = Package(
    name: "WexKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "WexProtocol", targets: ["WexProtocol"]),
        .library(name: "Ghostty", targets: ["Ghostty"]),
        .library(name: "WexClient", targets: ["WexClient"]),
    ],
    targets: [
        .target(name: "WexProtocol"),
        ghosttyVt,
        .target(name: "Ghostty", dependencies: ["GhosttyVt", "WexProtocol"]),
        // zlib ships with every Apple SDK and Linux distribution.
        .systemLibrary(name: "CZlib", path: "Sources/CZlib"),
        .target(name: "WexClient", dependencies: ["WexProtocol", "Ghostty", "CZlib"]),
        .testTarget(name: "WexProtocolTests", dependencies: ["WexProtocol"]),
        .testTarget(name: "GhosttyTests", dependencies: ["Ghostty", "WexProtocol"]),
        .testTarget(name: "WexClientTests", dependencies: ["WexClient", "Ghostty", "WexProtocol"]),
    ],
    swiftLanguageModes: [.v6]
)
