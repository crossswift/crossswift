import Foundation

/// Native Android Jetpack Compose Material 3 builder.
///
/// Stages a self-contained SwiftPM package combining `CrossUIBridge`,
/// `SwiftCompose`, `SwiftComposeAndroid` (`CSwiftComposeAndroid` + host bridge),
/// pure-Swift local SwiftPM dependencies, and the app's
/// pure-Swift sources; compiles `lib<Executable>.so` with the Swift Android SDK
/// (`aarch64-unknown-linux-android28`, `--static-swift-stdlib`); and stages a
/// zero-boilerplate Gradle Material 3 project copying `GeneratedDispatcher.kt`
/// and `ComposeBridge.kt` verbatim from `Sources/SwiftCompose/Android/Kotlin/`.
public enum SwiftComposeBuilder {
  public struct StagedSwiftPackage: Sendable {
    public let packageRoot: URL
    public let libraryName: String
    public let androidPackageName: String
    public let stagedAppSources: [URL]
    public let generatedEntryURL: URL
    public let localTargetNames: [String]
    public let manifestText: String
  }

  /// Swift owns the session. Only this generated boundary needs JNI names.
  static func renderEntrySwift(androidPackageName: String) -> String {
    let package = AndroidBuilder.jniMangledName(androidPackageName)
    return """
    import SwiftComposeAndroid

    @_cdecl("Java_\(package)_MainActivity_nativeCreate")
    public func createComposeHost(
      _ environment: UnsafeMutableRawPointer?,
      _ activity: UnsafeMutableRawPointer?
    ) -> Int64 {
      SwiftComposeAndroidHost.retain(session: makeComposeSession())
    }
    """
  }

  /// Generates a self-contained `Package.swift` for the Android `SwiftCompose` build.
  public static func generatePackageManifest(
    project: ResolvedXcodeProject,
    localTargetNames: [String],
    internalTargetNames: [String],
    configuration: BuildConfiguration
  ) -> String {
    let mainTarget = project.mainTarget
    let productName = mainTarget.executableName

    var targetDecls: [String] = [
      """
          .target(
            name: "CrossUICore"
          ),
      """,
      """
          .target(
            name: "CrossUIBridge",
            dependencies: ["CrossUICore"]
          ),
      """,
      """
          .target(
            name: "SwiftCompose",
            dependencies: ["CrossUICore", "CrossUIBridge"]
          ),
      """,
      """
          .target(
            name: "CSwiftComposeAndroid",
            publicHeadersPath: "include"
          ),
      """,
      """
          .target(
            name: "SwiftComposeAndroid",
            dependencies: ["CrossUICore", "SwiftCompose", "CSwiftComposeAndroid"]
          ),
      """,
    ]

    var priorLocalNames: [String] = []
    for localName in localTargetNames {
      let deps = (["CrossUICore", "CrossUIBridge", "SwiftCompose"] + priorLocalNames)
        .map { CodegenEscaping.swiftStringLiteral($0) }
        .joined(separator: ", ")
      targetDecls.append(
        """
            .target(
              name: \(CodegenEscaping.swiftStringLiteral(localName)),
              dependencies: [\(deps)]
            ),
        """
      )
      priorLocalNames.append(localName)
    }

    var priorInternalNames: [String] = []
    for internalName in internalTargetNames {
      let deps = (["CrossUICore", "CrossUIBridge", "SwiftCompose", "SwiftComposeAndroid"] + localTargetNames + priorInternalNames)
        .map { CodegenEscaping.swiftStringLiteral($0) }
        .joined(separator: ", ")
      targetDecls.append(
        """
            .target(
              name: \(CodegenEscaping.swiftStringLiteral(internalName)),
              dependencies: [\(deps)]
            ),
        """
      )
      priorInternalNames.append(internalName)
    }

    let mainDeps = (
      ["CrossUICore", "CrossUIBridge", "SwiftCompose", "SwiftComposeAndroid"]
      + localTargetNames
      + internalTargetNames
    )
      .map { CodegenEscaping.swiftStringLiteral($0) }
      .joined(separator: ", ")

    var swiftSettings: [String] = []
    for cond in mainTarget.activeCompilationConditions {
      if cond == "DEBUG" && configuration != .debug { continue }
      swiftSettings.append(".define(\(CodegenEscaping.swiftStringLiteral(cond)))")
    }
    let swiftSettingsBlock = swiftSettings.isEmpty
      ? ""
      : ",\n      swiftSettings: [\(swiftSettings.joined(separator: ", "))]"

    // Swift's `_Concurrency` static archive on Android (`--static-swift-stdlib`)
    // calls into C libdispatch (`_dispatch_main_q`, etc.) without emitting
    // `-ldispatch` or `-lBlocksRuntime` in `.swift1_autolink_entries`. Pure-Swift
    // Compose apps that use `@TaskLocal` / Swift Concurrency without importing
    // `Foundation` or `Dispatch` otherwise link with unresolved dispatch symbols
    // and crash on `dlopen`. Both resolve to static archives in the Android Swift
    // SDK (`libdispatch.a`, `libBlocksRuntime.a`), so apps without Concurrency pull
    // zero extra objects and keep static linking intact. `-Xlinker --no-undefined`
    // turns any missing runtime symbol into a link error rather than a device crash.
    let linkerSettingsBlock = """
    ,
          linkerSettings: [
            .linkedLibrary("dispatch"),
            .linkedLibrary("BlocksRuntime"),
            .unsafeFlags(["-Xlinker", "--no-undefined"]),
          ]
    """

    targetDecls.append(
      """
          .target(
            name: \(CodegenEscaping.swiftStringLiteral(mainTarget.name)),
            dependencies: [\(mainDeps)]\(swiftSettingsBlock)\(linkerSettingsBlock)
          ),
      """
    )

    return """
    // swift-tools-version:5.9
    import PackageDescription

    let package = Package(
      name: \(CodegenEscaping.swiftStringLiteral(mainTarget.productName)),
      products: [
        .library(
          name: \(CodegenEscaping.swiftStringLiteral(productName)),
          type: .dynamic,
          targets: [\(CodegenEscaping.swiftStringLiteral(mainTarget.name))]
        ),
      ],
      targets: [
    \(targetDecls.joined(separator: "\n"))
      ]
    )
    """
  }

