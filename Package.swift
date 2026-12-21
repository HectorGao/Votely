// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Votely",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Votely", targets: ["Votely"])],
    targets: [
        .target(name: "VotelyCore"),
        .executableTarget(name: "Votely", dependencies: ["VotelyCore"]),
        .testTarget(name: "VotelyCoreTests", dependencies: ["VotelyCore"])
    ]
)
