// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "AirwavesKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "AirwavesKit", targets: ["AirwavesKit"])],
  targets: [
    .target(name: "AirwavesKit"),
    .testTarget(name: "AirwavesKitTests", dependencies: ["AirwavesKit"]),
  ]
)
