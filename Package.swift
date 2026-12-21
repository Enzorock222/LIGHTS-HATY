// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LightsHaty",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "LightsHaty", targets: ["LightsHatyApp"]),
        .library(name: "LightsCore", targets: ["LightsCore"]),
        .library(name: "LightsAudio", targets: ["LightsAudio"]),
        .library(name: "LightsOutput", targets: ["LightsOutput"]),
        .library(name: "LightsOSC", targets: ["LightsOSC"]),
    ],
    targets: [
        // Modello dati: fixture, show, timeline, effetti, rendering DMX, rimappatura, import OFL.
        .target(name: "LightsCore"),
        // Analisi audio (BPM, beat, sezioni) e programmazione automatica.
        .target(name: "LightsAudio", dependencies: ["LightsCore"]),
        // Uscite verso l'hardware: Art-Net, sACN (E1.31), Enttec USB.
        .target(name: "LightsOutput", dependencies: ["LightsCore"]),
        // Protocollo OSC: ricezione comandi da QLab e invio comandi a QLab.
        .target(name: "LightsOSC", dependencies: ["LightsOutput"]),
        // App macOS (SwiftUI).
        .executableTarget(
            name: "LightsHatyApp",
            dependencies: ["LightsCore", "LightsAudio", "LightsOutput", "LightsOSC"]
        ),
        .testTarget(
            name: "LightsCoreTests",
            dependencies: ["LightsCore", "LightsAudio", "LightsOutput", "LightsOSC"]
        ),
    ]
)
