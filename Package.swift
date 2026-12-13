// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "NotchPrayer",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/batoulapps/adhan-swift.git", from: "1.4.0")
    ],
    targets: [
        .executableTarget(
            name: "NotchPrayer",
            dependencies: [.product(name: "Adhan", package: "adhan-swift")],
            path: "Sources",
            sources: ["NotchPrayer", "Shared"]
        )
    ]
)
