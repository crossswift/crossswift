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
}
