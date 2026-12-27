import Foundation
import XCTest

@testable import CrossXcodeBuild

final class HarmonyBuilderTests: MobileBuildTestCase {
  func testResolveBuildDirectoryIsolatesNativeImportsFromSwiftUI() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswift-builddir-\(UUID().uuidString)")
    let backend = SwiftPMBackend()

    let swiftuiProject = makeProject(root: tmp, name: "App", buildSettings: [:])
    let composeProject = makeProject(root: tmp, name: "App", importedModules: ["SwiftCompose"])
    let arkuiProject = makeProject(root: tmp, name: "App", importedModules: ["SwiftArkUI"])

    let derived = tmp.appendingPathComponent("build")
    let androidSwiftUIDir = backend.resolveBuildDirectory(
      project: swiftuiProject,
      platform: .android,
      configuration: .debug,
      derivedDataURL: derived,
      scratchDirectory: nil
    )
    let androidComposeDir = backend.resolveBuildDirectory(
      project: composeProject,
      platform: .android,
      configuration: .debug,
      derivedDataURL: derived,
      scratchDirectory: nil
    )
    XCTAssertNotEqual(androidSwiftUIDir, androidComposeDir)

    let harmonySwiftUIDir = backend.resolveBuildDirectory(
      project: swiftuiProject,
      platform: .harmonyos,
      configuration: .debug,
      derivedDataURL: derived,
      scratchDirectory: nil
    )
    let harmonyArkUIDir = backend.resolveBuildDirectory(
      project: arkuiProject,
      platform: .harmonyos,
      configuration: .debug,
      derivedDataURL: derived,
      scratchDirectory: nil
    )
    XCTAssertNotEqual(harmonySwiftUIDir, harmonyArkUIDir)
  }

  func testHarmonySwiftUIHvigorStagingLinksCrossUICoreObject() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-harmony-swiftui-\(UUID().uuidString)")
    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    let destDir = tmp.appendingPathComponent("hvigorOut")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let project = makeProject(
      root: tmp,
      name: "Demo",
      productName: "Demo",
      bundleID: "dev.example.demo",
      importedModules: ["SwiftUI"]
    )
    let artifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("Demo.o"),
      internalObjectNames: [],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: tmp,
      usesDesktopShims: false,
      usesSwiftArkUI: false
    )
    let compiledAssets = CompiledAssets(
      resourcesDirectory: resSrc,
      infoPlistURL: resSrc.appendingPathComponent("Info.plist"),
      windowsIconURL: nil,
      windowsResourceScriptURL: nil,
      windowsManifestURL: nil,
      linuxIconVariants: [],
      generatedSymbolsSwiftURL: nil
    )

    _ = try HarmonyBuilder.stageProject(
      project: project,
      harmonyArtifacts: artifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: destDir,
      quiet: true,
      assembleHAP: false
    )

    let cmake = try String(
      contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/CMakeLists.txt"),
      encoding: .utf8
    )
    XCTAssertTrue(cmake.contains("CrossUICore.o"))
    XCTAssertTrue(cmake.contains("CrossSwiftUIRuntime.o"))
  }
}
