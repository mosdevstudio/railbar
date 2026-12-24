// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Railbar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Railbar", targets: ["Railbar"])
    ],
    targets: [
        .executableTarget(
            name: "Railbar",
            path: "Sources/Railbar"
        ),
        .testTarget(
            name: "RailbarTests",
            dependencies: ["Railbar"],
            path: "Tests/RailbarTests"
        )
    ]
)
