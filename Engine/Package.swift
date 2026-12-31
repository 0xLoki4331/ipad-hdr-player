// swift-tools-version: 6.1
import PackageDescription

// Exists only to switch on an engine option: XcodeGen cannot set package traits.
// DolbyVisionFelCurves keeps most of the enhancement layer of Profile 7 FEL (4K Blu-ray) files.
let package = Package(
    name: "Engine",
    platforms: [.iOS("17.4")],
    products: [.library(name: "Engine", targets: ["Engine"])],
    dependencies: [
        .package(url: "https://github.com/superuser404notfound/AetherEngine", exact: "8.0.0",
                 traits: ["DolbyVisionFelCurves"]),
    ],
    targets: [
        .target(name: "Engine", dependencies: [.product(name: "AetherEngine", package: "AetherEngine")]),
    ]
)
