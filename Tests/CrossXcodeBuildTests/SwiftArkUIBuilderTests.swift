import Foundation
import XCTest

@testable import CrossXcodeBuild

final class SwiftArkUIBuilderTests: MobileBuildTestCase {
  func testHarmonyArkUIEntryGenerationAndHvigorStagingUsesLibSwiftArkUI() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-arkui-hvigor-\(UUID().uuidString)")
    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    let destDir = tmp.appendingPathComponent("hvigorOut")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let entry = SwiftArkUIBuilder.entrySwift
    XCTAssertTrue(entry.contains("@_cdecl(\"swift_arkui_app_bootstrap\")"))
    XCTAssertTrue(entry.contains("registerSession(makeArkUISession)"))

    // 2. Hvigor project staging with clean libswiftarkui / swiftarkui N-API module
    let project = makeProject(
      root: tmp,
      name: "Example",
      productName: "SampleLibraryExample",
      bundleID: "dev.example.demo.mobile.example",
      importedModules: ["SwiftArkUI"]
    )
    let artifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("SampleLibraryExample.o"),
      internalObjectNames: ["SampleLibrary.o"],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: nil,
      usesDesktopShims: false,
      usesSwiftArkUI: true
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

    let hap = try SwiftArkUIBuilder.stageProject(
      project: project,
      harmonyArtifacts: artifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: destDir,
      quiet: true,
      assembleHAP: false
    )
    XCTAssertNil(hap)

    let appManifest = try String(contentsOf: destDir.appendingPathComponent("AppScope/app.json5"), encoding: .utf8)
    XCTAssertTrue(appManifest.contains("\"bundleName\": \"\(project.mainTarget.bundleIdentifier)\""))
    XCTAssertTrue(appManifest.contains("\"vendor\": \"CrossSwift\""))

    let entryOhPkg = try String(contentsOf: destDir.appendingPathComponent("entry/oh-package.json5"), encoding: .utf8)
    XCTAssertTrue(entryOhPkg.contains("\"libswiftarkui.so\": \"file:./src/main/cpp/types/libswiftarkui\""))

    let typesOhPkg = try String(
      contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/types/libswiftarkui/oh-package.json5"),
      encoding: .utf8
    )
    XCTAssertTrue(typesOhPkg.contains("\"name\": \"libswiftarkui.so\""))

    let cmake = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/CMakeLists.txt"), encoding: .utf8)
    XCTAssertTrue(cmake.contains("project(swiftarkui LANGUAGES C CXX)"))
    XCTAssertTrue(cmake.contains("add_library(swiftarkui SHARED"))
    XCTAssertTrue(cmake.contains("CrossUICore.o"))
    XCTAssertTrue(cmake.contains("CrossUIBridge.o"))
    XCTAssertTrue(cmake.contains("SwiftArkUI.o"))
    XCTAssertTrue(cmake.contains("SwiftArkUIHarmony.o"))
    XCTAssertTrue(cmake.contains("SampleLibrary.o"))
    XCTAssertTrue(cmake.contains("SampleLibraryExample.o"))

    let shimCpp = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/ArkUINAPI.cpp"), encoding: .utf8)
    XCTAssertTrue(shimCpp.contains("\"swiftarkui\""))
    XCTAssertTrue(shimCpp.contains("napi_create_threadsafe_function"))
    XCTAssertTrue(shimCpp.contains("swift_arkui_set_refresh_callback"))
    XCTAssertTrue(shimCpp.contains("swift_arkui_render_if_needed"))

    let dispatcherDst = destDir.appendingPathComponent("entry/src/main/ets/pages/GeneratedDispatcher.ets")
    let dispatcherSrc = repositoryRoot.appendingPathComponent("Sources/SwiftArkUI/Harmony/ArkTS/GeneratedDispatcher.ets")
    XCTAssertEqual(try Data(contentsOf: dispatcherDst), try Data(contentsOf: dispatcherSrc))

    let indexEts = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/ets/pages/Index.ets"), encoding: .utf8)
    XCTAssertTrue(indexEts.contains("import nativeArkUI from 'libswiftarkui.so';"))
    XCTAssertTrue(indexEts.contains("syncThemeChrome()"))
    XCTAssertTrue(indexEts.contains("setWindowSystemBarProperties"))
    XCTAssertTrue(indexEts.contains("onBackPress()"))
    XCTAssertTrue(indexEts.contains("onPageShow()"))
    XCTAssertTrue(indexEts.contains("onPageHide()"))
    XCTAssertTrue(indexEts.contains("generation === this.generation"))
    XCTAssertTrue(indexEts.contains("ArkUIRoot({"))
  }
}
