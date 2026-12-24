// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Droplets",
    // Liquid Glass (glassEffect, GlassEffectContainer) needs macOS 26.
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Droplets", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(
            name: "DropletsTests", dependencies: ["Droplets"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
