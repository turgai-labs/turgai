// swift-tools-version: 6.4
import PackageDescription

// Optional illustration generator.
let package = Package(
    name: "ConceptMotion",
    platforms: [.macOS(.v27)],
    dependencies: [.package(url: "https://github.com/turgai-labs/blink.git", revision: "5808bb0c62b7c65e518a8d5b6595ed8de6b5522a")],
    targets: [
        .executableTarget(
            name: "ConceptMotion",
            dependencies: [.product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkCoreText", package: "blink")],
            path: ".", exclude: ["Geist"], sources: ["main.swift", "Home.swift", "WeatherStory.swift", "WorldStory.swift", "PartsPattern.swift", "ObjectStory.swift"])
    ])
