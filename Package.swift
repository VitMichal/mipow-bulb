// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MiPowBulb",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MiPowBulb",
            path: "Sources",
            sources: ["Shared", "macOS"],
            linkerSettings: [
                // Embed Info.plist (Bluetooth usage string) so the binary also works when run unbundled / from Xcode.
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                              "-Xlinker", "__info_plist", "-Xlinker", "Support/Info.plist"])
            ]
        )
    ]
)
