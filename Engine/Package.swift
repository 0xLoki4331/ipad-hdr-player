// swift-tools-version: 6.1
import PackageDescription

// Exists to switch on an engine option, which XcodeGen cannot do, and for reading films off a shared folder.
// DolbyVisionFelCurves keeps most of the enhancement layer of Profile 7 FEL (4K Blu-ray) files.
// DolbyVisionStillReshaping gives pictures from Profile 5 files their right colours; without it there are none.
// TrueHDObjectAudio and DTSXObjectAudio keep the height sound of TrueHD Atmos and DTS:X. The TrueHD decoder's licence
// ships in Sources/Licences.
let package = Package(
    name: "Engine",
    platforms: [.iOS("26.0")],
    products: [.library(name: "Engine", targets: ["Engine"])],
    dependencies: [
        .package(url: "https://github.com/superuser404notfound/AetherEngine", exact: "8.0.0",
                 traits: ["DolbyVisionFelCurves", "DolbyVisionStillReshaping", "TrueHDObjectAudio", "DTSXObjectAudio"]),
        .package(url: "https://github.com/kishikawakatsumi/SMBClient", .upToNextMinor(from: "0.3.1")),
    ],
    targets: [
        .target(name: "Engine", dependencies: [
            .product(name: "AetherEngine", package: "AetherEngine"),
            .product(name: "AetherEngineSMB", package: "AetherEngine"),
            .product(name: "SMBClient", package: "SMBClient"),
        ], swiftSettings: [.swiftLanguageMode(.v5)]),   // SMBClient was written before Swift 6
    ]
)
