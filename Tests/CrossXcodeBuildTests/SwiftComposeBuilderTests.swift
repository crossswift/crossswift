import Foundation
import XCTest

@testable import CrossXcodeBuild

final class SwiftComposeBuilderTests: MobileBuildTestCase {
  func testAndroidHostNamespacesAndJNIExports() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    for (module, framework, host) in [
      ("CrossSwiftUI", "swiftui", "SwiftUIComposeHost"),
      ("SwiftCompose", "compose", "ComposeBridge"),
    ] {
      try AndroidBuilder.stageKotlinHost(
        from: repositoryRoot, to: root, appPath: "com/example/app", usesSwiftCompose: module == "SwiftCompose"
      )
      let file = root.appendingPathComponent("dev/crossswift/\(framework)/\(host).kt")
      let kotlin = try String(contentsOf: file, encoding: .utf8)
      XCTAssertTrue(kotlin.contains("package dev.crossswift.\(framework)"))
      let swift = try String(
        contentsOf: repositoryRoot.appendingPathComponent("Sources/\(module)/Android/AndroidHost.swift"),
        encoding: .utf8
      )
      let methods = kotlin.components(separatedBy: "external fun ").dropFirst()
      XCTAssertFalse(methods.isEmpty)
      for method in methods {
        let name = method.prefix { $0 != "(" }
        let symbol = "Java_dev_crossswift_\(framework)_\(host)_\(name)"
        XCTAssertTrue(swift.contains("@_cdecl(\"\(symbol)\")"), symbol)
      }
    }
    XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("dev/crossswift/swiftui/SwiftUIComposeHost.kt").path))
  }

  func testAndroidComposeSwiftPackageStagingAndSampleLibraryAutoEntry() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-compose-pkg-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // Create synthetic SampleLibrary local SwiftPM package mixing iOS-only and cross-platform files.
    let pkgRoot = tmp.appendingPathComponent("SampleLibrary")
    let pkgSrc = pkgRoot.appendingPathComponent("Sources/SampleLibrary")
    try fm.createDirectory(at: pkgSrc.appendingPathComponent("Generated"), withIntermediateDirectories: true)
    try fm.createDirectory(at: pkgSrc.appendingPathComponent("Unified"), withIntermediateDirectories: true)
    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "SampleLibrary",
      products: [.library(name: "SampleLibrary", targets: ["SampleLibrary"])],
      targets: [.target(name: "SampleLibrary")]
    )
    """.write(to: pkgRoot.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "import SwiftUI\npublic struct IOSOnlyTheme {}\n"
      .write(to: pkgSrc.appendingPathComponent("Theme.swift"), atomically: true, encoding: .utf8)
    try "#if canImport(SwiftUI)\nimport SwiftUI\n#endif\npublic enum ThemeFamily { case lime }\n"
      .write(to: pkgSrc.appendingPathComponent("Generated/ThemeFamily.swift"), atomically: true, encoding: .utf8)
    try "#if canImport(SwiftCompose)\nimport SwiftCompose\npublic func renderSampleToCompose() {}\n#endif\n"
      .write(to: pkgSrc.appendingPathComponent("Unified/SampleComposeRenderer.swift"), atomically: true, encoding: .utf8)

    // Create synthetic Example app mixing SwiftUI-only ExampleApp.swift and pure-Swift UnifiedGallery.swift.
    let appRoot = tmp.appendingPathComponent("Example")
    try fm.createDirectory(at: appRoot, withIntermediateDirectories: true)
    let exampleApp = appRoot.appendingPathComponent("ExampleApp.swift")
    let unifiedGallery = appRoot.appendingPathComponent("UnifiedGallery.swift")
    try "import SwiftUI\n@main struct ExampleApp: App { var body: some Scene { WindowGroup {} } }\n"
      .write(to: exampleApp, atomically: true, encoding: .utf8)
    try """
    import SampleLibrary
    import SwiftCompose
    func makeComposeSession() -> ComposeSession { ComposeSession { Text("Example") } }
    """.write(to: unifiedGallery, atomically: true, encoding: .utf8)

    let project = makeProject(
      root: appRoot,
      name: "Example",
      productName: "SampleLibraryExample",
      bundleID: "dev.example.demo.mobile.example",
      swiftSources: [exampleApp, unifiedGallery],
      importedModules: ["SwiftCompose"],
      localPackages: [LocalPackageDependency(id: "pkg-library", name: "SampleLibrary", path: pkgRoot)]
    )

    let buildRoot = tmp.appendingPathComponent("staged-pkg")
    let staged = try SwiftComposeBuilder.stageSwiftPackage(
      project: project,
      configuration: .debug,
      buildRoot: buildRoot,
      crossSwiftRoot: repositoryRoot
    )

    XCTAssertEqual(staged.localTargetNames, ["SampleLibrary"])
    XCTAssertEqual(staged.libraryName, "SampleLibraryExample")
    XCTAssertEqual(staged.androidPackageName, "dev.example.demo.mobile.example")

    // iOS-only files excluded; cross-platform files staged
    XCTAssertFalse(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/SampleLibrary/Theme.swift").path))
    XCTAssertTrue(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/SampleLibrary/Generated/ThemeFamily.swift").path))
    XCTAssertTrue(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/SampleLibrary/Unified/SampleComposeRenderer.swift").path))
    XCTAssertFalse(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/Example/ExampleApp.swift").path))
    XCTAssertTrue(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/Example/UnifiedGallery.swift").path))

    // Manifest wires CrossUICore + CrossUIBridge + SwiftCompose + CSwiftComposeAndroid + SwiftComposeAndroid + SampleLibrary
    XCTAssertTrue(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/CrossUICore/View.swift").path))
    XCTAssertTrue(staged.manifestText.contains(".library(\n      name: \"SampleLibraryExample\",\n      type: .dynamic"))
    XCTAssertTrue(staged.manifestText.contains("name: \"CrossUICore\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"CrossUIBridge\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"SwiftCompose\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"CSwiftComposeAndroid\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"SwiftComposeAndroid\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"SampleLibrary\""))

    // Main target links static libdispatch + libBlocksRuntime (for Swift Concurrency / @TaskLocal)
    // in dependency order and rejects unresolved runtime symbols at link time.
    let dispatchRange = try XCTUnwrap(staged.manifestText.range(of: ".linkedLibrary(\"dispatch\")"))
    let blocksRange = try XCTUnwrap(staged.manifestText.range(of: ".linkedLibrary(\"BlocksRuntime\")"))
    XCTAssertLessThan(dispatchRange.lowerBound, blocksRange.lowerBound)
    XCTAssertTrue(staged.manifestText.contains(".unsafeFlags([\"-Xlinker\", \"--no-undefined\"])"))

    let entry = try String(contentsOf: staged.generatedEntryURL, encoding: .utf8)
    XCTAssertTrue(entry.contains("Java_dev_example_demo_mobile_example_MainActivity_nativeCreate"))
    XCTAssertTrue(entry.contains("SwiftComposeAndroidHost.retain(session: makeComposeSession())"))
    XCTAssertFalse(entry.contains("SampleLibrary"))
  }

  func testAndroidComposeManifestLinksDispatchAndBlocksRuntimeInBothDebugAndRelease() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-compose-link-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let project = makeProject(
      root: tmp,
      name: "Example",
      productName: "DazzUIMobileExample",
      bundleID: "dev.example.dazzui",
      importedModules: ["SwiftCompose"]
    )

    for configuration in [BuildConfiguration.debug, BuildConfiguration.release] {
      let manifest = SwiftComposeBuilder.generatePackageManifest(
        project: project,
        localTargetNames: ["DazzUIMobile"],
        internalTargetNames: [],
        configuration: configuration
      )
      XCTAssertTrue(manifest.contains("type: .dynamic"), "Expected dynamic JNI library for \(configuration)")
      let dispatchIdx = try XCTUnwrap(manifest.range(of: ".linkedLibrary(\"dispatch\")")?.lowerBound)
      let blocksIdx = try XCTUnwrap(manifest.range(of: ".linkedLibrary(\"BlocksRuntime\")")?.lowerBound)
      XCTAssertLessThan(dispatchIdx, blocksIdx, "libdispatch must precede libBlocksRuntime")
      XCTAssertTrue(manifest.contains(".unsafeFlags([\"-Xlinker\", \"--no-undefined\"])"))
      // Never link Foundation/SwiftUI/shared libdispatch dynamically by accident.
      XCTAssertFalse(manifest.contains("libdispatch.so"))
      XCTAssertFalse(manifest.contains("name: \"Foundation\""))
    }
  }

  func testAndroidComposeGradleStagingGeneratesMaterial3ProjectAndCopiesKotlinBridge() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-compose-gradle-\(UUID().uuidString)")
    let jniSrc = tmp.appendingPathComponent("jniSrc/arm64-v8a")
    let resSrc = tmp.appendingPathComponent("resSrc")
    let destDir = tmp.appendingPathComponent("gradleOut")
    try fm.createDirectory(at: jniSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    try Data([0x7F, 0x45, 0x4C, 0x46]).write(to: jniSrc.appendingPathComponent("libSampleLibraryExample.so"))
    try Data([0x7F, 0x45, 0x4C, 0x46]).write(to: jniSrc.appendingPathComponent("libc++_shared.so"))

    let project = makeProject(
      root: tmp,
      name: "Example",
      productName: "SampleLibraryExample",
      bundleID: "dev.example.demo.mobile.example",
      importedModules: ["SwiftCompose"]
    )
    XCTAssertEqual(AndroidBuilder.resolveAndroidAPILevel(for: project, defaultLevel: 28), 28)
    XCTAssertEqual(AndroidBuilder.resolveAndroidAPILevel(for: project, defaultLevel: 23), 23)

    let artifacts = AndroidBuildArtifacts(
      jniLibsDirectory: tmp.appendingPathComponent("jniSrc"),
      abis: ["arm64-v8a"],
      libraryName: "SampleLibraryExample",
      androidPackageName: "dev.example.demo.mobile.example",
      configuration: .debug,
      androidSDKURL: nil,
      androidNDKURL: tmp,
      apiLevel: 28,
      usesSwiftCompose: true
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

    let apk = try AndroidBuilder.stageProject(
      project: project,
      androidArtifacts: artifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: destDir,
      quiet: true
    )
    XCTAssertNil(apk)

    let gradleKts = try String(contentsOf: destDir.appendingPathComponent("app/build.gradle.kts"), encoding: .utf8)
    XCTAssertTrue(gradleKts.contains("id(\"com.android.application\") version \"9.0.1\""))
    XCTAssertTrue(gradleKts.contains("id(\"org.jetbrains.kotlin.plugin.compose\") version \"2.2.10\""))
    XCTAssertTrue(gradleKts.contains("androidx.compose:compose-bom:2026.03.01"))
    XCTAssertTrue(gradleKts.contains("allWarningsAsErrors.set(true)"))
    XCTAssertTrue(gradleKts.contains("minSdk = 28"))
    XCTAssertFalse(gradleKts.contains("signingConfig = signingConfigs"))

    let dispatcherDst = destDir.appendingPathComponent("app/src/main/kotlin/dev/crossswift/compose/GeneratedDispatcher.kt")
    let bridgeDst = destDir.appendingPathComponent("app/src/main/kotlin/dev/crossswift/compose/ComposeBridge.kt")
    let dispatcherSrc = repositoryRoot.appendingPathComponent("Sources/SwiftCompose/Android/Kotlin/dev/crossswift/compose/GeneratedDispatcher.kt")
    let bridgeSrc = repositoryRoot.appendingPathComponent("Sources/SwiftCompose/Android/Kotlin/dev/crossswift/compose/ComposeBridge.kt")
    XCTAssertEqual(try Data(contentsOf: dispatcherDst), try Data(contentsOf: dispatcherSrc))
    XCTAssertEqual(try Data(contentsOf: bridgeDst), try Data(contentsOf: bridgeSrc))

    let mainActivity = try String(
      contentsOf: destDir.appendingPathComponent("app/src/main/kotlin/dev/example/demo/mobile/example/MainActivity.kt"),
      encoding: .utf8
    )
    XCTAssertTrue(mainActivity.contains("package dev.example.demo.mobile.example"))
    XCTAssertTrue(mainActivity.contains("import dev.crossswift.compose.ComposeBridge"))
    let manifest = try String(contentsOf: destDir.appendingPathComponent("app/src/main/AndroidManifest.xml"),
                              encoding: .utf8)
    XCTAssertTrue(manifest.contains(#"android:launchMode="singleTop""#))
    XCTAssertTrue(mainActivity.contains("store.active = false"))
    XCTAssertTrue(mainActivity.contains("store.dispose()"))
    XCTAssertTrue(mainActivity.contains("ComposeBridge.nativeSetRefreshCallback("))
    XCTAssertTrue(mainActivity.contains("ComposeBridge.nativeRenderIfNeeded("))
    XCTAssertTrue(mainActivity.contains("ComposeRoot("))
    XCTAssertTrue(mainActivity.contains("System.loadLibrary(\"SampleLibraryExample\")"))
    XCTAssertTrue(mainActivity.contains("onThemeModeChange ="))
    XCTAssertTrue(mainActivity.contains("if (session.handle == 0L) session.handle = nativeCreate()"))
    // A retained Activity must observe a cleared handle, including queued refresh work.
    XCTAssertTrue(mainActivity.contains("nativeHandle: Long get() = session?.handle ?: 0L"))
    XCTAssertFalse(mainActivity.contains("nativeHandle = session.handle"))
    let clear = try XCTUnwrap(mainActivity.range(of: "override fun onCleared()"))
    let destroy = try XCTUnwrap(mainActivity.range(of: "ComposeBridge.nativeDestroy(owned)"))
    XCTAssertTrue(mainActivity[clear.upperBound..<destroy.lowerBound].contains("handle = 0L"))
    XCTAssertTrue(mainActivity.contains("if (attached != 0L) ComposeBridge.nativeSetRefreshCallback(attached, null)"))
    XCTAssertTrue(mainActivity.contains("session = null"))
    XCTAssertFalse(mainActivity.contains("ComposeBridge.nativeDestroy(nativeHandle)"))
    let initial = try XCTUnwrap(mainActivity.range(of: "ComposeBridge.nativeRender(nativeHandle, true)"))
    let update = "ComposeBridge.updateSystemTheme(nativeHandle, this)"
    XCTAssertTrue(mainActivity[..<initial.lowerBound].contains(update))
    for method in ["onConfigurationChanged", "onResume"] {
      let start = try XCTUnwrap(mainActivity.range(of: "override fun " + method))
      let body = mainActivity[start.upperBound...].prefix { $0 != "}" }
      XCTAssertTrue(body.contains(update))
    }
    XCTAssertTrue(fm.fileExists(atPath: destDir.appendingPathComponent("app/src/main/jniLibs/arm64-v8a/libSampleLibraryExample.so").path))
  }
}
