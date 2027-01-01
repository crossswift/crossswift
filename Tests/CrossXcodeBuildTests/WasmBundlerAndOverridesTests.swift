import Foundation
import XCTest

@testable import CrossXcodeBuild

final class WasmBundlerAndOverridesTests: XCTestCase {
  private var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  /// Minimal valid WebAssembly module exporting `add(i32, i32) -> i32`:
  /// `(module (func (export "add") (param i32 i32) (result i32) local.get 0 local.get 1 i32.add))`
  private static let minimalAddWasmBytes = Data([
    0x00, 0x61, 0x73, 0x6d, // magic \0asm
    0x01, 0x00, 0x00, 0x00, // version 1
    0x01, 0x07, 0x01, 0x60, 0x02, 0x7f, 0x7f, 0x01, 0x7f, // type section: (i32, i32) -> i32
    0x03, 0x02, 0x01, 0x00, // function section: func 0 -> type 0
    0x07, 0x07, 0x01, 0x03, 0x61, 0x64, 0x64, 0x00, 0x00, // export section: "add" -> func 0
    0x0a, 0x09, 0x01, 0x07, 0x00, 0x20, 0x00, 0x20, 0x01, 0x6a, 0x0b, // code section: local.get 0, local.get 1, i32.add
  ])

  func testSHA256MatchesStandardVectors() {
    XCTAssertEqual(
      WasmBundler.sha256Hex(of: Data()),
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    )
    XCTAssertEqual(
      WasmBundler.sha256Hex(of: Data("abc".utf8)),
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    )
  }

  func testCLIParserParsesCompressionAndDestinationOverrideFlags() throws {
    let baseDir = FileManager.default.temporaryDirectory
    let outcome = try XcodeBuildCLIParser.parse(
      arguments: [
        "-destination", "generic/platform=Wasm",
        "--compress", "zstd",
        "--overrides", "config/crossswift.overrides.json",
        "--override-package", "NativeRuntime=../packages/runtime/web",
        "--exclude-source", "Features/Capture/**/*.swift",
        "--exclude-source", "DesktopOnly.swift",
        "--include-source", "web/Sources/Stub.swift",
        "--replace-entry", "web/Sources/WebApp.swift",
        "build",
      ],
      currentDirectory: baseDir
    )
    guard case .run(let opts) = outcome else {
      XCTFail("Expected .run outcome")
      return
    }
    XCTAssertEqual(opts.wasmCompression, .zstd)
    XCTAssertEqual(
      opts.overridesPath,
      baseDir.appendingPathComponent("config/crossswift.overrides.json").standardizedFileURL
    )
    XCTAssertEqual(
      opts.packagePathOverrides["NativeRuntime"],
      baseDir.appendingPathComponent("../packages/runtime/web").standardizedFileURL
    )
    XCTAssertEqual(opts.excludedSourcePatterns, ["Features/Capture/**/*.swift", "DesktopOnly.swift"])
    XCTAssertEqual(
      opts.includedSourcePaths,
      [baseDir.appendingPathComponent("web/Sources/Stub.swift").standardizedFileURL]
    )
    XCTAssertEqual(
      opts.replacementEntryFile,
      baseDir.appendingPathComponent("web/Sources/WebApp.swift").standardizedFileURL
    )

    let equalsOutcome = try XcodeBuildCLIParser.parse(
      arguments: ["--compress=gzip", "build"],
      currentDirectory: baseDir
    )
    guard case .run(let eqOpts) = equalsOutcome else {
      XCTFail("Expected .run outcome")
      return
    }
    XCTAssertEqual(eqOpts.wasmCompression, .gzip)

    XCTAssertThrowsError(
      try XcodeBuildCLIParser.parse(arguments: ["--compress", "brotli"], currentDirectory: baseDir)
    )
    XCTAssertThrowsError(
      try XcodeBuildCLIParser.parse(arguments: ["--override-package", "MissingEquals"], currentDirectory: baseDir)
    )
  }

  func testWasmBundlerVendorsWasiShimRewritesBareImportsAndLoadsWithoutBundler() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-wasm-bundle-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let fixture = try makeFakeWasmBuildFixture(in: tmp, executableName: "DemoApp")

