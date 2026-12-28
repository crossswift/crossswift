import Foundation
import XCTest

@testable import CrossXcodeBuild

final class AndroidLiquidGlassTests: MobileBuildTestCase {
  func testOptInAndIncrementalSwitchBack() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let input = root.appendingPathComponent("input")
    let output = root.appendingPathComponent("output")
    try fm.createDirectory(at: input, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    func stage(_ settings: [String: String], api: Int = 23) throws {
      let project = makeProject(root: root, buildSettings: settings)
      let artifacts = AndroidBuildArtifacts(
        jniLibsDirectory: input, abis: ["arm64-v8a"], libraryName: "DemoApp",
        androidPackageName: "dev.example.demo", configuration: .debug,
        androidSDKURL: nil, androidNDKURL: root, apiLevel: api
      )
      let assets = CompiledAssets(
        resourcesDirectory: input, infoPlistURL: input.appendingPathComponent("Info.plist"),
        windowsIconURL: nil, windowsResourceScriptURL: nil, windowsManifestURL: nil,
        linuxIconVariants: [], generatedSymbolsSwiftURL: nil
      )
      _ = try AndroidBuilder.stageProject(
        project: project, androidArtifacts: artifacts, compiledAssets: assets,
        crossSwiftRoot: repositoryRoot, destinationDir: output
      )
    }

    func read(_ path: String) throws -> String {
      try String(contentsOf: output.appendingPathComponent(path), encoding: .utf8)
    }

    let customPaths = [
      "app/src/main/kotlin/dev/crossswift/myapp/LiquidGlassBridge.kt",
      "app/src/main/kotlin/dev/crossswift/myapp/AndroidGlassRenderer.kt",
      "app/src/main/kotlin/dev/crossswift/myapp/MainActivity.kt",
      "app/src/main/kotlin/dev/crossswift/swiftui/LiquidGlassBridge.kt",
      "AndroidLiquidGlass/src/main/kotlin/MyOwnFile.kt",
    ]
    let custom = "package dev.crossswift.myapp\nimport dev.crossswift.swiftui.SwiftUIComposeHost"
    for path in customPaths {
      try IncrementalFileWriter.writeIfChanged(text: custom, to: output.appendingPathComponent(path))
    }
    let flag = "ANDROID_LIQUID_GLASS"
    XCTAssertThrowsError(try stage([flag: "YES"], api: 30))
    for (settings, enabled) in [
      ([String: String](), false), ([flag: "YES"], true), ([:], false),
      ([flag: "yes"], true), ([flag: "NO"], false),
    ] {
      try stage(settings, api: enabled ? 31 : 23)
      for path in customPaths { XCTAssertEqual(try read(path), custom, path) }
      let configuration = try read("settings.gradle")
      let app = try read("app/build.gradle")
      let wrapper = try read("gradle/wrapper/gradle-wrapper.properties")
      XCTAssertTrue(wrapper.contains(enabled ? "gradle-9.9.3-" : "gradle-9.1.0-"))
      XCTAssertTrue(app.contains(enabled ? "minSdk = 31" : "minSdk = 23"))
      let activity = try read("app/src/main/kotlin/dev/example/demo/MainActivity.kt")
      XCTAssertEqual(configuration.contains(":AndroidLiquidGlass"), enabled)
      XCTAssertEqual(configuration.contains("com.android.library"), enabled)
      XCTAssertTrue(try read("app/src/main/kotlin/dev/crossswift/swiftui/GlassRenderer.kt")
        .contains("interface GlassRenderer"))
      XCTAssertEqual(app.contains("project(':AndroidLiquidGlass')"), enabled)
      XCTAssertTrue(app.contains(enabled ? "minorApiLevel = 1" : "compileSdk = 36"))
      XCTAssertFalse(app.contains("signingConfig = signingConfigs.debug"))
      XCTAssertEqual(activity.contains("rememberAndroidGlassRenderer"), enabled)
      let core = "AndroidLiquidGlass/src/main/kotlin/dev/crossswift/androidliquidglass"
      for path in [
        core + "/components/LiquidGlassTabBar.kt",
        core + "/components/LiquidGlassNavigation.kt",
        core + "/components/LiquidGlassToggle.kt",
        core + "/components/LiquidGlassSlider.kt",
        core + "/components/LiquidGlassSegmentedControl.kt",
        core + "/components/GlassSelectionRow.kt",
        core + "/components/GlassEffectContainer.kt",
        core + "/components/LiquidGlassMaterial.kt",
        core + "/core/GlassTrack.kt",
        core + "/interaction/GlassDrag.kt",
        core + "/core/GlassLens.kt",
        core + "/core/GlassStyle.kt",
        core + "/core/GlassBackdrop.kt",
        core + "/core/GlassSurface.kt",
        "AndroidLiquidGlass/build.gradle",
        "AndroidLiquidGlass/src/main/kotlin/dev/crossswift/androidliquidglass/LiquidGlass.kt",
        "app/src/main/kotlin/dev/crossswift/swiftui/AndroidGlassRenderer.kt",
      ] {
        XCTAssertEqual(fm.fileExists(atPath: output.appendingPathComponent(path).path), enabled, path)
      }
      if enabled {
        let module = try read("AndroidLiquidGlass/build.gradle")
        XCTAssertTrue(module.contains("glasmio-glass:0.1.7"))
        XCTAssertTrue(module.contains("module: 'glasmio-icons'"))
        XCTAssertFalse(module.contains("glasmio-ui:"))
        XCTAssertFalse(module.contains("glasmio-scaffold:"))
      }
    }
  }

