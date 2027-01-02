import Foundation
import XCTest

@testable import CrossXcodeBuild

final class CrossXcodeBuildTests: XCTestCase {
  private var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  private var crossSwiftPackageIdentity: String {
    repositoryRoot.lastPathComponent.lowercased()
  }

  func testOpenStepPlistParserHandlesCommentsEscapesAndNestedStructures() throws {
    let source = """
    // !$*UTF8*$!
    {
      archiveVersion = 1;
      /* block comment */
      objects = {
        AA01 /* Main.swift */ = {
          isa = PBXFileReference;
          path = "Sources/My\\"App\\nFile.swift";
          rawBytes = <0a 1b 2c>;
          list = (
            itemOne,
            "itemTwo",
          );
        };
      };
      rootObject = AA01;
    }
    """
    let parsed = try OpenStepPlistParser.parse(data: Data(source.utf8))
    let root = try XCTUnwrap(parsed as? [String: Any])
    XCTAssertEqual(root["archiveVersion"] as? String, "1")
    XCTAssertEqual(root["rootObject"] as? String, "AA01")

    let objects = try XCTUnwrap(root["objects"] as? [String: Any])
    let entry = try XCTUnwrap(objects["AA01"] as? [String: Any])
    XCTAssertEqual(entry["isa"] as? String, "PBXFileReference")
    XCTAssertEqual(entry["path"] as? String, "Sources/My\"App\nFile.swift")
    XCTAssertEqual(entry["rawBytes"] as? Data, Data([0x0A, 0x1B, 0x2C]))
    let list = try XCTUnwrap(entry["list"] as? [String])
    XCTAssertEqual(list, ["itemOne", "itemTwo"])
  }

  func testExampleBundleIdentifiers() throws {
    let galleries = [
      "DesktopUIGallery": "desktop", "MobileUIGallery": "mobile",
      "SwiftComposeGallery": "compose", "SwiftArkUIGallery": "arkui",
    ]
    let examples = repositoryRoot.appendingPathComponent("Examples")
    let loader = XcodeProjectLoader()
    for directory in try FileManager.default.contentsOfDirectory(at: examples, includingPropertiesForKeys: nil) {
      let name = directory.lastPathComponent
      let project = directory.appendingPathComponent("\(name).xcodeproj")
      guard FileManager.default.fileExists(atPath: project.path) else { continue }
      let suffix = galleries[name].map { "gallery.\($0)" } ?? name.lowercased()
      let expected = "dev.crossswift.examples.\(suffix)"
      for configuration in [BuildConfiguration.debug, .release] {
        let target = try loader.load(from: project, configuration: configuration).mainTarget
        XCTAssertEqual(target.bundleIdentifier, expected, name)
        XCTAssertEqual(AndroidBuilder.sanitizedAndroidPackageName(from: target.bundleIdentifier), expected, name)
      }
      let spec = directory.appendingPathComponent("project.yml")
      if FileManager.default.fileExists(atPath: spec.path) {
        let yaml = try String(contentsOf: spec, encoding: .utf8)
        XCTAssertTrue(yaml.contains("PRODUCT_BUNDLE_IDENTIFIER: \(expected)"), name)
      }
    }
  }

  func testDefaultApplicationIdentifierRespectsExplicitBundleID() {
    func resolve(_ settings: [String: String]) -> String {
      XcodeProjectLoader.makeResolvedTarget(
        name: "My Demo-2", productType: "com.apple.product-type.application",
        settings: settings, projectRootURL: repositoryRoot, infoPlistFile: nil,
        swiftSources: [], cSources: [], assetCatalogs: [], stringCatalogs: [], otherResources: []
      ).bundleIdentifier
    }
    XCTAssertEqual(resolve([:]), "dev.crossswift.app.mydemo2")
    XCTAssertEqual(resolve(["PRODUCT_BUNDLE_IDENTIFIER": "com.example.MyDemo"]), "com.example.MyDemo")
    XCTAssertEqual(AndroidBuilder.sanitizedAndroidPackageName(from: "My Demo-2"), "dev.crossswift.app.mydemo2")
    XCTAssertEqual(AndroidBuilder.sanitizedAndroidPackageName(from: ""), "dev.crossswift.app.main")
  }

