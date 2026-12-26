import Foundation
import XCTest

@testable import CrossXcodeBuild

final class NativeToolkitChannelTests: XCTestCase {
  private var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  private func makeProject(
    root: URL,
    name: String = "DemoApp",
    productName: String? = nil,
    bundleID: String = "dev.dazzlabs.dazzui.mobile.example",
    swiftSources: [URL] = [],
    importedModules: [String] = [],
    localPackages: [LocalPackageDependency] = [],
    buildSettings: [String: String] = [:]
  ) -> ResolvedXcodeProject {
    let resolvedProduct = productName ?? name
    var mergedSettings = ["PRODUCT_NAME": resolvedProduct]
    for (k, v) in buildSettings {
      mergedSettings[k] = v
    }
    let target = ResolvedTarget(
      name: name,
      productName: resolvedProduct,
      executableName: resolvedProduct,
      bundleIdentifier: bundleID,
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "5.9",
      defaultActorIsolation: nil,
      activeCompilationConditions: ["DEBUG"],
      preprocessorDefinitions: [],
      infoPlistFile: nil,
      infoPlistKeys: ["CFBundleDisplayName": resolvedProduct],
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
      buildSettings: mergedSettings,
      importedModules: importedModules
    )
    return ResolvedXcodeProject(
      projectURL: root.appendingPathComponent("\(name).xcodeproj"),
      projectRootURL: root,
      projectName: name,
      configuration: .debug,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: localPackages,
      productDependencies: [],
      inferredCrossSwiftModules: [],
      skippedDarwinOnlyProducts: []
    )
  }