  /// Stages the SwiftPM package tree for the Android `SwiftCompose` under `buildRoot`.
  public static func stageSwiftPackage(
    project: ResolvedXcodeProject,
    configuration: BuildConfiguration,
    buildRoot: URL,
    crossSwiftRoot: URL
  ) throws -> StagedSwiftPackage {
    let fm = FileManager.default
    let sourcesRoot = buildRoot.appendingPathComponent("Sources")
    try fm.createDirectory(at: sourcesRoot, withIntermediateDirectories: true)

    var keptRelPaths = Set<String>()

    func stageFiles(
      _ files: [URL],
      relativeTo baseRoot: URL,
      into targetName: String
    ) throws -> [URL] {
      let targetDir = sourcesRoot.appendingPathComponent(targetName)
      try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
      let basePrefix = baseRoot.standardizedFileURL.path + "/"
      var usedRel = Set<String>()
      var staged: [URL] = []

      for (idx, fileURL) in files.enumerated() {
        let stdPath = fileURL.standardizedFileURL.path
        var relPath = stdPath.hasPrefix(basePrefix)
          ? String(stdPath.dropFirst(basePrefix.count))
          : "\(idx)_\(fileURL.lastPathComponent)"
        if !usedRel.insert(relPath).inserted {
          relPath = "\(idx)_\(fileURL.lastPathComponent)"
        }
        let destURL = targetDir.appendingPathComponent(relPath)
        keptRelPaths.insert("\(targetName)/\(relPath)")
        try IncrementalFileWriter.syncSymlinkOrCopy(from: fileURL, to: destURL)
        staged.append(destURL)
      }
      return staged
    }

    // 1. CrossUICore + CrossUIBridge + SwiftCompose + SwiftComposeAndroid from CrossSwift repo
    let uiCoreSrcDir = crossSwiftRoot.appendingPathComponent("Sources/CrossUICore")
    let uiCoreFiles = DirectoryWalker.collectFiles(under: uiCoreSrcDir, withExtension: "swift")
    guard !uiCoreFiles.isEmpty else {
      throw BuildBackendError.toolMissing(
        "Missing CrossUICore sources at '\(uiCoreSrcDir.path)'."
      )
    }
    _ = try stageFiles(uiCoreFiles, relativeTo: uiCoreSrcDir, into: "CrossUICore")

    let coreSrcDir = crossSwiftRoot.appendingPathComponent("Sources/CrossUIBridge")
    let coreFiles = DirectoryWalker.collectFiles(under: coreSrcDir, withExtension: "swift")
    guard !coreFiles.isEmpty else {
      throw BuildBackendError.toolMissing(
        "Missing CrossUIBridge sources at '\(coreSrcDir.path)'."
      )
    }
    _ = try stageFiles(coreFiles, relativeTo: coreSrcDir, into: "CrossUIBridge")

    let composeSrcDir = crossSwiftRoot.appendingPathComponent("Sources/SwiftCompose")
    let composeFiles = ["Runtime", "Generated"].flatMap {
      DirectoryWalker.collectFiles(under: composeSrcDir.appendingPathComponent($0), withExtension: "swift")
    }
    guard !composeFiles.isEmpty else {
      throw BuildBackendError.toolMissing(
        "Missing SwiftCompose sources at '\(composeSrcDir.path)'."
      )
    }
    _ = try stageFiles(composeFiles, relativeTo: composeSrcDir, into: "SwiftCompose")

    let cBridgeDir = crossSwiftRoot.appendingPathComponent("Sources/SwiftCompose/Android/JNI")
    let cBridgeC = cBridgeDir.appendingPathComponent("ComposeJNI.c")
    let cBridgeH = cBridgeDir.appendingPathComponent("include/CSwiftComposeAndroid.h")
    guard fm.fileExists(atPath: cBridgeC.path), fm.fileExists(atPath: cBridgeH.path) else {
      throw BuildBackendError.toolMissing(
        "Missing CSwiftComposeAndroid sources under '\(cBridgeDir.path)'."
      )
    }
    _ = try stageFiles([cBridgeC, cBridgeH], relativeTo: cBridgeDir, into: "CSwiftComposeAndroid")

    let hostDir = crossSwiftRoot.appendingPathComponent("Sources/SwiftCompose/Android")
    let hostSwift = hostDir.appendingPathComponent("AndroidHost.swift")
    guard fm.fileExists(atPath: hostSwift.path) else {
      throw BuildBackendError.toolMissing(
        "Missing AndroidHost.swift at '\(hostSwift.path)'."
      )
    }
    _ = try stageFiles([hostSwift], relativeTo: hostDir, into: "SwiftComposeAndroid")

    // 2. Local SwiftPM package targets (e.g. DazzUIMobile, filtered to pure-Swift sources)
    let localTargets = SwiftSourceUtilities.collectLocalPackageTargets(from: project, platform: .android)
    var localTargetNames: [String] = []
    for local in localTargets {
      _ = try stageFiles(local.swiftSources, relativeTo: local.sourceRoot, into: local.targetName)
      localTargetNames.append(local.targetName)
    }

    // 3. Internal Xcode targets (pure-Swift sources only)
    var internalTargetNames: [String] = []
    for internalTarget in project.internalTargets {
      let pureSources = SwiftSourceUtilities.filterPureSwiftSources(internalTarget.swiftSources, platform: .android)
      guard !pureSources.isEmpty else { continue }
      _ = try stageFiles(pureSources, relativeTo: project.projectRootURL, into: internalTarget.name)
      internalTargetNames.append(internalTarget.name)
    }

    // 4. Main app target pure-Swift sources + auto-generated AndroidEntry.swift if needed
    let mainTarget = project.mainTarget
    let androidPackageName = AndroidBuilder.sanitizedAndroidPackageName(from: mainTarget.bundleIdentifier)
    let selectedAppSources = try SwiftSourceUtilities.selectAppSources(
      for: mainTarget,
      platform: .android
    )
    let stagedAppSources = try stageFiles(
      selectedAppSources,
      relativeTo: project.projectRootURL,
      into: mainTarget.name
    )

    let entryText = renderEntrySwift(androidPackageName: androidPackageName)
    let generatedEntryURL = sourcesRoot.appendingPathComponent("\(mainTarget.name)/CrossSwiftEntry.swift")
    keptRelPaths.insert("\(mainTarget.name)/CrossSwiftEntry.swift")
    try IncrementalFileWriter.writeIfChanged(text: entryText, to: generatedEntryURL)

    IncrementalFileWriter.pruneStaleEntries(under: sourcesRoot, keeping: keptRelPaths)

    let manifestText = generatePackageManifest(
      project: project,
      localTargetNames: localTargetNames,
      internalTargetNames: internalTargetNames,
      configuration: configuration
    )
    try IncrementalFileWriter.writeIfChanged(
      text: manifestText,
      to: buildRoot.appendingPathComponent("Package.swift")
    )

    return StagedSwiftPackage(
      packageRoot: buildRoot,
      libraryName: mainTarget.executableName,
      androidPackageName: androidPackageName,
      stagedAppSources: stagedAppSources,
      generatedEntryURL: generatedEntryURL,
      localTargetNames: localTargetNames,
      manifestText: manifestText
    )
  }

