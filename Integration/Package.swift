// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "ViewerIntegration",
  platforms: [.macOS(.v14)],
  dependencies: [.package(name: "AirwavesKit", path: "..")],
  targets: [
    .testTarget(
      name: "ViewerTests", dependencies: [.product(name: "AirwavesKit", package: "AirwavesKit")])
  ]
)
