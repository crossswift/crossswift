import Foundation
import XCTest

@testable import CrossXcodeBuild

final class UniFFIBuilderTests: XCTestCase {
  private let baseDir = URL(fileURLWithPath: "/tmp/uniffi-test-workspace")

  func testUsageTextIncludesUniFFISubcommandAndHelpOutcome() throws {
    XCTAssertTrue(XcodeBuildCLIParser.usageText.contains("crossxcodebuild uniffi"))
    XCTAssertTrue(UniFFIBuilder.usageText().contains("--manifest-path"))
    XCTAssertTrue(UniFFIBuilder.usageText().contains("--dry-run"))

    let helpOutcome = try XcodeBuildCLIParser.parse(
      arguments: ["uniffi", "--help"],
      currentDirectory: baseDir
    )
    if case .showUniFFIHelp = helpOutcome {
      // expected
    } else {
      XCTFail("Expected .showUniFFIHelp for 'uniffi --help'")
    }

    // Normal builds remain unchanged
    let normalOutcome = try XcodeBuildCLIParser.parse(
      arguments: ["-configuration", "Debug", "build"],
      currentDirectory: baseDir
    )
    guard case .run(let normalOptions) = normalOutcome else {
      return XCTFail("Expected .run for normal build")
    }
    XCTAssertEqual(normalOptions.mode, .actions([.build]))
    XCTAssertEqual(normalOptions.configuration, .debug)
  }

  func testTargetSelectionArtifactNamesAndCargoArguments() throws {
    let outcome = try XcodeBuildCLIParser.parse(
      arguments: [
        "uniffi",
        "--manifest-path", "crates/runtime/Cargo.toml",
        "--package", "my-runtime",
        "--profile", "macos-size",
        "--target", "macos-universal,ios-arm64,ios-sim-universal,linux-x86_64,windows-x86_64,android-arm64,android-armv7",
        "--stage-dir", "dist",
        "--dry-run",
      ],
      currentDirectory: baseDir
    )

    guard case .run(let wrapped) = outcome,
          case .uniffi(let options) = wrapped.mode
    else {
      return XCTFail("Expected .uniffi mode")
    }

    let plan = try UniFFIBuilder.makePlan(options: options, hostOS: .macos, hostArch: .arm64)
    XCTAssertEqual(plan.crateName, "my_runtime")
    XCTAssertEqual(plan.profile, "macos-size")
    XCTAssertEqual(plan.targetBuilds.count, 7)

    // macos-universal: two slices + lipo + install_name_tool
    let macos = plan.targetBuilds[0]
    XCTAssertEqual(macos.target, .macosUniversal)
    XCTAssertEqual(macos.libraryKind, .cdylib)
    XCTAssertEqual(macos.artifactFileName, "libmy_runtime.dylib")
    XCTAssertEqual(macos.sliceCommands.count, 2)
    XCTAssertTrue(macos.sliceCommands[0].arguments.contains("--target"))
    XCTAssertTrue(macos.sliceCommands[0].arguments.contains("aarch64-apple-darwin"))
    XCTAssertTrue(macos.sliceCommands[0].arguments.contains("--profile"))
    XCTAssertTrue(macos.sliceCommands[0].arguments.contains("macos-size"))
    XCTAssertTrue(macos.sliceCommands[0].arguments.contains("-p"))
    XCTAssertTrue(macos.sliceCommands[0].arguments.contains("my-runtime"))
    XCTAssertTrue(macos.sliceCommands[1].arguments.contains("x86_64-apple-darwin"))
    XCTAssertEqual(macos.lipoCommand?.executable, "lipo")
    XCTAssertEqual(macos.installNameCommand?.executable, "install_name_tool")
    XCTAssertEqual(
      macos.installNameCommand?.arguments,
      ["-id", "@rpath/libmy_runtime.dylib", "/tmp/uniffi-test-workspace/dist/macos-universal/libmy_runtime.dylib"]
    )
    XCTAssertNil(macos.codesignCommand)

    // ios-arm64: staticlib .a
    let ios = plan.targetBuilds[1]
    XCTAssertEqual(ios.target, .iosArm64)
    XCTAssertEqual(ios.libraryKind, .staticlib)
    XCTAssertEqual(ios.artifactFileName, "libmy_runtime.a")
    XCTAssertTrue(ios.sliceArtifactPaths[0].hasSuffix("/aarch64-apple-ios/macos-size/libmy_runtime.a"))
    XCTAssertNil(ios.lipoCommand)
    XCTAssertNil(ios.installNameCommand)

    // ios-sim-universal: two slices + lipo staticlib
    let iosSim = plan.targetBuilds[2]
    XCTAssertEqual(iosSim.target, .iosSimUniversal)
    XCTAssertEqual(iosSim.libraryKind, .staticlib)
    XCTAssertEqual(iosSim.artifactFileName, "libmy_runtime.a")
    XCTAssertEqual(iosSim.sliceCommands.count, 2)
    XCTAssertNotNil(iosSim.lipoCommand)

    // linux-x86_64: cdylib .so
    let linux = plan.targetBuilds[3]
    XCTAssertEqual(linux.artifactFileName, "libmy_runtime.so")
    XCTAssertTrue(linux.sliceArtifactPaths[0].hasSuffix("/x86_64-unknown-linux-gnu/macos-size/libmy_runtime.so"))

    // windows-x86_64: cdylib .dll
    let windows = plan.targetBuilds[4]
    XCTAssertEqual(windows.artifactFileName, "my_runtime.dll")
    XCTAssertTrue(windows.sliceArtifactPaths[0].hasSuffix("/x86_64-pc-windows-msvc/macos-size/my_runtime.dll"))

    // android-arm64 & android-armv7: JNI cdylib .so under ABI dirs
    let androidArm64 = plan.targetBuilds[5]
    XCTAssertEqual(androidArm64.artifactFileName, "libmy_runtime.so")
    XCTAssertTrue(androidArm64.stagedOutputPath?.hasSuffix("/dist/arm64-v8a/libmy_runtime.so") == true)

    let androidArmv7 = plan.targetBuilds[6]
    XCTAssertEqual(androidArmv7.artifactFileName, "libmy_runtime.so")
    XCTAssertTrue(androidArmv7.stagedOutputPath?.hasSuffix("/dist/armeabi-v7a/libmy_runtime.so") == true)

    // Dry-run text and JSON formatting
    let text = try UniFFIBuilder.formatPlan(plan, json: false)
    XCTAssertTrue(text.contains("UniFFI execution plan (dry-run):"))
    XCTAssertTrue(text.contains("lipo -create"))
    let json = try UniFFIBuilder.formatPlan(plan, json: true)
    XCTAssertTrue(json.contains("\"crateName\" : \"my_runtime\""))
  }