  /// Compiles the staged `SwiftCompose` SwiftPM package into Android `jniLibs/<abi>/lib<Executable>.so`.
  public static func build(
    project: ResolvedXcodeProject,
    configuration: BuildConfiguration,
    buildRoot: URL,
    scratchDir: URL,
    crossSwiftRoot: URL,
    quiet: Bool = false
  ) throws -> AndroidBuildArtifacts {
    let fm = FileManager.default
    let androidSDK = AndroidBuilder.resolveAndroidSDK()
    let (ndkURL, llvmPrebuilt) = try AndroidBuilder.resolveAndroidNDK(
      sdkURL: androidSDK,
      crossSwiftRoot: crossSwiftRoot
    )
    let stripBin = llvmPrebuilt.appendingPathComponent("bin/llvm-strip")

    let (swiftTool, prefixArgs, androidSwiftSDK, sdksPath) = try AndroidBuilder.resolveAndroidToolchainAndSDK(
      preferredSDK: project.mainTarget.buildSettings["SWIFT_ANDROID_SDK"]
        ?? ProcessRunner.environmentValue("SWIFT_ANDROID_SDK"),
      preferredSDKsPath: project.mainTarget.buildSettings["SWIFTUI_ANDROID_SDKS_PATH"]
        ?? ProcessRunner.environmentValue("SWIFTUI_ANDROID_SDKS_PATH"),
      crossSwiftRoot: crossSwiftRoot
    )

    let staged = try stageSwiftPackage(
      project: project,
      configuration: configuration,
      buildRoot: buildRoot,
      crossSwiftRoot: crossSwiftRoot
    )

    let abis = AndroidBuilder.resolveAndroidABIs(for: project)
    let jniLibsDir = buildRoot.appendingPathComponent("jniLibs")
    try fm.createDirectory(at: jniLibsDir, withIntermediateDirectories: true)
    if let existingABIs = try? fm.contentsOfDirectory(atPath: jniLibsDir.path) {
      let activeABIs = Set(abis)
      for entry in existingABIs where !activeABIs.contains(entry) {
        try? fm.removeItem(at: jniLibsDir.appendingPathComponent(entry))
      }
    }

    let libName = staged.libraryName
    let apiLevelInt = AndroidBuilder.resolveAndroidAPILevel(for: project, defaultLevel: 28)
    let apiLevel = String(apiLevelInt)

    for abi in abis {
      let arch: String
      switch abi {
      case "arm64-v8a": arch = "aarch64"
      case "x86_64": arch = "x86_64"
      default:
        throw BuildBackendError.toolMissing(
          "Unsupported Android ABI '\(abi)' (supported: arm64-v8a, x86_64)."
        )
      }

      let abiScratch = scratchDir.appendingPathComponent("android-compose-\(abi)")
      try fm.createDirectory(at: abiScratch, withIntermediateDirectories: true)

      var buildArgs = prefixArgs + [
        "build",
        "--package-path", buildRoot.path,
        "--scratch-path", abiScratch.path,
        "--swift-sdk", androidSwiftSDK,
      ]
      if let sdksPath {
        buildArgs += ["--swift-sdks-path", sdksPath]
      }
      buildArgs += [
        "--triple", "\(arch)-unknown-linux-android\(apiLevel)",
        "--static-swift-stdlib",
        "--configuration", configuration.swiftPMFlag,
        "--product", libName,
      ]
      if configuration == .release {
        buildArgs += [
          "-Xswiftc", "-Osize",
          "-Xswiftc", "-Xllvm", "-Xswiftc", "-function-sections",
          "-Xswiftc", "-Xllvm", "-Xswiftc", "-data-sections",
          "-Xcc", "-Oz",
          "-Xcc", "-ffunction-sections",
          "-Xcc", "-fdata-sections",
        ]
      }

      let logURL = buildRoot.appendingPathComponent("swift-compose-android-\(abi).log")
      if !quiet {
        ProcessRunner.writeStdoutLine(
          "Building Android SwiftCompose \(abi) target \(libName) (\(configuration.rawValue)) — log: \(logURL.path)"
        )
      }
      let swiftEnv = [
        "ANDROID_NDK_HOME": ndkURL.path,
        "ANDROID_NDK_ROOT": ndkURL.path,
      ]
      let buildResult = try ProcessRunner.run(
        executable: swiftTool,
        arguments: buildArgs,
        workingDirectory: buildRoot,
        environmentOverrides: swiftEnv,
        logFile: logURL,
        echoOutput: !quiet
      )
      if buildResult.exitCode != 0 {
        throw ProcessRunnerError.commandFailed(
          command: "\(swiftTool.path) \(buildArgs.joined(separator: " "))",
          exitCode: buildResult.exitCode,
          output: buildResult.stdout
        )
      }

      let binPathResult = try ProcessRunner.run(
        executable: swiftTool,
        arguments: buildArgs + ["--show-bin-path"],
        workingDirectory: buildRoot,
        environmentOverrides: swiftEnv
      )
      if binPathResult.exitCode != 0 {
        throw ProcessRunnerError.commandFailed(
          command: "\(swiftTool.path) ... --show-bin-path",
          exitCode: binPathResult.exitCode,
          output: binPathResult.stdout + "\n" + binPathResult.stderr
        )
      }
      let binDirPath = binPathResult.stdout
        .split(whereSeparator: \.isNewline)
        .last
        .map(String.init)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let builtSO = URL(fileURLWithPath: binDirPath).appendingPathComponent("lib\(libName).so")
      guard fm.fileExists(atPath: builtSO.path) else {
        throw BuildBackendError.binaryMissing(builtSO.path)
      }

      let abiOutDir = jniLibsDir.appendingPathComponent(abi)
      try fm.createDirectory(at: abiOutDir, withIntermediateDirectories: true)

      let strippedSO = abiOutDir.appendingPathComponent("lib\(libName).so")
      try AndroidBuilder.runStripIfNeeded(stripBin: stripBin, input: builtSO, output: strippedSO)

      let cxxShared = llvmPrebuilt.appendingPathComponent(
        "sysroot/usr/lib/\(arch)-linux-android/libc++_shared.so"
      )
      guard fm.fileExists(atPath: cxxShared.path) else {
        throw BuildBackendError.binaryMissing(cxxShared.path)
      }
      let strippedCxx = abiOutDir.appendingPathComponent("libc++_shared.so")
      try AndroidBuilder.runStripIfNeeded(stripBin: stripBin, input: cxxShared, output: strippedCxx)
    }

    return AndroidBuildArtifacts(
      jniLibsDirectory: jniLibsDir,
      abis: abis,
      libraryName: libName,
      androidPackageName: staged.androidPackageName,
      configuration: configuration,
      androidSDKURL: androidSDK,
      androidNDKURL: ndkURL,
      apiLevel: apiLevelInt,
      usesSwiftCompose: true
    )
  }

