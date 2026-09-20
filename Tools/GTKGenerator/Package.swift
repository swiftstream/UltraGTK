// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "UltraGTKGenerator",
    products: [
        .executable(name: "ultra-gtk-generator", targets: ["GTKGeneratorCLI"])
    ],
    targets: [
        .target(name: "UltraGTKGeneratorCore", path: "Sources/GTKGeneratorCore"),
        .executableTarget(name: "GTKGeneratorCLI", dependencies: ["UltraGTKGeneratorCore"]),
        .testTarget(name: "GTKGeneratorCoreTests", dependencies: ["UltraGTKGeneratorCore"]),
        .testTarget(name: "GTKGeneratorCLITests", dependencies: ["UltraGTKGeneratorCore"])
    ]
)
