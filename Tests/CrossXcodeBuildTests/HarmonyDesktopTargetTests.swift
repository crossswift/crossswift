import Foundation
import XCTest

@testable import CrossXcodeBuild

final class HarmonyDesktopTargetTests: MobileBuildTestCase {
  private func makeHarmonyProject(
    root: URL,
    name: String = "DemoApp",
    importedModules: [String] = ["SwiftUI"],
    inferredCrossSwiftModules: [String] = ["SwiftUI"],
    buildSettings: [String: String] = [:],
    isAccessoryApp: Bool = false
  ) -> ResolvedXcodeProject {
    var mergedSettings = ["PRODUCT_NAME": name]
    for (k, v) in buildSettings {
      mergedSettings[k] = v
    }
    let target = ResolvedTarget(
      name: name,
      productName: name,
      executableName: name,
      bundleIdentifier: "dev.example.\(name.lowercased())",
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "5.9",
      defaultActorIsolation: nil,
      activeCompilationConditions: ["DEBUG"],
      preprocessorDefinitions: [],
      infoPlistFile: nil,
      infoPlistKeys: ["CFBundleDisplayName": name],
      copyright: nil,
      categoryType: nil,
      isAccessoryApp: isAccessoryApp,
      generateAssetSymbols: false,
      appIconName: "AppIcon",
      swiftSources: [],
      cSources: [],
      assetCatalogs: [],
      stringCatalogs: [],
      otherResources: [],
      buildSettings: mergedSettings,
      importedModules: importedModules
    )
    return ResolvedXcodeProject(
      projectURL: root.appendingPathComponent("\(name).xcodeproj"),
      projectRootURL: root,
      projectName: name,
      configuration: .release,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: inferredCrossSwiftModules,
      skippedDarwinOnlyProducts: []
    )
  }

  private func makeSyntheticCrossSwiftRoot(at root: URL) throws {
    let fm = FileManager.default
    let hostDir = root.appendingPathComponent("Sources/CrossSwiftUI/Harmony/ArkTS")
    try fm.createDirectory(at: hostDir, withIntermediateDirectories: true)
    try """
    import nativeApp from 'lib{{NATIVE_LIB_NAME}}.so';
    const SURFACE_LIB = '{{NATIVE_SURFACE_LIB_NAME}}';
    const IS_DESKTOP = {{IS_DESKTOP}};
    """.write(
      to: hostDir.appendingPathComponent("CrossSwiftUIHost.ets"),
      atomically: true,
      encoding: .utf8
    )
  }

  private func makeEmptyCompiledAssets(at resSrc: URL) -> CompiledAssets {
    CompiledAssets(
      resourcesDirectory: resSrc,
      infoPlistURL: resSrc.appendingPathComponent("Info.plist"),
      windowsIconURL: nil,
      windowsResourceScriptURL: nil,
      windowsManifestURL: nil,
      linuxIconVariants: [],
      generatedSymbolsSwiftURL: nil
    )
  }

  func testPureSwiftUIMacOSProjectSelectsDesktopFormFactorWithoutDesktopShims() {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("harmony-desktop-pure-\(UUID().uuidString)")
    for sdk in [
      "macosx",
      "macosx15.0",
      "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX15.0.sdk",
    ] {
      let project = makeHarmonyProject(
        root: tmp,
        name: "MobileNamedOnPurpose",
        importedModules: ["SwiftUI"],
        inferredCrossSwiftModules: ["SwiftUI"],
        buildSettings: ["SDKROOT": sdk]
      )
      XCTAssertFalse(HarmonyBuilder.usesDesktopShims(project: project), sdk)
      XCTAssertEqual(HarmonyBuilder.formFactor(for: project), .desktop, sdk)
      XCTAssertTrue(HarmonyBuilder.isDesktopApp(project: project), sdk)
      XCTAssertEqual(
        HarmonyBuilder.swiftCompilationConditions(for: project),
        ["CROSS_SWIFTUI_HARMONY", "CROSS_SWIFTUI_HARMONY_DESKTOP"],
        sdk
      )
    }
  }