  func testMobileToolkitChannelResolutionDefaultsExplicitAutoAndValidation() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswift-toolkit-channel-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    // 1. Default when unset is always .swiftui (preserves all existing workflows)
    let plain = makeProject(root: tmp, importedModules: ["SwiftUI"])
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: plain, platform: .android, environment: [:]), .swiftui)
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: plain, platform: .harmonyos, environment: [:]), .swiftui)
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: plain, platform: .linux, environment: [:]), .swiftui)

    // 2. Explicit build setting and environment variable
    let composeSetting = makeProject(root: tmp, buildSettings: ["CROSS_MOBILE_TOOLKIT": "compose"])
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: composeSetting, platform: .android, environment: [:]), .compose)

    XCTAssertEqual(
      try MobileToolkitChannel.resolve(for: plain, platform: .arkuiCompatiblePlatform, environment: ["CROSS_MOBILE_TOOLKIT": "arkui"]),
      .arkui
    )

    // Build setting takes precedence over environment variable
    let swiftuiOverride = makeProject(root: tmp, buildSettings: ["CROSS_MOBILE_TOOLKIT": "swiftui"])
    XCTAssertEqual(
      try MobileToolkitChannel.resolve(for: swiftuiOverride, platform: .android, environment: ["CROSS_MOBILE_TOOLKIT": "compose"]),
      .swiftui
    )

    // 3. Auto detection from imported modules
    let composeAuto = makeProject(
      root: tmp,
      importedModules: ["SwiftCompose"],
      buildSettings: ["CROSS_MOBILE_TOOLKIT": "auto"]
    )
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: composeAuto, platform: .android, environment: [:]), .compose)
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: composeAuto, platform: .harmonyos, environment: [:]), .swiftui)

    let arkuiAuto = makeProject(
      root: tmp,
      importedModules: ["SwiftArkUI"],
      buildSettings: ["CROSS_MOBILE_TOOLKIT": "auto"]
    )
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: arkuiAuto, platform: .harmonyos, environment: [:]), .arkui)
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: arkuiAuto, platform: .android, environment: [:]), .swiftui)

    let swiftuiAuto = makeProject(
      root: tmp,
      importedModules: ["SwiftUI"],
      buildSettings: ["CROSS_MOBILE_TOOLKIT": "auto"]
    )
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: swiftuiAuto, platform: .android, environment: [:]), .swiftui)
    XCTAssertEqual(try MobileToolkitChannel.resolve(for: swiftuiAuto, platform: .harmonyos, environment: [:]), .swiftui)

    // 4. Platform mismatch & unknown value validation
    XCTAssertThrowsError(
      try MobileToolkitChannel.resolve(for: composeSetting, platform: .harmonyos, environment: [:])
    ) { error in
      XCTAssertEqual(
        error as? MobileToolkitChannelError,
        .unsupportedPlatform(channel: .compose, platform: .harmonyos)
      )
    }
    XCTAssertThrowsError(
      try MobileToolkitChannel.resolve(
        for: makeProject(root: tmp, buildSettings: ["CROSS_MOBILE_TOOLKIT": "arkui"]),
        platform: .android,
        environment: [:]
      )
    ) { error in
      XCTAssertEqual(
        error as? MobileToolkitChannelError,
        .unsupportedPlatform(channel: .arkui, platform: .android)
      )
    }
    XCTAssertThrowsError(
      try MobileToolkitChannel.resolve(
        for: makeProject(root: tmp, buildSettings: ["CROSS_MOBILE_TOOLKIT": "invalid"]),
        platform: .android,
        environment: [:]
      )
    ) { error in
      XCTAssertEqual(error as? MobileToolkitChannelError, .unknownChannel("invalid"))
    }
  }

  func testPureSwiftSourceFilteringHandlesConditionalAppleImportsAndExplicitOverride() throws {
    XCTAssertTrue(NativeToolkitSupport.hasUnconditionalAppleUIImport(in: "import SwiftUI\nstruct A: View {}\n"))
    XCTAssertTrue(NativeToolkitSupport.hasUnconditionalAppleUIImport(in: "import UIKit\nclass C {}\n"))
    XCTAssertFalse(
      NativeToolkitSupport.hasUnconditionalAppleUIImport(
        in: """
        #if canImport(SwiftUI)
        import SwiftUI
        #endif
        public enum ThemeFamily { case lime }
        """
      )
    )
    XCTAssertFalse(
      NativeToolkitSupport.hasUnconditionalAppleUIImport(
        in: """
        #if !canImport(SwiftUI)
        public let pureSwift = true
        #else
        import SwiftUI
        #endif
        """
      )
    )
    XCTAssertFalse(
      NativeToolkitSupport.hasUnconditionalAppleUIImport(
        in: """
        // import SwiftUI
        import DazzUIMobile
        public func buildUnifiedGallery() {}
        """
      )
    )

    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-srcfilter-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let appSwift = tmp.appendingPathComponent("ExampleApp.swift")
    let unifiedSwift = tmp.appendingPathComponent("UnifiedGallery.swift")
    try "import SwiftUI\n@main struct ExampleApp: App { var body: some Scene { WindowGroup {} } }\n"
      .write(to: appSwift, atomically: true, encoding: .utf8)
    try "import DazzUIMobile\npublic final class UnifiedGalleryModel {}\n"
      .write(to: unifiedSwift, atomically: true, encoding: .utf8)

    let project = makeProject(root: tmp, swiftSources: [appSwift, unifiedSwift])
    let autoSelected = try NativeToolkitSupport.selectAppSources(
      for: project.mainTarget,
      projectRoot: tmp,
      platform: .android,
      environment: [:]
    )
    XCTAssertEqual(autoSelected.map(\.lastPathComponent), ["UnifiedGallery.swift"])

    let overrideSelected = try NativeToolkitSupport.selectAppSources(
      for: project.mainTarget,
      projectRoot: tmp,
      platform: .android,
      environment: ["CROSS_TOOLKIT_SOURCES": "UnifiedGallery.swift"]
    )
    XCTAssertEqual(overrideSelected.map(\.lastPathComponent), ["UnifiedGallery.swift"])
  }

  func testAndroidComposeSwiftPackageStagingAndDazzUIMobileAutoEntry() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-compose-pkg-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // Create synthetic DazzUIMobile local SwiftPM package mixing iOS-only and cross-platform files.
    let pkgRoot = tmp.appendingPathComponent("DazzUIMobile")
    let pkgSrc = pkgRoot.appendingPathComponent("Sources/DazzUIMobile")
    try fm.createDirectory(at: pkgSrc.appendingPathComponent("Generated"), withIntermediateDirectories: true)
    try fm.createDirectory(at: pkgSrc.appendingPathComponent("Unified"), withIntermediateDirectories: true)
    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "DazzUIMobile",
      products: [.library(name: "DazzUIMobile", targets: ["DazzUIMobile"])],
      targets: [.target(name: "DazzUIMobile")]
    )
    """.write(to: pkgRoot.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "import SwiftUI\npublic struct IOSOnlyTheme {}\n"
      .write(to: pkgSrc.appendingPathComponent("Theme.swift"), atomically: true, encoding: .utf8)
    try "#if canImport(SwiftUI)\nimport SwiftUI\n#endif\npublic enum ThemeFamily { case lime }\n"
      .write(to: pkgSrc.appendingPathComponent("Generated/ThemeFamily.swift"), atomically: true, encoding: .utf8)
    try "#if canImport(SwiftCompose)\nimport SwiftCompose\npublic func renderDazzMobileToCompose() {}\n#endif\n"
      .write(to: pkgSrc.appendingPathComponent("Unified/DazzMobileComposeRenderer.swift"), atomically: true, encoding: .utf8)

    // Create synthetic Example app mixing SwiftUI-only ExampleApp.swift and pure-Swift UnifiedGallery.swift.
    let appRoot = tmp.appendingPathComponent("Example")
    try fm.createDirectory(at: appRoot, withIntermediateDirectories: true)
    let exampleApp = appRoot.appendingPathComponent("ExampleApp.swift")
    let unifiedGallery = appRoot.appendingPathComponent("UnifiedGallery.swift")
    try "import SwiftUI\n@main struct ExampleApp: App { var body: some Scene { WindowGroup {} } }\n"
      .write(to: exampleApp, atomically: true, encoding: .utf8)
    try """
    import DazzUIMobile
    public final class UnifiedGalleryModel {
      public var onChange: (() -> Void)?
      public init() {}
    }
    public func buildUnifiedGallery(_ model: UnifiedGalleryModel) -> Int { 0 }
    """.write(to: unifiedGallery, atomically: true, encoding: .utf8)

    let project = makeProject(
      root: appRoot,
      name: "Example",
      productName: "DazzUIMobileExample",
      bundleID: "dev.dazzlabs.dazzui.mobile.example",
      swiftSources: [exampleApp, unifiedGallery],
      localPackages: [LocalPackageDependency(id: "pkg-dazz", name: "DazzUIMobile", path: pkgRoot)],
      buildSettings: ["CROSS_MOBILE_TOOLKIT": "compose"]
    )

    let buildRoot = tmp.appendingPathComponent("staged-pkg")
    let staged = try NativeToolkitAndroidBuilder.stageSwiftPackage(
      project: project,
      configuration: .debug,
      buildRoot: buildRoot,
      crossSwiftRoot: repositoryRoot,
      environment: [:]
    )

    XCTAssertEqual(staged.localTargetNames, ["DazzUIMobile"])
    XCTAssertEqual(staged.libraryName, "DazzUIMobileExample")
    XCTAssertEqual(staged.androidPackageName, "dev.dazzlabs.dazzui.mobile.example")

    // iOS-only files excluded; cross-platform files staged
    XCTAssertFalse(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/DazzUIMobile/Theme.swift").path))
    XCTAssertTrue(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/DazzUIMobile/Generated/ThemeFamily.swift").path))
    XCTAssertTrue(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/DazzUIMobile/Unified/DazzMobileComposeRenderer.swift").path))
    XCTAssertFalse(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/Example/ExampleApp.swift").path))
    XCTAssertTrue(fm.fileExists(atPath: buildRoot.appendingPathComponent("Sources/Example/UnifiedGallery.swift").path))

    // Manifest wires CrossNativeToolkitCore + SwiftCompose + CSwiftComposeAndroid + SwiftComposeAndroid + DazzUIMobile
    XCTAssertTrue(staged.manifestText.contains(".library(\n      name: \"DazzUIMobileExample\",\n      type: .dynamic"))
    XCTAssertTrue(staged.manifestText.contains("name: \"CrossNativeToolkitCore\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"SwiftCompose\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"CSwiftComposeAndroid\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"SwiftComposeAndroid\""))
    XCTAssertTrue(staged.manifestText.contains("name: \"DazzUIMobile\""))

    // Auto-generated AndroidEntry.swift wires DazzUIMobile unified gallery
    let entryURL = try XCTUnwrap(staged.generatedEntryURL)
    let entryText = try String(contentsOf: entryURL, encoding: .utf8)
    XCTAssertTrue(entryText.contains("Java_dev_dazzlabs_dazzui_mobile_example_MainActivity_nativeCreate"))
    XCTAssertTrue(entryText.contains("renderDazzMobileToCompose(buildUnifiedGallery(model))"))
    XCTAssertTrue(entryText.contains("model.onChange = { [weak session] in"))
    XCTAssertTrue(entryText.contains("session?.markDirty()"))
    XCTAssertTrue(entryText.contains("SwiftComposeAndroidHost.retain(session: session)"))

    // Custom SwiftCompose_createSession entry is bridged to JNI automatically
    let customCDecl = tmp.appendingPathComponent("CustomCompose.swift")
    try "@_cdecl(\"SwiftCompose_createSession\") public func makeSession() -> Int64 { 0 }\n"
      .write(to: customCDecl, atomically: true, encoding: .utf8)
    let bridged = try XCTUnwrap(
      NativeToolkitAndroidBuilder.renderEntrySwiftIfNeeded(
        appSources: [customCDecl],
        androidPackageName: "dev.example.compose",
        localTargetNames: []
      )
    )
    XCTAssertTrue(bridged.contains("@_silgen_name(\"SwiftCompose_createSession\")"))
    XCTAssertTrue(bridged.contains("Java_dev_example_compose_MainActivity_nativeCreate"))

    // Existing JNI export suppresses auto-generation
    let existingJNI = tmp.appendingPathComponent("ExistingJNI.swift")
    try "@_cdecl(\"Java_dev_example_compose_MainActivity_nativeCreate\") public func c() -> Int64 { 0 }\n"
      .write(to: existingJNI, atomically: true, encoding: .utf8)
    XCTAssertNil(
      NativeToolkitAndroidBuilder.renderEntrySwiftIfNeeded(
        appSources: [existingJNI],
        androidPackageName: "dev.example.compose",
        localTargetNames: []
      )
    )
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

    try Data([0x7F, 0x45, 0x4C, 0x46]).write(to: jniSrc.appendingPathComponent("libDazzUIMobileExample.so"))
    try Data([0x7F, 0x45, 0x4C, 0x46]).write(to: jniSrc.appendingPathComponent("libc++_shared.so"))

    let project = makeProject(
      root: tmp,
      name: "Example",
      productName: "DazzUIMobileExample",
      bundleID: "dev.dazzlabs.dazzui.mobile.example",
      buildSettings: ["CROSS_MOBILE_TOOLKIT": "compose"]
    )
    XCTAssertEqual(AndroidBuilder.resolveAndroidAPILevel(for: project, channel: .compose), 28)
    XCTAssertEqual(AndroidBuilder.resolveAndroidAPILevel(for: project, channel: .swiftui), 23)

    let artifacts = AndroidBuildArtifacts(
      jniLibsDirectory: tmp.appendingPathComponent("jniSrc"),
      abis: ["arm64-v8a"],
      libraryName: "DazzUIMobileExample",
      androidPackageName: "dev.dazzlabs.dazzui.mobile.example",
      configuration: .debug,
      androidSDKURL: nil,
      androidNDKURL: tmp,
      apiLevel: 28,
      toolkitChannel: .compose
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

    let dispatcherDst = destDir.appendingPathComponent("app/src/main/kotlin/dev/crossswiftui/compose/GeneratedComposeDispatcher.kt")
    let bridgeDst = destDir.appendingPathComponent("app/src/main/kotlin/dev/crossswiftui/compose/SwiftComposeBridge.kt")
    let dispatcherSrc = repositoryRoot.appendingPathComponent("Sources/SwiftComposeAndroid/Kotlin/dev/crossswiftui/compose/GeneratedComposeDispatcher.kt")
    let bridgeSrc = repositoryRoot.appendingPathComponent("Sources/SwiftComposeAndroid/Kotlin/dev/crossswiftui/compose/SwiftComposeBridge.kt")
    XCTAssertEqual(try Data(contentsOf: dispatcherDst), try Data(contentsOf: dispatcherSrc))
    XCTAssertEqual(try Data(contentsOf: bridgeDst), try Data(contentsOf: bridgeSrc))

    let mainActivity = try String(
      contentsOf: destDir.appendingPathComponent("app/src/main/kotlin/dev/dazzlabs/dazzui/mobile/example/MainActivity.kt"),
      encoding: .utf8
    )
    XCTAssertTrue(mainActivity.contains("package dev.dazzlabs.dazzui.mobile.example"))
    XCTAssertTrue(mainActivity.contains("ComposeToolkitRoot("))
    XCTAssertTrue(mainActivity.contains("System.loadLibrary(\"DazzUIMobileExample\")"))
    XCTAssertTrue(mainActivity.contains("onThemeModeChange ="))
    XCTAssertTrue(fm.fileExists(atPath: destDir.appendingPathComponent("app/src/main/jniLibs/arm64-v8a/libDazzUIMobileExample.so").path))
  }

  func testHarmonyArkUIEntryGenerationAndHvigorStagingUsesLibSwiftArkUI() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-arkui-hvigor-\(UUID().uuidString)")
    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    let destDir = tmp.appendingPathComponent("hvigorOut")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // 1. Entry generation for DazzUIMobile unified gallery
    let unifiedSwift = tmp.appendingPathComponent("UnifiedGallery.swift")
    try """
    import DazzUIMobile
    public final class UnifiedGalleryModel {
      public var onChange: (() -> Void)?
      public init() {}
    }
    public func buildUnifiedGallery(_ model: UnifiedGalleryModel) -> Int { 0 }
    """.write(to: unifiedSwift, atomically: true, encoding: .utf8)

    let entry = try XCTUnwrap(
      NativeToolkitHarmonyBuilder.renderEntrySwiftIfNeeded(
        appSources: [unifiedSwift],
        localTargetNames: ["DazzUIMobile"]
      )
    )
    XCTAssertTrue(entry.contains("import DazzUIMobile"))
    XCTAssertTrue(entry.contains("import SwiftArkUI"))
    XCTAssertTrue(entry.contains("import SwiftArkUIHarmony"))
    XCTAssertTrue(entry.contains("@_cdecl(\"swift_arkui_app_bootstrap\")"))
    XCTAssertTrue(entry.contains("renderDazzMobileToArkUI(buildUnifiedGallery(model))"))
    XCTAssertTrue(entry.contains("SwiftArkUIHarmonyHost.markDirty()"))

    // Custom swift_arkui_init_app hook bridges to swift_arkui_app_bootstrap
    let customInit = tmp.appendingPathComponent("CustomArkUI.swift")
    try "@_cdecl(\"swift_arkui_init_app\") public func customInit() {}\n"
      .write(to: customInit, atomically: true, encoding: .utf8)
    let initBridge = try XCTUnwrap(
      NativeToolkitHarmonyBuilder.renderEntrySwiftIfNeeded(
        appSources: [customInit],
        localTargetNames: []
      )
    )
    XCTAssertTrue(initBridge.contains("@_silgen_name(\"swift_arkui_init_app\")"))
    XCTAssertTrue(initBridge.contains("@_cdecl(\"swift_arkui_app_bootstrap\")"))

    // Existing swift_arkui_app_bootstrap suppresses generation
    let existingBootstrap = tmp.appendingPathComponent("ExistingArkUI.swift")
    try "@_cdecl(\"swift_arkui_app_bootstrap\") public func boot() {}\n"
      .write(to: existingBootstrap, atomically: true, encoding: .utf8)
    XCTAssertNil(
      NativeToolkitHarmonyBuilder.renderEntrySwiftIfNeeded(
        appSources: [existingBootstrap],
        localTargetNames: []
      )
    )

    // 2. Hvigor project staging with clean libswiftarkui / swiftarkui N-API module
    let project = makeProject(
      root: tmp,
      name: "Example",
      productName: "DazzUIMobileExample",
      bundleID: "dev.dazzlabs.dazzui.mobile.example",
      swiftSources: [unifiedSwift],
      buildSettings: ["CROSS_MOBILE_TOOLKIT": "arkui"]
    )
    let artifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("DazzUIMobileExample.o"),
      internalObjectNames: ["DazzUIMobile.o"],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: nil,
      usesDesktopShims: false,
      toolkitChannel: .arkui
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

    let hap = try NativeToolkitHarmonyBuilder.stageProject(
      project: project,
      harmonyArtifacts: artifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: destDir,
      quiet: true,
      assembleHAP: false
    )
    XCTAssertNil(hap)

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
    XCTAssertTrue(cmake.contains("CrossNativeToolkitCore.o"))
    XCTAssertTrue(cmake.contains("SwiftArkUI.o"))
    XCTAssertTrue(cmake.contains("SwiftArkUIHarmony.o"))
    XCTAssertTrue(cmake.contains("DazzUIMobile.o"))
    XCTAssertTrue(cmake.contains("DazzUIMobileExample.o"))

    let shimCpp = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/SwiftArkUINapiShim.cpp"), encoding: .utf8)
    XCTAssertTrue(shimCpp.contains("\"swiftarkui\""))

    let dispatcherDst = destDir.appendingPathComponent("entry/src/main/ets/pages/GeneratedArkUIDispatcher.ets")
    let dispatcherSrc = repositoryRoot.appendingPathComponent("Sources/SwiftArkUIHarmony/ArkTS/GeneratedArkUIDispatcher.ets")
    XCTAssertEqual(try Data(contentsOf: dispatcherDst), try Data(contentsOf: dispatcherSrc))

    let indexEts = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/ets/pages/Index.ets"), encoding: .utf8)
    XCTAssertTrue(indexEts.contains("import nativeArkUI from 'libswiftarkui.so';"))
    XCTAssertTrue(indexEts.contains("syncThemeChrome()"))
    XCTAssertTrue(indexEts.contains("setWindowSystemBarProperties"))
    XCTAssertTrue(indexEts.contains("ArkUIToolkitRoot({"))
  }

  func testResolveBuildDirectoryIsolatesNativeToolkitChannelFromSwiftUI() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswift-builddir-\(UUID().uuidString)")
    let backend = SwiftPMBackend()

    let swiftuiProject = makeProject(root: tmp, name: "App", buildSettings: [:])
    let composeProject = makeProject(root: tmp, name: "App", buildSettings: ["CROSS_MOBILE_TOOLKIT": "compose"])
    let arkuiProject = makeProject(root: tmp, name: "App", buildSettings: ["CROSS_MOBILE_TOOLKIT": "arkui"])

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

private extension TargetPlatform {
  static var arkuiCompatiblePlatform: TargetPlatform { .harmonyos }
}
