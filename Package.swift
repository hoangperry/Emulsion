// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Emulsion", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "Emulsion"),
    .testTarget(name: "EmulsionTests", dependencies: ["Emulsion"])
])
