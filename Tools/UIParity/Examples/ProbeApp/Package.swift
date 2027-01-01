// swift-tools-version: 5.9
import PackageDescription

// Xcode builds the Apple apps and capture tests from project.yml.
// SwiftPM selects the analysis tool or exactly one desktop capture adapter.
let env = Context.environment
let package: Package

switch env["PARITY_HOST"] ?? "analysis" {
case "analysis":
  package = Package(
    name: "ShapeAnalysis",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "UIParity", path: "../..")],
    targets: [
      .executableTarget(
        name: "AnalyzeShapes", dependencies: [.product(name: "UIParity", package: "UIParity")],
        path: ".", exclude: ["Desktop", "Sources", "Tests", "Gallery", "GalleryPlatform", "GalleryAssets.xcassets", "Portable", "project.yml"],
        sources: ["Shapes", "Measurements", "Analysis"])
    ]
  )
case "windows", "linux":
  let crossSwift = env["CROSSSWIFT_PATH"] ?? "../../../.."
  let nativeAPI = env["NATIVEAPI_SWIFT_PATH"] ?? crossSwift + "/../nativeapi/bindings/swift"
  let adapter = env["PARITY_HOST"] == "windows" ? "Windows" : "Linux"
  let unused = adapter == "Windows" ? "Linux" : "Windows"
  package = Package(
    name: "DesktopShapeProbe",
    dependencies: [
      .package(name: "CrossSwift", path: crossSwift),
      .package(name: "NativeAPI", path: nativeAPI),
      .package(name: "UIParity", path: "../.."),
    ],
    targets: [
      .executableTarget(
        name: "DesktopShapeProbe",
        dependencies: [
          .product(name: "SwiftUI", package: "CrossSwift"),
          .product(name: "CrossSwiftUI", package: "CrossSwift"),
          .product(name: "CrossSwiftUIRuntime", package: "CrossSwift"),
          .product(name: "NativeAPI", package: "NativeAPI"),
          .product(name: "UIParityFrameDiagnostics", package: "UIParity"),
        ],
        path: ".",
        exclude: [
          "Sources", "Tests", "project.yml", "Measurements", "Analysis",
          "Portable", "GalleryPlatform/iOS", "Desktop/\(unused)Capture.swift",
        ],
        sources: [
          "Desktop/DesktopShapeProbe.swift", "Desktop/NativeCapture.swift", "Desktop/\(adapter)Capture.swift",
          "Shapes", "Gallery", "GalleryPlatform/Desktop",
        ],
        resources: [
          .copy("GalleryAssets.xcassets"),
        ])
    ]
  )
default:
  fatalError("PARITY_HOST must be analysis, windows or linux")
}
