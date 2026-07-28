// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GameHUD",
    platforms: [.macOS(.v13)],
    targets: [
        // Código compartido por la GUI y el daemon: SMC (lectura + control de
        // ventilador), evaluador de fórmulas y config compartida.
        .target(
            name: "GameHUDCore",
            path: "Sources/GameHUDCore"
        ),
        // App overlay (GUI).
        .executableTarget(
            name: "GameHUD",
            dependencies: ["GameHUDCore"],
            path: "Sources/GameHUD"
        ),
        // Daemon root que aplica la curva de ventilador (requiere sudo / LaunchDaemon).
        .executableTarget(
            name: "gamehud-fand",
            dependencies: ["GameHUDCore"],
            path: "Sources/gamehud-fand"
        )
    ]
)