  func testGlassLibraryAndHostOnlyConnectThroughAdapter() throws {
    let sources = repositoryRoot.appendingPathComponent("Sources")
    let library = sources.appendingPathComponent("AndroidLiquidGlass/src/main/kotlin")
    let host = sources.appendingPathComponent("CrossSwiftUI/Android/Kotlin/dev/crossswift/swiftui")
    for (folder, forbidden) in [
      (library, ["dev.crossswift.swiftui"]),
      (host, ["dev.crossswift.androidliquidglass", "io.github.neoruaa.glasmio"]),
    ] {
      let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
        .filter { $0.hasSuffix(".kt") }
      XCTAssertFalse(files.isEmpty)
      for file in files {
        let code = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
        for dependency in forbidden {
          XCTAssertFalse(code.contains(dependency), "Unexpected dependency on \(dependency) in \(file)")
        }
      }
    }
  }

  func testChangedTemplateSurvivesRemovalAndUnmodifiedTemplatesAreRetired() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let src = root.appendingPathComponent("source.kt")
    let dst = root.appendingPathComponent("out")
    try IncrementalFileWriter.writeIfChanged(text: "source", to: src)
    try AndroidBuilder.stageTemplates(["nested/a.kt": src, "nested/b.kt": src], in: dst)
    let userFile = dst.appendingPathComponent("nested/b.kt")
    try IncrementalFileWriter.writeIfChanged(text: "user change", to: userFile)
    try AndroidBuilder.stageTemplates([:], in: dst)
    XCTAssertFalse(FileManager.default.fileExists(atPath: dst.appendingPathComponent("nested/a.kt").path))
    XCTAssertEqual(try String(contentsOf: userFile, encoding: .utf8), "user change")
  }

  func testHostSwitchRetiresAdapterAndKeepsCustomSources() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let adapter = root.appendingPathComponent("dev/crossswift/swiftui/AndroidGlassRenderer.kt")
    let custom = root.appendingPathComponent("dev/crossswift/sample/GlassRenderer.kt")
    try IncrementalFileWriter.writeIfChanged(text: "package dev.crossswift.sample", to: custom)
    for compose in [false, true, false] {
      try AndroidBuilder.stageKotlinHost(
        from: repositoryRoot, to: root, appPath: "dev/example", usesSwiftCompose: compose, usesGlass: true
      )
      XCTAssertEqual(FileManager.default.fileExists(atPath: adapter.path), !compose)
      XCTAssertEqual(try String(contentsOf: custom, encoding: .utf8), "package dev.crossswift.sample")
    }
  }

  func testReleaseUsesGradleMetadataWhenStaleSignedAPKExists() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try IncrementalFileWriter.writeIfChanged(text: "old", to: root.appendingPathComponent("app-release.apk"))
    try IncrementalFileWriter.writeIfChanged(text: "new", to: root.appendingPathComponent("app-release-unsigned.apk"))
    try IncrementalFileWriter.writeIfChanged(
      text: #"{"elements":[{"outputFile":"app-release-unsigned.apk"}]}"#,
      to: root.appendingPathComponent("output-metadata.json")
    )
    let apk = try AndroidBuilder.stageBuiltAPK(from: root, to: root.appendingPathComponent("Gallery.apk"), quiet: true)
    XCTAssertEqual(try String(contentsOf: apk, encoding: .utf8), "new")
  }
}
