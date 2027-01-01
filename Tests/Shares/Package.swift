// swift-tools-version: 6.1
import PackageDescription

// Checks Engine/Sources/Engine/Shares.swift, which run.sh copies in, against a real file server. Needs a Mac.
let package = Package(
    name: "Check",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/kishikawakatsumi/SMBClient", .upToNextMinor(from: "0.3.1"))],
    targets: [.executableTarget(name: "Check", dependencies: ["SMBClient"], swiftSettings: [.swiftLanguageMode(.v5)])]
)