  func testBindgenPlanUsesProjectCargoBinOrExplicitExecutable() throws {
    // Project-provided cargo run --bin uniffi-bindgen
    let (_, defaultOpts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "demo_core",
        "--profile", "release",
        "--swift-out", "swift/Sources/DemoCore/Generated",
        "--ffi-out", "swift/Sources/DemoCoreFFI",
        "--dry-run",
      ],
      currentDirectory: baseDir
    )
    let defaultPlan = try UniFFIBuilder.makePlan(options: defaultOpts, hostOS: .macos, hostArch: .arm64)
    let bindgen = try XCTUnwrap(defaultPlan.bindgen)
    XCTAssertEqual(bindgen.hostBuildCommand?.executable, "cargo")
    XCTAssertTrue(bindgen.hostBuildCommand?.arguments.contains("--release") == true)
    XCTAssertTrue(bindgen.hostBuildCommand?.arguments.contains("aarch64-apple-darwin") == true)
    XCTAssertTrue(bindgen.hostLibraryPath.hasSuffix("/aarch64-apple-darwin/release/libdemo_core.dylib"))
    XCTAssertEqual(bindgen.bindgenCommand.executable, "cargo")
    XCTAssertTrue(bindgen.bindgenCommand.arguments.contains("--bin"))
    XCTAssertTrue(bindgen.bindgenCommand.arguments.contains("uniffi-bindgen"))
    XCTAssertTrue(bindgen.dummyCPath.hasSuffix("/swift/Sources/DemoCoreFFI/dummy.c"))

