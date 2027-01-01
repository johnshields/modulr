// swift-tools-version: 6.0
/**
 * Package
 * Defines the macOS application, DSP target and dependencies.
 */

import PackageDescription

let package = Package(
    name: "Modulr",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Modulr", targets: ["Modulr"])
    ],
    dependencies: [
        .package(url: "https://github.com/chicio/ID3TagEditor.git", from: "6.0.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2")
    ],
    targets: [
        .executableTarget(
            name: "Modulr",
            dependencies: [
                "ModulrDSP",
                .product(name: "ID3TagEditor", package: "ID3TagEditor"),
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Modulr",
            exclude: ["Data/database.svg"],
            resources: [.process("Resources")],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "ModulrDSP",
            path: "ModulrDSP",
            exclude: ["beatfx.dsp"],
            cSettings: [.unsafeFlags(["-O2"], .when(configuration: .debug))]
        )
    ],
    swiftLanguageModes: [.v5]
)