  /// Stages the Jetpack Compose Material 3 Gradle project and assembles the APK
  /// when Gradle wrapper, Android SDK, and JDK are available.
  public static func stageProject(
    project: ResolvedXcodeProject,
    androidArtifacts: AndroidBuildArtifacts,
    compiledAssets: CompiledAssets,
    crossSwiftRoot: URL,
    destinationDir: URL,
    quiet: Bool = false
  ) throws -> URL? {
    let fm = FileManager.default
    let target = project.mainTarget
    let displayName = target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName
    let pkg = androidArtifacts.androidPackageName
    let pkgRelPath = pkg.replacingOccurrences(of: ".", with: "/")
    let versionCode = Int(target.buildVersion.prefix(while: { $0.isNumber })) ?? 1

    let appDir = destinationDir.appendingPathComponent("app")
    let mainDir = appDir.appendingPathComponent("src/main")
    let kotlinRoot = mainDir.appendingPathComponent("kotlin")
    let appKotlinDir = kotlinRoot.appendingPathComponent(pkgRelPath)
    let composeKotlinDest = kotlinRoot.appendingPathComponent("dev/crossswiftui/compose")
    let jniLibsDest = mainDir.appendingPathComponent("jniLibs")
    let resValuesDir = mainDir.appendingPathComponent("res/values")
    let resMipmapDir = mainDir.appendingPathComponent("res/mipmap-xxhdpi")

    for dir in [appKotlinDir, composeKotlinDest, resValuesDir, resMipmapDir] {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    // Remove Groovy Gradle files if the directory was previously staged for SwiftUI.
    for stale in [
      destinationDir.appendingPathComponent("settings.gradle"),
      appDir.appendingPathComponent("build.gradle"),
      kotlinRoot.appendingPathComponent("dev/crossswiftui/android"),
    ] where fm.fileExists(atPath: stale.path) {
      try? fm.removeItem(at: stale)
    }

    // Sync compiled jniLibs (<abi>/lib<Executable>.so + libc++_shared.so)
    try IncrementalFileWriter.syncDirectory(from: androidArtifacts.jniLibsDirectory, to: jniLibsDest)

    // Copy verbatim GeneratedDispatcher.kt and ComposeBridge.kt from Sources/SwiftCompose/Android/Kotlin/
    let composeKotlinSrc = crossSwiftRoot.appendingPathComponent(
      "Sources/SwiftCompose/Android/Kotlin"
    )
    for ktFile in ["GeneratedDispatcher.kt", "ComposeBridge.kt"] {
      let src = composeKotlinSrc.appendingPathComponent(ktFile)
      guard fm.fileExists(atPath: src.path) else {
        throw BuildBackendError.toolMissing(
          "Missing SwiftCompose Android Kotlin source at '\(src.path)'."
        )
      }
      try IncrementalFileWriter.copyFileIfChanged(
        from: src,
        to: composeKotlinDest.appendingPathComponent(ktFile)
      )
    }

    // Copy app icon if compiled
    let iconSource = compiledAssets.resourcesDirectory.appendingPathComponent("AppIcon.png")
    let hasLauncherIcon = fm.fileExists(atPath: iconSource.path)
    if hasLauncherIcon {
      try IncrementalFileWriter.copyFileIfChanged(
        from: iconSource,
        to: resMipmapDir.appendingPathComponent("ic_launcher.png")
      )
    }

    let gradlewURL = try AndroidBuilder.stageGradleWrapper(from: crossSwiftRoot, to: destinationDir)

    try IncrementalFileWriter.writeIfChanged(
      text: """
      pluginManagement {
          repositories {
              google()
              mavenCentral()
              gradlePluginPortal()
          }
      }

      dependencyResolutionManagement {
          repositories {
              google()
              mavenCentral()
          }
      }

      rootProject.name = "\(CodegenEscaping.kotlinString(target.productName))"
      include(":app")
      """,
      to: destinationDir.appendingPathComponent("settings.gradle.kts")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      android.useAndroidX=true
      org.gradle.jvmargs=-Xmx2g -Dfile.encoding=UTF-8
      """,
      to: destinationDir.appendingPathComponent("gradle.properties")
    )

    if let sdkURL = androidArtifacts.androidSDKURL {
      let escapedSDK = sdkURL.path.replacingOccurrences(of: "\\", with: "\\\\")
      try IncrementalFileWriter.writeIfChanged(
        text: "sdk.dir=\(escapedSDK)\n",
        to: destinationDir.appendingPathComponent("local.properties")
      )
    }

    let abiLines = androidArtifacts.abis
      .map { "        ndk.abiFilters.add(\"\(CodegenEscaping.kotlinString($0))\")" }
      .joined(separator: "\n")

    try IncrementalFileWriter.writeIfChanged(
      text: """
      import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

      plugins {
          id("com.android.application") version "9.0.1"
          id("org.jetbrains.kotlin.plugin.compose") version "2.2.10"
      }

      android {
          namespace = "\(CodegenEscaping.kotlinString(pkg))"
          compileSdk = 36

          defaultConfig {
              applicationId = "\(CodegenEscaping.kotlinString(pkg))"
              minSdk = \(androidArtifacts.apiLevel)
              targetSdk = 36
              versionCode = \(versionCode)
              versionName = "\(CodegenEscaping.kotlinString(target.marketingVersion))"
      \(abiLines)
          }

          buildTypes {
              release {
                  signingConfig = signingConfigs.getByName("debug")
              }
          }

          compileOptions {
              sourceCompatibility = JavaVersion.VERSION_17
              targetCompatibility = JavaVersion.VERSION_17
          }

          buildFeatures {
              compose = true
          }
      }

      tasks.withType<KotlinCompile>().configureEach {
          compilerOptions {
              allWarningsAsErrors.set(true)
          }
      }

      dependencies {
          implementation(platform("androidx.compose:compose-bom:2026.03.01"))
          implementation("androidx.compose.material3:material3")
          implementation("androidx.activity:activity-compose:1.11.0")
      }
      """,
      to: appDir.appendingPathComponent("build.gradle.kts")
    )

    let iconAttr = hasLauncherIcon ? "\n        android:icon=\"@mipmap/ic_launcher\"" : ""
    try IncrementalFileWriter.writeIfChanged(
      text: """
      <?xml version="1.0" encoding="utf-8"?>
      <manifest xmlns:android="http://schemas.android.com/apk/res/android">
          <application
              android:label="@string/app_name"\(iconAttr)
              android:theme="@style/AppTheme">
              <activity
                  android:name=".MainActivity"
                  android:launchMode="singleTop"
                  android:exported="true"
                  android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|uiMode|keyboard|keyboardHidden|density"
                  android:windowSoftInputMode="adjustResize">
                  <intent-filter>
                      <action android:name="android.intent.action.MAIN" />
                      <category android:name="android.intent.category.LAUNCHER" />
                  </intent-filter>
              </activity>
          </application>
      </manifest>
      """,
      to: mainDir.appendingPathComponent("AndroidManifest.xml")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      <?xml version="1.0" encoding="utf-8"?>
      <resources>
          <string name="app_name">\(CodegenEscaping.xml(displayName))</string>
      </resources>
      """,
      to: resValuesDir.appendingPathComponent("strings.xml")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      <?xml version="1.0" encoding="utf-8"?>
      <resources>
          <style name="AppTheme" parent="android:style/Theme.Material.Light.NoActionBar">
              <item name="android:windowLayoutInDisplayCutoutMode">shortEdges</item>
          </style>
      </resources>
      """,
      to: resValuesDir.appendingPathComponent("styles.xml")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: renderMainActivityKotlin(
        androidPackageName: pkg,
        libraryName: androidArtifacts.libraryName,
        logTag: target.productName
      ),
      to: appKotlinDir.appendingPathComponent("MainActivity.kt")
    )

    // Assemble APK automatically when Gradle wrapper, Android SDK, and Java are available
    let javaHome = AndroidBuilder.resolveJavaHome()
    let hasJava = javaHome != nil || ProcessRunner.findExecutable(named: ["java"]) != nil
    guard fm.isExecutableFile(atPath: gradlewURL.path),
          androidArtifacts.androidSDKURL != nil,
          hasJava
    else {
      return nil
    }

    let isRelease = androidArtifacts.configuration == .release
    let gradleTask = isRelease ? ":app:assembleRelease" : ":app:assembleDebug"
    let variantDir = isRelease ? "release" : "debug"

    var gradleEnv: [String: String] = [:]
    if let sdkURL = androidArtifacts.androidSDKURL {
      gradleEnv["ANDROID_HOME"] = sdkURL.path
      gradleEnv["ANDROID_SDK_ROOT"] = sdkURL.path
    }
    gradleEnv["ANDROID_NDK_HOME"] = androidArtifacts.androidNDKURL.path
    if let javaHome {
      gradleEnv["JAVA_HOME"] = javaHome.path
    }

    if !quiet {
      ProcessRunner.writeStdoutLine("Assembling Android SwiftCompose APK (\(gradleTask))...")
    }
    let gradleResult = try ProcessRunner.run(
      executable: gradlewURL,
      arguments: [gradleTask, "--no-daemon", "--console=plain"],
      workingDirectory: destinationDir,
      environmentOverrides: gradleEnv,
      echoOutput: !quiet
    )
    if gradleResult.exitCode != 0 {
      throw ProcessRunnerError.commandFailed(
        command: "\(gradlewURL.path) \(gradleTask) --no-daemon",
        exitCode: gradleResult.exitCode,
        output: gradleResult.stdout + "\n" + gradleResult.stderr
      )
    }

    let builtAPK = appDir.appendingPathComponent("build/outputs/apk/\(variantDir)/app-\(variantDir).apk")
    guard fm.fileExists(atPath: builtAPK.path) else {
      return nil
    }
    let stagedAPK = destinationDir.appendingPathComponent("\(target.productName).apk")
    try IncrementalFileWriter.copyFileIfChanged(from: builtAPK, to: stagedAPK)
    return stagedAPK
  }

  public static func renderMainActivityKotlin(
    androidPackageName: String,
    libraryName: String,
    logTag: String
  ) -> String {
    let escapedLib = CodegenEscaping.kotlinString(libraryName)
    let escapedTag = CodegenEscaping.kotlinString(logTag)
    return """
    package \(androidPackageName)

    import android.graphics.Color as AndroidColor
    import android.os.Build
    import android.os.Bundle
    import android.os.Handler
    import android.os.Looper
    import android.util.Log
    import android.view.WindowManager
    import androidx.activity.ComponentActivity
    import androidx.activity.SystemBarStyle
    import androidx.activity.compose.setContent
    import androidx.activity.enableEdgeToEdge
    import androidx.compose.runtime.LaunchedEffect
    import androidx.compose.runtime.getValue
    import androidx.compose.runtime.mutableStateOf
    import androidx.compose.runtime.setValue
    import androidx.core.view.WindowCompat
    import androidx.lifecycle.ViewModel
    import androidx.lifecycle.ViewModelProvider
    import dev.crossswiftui.compose.ComposeSchema
    import dev.crossswiftui.compose.ComposeRoot
    import dev.crossswiftui.compose.ComposeWireStore
    import dev.crossswiftui.compose.ComposeBridge
    import java.util.concurrent.atomic.AtomicBoolean

    class MainActivity : ComponentActivity() {
        // Applying a system colour overlay can recreate the Activity. Only the
        // Swift session survives. The store and UI callback belong to this Activity.
        class SessionModel : ViewModel() {
            var handle = 0L

            override fun onCleared() {
                val owned = handle
                handle = 0L
                if (owned != 0L) ComposeBridge.nativeDestroy(owned)
            }
        }

        // The lifecycle can clear the ViewModel before Activity.onDestroy.
        // Never cache the native pointer independently of its owner.
        private var session: SessionModel? = null
        private val nativeHandle: Long get() = session?.handle ?: 0L
        private val store = ComposeWireStore()
        private var activeDarkTheme by mutableStateOf(false)
        private val mainHandler = Handler(Looper.getMainLooper())
        private val refreshQueued = AtomicBoolean(false)

        override fun onCreate(savedInstanceState: Bundle?) {
            enableEdgeToEdge(
                statusBarStyle = SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT),
                navigationBarStyle = SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT),
            )
            super.onCreate(savedInstanceState)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.attributes = window.attributes.apply {
                    layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                window.attributes = window.attributes.apply {
                    layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                window.isNavigationBarContrastEnforced = false
            }

            val session = ViewModelProvider(this)[SessionModel::class.java]
            if (session.handle == 0L) session.handle = nativeCreate()
            this.session = session
            val swiftSchemaJson = ComposeBridge.nativeSchemaJson(nativeHandle)
            val hostOk = store.validateHandshake(swiftSchemaJson)
            val swiftError = ComposeBridge.nativeValidateHandshake(
                nativeHandle,
                ComposeSchema.hostSchemaJson(),
            )
            if (!hostOk || swiftError != null) {
                Log.e(TAG, "Schema handshake failed: hostOk=$hostOk swiftError=$swiftError")
            } else {
                Log.i(TAG, "Schema handshake passed: ${ComposeSchema.TOOLKIT_ID} v${ComposeSchema.SCHEMA_VERSION}")
                ComposeBridge.updateSystemTheme(nativeHandle, this)
                ComposeBridge.nativeSetRefreshCallback(nativeHandle, Runnable {
                    if (refreshQueued.compareAndSet(false, true)) {
                        mainHandler.post {
                            refreshQueued.set(false)
                            if (nativeHandle != 0L && !store.terminated) {
                                val batchJson = ComposeBridge.nativeRenderIfNeeded(nativeHandle)
                                if (batchJson != null) {
                                    store.applyBatchJson(batchJson)
                                }
                            }
                        }
                    }
                })
                val initialBatch = ComposeBridge.nativeRender(nativeHandle, true)
                store.applyBatchJson(initialBatch)
            }

            setContent {
                val isDark = activeDarkTheme
                LaunchedEffect(isDark) {
                    val style = if (isDark) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    }
                    enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        window.isNavigationBarContrastEnforced = false
                    }
                    WindowCompat.getInsetsController(window, window.decorView).apply {
                        isAppearanceLightStatusBars = !isDark
                        isAppearanceLightNavigationBars = !isDark
                    }
                }

                ComposeRoot(
                    store = store,
                    onEventJson = { eventJson ->
                        if (nativeHandle != 0L && !store.terminated) {
                            val batchJson = ComposeBridge.nativeDispatchEvent(nativeHandle, eventJson)
                            store.applyBatchJson(batchJson)
                        }
                    },
                    onThemeModeChange = { dark ->
                        if (activeDarkTheme != dark) {
                            activeDarkTheme = dark
                        }
                    },
                )
            }
        }

        override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
            super.onConfigurationChanged(newConfig)
            if (nativeHandle != 0L && !store.terminated) ComposeBridge.updateSystemTheme(nativeHandle, this)
        }

        override fun onResume() {
            super.onResume()
            // System colour overlays can change while the app is in the background.
            if (nativeHandle != 0L && !store.terminated) ComposeBridge.updateSystemTheme(nativeHandle, this)
        }

        override fun onStart() {
            super.onStart()
            store.active = true
        }

        override fun onStop() {
            store.active = false
            super.onStop()
        }

        override fun onDestroy() {
            store.dispose()
            val attached = nativeHandle
            session = null
            if (attached != 0L) ComposeBridge.nativeSetRefreshCallback(attached, null)
            super.onDestroy()
        }

        private external fun nativeCreate(): Long

        companion object {
            private const val TAG = "\(escapedTag)"

            init {
                System.loadLibrary("\(escapedLib)")
            }
        }
    }
    """
  }
}
