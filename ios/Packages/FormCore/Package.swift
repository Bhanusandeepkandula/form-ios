// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FormCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FormCore", targets: ["FormCore"])
    ],
    targets: [
        .target(name: "FormCore"),
        .testTarget(
            name: "FormCoreTests",
            dependencies: ["FormCore"],
            resources: [.copy("Fixtures")]
        )
    ]
)
