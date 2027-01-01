// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Modulr",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Modulr", targets: ["Modulr"])
    ],
    dependencies: [
        .package(url: "https://github.com/chicio/ID3TagEditor.git", from: "6.0.0")
    ],
    targets: [
        .executableTarget(
            name: "Modulr",
            dependencies: [
                "ModulrDSP",
                .product(name: "ID3TagEditor", package: "ID3TagEditor")
            ],
            path: "Modulr",
            resources: [.process("Resources")],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "ModulrDSP",
            path: "ModulrDSP",
            exclude: ["beatfx.dsp"],
            // Keep real-time beat effects optimised during incremental Swift builds.
            cSettings: [.unsafeFlags(["-O2"], .when(configuration: .debug))]
        )
    ],
    swiftLanguageModes: [.v5]
)
