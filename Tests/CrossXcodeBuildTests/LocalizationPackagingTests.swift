import Foundation
import XCTest

@testable import CrossXcodeBuild

final class LocalizationPackagingTests: MobileBuildTestCase {
  func testWasmStagingPackagesLprojStringsIntoWebManifest() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(
      "CrossXcodeBuildWasmLproj-\(UUID().uuidString)",
      isDirectory: true
    )
    defer { try? fm.removeItem(at: tmp) }

    let enDir = tmp.appendingPathComponent("App/en.lproj", isDirectory: true)
    let zhDir = tmp.appendingPathComponent("App/zh-Hans.lproj", isDirectory: true)
    try fm.createDirectory(at: enDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: zhDir, withIntermediateDirectories: true)

    let enStrings = enDir.appendingPathComponent("Localizable.strings")
    let zhStrings = zhDir.appendingPathComponent("Localizable.strings")
    try "\"app.title\" = \"Demo\";\n\"menu.quit\" = \"Quit \\\"Demo\\\"\";\n"
      .write(to: enStrings, atomically: true, encoding: .utf8)
    let zhBinary = try PropertyListSerialization.data(
      fromPropertyList: ["app.title": "演示", "menu.quit": "退出"],
      format: .binary,
      options: 0
    )
    try zhBinary.write(to: zhStrings)

    let target = ResolvedTarget(
      name: "App",
      productName: "App",
      executableName: "App",
      bundleIdentifier: "io.example.app",
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "5.9",
      defaultActorIsolation: nil,
      activeCompilationConditions: [],
      preprocessorDefinitions: [],
      infoPlistFile: nil,
      infoPlistKeys: [:],
      copyright: nil,
      categoryType: nil,
      isAccessoryApp: false,
      generateAssetSymbols: false,
      appIconName: "AppIcon",
      swiftSources: [],
      cSources: [],
      assetCatalogs: [],
      stringCatalogs: [],
      otherResources: [enStrings, zhStrings],
      buildSettings: ["PRODUCT_NAME": "App"],
      importedModules: ["SwiftUI"]
    )
    let project = ResolvedXcodeProject(
      projectURL: tmp.appendingPathComponent("App.xcodeproj"),
      projectRootURL: tmp,
      projectName: "App",
      configuration: .debug,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: ["SwiftUI"],
      skippedDarwinOnlyProducts: []
    )

    let compiled = try AssetAndIconCompiler().compile(
      project: project,
      stagingRoot: tmp.appendingPathComponent("AssetsStaging"),
      platform: .wasm
    )
    let webResourcesDest = tmp.appendingPathComponent("WebOut/Resources")
    try ApplicationStager().stageWasmResourcesOnly(
      project: project,
      compiledAssets: compiled,
      adaptedPackageDirectories: [],
      resourcesDestURL: webResourcesDest
    )

    let manifestURL = webResourcesDest.appendingPathComponent("web-manifest.json")
    let data = try Data(contentsOf: manifestURL)
    let manifest = try XCTUnwrap(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    let lproj = try XCTUnwrap(manifest["lproj"] as? [String: [String: [String: String]]])
    XCTAssertEqual(lproj["en"]?["Localizable"]?["app.title"], "Demo")
    XCTAssertEqual(lproj["en"]?["Localizable"]?["menu.quit"], "Quit \"Demo\"")
    XCTAssertEqual(lproj["zh-Hans"]?["Localizable"]?["app.title"], "演示")
    XCTAssertEqual(lproj["zh-Hans"]?["Localizable"]?["menu.quit"], "退出")
  }

  func testWasmEssentialsRewriteInjectsPortableLocaleImport() {
    let source = """
      import Foundation
      import SwiftUI
      let l = Locale(identifier: "zh-Hans")
      """
    let rewritten = SwiftPMBackend.rewriteFoundationImport(source, mode: .essentials)
    XCTAssertTrue(rewritten.contains("import FoundationEssentials"))
    XCTAssertTrue(rewritten.contains("import struct CrossSwiftUIRuntime.Locale"))
    let repeated = SwiftPMBackend.rewriteFoundationImport(rewritten, mode: .essentials)
    XCTAssertEqual(
      repeated.components(separatedBy: "import struct CrossSwiftUIRuntime.Locale").count,
      2
    )
  }

