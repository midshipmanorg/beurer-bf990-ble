// swift-tools-version: 6.0
// BF990Protocol: byte formats of the Beurer BF 990 body composition scale over Bluetooth LE (no Bluetooth code).
import PackageDescription

let package = Package(
    name: "BF990Protocol",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "BF990Protocol", targets: ["BF990Protocol"])],
    targets: [
        .target(name: "BF990Protocol"),
        .testTarget(name: "BF990ProtocolTests", dependencies: ["BF990Protocol"]),
    ]
)
