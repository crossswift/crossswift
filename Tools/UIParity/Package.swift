// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "UIParity",
  platforms: [.macOS(.v13), .iOS(.v16)],
  products: [
    .library(name: "UIParity", targets: ["UIParity"]),
    .executable(name: "crossuiparity", targets: ["UIParityCLI"]),
  ],
  targets: [
    .target(name: "UIParity"),
    .executableTarget(name: "UIParityCLI", dependencies: ["UIParity"]),
    .testTarget(name: "UIParityTests", dependencies: ["UIParity"]),
  ]
)
