// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SonixCamera",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CLibUSB", path: "Sources/CLibUSB"),
        .executableTarget(
            name: "SonixCamera",
            dependencies: ["CLibUSB"],
            path: "Sources/SonixCamera",
            linkerSettings: [.unsafeFlags(["-L/opt/homebrew/lib"])]
        ),
    ]
)