  func testLoadXcodeDemoSynchronizedProjectAndInferredModules() throws {
    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let loader = XcodeProjectLoader()
    let resolved = try loader.load(from: demoProject, configuration: .release)

    XCTAssertEqual(resolved.mainTarget.name, "XcodeDemo")
    XCTAssertEqual(resolved.mainTarget.productName, "XcodeDemo")
    XCTAssertEqual(resolved.mainTarget.executableName, "XcodeDemo")
    XCTAssertEqual(resolved.mainTarget.bundleIdentifier, "dev.crossswift.examples.xcodedemo")
    XCTAssertEqual(resolved.mainTarget.marketingVersion, "1.2.0")
    XCTAssertEqual(resolved.mainTarget.buildVersion, "1")
    XCTAssertEqual(
      resolved.mainTarget.categoryType,
      "public.app-category.developer-tools"
    )

    let swiftNames = Set(resolved.mainTarget.swiftSources.map(\.lastPathComponent))
    XCTAssertTrue(swiftNames.contains("XcodeDemoApp.swift"))
    XCTAssertTrue(swiftNames.contains("ContentView.swift"))
    XCTAssertEqual(resolved.mainTarget.assetCatalogs.map(\.lastPathComponent), ["Assets.xcassets"])
    XCTAssertEqual(resolved.mainTarget.stringCatalogs.map(\.lastPathComponent), ["Localizable.xcstrings"])

    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("SwiftUI"))
    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("AppKit"))
    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("CryptoKit"))
  }

  func testDesktopTargetsStageBundleLookup() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let demo = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let project = try XcodeProjectLoader().load(from: demo, configuration: .release)
    for platform in [TargetPlatform.windows, .linux] {
      try SwiftPMBackend().stageSources(
        project: project, platform: platform, generatedAssetSymbolsURL: nil, buildRoot: tmp)
      let file = tmp.appendingPathComponent("Sources/XcodeDemo/CrossSwiftTargetCompat.swift")
      let text = try String(contentsOf: file, encoding: .utf8)
      XCTAssertTrue(text.contains(SwiftPMBackend.desktopBundleLookup))
    }
  }

  func testBundleLookupPreservesLocalizedValuesAndFallsBackPerKey() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: tmp) }
    #if os(macOS)
      let contents = tmp.appendingPathComponent("Probe.app/Contents")
      let binary = contents.appendingPathComponent("MacOS/Probe")
      let resources = contents.appendingPathComponent("Resources")
      let plist = contents.appendingPathComponent("Info.plist")
    #else
      let resources = tmp.appendingPathComponent("Resources")
      let plist = resources.appendingPathComponent("Info.plist")
      #if os(Windows)
        let binary = tmp.appendingPathComponent("Probe.exe")
      #else
        let binary = tmp.appendingPathComponent("Probe")
      #endif
    #endif
    try fm.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
    let locale = resources.appendingPathComponent("en.lproj")
    try fm.createDirectory(at: locale, withIntermediateDirectories: true)
    let info: [String: Any] = [
      "CFBundleExecutable": binary.lastPathComponent, "CFBundleDevelopmentRegion": "en",
      "CFBundleDisplayName": "Base", "CustomFlag": false, "BuildKey": "base-only",
    ]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try #""CFBundleDisplayName" = "Localized";"#.write(
      to: locale.appendingPathComponent("InfoPlist.strings"), atomically: true, encoding: .utf8)
    let shim = tmp.appendingPathComponent("Compat.swift")
    try SwiftPMBackend.desktopBundleLookup.write(to: shim, atomically: true, encoding: .utf8)
    let main = tmp.appendingPathComponent("main.swift")
    try """
      import Foundation
      let metadata = Bundle.main
      precondition(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Localized")
      precondition(metadata.object(forInfoDictionaryKey: "BuildKey") as? String == "base-only")
      precondition(metadata.object(forInfoDictionaryKey: "CustomFlag") as? Bool == false)
      precondition(metadata.object(forInfoDictionaryKey: "Missing") == nil)
      """.write(to: main, atomically: true, encoding: .utf8)
    let swiftc = try XCTUnwrap(ProcessRunner.findExecutable(named: ["swiftc"]))
    try ProcessRunner.runChecked(
      executable: swiftc, arguments: [shim.path, main.path, "-o", binary.path], workingDirectory: tmp)
    try ProcessRunner.runChecked(executable: binary, arguments: [], workingDirectory: tmp)
  }

  func testClassicPbxprojWithXCConfigRemotePackageAndDarwinGuardedSparkle() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswift-classic-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    try """
    MARKETING_VERSION = 2.4.1
    PRODUCT_BUNDLE_IDENTIFIER = dev.example.classic
    """.write(to: tmp.appendingPathComponent("Release.xcconfig"), atomically: true, encoding: .utf8)

    let srcDir = tmp.appendingPathComponent("AppSources")
    try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
    try """
    import SwiftUI
    import SQLite3
    #if canImport(Sparkle) && os(macOS)
    import Sparkle
    #endif

    @main
    struct ClassicApp: App {
      var body: some Scene {
        WindowGroup("Classic") { Text("Hi") }
      }
    }
    """.write(to: srcDir.appendingPathComponent("AppMain.swift"), atomically: true, encoding: .utf8)

    let projDir = tmp.appendingPathComponent("Classic.xcodeproj")
    let swiftpmDir = projDir.appendingPathComponent("project.xcworkspace/xcshareddata/swiftpm")
    try FileManager.default.createDirectory(at: swiftpmDir, withIntermediateDirectories: true)

    try """
    {
      "pins": [
        {
          "identity": "sparkle",
          "location": "https://github.com/sparkle-project/Sparkle.git",
          "state": { "revision": "deadbeef", "version": "2.6.0" }
        },
        {
          "identity": "swift-log",
          "location": "https://github.com/apple/swift-log.git",
          "state": { "revision": "cafe1234", "version": "1.6.1" }
        }
      ],
      "version": 2
    }
    """.write(to: swiftpmDir.appendingPathComponent("Package.resolved"), atomically: true, encoding: .utf8)

    try """
    // !$*UTF8*$!
    {
      archiveVersion = 1;
      objectVersion = 56;
      objects = {
        F001 = { isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Release.xcconfig; sourceTree = "<group>"; };
        F002 = { isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AppMain.swift; sourceTree = "<group>"; };
        B001 = { isa = PBXBuildFile; fileRef = F002; };
        G002 = { isa = PBXGroup; children = ( F002 ); path = AppSources; sourceTree = "<group>"; };
        G001 = { isa = PBXGroup; children = ( F001, G002 ); sourceTree = "<group>"; };
        P001 = { isa = PBXSourcesBuildPhase; files = ( B001 ); };
        R001 = { isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/sparkle-project/Sparkle.git"; requirement = { kind = upToNextMajorVersion; minimumVersion = 2.6.0; }; };
        R002 = { isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/apple/swift-log.git"; requirement = { kind = upToNextMajorVersion; minimumVersion = 1.6.0; }; };
        D001 = { isa = XCSwiftPackageProductDependency; package = R001; productName = Sparkle; };
        D002 = { isa = XCSwiftPackageProductDependency; package = R002; productName = Logging; };
        C001 = { isa = XCBuildConfiguration; baseConfigurationReference = F001; buildSettings = { SWIFT_VERSION = 5.0; }; name = Release; };
        C002 = { isa = XCBuildConfiguration; buildSettings = { PRODUCT_NAME = ClassicApp; }; name = Release; };
        L001 = { isa = XCConfigurationList; buildConfigurations = ( C001 ); defaultConfigurationName = Release; };
        L002 = { isa = XCConfigurationList; buildConfigurations = ( C002 ); defaultConfigurationName = Release; };
        T001 = {
          isa = PBXNativeTarget;
          buildConfigurationList = L002;
          buildPhases = ( P001 );
          name = ClassicApp;
          packageProductDependencies = ( D001, D002 );
          productName = ClassicApp;
          productType = "com.apple.product-type.application";
        };
        PRJ1 = {
          isa = PBXProject;
          buildConfigurationList = L001;
          mainGroup = G001;
          packageReferences = ( R001, R002 );
          targets = ( T001 );
        };
      };
      rootObject = PRJ1;
    }
    """.write(to: projDir.appendingPathComponent("project.pbxproj"), atomically: true, encoding: .utf8)

    let resolved = try XcodeProjectLoader().load(from: projDir, configuration: .release)
    XCTAssertEqual(resolved.mainTarget.bundleIdentifier, "dev.example.classic")
    XCTAssertEqual(resolved.mainTarget.marketingVersion, "2.4.1")
    XCTAssertEqual(resolved.mainTarget.swiftSources.map(\.lastPathComponent), ["AppMain.swift"])
    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("SwiftUI"))
    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("SQLite3"))
    XCTAssertEqual(resolved.skippedDarwinOnlyProducts, ["Sparkle"])
    XCTAssertEqual(resolved.productDependencies.map(\.productName), ["Logging"])
    XCTAssertEqual(resolved.remotePackages.first?.pinnedVersion, "1.6.1")

    let synthesizer = SwiftPMBackend()
    let nativeAPIRoot = repositoryRoot
      .deletingLastPathComponent()
      .appendingPathComponent("nativeapi/bindings/swift")
    let windowsManifest = synthesizer.generatePackageManifest(
      project: resolved,
      platform: .windows,
      configuration: .release,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nativeAPIRoot,
      compiledResourceURL: nil
    )
    XCTAssertTrue(windowsManifest.contains(".product(name: \"SQLite3\""))
    let linuxManifest = synthesizer.generatePackageManifest(
      project: resolved,
      platform: .linux,
      configuration: .release,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nativeAPIRoot,
      compiledResourceURL: nil
    )
    XCTAssertTrue(linuxManifest.contains(".product(name: \"SQLite3\""))
  }

  func testICOEncoderProducesValidMultiSizeHeaderAndPayloads() throws {
    let png16 = makeMinimalPNG(width: 16, height: 16)
    let png256 = makeMinimalPNG(width: 256, height: 256)
    let dims16 = ICOEncoder.readPNGDimensions(data: png16)
    let dims256 = ICOEncoder.readPNGDimensions(data: png256)
    XCTAssertEqual(dims16?.width, 16)
    XCTAssertEqual(dims256?.width, 256)

    let ico = try XCTUnwrap(
      ICOEncoder.encode(pngEntries: [
        ICOEncoder.PNGEntry(width: 256, height: 256, data: png256),
        ICOEncoder.PNGEntry(width: 16, height: 16, data: png16),
      ])
    )
    let bytes = [UInt8](ico)
    XCTAssertEqual(bytes[0..<6], [0, 0, 1, 0, 2, 0])
    // Entry 0 (sorted ascending): 16x16
    XCTAssertEqual(bytes[6], 16)
    XCTAssertEqual(bytes[7], 16)
    // Entry 1: 256x256 stored as 0x0 per ICO spec
    XCTAssertEqual(bytes[22], 0)
    XCTAssertEqual(bytes[23], 0)
    XCTAssertEqual(bytes.count, 6 + 32 + png16.count + png256.count)
  }

  func testAssetAndIconCompilerGeneratesSymbolsInfoPlistAndWindowsRC() throws {
    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let resolved = try XcodeProjectLoader().load(from: demoProject, configuration: .release)

    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswift-assets-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let compiled = try AssetAndIconCompiler().compile(project: resolved, stagingRoot: tmp)
    XCTAssertNotNil(compiled.windowsIconURL)
    XCTAssertFalse(compiled.linuxIconVariants.isEmpty)

    let plistData = try Data(contentsOf: compiled.infoPlistURL)
    let plist = try XCTUnwrap(
      try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)
        as? [String: Any]
    )
    XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "dev.crossswift.examples.xcodedemo")
    XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, "1.2.0")
    XCTAssertEqual(plist["CFBundleDisplayName"] as? String, "XcodeDemo")

    let symbolsURL = try XCTUnwrap(compiled.generatedSymbolsSwiftURL)
    let symbolsCode = try String(contentsOf: symbolsURL, encoding: .utf8)
    XCTAssertTrue(symbolsCode.contains("struct ColorResource"))
    XCTAssertTrue(symbolsCode.contains("struct ImageResource"))
    XCTAssertTrue(symbolsCode.contains("static let brandAccent = ColorResource(name: \"BrandAccent\""))
    XCTAssertTrue(symbolsCode.contains("lightRed: 0.145"))
    XCTAssertTrue(symbolsCode.contains("darkRed: 0.31"))
    XCTAssertTrue(symbolsCode.contains("static let heroBadge = ImageResource(name: \"HeroBadge\""))

    let rcText = try String(contentsOf: XCTUnwrap(compiled.windowsResourceScriptURL), encoding: .utf8)
    XCTAssertTrue(rcText.contains("1 ICON \"AppIcon.ico\""))
    XCTAssertTrue(rcText.contains("1 24 \"Application.manifest\""))
    XCTAssertTrue(rcText.contains("FILEVERSION 1,2,0,1"))
  }

  func testXcodeBuildCLIParserFlagsOverridesAndActions() throws {
    let demoDir = repositoryRoot.appendingPathComponent("Examples/XcodeDemo")
    let outcome = try XcodeBuildCLIParser.parse(
      arguments: [
        "-scheme", "XcodeDemo",
        "-configuration", "Debug",
        "-derivedDataPath", "build-out",
        "-UseModernBuildSystem=YES",
        "-skipPackagePluginValidation",
        "CODE_SIGNING_ALLOWED=NO",
        "CONFIGURATION_BUILD_DIR=/tmp/custom-out",
        "MARKETING_VERSION=3.1.0",
        "clean",
        "build",
      ],
      currentDirectory: demoDir
    )

    guard case .run(let opts) = outcome else {
      XCTFail("Expected .run outcome")
      return
    }
    XCTAssertNil(opts.projectPath)
    XCTAssertEqual(opts.schemeName, "XcodeDemo")
    XCTAssertEqual(opts.configuration, .debug)
    XCTAssertEqual(
      opts.derivedDataPath?.path,
      demoDir.appendingPathComponent("build-out").standardizedFileURL.path
    )
    XCTAssertEqual(opts.buildSettingOverrides["CODE_SIGNING_ALLOWED"], "NO")
    XCTAssertEqual(opts.buildSettingOverrides["CONFIGURATION_BUILD_DIR"], "/tmp/custom-out")
    XCTAssertEqual(opts.buildSettingOverrides["MARKETING_VERSION"], "3.1.0")
    XCTAssertEqual(opts.mode, .actions([.clean, .build]))

    let discovered = try XcodeProjectLoader.discoverProjectURL(
      projectPath: opts.projectPath,
      workspacePath: opts.workspacePath,
      in: demoDir
    )
    XCTAssertEqual(discovered.lastPathComponent, "XcodeDemo.xcodeproj")
  }

  func testXcodeBuildDriverListJSONMatchesAppleSchema() throws {
    let demoDir = repositoryRoot.appendingPathComponent("Examples/XcodeDemo")
    let outcome = try XcodeBuildCLIParser.parse(
      arguments: ["-list", "-json"],
      currentDirectory: demoDir
    )
    guard case .run(let opts) = outcome else {
      XCTFail("Expected .run outcome")
      return
    }

    let driver = XcodeBuildDriver()
    let jsonText = try driver.list(options: opts, currentDirectory: demoDir)
    let json = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as? [String: Any]
    )
    let projectDict = try XCTUnwrap(json["project"] as? [String: Any])
    XCTAssertEqual(projectDict["name"] as? String, "XcodeDemo")
    XCTAssertEqual(projectDict["configurations"] as? [String], ["Debug", "Release"])
    XCTAssertEqual(projectDict["targets"] as? [String], ["XcodeDemo"])
    XCTAssertEqual(projectDict["schemes"] as? [String], ["XcodeDemo"])
  }

  func testXcodeBuildDriverShowBuildSettingsJSONAndOverrides() throws {
    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let outcome = try XcodeBuildCLIParser.parse(
      arguments: [
        "-showBuildSettings",
        "-json",
        "-project", demoProject.path,
        "-scheme", "XcodeDemo",
        "-configuration", "Release",
        "-destination", "generic/platform=Windows",
        "MARKETING_VERSION=9.9.9",
        "CONFIGURATION_BUILD_DIR=/tmp/custom-out",
      ],
      currentDirectory: repositoryRoot
    )
    guard case .run(let opts) = outcome else {
      XCTFail("Expected .run outcome")
      return
    }

    let driver = XcodeBuildDriver()
    let jsonText = try driver.showBuildSettings(options: opts, currentDirectory: repositoryRoot)
    let array = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as? [[String: Any]]
    )
    XCTAssertEqual(array.count, 1)
    XCTAssertEqual(array[0]["action"] as? String, "build")
    XCTAssertEqual(array[0]["target"] as? String, "XcodeDemo")

    let buildSettings = try XCTUnwrap(array[0]["buildSettings"] as? [String: String])
    XCTAssertEqual(buildSettings["CONFIGURATION"], "Release")
    XCTAssertEqual(buildSettings["MARKETING_VERSION"], "9.9.9")
    XCTAssertEqual(buildSettings["BUILT_PRODUCTS_DIR"], "/tmp/custom-out")
    XCTAssertEqual(buildSettings["CONFIGURATION_BUILD_DIR"], "/tmp/custom-out")
    XCTAssertEqual(buildSettings["FULL_PRODUCT_NAME"], "XcodeDemo")
    XCTAssertEqual(buildSettings["EXECUTABLE_PATH"], "XcodeDemo/XcodeDemo.exe")
    XCTAssertEqual(buildSettings["PLATFORM_NAME"], "windows")
  }
  func testXcodeBuildDriverShowBuildSettingsForWasmAndHarmonyOS() throws {
    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let driver = XcodeBuildDriver()

    let wasmOutcome = try XcodeBuildCLIParser.parse(
      arguments: [
        "-showBuildSettings", "-json",
        "-project", demoProject.path,
        "-scheme", "XcodeDemo",
        "-configuration", "Release",
        "-destination", "generic/platform=Wasm",
      ],
      currentDirectory: repositoryRoot
    )
    guard case .run(let wasmOpts) = wasmOutcome else {
      XCTFail("Expected .run outcome for Wasm")
      return
    }
    let wasmJSON = try driver.showBuildSettings(options: wasmOpts, currentDirectory: repositoryRoot)
    let wasmArray = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(wasmJSON.utf8)) as? [[String: Any]]
    )
    let wasmSettings = try XCTUnwrap(wasmArray.first?["buildSettings"] as? [String: String])
    XCTAssertEqual(wasmSettings["PLATFORM_NAME"], "wasm")
    XCTAssertEqual(wasmSettings["ARCHS"], "wasm32")
    XCTAssertEqual(wasmSettings["EXECUTABLE_PATH"], "XcodeDemo/app/XcodeDemo.wasm")

    let harmonyOutcome = try XcodeBuildCLIParser.parse(
      arguments: [
        "-showBuildSettings", "-json",
        "-project", demoProject.path,
        "-scheme", "XcodeDemo",
        "-configuration", "Release",
        "-sdk", "ohos",
      ],
      currentDirectory: repositoryRoot
    )
    guard case .run(let harmonyOpts) = harmonyOutcome else {
      XCTFail("Expected .run outcome for HarmonyOS")
      return
    }
    let harmonyJSON = try driver.showBuildSettings(options: harmonyOpts, currentDirectory: repositoryRoot)
    let harmonyArray = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(harmonyJSON.utf8)) as? [[String: Any]]
    )
    let harmonySettings = try XCTUnwrap(harmonyArray.first?["buildSettings"] as? [String: String])
    XCTAssertEqual(harmonySettings["PLATFORM_NAME"], "harmonyos")
    XCTAssertEqual(harmonySettings["ARCHS"], "arm64-v8a")
    XCTAssertEqual(harmonySettings["EXECUTABLE_PATH"], "XcodeDemo/runtime/XcodeDemo.o")
  }

  func testSwiftPMBackendGeneratesWasmManifestWithJavaScriptKitAndWasiStack() throws {
    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let loader = XcodeProjectLoader()
    let resolved = try loader.load(from: demoProject, configuration: .release)

    let synthesizer = SwiftPMBackend()
    let manifest = synthesizer.generatePackageManifest(
      project: resolved,
      platform: .wasm,
      configuration: .release,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nil,
      compiledResourceURL: nil
    )

    XCTAssertTrue(manifest.contains("JavaScriptKit.git"))
    XCTAssertTrue(manifest.contains(".product(name: \"SwiftUI\", package: \"\(crossSwiftPackageIdentity)\")"))
    XCTAssertTrue(manifest.contains("stack-size=16777216"))
    XCTAssertTrue(manifest.contains(".when(platforms: [.wasi])"))
    XCTAssertTrue(manifest.contains(".product(name: \"AppKit\", package: \"\(crossSwiftPackageIdentity)\")"))
    XCTAssertFalse(manifest.contains(".product(name: \"CryptoKit\""))
    XCTAssertFalse(manifest.contains(".product(name: \"NativeAPI\""))
  }

  func testWasmWindowHostRequiresBothAdapterAssets() throws {
    let binding = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: binding) }
    let web = binding.appendingPathComponent("Sources/CNativeAPI/core/web")
    try FileManager.default.createDirectory(at: web, withIntermediateDirectories: true)
    let project = try XcodeProjectLoader().load(
      from: repositoryRoot.appendingPathComponent("Examples/WindowScenes/WindowScenes.xcodeproj"),
      configuration: .debug)
    func manifest() -> String {
      SwiftPMBackend().generatePackageManifest(
        project: project, platform: .wasm, configuration: .debug, consoleSubsystem: false,
        crossSwiftRoot: repositoryRoot, nativeAPISwiftRoot: binding, compiledResourceURL: nil)
    }
    XCTAssertNil(SwiftPMBackend.windowHostDirectory(nil))
    try Data().write(to: web.appendingPathComponent("window-host.js"))
    XCTAssertFalse(manifest().contains("nativeapi_window_attach"))
    try Data().write(to: web.appendingPathComponent("window-host.css"))
    XCTAssertTrue(manifest().contains("--export=nativeapi_window_attach"))
    XCTAssertEqual(SwiftPMBackend.webHostFiles(in: web), SwiftPMBackend.windowHostFiles)
    for name in ["clipboard-host.js", "file-dialog-host.js"] {
      try Data().write(to: web.appendingPathComponent(name))
      XCTAssertTrue(SwiftPMBackend.webHostFiles(in: web).contains(name))
    }
  }

  func testResolveNativeAPISwiftRootAndWindowHostSupportCoreSourcesLayout() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }

    let binding = root.appendingPathComponent("nativeapi/bindings/swift")
    let coreSources = binding.appendingPathComponent("Sources/CNativeAPI/CoreSources")
    let coreSrc = root.appendingPathComponent("nativeapi/core/src")
    let coreWeb = root.appendingPathComponent("nativeapi/core/web")
    let crossSwift = root.appendingPathComponent("crossswift")
    try FileManager.default.createDirectory(at: coreSources, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: coreSrc, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: coreWeb, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: crossSwift, withIntermediateDirectories: true)
    try Data().write(to: binding.appendingPathComponent("Package.swift"))
    try Data().write(to: coreWeb.appendingPathComponent("window-host.js"))
    try Data().write(to: coreWeb.appendingPathComponent("window-host.css"))

    let resolved = try SwiftPMBackend.resolveNativeAPISwiftRoot(
      explicit: binding,
      crossSwiftRoot: crossSwift
    )
    XCTAssertEqual(resolved.standardizedFileURL.path, binding.standardizedFileURL.path)
    XCTAssertEqual(
      SwiftPMBackend.windowHostDirectory(binding)?.standardizedFileURL.path,
      coreWeb.standardizedFileURL.path
    )
  }

  func testHarmonyBuilderDetectsMainAppTypeAndRendersHostExports() throws {
    let appSwift = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo/XcodeDemoApp.swift")
    let detected = HarmonyBuilder.detectMainAppTypeName(in: [appSwift])
    XCTAssertEqual(detected, "XcodeDemoApp")

    let hostCode = HarmonyBuilder.renderHarmonyAppHostSwift(appTypeName: "XcodeDemoApp")
    XCTAssertTrue(hostCode.contains("extension App {"))
    XCTAssertTrue(hostCode.contains("public static func main() {}"))
    XCTAssertTrue(hostCode.contains("@_cdecl(\"swift_mount_app\")"))
    XCTAssertTrue(hostCode.contains("let app = XcodeDemoApp()"))
  }

  func testAndroidBuilderPackageSanitizationHostRenderingAndManifest() throws {
    XCTAssertEqual(
      AndroidBuilder.sanitizedAndroidPackageName(from: "dev.cross-swift.XcodeDemo"),
      "dev.cross_swift.xcodedemo"
    )
    XCTAssertEqual(
      AndroidBuilder.jniMangledName("dev.cross_swift.xcodedemo"),
      "dev_cross_1swift_xcodedemo"
    )

    let hostSwift = AndroidBuilder.renderAndroidAppHostSwift(
      appTypeName: "XcodeDemoApp",
      androidPackageName: "dev.crossswift.examples.xcodedemo"
    )
    XCTAssertTrue(hostSwift.contains("extension App {"))
    XCTAssertTrue(hostSwift.contains("@_cdecl(\"Java_dev_crossswift_examples_xcodedemo_MainActivity_nativeCreate\")"))
    XCTAssertTrue(hostSwift.contains("AndroidHost.retain(root: rootView)"))

    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let loader = XcodeProjectLoader()
    let resolved = try loader.load(from: demoProject, configuration: .release)

    let backend = SwiftPMBackend()
    let manifest = backend.generatePackageManifest(
      project: resolved,
      platform: .android,
      configuration: .release,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nil,
      compiledResourceURL: nil
    )
    XCTAssertTrue(manifest.contains(".library(name: \"XcodeDemo\", type: .dynamic, targets: [\"XcodeDemo\"])"))
    XCTAssertTrue(manifest.contains(".product(name: \"SwiftUI\", package: \"\(crossSwiftPackageIdentity)\")"))
    XCTAssertFalse(manifest.contains(".executableTarget("))
    XCTAssertFalse(manifest.contains(".product(name: \"AppKit\""))

    let driver = XcodeBuildDriver()
    let androidOutcome = try XcodeBuildCLIParser.parse(
      arguments: [
        "-showBuildSettings", "-json",
        "-project", demoProject.path,
        "-scheme", "XcodeDemo",
        "-configuration", "Release",
        "-destination", "generic/platform=Android",
      ],
      currentDirectory: repositoryRoot
    )
    guard case .run(let androidOpts) = androidOutcome else {
      XCTFail("Expected .run outcome for Android")
      return
    }
    let androidJSON = try driver.showBuildSettings(options: androidOpts, currentDirectory: repositoryRoot)
    let androidArray = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(androidJSON.utf8)) as? [[String: Any]]
    )
    let androidSettings = try XCTUnwrap(androidArray.first?["buildSettings"] as? [String: String])
    XCTAssertEqual(androidSettings["PLATFORM_NAME"], "android")
    XCTAssertEqual(androidSettings["ARCHS"], "arm64-v8a")
    XCTAssertEqual(androidSettings["EXECUTABLE_PATH"], "XcodeDemo/XcodeDemo.apk")
  }

  func testGenericPackageDependencyAdapterPatchesImplicitAppleImportsAndUndeclaredXCAassets() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswift-pkgadapt-\(UUID().uuidString)")
    let upstream = tmp.appendingPathComponent("IconKit")
    let classesDir = upstream.appendingPathComponent("ios/IconKit/Classes")
    let catalogDir = upstream.appendingPathComponent("ios/IconKit/Assets/IconKit.xcassets")
    let sampleSet = catalogDir.appendingPathComponent("ic_sample_20_regular.imageset")
    try FileManager.default.createDirectory(at: classesDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: sampleSet, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    try """
    // swift-tools-version: 5.7
    import PackageDescription
    let package = Package(
      name: "IconKit",
      products: [
        .library(name: "IconKit", targets: ["IconKit"]),
      ],
      dependencies: [],
      targets: [
        .target(
          name: "IconKit",
          dependencies: [],
          path: "ios/IconKit"
        ),
      ]
    )
    """.write(to: upstream.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)

    try """
    import Foundation
    #if canImport(SwiftUI)
    import SwiftUI
    #endif
    #if canImport(AppKit)
    import AppKit
    #endif
    public enum SampleIcon: String {
      case home = "ic_sample_20_regular"
    }
    """.write(to: classesDir.appendingPathComponent("SampleIcon.swift"), atomically: true, encoding: .utf8)
    try "%PDF-1.4\n".write(to: sampleSet.appendingPathComponent("ic_sample_20_regular.pdf"), atomically: true, encoding: .utf8)

    let inspection = PackageDependencyAdapter.inspect(packageRoot: upstream)
    XCTAssertTrue(inspection.needsAdaptation)
    XCTAssertEqual(inspection.targets.count, 1)
    XCTAssertEqual(inspection.targets[0].name, "IconKit")
    XCTAssertEqual(inspection.targets[0].importedCrossSwiftModules, ["AppKit", "CrossFoundation", "SwiftUI"])
    XCTAssertEqual(inspection.targets[0].undeclaredAssetCatalogs, ["Assets/IconKit.xcassets"])

    let adaptedDir = tmp.appendingPathComponent("adapted/iconkit")
    let adaptedURL = try XCTUnwrap(
      PackageDependencyAdapter.adaptCheckoutIfNeeded(
        sourceRoot: upstream,
        outputDirectory: adaptedDir,
        crossSwiftRoot: repositoryRoot
      )
    )

    let patchedManifest = try String(contentsOf: adaptedURL.appendingPathComponent("Package.swift"), encoding: .utf8)
    XCTAssertTrue(patchedManifest.contains(".package(path:"))
    XCTAssertTrue(patchedManifest.contains(".product(name: \"SwiftUI\""))
    XCTAssertTrue(patchedManifest.contains(".product(name: \"AppKit\""))
    XCTAssertTrue(patchedManifest.contains(".product(name: \"CrossFoundation\""))
    XCTAssertTrue(patchedManifest.contains(".copy(\"Assets/IconKit.xcassets\")"))

    // Switching mode in the same scratch directory must replace SwiftPM's
    // Foundation-backed bundle accessor without dropping the pruned resources.
    let light = try XCTUnwrap(PackageDependencyAdapter.adaptCheckoutIfNeeded(
      sourceRoot: upstream, outputDirectory: adaptedDir, crossSwiftRoot: repositoryRoot,
      desktopEssentials: true))
    let lightManifest = try String(contentsOf: light.appendingPathComponent("Package.swift"), encoding: .utf8)
    XCTAssertFalse(lightManifest.contains(".product(name: \"AppKit\""))
    XCTAssertFalse(lightManifest.contains(".copy("))
    XCTAssertTrue(lightManifest.contains(".product(name: \"CrossFoundation\""))
    let rewritten = try String(
      contentsOf: light.appendingPathComponent("ios/IconKit/Classes/SampleIcon.swift"), encoding: .utf8)
    XCTAssertTrue(rewritten.contains("import FoundationEssentials"))
    let accessor = try String(
      contentsOf: light.appendingPathComponent("ios/IconKit/CrossSwiftBundleLookup.swift"), encoding: .utf8)
    XCTAssertTrue(accessor.contains("IconKit.resources"))
    XCTAssertFalse(accessor.contains("import Foundation"))
    let icon = light.appendingPathComponent(".crossswift-bundles/IconKit.resources/IconKit.xcassets")
      .appendingPathComponent("ic_sample_20_regular.imageset/ic_sample_20_regular.pdf")
    XCTAssertEqual(try String(contentsOf: icon, encoding: .utf8), "%PDF-1.4\n")

    // Pure Swift packages without Apple imports or undeclared .xcassets are left untouched.
    let purePkg = tmp.appendingPathComponent("PureSwift")
    try FileManager.default.createDirectory(at: purePkg.appendingPathComponent("Sources/PureSwift"), withIntermediateDirectories: true)
    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "PureSwift",
      targets: [.target(name: "PureSwift")]
    )
    """.write(to: purePkg.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "import Foundation\npublic let value = 1\n".write(
      to: purePkg.appendingPathComponent("Sources/PureSwift/Pure.swift"),
      atomically: true,
      encoding: .utf8
    )
    XCTAssertFalse(PackageDependencyAdapter.inspect(packageRoot: purePkg).needsAdaptation)
    XCTAssertNil(try PackageDependencyAdapter.adaptCheckoutIfNeeded(
      sourceRoot: purePkg,
      outputDirectory: tmp.appendingPathComponent("adapted/pureswift"),
      crossSwiftRoot: repositoryRoot
    ))
    let pureAdapted = try XCTUnwrap(PackageDependencyAdapter.adaptCheckoutIfNeeded(
      sourceRoot: purePkg, outputDirectory: tmp.appendingPathComponent("adapted/pureswift"),
      crossSwiftRoot: repositoryRoot, desktopEssentials: true))
    let relativeFile = "Sources/PureSwift/Pure.swift"
    let transformed = try String(contentsOf: pureAdapted.appendingPathComponent(relativeFile), encoding: .utf8)
    XCTAssertTrue(transformed.contains("import FoundationEssentials"))
    let original = try String(contentsOf: purePkg.appendingPathComponent(relativeFile), encoding: .utf8)
    XCTAssertEqual(original, "import Foundation\npublic let value = 1\n")
  }

  func testDesktopLocaleImportPreservesTheRequestedIdentifier() {
    let source = "import SwiftUI\nimport Foundation\nlet locale: Locale = Locale(identifier: \"fr\")"
    let scoped = "import struct CrossSwiftUIRuntime.Locale"
    let slim = SwiftPMBackend.preprocessSwiftSourceForCrossPlatform(source, useFoundationEssentials: true)
    XCTAssertTrue(slim.contains(scoped))
    let repeated = SwiftPMBackend.preprocessSwiftSourceForCrossPlatform(slim, useFoundationEssentials: true)
    XCTAssertEqual(repeated.components(separatedBy: scoped).count, 2)
    XCTAssertFalse(SwiftPMBackend.preprocessSwiftSourceForCrossPlatform(source).contains(scoped))
  }

  func testDesktopFoundationSettingIsScopedToDesktopAndCanBeOverridden() throws {
    let project = try XcodeProjectLoader().load(
      from: repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj"),
      configuration: .release,
      buildSettingOverrides: [
        "CROSS_SWIFTUI_DESKTOP_FOUNDATION": "essentials", "CROSS_SWIFTUI_FOUNDATION": "full"
      ])
    for platform in [TargetPlatform.windows, .linux] {
      let mode = SwiftPMBackend.resolveFoundationMode(for: project, platform: platform)
      XCTAssertEqual(mode, .essentials)
      let manifest = SwiftPMBackend().generatePackageManifest(
        project: project, platform: platform, configuration: .release, consoleSubsystem: false,
        crossSwiftRoot: repositoryRoot, nativeAPISwiftRoot: nil, compiledResourceURL: nil,
        foundationMode: mode)
      XCTAssertTrue(manifest.contains(#".define("CROSS_SWIFTUI_ESSENTIALS")"#))
      XCTAssertEqual(SwiftPMBackend.resolveFoundationMode(
        for: project, platform: platform, environment: ["CROSS_SWIFTUI_FOUNDATION": "full"]), .full)
    }
    XCTAssertEqual(SwiftPMBackend.resolveFoundationMode(for: project, platform: .wasm), .full)
  }

  func testSwiftPMBackendGeneratesSwift6ManifestWhenSwiftVersionIs6() throws {
    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let loader = XcodeProjectLoader()
    let resolved = try loader.load(
      from: demoProject,
      configuration: .release,
      buildSettingOverrides: ["SWIFT_VERSION": "6.0"]
    )

    let synthesizer = SwiftPMBackend()
    let manifest = synthesizer.generatePackageManifest(
      project: resolved,
      platform: .windows,
      configuration: .release,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nil,
      compiledResourceURL: nil
    )

    XCTAssertTrue(manifest.hasPrefix("// swift-tools-version: 6.0\n"))
    XCTAssertFalse(manifest.contains("enableUpcomingFeature(\"BareSlashRegexLiterals\")"))
    XCTAssertTrue(manifest.contains(".product(name: \"CrossFoundation\", package: \"\(crossSwiftPackageIdentity)\")"))
  }

  func testLocalPackageAdaptationWithUnicodeCommentRemoteOverrideAndWasmJSKit() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("CrossXcodeBuildLocalAdapt-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }

    let pkgDir = tmp.appendingPathComponent("MyDesignKit")
    let srcDir = pkgDir.appendingPathComponent("Sources/MyDesignKit")
    try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)

    let manifest = """
    // swift-tools-version: 5.9
    // Design kit — includes non-ASCII em-dash before Package declaration.
    import PackageDescription

    let package = Package(
      name: "MyDesignKit",
      products: [.library(name: "MyDesignKit", targets: ["MyDesignKit"])],
      dependencies: [
        .package(
          url: "https://github.com/microsoft/fluentui-system-icons.git",
          revision: "21d5d02f724be2aaf586564775fff73a18a76eb6"
        ),
        .package(name: "SiblingPkg", path: "../SiblingPkg"),
      ],
      targets: [
        .target(
          name: "MyDesignKit",
          dependencies: [
            .product(name: "FluentIcons", package: "fluentui-system-icons"),
          ]
        ),
      ]
    )
    """
    try manifest.write(to: pkgDir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try """
    import SwiftUI
    #if os(WASI)
      import JavaScriptKit
    #endif
    public struct KitView: View {
      public var body: some View { EmptyView() }
    }
    """.write(to: srcDir.appendingPathComponent("KitView.swift"), atomically: true, encoding: .utf8)

    let adaptedIcons = tmp.appendingPathComponent("adapted/fluentui-system-icons")
    let adaptedOut = tmp.appendingPathComponent("adapted/mydesignkit")
    let result = try PackageDependencyAdapter.adaptCheckoutIfNeeded(
      sourceRoot: pkgDir,
      outputDirectory: adaptedOut,
      crossSwiftRoot: repositoryRoot,
      allowedCrossSwiftModules: ["SwiftUI", "CrossSwiftUIRuntime"],
      useWasmBundleShim: true,
      adaptedRemoteOverrides: [
        "https://github.com/microsoft/fluentui-system-icons.git": adaptedIcons,
        "fluentui-system-icons": adaptedIcons,
      ],
      resolveRelativePaths: true
    )
    XCTAssertEqual(result, adaptedOut)

    let patched = try String(contentsOf: adaptedOut.appendingPathComponent("Package.swift"), encoding: .utf8)
    XCTAssertTrue(patched.contains(".package(path: \"\(adaptedIcons.path)\")"))
    XCTAssertFalse(patched.contains("https://github.com/microsoft/fluentui-system-icons.git"))
    XCTAssertTrue(patched.contains(".package(name: \"SiblingPkg\", path: \"\(tmp.appendingPathComponent("SiblingPkg").path)\")"))
    XCTAssertTrue(patched.contains("JavaScriptKit.git"))
    XCTAssertTrue(patched.contains(".product(name: \"SwiftUI\", package:"))
    XCTAssertTrue(patched.contains(".product(name: \"JavaScriptKit\", package: \"javascriptkit\")"))
    XCTAssertTrue(fm.fileExists(atPath: adaptedOut.appendingPathComponent("Sources/MyDesignKit/KitView.swift").path))
  }

  func testAdaptedLocalTargetKeepsPlatformGuardsAndRefreshesEditedSources() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: tmp) }
    let source = tmp.appendingPathComponent("Kit")
    let target = source.appendingPathComponent("Sources/Kit")
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    try """
    import PackageDescription
    let package = Package(name: "Kit", dependencies: [], targets: [
      .target(name: "Kit", dependencies: [
        .product(name: "Bridge", package: "bridge", condition: .when(platforms: [.windows, .linux]))
      ])
    ])
    """.write(to: source.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    let input = target.appendingPathComponent("Platform.swift")
    let output = tmp.appendingPathComponent("adapted")
    for revision in [1, 2] {
      let contents = "import SwiftUI\n#if os(macOS)\nlet version = \(revision)\n#endif\n"
      try contents.write(to: input, atomically: true, encoding: .utf8)
      _ = try PackageDependencyAdapter.adaptCheckoutIfNeeded(
        sourceRoot: source, outputDirectory: output, crossSwiftRoot: repositoryRoot,
        resolveRelativePaths: true)
      let staged = try String(contentsOf: output.appendingPathComponent("Sources/Kit/Platform.swift"))
      let lookup = output.appendingPathComponent("Sources/Kit/CrossSwiftBundleLookup.swift")
      XCTAssertTrue(try String(contentsOf: lookup, encoding: .utf8).contains(SwiftPMBackend.desktopBundleLookup))
      XCTAssertTrue(staged.contains("#if os(macOS)\n"))
      XCTAssertTrue(staged.contains("let version = \(revision)"))
    }
  }

  func testPackageDependencyAdapterInsertsDependenciesBeforePath() throws {
    let manifest = """
      // swift-tools-version: 5.9
      import PackageDescription

      let package = Package(
        name: "MultiTargetKit",
        products: [
          .library(name: "MobileKit", targets: ["MobileKit"]),
        ],
        targets: [
          .target(
            name: "MobileKit",
            path: "packages/swift/MobileKit/Sources/MobileKit"
          ),
        ]
      )
      """
    let inspection = PackageDependencyAdapter.InspectionResult(
      targets: [
        PackageDependencyAdapter.TargetInspection(
          name: "MobileKit",
          relativePath: "packages/swift/MobileKit/Sources/MobileKit",
          importedCrossSwiftModules: ["SwiftUI"],
          undeclaredAssetCatalogs: [],
          largeAssetCatalogs: [],
          hasObjCAttributes: false
        )
      ]
    )
    let patched = PackageDependencyAdapter.patchManifest(
      manifest,
      inspection: inspection,
      crossSwiftRoot: URL(fileURLWithPath: "/tmp/crossswift")
    )
    let depsRange = try XCTUnwrap(patched.range(of: "dependencies: [\n        .product(name: \"SwiftUI\", package: \"crossswift\")"))
    let pathRange = try XCTUnwrap(patched.range(of: "path: \"packages/swift/MobileKit/Sources/MobileKit\""))
    XCTAssertLessThan(depsRange.lowerBound, pathRange.lowerBound)
  }

  func testXcodeProjectLoaderSkipsDarwinGuardedLocalPackageProduct() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("CrossXcodeBuild-DarwinGuard-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let widgetsDir = tmp.appendingPathComponent("AppleWidgets")
    try fm.createDirectory(at: widgetsDir.appendingPathComponent("Sources/AppleWidgets"), withIntermediateDirectories: true)
    try """
      // swift-tools-version: 5.9
      import PackageDescription
      let package = Package(
        name: "AppleWidgets",
        products: [.library(name: "AppleWidgets", targets: ["AppleWidgets"])],
        targets: [.target(name: "AppleWidgets")]
      )
      """.write(to: widgetsDir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "import WidgetKit\n".write(
      to: widgetsDir.appendingPathComponent("Sources/AppleWidgets/Widget.swift"),
      atomically: true,
      encoding: .utf8
    )

    let appSrcDir = tmp.appendingPathComponent("App")
    try fm.createDirectory(at: appSrcDir, withIntermediateDirectories: true)
    try """
      import SwiftUI
      #if os(macOS)
        import AppleWidgets
      #endif
      @main struct AppMain: App { var body: some Scene { WindowGroup { Text("Hi") } } }
      """.write(to: appSrcDir.appendingPathComponent("App.swift"), atomically: true, encoding: .utf8)

    let projDir = tmp.appendingPathComponent("App.xcodeproj")
    try fm.createDirectory(at: projDir, withIntermediateDirectories: true)
    try """
      // !$*UTF8*$!
      {
        archiveVersion = 1;
        classes = {};
        objectVersion = 77;
        objects = {
          A1 = { isa = PBXBuildFile; productRef = P1; };
          F1 = { isa = PBXFileReference; explicitFileType = wrapper.application; path = App.app; sourceTree = BUILT_PRODUCTS_DIR; };
          S1 = { isa = PBXFileSystemSynchronizedRootGroup; path = App; sourceTree = "<group>"; };
          FB1 = { isa = PBXFrameworksBuildPhase; files = (A1, ); };
          G0 = { isa = PBXGroup; children = (S1, G1, ); sourceTree = "<group>"; };
          G1 = { isa = PBXGroup; children = (F1, ); name = Products; sourceTree = "<group>"; };
          T1 = {
            isa = PBXNativeTarget;
            buildConfigurationList = C1;
            buildPhases = (SB1, FB1, );
            fileSystemSynchronizedGroups = (S1, );
            name = App;
            packageProductDependencies = (P1, );
            productName = App;
            productReference = F1;
            productType = "com.apple.product-type.application";
          };
          PRJ = {
            isa = PBXProject;
            buildConfigurationList = C0;
            mainGroup = G0;
            packageReferences = (LP1, );
            targets = (T1, );
          };
          SB1 = { isa = PBXSourcesBuildPhase; files = (); };
          BC0 = { isa = XCBuildConfiguration; buildSettings = {}; name = Debug; };
          BC1 = { isa = XCBuildConfiguration; buildSettings = { PRODUCT_NAME = App; }; name = Debug; };
          C0 = { isa = XCConfigurationList; buildConfigurations = (BC0, ); defaultConfigurationName = Debug; };
          C1 = { isa = XCConfigurationList; buildConfigurations = (BC1, ); defaultConfigurationName = Debug; };
          LP1 = { isa = XCLocalSwiftPackageReference; relativePath = AppleWidgets; };
          P1 = { isa = XCSwiftPackageProductDependency; package = LP1; productName = AppleWidgets; };
        };
        rootObject = PRJ;
      }
      """.write(to: projDir.appendingPathComponent("project.pbxproj"), atomically: true, encoding: .utf8)

    let resolved = try XcodeProjectLoader().load(from: projDir, configuration: .debug, targetName: "App")
    XCTAssertTrue(resolved.skippedDarwinOnlyProducts.contains("AppleWidgets"))
    XCTAssertFalse(resolved.productDependencies.contains(where: { $0.productName == "AppleWidgets" }))
    XCTAssertFalse(resolved.localPackages.contains(where: { $0.name == "AppleWidgets" }))
  }

  func testXcodeProjectLoaderKeepsCanImportGuardedPortableLocalPackage() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("CrossXcodeBuild-CanImport-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let clientDir = tmp.appendingPathComponent("LocalClient")
    try fm.createDirectory(at: clientDir.appendingPathComponent("Sources/LocalClient"), withIntermediateDirectories: true)
    try """
      // swift-tools-version: 5.9
      import PackageDescription
      let package = Package(
        name: "LocalClient",
        products: [.library(name: "LocalClient", targets: ["LocalClient"])],
        targets: [.target(name: "LocalClient")]
      )
      """.write(to: clientDir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "public func ping() -> Bool { true }\n".write(
      to: clientDir.appendingPathComponent("Sources/LocalClient/Client.swift"),
      atomically: true,
      encoding: .utf8
    )

    let appSrcDir = tmp.appendingPathComponent("App")
    try fm.createDirectory(at: appSrcDir, withIntermediateDirectories: true)
    try """
      import SwiftUI
      #if canImport(LocalClient)
        import LocalClient
      #endif
      @main struct AppMain: App { var body: some Scene { WindowGroup { Text("Hi") } } }
      """.write(to: appSrcDir.appendingPathComponent("App.swift"), atomically: true, encoding: .utf8)

    let projDir = tmp.appendingPathComponent("App.xcodeproj")
    try fm.createDirectory(at: projDir, withIntermediateDirectories: true)
    try """
      {
        "default-configuration": "Release",
        "configurations": ["Debug", "Release"],
        "packages": [
          { "kind": "local", "path": "LocalClient" },
        ],
        "files": [
          { "kind": "folder", "path": "App", "target-membership": ["App"] },
        ],
        "targets": [
          {
            "name": "App",
            "product-type": "application",
            "package-product-members": [
              { "package": "LocalClient", "product-name": "LocalClient" },
            ],
            "build-settings": { "PRODUCT_NAME": "App" },
          },
        ],
      }
      """.write(to: projDir.appendingPathComponent("project.xcproj"), atomically: true, encoding: .utf8)

    let resolved = try XcodeProjectLoader().load(from: projDir, configuration: .release, targetName: "App")
    XCTAssertFalse(resolved.skippedDarwinOnlyProducts.contains("LocalClient"))
    XCTAssertTrue(resolved.productDependencies.contains(where: { $0.productName == "LocalClient" }))
    XCTAssertTrue(resolved.localPackages.contains(where: { $0.name == "LocalClient" }))
  }

  func testPatchManifestRewritesRemoteOverrideWithCRLFLineEndings() {
    let manifest = [
      "// swift-tools-version: 5.9",
      "// Comment mentioning .package(url: \"https://example.com/ignored.git\", from: \"1.0.0\")",
      "import PackageDescription",
      "let package = Package(",
      "  name: \"DemoUI\",",
      "  dependencies: [",
      "    .package(",
      "      url: \"https://github.com/microsoft/fluentui-system-icons.git\",",
      "      revision: \"21d5d02f724be2aaf586564775fff73a18a76eb6\"",
      "    ),",
      "  ],",
      "  targets: [",
      "    .target(",
      "      name: \"DemoUI\",",
      "      dependencies: [.product(name: \"FluentIcons\", package: \"fluentui-system-icons\")],",
      "      path: \"Sources/DemoUI\"",
      "    ),",
      "  ]",
      ")",
    ].joined(separator: "\r\n")

    let inspection = PackageDependencyAdapter.InspectionResult(targets: [
      .init(
        name: "DemoUI",
        relativePath: "Sources/DemoUI",
        importedCrossSwiftModules: ["SwiftUI"],
        undeclaredAssetCatalogs: [],
        largeAssetCatalogs: [],
        hasObjCAttributes: false
      )
    ])
    let adaptedIcons = URL(fileURLWithPath: "/tmp/AdaptedPackages/fluentui-system-icons")
    let patched = PackageDependencyAdapter.patchManifest(
      manifest,
      inspection: inspection,
      crossSwiftRoot: URL(fileURLWithPath: "/tmp/crossswift"),
      adaptedRemoteOverrides: ["fluentui-system-icons": adaptedIcons]
    )

    XCTAssertTrue(patched.contains(".package(path: \"/tmp/AdaptedPackages/fluentui-system-icons\")"))
    XCTAssertFalse(patched.contains("https://github.com/microsoft/fluentui-system-icons.git"))
    XCTAssertTrue(patched.contains("https://example.com/ignored.git"))
  }

  func testAssetAndIconCompilerPreservesLprojSubdirectories() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("CrossXcodeBuildLproj-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }

    let enDir = tmp.appendingPathComponent("App/en.lproj")
    let zhDir = tmp.appendingPathComponent("App/zh-Hans.lproj")
    try fm.createDirectory(at: enDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: zhDir, withIntermediateDirectories: true)

    let enStrings = enDir.appendingPathComponent("Localizable.strings")
    let zhStrings = zhDir.appendingPathComponent("Localizable.strings")
    try "\"app.name\" = \"DazzCal\";\n".write(to: enStrings, atomically: true, encoding: .utf8)
    try "\"app.name\" = \"正好日历\";\n".write(to: zhStrings, atomically: true, encoding: .utf8)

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
      importedModules: []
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
      inferredCrossSwiftModules: [],
      skippedDarwinOnlyProducts: []
    )

    let staging = tmp.appendingPathComponent("Staging")
    let compiled = try AssetAndIconCompiler().compile(project: project, stagingRoot: staging)

    let stagedEn = compiled.resourcesDirectory.appendingPathComponent("en.lproj/Localizable.strings")
    let stagedZh = compiled.resourcesDirectory.appendingPathComponent("zh-Hans.lproj/Localizable.strings")
    XCTAssertTrue(fm.fileExists(atPath: stagedEn.path))
    XCTAssertTrue(fm.fileExists(atPath: stagedZh.path))
    XCTAssertEqual(try String(contentsOf: stagedEn, encoding: .utf8), "\"app.name\" = \"DazzCal\";\n")
    XCTAssertEqual(try String(contentsOf: stagedZh, encoding: .utf8), "\"app.name\" = \"正好日历\";\n")
    XCTAssertFalse(fm.fileExists(atPath: compiled.resourcesDirectory.appendingPathComponent("Localizable.strings").path))
  }

  func testHarmonyAppHostUsesFormalSwiftUIHarmonyAndConfiguresResources() {
    let generated = HarmonyBuilder.renderHarmonyAppHostSwift(appTypeName: "DemoApp")
    XCTAssertTrue(generated.contains("import CrossSwiftUI"))
    XCTAssertFalse(generated.contains("import CrossSwiftUIHarmony"))
    XCTAssertTrue(generated.contains("swift_configure_resources"))
    XCTAssertTrue(generated.contains("HarmonyHost.configureResources"))
    XCTAssertTrue(generated.contains("swift_set_color_scheme"))
    XCTAssertTrue(generated.contains("usesExternalFrameDriver = true"))
    XCTAssertTrue(generated.contains("HarmonyHost.dispatchInput(event, payload: payload, id: nodeID, renderer: renderer)"))
    XCTAssertTrue(generated.contains("case 18:"))
  }

  func testHarmonyStageProjectUsesFormalArkTSTemplateAndConfigurableSettings() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("CrossXcodeBuildHarmonyStage-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }

    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    let destDir = tmp.appendingPathComponent("staged")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

    let target = ResolvedTarget(
      name: "SampleApp",
      productName: "SampleApp",
      executableName: "SampleApp",
      bundleIdentifier: "dev.example.sample",
      marketingVersion: "1.0.0",
      buildVersion: "7",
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
      otherResources: [],
      buildSettings: [
        "PRODUCT_NAME": "SampleApp",
        "HARMONY_SDK_VERSION": "20.0.0",
        "HARMONY_ABIS": "arm64-v8a, x86_64",
      ],
      importedModules: []
    )
    let project = ResolvedXcodeProject(
      projectURL: tmp.appendingPathComponent("SampleApp.xcodeproj"),
      projectRootURL: tmp,
      projectName: "SampleApp",
      configuration: .release,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: [],
      skippedDarwinOnlyProducts: []
    )
    let artifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("SampleApp.o"),
      internalObjectNames: ["FluentIcons.o"],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: tmp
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
    let hapURL = try HarmonyBuilder.stageProject(
      project: project,
      harmonyArtifacts: artifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: destDir,
      quiet: true,
      assembleHAP: false
    )
    XCTAssertNil(hapURL)

    let appManifest = try String(contentsOf: destDir.appendingPathComponent("AppScope/app.json5"), encoding: .utf8)
    XCTAssertTrue(appManifest.contains("\"bundleName\": \"\(project.mainTarget.bundleIdentifier)\""))
    XCTAssertTrue(appManifest.contains("\"vendor\": \"CrossSwift\""))

    let buildProfile = try String(contentsOf: destDir.appendingPathComponent("build-profile.json5"), encoding: .utf8)
    XCTAssertTrue(buildProfile.contains("\"targetSdkVersion\": \"20.0.0\""))

    let entryProfile = try String(contentsOf: destDir.appendingPathComponent("entry/build-profile.json5"), encoding: .utf8)
    XCTAssertTrue(entryProfile.contains("\"arm64-v8a\", \"x86_64\""))

    let cmake = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/CMakeLists.txt"), encoding: .utf8)
    XCTAssertTrue(cmake.contains("CrossSwiftUI.o"))
    XCTAssertFalse(cmake.contains("CrossSwiftUIHarmony.o"))
    XCTAssertTrue(cmake.contains("FluentIcons.o"))

    let indexEts = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/ets/pages/Index.ets"), encoding: .utf8)
    XCTAssertTrue(indexEts.contains("libsampleapp.so"))
    XCTAssertFalse(indexEts.contains("uiStyle"))
    XCTAssertFalse(indexEts.contains("SHOW_STYLE_SWITCHER"))
    XCTAssertFalse(indexEts.contains("{{INITIAL_UI_STYLE}}"))
    XCTAssertFalse(indexEts.contains("{{SHOW_STYLE_SWITCHER}}"))
    XCTAssertTrue(indexEts.contains("nativeApp.setColorScheme"))
    XCTAssertTrue(indexEts.contains("displaySync"))
    XCTAssertTrue(indexEts.contains("applyEnvelope"))
    XCTAssertTrue(indexEts.contains("hydrateGalleryNode"))
    XCTAssertFalse(indexEts.contains("{{NATIVE_LIB_NAME}}"))

    let abilityEts = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/ets/entryability/EntryAbility.ets"), encoding: .utf8)
    XCTAssertTrue(abilityEts.contains("nativeApp.configureResources"))
    XCTAssertTrue(abilityEts.contains("onConfigurationUpdate"))
  }

  func testHarmonyDesktopShimsHostRenderingAndCMakeStaging() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("CrossXcodeBuildHarmonyDesktop-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }

    let runtimeSrc = tmp.appendingPathComponent("runtimeSrc")
    let resSrc = tmp.appendingPathComponent("resSrc")
    let destDir = tmp.appendingPathComponent("staged")
    try fm.createDirectory(at: runtimeSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: resSrc, withIntermediateDirectories: true)
    try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

    let hostSwift = HarmonyBuilder.renderHarmonyAppHostSwift(
      appTypeName: "CustomLauncher",
      usesDesktopShims: true
    )
    XCTAssertFalse(hostSwift.contains("extension App {"))
    XCTAssertTrue(hostSwift.contains("HarmonyHost.setMountHandler"))
    XCTAssertTrue(hostSwift.contains("swift_mount_surface"))
    XCTAssertTrue(hostSwift.contains("HarmonyHost.keyEventHandler"))
    XCTAssertTrue(hostSwift.contains("HarmonyHost.dispatchInput("))
    XCTAssertTrue(hostSwift.contains("CustomLauncher.main()"))

    let target = ResolvedTarget(
      name: "DesktopApp",
      productName: "DesktopApp",
      executableName: "DesktopApp",
      bundleIdentifier: "dev.example.desktop",
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "6.0",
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
      otherResources: [],
      buildSettings: ["PRODUCT_NAME": "DesktopApp"],
      importedModules: ["SwiftUI", "AppKit", "SQLite3"]
    )
    let project = ResolvedXcodeProject(
      projectURL: tmp.appendingPathComponent("DesktopApp.xcodeproj"),
      projectRootURL: tmp,
      projectName: "DesktopApp",
      configuration: .release,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: ["SwiftUI", "AppKit", "SQLite3"],
      skippedDarwinOnlyProducts: []
    )
    XCTAssertTrue(HarmonyBuilder.usesDesktopShims(project: project))

    let artifacts = HarmonyBuildArtifacts(
      runtimeDirectory: runtimeSrc,
      appObjectURL: runtimeSrc.appendingPathComponent("DesktopApp.o"),
      internalObjectNames: ["CrossFoundation.o", "CrossAppKit.o", "AppKit.o", "CrossSwiftUI.o"],
      staticLinuxSDKURL: tmp,
      nativeAPISwiftRoot: tmp,
      usesDesktopShims: true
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
    let hapURL = try HarmonyBuilder.stageProject(
      project: project,
      harmonyArtifacts: artifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: destDir,
      quiet: true,
      assembleHAP: false
    )
    XCTAssertNil(hapURL)

    let cmake = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/CMakeLists.txt"), encoding: .utf8)
    XCTAssertTrue(cmake.contains("LANGUAGES C CXX"))
    XCTAssertTrue(cmake.contains("cshims/Carbon/Carbon.c"))
    XCTAssertTrue(cmake.contains("cshims/SQLite3/SQLite3.c"))
    XCTAssertTrue(cmake.contains("libFoundationNetworking.a"))
    XCTAssertTrue(fm.fileExists(atPath: destDir.appendingPathComponent("entry/src/main/cpp/cshims/SQLite3/SQLite3.c").path))
    let appHostCpp = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/cpp/app_host.cpp"), encoding: .utf8)
    XCTAssertTrue(appHostCpp.contains("harmony_offscreen_create"))
    XCTAssertTrue(appHostCpp.contains("harmony_offscreen_path"))
    XCTAssertTrue(appHostCpp.contains("harmony_offscreen_finish_png"))
    XCTAssertTrue(appHostCpp.contains("harmony_free_bytes"))
    let moduleJson = try String(contentsOf: destDir.appendingPathComponent("entry/src/main/module.json5"), encoding: .utf8)
    XCTAssertTrue(moduleJson.contains("\"deviceTypes\": [\"2in1\"]"))
    XCTAssertTrue(moduleJson.contains("ohos.permission.SET_WINDOW_TRANSPARENT"))
    XCTAssertTrue(moduleJson.contains("\"launchType\": \"singleton\""))
    XCTAssertTrue(appHostCpp.contains("attachFloatingWindow"))
    XCTAssertFalse(fm.fileExists(atPath: destDir.appendingPathComponent("entry/src/main/ets/pages/HostAnchor.ets").path))

    let accessoryTarget = ResolvedTarget(
      name: "AccessoryApp",
      productName: "AccessoryApp",
      executableName: "AccessoryApp",
      bundleIdentifier: "dev.example.accessory",
      marketingVersion: "1.0.0",
      buildVersion: "1",
      productType: "com.apple.product-type.application",
      swiftVersion: "6.0",
      defaultActorIsolation: nil,
      activeCompilationConditions: [],
      preprocessorDefinitions: [],
      infoPlistFile: nil,
      infoPlistKeys: ["LSUIElement": "YES"],
      copyright: nil,
      categoryType: nil,
      isAccessoryApp: true,
      generateAssetSymbols: false,
      appIconName: "AppIcon",
      swiftSources: [],
      cSources: [],
      assetCatalogs: [],
      stringCatalogs: [],
      otherResources: [],
      buildSettings: ["PRODUCT_NAME": "AccessoryApp"],
      importedModules: ["SwiftUI", "AppKit"]
    )
    let accessoryProject = ResolvedXcodeProject(
      projectURL: tmp.appendingPathComponent("AccessoryApp.xcodeproj"),
      projectRootURL: tmp,
      projectName: "AccessoryApp",
      configuration: .release,
      mainTarget: accessoryTarget,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: ["SwiftUI", "AppKit"],
      skippedDarwinOnlyProducts: []
    )
    let accessoryDest = tmp.appendingPathComponent("staged-accessory")
    try fm.createDirectory(at: accessoryDest, withIntermediateDirectories: true)
    let accessoryHapURL = try HarmonyBuilder.stageProject(
      project: accessoryProject,
      harmonyArtifacts: artifacts,
      compiledAssets: compiledAssets,
      crossSwiftRoot: repositoryRoot,
      destinationDir: accessoryDest,
      quiet: true,
      assembleHAP: false
    )
    XCTAssertNil(accessoryHapURL)
    XCTAssertTrue(fm.fileExists(atPath: accessoryDest.appendingPathComponent("entry/src/main/ets/pages/HostAnchor.ets").path))
    let accessoryPages = try String(contentsOf: accessoryDest.appendingPathComponent("entry/src/main/resources/base/profile/main_pages.json"), encoding: .utf8)
    XCTAssertTrue(accessoryPages.contains("pages/HostAnchor"))
    let accessoryEntry = try String(contentsOf: accessoryDest.appendingPathComponent("entry/src/main/ets/entryability/EntryAbility.ets"), encoding: .utf8)
    XCTAssertTrue(accessoryEntry.contains("CrossSwiftFloating"))
    XCTAssertTrue(accessoryEntry.contains("attachFloatingWindow"))
    XCTAssertTrue(accessoryEntry.contains("HarmonyWindowHost"))
    XCTAssertTrue(accessoryEntry.contains("registerWindowHost"))
    XCTAssertTrue(accessoryEntry.contains("attachSurfaceWindow"))
    let accessoryAppHost = try String(contentsOf: accessoryDest.appendingPathComponent("entry/src/main/cpp/app_host.cpp"), encoding: .utf8)
    XCTAssertTrue(accessoryAppHost.contains("harmony_host_open_window"))
    XCTAssertTrue(accessoryAppHost.contains("swift_harmony_window_attached"))
    XCTAssertTrue(accessoryAppHost.contains("mountSurface"))
    let accessoryIndex = try String(contentsOf: accessoryDest.appendingPathComponent("entry/src/main/ets/pages/Index.ets"), encoding: .utf8)
    XCTAssertTrue(accessoryIndex.contains("crossSwiftSurfaceId"))
    XCTAssertTrue(accessoryIndex.contains("nativeApp.mountSurface"))
    XCTAssertTrue(accessoryIndex.contains("nativeApp.surfaceEvent"))
    XCTAssertTrue(accessoryIndex.contains("windowCornerRadius"))
  }

  func testLoadsUIKitDemoProjectAndGeneratesUIKitAssetSymbolsAndMainAttribute() throws {
    let uikitDemoProject = repositoryRoot.appendingPathComponent("Examples/UIKitDemo/UIKitDemo.xcodeproj")
    let loader = XcodeProjectLoader()
    let resolved = try loader.load(from: uikitDemoProject, configuration: .debug)

    XCTAssertEqual(resolved.mainTarget.name, "UIKitDemo")
    XCTAssertEqual(resolved.mainTarget.bundleIdentifier, "dev.crossswift.examples.uikitdemo")
    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("UIKit"))
    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("QuartzCore"))
    XCTAssertTrue(resolved.inferredCrossSwiftModules.contains("SwiftUI"))

    let fm = FileManager.default
    let staging = fm.temporaryDirectory.appendingPathComponent("CrossXcodeBuildUIKitAssets-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: staging) }

    let compiled = try AssetAndIconCompiler().compile(project: resolved, stagingRoot: staging)
    let symbolsURL = try XCTUnwrap(compiled.generatedSymbolsSwiftURL)
    let symbolsSwift = try String(contentsOf: symbolsURL, encoding: .utf8)
    XCTAssertTrue(symbolsSwift.contains("static let brandTint = ColorResource("))
    XCTAssertTrue(symbolsSwift.contains("static let studioBadge = ImageResource("))
    XCTAssertTrue(symbolsSwift.contains("#if canImport(UIKit)"))
    XCTAssertTrue(symbolsSwift.contains("extension UIColor"))
    XCTAssertTrue(symbolsSwift.contains("extension UIImage"))

    let legacyAppDelegate = """
    import UIKit
    @UIApplicationMain
    class LegacyAppDelegate: UIResponder, UIApplicationDelegate {}
    """
    let preprocessed = SwiftPMBackend.preprocessSwiftSourceForCrossPlatform(legacyAppDelegate)
    XCTAssertTrue(preprocessed.contains("@main"))
    XCTAssertFalse(preprocessed.contains("@UIApplicationMain"))
  }

  func testProcessRunnerStreamsOutputIncrementallyWithLogFile() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossxcodebuild-stream-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let logURL = tmp.appendingPathComponent("logs/swift-build.log")

    final class Recorder: @unchecked Sendable {
      let lock = NSLock()
      var step1Time: Date?
      var step3Time: Date?
      var logHadStep1WhenStreamed = false
      var sawStdout = false
      var sawStderr = false
    }
    let recorder = Recorder()

    #if os(Windows)
      let exe = URL(fileURLWithPath: ProcessRunner.environmentValue("ComSpec") ?? "C:\\Windows\\System32\\cmd.exe")
      let args = ["/c", "echo step-1 & ping -n 2 127.0.0.1 >nul & echo step-2 1>&2 & echo step-3"]
    #else
      let exe = URL(fileURLWithPath: "/bin/sh")
      let args = ["-c", "echo step-1; sleep 0.4; echo step-2 >&2; sleep 0.2; echo step-3"]
    #endif

    let result = try ProcessRunner.run(
      executable: exe,
      arguments: args,
      logFile: logURL,
      echoOutput: false
    ) { chunk, isStderr in
      let text = String(decoding: chunk, as: UTF8.self)
      let now = Date()
      recorder.lock.lock()
      defer { recorder.lock.unlock() }
      if !isStderr && text.contains("step-1") && recorder.step1Time == nil {
        recorder.step1Time = now
        recorder.sawStdout = true
        if let onDisk = try? String(contentsOf: logURL, encoding: .utf8), onDisk.contains("step-1") {
          recorder.logHadStep1WhenStreamed = true
        }
      }
      if isStderr && text.contains("step-2") {
        recorder.sawStderr = true
      }
      if !isStderr && text.contains("step-3") && recorder.step3Time == nil {
        recorder.step3Time = now
      }
    }

    XCTAssertEqual(result.exitCode, 0)
    XCTAssertEqual(result.stderr, "")
    XCTAssertTrue(result.stdout.contains("step-1"))
    XCTAssertTrue(result.stdout.contains("step-2"))
    XCTAssertTrue(result.stdout.contains("step-3"))

    let persistedLog = try String(contentsOf: logURL, encoding: .utf8)
    XCTAssertTrue(persistedLog.contains("step-1"))
    XCTAssertTrue(persistedLog.contains("step-2"))
    XCTAssertTrue(persistedLog.contains("step-3"))

    XCTAssertTrue(recorder.sawStdout)
    XCTAssertTrue(recorder.sawStderr)
    XCTAssertTrue(recorder.logHadStep1WhenStreamed)
    let t1 = try XCTUnwrap(recorder.step1Time)
    let t3 = try XCTUnwrap(recorder.step3Time)
    XCTAssertGreaterThan(
      t3.timeIntervalSince(t1),
      0.2,
      "Expected step-1 to stream before step-3 rather than buffering until process exit"
    )
  }

  func testProcessRunnerSeparatesStdoutAndStderrWithoutLogFile() throws {
    final class StreamFlags: @unchecked Sendable {
      let lock = NSLock()
      var stdoutText = ""
      var stderrText = ""
    }
    let flags = StreamFlags()

    #if os(Windows)
      let exe = URL(fileURLWithPath: ProcessRunner.environmentValue("ComSpec") ?? "C:\\Windows\\System32\\cmd.exe")
      let args = ["/c", "echo out-line & echo err-line 1>&2"]
    #else
      let exe = URL(fileURLWithPath: "/bin/sh")
      let args = ["-c", "echo out-line; echo err-line >&2"]
    #endif

    let result = try ProcessRunner.run(
      executable: exe,
      arguments: args,
      echoOutput: false
    ) { chunk, isStderr in
      let text = String(decoding: chunk, as: UTF8.self)
      flags.lock.lock()
      if isStderr {
        flags.stderrText += text
      } else {
        flags.stdoutText += text
      }
      flags.lock.unlock()
    }

    XCTAssertEqual(result.exitCode, 0)
    XCTAssertTrue(result.stdout.contains("out-line"))
    XCTAssertFalse(result.stdout.contains("err-line"))
    XCTAssertTrue(result.stderr.contains("err-line"))
    XCTAssertFalse(result.stderr.contains("out-line"))
    XCTAssertTrue(flags.stdoutText.contains("out-line"))
    XCTAssertTrue(flags.stderrText.contains("err-line"))
  }

  #if !os(Windows)
  func testProcessRunnerDoesNotHangWhenDetachedGrandchildHoldsPipeOpen() throws {
    let start = Date()
    #if os(Linux)
      // swift-corelibs-foundation's Process detects child exit via an inherited
      // non-CLOEXEC socketpair FD (> 2). Close extra FDs in the grandchild so
      // it holds only stdout/stderr open and isolates ProcessRunner's pipe drain.
      let command =
        "echo done-now; (for f in /proc/self/fd/*; do n=${f##*/}; case $n in [0-2]) ;; [0-9]*) eval \"exec ${n}>&-\" 2>/dev/null || true ;; esac; done; sleep 5) &"
    #else
      let command = "echo done-now; (sleep 5) &"
    #endif
    let result = try ProcessRunner.runImpl(
      executable: URL(fileURLWithPath: "/bin/sh"),
      arguments: ["-c", command],
      echoOutput: false,
      postExitIdleTimeout: 0.3
    )
    let elapsed = Date().timeIntervalSince(start)
    XCTAssertEqual(result.exitCode, 0)
    XCTAssertTrue(result.stdout.contains("done-now"))
    XCTAssertLessThan(
      elapsed,
      2.5,
      "ProcessRunner should not block waiting for a detached grandchild holding stdout open"
    )
  }
  #endif

  func testXCProjParserHandlesTrailingCommasCommentsAndEscapes() throws {
    let source = "\u{FEFF}" + """
    // Xcode 27 relaxed JSON
    {
      "default-configuration": "Release",
      /* block comment */
      "configurations": [
        "Debug",
        "Release",
      ],
      "nested": {
        "escaped": "line1\\n\\"quoted\\"\\u0020\\uD83D\\uDE80",
        "flag": false,
        "count": 42,
        "ratio": -3.5,
        "empty": null,
      },
    }
    """
    let parsed = try XCProjParser.parse(data: Data(source.utf8))
    let root = try XCTUnwrap(parsed as? [String: Any])
    XCTAssertEqual(root["default-configuration"] as? String, "Release")
    XCTAssertEqual(root["configurations"] as? [String], ["Debug", "Release"])

    let nested = try XCTUnwrap(root["nested"] as? [String: Any])
    XCTAssertEqual(nested["escaped"] as? String, "line1\n\"quoted\" 🚀")
    XCTAssertEqual(nested["flag"] as? Bool, false)
    XCTAssertEqual(nested["count"] as? Int, 42)
    XCTAssertEqual(nested["ratio"] as? Double, -3.5)
    XCTAssertTrue(nested["empty"] is NSNull)
  }

  func testXCProjLoaderHandlesFolderMembershipConditionalSettingsLocalPackagesAndTransitiveProducts() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory
      .appendingPathComponent("crossswift-xcproj-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // Create a local SwiftPM package that depends on a transitive remote icon package.
    let uiPkgDir = tmp.appendingPathComponent("LocalUI")
    try fm.createDirectory(at: uiPkgDir.appendingPathComponent("Sources/LocalUI"), withIntermediateDirectories: true)
    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "LocalUI",
      products: [.library(name: "LocalUI", targets: ["LocalUI"])],
      dependencies: [
        // Commented-out package should be ignored:
        // .package(url: "https://github.com/example/ignored.git", from: "1.0.0"),
        .package(
          url: "https://github.com/example/icon-pack.git",
          revision: "abcdef0123456789"
        ),
      ],
      targets: [
        .target(
          name: "LocalUI",
          dependencies: [
            .product(name: "IconPack", package: "icon-pack"),
          ]
        ),
      ]
    )
    """.write(to: uiPkgDir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "import SwiftUI\npublic struct LocalButton: View { public var body: some View { Text(\"OK\") } }\n"
      .write(to: uiPkgDir.appendingPathComponent("Sources/LocalUI/LocalButton.swift"), atomically: true, encoding: .utf8)

    // Create synchronized app folder + nested assets + sibling subfolder + excluded file + regular group file + internal framework folder.
    let appDir = tmp.appendingPathComponent("MyApp")
    let assetsDir = appDir.appendingPathComponent("Assets.xcassets")
    let nestedAppDir = appDir.appendingPathComponent("App")
    let extraDir = tmp.appendingPathComponent("SharedFiles")
    let kitDir = tmp.appendingPathComponent("AppCore")
    try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: nestedAppDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: extraDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: kitDir, withIntermediateDirectories: true)

    try """
    import SwiftUI
    import AppKit
    import LocalUI
    import IconPack
    import AppCore

    @main
    struct MyAppMain: App {
      var body: some Scene {
        WindowGroup("MyApp") { LocalButton() }
      }
    }
    """.write(to: nestedAppDir.appendingPathComponent("MyApp.swift"), atomically: true, encoding: .utf8)
    try "// excluded file\n".write(to: appDir.appendingPathComponent("Excluded.swift"), atomically: true, encoding: .utf8)
    try "{\"info\":{\"author\":\"xcode\",\"version\":1}}".write(
      to: assetsDir.appendingPathComponent("Contents.json"),
      atomically: true,
      encoding: .utf8
    )
    try "import Foundation\npublic let extraHelper = 1\n".write(
      to: extraDir.appendingPathComponent("ExtraHelper.swift"),
      atomically: true,
      encoding: .utf8
    )
    try "import Foundation\npublic struct CoreModel {}\n".write(
      to: kitDir.appendingPathComponent("CoreModel.swift"),
      atomically: true,
      encoding: .utf8
    )

    let projDir = tmp.appendingPathComponent("MyApp.xcodeproj")
    let swiftpmDir = projDir.appendingPathComponent("project.xcworkspace/xcshareddata/swiftpm")
    try fm.createDirectory(at: swiftpmDir, withIntermediateDirectories: true)
    try """
    {
      "pins": [
        {
          "identity": "icon-pack",
          "kind": "remoteSourceControl",
          "location": "https://github.com/example/icon-pack.git",
          "state": { "revision": "abcdef0123456789" }
        }
      ],
      "version": 3
    }
    """.write(to: swiftpmDir.appendingPathComponent("Package.resolved"), atomically: true, encoding: .utf8)

    try """
    {
      "default-configuration": "Release",
      "configurations": [
        "Debug",
        "Release",
      ],
      "packages": [
        {
          "kind": "local",
          "path": "LocalUI",
        },
      ],
      "files": [
        {
          "kind": "folder",
          "path": "MyApp",
          "target-membership": [ "MyApp" ],
          "exceptions": [
            { "target": "MyApp", "membership-exceptions": [ "Excluded.swift" ] },
          ],
        },
        {
          "kind": "folder",
          "path": "AppCore",
          "target-membership": [ "AppCore" ],
        },
        {
          "kind": "group",
          "name": "Shared",
          "path": "SharedFiles",
          "children": [
            { "path": "ExtraHelper.swift", "target-membership": [ "MyApp" ] },
          ],
        },
        {
          "kind": "group",
          "name": "Products",
          "children": [
            { "path": "<PRODUCTS>/MyApp.app", "id": "APP01", "type": "wrapper.application", "index": false },
          ],
        },
      ],
      "targets": [
        {
          "name": "AppCore",
          "id": "CORE01",
          "product-type": "framework",
          "build-settings": {
            "SWIFT_VERSION": "5.0",
          },
        },
        {
          "name": "MyApp",
          "id": "TARGET01",
          "product": "Products/MyApp.app",
          "product-type": "application",
          "dependencies": [ "AppCore" ],
          "build-phases": [
            "compile-sources",
            "frameworks",
            "resources",
          ],
          "package-product-members": [
            {
              "package": "LocalUI",
              "product-name": "LocalUI",
              "build-phase": { "build-phase": "frameworks" },
            },
          ],
          "build-settings": {
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
            "CURRENT_PROJECT_VERSION": "7",
            "INFOPLIST_KEY_NSHumanReadableCopyright": "Copyright Example",
            "MARKETING_VERSION": "2.1",
            "PRODUCT_BUNDLE_IDENTIFIER": "io.example.myapp",
            "PRODUCT_NAME": "$(TARGET_NAME)",
            "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
            "SWIFT_VERSION": "5.0",
          },
        },
      ],
      "build-settings": {
        "ENABLE_NS_ASSERTIONS[config=Release]": "NO",
        "GCC_PREPROCESSOR_DEFINITIONS[config=Debug]": [
          "DEBUG=1",
          "$(inherited)",
        ],
        "SDKROOT": "macosx",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "BASE_FLAG",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS[config=Debug]": "DEBUG $(inherited)",
        "SWIFT_COMPILATION_MODE[config=Release]": "wholemodule",
      },
    }
    """.write(to: projDir.appendingPathComponent("project.xcproj"), atomically: true, encoding: .utf8)

    let loader = XcodeProjectLoader()
    let metadata = try loader.inspectMetadata(from: projDir)
    XCTAssertEqual(metadata.name, "MyApp")
    XCTAssertEqual(metadata.configurations, ["Debug", "Release"])
    XCTAssertEqual(metadata.defaultConfigurationName, "Release")
    XCTAssertEqual(metadata.targets, ["AppCore", "MyApp"])
    XCTAssertEqual(metadata.schemes, ["AppCore", "MyApp"])

    let debugProject = try loader.load(from: projDir, configuration: .debug)
    XCTAssertEqual(debugProject.mainTarget.name, "MyApp")
    XCTAssertEqual(debugProject.mainTarget.productName, "MyApp")
    XCTAssertEqual(debugProject.mainTarget.productType, "com.apple.product-type.application")
    XCTAssertEqual(debugProject.mainTarget.bundleIdentifier, "io.example.myapp")
    XCTAssertEqual(debugProject.mainTarget.marketingVersion, "2.1")
    XCTAssertEqual(debugProject.mainTarget.buildVersion, "7")
    XCTAssertEqual(debugProject.mainTarget.defaultActorIsolation, "MainActor")
    XCTAssertEqual(debugProject.mainTarget.copyright, "Copyright Example")
    XCTAssertEqual(debugProject.mainTarget.activeCompilationConditions, ["DEBUG", "BASE_FLAG"])
    XCTAssertEqual(debugProject.mainTarget.preprocessorDefinitions, ["DEBUG=1"])
    XCTAssertNil(debugProject.mainTarget.buildSettings["ENABLE_NS_ASSERTIONS"])

    let mainSwiftNames = Set(debugProject.mainTarget.swiftSources.map(\.lastPathComponent))
    XCTAssertEqual(mainSwiftNames, ["MyApp.swift", "ExtraHelper.swift"])
    XCTAssertFalse(mainSwiftNames.contains("Excluded.swift"))
    XCTAssertEqual(debugProject.mainTarget.assetCatalogs.map(\.lastPathComponent), ["Assets.xcassets"])
    XCTAssertEqual(debugProject.internalTargets.map(\.name), ["AppCore"])
    XCTAssertEqual(debugProject.internalTargets.first?.swiftSources.map(\.lastPathComponent), ["CoreModel.swift"])

    XCTAssertEqual(debugProject.localPackages.map(\.name), ["LocalUI"])
    XCTAssertEqual(debugProject.remotePackages.map(\.packageName), ["icon-pack"])
    XCTAssertEqual(debugProject.remotePackages.first?.pinnedRevision, "abcdef0123456789")
    XCTAssertEqual(
      Set(debugProject.productDependencies.map(\.productName)),
      Set(["LocalUI", "IconPack"])
    )
    XCTAssertTrue(debugProject.inferredCrossSwiftModules.contains("SwiftUI"))
    XCTAssertTrue(debugProject.inferredCrossSwiftModules.contains("AppKit"))

    // Verify Release configuration drops [config=Debug] settings and keeps [config=Release].
    let releaseProject = try loader.load(from: projDir, configuration: .release)
    XCTAssertEqual(releaseProject.mainTarget.activeCompilationConditions, ["BASE_FLAG"])
    XCTAssertEqual(releaseProject.mainTarget.preprocessorDefinitions, [])
    XCTAssertEqual(releaseProject.mainTarget.buildSettings["ENABLE_NS_ASSERTIONS"], "NO")
    XCTAssertEqual(releaseProject.mainTarget.buildSettings["SWIFT_COMPILATION_MODE"], "wholemodule")

    // Verify generated SwiftPM manifest wires both LocalUI and transitive IconPack cleanly.
    let synthesizer = SwiftPMBackend()
    let nativeAPIRoot = repositoryRoot
      .deletingLastPathComponent()
      .appendingPathComponent("nativeapi/bindings/swift")
    let manifest = synthesizer.generatePackageManifest(
      project: releaseProject,
      platform: .windows,
      configuration: .release,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nativeAPIRoot,
      compiledResourceURL: nil
    )
    XCTAssertTrue(manifest.contains(".package(path: \"\(uiPkgDir.path)\")"))
    XCTAssertTrue(manifest.contains(".package(url: \"https://github.com/example/icon-pack.git\", revision: \"abcdef0123456789\")"))
    XCTAssertTrue(manifest.contains(".product(name: \"LocalUI\", package: \"localui\")"))
    XCTAssertTrue(manifest.contains(".product(name: \"IconPack\", package: \"icon-pack\")"))
    XCTAssertTrue(manifest.contains("-default-isolation"))
  }

  func testDirectoryWalkerSkipDescendantsPreservesSiblingSubtrees() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("dirwalker-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }

    let assetsDir = tmp.appendingPathComponent("A_Assets.xcassets/Icon.imageset")
    let sourcesDir = tmp.appendingPathComponent("B_Sources/Nested")
    try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: sourcesDir, withIntermediateDirectories: true)
    try "ignored".write(to: assetsDir.appendingPathComponent("Ignored.swift"), atomically: true, encoding: .utf8)
    try "kept".write(to: sourcesDir.appendingPathComponent("Kept.swift"), atomically: true, encoding: .utf8)

    let found = DirectoryWalker.collectFiles(
      under: tmp,
      withExtension: "swift",
      skippingDirectoryExtensions: ["xcassets"]
    )
    XCTAssertEqual(found.map(\.lastPathComponent), ["Kept.swift"])
  }

  func testCodegenEscapingAndSwiftSourceUtilities() {
    XCTAssertEqual(
      CodegenEscaping.json("line1\nline2\t\"quoted\"\\end\r"),
      #"line1\nline2\t\"quoted\"\\end\r"#
    )
    XCTAssertEqual(CodegenEscaping.xml("A & <B> \"C\" 'D'"), "A &amp; &lt;B&gt; &quot;C&quot; &apos;D&apos;")
    XCTAssertEqual(CodegenEscaping.singleQuoted("a'b\\c"), #"a\'b\\c"#)

    let source = """
    let url = "https://example.com /* not a comment */"
    /* outer /* nested */ comment */
    // line comment
    let ok = true
    """
    let stripped = SwiftSourceUtilities.stripCommentsPreservingStrings(source)
    XCTAssertTrue(stripped.contains("\"https://example.com /* not a comment */\""))
    XCTAssertFalse(stripped.contains("nested"))
    XCTAssertFalse(stripped.contains("line comment"))
    XCTAssertTrue(stripped.contains("let ok = true"))

    let expr = #"func f() { let s = "}"; return { 1 }() }"#
    let openIdx = expr.utf16.distance(from: expr.utf16.startIndex, to: expr.firstIndex(of: "{")!)
    let closeIdx = SwiftSourceUtilities.findMatchingDelimiter(in: expr, openIndex: openIdx, open: "{", close: "}")
    XCTAssertEqual(closeIdx, expr.utf16.count - 1)
  }

  func testPrunedLargeAssetCatalogRestagesWhenAdaptedImagesetIsEmptied() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-pruned-intact-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }

    let upstream = tmp.appendingPathComponent("LargeIcons")
    let classesDir = upstream.appendingPathComponent("Sources/LargeIcons")
    let catalogDir = classesDir.appendingPathComponent("IconAssets.xcassets")
    try fm.createDirectory(at: catalogDir, withIntermediateDirectories: true)

    try """
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(
      name: "LargeIcons",
      products: [.library(name: "LargeIcons", targets: ["LargeIcons"])],
      targets: [.target(name: "LargeIcons")]
    )
    """.write(to: upstream.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)

    try """
    import SwiftUI
    public enum LargeIcon: String {
      case search = "ic_search_16"
    }
    """.write(to: classesDir.appendingPathComponent("LargeIcon.swift"), atomically: true, encoding: .utf8)

    // Populate > 200 imagesets so `inspect` classifies the catalog as large.
    for idx in 0..<205 {
      let name = idx == 0 ? "ic_search_16" : "ic_unused_\(idx)"
      let setDir = catalogDir.appendingPathComponent("\(name).imageset")
      try fm.createDirectory(at: setDir, withIntermediateDirectories: true)
      if idx == 0 {
        try "<svg/>".write(to: setDir.appendingPathComponent("\(name).svg"), atomically: true, encoding: .utf8)
      }
    }

    let refs = PackageDependencyAdapter.ConsumerReferences(memberIdentifiers: ["search"])
    let adaptedDir = tmp.appendingPathComponent("adapted")
    let firstURL = try XCTUnwrap(
      PackageDependencyAdapter.adaptCheckoutIfNeeded(
        sourceRoot: upstream,
        outputDirectory: adaptedDir,
        crossSwiftRoot: repositoryRoot,
        consumerReferences: refs
      )
    )
    let stagedSVG = firstURL
      .appendingPathComponent("Sources/LargeIcons/IconAssets.xcassets/ic_search_16.imageset/ic_search_16.svg")
    XCTAssertTrue(fm.fileExists(atPath: stagedSVG.path))

    // Simulate OS temp cleanup emptying the staged .imageset while leaving the stamp intact.
    try fm.removeItem(at: stagedSVG)
    XCTAssertFalse(fm.fileExists(atPath: stagedSVG.path))

    _ = try PackageDependencyAdapter.adaptCheckoutIfNeeded(
      sourceRoot: upstream,
      outputDirectory: adaptedDir,
      crossSwiftRoot: repositoryRoot,
      consumerReferences: refs
    )
    XCTAssertTrue(fm.fileExists(atPath: stagedSVG.path))
  }

  func testShouldBundleLinuxLibraryIncludesExtraSearchDirectories() {
    let runtimeDir = URL(fileURLWithPath: "/workspace/app/.build/runtime/standalone")
    let siblingPath = "/workspace/app/.build/runtime/standalone-other/libother.so"
    let localRuntimePath = "/workspace/app/.build/runtime/standalone/libapp_runtime.so"

    XCTAssertTrue(
      ApplicationStager.shouldBundleLinuxLibrary(
        soname: "libapp_runtime.so",
        resolvedPath: localRuntimePath,
        extraSearchDirectories: [runtimeDir]
      )
    )
    XCTAssertFalse(
      ApplicationStager.shouldBundleLinuxLibrary(
        soname: "libother.so",
        resolvedPath: siblingPath,
        extraSearchDirectories: [runtimeDir]
      )
    )
    XCTAssertFalse(
      ApplicationStager.shouldBundleLinuxLibrary(
        soname: "libc.so.6",
        resolvedPath: "/lib/x86_64-linux-gnu/libc.so.6",
        extraSearchDirectories: [runtimeDir]
      )
    )
    XCTAssertTrue(
      ApplicationStager.shouldBundleLinuxLibrary(
        soname: "libswiftCore.so",
        resolvedPath: "/opt/swift/usr/lib/swift/linux/libswiftCore.so",
        extraSearchDirectories: []
      )
    )
  }

  func testDesktopModulePruningExcludesUnusedAppleShimsAndNativeAPIModules() throws {
    let exampleProject = repositoryRoot
      .appendingPathComponent("Examples/NotesApp/NotesApp.xcodeproj")
    let resolved = try XcodeProjectLoader().load(
      from: exampleProject,
      configuration: .debug,
      schemeName: "NotesApp"
    )

    let backend = SwiftPMBackend()
    let manifest = backend.generatePackageManifest(
      project: resolved,
      platform: .linux,
      configuration: .debug,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nil,
      compiledResourceURL: nil
    )

    // Plain SwiftUI desktop app must not link heavy unused AppleShims products.
    XCTAssertTrue(manifest.contains(".product(name: \"SwiftUI\""))
    XCTAssertFalse(manifest.contains(".product(name: \"JavaScriptCore\""))
    XCTAssertFalse(manifest.contains(".product(name: \"PDFKit\""))
    XCTAssertFalse(manifest.contains(".product(name: \"Security\""))
    XCTAssertFalse(manifest.contains(".product(name: \"SwiftData\""))

    let excludedLinux = SwiftPMBackend.inferredNativeAPIExcludeModules(for: resolved, platform: .linux)
    XCTAssertTrue(excludedLinux.contains("screen_recorder"))
    XCTAssertTrue(excludedLinux.contains("screen_capturer"))
    XCTAssertTrue(excludedLinux.contains("launch_at_login"))
    XCTAssertTrue(excludedLinux.contains("secure_storage"))
    // Core modules required by CrossSwiftUI / NativeAPI+Convenience must never be excluded.
    XCTAssertFalse(excludedLinux.contains("window_taskbar"))
    XCTAssertFalse(excludedLinux.contains("app_info"))
    XCTAssertFalse(excludedLinux.contains("device_info"))
    XCTAssertTrue(SwiftPMBackend.inferredNativeAPIExcludeModules(for: resolved, platform: .wasm).isEmpty)
  }

  func testCrossSwiftExcludeProductsAndPlatformOnlyImportsPruneDesktopShims() throws {
    let fm = FileManager.default
    let tmpDir = fm.temporaryDirectory.appendingPathComponent("crossswift-prune-\(UUID().uuidString)")
    try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmpDir) }

    let appSwift = tmpDir.appendingPathComponent("App.swift")
    let macOnlySwift = tmpDir.appendingPathComponent("MacOnly.macOS.swift")
    try "import SwiftUI\nimport Security\n".write(to: appSwift, atomically: true, encoding: .utf8)
    try "import JavaScriptCore\nimport PDFKit\nimport ServiceManagement\n".write(
      to: macOnlySwift,
      atomically: true,
      encoding: .utf8
    )

    func makeProject(buildSettings: [String: String]) -> ResolvedXcodeProject {
      let target = ResolvedTarget(
        name: "PruneDemo",
        productName: "PruneDemo",
        executableName: "PruneDemo",
        bundleIdentifier: "com.example.PruneDemo",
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
        swiftSources: [appSwift, macOnlySwift],
        cSources: [],
        assetCatalogs: [],
        stringCatalogs: [],
        otherResources: [],
        buildSettings: buildSettings,
        importedModules: ["SwiftUI", "Security", "JavaScriptCore", "PDFKit", "ServiceManagement"]
      )
      return ResolvedXcodeProject(
        projectURL: tmpDir.appendingPathComponent("PruneDemo.xcodeproj"),
        projectRootURL: tmpDir,
        projectName: "PruneDemo",
        configuration: .debug,
        mainTarget: target,
        internalTargets: [],
        remotePackages: [],
        localPackages: [],
        productDependencies: [],
        inferredCrossSwiftModules: ["SwiftUI", "Security", "JavaScriptCore", "PDFKit", "ServiceManagement"],
        skippedDarwinOnlyProducts: []
      )
    }

    let backend = SwiftPMBackend()

    // Case 1: Active Security stays; macOS-only JavaScriptCore/PDFKit/ServiceManagement are pruned.
    let activeProject = makeProject(buildSettings: [:])
    let activeManifest = backend.generatePackageManifest(
      project: activeProject,
      platform: .linux,
      configuration: .debug,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nil,
      compiledResourceURL: nil
    )
    XCTAssertTrue(activeManifest.contains(".product(name: \"SwiftUI\""))
    XCTAssertTrue(activeManifest.contains(".product(name: \"Security\""))
    XCTAssertFalse(activeManifest.contains(".product(name: \"JavaScriptCore\""))
    XCTAssertFalse(activeManifest.contains(".product(name: \"PDFKit\""))
    XCTAssertFalse(activeManifest.contains(".product(name: \"ServiceManagement\""))

    let activeExcluded = SwiftPMBackend.inferredNativeAPIExcludeModules(
      for: activeProject,
      platform: .linux
    )
    XCTAssertFalse(activeExcluded.contains("secure_storage"))
    XCTAssertTrue(activeExcluded.contains("launch_at_login"))
    XCTAssertTrue(activeExcluded.contains("screen_recorder"))

    // Additional imports from adapted external packages keep their required NativeAPI modules.
    let withPkgServiceMgmt = SwiftPMBackend.inferredNativeAPIExcludeModules(
      for: activeProject,
      platform: .windows,
      additionalImports: ["ServiceManagement"]
    )
    XCTAssertFalse(withPkgServiceMgmt.contains("launch_at_login"))
    let withPkgNativeAPI = SwiftPMBackend.inferredNativeAPIExcludeModules(
      for: activeProject,
      platform: .windows,
      additionalImports: ["NativeAPI"]
    )
    XCTAssertTrue(withPkgNativeAPI.isEmpty)

    // Case 2: CROSS_SWIFT_EXCLUDE_PRODUCTS explicitly prunes Security and its NativeAPI module.
    let excludedProject = makeProject(buildSettings: ["CROSS_SWIFT_EXCLUDE_PRODUCTS": "Security"])
    let excludedManifest = backend.generatePackageManifest(
      project: excludedProject,
      platform: .windows,
      configuration: .debug,
      consoleSubsystem: false,
      crossSwiftRoot: repositoryRoot,
      nativeAPISwiftRoot: nil,
      compiledResourceURL: nil
    )
    XCTAssertFalse(excludedManifest.contains(".product(name: \"Security\""))
    let excludedNative = SwiftPMBackend.inferredNativeAPIExcludeModules(
      for: excludedProject,
      platform: .windows
    )
    XCTAssertTrue(excludedNative.contains("secure_storage"))

    // Case 3: resolveNativeAPIModuleFilter precedence (env > buildSettings > inferred).
    XCTAssertNil(
      SwiftPMBackend.resolveNativeAPIModuleFilter(
        for: makeProject(buildSettings: ["NATIVEAPI_EXCLUDE_MODULES": "preferences"]),
        platform: .linux,
        environment: ["NATIVEAPI_EXCLUDE_MODULES": "screen_recorder"]
      )
    )
    XCTAssertNil(
      SwiftPMBackend.resolveNativeAPIModuleFilter(
        for: excludedProject,
        platform: .linux,
        environment: ["NATIVEAPI_INCLUDE_MODULES": "window,view"]
      )
    )
    let fromSettingExclude = SwiftPMBackend.resolveNativeAPIModuleFilter(
      for: makeProject(buildSettings: ["NATIVEAPI_EXCLUDE_MODULES": "preferences,protocol_handler"]),
      platform: .linux,
      environment: [:]
    )
    XCTAssertEqual(fromSettingExclude?.key, "NATIVEAPI_EXCLUDE_MODULES")
    XCTAssertEqual(fromSettingExclude?.value, "preferences,protocol_handler")

    let fromSettingInclude = SwiftPMBackend.resolveNativeAPIModuleFilter(
      for: makeProject(buildSettings: ["NATIVEAPI_INCLUDE_MODULES": "window,view"]),
      platform: .windows,
      environment: [:]
    )
    XCTAssertEqual(fromSettingInclude?.key, "NATIVEAPI_INCLUDE_MODULES")
    XCTAssertEqual(fromSettingInclude?.value, "window,view")

    let inferredFilter = SwiftPMBackend.resolveNativeAPIModuleFilter(
      for: excludedProject,
      platform: .linux,
      environment: [:]
    )
    XCTAssertEqual(inferredFilter?.key, "NATIVEAPI_EXCLUDE_MODULES")
    XCTAssertTrue(inferredFilter?.value.contains("screen_recorder") == true)
    XCTAssertTrue(inferredFilter?.value.contains("secure_storage") == true)
  }

  func testIconImageProcessorTrimsMacOSPaddingAndIgnoresDropShadow() throws {
    // 256x256 canvas with a macOS-style ~80.5% centered icon body (25px margin per side)
    // plus a soft drop shadow below the icon body (alpha 24, below threshold 48).
    let size = 256
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    let bodyMin = 25
    let bodyMax = 230
    for y in bodyMin...bodyMax {
      for x in bodyMin...bodyMax {
        let idx = (y * size + x) * 4
        pixels[idx] = 40
        pixels[idx + 1] = 120
        pixels[idx + 2] = 240
        pixels[idx + 3] = 255
      }
    }
    // Soft shadow halo below body (should be ignored by alpha threshold 48).
    for y in (bodyMax + 1)...(bodyMax + 12) {
      for x in (bodyMin + 4)...(bodyMax - 4) {
        let idx = (y * size + x) * 4
        pixels[idx] = 0
        pixels[idx + 1] = 0
        pixels[idx + 2] = 0
        pixels[idx + 3] = 24
      }
    }

    let sourcePNG = IconComposerRenderer.encodeUncompressedPNG(
      width: size, height: size, rgba: pixels)
    let decoded = try XCTUnwrap(IconImageProcessor.decodePNG(sourcePNG))
    XCTAssertEqual(decoded.width, size)
    XCTAssertEqual(decoded.height, size)

    let crop = try XCTUnwrap(IconImageProcessor.detectExcessPaddingCropRect(in: decoded))
    XCTAssertEqual(crop.size, Double(bodyMax - bodyMin + 1), accuracy: 0.5)
    XCTAssertEqual(crop.x, Double(bodyMin), accuracy: 0.5)
    XCTAssertEqual(crop.y, Double(bodyMin), accuracy: 0.5)

    let entry = ICOEncoder.PNGEntry(width: size, height: size, data: sourcePNG)
    let normalized = IconImageProcessor.normalizeSharedEntries([entry], trimPadding: true)

    XCTAssertEqual(normalized.windows.map(\.width), [16, 24, 32, 48, 64, 128, 256])
    XCTAssertEqual(normalized.linux.map(\.width), [16, 32, 48, 64, 128, 256])

    // Windows 32x32 should fill 100% of the canvas (0% inset).
    let win32 = try XCTUnwrap(normalized.windows.first(where: { $0.width == 32 }))
    let win32Img = try XCTUnwrap(IconImageProcessor.decodePNG(win32.data))
    let win32Bounds = try XCTUnwrap(IconImageProcessor.contentBounds(in: win32Img))
    XCTAssertEqual(win32Bounds.width, 32)
    XCTAssertEqual(win32Bounds.height, 32)

    // Windows 256x256 should fill ~96% of the canvas (2% inset per side -> ~5px margin).
    let win256 = try XCTUnwrap(normalized.windows.first(where: { $0.width == 256 }))
    let win256Img = try XCTUnwrap(IconImageProcessor.decodePNG(win256.data))
    let win256Bounds = try XCTUnwrap(IconImageProcessor.contentBounds(in: win256Img))
    XCTAssertGreaterThanOrEqual(win256Bounds.width, 244)
    XCTAssertLessThanOrEqual(win256Bounds.width, 248)

    // Linux 256x256 should fill ~92% of the canvas (4% inset per side -> ~10px margin).
    let linux256 = try XCTUnwrap(normalized.linux.first(where: { $0.width == 256 }))
    let linux256Img = try XCTUnwrap(IconImageProcessor.decodePNG(linux256.data))
    let linux256Bounds = try XCTUnwrap(IconImageProcessor.contentBounds(in: linux256Img))
    XCTAssertGreaterThanOrEqual(linux256Bounds.width, 234)
    XCTAssertLessThanOrEqual(linux256Bounds.width, 238)
    XCTAssertGreaterThan(win256Bounds.width, linux256Bounds.width)
  }

  func testIconImageProcessorPreservesFullBleedIconsAndSynthesizesMissingSizes() throws {
    // Full-bleed 512x512 icon (opaque edge-to-edge) should NOT be over-cropped,
    // and should still synthesize standard <=256 sizes for Windows ICO.
    let size = 512
    var pixels = [UInt8](repeating: 255, count: size * size * 4)
    for i in 0..<(size * size) {
      pixels[i * 4] = 220
      pixels[i * 4 + 1] = 80
      pixels[i * 4 + 2] = 60
      pixels[i * 4 + 3] = 255
    }
    let png512 = IconComposerRenderer.encodeUncompressedPNG(
      width: size, height: size, rgba: pixels)
    let decoded = try XCTUnwrap(IconImageProcessor.decodePNG(png512))
    XCTAssertNil(IconImageProcessor.detectExcessPaddingCropRect(in: decoded))

    let entry512 = ICOEncoder.PNGEntry(width: 512, height: 512, data: png512)
    let normalized = IconImageProcessor.normalizeSharedEntries([entry512], trimPadding: true)
    XCTAssertEqual(normalized.windows.map(\.width), [16, 24, 32, 48, 64, 128, 256])
    XCTAssertEqual(normalized.linux.map(\.width), [16, 32, 48, 64, 128, 256, 512])
    // Original 512px PNG is preserved verbatim for Linux when full-bleed.
    XCTAssertEqual(normalized.linux.first(where: { $0.width == 512 })?.data, png512)
    // Synthesized Windows 256px frame stays full-bleed (no added inset).
    let win256 = try XCTUnwrap(normalized.windows.first(where: { $0.width == 256 }))
    let win256Img = try XCTUnwrap(IconImageProcessor.decodePNG(win256.data))
    let win256Bounds = try XCTUnwrap(IconImageProcessor.contentBounds(in: win256Img))
    XCTAssertEqual(win256Bounds.width, 256)
    XCTAssertEqual(win256Bounds.height, 256)
  }

  func testIconImageProcessorDecodesCompressedRealWorldPNGs() throws {
    let iconURL = repositoryRoot.appendingPathComponent(
      "Examples/XcodeDemo/XcodeDemo/Assets.xcassets/AppIcon.appiconset/icon_512.png"
    )
    let data = try Data(contentsOf: iconURL)
    let decoded = try XCTUnwrap(IconImageProcessor.decodePNG(data))
    XCTAssertEqual(decoded.width, 512)
    XCTAssertEqual(decoded.height, 512)
    XCTAssertEqual(decoded.pixels.count, 512 * 512 * 4)
    XCTAssertNotNil(IconImageProcessor.contentBounds(in: decoded))
  }

  func testDesktopCatalogSyncOmitsIconSourcesButKeepsCompiledIconsAndImages() throws {
    let demoProject = repositoryRoot.appendingPathComponent("Examples/XcodeDemo/XcodeDemo.xcodeproj")
    let project = try XcodeProjectLoader().load(from: demoProject, configuration: .release)
    let fm = FileManager.default
    let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: staging) }
    let compiler = AssetAndIconCompiler()
    for platform in [TargetPlatform.windows, .linux] {
      // Seed the previous unfiltered output to exercise incremental builds.
      let before = try compiler.compile(project: project, stagingRoot: staging)
      let root = before.resourcesDirectory
      let paths = try fm.subpathsOfDirectory(atPath: root.path)
      let icons = paths.filter { $0.hasSuffix(".appiconset") }
      XCTAssertFalse(icons.isEmpty)
      let png = try Data(contentsOf: root.appendingPathComponent("AppIcon.png"))
      let ico = try Data(contentsOf: root.appendingPathComponent("AppIcon.ico"))
      let after = try compiler.compile(project: project, stagingRoot: staging, platform: platform)
      let kept = try fm.subpathsOfDirectory(atPath: after.resourcesDirectory.path)
      XCTAssertEqual(Set(kept), Set(paths.filter { path in
        !icons.contains { path == $0 || path.hasPrefix($0 + "/") }
      }))
      XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("AppIcon.png")), png)
      XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("AppIcon.ico")), ico)
    }
  }

  func testAssetAndIconCompilerRespectsPlatformSpecificAppIconOverrides() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-icon-override-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let catalogURL = tmp.appendingPathComponent("Assets.xcassets")
    let sharedSet = catalogURL.appendingPathComponent("AppIcon.appiconset")
    let windowsOverrideSet = catalogURL.appendingPathComponent("AppIcon-Windows.appiconset")
    try fm.createDirectory(at: sharedSet, withIntermediateDirectories: true)
    try fm.createDirectory(at: windowsOverrideSet, withIntermediateDirectories: true)

    // Shared AppIcon: macOS-padded blue square (128x128 with 14px margin -> 100x100 body).
    var sharedPixels = [UInt8](repeating: 0, count: 128 * 128 * 4)
    for y in 14..<114 {
      for x in 14..<114 {
        let idx = (y * 128 + x) * 4
        sharedPixels[idx] = 20
        sharedPixels[idx + 1] = 90
        sharedPixels[idx + 2] = 250
        sharedPixels[idx + 3] = 255
      }
    }
    let sharedPNG = IconComposerRenderer.encodeUncompressedPNG(
      width: 128, height: 128, rgba: sharedPixels)
    try sharedPNG.write(to: sharedSet.appendingPathComponent("icon_128.png"))

    // Explicit Windows override: red square intentionally keeping 16px margin (96x96 body).
    var winPixels = [UInt8](repeating: 0, count: 128 * 128 * 4)
    for y in 16..<112 {
      for x in 16..<112 {
        let idx = (y * 128 + x) * 4
        winPixels[idx] = 240
        winPixels[idx + 1] = 30
        winPixels[idx + 2] = 30
        winPixels[idx + 3] = 255
      }
    }
    let winOverridePNG = IconComposerRenderer.encodeUncompressedPNG(
      width: 128, height: 128, rgba: winPixels)
    try winOverridePNG.write(to: windowsOverrideSet.appendingPathComponent("icon_128.png"))

    let target = ResolvedTarget(
      name: "IconOverrideApp",
      productName: "IconOverrideApp",
      executableName: "IconOverrideApp",
      bundleIdentifier: "dev.crossswift.tests.iconoverride",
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
      generateAssetSymbols: true,
      appIconName: "AppIcon",
      swiftSources: [],
      cSources: [],
      assetCatalogs: [catalogURL],
      stringCatalogs: [],
      otherResources: [],
      buildSettings: ["PRODUCT_NAME": "IconOverrideApp"],
      importedModules: []
    )
    let project = ResolvedXcodeProject(
      projectURL: tmp.appendingPathComponent("IconOverrideApp.xcodeproj"),
      projectRootURL: tmp,
      projectName: "IconOverrideApp",
      configuration: .release,
      mainTarget: target,
      internalTargets: [],
      remotePackages: [],
      localPackages: [],
      productDependencies: [],
      inferredCrossSwiftModules: ["SwiftUI"],
      skippedDarwinOnlyProducts: []
    )

    let staging = tmp.appendingPathComponent("staging")
    let compiled = try AssetAndIconCompiler().compile(project: project, stagingRoot: staging)

    // Linux had no override -> used shared blue AppIcon and auto-trimmed it (~92% of 128 -> ~118px).
    let linux128URL = try XCTUnwrap(compiled.linuxIconVariants.first(where: { $0.size == 128 })?.url)
    let linux128Img = try XCTUnwrap(IconImageProcessor.decodePNG(try Data(contentsOf: linux128URL)))
    let linuxBounds = try XCTUnwrap(IconImageProcessor.contentBounds(in: linux128Img))
    XCTAssertGreaterThanOrEqual(linuxBounds.width, 116)
    let linuxCenterIdx = (64 * 128 + 64) * 4
    XCTAssertGreaterThan(linux128Img.pixels[linuxCenterIdx + 2], 200) // blue channel

    // Windows had explicit AppIcon-Windows override -> kept red 96x96 framing untrimmed inside ICO.
    let icoData = try Data(contentsOf: XCTUnwrap(compiled.windowsIconURL))
    let icoBytes = [UInt8](icoData)
    let count = Int(icoBytes[4]) | (Int(icoBytes[5]) << 8)
    var found128Payload: Data?
    for i in 0..<count {
      let entryBase = 6 + i * 16
      let w = icoBytes[entryBase] == 0 ? 256 : Int(icoBytes[entryBase])
      if w == 128 {
        let len =
          Int(icoBytes[entryBase + 8])
          | (Int(icoBytes[entryBase + 9]) << 8)
          | (Int(icoBytes[entryBase + 10]) << 16)
          | (Int(icoBytes[entryBase + 11]) << 24)
        let off =
          Int(icoBytes[entryBase + 12])
          | (Int(icoBytes[entryBase + 13]) << 8)
          | (Int(icoBytes[entryBase + 14]) << 16)
          | (Int(icoBytes[entryBase + 15]) << 24)
        found128Payload = icoData.subdata(in: off..<(off + len))
      }
    }
    let win128Data = try XCTUnwrap(found128Payload)
    XCTAssertEqual(win128Data, winOverridePNG)
  }

  func testIconComposerRendererAppliesPlatformSpecificInsets() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("crossswift-icon-bundle-\(UUID().uuidString)")
    let assetsDir = tmp.appendingPathComponent("Assets")
    try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
      <rect x="20" y="20" width="60" height="60" fill="#ffffff"/>
    </svg>
    """
    try svg.write(to: assetsDir.appendingPathComponent("glyph.svg"), atomically: true, encoding: .utf8)
    let iconJSON = """
    {
      "fill": { "solid": "#204080" },
      "groups": [
        { "layers": [ { "image-name": "glyph.svg" } ] }
      ]
    }
    """
    try iconJSON.write(to: tmp.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

    let winFrames = IconComposerRenderer.renderIconBundle(at: tmp, profile: .windows)
    let linuxFrames = IconComposerRenderer.renderIconBundle(at: tmp, profile: .linux)
    XCTAssertEqual(winFrames.map(\.width), [16, 24, 32, 48, 64, 128, 256])
    XCTAssertEqual(linuxFrames.map(\.width), [16, 32, 48, 64, 128, 256])

    let win64 = try XCTUnwrap(winFrames.first(where: { $0.width == 64 }))
    let linux64 = try XCTUnwrap(linuxFrames.first(where: { $0.width == 64 }))
    let win64Bounds = try XCTUnwrap(
      IconImageProcessor.contentBounds(in: try XCTUnwrap(IconImageProcessor.decodePNG(win64.data)))
    )
    let linux64Bounds = try XCTUnwrap(
      IconImageProcessor.contentBounds(in: try XCTUnwrap(IconImageProcessor.decodePNG(linux64.data)))
    )
    // Windows 64px (2% inset -> ~62px) should be larger than Linux 64px (4% inset -> ~59px).
    XCTAssertGreaterThan(win64Bounds.width, linux64Bounds.width)
    XCTAssertGreaterThanOrEqual(win64Bounds.width, 60)

    // Windows 32px uses 0% inset -> full 32x32 squircle bounds.
    let win32 = try XCTUnwrap(winFrames.first(where: { $0.width == 32 }))
    let win32Bounds = try XCTUnwrap(
      IconImageProcessor.contentBounds(in: try XCTUnwrap(IconImageProcessor.decodePNG(win32.data)))
    )
    XCTAssertEqual(win32Bounds.width, 32)
  }

  func testDefaultAppearanceResolvesIOS27ForMobileUIGalleryAndMacOS27ForDesktopUIGallery() throws {
    let loader = XcodeProjectLoader()
    let mobileProject = try loader.load(
      from: repositoryRoot.appendingPathComponent("Examples/MobileUIGallery/MobileUIGallery.xcodeproj"),
      configuration: .debug
    )
    let desktopProject = try loader.load(
      from: repositoryRoot.appendingPathComponent("Examples/DesktopUIGallery/DesktopUIGallery.xcodeproj"),
      configuration: .debug
    )

    XCTAssertEqual(SwiftPMBackend.resolveDefaultAppearance(for: mobileProject, environment: [:]), "iOS27")
    XCTAssertEqual(SwiftPMBackend.resolveDefaultAppearance(for: desktopProject, environment: [:]), "macOS27")
    XCTAssertEqual(
      SwiftPMBackend.resolveDefaultAppearance(
        for: mobileProject,
        environment: ["CROSS_SWIFTUI_APPEARANCE": "macOS27"]
      ),
      "macOS27"
    )
    XCTAssertEqual(
      SwiftPMBackend.resolveDefaultAppearance(
        for: desktopProject,
        environment: ["CROSS_SWIFTUI_APPEARANCE": "ios27"]
      ),
      "iOS27"
    )
  }

  private func makeMinimalPNG(width: Int, height: Int) -> Data {
    var data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    data.append(contentsOf: [0, 0, 0, 13]) // IHDR length
    data.append(contentsOf: [0x49, 0x48, 0x44, 0x52]) // IHDR
    for val in [UInt32(width), UInt32(height)] {
      var be = val.bigEndian
      withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }
    data.append(contentsOf: [8, 6, 0, 0, 0])
    data.append(contentsOf: [0, 0, 0, 0]) // placeholder CRC for test
    return data
  }
}