  func testIOSProjectStaysMobileEvenWithDesktopNameOrExtraShims() {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("harmony-mobile-ios-\(UUID().uuidString)")

    let pureIOS = makeHarmonyProject(
      root: tmp,
      name: "DesktopUIGallery",
      importedModules: ["SwiftUI"],
      inferredCrossSwiftModules: ["SwiftUI"],
      buildSettings: ["SDKROOT": "iphoneos"]
    )
    XCTAssertFalse(HarmonyBuilder.usesDesktopShims(project: pureIOS))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: pureIOS), .mobile)
    XCTAssertFalse(HarmonyBuilder.isDesktopApp(project: pureIOS))
    XCTAssertEqual(
      HarmonyBuilder.swiftCompilationConditions(for: pureIOS),
      ["CROSS_SWIFTUI_HARMONY"]
    )

    let shimIOS = makeHarmonyProject(
      root: tmp,
      name: "UIKitMobileApp",
      importedModules: ["SwiftUI", "UIKit", "CryptoKit"],
      inferredCrossSwiftModules: ["SwiftUI", "UIKit", "CryptoKit"],
      buildSettings: ["SDKROOT": "iphonesimulator"]
    )
    XCTAssertTrue(HarmonyBuilder.usesDesktopShims(project: shimIOS))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: shimIOS), .mobile)
    XCTAssertFalse(HarmonyBuilder.isDesktopApp(project: shimIOS))
    XCTAssertEqual(
      HarmonyBuilder.swiftCompilationConditions(for: shimIOS),
      ["CROSS_SWIFTUI_HARMONY", "CROSS_SWIFTUI_HARMONY_SHIMS"]
    )

    let shimMac = makeHarmonyProject(
      root: tmp,
      name: "AppKitDesktopApp",
      importedModules: ["SwiftUI", "AppKit", "SQLite3"],
      inferredCrossSwiftModules: ["SwiftUI", "AppKit", "SQLite3"],
      buildSettings: ["SDKROOT": "macosx"]
    )
    XCTAssertTrue(HarmonyBuilder.usesDesktopShims(project: shimMac))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: shimMac), .desktop)
    XCTAssertTrue(HarmonyBuilder.isDesktopApp(project: shimMac))
    XCTAssertEqual(
      HarmonyBuilder.swiftCompilationConditions(for: shimMac),
      ["CROSS_SWIFTUI_HARMONY", "CROSS_SWIFTUI_HARMONY_DESKTOP", "CROSS_SWIFTUI_HARMONY_SHIMS"]
    )
  }

  func testSupportedPlatformsDeploymentTargetsAndUnknownSDKFallback() {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("harmony-fallback-\(UUID().uuidString)")

    // SDKROOT=auto with macOS-only SUPPORTED_PLATFORMS -> desktop without shims.
    let autoMacOnly = makeHarmonyProject(
      root: tmp,
      name: "AutoMac",
      buildSettings: [
        "SDKROOT": "auto",
        "SUPPORTED_PLATFORMS": "macosx",
      ]
    )
    XCTAssertFalse(HarmonyBuilder.usesDesktopShims(project: autoMacOnly))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: autoMacOnly), .desktop)

    // SDKROOT=auto with iOS-only SUPPORTED_PLATFORMS -> mobile even with shims.
    let autoIOSOnly = makeHarmonyProject(
      root: tmp,
      name: "AutoIOS",
      importedModules: ["SwiftUI", "CryptoKit"],
      inferredCrossSwiftModules: ["SwiftUI", "CryptoKit"],
      buildSettings: [
        "SDKROOT": "auto",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
      ]
    )
    XCTAssertTrue(HarmonyBuilder.usesDesktopShims(project: autoIOSOnly))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: autoIOSOnly), .mobile)

    // Missing SDKROOT with macOS-only deployment target -> desktop without shims.
    let macDeployOnly = makeHarmonyProject(
      root: tmp,
      name: "DeployMac",
      buildSettings: ["MACOSX_DEPLOYMENT_TARGET": "14.0"]
    )
    XCTAssertFalse(HarmonyBuilder.usesDesktopShims(project: macDeployOnly))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: macDeployOnly), .desktop)

    // Missing SDKROOT with iOS-only deployment target -> mobile even with shims.
    let iosDeployOnly = makeHarmonyProject(
      root: tmp,
      name: "DeployIOS",
      importedModules: ["SwiftUI", "SQLite3"],
      inferredCrossSwiftModules: ["SwiftUI", "SQLite3"],
      buildSettings: ["IPHONEOS_DEPLOYMENT_TARGET": "18.0"]
    )
    XCTAssertTrue(HarmonyBuilder.usesDesktopShims(project: iosDeployOnly))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: iosDeployOnly), .mobile)

    // Unknown/unset SDKROOT with no platform-specific settings preserves legacy inference.
    let unknownPureSwiftUI = makeHarmonyProject(
      root: tmp,
      name: "UnknownPure",
      buildSettings: ["SDKROOT": "ohos"]
    )
    XCTAssertFalse(HarmonyBuilder.usesDesktopShims(project: unknownPureSwiftUI))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: unknownPureSwiftUI), .mobile)

    let unknownWithShims = makeHarmonyProject(
      root: tmp,
      name: "UnknownDesktop",
      importedModules: ["SwiftUI", "AppKit"],
      inferredCrossSwiftModules: ["SwiftUI", "AppKit"],
      buildSettings: [:]
    )
    XCTAssertTrue(HarmonyBuilder.usesDesktopShims(project: unknownWithShims))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: unknownWithShims), .desktop)
    XCTAssertEqual(
      HarmonyBuilder.swiftCompilationConditions(for: unknownWithShims),
      ["CROSS_SWIFTUI_HARMONY", "CROSS_SWIFTUI_HARMONY_DESKTOP", "CROSS_SWIFTUI_HARMONY_SHIMS"]
    )
  }

  func testSwiftUIFacadeDecouplesHarmonyShimsFromDesktopFormFactor() throws {
    let facadeURL = repositoryRoot.appendingPathComponent("Sources/Facades/SwiftUI/SwiftUI.swift")
    let source = try String(contentsOf: facadeURL, encoding: .utf8)
      .replacingOccurrences(of: "\r\n", with: "\n")
    let harmonyStart = try XCTUnwrap(source.range(of: "#elseif CROSS_SWIFTUI_HARMONY"))
    let harmonyEnd = try XCTUnwrap(
      source.range(of: "\n#else\n", range: harmonyStart.upperBound..<source.endIndex)
    )
    let harmonySection = String(source[harmonyStart.lowerBound..<harmonyEnd.lowerBound])

    XCTAssertTrue(harmonySection.contains("CROSS_SWIFTUI_HARMONY_SHIMS"))
    XCTAssertTrue(harmonySection.contains("canImport(CrossAppKit)"))
    XCTAssertTrue(harmonySection.contains("canImport(CrossUIKit)"))
    XCTAssertTrue(harmonySection.contains("canImport(CrossFoundation)"))
    XCTAssertTrue(harmonySection.contains("canImport(CoreGraphics)"))
    XCTAssertFalse(harmonySection.contains("CROSS_SWIFTUI_HARMONY_DESKTOP"))
  }

  func testStagingPureSwiftUIDesktopProjectProduces2in1WithoutCShimsAndPreservesMobile() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory
      .appendingPathComponent("harmony-stage-formfactor-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }

    let fakeCrossSwiftRoot = tmp.appendingPathComponent("crossswift")
    try makeSyntheticCrossSwiftRoot(at: fakeCrossSwiftRoot)

    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    let compiledAssets = makeEmptyCompiledAssets(at: resSrc)

    // 1. Pure SwiftUI macOS project -> 2in1 desktop HAP, IS_DESKTOP=true, no cshims.
    let desktopProject = makeHarmonyProject(
      root: tmp,
      name: "PureMacApp",
      importedModules: ["SwiftUI"],
      inferredCrossSwiftModules: ["SwiftUI"],
      buildSettings: [
        "SDKROOT": "macosx",
        "MACOSX_DEPLOYMENT_TARGET": "14.0",
      ]
    )
    let desktopDest = tmp.appendingPathComponent("staged-desktop")
    let desktopArtifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("PureMacApp.o"),
      internalObjectNames: ["Combine.o"],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: tmp,
      usesDesktopShims: false
    )
    _ = try HarmonyBuilder.stageProject(
      project: desktopProject,
      harmonyArtifacts: desktopArtifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: fakeCrossSwiftRoot,
      destinationDir: desktopDest,
      quiet: true,
      assembleHAP: false
    )

    let desktopModuleJSON = try String(
      contentsOf: desktopDest.appendingPathComponent("entry/src/main/module.json5"),
      encoding: .utf8
    )
    XCTAssertTrue(desktopModuleJSON.contains("\"deviceTypes\": [\"2in1\"]"))
    XCTAssertFalse(desktopModuleJSON.contains("\"phone\""))
    XCTAssertFalse(desktopModuleJSON.contains("\"tablet\""))
    XCTAssertTrue(desktopModuleJSON.contains("\"launchType\": \"singleton\""))
    XCTAssertTrue(desktopModuleJSON.contains("ohos.permission.SET_WINDOW_TRANSPARENT"))

    let desktopEntryETS = try String(
      contentsOf: desktopDest.appendingPathComponent("entry/src/main/ets/entryability/EntryAbility.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(desktopEntryETS.contains("class HarmonyWindowHost"))
    XCTAssertTrue(desktopEntryETS.contains("nativeApp.registerWindowHost(host)"))
    XCTAssertFalse(desktopEntryETS.contains("setWindowLayoutFullScreen"))

    let desktopIndexETS = try String(
      contentsOf: desktopDest.appendingPathComponent("entry/src/main/ets/pages/Index.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(desktopIndexETS.contains("const IS_DESKTOP = true;"))
    XCTAssertFalse(desktopIndexETS.contains("{{IS_DESKTOP}}"))

    let desktopCMake = try String(
      contentsOf: desktopDest.appendingPathComponent("entry/src/main/cpp/CMakeLists.txt"),
      encoding: .utf8
    )
    XCTAssertFalse(desktopCMake.contains("cshims/"))
    XCTAssertFalse(
      fm.fileExists(atPath: desktopDest.appendingPathComponent("entry/src/main/cpp/cshims").path)
    )

    // 2. Pure SwiftUI iOS project -> phone/tablet/2in1 mobile HAP, IS_DESKTOP=false.
    let mobileProject = makeHarmonyProject(
      root: tmp,
      name: "PureIOSApp",
      importedModules: ["SwiftUI"],
      inferredCrossSwiftModules: ["SwiftUI"],
      buildSettings: [
        "SDKROOT": "iphoneos",
        "IPHONEOS_DEPLOYMENT_TARGET": "18.0",
        "TARGETED_DEVICE_FAMILY": "1,2",
      ]
    )
    let mobileDest = tmp.appendingPathComponent("staged-mobile")
    let mobileArtifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("PureIOSApp.o"),
      internalObjectNames: ["Combine.o"],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: tmp,
      usesDesktopShims: false
    )
    _ = try HarmonyBuilder.stageProject(
      project: mobileProject,
      harmonyArtifacts: mobileArtifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: fakeCrossSwiftRoot,
      destinationDir: mobileDest,
      quiet: true,
      assembleHAP: false
    )

    let mobileModuleJSON = try String(
      contentsOf: mobileDest.appendingPathComponent("entry/src/main/module.json5"),
      encoding: .utf8
    )
    XCTAssertTrue(mobileModuleJSON.contains("\"deviceTypes\": [\"phone\", \"tablet\", \"2in1\"]"))
    XCTAssertFalse(mobileModuleJSON.contains("\"launchType\": \"singleton\""))
    XCTAssertFalse(mobileModuleJSON.contains("ohos.permission.SET_WINDOW_TRANSPARENT"))

    let mobileEntryETS = try String(
      contentsOf: mobileDest.appendingPathComponent("entry/src/main/ets/entryability/EntryAbility.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(mobileEntryETS.contains("setWindowLayoutFullScreen"))
    XCTAssertTrue(mobileEntryETS.contains("syncAvoidArea"))
    XCTAssertFalse(mobileEntryETS.contains("class HarmonyWindowHost"))

    let mobileIndexETS = try String(
      contentsOf: mobileDest.appendingPathComponent("entry/src/main/ets/pages/Index.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(mobileIndexETS.contains("const IS_DESKTOP = false;"))

    // 3. iOS project importing extra framework shims -> stays mobile form factor, not turned into PC.
    let shimMobileProject = makeHarmonyProject(
      root: tmp,
      name: "ShimIOSApp",
      importedModules: ["SwiftUI", "UIKit", "CryptoKit"],
      inferredCrossSwiftModules: ["SwiftUI", "UIKit", "CryptoKit"],
      buildSettings: [
        "SDKROOT": "iphoneos",
        "IPHONEOS_DEPLOYMENT_TARGET": "18.0",
      ]
    )
    let shimMobileDest = tmp.appendingPathComponent("staged-shim-mobile")
    let shimMobileArtifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("ShimIOSApp.o"),
      internalObjectNames: ["CrossFoundation.o", "CrossUIKit.o", "UIKit.o", "CrossSwiftUI.o"],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: tmp,
      usesDesktopShims: true
    )
    _ = try HarmonyBuilder.stageProject(
      project: shimMobileProject,
      harmonyArtifacts: shimMobileArtifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: fakeCrossSwiftRoot,
      destinationDir: shimMobileDest,
      quiet: true,
      assembleHAP: false
    )

    let shimMobileModuleJSON = try String(
      contentsOf: shimMobileDest.appendingPathComponent("entry/src/main/module.json5"),
      encoding: .utf8
    )
    XCTAssertTrue(shimMobileModuleJSON.contains("\"deviceTypes\": [\"phone\", \"tablet\", \"2in1\"]"))
    XCTAssertFalse(shimMobileModuleJSON.contains("\"launchType\": \"singleton\""))
    let shimMobileEntryETS = try String(
      contentsOf: shimMobileDest.appendingPathComponent("entry/src/main/ets/entryability/EntryAbility.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(shimMobileEntryETS.contains("setWindowLayoutFullScreen"))
    XCTAssertFalse(shimMobileEntryETS.contains("class HarmonyWindowHost"))
    let shimMobileIndexETS = try String(
      contentsOf: shimMobileDest.appendingPathComponent("entry/src/main/ets/pages/Index.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(shimMobileIndexETS.contains("const IS_DESKTOP = false;"))
  }

  func testRealGalleryProjectsResolveExpectedHarmonyFormFactorAndShims() throws {
    let loader = XcodeProjectLoader()
    let desktopURL = repositoryRoot.appendingPathComponent("Examples/DesktopUIGallery/DesktopUIGallery.xcodeproj")
    let mobileURL = repositoryRoot.appendingPathComponent("Examples/MobileUIGallery/MobileUIGallery.xcodeproj")

    let desktopProject = try loader.load(from: desktopURL, configuration: .release)
    XCTAssertFalse(HarmonyBuilder.usesDesktopShims(project: desktopProject))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: desktopProject), .desktop)
    XCTAssertEqual(
      HarmonyBuilder.swiftCompilationConditions(for: desktopProject),
      ["CROSS_SWIFTUI_HARMONY", "CROSS_SWIFTUI_HARMONY_DESKTOP"]
    )

    let mobileProject = try loader.load(from: mobileURL, configuration: .release)
    XCTAssertFalse(HarmonyBuilder.usesDesktopShims(project: mobileProject))
    XCTAssertEqual(HarmonyBuilder.formFactor(for: mobileProject), .mobile)
    XCTAssertEqual(
      HarmonyBuilder.swiftCompilationConditions(for: mobileProject),
      ["CROSS_SWIFTUI_HARMONY"]
    )

    let fm = FileManager.default
    let tmp = fm.temporaryDirectory
      .appendingPathComponent("harmony-gallery-stage-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }
    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    let compiledAssets = makeEmptyCompiledAssets(at: resSrc)

    let hostTemplate = repositoryRoot.appendingPathComponent(
      "Sources/CrossSwiftUI/Harmony/ArkTS/CrossSwiftUIHost.ets"
    )
    let stageRoot: URL
    if fm.fileExists(atPath: hostTemplate.path) {
      stageRoot = repositoryRoot
    } else {
      stageRoot = tmp.appendingPathComponent("synthetic-crossswift")
      try makeSyntheticCrossSwiftRoot(at: stageRoot)
    }

    let desktopOut = tmp.appendingPathComponent("DesktopUIGallery")
    _ = try HarmonyBuilder.stageProject(
      project: desktopProject,
      harmonyArtifacts: HarmonyBuildArtifacts(
        runtimeDirectory: runtimeSrc,
        appObjectURL: runtimeSrc.appendingPathComponent("DesktopUIGallery.o"),
        internalObjectNames: ["Combine.o"],
        staticLinuxSDKURL: tmp,
        nativeAPISwiftRoot: tmp,
        usesDesktopShims: false,
        isDesktopApp: HarmonyBuilder.isDesktopApp(project: desktopProject, usesDesktopShims: false)
      ),
      compiledAssets: compiledAssets,
      crossSwiftRoot: stageRoot,
      destinationDir: desktopOut,
      quiet: true,
      assembleHAP: false
    )
    let desktopModuleJSON = try String(
      contentsOf: desktopOut.appendingPathComponent("entry/src/main/module.json5"),
      encoding: .utf8
    )
    XCTAssertTrue(desktopModuleJSON.contains("\"deviceTypes\": [\"2in1\"]"))
    XCTAssertFalse(desktopModuleJSON.contains("\"phone\""))

    let mobileOut = tmp.appendingPathComponent("MobileUIGallery")
    _ = try HarmonyBuilder.stageProject(
      project: mobileProject,
      harmonyArtifacts: HarmonyBuildArtifacts(
        runtimeDirectory: runtimeSrc,
        appObjectURL: runtimeSrc.appendingPathComponent("MobileUIGallery.o"),
        internalObjectNames: ["Combine.o"],
        staticLinuxSDKURL: tmp,
        nativeAPISwiftRoot: tmp,
        usesDesktopShims: false,
        isDesktopApp: HarmonyBuilder.isDesktopApp(project: mobileProject, usesDesktopShims: false)
      ),
      compiledAssets: compiledAssets,
      crossSwiftRoot: stageRoot,
      destinationDir: mobileOut,
      quiet: true,
      assembleHAP: false
    )
    let mobileModuleJSON = try String(
      contentsOf: mobileOut.appendingPathComponent("entry/src/main/module.json5"),
      encoding: .utf8
    )
    XCTAssertTrue(mobileModuleJSON.contains("\"deviceTypes\": [\"phone\", \"tablet\", \"2in1\"]"))
  }
}
