// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "NotchPrayer",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/batoulapps/adhan-swift.git", from: "1.4.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "NotchPrayer",
            dependencies: [.product(name: "Adhan", package: "adhan-swift"),
                           .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources",
            sources: ["NotchPrayer", "Shared"],
            // Sparkle.framework is copied into the app's Frameworks folder by build.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ]
)
