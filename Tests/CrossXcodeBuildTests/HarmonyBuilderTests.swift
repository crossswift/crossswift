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

  func testHarmonyHvigorStagingWrapsCFgetenvForDesktopAndMobile() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-harmony-cfgetenv-\(UUID().uuidString)")
    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let compiledAssets = CompiledAssets(
      resourcesDirectory: resSrc,
      infoPlistURL: resSrc.appendingPathComponent("Info.plist"),
      windowsIconURL: nil,
      windowsResourceScriptURL: nil,
      windowsManifestURL: nil,
      linuxIconVariants: [],
      generatedSymbolsSwiftURL: nil
    )

    for (name, sdkRoot, isDesktop) in [("MobileDemo", "iphoneos", false), ("DesktopDemo", "macosx", true)] {
      let destDir = tmp.appendingPathComponent("hvigorOut-\(name)")
      let project = makeProject(
        root: tmp,
        name: name,
        productName: name,
        bundleID: "dev.example.\(name.lowercased())",
        importedModules: ["SwiftUI"],
        buildSettings: ["SDKROOT": sdkRoot]
      )
      let artifacts = HarmonyBuildArtifacts(
        runtimeDirectory: runtimeSrc,
        appObjectURL: runtimeSrc.appendingPathComponent("\(name).o"),
        internalObjectNames: [],
        staticLinuxSDKURL: tmp,
        nativeAPISwiftRoot: tmp,
        usesDesktopShims: false,
        usesSwiftArkUI: false,
        isDesktopApp: isDesktop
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
      XCTAssertTrue(cmake.contains("-Wl,--wrap=_CFProcessPath -Wl,--wrap=__CFgetenv"))
      XCTAssertFalse(cmake.contains("--wrap=getenv"))

      let appHost = try String(
        contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/app_host.cpp"),
        encoding: .utf8
      )
      XCTAssertTrue(
        appHost.contains("extern \"C\" __attribute__((weak)) const char* __real___CFgetenv(const char* name);")
      )
      XCTAssertTrue(appHost.contains("extern \"C\" const char* __wrap___CFgetenv(const char* name)"))
    }
  }

  func testRenderAppHostCppCFgetenvWrapperBoundaries() throws {
    let appHost = HarmonyBuilder.renderAppHostCpp(nativeLibName: "desktopuigallery")

    XCTAssertTrue(
      appHost.contains("extern \"C\" __attribute__((weak)) const char* __real___CFgetenv(const char* name);")
    )
    XCTAssertTrue(appHost.contains("std::once_flag g_cf_env_once;"))
    XCTAssertTrue(appHost.contains("std::atomic<const char*> g_cf_home{nullptr};"))
    XCTAssertTrue(appHost.contains("std::atomic<const char*> g_cf_xdg_config_home{nullptr};"))

    let wrapStart = try XCTUnwrap(
      appHost.range(of: "extern \"C\" const char* __wrap___CFgetenv(const char* name) {")
    )
    let wrapEnd = try XCTUnwrap(
      appHost.range(of: "\nnamespace {", range: wrapStart.upperBound..<appHost.endIndex)
    )
    let wrapBody = String(appHost[wrapStart.lowerBound..<wrapEnd.lowerBound])

    XCTAssertTrue(wrapBody.contains("if (name != nullptr)"))
    XCTAssertTrue(wrapBody.contains("std::strcmp(name, \"XDG_CONFIG_HOME\") == 0"))
    XCTAssertTrue(wrapBody.contains("std::strcmp(name, \"HOME\") == 0"))
    XCTAssertTrue(wrapBody.contains("if (__real___CFgetenv != nullptr)"))
    XCTAssertTrue(wrapBody.contains("return __real___CFgetenv(name);"))
    XCTAssertFalse(wrapBody.contains("XDG_DATA_HOME"))
    XCTAssertFalse(wrapBody.contains("XDG_CACHE_HOME"))
    XCTAssertFalse(wrapBody.contains("std::getenv"))

    let cfgStart = try XCTUnwrap(appHost.range(of: "static napi_value ConfigureResources("))
    let cfgEnd = try XCTUnwrap(
      appHost.range(of: "static napi_value ReopenApp(", range: cfgStart.upperBound..<appHost.endIndex)
    )
    let configBody = String(appHost[cfgStart.lowerBound..<cfgEnd.lowerBound])

    XCTAssertTrue(configBody.contains("if (!resDir.empty() && resDir[0] == '/')"))
    XCTAssertTrue(configBody.contains("mkdir(configHome.c_str(), 0700) == 0"))
    XCTAssertTrue(configBody.contains("errno == EEXIST && IsExistingDirectory(configHome)"))
    XCTAssertTrue(configBody.contains("setenv(\"XDG_CONFIG_HOME\", configHome.c_str(), 1);"))
    XCTAssertTrue(configBody.contains("PublishCFEnvPaths(sandboxHome, configReady ? configHome : std::string());"))
    XCTAssertFalse(configBody.contains("/data/storage/"))
    XCTAssertFalse(configBody.contains("/home/"))
  }

  func testHarmonyHvigorStagingWiresOhosNetHttpBridgeAndPermission() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-harmony-http-\(UUID().uuidString)")
    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    let destDir = tmp.appendingPathComponent("hvigorOut")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let project = makeProject(
      root: tmp,
      name: "HttpDemo",
      productName: "HttpDemo",
      bundleID: "dev.example.httpdemo",
      importedModules: ["SwiftUI"]
    )
    let artifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("HttpDemo.o"),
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

    let appHostCpp = HarmonyBuilder.renderAppHostCpp(nativeLibName: "httpdemo")
    XCTAssertTrue(appHostCpp.contains("harmony_http_request"))
    XCTAssertTrue(appHostCpp.contains("harmony_http_free_response"))
    XCTAssertTrue(appHostCpp.contains("registerHttpHost"))
    XCTAssertTrue(appHostCpp.contains("napi_create_threadsafe_function"))

    let entryAbility = try String(
      contentsOf: destDir.appendingPathComponent("entry/src/main/ets/entryability/EntryAbility.ets"),
      encoding: .utf8
    )
    XCTAssertTrue(entryAbility.contains("import http from '@ohos.net.http';"))
    XCTAssertTrue(entryAbility.contains("class HarmonyHttpHost"))
    XCTAssertTrue(entryAbility.contains("nativeApp.registerHttpHost(new HarmonyHttpHost());"))

    let indexDTS = try String(
      contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/types/libhttpdemo/Index.d.ts"),
      encoding: .utf8
    )
    XCTAssertTrue(indexDTS.contains("registerHttpHost"))

    let moduleJSON = try String(
      contentsOf: destDir.appendingPathComponent("entry/src/main/module.json5"),
      encoding: .utf8
    )
    XCTAssertTrue(moduleJSON.contains("ohos.permission.INTERNET"))
  }

  func testRenderHarmonyAppHostSwiftRoutesBothEntrypointsThroughMakeLayoutEngine() {
    let mobileHost = HarmonyBuilder.renderHarmonyAppHostSwift(
      appTypeName: "MobileApp",
      usesDesktopShims: false
    )
    XCTAssertTrue(mobileHost.contains("layoutEngine: backend.makeLayoutEngine()"))
    XCTAssertFalse(mobileHost.contains("LayoutEngine(textMeasurer:"))

    let desktopHost = HarmonyBuilder.renderHarmonyAppHostSwift(
      appTypeName: "DesktopApp",
      usesDesktopShims: true
    )
    XCTAssertTrue(desktopHost.contains("layoutEngine: session.backend.makeLayoutEngine()"))
    XCTAssertFalse(desktopHost.contains("LayoutEngine(textMeasurer:"))
  }
}
