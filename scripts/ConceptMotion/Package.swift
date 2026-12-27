// swift-tools-version: 6.4
import PackageDescription

// Optional illustration generator.
let package = Package(
    name: "ConceptMotion",
    platforms: [.macOS(.v27)],
    dependencies: [.package(url: "https://github.com/turgai-labs/blink.git", revision: "d7557e9412abb75004f2e89e8476acf915d204b2")],
    targets: [
        .executableTarget(
            name: "ConceptMotion",
            dependencies: [.product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkCoreText", package: "blink")],
            path: ".", exclude: ["Geist"], sources: ["main.swift", "Home.swift", "WeatherStory.swift", "WorldStory.swift", "PartsPattern.swift", "ObjectStory.swift"])
    ])
