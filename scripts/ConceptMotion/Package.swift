// swift-tools-version: 6.4
import PackageDescription

// Optional illustration generator.
let package = Package(
    name: "ConceptMotion",
    platforms: [.macOS(.v27)],
    dependencies: [
        .package(url: "https://github.com/turgai-labs/blink.git", revision: "b4685ced5ce57a970bc0f81a0cec1787296e977d"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
    ],
    targets: [
        .executableTarget(
            name: "ConceptMotion",
            dependencies: [.product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkCoreText", package: "blink"),
                .product(name: "BlinkVideo", package: "blink"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: ".", exclude: ["Geist", "Archivo"], sources: ["ConceptMotion.swift", "Home.swift", "WeatherStory.swift", "WorldStory.swift", "PartsPattern.swift", "ObjectStory.swift", "Film.swift", "FilmType.swift", "FilmDevices.swift", "FilmApp.swift", "FilmCommand.swift", "ShortFilm.swift", "StoryFilm.swift"])
    ])
