// swift-tools-version:6.3
import PackageDescription

let package = Package(
    name: "UltraGTK",
    products: [
        .library(name: "UltraGTK", targets: ["UltraGTK"]),
    ],
    targets: [
        .systemLibrary(name: "UltraCGTK", path: "Sources/UltraCGTK", pkgConfig: "gtk4"),
        .target(name: "UltraGTKBridge", dependencies: ["UltraCGTK"], path: "Sources/UltraGTKBridge", sources: ["UltraGTKBridge.c", "UltraGTKNativeBridge.c", "UltraGTKMainLoopBridge.c", "UltraGTKSignalBridge.c", "UltraGTKNotebookBridge.c", "UltraGTKListBridge.c", "UltraGTKGraphicsCanvasBridge.c"], publicHeadersPath: "include"),
        .target(name: "UltraGTK", dependencies: ["UltraCGTK", "UltraGTKBridge"], path: "Sources/UltraGTK"),
        .testTarget(name: "UltraGTKTests", dependencies: ["UltraGTK", "UltraCGTK", "UltraGTKBridge"], path: "Tests/UltraGTKTests"),
    ]
)
