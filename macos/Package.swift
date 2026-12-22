// swift-tools-version: 6.0
import PackageDescription

let kit = "novrin-kit"
let package = Package(
    name: "novrin-vpn-mac",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        // Profiles, the root helper's command line and records, and what the window says. No window.
        .target(name: "VPNCore", dependencies: [.product(name: "NovrinKit", package: kit)]),
        // The window, the menu-bar globe and the app around them.
        .target(name: "VPNApp", dependencies: ["VPNCore", .product(name: "NovrinKit", package: kit), .product(name: "NovrinUI", package: kit)]),
        // Only starts the library above.
        .executableTarget(name: "NovrinVPN", dependencies: ["VPNApp"]),
        .testTarget(name: "VPNCoreTests", dependencies: ["VPNCore", .product(name: "NovrinKit", package: kit)], resources: [.copy("Fixtures")]),
        .testTarget(name: "VPNAppTests", dependencies: ["VPNApp", "VPNCore", .product(name: "NovrinKit", package: kit)], exclude: ["old-profile.txt"]),
    ],
    swiftLanguageModes: [.v6]
)