    // Explicit bindgen executable + existing host library
    let (_, explicitOpts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "demo_core",
        "--host-library", "prebuilt/libdemo_core.so",
        "--bindgen-bin", "/usr/local/bin/uniffi-bindgen",
        "--swift-out", "swift/Sources/DemoCore/Generated",
        "--ffi-out", "swift/Sources/DemoCoreFFI",
      ],
      currentDirectory: baseDir
    )
    let explicitPlan = try UniFFIBuilder.makePlan(options: explicitOpts, hostOS: .linux, hostArch: .x86_64)
    let explicitBindgen = try XCTUnwrap(explicitPlan.bindgen)
    XCTAssertNil(explicitBindgen.hostBuildCommand)
    XCTAssertEqual(explicitBindgen.bindgenCommand.executable, "/usr/local/bin/uniffi-bindgen")
    XCTAssertEqual(
      explicitBindgen.bindgenCommand.arguments.prefix(4),
      ["generate", "--library", "/tmp/uniffi-test-workspace/prebuilt/libdemo_core.so", "--language"]
    )
  }

  func testModuleMapSanitizationAndDeploymentPreservesUnrelatedFiles() throws {
    let rawModuleMap = """
    module demo_coreFFI {
        header "demo_coreFFI.h"
        export *
        use "Darwin"
        use _Builtin_stdbool
    }
    """
    let sanitized = UniFFIArtifactSanitizer.sanitizeModuleMap(rawModuleMap)
    XCTAssertFalse(sanitized.contains("use \"Darwin\""))
    XCTAssertFalse(sanitized.contains("use _Builtin_stdbool"))
    XCTAssertTrue(sanitized.contains("header \"demo_coreFFI.h\""))
    XCTAssertTrue(sanitized.contains("export *"))

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let staging = tmp.appendingPathComponent("staging")
    let swiftOut = tmp.appendingPathComponent("SwiftOut")
    let ffiOut = tmp.appendingPathComponent("FFIOut")
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: swiftOut, withIntermediateDirectories: true)

    // Existing unrelated file in swiftOut must not be deleted
    let keepFile = swiftOut.appendingPathComponent("CustomHelper.swift")
    try "// keep me\n".write(to: keepFile, atomically: true, encoding: .utf8)

    let rawSwift =
      "// This file was autogenerated by some hot garbage in the `uniffi` crate.\n"
      + "// Trust me, you don't want to mess with it!\n\n"
      + "public func hello() {}\n"
    try rawSwift.write(to: staging.appendingPathComponent("demo_core.swift"), atomically: true, encoding: .utf8)
    try "void demo_fn(void);\n".write(to: staging.appendingPathComponent("demo_coreFFI.h"), atomically: true, encoding: .utf8)
    try rawModuleMap.write(to: staging.appendingPathComponent("demo_coreFFI.modulemap"), atomically: true, encoding: .utf8)

    let written = try UniFFIBuilder.deployGeneratedBindings(
      from: staging,
      swiftOutputDirectory: swiftOut,
      ffiOutputDirectory: ffiOut
    )
    XCTAssertEqual(written.count, 4)
    XCTAssertTrue(FileManager.default.fileExists(atPath: keepFile.path))

    let deployedSwift = try String(contentsOf: swiftOut.appendingPathComponent("demo_core.swift"), encoding: .utf8)
    XCTAssertTrue(deployedSwift.hasPrefix("// This file is automatically generated. Do not edit by hand."))
    XCTAssertFalse(deployedSwift.contains("hot garbage"))

    let deployedMap = try String(
      contentsOf: ffiOut.appendingPathComponent("include/module.modulemap"),
      encoding: .utf8
    )
    XCTAssertFalse(deployedMap.contains("use "))
    XCTAssertTrue(FileManager.default.fileExists(atPath: ffiOut.appendingPathComponent("include/demo_coreFFI.h").path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: ffiOut.appendingPathComponent("dummy.c").path))
  }

  func testEmbedAndExplicitSigningPlan() throws {
    let (_, opts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "app_core",
        "--target", "aarch64-apple-darwin",
        "--embed-dir", "App.app/Contents/Frameworks",
        "--sign-identity", "Developer ID Application: Example",
        "--hardened-runtime",
        "--dry-run",
      ],
      currentDirectory: baseDir
    )
    let plan = try UniFFIBuilder.makePlan(options: opts, hostOS: .macos, hostArch: .arm64)
    let build = try XCTUnwrap(plan.targetBuilds.first)
    XCTAssertEqual(build.target, .macosArm64)
    XCTAssertEqual(
      build.embeddedOutputPath,
      "/tmp/uniffi-test-workspace/App.app/Contents/Frameworks/libapp_core.dylib"
    )
    XCTAssertEqual(build.codesignCommand?.executable, "codesign")
    XCTAssertEqual(
      build.codesignCommand?.arguments,
      [
        "--force",
        "--sign",
        "Developer ID Application: Example",
        "--timestamp=none",
        "--options",
        "runtime",
        "/tmp/uniffi-test-workspace/App.app/Contents/Frameworks/libapp_core.dylib",
      ]
    )
  }

  func testValidationAndFailureCasesFailClosed() throws {
    // Unknown target
    XCTAssertThrowsError(
      try UniFFIBuilder.parse(
        arguments: ["--manifest-path", "Cargo.toml", "--crate-name", "foo", "--target", "solaris-sparc"],
        currentDirectory: baseDir
      )
    )

    // Unsafe crate name with path traversal
    let (_, unsafeCrate) = try UniFFIBuilder.parse(
      arguments: ["--manifest-path", "Cargo.toml", "--crate-name", "../evil", "--target", "linux-x86_64"],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: unsafeCrate))

    // Android staticlib rejected
    let (_, androidStatic) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "Cargo.toml",
        "--crate-name", "foo",
        "--target", "android-arm64",
        "--library-kind", "staticlib",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: androidStatic))

    // Signing non-Apple target rejected
    let (_, linuxSign) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "Cargo.toml",
        "--crate-name", "foo",
        "--target", "linux-x86_64",
        "--embed-dir", "out",
        "--sign-identity", "-",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: linuxSign))

    // Embedding staticlib rejected
    let (_, iosEmbed) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "Cargo.toml",
        "--crate-name", "foo",
        "--target", "ios-arm64",
        "--embed-dir", "out",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: iosEmbed))

    // Missing bindgen artifacts fail closed
    let emptyDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: emptyDir) }

    XCTAssertThrowsError(
      try UniFFIBuilder.deployGeneratedBindings(
        from: emptyDir,
        swiftOutputDirectory: emptyDir.appendingPathComponent("swift"),
        ffiOutputDirectory: emptyDir.appendingPathComponent("ffi")
      )
    )
  }

  func testNextValueDoesNotConsumeFollowingFlagsAndPreservesAdHocDash() throws {
    // Missing value followed by --dry-run must fail instead of consuming --dry-run as a value
    XCTAssertThrowsError(
      try UniFFIBuilder.parse(
        arguments: ["--manifest-path", "Cargo.toml", "--crate-name", "--dry-run"],
        currentDirectory: baseDir
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.parse(
        arguments: ["--manifest-path", "Cargo.toml", "--crate-name", "foo", "--stage-dir", "--dry-run"],
        currentDirectory: baseDir
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.parse(
        arguments: [
          "--manifest-path", "Cargo.toml",
          "--crate-name", "foo",
          "--target", "macos-arm64",
          "--embed-dir", "Frameworks",
          "--sign-identity", "--dry-run",
        ],
        currentDirectory: baseDir
      )
    )

    // Documented ad-hoc codesign identity "-" is preserved
    let (_, adHocOpts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "app_core",
        "--target", "macos-arm64",
        "--embed-dir", "Frameworks",
        "--sign-identity", "-",
        "--dry-run",
      ],
      currentDirectory: baseDir
    )
    XCTAssertTrue(adHocOpts.dryRun)
    XCTAssertEqual(adHocOpts.signIdentity, "-")
    let plan = try UniFFIBuilder.makePlan(options: adHocOpts, hostOS: .macos, hostArch: .arm64)
    XCTAssertEqual(
      plan.targetBuilds.first?.codesignCommand?.arguments,
      ["--force", "--sign", "-", "--timestamp=none", "/tmp/uniffi-test-workspace/Frameworks/libapp_core.dylib"]
    )
  }

  func testEmptyValuesAndLeadingDashIdentifiersAreRejected() throws {
    // Empty values in CLI parsing
    XCTAssertThrowsError(
      try UniFFIBuilder.parse(
        arguments: ["--manifest-path", "", "--crate-name", "foo", "--target", "linux-x86_64"],
        currentDirectory: baseDir
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.parse(
        arguments: ["--manifest-path", "Cargo.toml", "--crate-name", "   ", "--target", "linux-x86_64"],
        currentDirectory: baseDir
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.parse(
        arguments: ["--manifest-path", "Cargo.toml", "--crate-name", "foo", "--target", " , "],
        currentDirectory: baseDir
      )
    )

    // Leading-dash identifiers rejected at planning stage even when constructed directly
    let manifest = baseDir.appendingPathComponent("Cargo.toml")
    XCTAssertThrowsError(
      try UniFFIBuilder.makePlan(
        options: UniFFIOptions(manifestPath: manifest, crateName: "-evil", targets: [.linuxX86_64])
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.makePlan(
        options: UniFFIOptions(manifestPath: manifest, crateName: "foo", packageName: "--pkg", targets: [.linuxX86_64])
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.makePlan(
        options: UniFFIOptions(manifestPath: manifest, crateName: "foo", profile: "-release", targets: [.linuxX86_64])
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.makePlan(
        options: UniFFIOptions(
          manifestPath: manifest,
          crateName: "foo",
          targets: [.linuxX86_64],
          bindgenCargoBin: "-bindgen"
        )
      )
    )
    XCTAssertThrowsError(
      try UniFFIBuilder.makePlan(
        options: UniFFIOptions(
          manifestPath: manifest,
          crateName: "foo",
          targets: [.macosArm64],
          embedDirectory: baseDir.appendingPathComponent("Frameworks"),
          signIdentity: "--not-ad-hoc"
        )
      )
    )
  }

  func testOutputCollisionsAndInputOverwritesAreRejectedAtPlanningStage() throws {
    let manifest = baseDir.appendingPathComponent("rust/Cargo.toml")

    // Multiple desktop architectures colliding in --embed-dir
    let (_, macEmbedCollision) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "core_lib",
        "--target", "macos-arm64,macos-x86_64",
        "--embed-dir", "Frameworks",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: macEmbedCollision)) { error in
      guard case UniFFIError.outputCollision = error else {
        return XCTFail("Expected UniFFIError.outputCollision, got \(error)")
      }
    }

    // Stage and embed pointing to the same destination for Android ABI
    let (_, stageEmbedCollision) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "core_lib",
        "--target", "android-arm64",
        "--stage-dir", "out",
        "--embed-dir", "out",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: stageEmbedCollision)) { error in
      guard case UniFFIError.outputCollision = error else {
        return XCTFail("Expected UniFFIError.outputCollision, got \(error)")
      }
    }

    // Duplicate targets in direct options colliding in stage-dir
    XCTAssertThrowsError(
      try UniFFIBuilder.makePlan(
        options: UniFFIOptions(
          manifestPath: manifest,
          crateName: "core_lib",
          targets: [.macosArm64, .macosArm64],
          stageDirectory: baseDir.appendingPathComponent("dist")
        )
      )
    ) { error in
      guard case UniFFIError.outputCollision = error else {
        return XCTFail("Expected UniFFIError.outputCollision, got \(error)")
      }
    }

    // Embedded destination must not overwrite cargo build artifact input
    let (_, overwriteSliceInput) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "core_lib",
        "--target", "macos-arm64",
        "--target-dir", "rust/target",
        "--embed-dir", "rust/target/aarch64-apple-darwin/release",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: overwriteSliceInput)) { error in
      guard case UniFFIError.outputCollision = error else {
        return XCTFail("Expected UniFFIError.outputCollision, got \(error)")
      }
    }

    // Staged output must not overwrite explicit --host-library input
    let (_, overwriteHostLib) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "core_lib",
        "--target", "macos-arm64",
        "--stage-dir", "dist",
        "--host-library", "dist/macos-arm64/libcore_lib.dylib",
        "--swift-out", "SwiftOut",
        "--ffi-out", "FFIOut",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: overwriteHostLib)) { error in
      guard case UniFFIError.outputCollision = error else {
        return XCTFail("Expected UniFFIError.outputCollision, got \(error)")
      }
    }

    // Distinct Android ABIs in --embed-dir do not collide
    let (_, androidMultiABI) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "core_lib",
        "--target", "android-arm64,android-armv7",
        "--embed-dir", "jniLibs",
      ],
      currentDirectory: baseDir
    )
    let androidPlan = try UniFFIBuilder.makePlan(options: androidMultiABI)
    XCTAssertEqual(androidPlan.targetBuilds.count, 2)
  }

  func testDefaultTargetDirIsExplicitlyPassedToAllCargoCommands() throws {
    let (_, opts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "crates/core/Cargo.toml",
        "--crate-name", "core_lib",
        "--target", "macos-arm64",
        "--swift-out", "swift/Sources/Core/Generated",
        "--ffi-out", "swift/Sources/CoreFFI",
        "--dry-run",
      ],
      currentDirectory: baseDir
    )
    let plan = try UniFFIBuilder.makePlan(options: opts, hostOS: .macos, hostArch: .arm64)
    let expectedTargetDir = "/tmp/uniffi-test-workspace/crates/core/target"
    XCTAssertEqual(plan.targetDirectory, expectedTargetDir)

    let sliceCmd = try XCTUnwrap(plan.targetBuilds.first?.sliceCommands.first)
    XCTAssertEqual(sliceCmd.executable, "cargo")
    XCTAssertTrue(sliceCmd.arguments.contains("--target-dir"))
    if let idx = sliceCmd.arguments.firstIndex(of: "--target-dir") {
      XCTAssertEqual(sliceCmd.arguments[idx + 1], expectedTargetDir)
    }

    let bindgen = try XCTUnwrap(plan.bindgen)
    let hostCmd = try XCTUnwrap(bindgen.hostBuildCommand)
    XCTAssertEqual(hostCmd.executable, "cargo")
    XCTAssertTrue(hostCmd.arguments.contains("--target-dir"))
    if let idx = hostCmd.arguments.firstIndex(of: "--target-dir") {
      XCTAssertEqual(hostCmd.arguments[idx + 1], expectedTargetDir)
    }

    XCTAssertEqual(bindgen.bindgenCommand.executable, "cargo")
    XCTAssertTrue(bindgen.bindgenCommand.arguments.contains("--target-dir"))
    if let idx = bindgen.bindgenCommand.arguments.firstIndex(of: "--target-dir") {
      XCTAssertEqual(bindgen.bindgenCommand.arguments[idx + 1], expectedTargetDir)
    }
  }

  func testOptInStripForDesktopAppleDylibsAfterStagingBeforeSigning() throws {
    XCTAssertTrue(UniFFIBuilder.usageText().contains("--strip"))

    // Without --strip, stripCommand is nil
    let (_, noStripOpts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "app_core",
        "--target", "macos-arm64",
        "--stage-dir", "dist",
      ],
      currentDirectory: baseDir
    )
    let noStripPlan = try UniFFIBuilder.makePlan(options: noStripOpts, hostOS: .macos, hostArch: .arm64)
    XCTAssertNil(noStripPlan.targetBuilds.first?.stripCommand)

    // With --strip + --stage-dir + --sign-identity: strip -x runs on staged dylib before codesign,
    // never on build input, and not on non-macOS or staticlib targets
    let (_, stripOpts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "app_core",
        "--target", "macos-universal,ios-arm64,linux-x86_64",
        "--stage-dir", "dist",
        "--strip",
      ],
      currentDirectory: baseDir
    )
    let stripPlan = try UniFFIBuilder.makePlan(options: stripOpts, hostOS: .macos, hostArch: .arm64)
    let macosBuild = stripPlan.targetBuilds[0]
    let expectedStaged = "/tmp/uniffi-test-workspace/dist/macos-universal/libapp_core.dylib"
    XCTAssertEqual(macosBuild.stripCommand?.executable, "strip")
    XCTAssertEqual(macosBuild.stripCommand?.arguments, ["-x", expectedStaged])
    XCTAssertFalse(macosBuild.sliceArtifactPaths.contains(expectedStaged))
    XCTAssertNil(stripPlan.targetBuilds[1].stripCommand)
    XCTAssertNil(stripPlan.targetBuilds[2].stripCommand)

    // With --embed-dir + --strip + --sign-identity: strip -x runs on embedded dylib before codesign
    let (_, embedStripOpts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "app_core",
        "--target", "macos-arm64",
        "--embed-dir", "App.app/Contents/Frameworks",
        "--strip",
        "--sign-identity", "-",
      ],
      currentDirectory: baseDir
    )
    let embedStripPlan = try UniFFIBuilder.makePlan(options: embedStripOpts, hostOS: .macos, hostArch: .arm64)
    let embedBuild = try XCTUnwrap(embedStripPlan.targetBuilds.first)
    let expectedEmbedded = "/tmp/uniffi-test-workspace/App.app/Contents/Frameworks/libapp_core.dylib"
    XCTAssertEqual(embedBuild.stripCommand, UniFFICommandSpec(executable: "strip", arguments: ["-x", expectedEmbedded]))
    XCTAssertEqual(embedBuild.codesignCommand?.executable, "codesign")

    let formatted = try UniFFIBuilder.formatPlan(embedStripPlan, json: false)
    let embedRange = try XCTUnwrap(formatted.range(of: "embed -> \(expectedEmbedded)"))
    let stripRange = try XCTUnwrap(formatted.range(of: "$ strip -x \(expectedEmbedded)"))
    let codesignRange = try XCTUnwrap(formatted.range(of: "$ codesign "))
    XCTAssertLessThan(embedRange.lowerBound, stripRange.lowerBound)
    XCTAssertLessThan(stripRange.lowerBound, codesignRange.lowerBound)

    // --strip without --stage-dir or --embed-dir is rejected (never strips build input)
    let (_, stripWithoutOutput) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "app_core",
        "--target", "macos-arm64",
        "--strip",
      ],
      currentDirectory: baseDir
    )
    XCTAssertThrowsError(try UniFFIBuilder.makePlan(options: stripWithoutOutput, hostOS: .macos, hostArch: .arm64))
  }

  func testStageAndEmbedPostprocessesStagedOutputBeforeCopyingToEmbed() throws {
    let (_, opts) = try UniFFIBuilder.parse(
      arguments: [
        "--manifest-path", "rust/Cargo.toml",
        "--crate-name", "app_core",
        "--target", "macos-universal",
        "--stage-dir", "dist",
        "--embed-dir", "App.app/Contents/Frameworks",
        "--strip",
        "--sign-identity", "-",
        "--dry-run",
      ],
      currentDirectory: baseDir
    )
    let plan = try UniFFIBuilder.makePlan(options: opts, hostOS: .macos, hostArch: .arm64)
    let build = try XCTUnwrap(plan.targetBuilds.first)
    let expectedStaged = "/tmp/uniffi-test-workspace/dist/macos-universal/libapp_core.dylib"
    let expectedEmbedded = "/tmp/uniffi-test-workspace/App.app/Contents/Frameworks/libapp_core.dylib"

    XCTAssertEqual(build.stagedOutputPath, expectedStaged)
    XCTAssertEqual(build.embeddedOutputPath, expectedEmbedded)
    XCTAssertEqual(build.stripCommand, UniFFICommandSpec(executable: "strip", arguments: ["-x", expectedStaged]))
    XCTAssertEqual(
      build.installNameCommand,
      UniFFICommandSpec(executable: "install_name_tool", arguments: ["-id", "@rpath/libapp_core.dylib", expectedStaged])
    )
    XCTAssertEqual(
      build.codesignCommand,
      UniFFICommandSpec(executable: "codesign", arguments: ["--force", "--sign", "-", "--timestamp=none", expectedStaged])
    )

    let formatted = try UniFFIBuilder.formatPlan(plan, json: false)
    let stageRange = try XCTUnwrap(formatted.range(of: "stage -> \(expectedStaged)"))
    let stripRange = try XCTUnwrap(formatted.range(of: "$ strip -x \(expectedStaged)"))
    let installNameRange = try XCTUnwrap(
      formatted.range(of: "$ install_name_tool -id @rpath/libapp_core.dylib \(expectedStaged)")
    )
    let codesignRange = try XCTUnwrap(
      formatted.range(of: "$ codesign --force --sign - --timestamp=none \(expectedStaged)")
    )
    let embedRange = try XCTUnwrap(formatted.range(of: "embed -> \(expectedEmbedded)"))

    XCTAssertLessThan(stageRange.lowerBound, stripRange.lowerBound)
    XCTAssertLessThan(stripRange.lowerBound, installNameRange.lowerBound)
    XCTAssertLessThan(installNameRange.lowerBound, codesignRange.lowerBound)
    XCTAssertLessThan(codesignRange.lowerBound, embedRange.lowerBound)
  }

  func testJsonOptionImpliesDryRunInCliAndExecute() throws {
    XCTAssertTrue(UniFFIBuilder.usageText().contains("implies --dry-run"))

    for flag in ["--json", "-json"] {
      let (_, opts) = try UniFFIBuilder.parse(
        arguments: [
          "--manifest-path", "rust/Cargo.toml",
          "--crate-name", "app_core",
          "--target", "macos-arm64",
          flag,
        ],
        currentDirectory: baseDir
      )
      XCTAssertTrue(opts.jsonOutput)
      XCTAssertTrue(opts.dryRun, "Expected \(flag) to imply --dry-run")
    }

    // Even when constructed directly with dryRun: false and jsonOutput: true,
    // execute() must not require the manifest to exist or write any files.
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let stageDir = tmp.appendingPathComponent("stage")
    let directOpts = UniFFIOptions(
      manifestPath: tmp.appendingPathComponent("nonexistent/Cargo.toml"),
      crateName: "app_core",
      targets: [.macosArm64],
      stageDirectory: stageDir,
      dryRun: false,
      jsonOutput: true,
      quiet: true
    )

    let plan = try UniFFIBuilder.execute(options: directOpts, hostOS: .macos, hostArch: .arm64)
    XCTAssertEqual(plan.crateName, "app_core")
    XCTAssertFalse(FileManager.default.fileExists(atPath: stageDir.path))
  }

  func testWindowsExecutableResolutionAllowsOnlyNativeExe() throws {
    // Explicit paths on Windows
    let allowedExe = try UniFFIBuilder.resolveExecutableURL(
      for: "C:\\tools\\uniffi-bindgen.exe",
      hostOS: .windows
    )
    XCTAssertEqual(allowedExe.pathExtension.lowercased(), "exe")

    let allowedUpperExe = try UniFFIBuilder.resolveExecutableURL(
      for: "C:\\tools\\UNIFFI-BINDGEN.EXE",
      hostOS: .windows
    )
    XCTAssertEqual(allowedUpperExe.pathExtension.lowercased(), "exe")

    for rejectedExplicit in [
      "C:\\tools\\uniffi-bindgen.cmd",
      "C:\\tools\\uniffi-bindgen.bat",
      "C:\\tools\\uniffi-bindgen",
    ] {
      XCTAssertThrowsError(
        try UniFFIBuilder.resolveExecutableURL(for: rejectedExplicit, hostOS: .windows)
      ) { error in
        guard case UniFFIError.invalidArguments = error else {
          return XCTFail("Expected UniFFIError.invalidArguments for \(rejectedExplicit), got \(error)")
        }
      }
    }

    // Looked-up tools on Windows via PATH
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let wrapperDir = tmp.appendingPathComponent("wrappers")
    let nativeDir = tmp.appendingPathComponent("native")
    try FileManager.default.createDirectory(at: wrapperDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: nativeDir, withIntermediateDirectories: true)

    try "@echo off\r\n".write(
      to: wrapperDir.appendingPathComponent("cargo.cmd"),
      atomically: true,
      encoding: .utf8
    )
    try "@echo off\r\n".write(
      to: wrapperDir.appendingPathComponent("cargo.bat"),
      atomically: true,
      encoding: .utf8
    )
    let nativeCargo = nativeDir.appendingPathComponent("cargo.exe")
    try Data("MZ".utf8).write(to: nativeCargo)

    // PATH with only .cmd/.bat wrappers must fail
    XCTAssertThrowsError(
      try UniFFIBuilder.resolveExecutableURL(
        for: "cargo",
        hostOS: .windows,
        pathEnvironment: wrapperDir.path
      )
    ) { error in
      guard case ProcessRunnerError.executableNotFound = error else {
        return XCTFail("Expected ProcessRunnerError.executableNotFound, got \(error)")
      }
    }

    // PATH with wrapper dir first and native dir second must skip .cmd/.bat and resolve .exe
    let resolved = try UniFFIBuilder.resolveExecutableURL(
      for: "cargo",
      hostOS: .windows,
      pathEnvironment: "\(wrapperDir.path);\(nativeDir.path)"
    )
    XCTAssertEqual(resolved.standardizedFileURL.path, nativeCargo.standardizedFileURL.path)

    // Explicit non-.exe tool name must be rejected
    XCTAssertThrowsError(
      try UniFFIBuilder.resolveExecutableURL(
        for: "cargo.cmd",
        hostOS: .windows,
        pathEnvironment: wrapperDir.path
      )
    ) { error in
      guard case UniFFIError.invalidArguments = error else {
        return XCTFail("Expected UniFFIError.invalidArguments for cargo.cmd, got \(error)")
      }
    }
  }
}