  func testHarmonySwiftUIAndSwiftArkUIStageLprojAndConfigureMainBundleRoot() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(
      "CrossXcodeBuildHarmonyLproj-\(UUID().uuidString)",
      isDirectory: true
    )
    defer { try? fm.removeItem(at: tmp) }

    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc", isDirectory: true)
    let resSrc = tmp.appendingPathComponent("resSrc", isDirectory: true)
    let enLproj = resSrc.appendingPathComponent("en.lproj", isDirectory: true)
    let zhLproj = resSrc.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: enLproj, withIntermediateDirectories: true)
    try fm.createDirectory(at: zhLproj, withIntermediateDirectories: true)
    try "\"hello\" = \"Hello\";\n".write(
      to: enLproj.appendingPathComponent("Localizable.strings"),
      atomically: true,
      encoding: .utf8
    )
    try "\"hello\" = \"你好\";\n".write(
      to: zhLproj.appendingPathComponent("Localizable.strings"),
      atomically: true,
      encoding: .utf8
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

    // 1. CrossSwiftUI HarmonyOS staging
    let swiftUIDest = tmp.appendingPathComponent("hvigorSwiftUI")
    let swiftUIProject = makeProject(
      root: tmp,
      name: "Demo",
      productName: "Demo",
      bundleID: "dev.example.demo",
      importedModules: ["SwiftUI"]
    )
    let swiftUIArtifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("Demo.o"),
      internalObjectNames: [],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: tmp,
      usesDesktopShims: false,
      usesSwiftArkUI: false
    )
    _ = try HarmonyBuilder.stageProject(
      project: swiftUIProject,
      harmonyArtifacts: swiftUIArtifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: swiftUIDest,
      quiet: true,
      assembleHAP: false
    )
    XCTAssertTrue(
      fm.fileExists(
        atPath: swiftUIDest
          .appendingPathComponent("entry/src/main/resources/rawfile/Resources/zh-Hans.lproj/Localizable.strings")
          .path
      )
    )
    let napiCpp = try String(
      contentsOf: swiftUIDest.appendingPathComponent("entry/src/main/cpp/app_host.cpp"),
      encoding: .utf8
    )
    XCTAssertTrue(napiCpp.contains("setenv(\"CFProcessPath\", fakeExe.c_str(), 1);"))
    XCTAssertTrue(napiCpp.contains("setenv(\"CROSS_SWIFTUI_RESOURCES_DIR\", resDir.c_str(), 1);"))

    // 2. SwiftArkUI HarmonyOS staging
    let arkUIDest = tmp.appendingPathComponent("hvigorArkUI")
    let arkUIProject = makeProject(
      root: tmp,
      name: "ArkDemo",
      productName: "ArkDemo",
      bundleID: "dev.example.arkdemo",
      importedModules: ["SwiftArkUI"]
    )
    let arkUIArtifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("ArkDemo.o"),
      internalObjectNames: [],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: nil,
      usesDesktopShims: false,
      usesSwiftArkUI: true
    )
    _ = try SwiftArkUIBuilder.stageProject(
      project: arkUIProject,
      harmonyArtifacts: arkUIArtifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: arkUIDest,
      quiet: true,
      assembleHAP: false
    )
    XCTAssertTrue(
      fm.fileExists(
        atPath: arkUIDest
          .appendingPathComponent("entry/src/main/resources/rawfile/Resources/en.lproj/Localizable.strings")
          .path
      )
    )
    XCTAssertTrue(
      fm.fileExists(
        atPath: arkUIDest
          .appendingPathComponent("entry/src/main/resources/rawfile/Resources/zh-Hans.lproj/Localizable.strings")
          .path
      )
    )
    let entryAbility = try String(
      contentsOf: arkUIDest.appendingPathComponent("entry/src/main/ets/entryability/EntryAbility.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(entryAbility.contains("extractRawResources()"))
    XCTAssertTrue(entryAbility.contains("nativeArkUI.configureResources(resourcesDir, language)"))
    let arkUICpp = try String(
      contentsOf: arkUIDest.appendingPathComponent("entry/src/main/cpp/ArkUINAPI.cpp"),
      encoding: .utf8
    )
    XCTAssertTrue(arkUICpp.contains("NapiConfigureResources"))
    XCTAssertTrue(arkUICpp.contains("CROSS_SWIFTUI_RESOURCES_DIR"))
    XCTAssertTrue(arkUICpp.contains("swift_arkui_configure_resources"))
  }
}
