import Foundation
import XCTest

@testable import CrossXcodeBuild

final class NativeAPIModulePruningTests: XCTestCase {
  private var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  private func makeSyntheticProject(
    in directory: URL,
    swiftSources: [URL] = [],
    importedModules: [String] = ["SwiftUI"],
    buildSettings: [String: String] = [:]
  ) -> ResolvedXcodeProject {
    var settings = buildSettings
    if settings["PRODUCT_NAME"] == nil {
      settings["PRODUCT_NAME"] = "PruneSample"
    }
    let target = ResolvedTarget(
      name: "PruneSample",
      productName: "PruneSample",
      executableName: "PruneSample",
      bundleIdentifier: "dev.crossswift.tests.prunesample",
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "6.0",
      defaultActorIsolation: nil,
      activeCompilationConditions: ["DEBUG"],
      preprocessorDefinitions: [],
      infoPlistFile: nil,
      infoPlistKeys: [:],
      copyright: nil,
      categoryType: nil,
      isAccessoryApp: false,
      generateAssetSymbols: false,
      appIconName: "AppIcon",
      swiftSources: swiftSources,
      cSources: [],
      assetCatalogs: [],
      stringCatalogs: [],
      otherResources: [],
      buildSettings: settings,
      importedModules: importedModules
    )
    return ResolvedXcodeProject(
      projectURL: directory.appendingPathComponent("PruneSample.xcodeproj"),
      projectRootURL: directory,
      projectName: "PruneSample",
      configuration: .debug,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: ["SwiftUI"],
      skippedDarwinOnlyProducts: []
    )
  }

  func testLinuxDesktopUIGalleryEssentialsExcludesShortcutPortalWithShortcut() throws {
    let galleryProject = repositoryRoot
      .appendingPathComponent("Examples/DesktopUIGallery/DesktopUIGallery.xcodeproj")
    let project = try XcodeProjectLoader().load(from: galleryProject, configuration: .debug)

    for mode in [SwiftPMBackend.FoundationMode.essentials, .none] {
      let excluded = SwiftPMBackend.inferredNativeAPIExcludeModules(
        for: project,
        platform: .linux,
        environment: [:],
        foundationMode: mode
      )
      XCTAssertTrue(excluded.contains("shortcut"))
      XCTAssertTrue(excluded.contains("shortcut_manager"))
      XCTAssertTrue(excluded.contains("shortcut_portal"))

      let filter = try XCTUnwrap(
        SwiftPMBackend.resolveNativeAPIModuleFilter(
          for: project,
          platform: .linux,
          environment: [:],
          foundationMode: mode
        )
      )
      XCTAssertEqual(filter.key, "NATIVEAPI_EXCLUDE_MODULES")
      let tokens = Set(filter.value.split(separator: ",").map(String.init))
      XCTAssertTrue(tokens.contains("shortcut"))
      XCTAssertTrue(tokens.contains("shortcut_manager"))
      XCTAssertTrue(tokens.contains("shortcut_portal"))
    }
  }

  func testShortcutPortalExclusionIsScopedToLinuxNonFullModes() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory
      .appendingPathComponent("crossswift-nativeapi-prune-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let appSwift = tmp.appendingPathComponent("App.swift")
    try "import SwiftUI\n@main struct PruneApp: App { var body: some Scene { WindowGroup { Text(\"Hi\") } } }\n"
      .write(to: appSwift, atomically: true, encoding: .utf8)
    let project = makeSyntheticProject(in: tmp, swiftSources: [appSwift], importedModules: ["SwiftUI"])

    // Linux full mode keeps shortcut, shortcut_manager, and shortcut_portal.
    let linuxFull = SwiftPMBackend.inferredNativeAPIExcludeModules(
      for: project,
      platform: .linux,
      environment: [:],
      foundationMode: .full
    )
    XCTAssertFalse(linuxFull.contains("shortcut"))
    XCTAssertFalse(linuxFull.contains("shortcut_manager"))
    XCTAssertFalse(linuxFull.contains("shortcut_portal"))

    // Windows never emits Linux-only shortcut_portal in any Foundation mode.
    for mode in [SwiftPMBackend.FoundationMode.full, .essentials, .none] {
      let windowsExcluded = SwiftPMBackend.inferredNativeAPIExcludeModules(
        for: project,
        platform: .windows,
        environment: [:],
        foundationMode: mode
      )
      XCTAssertFalse(windowsExcluded.contains("shortcut_portal"))
      if mode == .full {
        XCTAssertFalse(windowsExcluded.contains("shortcut"))
        XCTAssertFalse(windowsExcluded.contains("shortcut_manager"))
      } else {
        XCTAssertTrue(windowsExcluded.contains("shortcut"))
        XCTAssertTrue(windowsExcluded.contains("shortcut_manager"))
      }
    }

    // Non-desktop platforms perform no automatic desktop NativeAPI pruning.
    for platform in [TargetPlatform.wasm, .android, .harmonyos] {
      XCTAssertTrue(
        SwiftPMBackend.inferredNativeAPIExcludeModules(
          for: project,
          platform: platform,
          environment: [:],
          foundationMode: .essentials
        ).isEmpty
      )
    }
  }

