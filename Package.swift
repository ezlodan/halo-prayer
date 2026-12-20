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
        // Turns an Objective-C exception (which Swift can't catch) into a failed call.
        .target(name: "HaloCatch", path: "Sources/HaloCatch", publicHeadersPath: "include"),
        .executableTarget(
            name: "NotchPrayer",
            dependencies: ["HaloCatch",
                           .product(name: "Adhan", package: "adhan-swift"),
                           .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources",
            sources: ["NotchPrayer", "Shared"],
            // Sparkle.framework is copied into the app's Frameworks folder by build.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ]
)
