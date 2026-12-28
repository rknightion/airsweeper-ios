// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "ViewerIntegration",
  platforms: [.macOS(.v14)],
  dependencies: [.package(name: "AirsweeperKit", path: "..")],
  targets: [
    .testTarget(
      name: "ViewerTests", dependencies: [.product(name: "AirsweeperKit", package: "AirsweeperKit")]
    )
  ]
)
