// swift-tools-version: 6.4
import PackageDescription

// Optional illustration generator.
let package = Package(
    name: "ConceptMotion",
    platforms: [.macOS(.v27)],
    dependencies: [
        .package(url: "https://github.com/turgai-labs/blink.git", exact: "0.1.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
    ],
    targets: [
        // What a finished composition's text does that would trip whoever watches it: it only reads compositions, so
        // it's apart from Blink, and from the films.
        .target(name: "MotionInspect", dependencies: [.product(name: "BlinkLayout", package: "blink")], path: "Inspect"),
        .executableTarget(
            name: "ConceptMotion",
            dependencies: ["MotionInspect", .product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkCoreText", package: "blink"),
                .product(name: "BlinkVideo", package: "blink"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: ".", exclude: ["Geist", "Archivo", "Inspect"], sources: ["ConceptMotion.swift", "Home.swift", "WeatherStory.swift", "WorldStory.swift", "PartsPattern.swift", "ObjectStory.swift", "Film.swift", "FilmType.swift", "FilmDevices.swift", "FilmApp.swift", "FilmCommand.swift", "ShortFilm.swift", "StoryFilm.swift"])
    ])
