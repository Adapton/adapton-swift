// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "adapton-swift",
    products: [.library(name: "Adapton", targets: ["Adapton"])],
    targets: [
        .target(name: "Adapton"),
        .executableTarget(name: "Driver", dependencies: ["Adapton"]),
        .testTarget(name: "AdaptonTests", dependencies: ["Adapton"], path: "tests/AdaptonTests")
    ]
)
