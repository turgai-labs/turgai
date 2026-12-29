// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Turgai",
    platforms: [
        .macOS("27.0"),
        // The iPhone app, which arranges itself around a foldable's fold (`ArrangementView`).
        .iOS("27.1"),
    ],
    products: [
        .library(name: "TurgaiModels", targets: ["TurgaiModels"]),
        .library(name: "TurgaiTelegram", targets: ["TurgaiTelegram"]),
        .executable(name: "Turgai", targets: ["Turgai"]),
        .executable(name: "TurgaiWasmRunner", targets: ["TurgaiWasmRunner"]),
        .executable(name: "TurgaiSite", targets: ["TurgaiSite"]),
        .library(name: "MacApp", targets: ["MacApp"]),
        .library(name: "MacServer", targets: ["MacServer"]),
        .library(name: "PhoneApp", targets: ["PhoneApp"]),
        // What Turgai looks like, for what presents it elsewhere: its website is a package of its own.
        .library(name: "TurgaiBrand", targets: ["TurgaiBrand"]),
    ],
    traits: [
        .trait(name: "Llama", description: "Local GGUF models run by llama.cpp, which builds only for Apple platforms.")
    ],
    dependencies: [
        .package(
            url: "https://github.com/akbashev/hail.git", branch: "main",
            traits: [.trait(name: "Llama", condition: .when(traits: ["Llama"]))]),
        .package(
            url: "https://github.com/akbashev/discoverable-distributed-actors.git", branch: "turgai-integration",
            traits: ["ClusterSystem"]),
        .package(url: "https://github.com/akbashev/cluster-durable-workflows.git", branch: "turgai-integration"),
        .package(url: "https://github.com/turgai-labs/cluster-running-actors.git", branch: "main"),
        // What a participant is doing, read as an async sequence wherever it runs.
        .package(url: "https://github.com/turgai-labs/distributed-actor-sequence.git", branch: "main"),
        // Speech on the device, for the apps: what's said is heard, and what's answered is spoken, there.
        .package(url: "https://github.com/turgai-labs/any-speech-model.git", branch: "main", traits: ["LocalSpeech", "AsyncHTTPClient"]),
        // Objects are Swift actors, checked as Swift checks them and run by Doppel.
        .package(url: "https://github.com/turgai-labs/doppel.git", branch: "main"),
        .package(url: "https://github.com/turgai-labs/mosaic.git", branch: "main"),
        .package(url: "https://github.com/swiftlang/swift-syntax", from: "602.0.0"),
        .package(
            // A response that says it reached its token limit, and the schema of a type that holds
            // itself, until upstream has them.
            url: "https://github.com/akbashev/AnyLanguageModel.git",
            branch: "turgai-integration",
            traits: ["AsyncHTTPClient", .trait(name: "Llama", condition: .when(traits: ["Llama"]))]
        ),
        .package(
            url: "https://github.com/apple/swift-async-algorithms.git",
            from: "1.1.5"
        ),
        .package(
            url: "https://github.com/apple/swift-argument-parser.git",
            from: "1.5.0"
        ),
        .package(
            url: "https://github.com/swift-server/async-http-client.git",
            from: "1.21.0"
        ),
        // Not merged upstream yet: stable virtual actor references, and our
        // swift-distributed-actors fixes joined on one branch.
        .package(url: "https://github.com/akbashev/cluster-virtual-actors.git", branch: "stable-references"),
        // Every call says who made it and who it's for.
        .package(url: "https://github.com/turgai-labs/cluster-attributed-calls.git", branch: "main"),
        .package(
            url: "https://github.com/turgai-labs/swift-distributed-actors.git", branch: "turgai-integration"
        ),
        .package(
            url: "https://github.com/akbashev/cluster-event-sourcing.git",
            branch: "turgai-integration"
        ),
        .package(
            url: "https://github.com/swift-server/swift-service-lifecycle.git",
            from: "2.12.0"
        ),
        .package(
            url: "https://github.com/hummingbird-project/hummingbird-auth.git",
            from: "2.0.0"
        ),
        .package(
            url: "https://github.com/akbashev/postgres-event-store.git",
            branch: "turgai-integration"
        ),
        .package(
            url: "https://github.com/vapor/postgres-nio.git",
            from: "1.27.0"
        ),
        .package(
            url: "https://github.com/turgai-labs/sqlite-event-store.git",
            branch: "main"
        ),
        .package(
            url: "https://github.com/vapor/sqlite-nio.git",
            from: "1.13.0"
        ),
        .package(
            url: "https://github.com/apple/swift-nio-ssl.git",
            from: "2.25.0"
        ),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.16.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0"),
        .package(url: "https://github.com/apple/swift-system.git", from: "1.5.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird-websocket.git", from: "2.2.0"),
        .package(url: "https://github.com/turgai-labs/blink.git", exact: "0.1.0"),
        .package(url: "https://github.com/elementary-swift/elementary.git", from: "0.9.0"),
        .package(url: "https://github.com/elementary-swift/elementary-htmx.git", from: "0.7.0"),
        .package(url: "https://github.com/hummingbird-community/hummingbird-elementary.git", from: "0.6.0"),
        .package(
            url: "https://github.com/apple/swift-log.git",
            from: "1.6.0"
        ),
        .package(url: "https://github.com/apple/swift-markdown.git", branch: "main"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.2.0"),
        .package(url: "https://github.com/pointfreeco/swift-parsing", from: "0.14.1"),
        .package(
            url: "https://github.com/pointfreeco/swift-composable-architecture.git",
            from: "1.26.0",
            traits: ["ComposableArchitecture2Deprecations"]
        ),
        // Named only for its test support: each test's dependencies, shared state among them, kept
        // apart from the tests running beside it.
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.2"),
        .package(
            url: "https://github.com/swiftwasm/WasmKit.git",
            from: "0.3.1"
        ),
        // `swift package generate-documentation`: only for building the docs.
        .package(url: "https://github.com/swiftlang/swift-docc-plugin.git", from: "1.4.0"),
    ],
    targets: [
        .target(name: "TurgaiModels", dependencies: [.product(name: "Mosaic", package: "mosaic")]),
        .target(name: "TurgaiEssentials"),
        .target(
            name: "TurgaiCalls",
            dependencies: [
                "TurgaiEssentials",
                .product(name: "AttributedCalls", package: "cluster-attributed-calls"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
            ]
        ),
        // What's due once or again and again, for whoever sets it: each kept by its durable
        // workflow, which tells its owner when it's due. It knows nothing of who sets it.
        .target(
            name: "TurgaiTimers",
            dependencies: [
                "TurgaiCalls",
                .product(name: "AttributedCalls", package: "cluster-attributed-calls"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "DiscoverableActors", package: "discoverable-distributed-actors"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "DurableWorkflows", package: "cluster-durable-workflows"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
            ]
        ),
        .target(
            name: "TurgaiPeople",
            dependencies: [
                "TurgaiCalls",
                "TurgaiConversations",
                "TurgaiMemory",
                "TurgaiPersistence",
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
                .product(name: "DistributedActorSequence", package: "distributed-actor-sequence"),
                .product(name: "Hail", package: "hail"),
                .product(name: "SQLiteNIO", package: "sqlite-nio"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
            ]
        ),
        .target(
            name: "TurgaiSpaces",
            dependencies: [
                "TurgaiEssentials",
                "TurgaiTimers",
                .product(name: "AttributedCalls", package: "cluster-attributed-calls"),
                .product(name: "RunningActors", package: "cluster-running-actors"),
                "TurgaiAgents",
                "TurgaiIntegrations",
                "TurgaiTelegram",
                "TurgaiObjects",
                "TurgaiConversations",
                "TurgaiBots",
                "TurgaiCalls",
                "TurgaiMemory",
                "TurgaiPeople",
                "TurgaiPersistence",
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
                .product(name: "AsyncAlgorithms", package: "swift-async-algorithms"),
                .product(name: "Hail", package: "hail"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "DurableWorkflows", package: "cluster-durable-workflows"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "SQLiteNIO", package: "sqlite-nio"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "DiscoverableActors", package: "discoverable-distributed-actors"),
                .product(name: "Yams", package: "Yams"),
                .product(name: "Hummingbird", package: "hummingbird"),
            ]
        ),
        .target(
            name: "TurgaiConversations",
            dependencies: [
                "TurgaiEssentials",
                "TurgaiCalls",
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
            ]
        ),
        .target(
            name: "TurgaiBots",
            dependencies: [
                "TurgaiEssentials",
                "TurgaiCalls",
                .product(name: "AttributedCalls", package: "cluster-attributed-calls"),
                .product(name: "RunningActors", package: "cluster-running-actors"),
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
                .product(name: "Hail", package: "hail"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
            ]
        ),
        .target(
            name: "TurgaiAgents",
            dependencies: [
                "TurgaiEssentials",
                "TurgaiPersistence",
                .product(name: "SQLiteNIO", package: "sqlite-nio"),
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
                .product(name: "AnySpeechModel", package: "any-speech-model"),
                .product(name: "AsyncAlgorithms", package: "swift-async-algorithms"),
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Hail", package: "hail"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
            ]
        ),
        .target(
            name: "TurgaiBrand",
            resources: [
                .copy("Resources/Public")
            ]
        ),
        .target(
            // Accounts, their sessions, and signing in: who someone is to Turgai, before any space.
            name: "TurgaiAccounts",
            dependencies: [
                "TurgaiPersistence",
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "HummingbirdBcrypt", package: "hummingbird-auth"),
                .product(name: "SQLiteNIO", package: "sqlite-nio"),
            ]
        ),
        .target(
            name: "TurgaiWeb",
            dependencies: [
                .product(name: "DistributedActorSequence", package: "distributed-actor-sequence"),
                "TurgaiEssentials",
                "TurgaiAccounts",
                "TurgaiTimers",
                .product(name: "DurableWorkflows", package: "cluster-durable-workflows"),
                "TurgaiAgents",
                "TurgaiBots",
                "TurgaiCalls",
                "TurgaiSpaces",
                "TurgaiPeople",
                "TurgaiBrand",
                "TurgaiMemory",
                "TurgaiModels",
                "TurgaiObjects",
                "TurgaiPersistence",
                "TurgaiTelegram",
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "Mosaic", package: "mosaic"),
                .product(name: "MosaicHTML", package: "mosaic"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdWebSocket", package: "hummingbird-websocket"),
                .product(name: "Elementary", package: "elementary"),
                .product(name: "ElementaryHTMX4", package: "elementary-htmx"),
                .product(name: "ElementaryHTMX4WS", package: "elementary-htmx"),
                .product(name: "HummingbirdElementary", package: "hummingbird-elementary"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "Markdown", package: "swift-markdown"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .executableTarget(
            name: "TurgaiSite",
            dependencies: [
                "TurgaiBrand",
                "TurgaiDesign",
                .product(name: "BlinkWeb", package: "blink"),
                .product(name: "Elementary", package: "elementary"),
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "TurgaiObjects",
            dependencies: [
                "TurgaiEssentials",
                "TurgaiTimers",
                .product(name: "RunningActors", package: "cluster-running-actors"),
                .product(name: "AttributedCalls", package: "cluster-attributed-calls"),
                "TurgaiCalls",
                .product(name: "DiscoverableActors", package: "discoverable-distributed-actors"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
                .product(name: "DurableWorkflows", package: "cluster-durable-workflows"),
                .product(name: "Yams", package: "Yams"),
                .product(name: "Parsing", package: "swift-parsing"),
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
                // A refusal, as what code's tool calls and an object's own doing come back with.
                .product(name: "ScopedEffect", package: "hail"),
                .product(name: "Doppel", package: "doppel"),
                .product(name: "DoppelRuntime", package: "doppel"),
                // What a website shows, and how a browser shows it.
                .product(name: "Mosaic", package: "mosaic"),
                .product(name: "MosaicHTML", package: "mosaic"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "SwiftParserDiagnostics", package: "swift-syntax"),
                // The runtime's macros, expanded in-process before a script is checked and run.
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacroExpansion", package: "swift-syntax"),
                .product(name: "SwiftDiagnostics", package: "swift-syntax"),
            ]
        ),
        .executableTarget(
            name: "TurgaiModelEval",
            dependencies: [
                "TurgaiAgents",
                "TurgaiCalls",
                "TurgaiConversations",
                "TurgaiBots",
                "TurgaiSpaces",
                "TurgaiPersistence",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Hail", package: "hail"),
                .product(name: "DiscoverableActors", package: "discoverable-distributed-actors"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "Mosaic", package: "mosaic"),
            ]
        ),
        .target(name: "TurgaiMemory"),
        .target(
            name: "TurgaiIntegrations",
            dependencies: ["TurgaiCalls"]
        ),
        .target(
            name: "TurgaiTelegram",
            dependencies: [
                "TurgaiEssentials",
                "TurgaiCalls",
                "TurgaiIntegrations",
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Hummingbird", package: "hummingbird"),
            ]
        ),
        .target(
            name: "TurgaiServer",
            dependencies: [
                "TurgaiEssentials",
                "TurgaiAccounts",
                "TurgaiTimers",
                .product(name: "RunningActors", package: "cluster-running-actors"),
                "TurgaiAgents",
                "TurgaiCalls",
                "TurgaiConversations",
                "TurgaiBots",
                "TurgaiPeople",
                "TurgaiSpaces",
                "TurgaiTelegram",
                "TurgaiWeb",
                "TurgaiObjects",
                "TurgaiPersistence",
                .product(name: "Hail", package: "hail"),
                .product(name: "AsyncAlgorithms", package: "swift-async-algorithms"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
                .product(name: "DurableWorkflows", package: "cluster-durable-workflows"),
                .product(name: "PostgresEventStore", package: "postgres-event-store"),
                .product(name: "PostgresNIO", package: "postgres-nio"),
                .product(name: "SQLiteEventStore", package: "sqlite-event-store"),
                .product(name: "SQLiteNIO", package: "sqlite-nio"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .executableTarget(
            name: "Turgai",
            dependencies: [
                "TurgaiObjects",
                "TurgaiPersistence",
                "TurgaiServer",
                "TurgaiWeb",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
            ]
        ),
        .target(
            // Turgai's design system: its values (colour, type, space, layout) and the elements every
            // app is built from, on every platform.
            name: "TurgaiDesign",
            resources: [
                .process("Resources/Assets.xcassets")
            ]
        ),
        .target(
            // What the apps show and do, talking only to a server, wherever it runs: the Mac app
            // and the iPhone app each draw it their own way.
            name: "TurgaiClient",
            dependencies: [
                "TurgaiDesign",
                "TurgaiModels",
                .product(name: "AnySpeechModel", package: "any-speech-model"),
                .product(name: "LocalSpeech", package: "any-speech-model"),
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
                .product(name: "Mosaic", package: "mosaic"),
                .product(name: "MosaicSwiftUI", package: "mosaic"),
            ]
        ),
        .target(
            // The Mac app's client: its windows, which ask Turgai on this Mac what to show.
            name: "MacApp",
            dependencies: [
                "TurgaiClient",
                "TurgaiDesign",
                "TurgaiModels",
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
                .product(name: "Mosaic", package: "mosaic"),
                .product(name: "MosaicSwiftUI", package: "mosaic"),
            ]
        ),
        .target(
            // Turgai on a Mac, inside the Mac app: the whole server, and its key in the Keychain.
            name: "MacServer",
            dependencies: [
                "TurgaiPersistence",
                "TurgaiServer",
                "TurgaiWeb",
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
            ]
        ),
        .target(
            // Turgai on an iPhone: what `TurgaiClient` does, drawn for a phone, folded or not.
            name: "PhoneApp",
            dependencies: [
                "TurgaiClient",
                "TurgaiDesign",
                "TurgaiModels",
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
                .product(name: "Mosaic", package: "mosaic"),
            ]
        ),
        .executableTarget(
            name: "TurgaiWasmRunner",
            dependencies: [
                .product(name: "WasmKit", package: "WasmKit"),
                .product(name: "WasmKitWASI", package: "WasmKit"),
            ]
        ),
        .testTarget(
            name: "TurgaiConversationsTests",
            dependencies: ["TurgaiCalls", "TurgaiConversations"]
        ),
        .testTarget(
            name: "TurgaiBotsTests",
            dependencies: [
                "TurgaiCalls", "TurgaiBots", .product(name: "Hail", package: "hail"),
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
            ]
        ),
        .testTarget(
            name: "TurgaiModelsTests",
            dependencies: ["TurgaiModels", .product(name: "Mosaic", package: "mosaic")]
        ),
        .testTarget(
            name: "TurgaiMemoryTests",
            dependencies: ["TurgaiMemory"]
        ),
        .testTarget(
            name: "TurgaiAgentsTests",
            dependencies: ["TurgaiAgents", .product(name: "Hail", package: "hail")]
        ),
        .testTarget(
            name: "TurgaiPeopleTests",
            dependencies: [
                "TurgaiCalls", "TurgaiMemory", "TurgaiPeople",
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel"),
            ]
        ),
        .testTarget(
            name: "TurgaiSpacesTests",
            dependencies: [
                "TurgaiCalls", "TurgaiConversations", "TurgaiMemory", "TurgaiObjects", "TurgaiPeople",
                "TurgaiSpaces", "TurgaiTelegram",
            ]
        ),
        .testTarget(
            name: "TurgaiWebTests",
            dependencies: ["TurgaiAgents", "TurgaiPeople", "TurgaiSpaces", "TurgaiWeb"]
        ),
        .testTarget(
            name: "TurgaiAccountsTests",
            dependencies: ["TurgaiAccounts"]
        ),
        .testTarget(
            name: "TurgaiObjectsTests",
            dependencies: [
                "TurgaiTimers",
                "TurgaiCalls",
                "TurgaiAgents",
                "TurgaiBots",
                .product(name: "AttributedCalls", package: "cluster-attributed-calls"),
                "TurgaiSpaces",
                "TurgaiObjects",
                .product(name: "Doppel", package: "doppel"),
                .product(name: "Mosaic", package: "mosaic"),
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "VirtualActors", package: "cluster-virtual-actors"),
                .product(name: "DiscoverableActors", package: "discoverable-distributed-actors"),
                .product(name: "DistributedCluster", package: "swift-distributed-actors"),
                .product(name: "DurableWorkflows", package: "cluster-durable-workflows"),
            ]
        ),
        // The Swift module Turgai gives an object's code compiles, for every object written so far.
        .testTarget(
            name: "ObjectModuleTests",
            dependencies: [
                "TurgaiObjects",
                .product(name: "DoppelCompilerCheck", package: "doppel"),
            ],
            resources: [.copy("Corpus")]
        ),
        .testTarget(
            // The design system's rules over the apps' code: that no screen lays itself out. Its
            // pictures are drawn by the screen host, Clients/ScreenHost, not here.
            name: "DesignSystemTests"
        ),
        .testTarget(
            name: "MacAppTests",
            dependencies: [
                "MacApp",
                "TurgaiClient",
                "TurgaiDesign",
                "TurgaiModels",
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
                .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
            ]
        ),
        .testTarget(
            name: "TurgaiTelegramTests",
            dependencies: ["TurgaiConversations", "TurgaiIntegrations", "TurgaiSpaces", "TurgaiTelegram"]
        ),
        .testTarget(
            name: "TurgaiDeliveryTests",
            dependencies: ["TurgaiConversations", "TurgaiIntegrations", "TurgaiSpaces", "TurgaiTelegram"]
        ),
        .target(
            name: "TurgaiPersistence",
            dependencies: [
                "TurgaiEssentials",
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
                .product(name: "PostgresEventStore", package: "postgres-event-store"),
                .product(name: "PostgresNIO", package: "postgres-nio"),
                .product(name: "SQLiteNIO", package: "sqlite-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
                .product(name: "SystemPackage", package: "swift-system"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .testTarget(
            name: "TurgaiPersistenceTests",
            dependencies: [
                "TurgaiPersistence",
                .product(name: "EventSourcing", package: "cluster-event-sourcing"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

// Every async function runs on its caller's executor unless it says otherwise, as Swift 6.2's
// approachable concurrency has it: what an actor owns stays on that actor.
for target in package.targets where target.type != .binary {
    target.swiftSettings = (target.swiftSettings ?? []) + [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]
}

// What's slow to type-check, said where it slows the app's build: tests, whose expectations are
// macros each, aren't held to it.
for target in package.targets where target.type != .binary && target.type != .test {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .unsafeFlags([
                "-Xfrontend", "-warn-long-function-bodies=100",
                "-Xfrontend", "-warn-long-expression-type-checking=100",
            ])
        ]
}
