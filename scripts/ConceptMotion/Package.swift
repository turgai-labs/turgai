// swift-tools-version: 6.4
import PackageDescription

// Optional illustration generator.
let package = Package(
    name: "ConceptMotion",
    platforms: [.macOS(.v27)],
    dependencies: [.package(url: "https://github.com/turgai-labs/blink.git", revision: "beefb3269791062cc064a0090dc1f93b253260af")],
    targets: [
        .executableTarget(
            name: "ConceptMotion",
            dependencies: [.product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkCoreText", package: "blink")],
            path: ".", exclude: ["Geist"], sources: ["main.swift", "Home.swift", "WeatherStory.swift", "WorldStory.swift", "PartsPattern.swift", "ObjectStory.swift"])
    ])
