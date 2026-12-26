// swift-tools-version: 6.4
import PackageDescription

// Optional illustration generator.
let package = Package(
    name: "ConceptMotion",
    platforms: [.macOS(.v27)],
    dependencies: [.package(url: "https://github.com/turgai-labs/blink.git", revision: "0ca1a39b45c9975ff58270d5a8e2da2084c0a9c6")],
    targets: [
        .executableTarget(
            name: "ConceptMotion",
            dependencies: [.product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkCoreText", package: "blink")],
            path: ".", exclude: ["Geist"], sources: ["main.swift", "Home.swift", "WeatherStory.swift", "WorldStory.swift", "PartsPattern.swift", "ObjectStory.swift"])
    ])
