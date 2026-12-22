// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Votely",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Votely", targets: ["Votely"])],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")],
    targets: [
        .target(name: "VotelyCore"),
        .executableTarget(
            name: "Votely",
            dependencies: ["VotelyCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "VotelyCoreTests", dependencies: ["VotelyCore"])
    ]
)
