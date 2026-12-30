// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Banke",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "BankeCore", path: "Sources/BankeCore"),
        .executableTarget(name: "Banke", dependencies: ["BankeCore"], path: "Sources/Banke"),
        .testTarget(name: "BankeCoreTests", dependencies: ["BankeCore"], path: "Tests/BankeCoreTests"),
    ]
)