    // Seed stale npm artifacts in destination to verify staging cleans them up.
    let staleAppDir = fixture.productsDir.appendingPathComponent("DemoApp/app")
    try fm.createDirectory(at: staleAppDir.appendingPathComponent("node_modules/leftover"), withIntermediateDirectories: true)
    try "stale".write(to: staleAppDir.appendingPathComponent("node_modules/leftover/index.js"), atomically: true, encoding: .utf8)
    try "{}".write(to: staleAppDir.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
    try "{}".write(to: staleAppDir.appendingPathComponent("package-lock.json"), atomically: true, encoding: .utf8)

    let stager = ApplicationStager()
    let staged = try stager.stage(
      project: fixture.project,
      built: fixture.built,
      builtProductsDirectory: fixture.productsDir,
      wasmCompression: .none,
      quiet: true
    )

    let appDir = staged.appBundleDirectory.appendingPathComponent("app")
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("node_modules").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("package.json").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("package-lock.json").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent(".crossswift-npm-stamp").path))

    XCTAssertTrue(fm.fileExists(atPath: appDir.appendingPathComponent("wasi-shim/index.js").path))
    XCTAssertTrue(fm.fileExists(atPath: appDir.appendingPathComponent("wasi-shim/wasi.js").path))
    XCTAssertTrue(fm.fileExists(atPath: appDir.appendingPathComponent("wasi-shim/LICENSE-MIT").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("wasi-shim/tsconfig.tsbuildinfo").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("wasi-shim/index.d.ts").path))

    let browserJS = try String(contentsOf: appDir.appendingPathComponent("platforms/browser.js"), encoding: .utf8)
    XCTAssertTrue(browserJS.contains("../wasi-shim/index.js"), "Expected relative wasi-shim import, got:\n\(browserJS)")
    XCTAssertFalse(browserJS.contains("@bjorn3/browser_wasi_shim"))

    let indexHTML = try String(contentsOf: staged.appBundleDirectory.appendingPathComponent("index.html"), encoding: .utf8)
    XCTAssertFalse(indexHTML.contains("importmap"), "Staged index.html must not rely on an import map")

    #if !os(Windows)
      if let nodeURL = findNodeExecutable() {
        try verifyStaticSiteLoadsInNode(
          nodeURL: nodeURL,
          stagedSiteDir: staged.appBundleDirectory,
          expectedModuleSuffix: "DemoApp.wasm"
        )
      }
    #endif
  }

  func testWasmBundlerGzipCompressionHashesArtifactRewritesManifestAndStreamsInLoader() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-wasm-gzip-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let fixture = try makeFakeWasmBuildFixture(in: tmp, executableName: "DemoApp")
    let stager = ApplicationStager()
    let staged = try stager.stage(
      project: fixture.project,
      built: fixture.built,
      builtProductsDirectory: fixture.productsDir,
      wasmCompression: .gzip,
      quiet: true
    )

    let appDir = staged.appBundleDirectory.appendingPathComponent("app")
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("DemoApp.wasm").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("fzstd.mjs").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("node_modules").path))

    let gzFiles = try fm.contentsOfDirectory(atPath: appDir.path).filter { $0.hasSuffix(".wasm.gz") }
    XCTAssertEqual(gzFiles.count, 1)
    let firstGzName = try XCTUnwrap(gzFiles.first)
    let gzData = try Data(contentsOf: appDir.appendingPathComponent(firstGzName))
    let expectedHash = String(WasmBundler.sha256Hex(of: gzData).prefix(16))
    XCTAssertEqual(firstGzName, "DemoApp.\(expectedHash).wasm.gz")

    let instantiateJS = try String(contentsOf: appDir.appendingPathComponent("instantiate.js"), encoding: .utf8)
    XCTAssertTrue(instantiateJS.contains("\"\(firstGzName)\""), "instantiate.js should point to hashed gz:\n\(instantiateJS)")
    XCTAssertFalse(instantiateJS.contains("\"DemoApp.wasm\""))

    #if !os(Windows)
      if let nodeURL = findNodeExecutable() {
        try verifyStaticSiteLoadsInNode(
          nodeURL: nodeURL,
          stagedSiteDir: staged.appBundleDirectory,
          expectedModuleSuffix: ".wasm.gz"
        )
      }
    #endif

    // Modify wasm bytes with a custom section and re-stage: stale hash must be pruned.
    var updatedWasm = Self.minimalAddWasmBytes
    updatedWasm.append(contentsOf: [0x00, 0x05, 0x01, 0x78, 0x01, 0x02, 0x03]) // valid custom section "x"
    try updatedWasm.write(to: fixture.wasmPkgDir.appendingPathComponent("DemoApp.wasm"))

    _ = try stager.stage(
      project: fixture.project,
      built: fixture.built,
      builtProductsDirectory: fixture.productsDir,
      wasmCompression: .gzip,
      quiet: true
    )
    let updatedGzFiles = try fm.contentsOfDirectory(atPath: appDir.path).filter { $0.hasSuffix(".wasm.gz") }
    XCTAssertEqual(updatedGzFiles.count, 1)
    XCTAssertNotEqual(updatedGzFiles.first, firstGzName)
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent(firstGzName).path))
  }

  func testWasmBundlerZstdCompressionHashesArtifactBundlesFzstdAndStreamsInLoader() throws {
    guard ProcessRunner.findExecutable(
      named: ["zstd"],
      extraDirectories: [
        URL(fileURLWithPath: "/opt/homebrew/bin"),
        URL(fileURLWithPath: "/usr/local/bin"),
        URL(fileURLWithPath: "/usr/bin"),
      ]
    ) != nil else {
      throw XCTSkip("zstd executable not installed on this host")
    }

    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-wasm-zstd-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let fixture = try makeFakeWasmBuildFixture(in: tmp, executableName: "DemoApp")
    let stager = ApplicationStager()
    let staged = try stager.stage(
      project: fixture.project,
      built: fixture.built,
      builtProductsDirectory: fixture.productsDir,
      wasmCompression: .zstd,
      quiet: true
    )

    let appDir = staged.appBundleDirectory.appendingPathComponent("app")
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("DemoApp.wasm").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("node_modules").path))
    XCTAssertTrue(fm.fileExists(atPath: appDir.appendingPathComponent("fzstd.mjs").path))

    let zstFiles = try fm.contentsOfDirectory(atPath: appDir.path).filter { $0.hasSuffix(".wasm.zst") }
    XCTAssertEqual(zstFiles.count, 1)
    let zstName = try XCTUnwrap(zstFiles.first)
    let zstData = try Data(contentsOf: appDir.appendingPathComponent(zstName))
    let expectedHash = String(WasmBundler.sha256Hex(of: zstData).prefix(16))
    XCTAssertEqual(zstName, "DemoApp.\(expectedHash).wasm.zst")

    let instantiateJS = try String(contentsOf: appDir.appendingPathComponent("instantiate.js"), encoding: .utf8)
    XCTAssertTrue(instantiateJS.contains("\"\(zstName)\""))

    #if !os(Windows)
      if let nodeURL = findNodeExecutable() {
        try verifyStaticSiteLoadsInNode(
          nodeURL: nodeURL,
          stagedSiteDir: staged.appBundleDirectory,
          expectedModuleSuffix: ".wasm.zst"
        )
      }
    #endif

    // Switching back to uncompressed cleans up hashed .wasm.zst and fzstd artifacts.
    _ = try stager.stage(
      project: fixture.project,
      built: fixture.built,
      builtProductsDirectory: fixture.productsDir,
      wasmCompression: .none,
      quiet: true
    )
    XCTAssertTrue(fm.fileExists(atPath: appDir.appendingPathComponent("DemoApp.wasm").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent(zstName).path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("fzstd.mjs").path))
    XCTAssertFalse(fm.fileExists(atPath: appDir.appendingPathComponent("fzstd.LICENSE").path))
  }

  func testDeclarativeDestinationOverridesRemapPackagesExcludeSourcesAndReplaceEntryWithoutMutatingPbxproj() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-overrides-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // Create native and web local SwiftPM packages.
    let nativePkg = tmp.appendingPathComponent("Packages/NativeRuntime")
    try fm.createDirectory(at: nativePkg.appendingPathComponent("Sources/AppRuntime"), withIntermediateDirectories: true)
    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "NativeRuntime",
      platforms: [.macOS(.v14)],
      products: [.library(name: "AppRuntime", targets: ["AppRuntime"])],
      targets: [.target(name: "AppRuntime")]
    )
    """.write(to: nativePkg.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "import AppKit\npublic func runtimeKind() -> String { \"native\" }\n".write(
      to: nativePkg.appendingPathComponent("Sources/AppRuntime/Runtime.swift"),
      atomically: true,
      encoding: .utf8
    )

    let webPkg = tmp.appendingPathComponent("Packages/WebRuntime")
    try fm.createDirectory(at: webPkg.appendingPathComponent("Sources/AppRuntime"), withIntermediateDirectories: true)
    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "WebRuntime",
      products: [.library(name: "AppRuntime", targets: ["AppRuntime"])],
      targets: [.target(name: "AppRuntime")]
    )
    """.write(to: webPkg.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "public func runtimeKind() -> String { \"web\" }\n".write(
      to: webPkg.appendingPathComponent("Sources/AppRuntime/Runtime.swift"),
      atomically: true,
      encoding: .utf8
    )

    // Create desktop Xcode synchronized sources + web override sources.
    let appSources = tmp.appendingPathComponent("MyApp")
    try fm.createDirectory(at: appSources.appendingPathComponent("App"), withIntermediateDirectories: true)
    try fm.createDirectory(at: appSources.appendingPathComponent("Features/Capture/Services"), withIntermediateDirectories: true)
    try fm.createDirectory(at: appSources.appendingPathComponent("Features/Capture/Views"), withIntermediateDirectories: true)
    try fm.createDirectory(at: appSources.appendingPathComponent("Shared"), withIntermediateDirectories: true)
    try fm.createDirectory(at: tmp.appendingPathComponent("web/Sources"), withIntermediateDirectories: true)

    try """
    import SwiftUI
    import AppKit
    import AppRuntime
    @main
    struct DesktopApp: App {
      var body: some Scene { WindowGroup { MainView() } }
    }
    """.write(to: appSources.appendingPathComponent("App/DesktopApp.swift"), atomically: true, encoding: .utf8)

    try """
    import SwiftUI
    import AppRuntime
    struct MainView: View {
      var body: some View { Text(runtimeKind()) }
    }
    """.write(to: appSources.appendingPathComponent("Shared/MainView.swift"), atomically: true, encoding: .utf8)

    try """
    import ScreenCaptureKit
    struct CaptureFrame {}
    """.write(to: appSources.appendingPathComponent("Features/Capture/Services/CaptureFrame.swift"), atomically: true, encoding: .utf8)

    try """
    import SwiftUI
    import ScreenCaptureKit
    struct ScreenCaptureOverlayView: View { var body: some View { EmptyView() } }
    """.write(to: appSources.appendingPathComponent("Features/Capture/Views/ScreenCaptureOverlayView.swift"), atomically: true, encoding: .utf8)

    try """
    import SwiftUI
    import JavaScriptKit
    import AppRuntime
    @main
    struct WebApp: App {
      var body: some Scene { WindowGroup { MainView() } }
    }
    """.write(to: tmp.appendingPathComponent("web/Sources/WebApp.swift"), atomically: true, encoding: .utf8)

    try """
    struct CaptureOverlayStub {}
    """.write(to: tmp.appendingPathComponent("web/Sources/CaptureOverlayStub.swift"), atomically: true, encoding: .utf8)

    // Create minimal .xcodeproj referencing MyApp synchronized group and Packages/NativeRuntime.
    let xcodeproj = tmp.appendingPathComponent("MyApp.xcodeproj")
    try fm.createDirectory(at: xcodeproj, withIntermediateDirectories: true)
    let pbxprojURL = xcodeproj.appendingPathComponent("project.pbxproj")
    let pbxprojContent = """
    // !$*UTF8*$!
    {
      archiveVersion = 1;
      objectVersion = 77;
      objects = {
        AA000001 /* Project object */ = {
          isa = PBXProject;
          buildConfigurationList = AA000002;
          mainGroup = AA000003;
          packageReferences = (
            AA000020 /* XCLocalSwiftPackageReference "Packages/NativeRuntime" */,
          );
          targets = (
            AA000010 /* MyApp */,
          );
        };
        AA000002 = {
          isa = XCConfigurationList;
          buildConfigurations = (AA000004, AA000005);
          defaultConfigurationName = Release;
        };
        AA000003 = {
          isa = PBXGroup;
          children = (AA000012);
          sourceTree = "<group>";
        };
        AA000004 = {
          isa = XCBuildConfiguration;
          buildSettings = { SWIFT_VERSION = 5.0; };
          name = Debug;
        };
        AA000005 = {
          isa = XCBuildConfiguration;
          buildSettings = { SWIFT_VERSION = 5.0; };
          name = Release;
        };
        AA000010 /* MyApp */ = {
          isa = PBXNativeTarget;
          buildConfigurationList = AA000011;
          buildPhases = ();
          fileSystemSynchronizedGroups = (AA000012);
          name = MyApp;
          packageProductDependencies = (AA000021);
          productName = MyApp;
          productType = "com.apple.product-type.application";
        };
        AA000011 = {
          isa = XCConfigurationList;
          buildConfigurations = (AA000013, AA000014);
          defaultConfigurationName = Release;
        };
        AA000012 = {
          isa = PBXFileSystemSynchronizedRootGroup;
          path = MyApp;
          sourceTree = "<group>";
        };
        AA000013 = {
          isa = XCBuildConfiguration;
          buildSettings = {
            PRODUCT_BUNDLE_IDENTIFIER = com.example.myapp;
            PRODUCT_NAME = "$(TARGET_NAME)";
          };
          name = Debug;
        };
        AA000014 = {
          isa = XCBuildConfiguration;
          buildSettings = {
            PRODUCT_BUNDLE_IDENTIFIER = com.example.myapp;
            PRODUCT_NAME = "$(TARGET_NAME)";
          };
          name = Release;
        };
        AA000020 = {
          isa = XCLocalSwiftPackageReference;
          relativePath = Packages/NativeRuntime;
        };
        AA000021 = {
          isa = XCSwiftPackageProductDependency;
          package = AA000020;
          productName = AppRuntime;
        };
      };
      rootObject = AA000001;
    }
    """
    try pbxprojContent.write(to: pbxprojURL, atomically: true, encoding: .utf8)
    let pbxprojBefore = try Data(contentsOf: pbxprojURL)

    // Write auto-discovered crossswift.overrides.json next to MyApp.xcodeproj.
    let overridesJSON = """
    {
      "destinations": {
        "wasm": {
          "packagePaths": {
            "NativeRuntime": "Packages/WebRuntime"
          },
          "excludeSources": [
            "MyApp/Features/Capture/Services/CaptureFrame.swift",
            "Features/Capture/Views/*.swift"
          ],
          "includeSources": [
            "web/Sources/CaptureOverlayStub.swift"
          ],
          "entryFile": "web/Sources/WebApp.swift",
          "excludeProducts": ["UnusedUpdater"],
          "buildSettings": {
            "CROSS_SWIFTUI_WASM_COMPRESS": "gzip"
          }
        }
      }
    }
    """
    try overridesJSON.write(
      to: tmp.appendingPathComponent("crossswift.overrides.json"),
      atomically: true,
      encoding: .utf8
    )

    let loader = XcodeProjectLoader()
    let wasmOptions = XcodeBuildOptions(projectPath: xcodeproj, destination: "generic/platform=Wasm")
    let wasmOverrides = try XCTUnwrap(
      DestinationOverrideResolver.resolve(options: wasmOptions, projectRootURL: tmp, platform: .wasm)
    )
    let wasmProject = try loader.load(
      from: xcodeproj,
      configuration: .release,
      destinationOverrides: wasmOverrides
    )

    // Verify project.pbxproj was never mutated.
    XCTAssertEqual(try Data(contentsOf: pbxprojURL), pbxprojBefore)

    // Verify sources: desktop @main and capture files removed; web entry and stub included.
    let wasmSourceNames = Set(wasmProject.mainTarget.swiftSources.map(\.lastPathComponent))
    XCTAssertEqual(wasmSourceNames, ["MainView.swift", "WebApp.swift", "CaptureOverlayStub.swift"])
    XCTAssertTrue(wasmProject.mainTarget.importedModules.contains("JavaScriptKit"))
    XCTAssertTrue(wasmProject.mainTarget.importedModules.contains("SwiftUI"))
    XCTAssertFalse(wasmProject.mainTarget.importedModules.contains("AppKit"))
    XCTAssertFalse(wasmProject.mainTarget.importedModules.contains("ScreenCaptureKit"))

    // Verify package remapping and generated Package.swift.
    XCTAssertEqual(wasmProject.localPackages.count, 1)
    XCTAssertEqual(wasmProject.localPackages.first?.name, "WebRuntime")
    XCTAssertEqual(wasmProject.localPackages.first?.path.standardizedFileURL.path, webPkg.standardizedFileURL.path)
    XCTAssertEqual(wasmProject.productDependencies.first?.packageName, "WebRuntime")
    XCTAssertEqual(try WasmBundler.resolveCompression(options: wasmOptions, project: wasmProject), .gzip)

    let backend = SwiftPMBackend()
    let manifest = backend.generatePackageManifest(
      project: wasmProject,
      platform: .wasm,
      configuration: .release,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nil,
      compiledResourceURL: nil
    )
    XCTAssertTrue(manifest.contains(webPkg.standardizedFileURL.path))
    XCTAssertFalse(manifest.contains(nativePkg.standardizedFileURL.path))
    XCTAssertTrue(manifest.contains(#".product(name: "AppRuntime", package: "webruntime")"#))
    XCTAssertTrue(manifest.contains(#".product(name: "JavaScriptKit", package: "javascriptkit")"#))

    // Verify staged sources omit excluded files and contain replacement entry + stub.
    let buildRoot = tmp.appendingPathComponent("BuildRoot")
    try backend.stageSources(
      project: wasmProject,
      platform: .wasm,
      generatedAssetSymbolsURL: nil,
      buildRoot: buildRoot
    )
    let stagedFiles = Set(
      DirectoryWalker.collectFiles(under: buildRoot.appendingPathComponent("Sources/MyApp"), withExtension: "swift")
        .map(\.lastPathComponent)
    )
    XCTAssertTrue(stagedFiles.contains("WebApp.swift"))
    XCTAssertTrue(stagedFiles.contains("CaptureOverlayStub.swift"))
    XCTAssertTrue(stagedFiles.contains("MainView.swift"))
    XCTAssertFalse(stagedFiles.contains("DesktopApp.swift"))
    XCTAssertFalse(stagedFiles.contains("CaptureFrame.swift"))
    XCTAssertFalse(stagedFiles.contains("ScreenCaptureOverlayView.swift"))

    // Verify override fingerprint isolates build directories.
    let baseDir = backend.resolveBuildDirectory(
      project: wasmProject,
      platform: .wasm,
      configuration: .release,
      derivedDataURL: tmp.appendingPathComponent("Derived"),
      scratchDirectory: nil,
      overrideFingerprint: nil
    )
    let overrideDir = backend.resolveBuildDirectory(
      project: wasmProject,
      platform: .wasm,
      configuration: .release,
      derivedDataURL: tmp.appendingPathComponent("Derived"),
      scratchDirectory: nil,
      overrideFingerprint: wasmOverrides.cacheFingerprint
    )
    XCTAssertNotEqual(baseDir, overrideDir)

    // Verify Linux destination does NOT pick up Wasm-only overrides.
    let linuxOverrides = try DestinationOverrideResolver.resolve(
      options: XcodeBuildOptions(projectPath: xcodeproj, destination: "generic/platform=Linux"),
      projectRootURL: tmp,
      platform: .linux
    )
    XCTAssertNil(linuxOverrides)
    let linuxProject = try loader.load(
      from: xcodeproj,
      configuration: .release,
      destinationOverrides: linuxOverrides
    )
    let linuxSourceNames = Set(linuxProject.mainTarget.swiftSources.map(\.lastPathComponent))
    XCTAssertTrue(linuxSourceNames.contains("DesktopApp.swift"))
    XCTAssertTrue(linuxSourceNames.contains("CaptureFrame.swift"))
    XCTAssertEqual(linuxProject.localPackages.first?.path.standardizedFileURL.path, nativePkg.standardizedFileURL.path)
  }

  func testCLIOverridesMergeOverManifestAndRemapRemotePackageToLocal() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-cli-overrides-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let localStubPkg = tmp.appendingPathComponent("LocalStubPkg")
    try fm.createDirectory(at: localStubPkg.appendingPathComponent("Sources/RemoteLib"), withIntermediateDirectories: true)
    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "LocalStubPkg",
      products: [.library(name: "RemoteLib", targets: ["RemoteLib"])],
      targets: [.target(name: "RemoteLib")]
    )
    """.write(to: localStubPkg.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)

    let mainSwift = tmp.appendingPathComponent("Sources/App.swift")
    try fm.createDirectory(at: mainSwift.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "@main struct OrigApp {}\n".write(to: mainSwift, atomically: true, encoding: .utf8)

    let target = ResolvedTarget(
      name: "App",
      productName: "App",
      executableName: "App",
      bundleIdentifier: "com.example.app",
      marketingVersion: "1.0",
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
      swiftSources: [mainSwift],
      cSources: [],
      assetCatalogs: [],
      stringCatalogs: [],
      otherResources: [],
      buildSettings: [:],
      importedModules: ["RemoteLib"]
    )
    let remote = RemotePackageDependency(
      id: "R1",
      repositoryURL: "https://example.com/org/RemoteLib.git",
      packageName: "RemoteLib",
      requirement: .upToNextMajor("1.0.0"),
      pinnedRevision: nil,
      pinnedVersion: nil
    )
    let prod = PackageProductDependency(productName: "RemoteLib", packageName: "RemoteLib", targetName: "App")

    let options = XcodeBuildOptions(
      packagePathOverrides: ["RemoteLib": localStubPkg]
    )
    let resolved = try XCTUnwrap(
      DestinationOverrideResolver.resolve(options: options, projectRootURL: tmp, platform: .wasm)
    )
    let applied = try DestinationOverrideApplier.apply(
      resolved,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [remote],
      localPackages: [],
      productDependencies: [prod],
      projectRootURL: tmp
    )
    XCTAssertTrue(applied.remotePackages.isEmpty)
    XCTAssertEqual(applied.localPackages.count, 1)
    XCTAssertEqual(applied.localPackages.first?.name, "LocalStubPkg")
    XCTAssertEqual(applied.localPackages.first?.path, localStubPkg.standardizedFileURL)
    XCTAssertEqual(applied.productDependencies.first?.packageName, "LocalStubPkg")
  }

  // MARK: - Helpers

  private struct FakeWasmFixture {
    let project: ResolvedXcodeProject
    let built: BuiltTargetArtifacts
    let wasmPkgDir: URL
    let productsDir: URL
  }

  private func makeFakeWasmBuildFixture(
    in tmp: URL,
    executableName: String
  ) throws -> FakeWasmFixture {
    let fm = FileManager.default
    let buildDir = tmp.appendingPathComponent("build")
    let scratchDir = buildDir.appendingPathComponent(".b")
    let wasmPkgDir = scratchDir.appendingPathComponent("plugins/PackageToJS/outputs/Package")
    let resourcesDir = buildDir.appendingPathComponent("AssetsStaging/Resources")
    let productsDir = tmp.appendingPathComponent("Products")

    try fm.createDirectory(at: wasmPkgDir.appendingPathComponent("platforms"), withIntermediateDirectories: true)
    try fm.createDirectory(at: wasmPkgDir.appendingPathComponent("node_modules/@bjorn3/browser_wasi_shim/dist"), withIntermediateDirectories: true)
    try fm.createDirectory(at: resourcesDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: productsDir, withIntermediateDirectories: true)

    // Write valid minimal Wasm module.
    try Self.minimalAddWasmBytes.write(to: wasmPkgDir.appendingPathComponent("\(executableName).wasm"))

    // Write PackageToJS-style ES modules containing a bare @bjorn3/browser_wasi_shim import.
    try """
    export const MODULE_PATH = "\(executableName).wasm";
    export async function instantiate(options) {
      return { instance: await WebAssembly.instantiate(options.module, {}) };
    }
    """.write(to: wasmPkgDir.appendingPathComponent("instantiate.js"), atomically: true, encoding: .utf8)

    try """
    export { instantiate, MODULE_PATH } from "./instantiate.js";
    export { defaultBrowserSetup } from "./platforms/browser.js";
    """.write(to: wasmPkgDir.appendingPathComponent("index.js"), atomically: true, encoding: .utf8)

    try """
    import { WASI } from "@bjorn3/browser_wasi_shim";
    export async function defaultBrowserSetup({ module }) {
      return { module, wasi: new WASI() };
    }
    """.write(to: wasmPkgDir.appendingPathComponent("platforms/browser.js"), atomically: true, encoding: .utf8)

    try """
    {
      "name": "\(executableName.lowercased())",
      "type": "module",
      "dependencies": {
        "@bjorn3/browser_wasi_shim": "^0.4.2"
      }
    }
    """.write(to: wasmPkgDir.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)

    // Pre-populate @bjorn3/browser_wasi_shim so tests work offline and deterministically.
    let shimDir = wasmPkgDir.appendingPathComponent("node_modules/@bjorn3/browser_wasi_shim")
    try """
    import WASI from "./wasi.js";
    export { WASI };
    """.write(to: shimDir.appendingPathComponent("dist/index.js"), atomically: true, encoding: .utf8)
    try """
    export default class WASI {
      initialize(instance) { this.instance = instance; }
    }
    """.write(to: shimDir.appendingPathComponent("dist/wasi.js"), atomically: true, encoding: .utf8)
    try "tsbuildinfo-should-be-dropped".write(
      to: shimDir.appendingPathComponent("dist/tsconfig.tsbuildinfo"),
      atomically: true,
      encoding: .utf8
    )
    try "export class WASI {}".write(
      to: shimDir.appendingPathComponent("dist/index.d.ts"),
      atomically: true,
      encoding: .utf8
    )
    try "MIT License".write(
      to: shimDir.appendingPathComponent("LICENSE-MIT"),
      atomically: true,
      encoding: .utf8
    )

    let target = ResolvedTarget(
      name: executableName,
      productName: executableName,
      executableName: executableName,
      bundleIdentifier: "com.example.\(executableName.lowercased())",
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "5.9",
      defaultActorIsolation: nil,
      activeCompilationConditions: [],
      preprocessorDefinitions: [],
      infoPlistFile: nil,
      infoPlistKeys: ["CFBundleDisplayName": executableName],
      copyright: nil,
      categoryType: nil,
      isAccessoryApp: false,
      generateAssetSymbols: false,
      appIconName: "AppIcon",
      swiftSources: [],
      cSources: [],
      assetCatalogs: [],
      stringCatalogs: [],
      otherResources: [],
      buildSettings: [:],
      importedModules: ["SwiftUI"]
    )
    let project = ResolvedXcodeProject(
      projectURL: tmp.appendingPathComponent("\(executableName).xcodeproj"),
      projectRootURL: tmp,
      projectName: executableName,
      configuration: .debug,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: ["SwiftUI"],
      skippedDarwinOnlyProducts: []
    )
    let compiledAssets = CompiledAssets(
      resourcesDirectory: resourcesDir,
      infoPlistURL: resourcesDir.appendingPathComponent("Info.plist"),
      windowsIconURL: nil,
      windowsResourceScriptURL: nil,
      windowsManifestURL: nil,
      linuxIconVariants: [],
      generatedSymbolsSwiftURL: nil
    )
    let built = BuiltTargetArtifacts(
      targetPlatform: .wasm,
      architecture: .wasm32,
      executableURL: wasmPkgDir.appendingPathComponent("\(executableName).wasm"),
      buildDirectory: buildDir,
      scratchDirectory: scratchDir,
      compiledAssets: compiledAssets,
      swiftExecutableURL: URL(fileURLWithPath: "/usr/bin/swift"),
      crossSwiftRoot: repositoryRoot,
      wasmPackageDirectory: wasmPkgDir,
      wasmWindowHostDirectory: nil,
      harmonyArtifacts: nil,
      androidArtifacts: nil,
      adaptedRemotePackageDirectories: []
    )
    return FakeWasmFixture(
      project: project,
      built: built,
      wasmPkgDir: wasmPkgDir,
      productsDir: productsDir
    )
  }

  #if !os(Windows)
    private func findNodeExecutable() -> URL? {
      let home = FileManager.default.homeDirectoryForCurrentUser
      return ProcessRunner.findExecutable(
        named: ["node"],
        extraDirectories: [
          home.appendingPathComponent(".vite-plus/bin"),
          URL(fileURLWithPath: "/opt/homebrew/bin"),
          URL(fileURLWithPath: "/usr/local/bin"),
        ]
      )
    }

    /// Starts `WasmDevServer` over the staged static site and verifies in a plain Node.js ESM
    /// process (no bundler, no importmap, no `node_modules`) that:
    /// 1. `app/platforms/browser.js` imports `./wasi-shim/index.js` natively.
    /// 2. `crossswift.js` fetches, stream-decompresses (if `.gz` / `.zst`), and compiles the
    ///    WebAssembly module referenced by `app/instantiate.js` `MODULE_PATH`, and executes `add(19, 23) === 42`.
    private func verifyStaticSiteLoadsInNode(
      nodeURL: URL,
      stagedSiteDir: URL,
      expectedModuleSuffix: String
    ) throws {
      let server = WasmDevServer(
        rootDirectory: stagedSiteDir,
        configuration: WasmDevServerConfiguration(host: "127.0.0.1", port: 0, injectHMR: false)
      )
      try server.start()
      defer { server.stop() }

      let script = """
      import assert from "node:assert/strict";
      import { pathToFileURL } from "node:url";
      import path from "node:path";

      const siteDir = process.argv[1];
      const baseURL = process.argv[2];
      const expectedSuffix = process.argv[3];

      const { defaultBrowserSetup } = await import(pathToFileURL(path.join(siteDir, "app/platforms/browser.js")).href);
      const { MODULE_PATH, instantiate } = await import(pathToFileURL(path.join(siteDir, "app/instantiate.js")).href);
      const { compileModule } = await import(pathToFileURL(path.join(siteDir, "crossswift.js")).href);

      assert.ok(MODULE_PATH.endsWith(expectedSuffix), `Expected MODULE_PATH to end with ${expectedSuffix}, got ${MODULE_PATH}`);

      const wasmURL = `${baseURL}/app/${MODULE_PATH}`;
      const headRes = await fetch(wasmURL, { method: "HEAD" });
      assert.equal(headRes.status, 200);
      if (expectedSuffix.endsWith(".gz") || expectedSuffix.endsWith(".zst")) {
        assert.match(headRes.headers.get("cache-control") ?? "", /immutable/);
      }

      const shimRes = await fetch(`${baseURL}/app/wasi-shim/index.js`);
      assert.equal(shimRes.status, 200);
      assert.match(shimRes.headers.get("cache-control") ?? "", /immutable/);

      const mod = await compileModule(wasmURL);
      assert.ok(mod instanceof WebAssembly.Module);
      const setup = await defaultBrowserSetup({ module: mod });
      assert.equal(typeof setup.wasi.initialize, "function");
      const { instance } = await instantiate(setup);
      assert.equal(instance.exports.add(19, 23), 42);
      console.log("ESM_STATIC_SITE_OK:" + MODULE_PATH);
      """

      let result = try ProcessRunner.run(
        executable: nodeURL,
        arguments: ["--input-type=module", "-e", script, stagedSiteDir.path, server.baseURL, expectedModuleSuffix]
      )
      XCTAssertEqual(
        result.exitCode,
        0,
        "Node zero-bundler static site verification failed:\nstdout:\n\(result.stdout)\nstderr:\n\(result.stderr)"
      )
      XCTAssertTrue(
        result.stdout.contains("ESM_STATIC_SITE_OK:"),
        "Unexpected Node verification output:\n\(result.stdout)"
      )
    }
  #endif

  func testWebHostFilesAndCrossSwiftLoaderWireAllNativeAPIWasiHosts() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-web-hosts-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let expected = [
      "window-host.js",
      "window-host.css",
      "application-host.js",
      "clipboard-host.js",
      "file-dialog-host.js",
      "message-dialog-host.js",
      "url-opener-host.js",
    ]
    for name in expected {
      try "".write(to: tmp.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    XCTAssertEqual(Set(SwiftPMBackend.webHostFiles(in: tmp)), Set(expected))

    let loader = try String(
      contentsOf: repositoryRoot.appendingPathComponent("Web/crossswift.js"),
      encoding: .utf8
    )
    for module in [
      "nativeapi_window",
      "nativeapi_application",
      "nativeapi_clipboard",
      "nativeapi_file_dialog",
      "nativeapi_message_dialog",
      "nativeapi_url_opener",
    ] {
      XCTAssertTrue(loader.contains(module), "Web/crossswift.js missing \(module)")
    }
  }

  func testWasmStartupLoaderMatchesBrandIdentitySSOT() throws {
    let brandHTML = try String(
      contentsOf: repositoryRoot.appendingPathComponent("website/brand-identity.html"),
      encoding: .utf8
    )
    let webHTML = try String(
      contentsOf: repositoryRoot.appendingPathComponent("Web/index.html"),
      encoding: .utf8
    )

    let normalize: (String) -> String = { raw in
      raw
        .replacingOccurrences(of: "\r\n", with: "\n")
        .split(separator: "\n", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
    }

    let brandCSS = try XCTUnwrap(
      ApplicationStager.extractDelimitedBlock(
        in: brandHTML,
        start: "<style id=\"loader-style\">",
        end: "</style>"
      ),
      "website/brand-identity.html missing <style id=\"loader-style\">"
    )
    let webCSS = try XCTUnwrap(
      ApplicationStager.extractDelimitedBlock(
        in: webHTML,
        start: "<style id=\"loader-style\">",
        end: "</style>"
      ),
      "Web/index.html missing <style id=\"loader-style\">"
    )
    XCTAssertEqual(
      normalize(webCSS),
      normalize(brandCSS),
      "Web/index.html loader CSS drifted from website/brand-identity.html SSOT"
    )

    let brandMarkup = try XCTUnwrap(
      ApplicationStager.extractDelimitedBlock(
        in: brandHTML,
        start: "<template id=\"loader-template\">",
        end: "</template>"
      ),
      "website/brand-identity.html missing <template id=\"loader-template\">"
    )
    let webMarkup = try XCTUnwrap(
      ApplicationStager.extractDelimitedBlock(
        in: webHTML,
        start: "<!-- loader-markup:start -->",
        end: "<!-- loader-markup:end -->"
      ),
      "Web/index.html missing loader-markup markers"
    )
    XCTAssertEqual(
      normalize(webMarkup),
      normalize(brandMarkup),
      "Web/index.html loader HTML drifted from website/brand-identity.html SSOT"
    )

    // Verify ApplicationStager propagates SSOT edits from brand-identity.html into staged index.html.
    let modifiedBrand = brandHTML
      .replacingOccurrences(of: "--cs-fire: #F44D29;", with: "--cs-fire: #123456;")
      .replacingOccurrences(of: "<span class=\"cs-status-label\">Loading…</span>", with: "<span class=\"cs-status-label\">Booting…</span>")
    let synced = ApplicationStager.syncBrandLoader(into: webHTML, brandIdentityHTML: modifiedBrand)
    XCTAssertTrue(synced.contains("--cs-fire: #123456;"))
    XCTAssertTrue(synced.contains("<span class=\"cs-status-label\">Booting…</span>"))
  }
}