  func testExplicitOverridesAndDirectNativeAPIImportsAreUnaffectedOnLinuxEssentials() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory
      .appendingPathComponent("crossswift-nativeapi-override-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let plainSwift = tmp.appendingPathComponent("PlainApp.swift")
    try "import SwiftUI\nstruct PlainAppView: View { var body: some View { Text(\"Hi\") } }\n"
      .write(to: plainSwift, atomically: true, encoding: .utf8)

    // Explicit environment overrides take precedence over automatic Linux pruning.
    let plainProject = makeSyntheticProject(in: tmp, swiftSources: [plainSwift], importedModules: ["SwiftUI"])
    XCTAssertNil(
      SwiftPMBackend.resolveNativeAPIModuleFilter(
        for: plainProject,
        platform: .linux,
        environment: ["NATIVEAPI_EXCLUDE_MODULES": "screen_recorder"],
        foundationMode: .essentials
      )
    )
    XCTAssertNil(
      SwiftPMBackend.resolveNativeAPIModuleFilter(
        for: plainProject,
        platform: .linux,
        environment: ["NATIVEAPI_INCLUDE_MODULES": "window,view"],
        foundationMode: .essentials
      )
    )

    // Explicit build settings are returned verbatim without adding shortcut_portal.
    let explicitExcludeProject = makeSyntheticProject(
      in: tmp,
      swiftSources: [plainSwift],
      importedModules: ["SwiftUI"],
      buildSettings: ["NATIVEAPI_EXCLUDE_MODULES": "preferences"]
    )
    let excludeFilter = try XCTUnwrap(
      SwiftPMBackend.resolveNativeAPIModuleFilter(
        for: explicitExcludeProject,
        platform: .linux,
        environment: [:],
        foundationMode: .essentials
      )
    )
    XCTAssertEqual(excludeFilter.key, "NATIVEAPI_EXCLUDE_MODULES")
    XCTAssertEqual(excludeFilter.value, "preferences")

    let explicitIncludeProject = makeSyntheticProject(
      in: tmp,
      swiftSources: [plainSwift],
      importedModules: ["SwiftUI"],
      buildSettings: ["NATIVEAPI_INCLUDE_MODULES": "window,shortcut_portal"]
    )
    let includeFilter = try XCTUnwrap(
      SwiftPMBackend.resolveNativeAPIModuleFilter(
        for: explicitIncludeProject,
        platform: .linux,
        environment: [:],
        foundationMode: .essentials
      )
    )
    XCTAssertEqual(includeFilter.key, "NATIVEAPI_INCLUDE_MODULES")
    XCTAssertEqual(includeFilter.value, "window,shortcut_portal")

    // Direct `import NativeAPI` in app sources keeps the full NativeAPI surface.
    let directNativeSwift = tmp.appendingPathComponent("DirectNativeAPI.swift")
    try "import SwiftUI\nimport NativeAPI\nstruct DirectView: View { var body: some View { Text(\"Hi\") } }\n"
      .write(to: directNativeSwift, atomically: true, encoding: .utf8)
    let directProject = makeSyntheticProject(
      in: tmp,
      swiftSources: [directNativeSwift],
      importedModules: ["NativeAPI", "SwiftUI"]
    )
    XCTAssertTrue(
      SwiftPMBackend.inferredNativeAPIExcludeModules(
        for: directProject,
        platform: .linux,
        environment: [:],
        foundationMode: .essentials
      ).isEmpty
    )
    XCTAssertNil(
      SwiftPMBackend.resolveNativeAPIModuleFilter(
        for: directProject,
        platform: .linux,
        environment: [:],
        foundationMode: .essentials
      )
    )

    // Direct `CNativeAPI` via adapted external package imports also keeps the full surface.
    XCTAssertTrue(
      SwiftPMBackend.inferredNativeAPIExcludeModules(
        for: plainProject,
        platform: .linux,
        environment: [:],
        additionalImports: ["CNativeAPI"],
        foundationMode: .essentials
      ).isEmpty
    )
  }
}
