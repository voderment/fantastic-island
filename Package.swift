// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "IslandLogic",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v27),
    ],
    products: [
        .library(name: "IslandLogic", targets: ["IslandLogic"]),
    ],
    targets: [
        .target(
            name: "IslandLogic",
            path: "FantasticIsland/FantasticIsland",
            sources: [
                "Modules/Clash/Models/ClashControlState.swift",
                "Modules/Codex/Monitoring/CodexAppServer.swift",
                "Modules/Clash/Models/ClashConfigSupport.swift",
                "Modules/Clash/Models/ClashRuntimeModels.swift",
                "Modules/Clash/Models/ClashModuleSettings.swift",
                "Modules/XPost/Models/XPostTextValidation.swift",
                "Shared/Security/KeychainSecretStore.swift",
                "Shared/Models/IslandShellStyleLogic.swift",
            ]
        ),
        .testTarget(
            name: "IslandLogicTests",
            dependencies: ["IslandLogic"],
            path: "Tests/IslandLogicTests"
        ),
    ]
)
