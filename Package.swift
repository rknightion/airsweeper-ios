// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "AirsweeperKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "AirsweeperKit", targets: ["AirsweeperKit"])],
  targets: [
    .target(name: "AirsweeperKit"),
    .testTarget(name: "AirsweeperKitTests", dependencies: ["AirsweeperKit"]),
  ]
)
