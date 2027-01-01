// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "UIParity",
  platforms: [.macOS(.v13), .iOS(.v16)],
  products: [
    .library(name: "UIParity", targets: ["UIParity"]),
    .library(name: "UIParityFrameDiagnostics", targets: ["UIParityFrameDiagnostics"]),
    .executable(name: "crossuiparity", targets: ["UIParityCLI"]),
  ],
  targets: [
    .target(name: "UIParity"),
    .target(name: "UIParityFrameDiagnostics"),
    .executableTarget(name: "UIParityCLI", dependencies: ["UIParity"]),
    .testTarget(name: "UIParityTests", dependencies: ["UIParity", "UIParityFrameDiagnostics"]),
  ]
)
