import Foundation

public struct BuiltTargetArtifacts: Sendable {
  public let targetPlatform: TargetPlatform
  public let architecture: TargetArchitecture
  public let executableURL: URL
  public let buildDirectory: URL
  public let scratchDirectory: URL
  public let compiledAssets: CompiledAssets
  public let swiftExecutableURL: URL
  public let crossSwiftRoot: URL
  public let wasmPackageDirectory: URL?
  public let wasmWindowHostDirectory: URL?
  public let harmonyArtifacts: HarmonyBuildArtifacts?
  public let androidArtifacts: AndroidBuildArtifacts?
  public let adaptedRemotePackageDirectories: [URL]

  public init(
    targetPlatform: TargetPlatform,
    architecture: TargetArchitecture,
    executableURL: URL,
    buildDirectory: URL,
    scratchDirectory: URL,
    compiledAssets: CompiledAssets,
    swiftExecutableURL: URL,
    crossSwiftRoot: URL,
    wasmPackageDirectory: URL?,
    wasmWindowHostDirectory: URL? = nil,
    harmonyArtifacts: HarmonyBuildArtifacts?,
    androidArtifacts: AndroidBuildArtifacts? = nil,
    adaptedRemotePackageDirectories: [URL] = []
  ) {
    self.targetPlatform = targetPlatform
    self.architecture = architecture
    self.executableURL = executableURL
    self.buildDirectory = buildDirectory
    self.scratchDirectory = scratchDirectory
    self.compiledAssets = compiledAssets
    self.swiftExecutableURL = swiftExecutableURL
    self.crossSwiftRoot = crossSwiftRoot
    self.wasmPackageDirectory = wasmPackageDirectory
    self.wasmWindowHostDirectory = wasmWindowHostDirectory
    self.harmonyArtifacts = harmonyArtifacts
    self.androidArtifacts = androidArtifacts
    self.adaptedRemotePackageDirectories = adaptedRemotePackageDirectories
  }
}

public enum BuildBackendError: Error, LocalizedError {
  case crossSwiftNotFound
  case nativeAPINotFound(String)
  case toolMissing(String)
  case binaryMissing(String)

  public var errorDescription: String? {
    switch self {
    case .crossSwiftNotFound:
      return "Could not locate CrossSwiftUI checkout; pass --crossswift-path or set CROSS_SWIFTUI_PATH"
    case .nativeAPINotFound(let hint):
      return "Could not locate NativeAPI Swift binding (\(hint)); pass --nativeapi-path or set NATIVEAPI_SWIFT_PATH"
    case .toolMissing(let detail):
      return detail
    case .binaryMissing(let path):
      return "Built executable was not produced at '\(path)'"
    }
  }
}

public final class SwiftPMBackend {
  private let wasmToolchainLock = NSLock()
  private var cachedWasmToolchain: [String: (executable: URL, prefixArgs: [String], sdkID: String)] = [:]

  public init() {}

  public func build(
    project: ResolvedXcodeProject,
    platform: TargetPlatform,
    configuration: BuildConfiguration,
    derivedDataURL: URL,
    options: XcodeBuildOptions,
    overrideFingerprint: String? = nil
  ) throws -> BuiltTargetArtifacts {
    let fm = FileManager.default
    let modules = SwiftSourceUtilities.nativeImports(in: project, for: platform)
    try SwiftSourceUtilities.validateNativeImports(modules, for: platform)
    let crossSwiftRoot = try Self.resolveCrossSwiftRoot(explicit: options.crossSwiftPath)
    let nativeAPISwiftRoot: URL?
    if platform == .android || (platform == .harmonyos && modules.contains("SwiftArkUI")) {
      nativeAPISwiftRoot = nil
    } else if platform == .wasm {
      nativeAPISwiftRoot = try? Self.resolveNativeAPISwiftRoot(
        explicit: options.nativeAPISwiftPath,
        crossSwiftRoot: crossSwiftRoot
      )
    } else {
      nativeAPISwiftRoot = try Self.resolveNativeAPISwiftRoot(
        explicit: options.nativeAPISwiftPath,
        crossSwiftRoot: crossSwiftRoot
      )
    }

    if platform == .windows, let nativeAPISwiftRoot {
      try ensureWindowsNativeAPICoreJunction(nativeAPISwiftRoot: nativeAPISwiftRoot)
    }

    let buildRoot = resolveBuildDirectory(
      project: project,
      platform: platform,
      configuration: configuration,
      derivedDataURL: derivedDataURL,
      scratchDirectory: options.scratchDirectory,
      overrideFingerprint: overrideFingerprint
    )
    // A package requires an explicit opt-in, so its mode is known before adaptation.
    // Keep full-mode modules (especially Darwin) out of canImport checks in slim builds.
    let foundationMode = Self.resolveFoundationMode(for: project, platform: platform)
    let desktopEssentials = (platform == .windows || platform == .linux) && foundationMode == .essentials
    let scratchDir = buildRoot.appendingPathComponent(desktopEssentials ? ".be" : ".b")
    try fm.createDirectory(at: buildRoot, withIntermediateDirectories: true)
    try fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

    let assetsStaging = buildRoot.appendingPathComponent("AssetsStaging")
    try fm.createDirectory(at: assetsStaging, withIntermediateDirectories: true)
    if !options.quiet {
      ProcessRunner.writeStdoutLine("Compiling assets and resources...")
    }
    let assetCompiler = AssetAndIconCompiler()
    let compiledAssets = try assetCompiler.compile(
      project: project, stagingRoot: assetsStaging, platform: platform
    )

    if platform == .harmonyos {
      if modules.contains("SwiftArkUI") {
        let harmony = try SwiftArkUIBuilder.build(
          project: project,
          configuration: configuration,
          buildRoot: buildRoot,
          compiledAssets: compiledAssets,
          crossSwiftRoot: crossSwiftRoot,
          quiet: options.quiet
        )
        let swiftExe = (try? locateSwiftExecutable()) ?? URL(fileURLWithPath: "/usr/bin/swift")
        return BuiltTargetArtifacts(
          targetPlatform: .harmonyos,
          architecture: .arm64,
          executableURL: harmony.appObjectURL,
          buildDirectory: buildRoot,
          scratchDirectory: scratchDir,
          compiledAssets: compiledAssets,
          swiftExecutableURL: swiftExe,
          crossSwiftRoot: crossSwiftRoot,
          wasmPackageDirectory: nil,
          harmonyArtifacts: harmony,
          adaptedRemotePackageDirectories: []
        )
      }
      guard let nativeAPISwiftRoot else {
        throw BuildBackendError.nativeAPINotFound(crossSwiftRoot.deletingLastPathComponent().path)
      }
      let adaptedPackages = try prepareAdaptedPackages(
        project: project,
        platform: platform,
        buildRoot: buildRoot,
        crossSwiftRoot: crossSwiftRoot,
        nativeAPISwiftRoot: nativeAPISwiftRoot,
        quiet: options.quiet
      )
      var dependencyRoots: [URL] = []
      var seenRoots = Set<String>()
      let cacheRoot = buildRoot.deletingLastPathComponent().appendingPathComponent("AdaptedPackageCache")
      for remote in project.remotePackages {
        if let adapted = adaptedPackages.remote[remote.id] {
          if seenRoots.insert(adapted.standardizedFileURL.path).inserted {
            dependencyRoots.append(adapted)
          }
        } else if let checkout = try? PackageDependencyAdapter.checkoutRemotePackage(
          remote,
          cacheRoot: cacheRoot,
          echoOutput: !options.quiet
        ) {
          if seenRoots.insert(checkout.standardizedFileURL.path).inserted {
            dependencyRoots.append(checkout)
          }
        }
      }
      for adaptedURL in adaptedPackages.remote.values {
        if seenRoots.insert(adaptedURL.standardizedFileURL.path).inserted {
          dependencyRoots.append(adaptedURL)
        }
      }
      for local in project.localPackages {
        let root = adaptedPackages.local[local.id] ?? local.path
        if seenRoots.insert(root.standardizedFileURL.path).inserted {
          dependencyRoots.append(root)
        }
      }
      let harmony = try HarmonyBuilder.build(
        project: project,
        configuration: configuration,
        buildRoot: buildRoot,
        compiledAssets: compiledAssets,
        crossSwiftRoot: crossSwiftRoot,
        nativeAPISwiftRoot: nativeAPISwiftRoot,
        dependencyPackages: dependencyRoots,
        quiet: options.quiet
      )
      let swiftExe = (try? locateSwiftExecutable()) ?? URL(fileURLWithPath: "/usr/bin/swift")
      return BuiltTargetArtifacts(
        targetPlatform: .harmonyos,
        architecture: .arm64,
        executableURL: harmony.appObjectURL,
        buildDirectory: buildRoot,
        scratchDirectory: scratchDir,
        compiledAssets: compiledAssets,
        swiftExecutableURL: swiftExe,
        crossSwiftRoot: crossSwiftRoot,
        wasmPackageDirectory: nil,
        harmonyArtifacts: harmony,
        adaptedRemotePackageDirectories: Array(adaptedPackages.remote.values)
      )
    }

    if platform == .android && modules.contains("SwiftCompose") {
      let android = try SwiftComposeBuilder.build(
        project: project,
        configuration: configuration,
        buildRoot: buildRoot,
        scratchDir: scratchDir,
        crossSwiftRoot: crossSwiftRoot,
        quiet: options.quiet
      )
      let firstAbi = android.abis.first ?? "arm64-v8a"
      let primarySO = android.jniLibsDirectory
        .appendingPathComponent("\(firstAbi)/lib\(android.libraryName).so")
      let swiftExe = (try? locateSwiftExecutable()) ?? URL(fileURLWithPath: "/usr/bin/swift")
      return BuiltTargetArtifacts(
        targetPlatform: .android,
        architecture: firstAbi == "x86_64" ? .x64 : .arm64,
        executableURL: primarySO,
        buildDirectory: buildRoot,
        scratchDirectory: scratchDir,
        compiledAssets: compiledAssets,
        swiftExecutableURL: swiftExe,
        crossSwiftRoot: crossSwiftRoot,
        wasmPackageDirectory: nil,
        harmonyArtifacts: nil,
        androidArtifacts: android,
        adaptedRemotePackageDirectories: []
      )
    }

    var compiledResURL: URL?
    if platform == .windows, let rcURL = compiledAssets.windowsResourceScriptURL {
      if !options.quiet {
        ProcessRunner.writeStdoutLine("Compiling Windows resources...")
      }
      compiledResURL = try compileWindowsResources(rcURL: rcURL, echoOutput: !options.quiet)
    }

    let adaptedPackages = try prepareAdaptedPackages(
      desktopEssentials: desktopEssentials,
      project: project,
      platform: platform,
      buildRoot: buildRoot,
      crossSwiftRoot: crossSwiftRoot,
      nativeAPISwiftRoot: nativeAPISwiftRoot,
      quiet: options.quiet
    )
    let adaptedPackageImports = Self.collectExternalPackageImports(
      project: project,
      adaptedRemotePackages: adaptedPackages.remote,
      adaptedLocalPackages: adaptedPackages.local,
      platform: platform
    )
    let useWasmWindowHost =
      platform == .wasm
      && Self.shouldEnableWasmWindowHost(for: project, nativeAPISwiftRoot: nativeAPISwiftRoot)

    try stageSources(
      project: project,
      platform: platform,
      generatedAssetSymbolsURL: compiledAssets.generatedSymbolsSwiftURL,
      buildRoot: buildRoot,
      foundationMode: foundationMode
    )

    let consoleSubsystem = options.consoleSubsystem
      || (project.mainTarget.buildSettings["CROSS_SWIFTUI_CONSOLE_SUBSYSTEM"]?.uppercased() == "YES")
    let manifestText = generatePackageManifest(
      project: project,
      platform: platform,
      configuration: configuration,
      consoleSubsystem: consoleSubsystem,
      crossSwiftRoot: crossSwiftRoot,
      nativeAPISwiftRoot: nativeAPISwiftRoot,
      compiledResourceURL: compiledResURL,
      adaptedRemotePackages: adaptedPackages.remote,
      adaptedLocalPackages: adaptedPackages.local,
      foundationMode: foundationMode,
      useWasmWindowHost: useWasmWindowHost
    )
    let packageSwiftURL = buildRoot.appendingPathComponent("Package.swift")
    try IncrementalFileWriter.writeIfChanged(text: manifestText, to: packageSwiftURL)

    if platform == .android {
      let android = try AndroidBuilder.build(
        project: project,
        configuration: configuration,
        buildRoot: buildRoot,
        scratchDir: scratchDir,
        crossSwiftRoot: crossSwiftRoot,
        quiet: options.quiet
      )
      let firstAbi = android.abis.first ?? "arm64-v8a"
      let primarySO = android.jniLibsDirectory
        .appendingPathComponent("\(firstAbi)/lib\(android.libraryName).so")
      let swiftExe = (try? locateSwiftExecutable()) ?? URL(fileURLWithPath: "/usr/bin/swift")
      return BuiltTargetArtifacts(
        targetPlatform: .android,
        architecture: firstAbi == "x86_64" ? .x64 : .arm64,
        executableURL: primarySO,
        buildDirectory: buildRoot,
        scratchDirectory: scratchDir,
        compiledAssets: compiledAssets,
        swiftExecutableURL: swiftExe,
        crossSwiftRoot: crossSwiftRoot,
        wasmPackageDirectory: nil,
        harmonyArtifacts: nil,
        androidArtifacts: android,
        adaptedRemotePackageDirectories: Array(adaptedPackages.remote.values)
      )
    }

    if platform == .wasm {
      let (swiftTool, prefixArgs, wasmSDK) = try resolveWasmToolchainAndSDK(
        preferredSDK: project.mainTarget.buildSettings["SWIFT_WASM_SDK"]
          ?? ProcessRunner.environmentValue("SWIFT_WASM_SDK")
      )
      let webHost = useWasmWindowHost ? Self.windowHostDirectory(nativeAPISwiftRoot) : nil
      let windowFlags = webHost == nil ? [] : ["-Xcc", "-DNATIVEAPI_WASI_WEB"]
      var releaseSizeFlags: [String] = []
      if configuration == .release {
        releaseSizeFlags = [
          "-Xswiftc", "-Osize",
          "-Xswiftc", "-Xllvm", "-Xswiftc", "-function-sections",
          "-Xswiftc", "-Xllvm", "-Xswiftc", "-data-sections",
          "-Xcc", "-Oz",
          "-Xcc", "-ffunction-sections",
          "-Xcc", "-fdata-sections",
          "-Xcxx", "-Oz",
          "-Xcxx", "-ffunction-sections",
          "-Xcxx", "-fdata-sections",
        ]
      }
      var jsPluginArgs = [
        "js",
        "--product", project.mainTarget.executableName,
        "-c", configuration.swiftPMFlag,
      ]
      if configuration == .release {
        // ApplicationStager runs wasm-opt with the browser target features.
        jsPluginArgs.append("--no-optimize")
      }
      let jsArgs = prefixArgs + [
        "package",
        "--package-path", buildRoot.path,
        "--scratch-path", scratchDir.path,
        "--swift-sdk", wasmSDK,
      ] + windowFlags + releaseSizeFlags + jsPluginArgs
      let logURL = buildRoot.appendingPathComponent("swift-wasm-build.log")
      // NativeAPI links FoundationEssentials on WASI, so avoid mixing
      // CROSS_SWIFTUI_ZERO_FOUNDATION's custom Data/String.Encoding types with it.
      let effectiveFoundationMode: FoundationMode =
        (webHost != nil && foundationMode == .none) ? .essentials : foundationMode
      let defaultAppearance = Self.resolveDefaultAppearance(for: project)
      var wasmEnv = [
        "CROSS_SWIFTUI_WEB": "1",
        "NATIVEAPI_WASI_WEB": webHost == nil ? "0" : "1",
        "CROSS_SWIFTUI_FOUNDATION": effectiveFoundationMode.rawValue,
        "CROSS_SWIFTUI_DEFAULT_APPEARANCE": defaultAppearance,
      ]
      let currentPath = ProcessRunner.environmentValue("PATH") ?? ""
      let extraBinDirs = ["/opt/homebrew/bin", "/usr/local/bin"].filter {
        !currentPath.split(separator: ":").contains(Substring($0))
      }
      if !extraBinDirs.isEmpty {
        wasmEnv["PATH"] = (extraBinDirs + [currentPath]).filter { !$0.isEmpty }.joined(separator: ":")
      }
      if let nativeAPISwiftRoot {
        wasmEnv["NATIVEAPI_SWIFT_PATH"] = nativeAPISwiftRoot.path
      }
      #if os(Windows)
        try ensureWindowsPackageToJSPatched(
          swiftTool: swiftTool,
          prefixArgs: prefixArgs,
          buildRoot: buildRoot,
          scratchDir: scratchDir,
          wasmEnv: wasmEnv,
          quiet: options.quiet
        )
      #endif
      if !options.quiet {
        ProcessRunner.writeStdoutLine(
          "Running swift package js (\(wasmSDK), \(configuration.rawValue)) — log: \(logURL.path)"
        )
      }
      var buildResult = try ProcessRunner.run(
        executable: swiftTool,
        arguments: jsArgs,
        workingDirectory: buildRoot,
        environmentOverrides: wasmEnv,
        logFile: logURL,
        echoOutput: !options.quiet
      )
      #if os(Windows)
        if buildResult.exitCode != 0,
           let linkedWasm = try tryWindowsWasmLinkFallback(
             buildOutput: buildResult.stdout,
             swiftTool: swiftTool,
             wasmSDK: wasmSDK,
             executableName: project.mainTarget.executableName,
             configuration: configuration,
             buildRoot: buildRoot,
             scratchDir: scratchDir,
             quiet: options.quiet
           )
        {
          var packageEnv = wasmEnv
          packageEnv["CROSS_SWIFTUI_PREBUILT_WASM"] = linkedWasm.path
          buildResult = try ProcessRunner.run(
            executable: swiftTool,
            arguments: jsArgs,
            workingDirectory: buildRoot,
            environmentOverrides: packageEnv,
            logFile: logURL,
            echoOutput: !options.quiet
          )
        }
      #endif
      if buildResult.exitCode != 0 {
        throw ProcessRunnerError.commandFailed(
          command: "\(swiftTool.path) \(jsArgs.joined(separator: " "))",
          exitCode: buildResult.exitCode,
          output: buildResult.stdout
        )
      }
      let wasmPkgDir = scratchDir.appendingPathComponent("plugins/PackageToJS/outputs/Package")
      let indexJS = wasmPkgDir.appendingPathComponent("index.js")
      guard fm.fileExists(atPath: indexJS.path) else {
        throw BuildBackendError.binaryMissing(indexJS.path)
      }
      let wasmBinary = wasmPkgDir.appendingPathComponent("\(project.mainTarget.executableName).wasm")
      return BuiltTargetArtifacts(
        targetPlatform: .wasm,
        architecture: .wasm32,
        executableURL: fm.fileExists(atPath: wasmBinary.path) ? wasmBinary : indexJS,
        buildDirectory: buildRoot,
        scratchDirectory: scratchDir,
        compiledAssets: compiledAssets,
        swiftExecutableURL: swiftTool,
        crossSwiftRoot: crossSwiftRoot,
        wasmPackageDirectory: wasmPkgDir,
        wasmWindowHostDirectory: webHost,
        harmonyArtifacts: nil,
        adaptedRemotePackageDirectories: Array(adaptedPackages.remote.values) + Array(adaptedPackages.local.values)
      )
    }

    let swiftExe = try locateSwiftExecutable()
    let defaultAppearance = Self.resolveDefaultAppearance(for: project)
    var envOverrides: [String: String] = [
      "CROSS_SWIFTUI_FOUNDATION": foundationMode.rawValue,
      "CROSS_SWIFTUI_DEFAULT_APPEARANCE": defaultAppearance,
    ]
    if let nativeAPISwiftRoot {
      envOverrides["NATIVEAPI_SWIFT_PATH"] = nativeAPISwiftRoot.path
    }
    if let filter = Self.resolveNativeAPIModuleFilter(
      for: project,
      platform: platform,
      additionalImports: adaptedPackageImports,
      foundationMode: foundationMode
    ) {
      envOverrides[filter.key] = filter.value
    }
    var winui3Prepared: WinUI3ResolvedToolchain?
    if platform == .windows {
      if let devDir = ProcessRunner.environmentValue("DEVELOPER_DIR"), !devDir.isEmpty {
        envOverrides["DEVELOPER_DIR"] = devDir
      }
      if let resolved = try Self.prepareWindowsWinUI3IfAvailable(quiet: options.quiet) {
        winui3Prepared = resolved
        envOverrides["NATIVEAPI_ENABLE_WINUI3"] = "1"
        envOverrides["NATIVEAPI_WINAPPSDK_DIR"] = resolved.winAppSdkDir.path
        envOverrides["NATIVEAPI_WINUI3_PROJECTION_DIR"] = resolved.projectionDir.path
      }
    }

    var buildArgs = [
      "build",
      "-c", configuration.swiftPMFlag,
      "--package-path", buildRoot.path,
      "--scratch-path", scratchDir.path,
    ]
    if platform == .windows {
      buildArgs += [
        "--build-system", "native",
        "-debug-info-format", configuration == .release ? "none" : "codeview",
        "-Xcxx", "-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH",
      ]
    }
    if configuration == .release {
      buildArgs += [
        "-Xswiftc", "-Osize",
        "-Xswiftc", "-Xllvm", "-Xswiftc", "-function-sections",
        "-Xswiftc", "-Xllvm", "-Xswiftc", "-data-sections",
        "-Xcc", "-Oz",
        "-Xcc", "-ffunction-sections",
        "-Xcc", "-fdata-sections",
        "-Xcxx", "-Oz",
        "-Xcxx", "-ffunction-sections",
        "-Xcxx", "-fdata-sections",
      ]
    }
    let productArgs = buildArgs + ["--product", project.mainTarget.executableName]

    let logURL = buildRoot.appendingPathComponent("swift-build.log")
    if !options.quiet {
      ProcessRunner.writeStdoutLine(
        "Running swift build (\(platform.rawValue), \(configuration.rawValue)) — log: \(logURL.path)"
      )
    }
    let buildResult = try ProcessRunner.run(
      executable: swiftExe,
      arguments: productArgs,
      workingDirectory: buildRoot,
      environmentOverrides: envOverrides,
      logFile: logURL,
      echoOutput: !options.quiet
    )
    if buildResult.exitCode != 0 {
      throw ProcessRunnerError.commandFailed(
        command: "\(swiftExe.path) \(productArgs.joined(separator: " "))",
        exitCode: buildResult.exitCode,
        output: buildResult.stdout
      )
    }

    let binPathArgs = buildArgs + ["--show-bin-path"]
    let binResult = try ProcessRunner.run(
      executable: swiftExe,
      arguments: binPathArgs,
      workingDirectory: buildRoot,
      environmentOverrides: envOverrides
    )
    if binResult.exitCode != 0 {
      throw ProcessRunnerError.commandFailed(
        command: "\(swiftExe.path) \(binPathArgs.joined(separator: " "))",
        exitCode: binResult.exitCode,
        output: binResult.stdout + "\n" + binResult.stderr
      )
    }

    let binDirPath = binResult.stdout
      .split(whereSeparator: \.isNewline)
      .last
      .map(String.init)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let binDirURL = URL(fileURLWithPath: binDirPath)
    let exeFilename =
      platform == .windows
      ? "\(project.mainTarget.executableName).exe"
      : project.mainTarget.executableName
    let executableURL = binDirURL.appendingPathComponent(exeFilename)
    guard fm.fileExists(atPath: executableURL.path) else {
      throw BuildBackendError.binaryMissing(executableURL.path)
    }
    if platform == .windows, let winui3 = winui3Prepared {
      Self.stageWindowsWinUI3BootstrapDLL(from: winui3.bootstrapDllURL, into: binDirURL)
    }

    return BuiltTargetArtifacts(
      targetPlatform: platform,
      architecture: .currentHost,
      executableURL: executableURL,
      buildDirectory: buildRoot,
      scratchDirectory: scratchDir,
      compiledAssets: compiledAssets,
      swiftExecutableURL: swiftExe,
      crossSwiftRoot: crossSwiftRoot,
      wasmPackageDirectory: nil,
      harmonyArtifacts: nil,
      adaptedRemotePackageDirectories: desktopEssentials
        ? Array(adaptedPackages.remote.values) + Array(adaptedPackages.local.values) : []
    )
  }

  public static func resolveCrossSwiftRoot(explicit: URL?) throws -> URL {
    let fm = FileManager.default
    var candidates: [URL] = []
    if let explicit { candidates.append(explicit.standardizedFileURL) }
    if let envPath = ProcessRunner.environmentValue("CROSS_SWIFTUI_PATH"), !envPath.isEmpty {
      candidates.append(URL(fileURLWithPath: envPath).standardizedFileURL)
    }
    let fromFile = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    candidates.append(fromFile.standardizedFileURL)
    if let exeURL = Bundle.main.executableURL {
      var cursor = exeURL.resolvingSymlinksInPath().deletingLastPathComponent()
      for _ in 0..<5 {
        candidates.append(cursor)
        cursor = cursor.deletingLastPathComponent()
      }
    }
    var cwd = URL(fileURLWithPath: fm.currentDirectoryPath).standardizedFileURL
    for _ in 0..<6 {
      candidates.append(cwd)
      cwd = cwd.deletingLastPathComponent()
    }

    for candidate in candidates {
      let pkg = candidate.appendingPathComponent("Package.swift")
      let runtimeDir = candidate.appendingPathComponent("Sources/CrossSwiftUI")
      if fm.fileExists(atPath: pkg.path) && fm.fileExists(atPath: runtimeDir.path) {
        return candidate
      }
    }
    throw BuildBackendError.crossSwiftNotFound
  }

  static let windowHostFiles = ["window-host.js", "window-host.css"]

  // NativeAPI added clipboard and file dialogs independently of the window host.
  static func webHostFiles(in directory: URL) -> [String] {
    let optional = [
      "application-host.js",
      "clipboard-host.js",
      "file-dialog-host.js",
      "message-dialog-host.js",
      "url-opener-host.js",
    ]
    return windowHostFiles + optional.filter {
      FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
    }
  }

  // Support both the current CoreSources layout (`../../core/web`) and older
  // checkouts that kept a `Sources/CNativeAPI/core` symlink.
  static func windowHostDirectory(_ binding: URL?) -> URL? {
    guard let binding else { return nil }
    let candidates = [
      binding
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("core/web"),
      binding.appendingPathComponent("Sources/CNativeAPI/core/web"),
    ]
    for root in candidates {
      if windowHostFiles.allSatisfy({
        FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
      }) {
        return root
      }
    }
    return nil
  }

  public static func resolveNativeAPISwiftRoot(
    explicit: URL?,
    crossSwiftRoot: URL
  ) throws -> URL {
    let fm = FileManager.default
    var candidates: [URL] = []
    if let explicit { candidates.append(explicit.standardizedFileURL) }
    if let envPath = ProcessRunner.environmentValue("NATIVEAPI_SWIFT_PATH"), !envPath.isEmpty {
      candidates.append(URL(fileURLWithPath: envPath).standardizedFileURL)
    }
    let parentDir = crossSwiftRoot.deletingLastPathComponent()
    candidates.append(parentDir.appendingPathComponent("nativeapi/bindings/swift").standardizedFileURL)

    for candidate in candidates {
      let pkg = candidate.appendingPathComponent("Package.swift").path
      let legacyCoreSrc = candidate.appendingPathComponent("Sources/CNativeAPI/core/src").path
      let coreSources = candidate.appendingPathComponent("Sources/CNativeAPI/CoreSources").path
      let workspaceCoreSrc = candidate
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("core/src")
        .path
      let hasCore = fm.fileExists(atPath: legacyCoreSrc)
        || (fm.fileExists(atPath: coreSources) && fm.fileExists(atPath: workspaceCoreSrc))
      if fm.fileExists(atPath: pkg) && hasCore {
        return candidate
      }
    }
    throw BuildBackendError.nativeAPINotFound(parentDir.path)
  }

  public func resolveBuildDirectory(
    project: ResolvedXcodeProject,
    platform: TargetPlatform,
    configuration: BuildConfiguration,
    derivedDataURL: URL,
    scratchDirectory: URL?,
    overrideFingerprint: String? = nil
  ) -> URL {
    let slug = ProcessRunner.sanitizedSlug(project.mainTarget.executableName).prefix(16)
    let modules = SwiftSourceUtilities.nativeImports(in: project, for: platform)
    let moduleSuffix = modules.sorted().map { "|\($0)" }.joined()
    let overrideSuffix = overrideFingerprint.map { "|ovr:\($0)" } ?? ""
    let hash = ProcessRunner.fnv1aHex(
      "\(project.projectURL.path)|\(platform.rawValue)|\(configuration.rawValue)\(moduleSuffix)\(overrideSuffix)")

    if let scratch = scratchDirectory {
      return scratch.appendingPathComponent("\(slug)-\(hash)").standardizedFileURL
    }

    #if os(Windows)
      // Keep build and scratch paths short on Windows to avoid MAX_PATH (260 chars).
      return FileManager.default.temporaryDirectory
        .appendingPathComponent("csb/\(slug)-\(hash)")
        .standardizedFileURL
    #else
      if platform == .windows {
        return FileManager.default.temporaryDirectory
          .appendingPathComponent("csb/\(slug)-\(hash)")
          .standardizedFileURL
      }

      return derivedDataURL
        .appendingPathComponent("Build/Intermediates.noindex/\(slug)-\(hash)")
        .standardizedFileURL
    #endif
  }

  private func ensureWindowsNativeAPICoreJunction(nativeAPISwiftRoot: URL) throws {
    let fm = FileManager.default
    // Current NativeAPI Swift bindings compile `core` via generated forwarding shims under
    // `Sources/CNativeAPI*/CoreSources` and do not use a `Sources/CNativeAPI/core` symlink/junction.
    let coreSources = nativeAPISwiftRoot.appendingPathComponent("Sources/CNativeAPI/CoreSources")
    if fm.fileExists(atPath: coreSources.path) {
      return
    }
    let coreLink = nativeAPISwiftRoot.appendingPathComponent("Sources/CNativeAPI/core")
    let coreTarget = nativeAPISwiftRoot
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("core")
      .standardizedFileURL

    var isDir: ObjCBool = false
    if fm.fileExists(atPath: coreLink.path, isDirectory: &isDir), isDir.boolValue {
      return
    }
    guard fm.fileExists(atPath: coreTarget.appendingPathComponent("src").path) else {
      return
    }
    if fm.fileExists(atPath: coreLink.path) {
      try? fm.removeItem(at: coreLink)
    }
    let cmdExe = URL(fileURLWithPath: ProcessRunner.environmentValue("ComSpec") ?? "C:\\Windows\\System32\\cmd.exe")
    let winLinkPath = coreLink.path.replacingOccurrences(of: "/", with: "\\")
    let winTargetPath = coreTarget.path.replacingOccurrences(of: "/", with: "\\")
    try ProcessRunner.runChecked(
      executable: cmdExe,
      arguments: ["/c", "mklink", "/J", winLinkPath, winTargetPath],
      commandDescription: "mklink /J \(coreLink.path) \(coreTarget.path)"
    )
  }

  #if os(Windows)
    /// JavaScriptKit's PackageToJS plugin references POSIX `stderr` without a Windows import.
    /// Resolve checkouts first if needed and patch `printStderr` so `swift package js` builds on Windows.
    private func ensureWindowsPackageToJSPatched(
      swiftTool: URL,
      prefixArgs: [String],
      buildRoot: URL,
      scratchDir: URL,
      wasmEnv: [String: String],
      quiet: Bool
    ) throws {
      let fm = FileManager.default
      let pluginFile = scratchDir
        .appendingPathComponent("checkouts/JavaScriptKit/Plugins/PackageToJS/Sources/PackageToJSPlugin.swift")
      if !fm.fileExists(atPath: pluginFile.path) {
        let resolveArgs = prefixArgs + [
          "package",
          "--package-path", buildRoot.path,
          "--scratch-path", scratchDir.path,
          "resolve",
        ]
        _ = try? ProcessRunner.run(
          executable: swiftTool,
          arguments: resolveArgs,
          workingDirectory: buildRoot,
          environmentOverrides: wasmEnv,
          echoOutput: !quiet
        )
      }
      guard fm.fileExists(atPath: pluginFile.path),
            var text = try? String(contentsOf: pluginFile, encoding: .utf8)
      else {
        return
      }
      var changed = false
      if text.contains("fputs(message + \"\\n\", stderr)") {
        if !text.contains("import class Foundation.FileHandle") {
          text = text.replacingOccurrences(
            of: "@preconcurrency import func Foundation.fputs",
            with: "@preconcurrency import func Foundation.fputs\n@preconcurrency import class Foundation.FileHandle"
          )
        }
        text = text.replacingOccurrences(
          of: "fputs(message + \"\\n\", stderr)",
          with: "try? FileHandle.standardError.write(contentsOf: Data((message + \"\\n\").utf8))"
        )
        changed = true
      }
      let prebuiltMarker = "CROSS_SWIFTUI_PREBUILT_WASM"
      if !text.contains(prebuiltMarker),
         let startRange = text.range(of: "let build = try buildWasm("),
         let endRange = text.range(
           of: "let productArtifact = try build.findWasmArtifact(for: productName)",
           range: startRange.lowerBound..<text.endIndex
         )
      {
        let replacement = """
        let productArtifact: URL
                if let prebuiltPath = ProcessInfo.processInfo.environment["\(prebuiltMarker)"],
                   !prebuiltPath.isEmpty,
                   FileManager.default.fileExists(atPath: prebuiltPath)
                {
                    productArtifact = URL(fileURLWithPath: prebuiltPath)
                } else {
                    let build = try buildWasm(
                        productName: productName,
                        selfPackage: selfPackage,
                        context: context,
                        options: buildOptions.packageOptions
                    )
                    guard build.succeeded else {
                        reportBuildFailure(build, arguments)
                        exit(1)
                    }
                    productArtifact = try build.findWasmArtifact(for: productName)
                }
                let skeletonCollector = SkeletonCollector(context: context)
                let skeletons = skeletonCollector.collectFromProduct(name: productName)
        """
        text.replaceSubrange(startRange.lowerBound..<endRange.upperBound, with: replacement)
        changed = true
      }
      guard changed else { return }
      let cmdExe = URL(fileURLWithPath: ProcessRunner.environmentValue("ComSpec") ?? "C:\\Windows\\System32\\cmd.exe")
      let winPath = pluginFile.path.replacingOccurrences(of: "/", with: "\\")
      _ = try? ProcessRunner.run(executable: cmdExe, arguments: ["/c", "attrib", "-R", winPath])
      try text.write(to: pluginFile, atomically: true, encoding: .utf8)
    }

    /// Works around Swift 6.4.2's Windows swift-driver bug where large wasm32 link commands
    /// (>32 KiB) spill to a temporary response file with unescaped backslashes that clang
    /// parses with POSIX quoting rules. Links the already-compiled `.o` files directly via
    /// `clang.exe --rsp-quoting=windows` so PackageToJS can complete packaging.
    private func tryWindowsWasmLinkFallback(
      buildOutput: String,
      swiftTool: URL,
      wasmSDK: String,
      executableName: String,
      configuration: BuildConfiguration,
      buildRoot: URL,
      scratchDir: URL,
      quiet: Bool
    ) throws -> URL? {
      guard buildOutput.contains("clang: error: no such file or directory:") else {
        return nil
      }
      let fm = FileManager.default
      let clangExe = swiftTool.deletingLastPathComponent().appendingPathComponent("clang.exe")
      guard fm.fileExists(atPath: clangExe.path) else { return nil }

      let configDir = configuration == .release ? "Release" : "Debug"
      let productsDir = scratchDir.appendingPathComponent("out/Products/\(configDir)-webassembly-wasm32")
      let intermediatesDir = scratchDir.appendingPathComponent("out/Intermediates.noindex")
      guard fm.fileExists(atPath: productsDir.path) else { return nil }

      // Locate LinkFileList and autolink generated by swiftbuild.
      var linkFileListURL: URL?
      var autolinkURL: URL?
      if let enumerator = fm.enumerator(at: intermediatesDir, includingPropertiesForKeys: nil) {
        for case let url as URL in enumerator {
          let name = url.lastPathComponent
          if name == "\(executableName).LinkFileList" && url.path.contains("\(configDir)-webassembly-wasm32") {
            linkFileListURL = url
          } else if name == "\(executableName).autolink" && url.path.contains("\(configDir)-webassembly-wasm32") {
            autolinkURL = url
          }
        }
      }
      guard let linkFileList = linkFileListURL,
            let autolink = autolinkURL
      else {
        return nil
      }

      // Locate the installed WASI SDK root.
      let home = fm.homeDirectoryForCurrentUser
      let sdkCandidates = [
        home.appendingPathComponent(".swiftpm/swift-sdks/\(wasmSDK).artifactbundle/\(wasmSDK)/wasm32-unknown-wasip1"),
        home.appendingPathComponent(".swiftpm/swift-sdks/\(wasmSDK)/wasm32-unknown-wasip1"),
      ]
      guard let sdkRoot = sdkCandidates.first(where: {
        fm.fileExists(atPath: $0.appendingPathComponent("WASI.sdk").path)
      }) else {
        return nil
      }

      func posix(_ url: URL) -> String {
        url.standardizedFileURL.path.replacingOccurrences(of: "\\", with: "/")
      }

      var objects: [String] = []
      if let listText = try? String(contentsOf: linkFileList, encoding: .utf8) {
        for line in listText.components(separatedBy: .newlines) {
          let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
          if !trimmed.isEmpty { objects.append(trimmed.replacingOccurrences(of: "\\", with: "/")) }
        }
      }
      let productEntries = (try? fm.contentsOfDirectory(at: productsDir, includingPropertiesForKeys: nil)) ?? []
      for entry in productEntries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where entry.lastPathComponent.hasSuffix(".objlib")
      {
        let resp = entry.appendingPathComponent("args.resp")
        guard let text = try? String(contentsOf: resp, encoding: .utf8) else { continue }
        for token in text.split(whereSeparator: \.isWhitespace) {
          objects.append(String(token).replacingOccurrences(of: "\\", with: "/"))
        }
      }
      guard !objects.isEmpty else { return nil }

      let outputWasm = productsDir.appendingPathComponent("\(executableName).wasm")
      let swiftStatic = sdkRoot.appendingPathComponent("swift.xctoolchain/usr/lib/swift_static")
      var rspArgs: [String] = [
        "-target", "wasm32-unknown-wasip1",
        posix(swiftStatic.appendingPathComponent("wasi/wasm32/swiftrt.o")),
      ]
      rspArgs.append(contentsOf: objects)
      rspArgs += [
        "@\(posix(autolink))",
        "--sysroot", posix(sdkRoot.appendingPathComponent("WASI.sdk")),
        "-L", posix(swiftStatic.appendingPathComponent("wasi")),
        "@\(posix(swiftStatic.appendingPathComponent("wasi/static-executable-args.lnk")))",
        "--target=wasm32-unknown-wasip1",
        "-resource-dir", posix(swiftStatic.appendingPathComponent("clang")),
        "-mexec-model=reactor",
        "-Xlinker", "--global-base=4096",
        "-Xlinker", "--table-base=4096",
        "-Xlinker", "-z", "-Xlinker", "stack-size=\(CrossSwiftCatalog.defaultStackSizeBytes)",
        "-Xlinker", "--gc-sections",
        "-Xlinker", "--export-if-defined=__main_argc_argv",
      ]
      if configuration == .release {
        rspArgs += ["-Xlinker", "--strip-all"]
      }
      rspArgs += ["-o", posix(outputWasm)]

      let rspFile = buildRoot.appendingPathComponent("link-wasm.rsp")
      try rspArgs.joined(separator: "\n").write(to: rspFile, atomically: true, encoding: .utf8)

      if !quiet {
        ProcessRunner.writeStdoutLine(
          "Linking \(executableName).wasm via clang --rsp-quoting=windows fallback..."
        )
      }
      let linkResult = try ProcessRunner.run(
        executable: clangExe,
        arguments: ["--rsp-quoting=windows", "@\(posix(rspFile))"],
        workingDirectory: buildRoot,
        echoOutput: !quiet
      )
      guard linkResult.exitCode == 0, fm.fileExists(atPath: outputWasm.path) else {
        return nil
      }
      return outputWasm
    }
  #endif

  private func compileWindowsResources(rcURL: URL, echoOutput: Bool = false) throws -> URL {
    let rcDir = rcURL.deletingLastPathComponent()
    let resURL = rcDir.appendingPathComponent("AppResources.res")
    var extraDirs: [URL] = []
    if let userProfile = ProcessRunner.environmentValue("USERPROFILE") {
      extraDirs.append(URL(fileURLWithPath: "\(userProfile)\\scoop\\apps\\llvm\\current\\bin"))
    }
    if let swift = try? locateSwiftExecutable() {
      extraDirs.append(swift.deletingLastPathComponent())
    }
    extraDirs.append(URL(fileURLWithPath: "C:\\Program Files\\LLVM\\bin"))

    guard let rcTool = ProcessRunner.findExecutable(
      named: ["llvm-rc", "rc"], extraDirectories: extraDirs)
    else {
      throw BuildBackendError.toolMissing(
        "Could not find 'llvm-rc' or 'rc.exe' to embed Windows icon and manifest"
      )
    }

    let isLlvmRc = rcTool.lastPathComponent.lowercased().contains("llvm-rc")
    let winResPath = resURL.path.replacingOccurrences(of: "/", with: "\\")
    var args: [String] = []
    if isLlvmRc {
      args = ["/C", "65001", "/FO", winResPath, rcURL.lastPathComponent]
    } else {
      args = ["/nologo", "/fo", winResPath, rcURL.lastPathComponent]
    }
    let result = try ProcessRunner.run(
      executable: rcTool,
      arguments: args,
      workingDirectory: rcDir,
      echoOutput: echoOutput
    )
    if result.exitCode != 0 {
      throw ProcessRunnerError.commandFailed(
        command: "\(rcTool.path) \(args.joined(separator: " "))",
        exitCode: result.exitCode,
        output: result.stdout + "\n" + result.stderr
      )
    }
    return resURL
  }

  public struct WinUI3ResolvedToolchain: Sendable {
    public let winAppSdkDir: URL
    public let projectionDir: URL
    public let bootstrapDllURL: URL
  }

  public static func prepareWindowsWinUI3IfAvailable(
    quiet: Bool = false
  ) throws -> WinUI3ResolvedToolchain? {
    #if os(Windows)
      if let raw = ProcessRunner.environmentValue("NATIVEAPI_ENABLE_WINUI3")?
          .trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
         raw == "0" || raw == "OFF" || raw == "FALSE" || raw == "NO"
      {
        return nil
      }
      let fm = FileManager.default
      let arch: String = {
        #if arch(arm64)
          return "arm64"
        #else
          return "x64"
        #endif
      }()

      guard let winAppSdkDir = locateWindowsAppSDK16() else { return nil }
      let bootstrapDllURL = winAppSdkDir
        .appendingPathComponent("runtimes/win-\(arch)/native/Microsoft.WindowsAppRuntime.Bootstrap.dll")
      guard fm.fileExists(atPath: bootstrapDllURL.path) else { return nil }

      let projectionDir: URL
      if let explicit = ProcessRunner.environmentValue("NATIVEAPI_WINUI3_PROJECTION_DIR"),
         !explicit.isEmpty
      {
        projectionDir = URL(fileURLWithPath: explicit)
      } else if let localAppData = ProcessRunner.environmentValue("LOCALAPPDATA"),
                !localAppData.isEmpty
      {
        projectionDir = URL(fileURLWithPath: localAppData)
          .appendingPathComponent("CrossSwift/winui3-projection-1.6")
      } else {
        projectionDir = fm.temporaryDirectory.appendingPathComponent("crossswift-winui3-projection-1.6")
      }

      let markerHeader = projectionDir.appendingPathComponent("winrt/Microsoft.UI.Xaml.h")
      if !fm.fileExists(atPath: markerHeader.path) {
        guard let cppwinrtExe = locateCppWinRT(arch: arch),
              let webView2Winmd = locateWebView2Winmd()
        else {
          return nil
        }
        try fm.createDirectory(at: projectionDir, withIntermediateDirectories: true)
        if !quiet {
          ProcessRunner.writeStdoutLine(
            "Generating WinUI 3 C++/WinRT projection headers in \(projectionDir.path)..."
          )
        }
        let uap10 = winAppSdkDir.appendingPathComponent("lib/uap10.0").path
        let uap17763 = winAppSdkDir.appendingPathComponent("lib/uap10.0.17763").path
        let result = try ProcessRunner.run(
          executable: cppwinrtExe,
          arguments: [
            "-input", "sdk",
            "-input", uap10,
            "-input", uap17763,
            "-input", webView2Winmd.path,
            "-output", projectionDir.path,
          ],
          workingDirectory: projectionDir,
          echoOutput: false
        )
        guard result.exitCode == 0, fm.fileExists(atPath: markerHeader.path) else {
          throw ProcessRunnerError.commandFailed(
            command: "\(cppwinrtExe.path) -input sdk ...",
            exitCode: result.exitCode,
            output: result.stdout + "\n" + result.stderr
          )
        }
      }

      return WinUI3ResolvedToolchain(
        winAppSdkDir: winAppSdkDir,
        projectionDir: projectionDir,
        bootstrapDllURL: bootstrapDllURL
      )
    #else
      _ = quiet
      return nil
    #endif
  }

  public static func stageWindowsWinUI3BootstrapDLL(from sourceURL: URL, into directory: URL) {
    let fm = FileManager.default
    let destURL = directory.appendingPathComponent(sourceURL.lastPathComponent)
    guard fm.fileExists(atPath: sourceURL.path) else { return }
    _ = try? IncrementalFileWriter.copyFileIfChanged(from: sourceURL, to: destURL)
  }

  public static func locateWindowsAppSDK16() -> URL? {
    let fm = FileManager.default
    if let explicit = ProcessRunner.environmentValue("NATIVEAPI_WINAPPSDK_DIR"), !explicit.isEmpty {
      let url = URL(fileURLWithPath: explicit)
      if fm.fileExists(atPath: url.appendingPathComponent("include/WindowsAppSDK-VersionInfo.h").path) {
        return url
      }
    }
    if let userProfile = ProcessRunner.environmentValue("USERPROFILE"), !userProfile.isEmpty {
      let nugetRoot = URL(fileURLWithPath: userProfile)
        .appendingPathComponent(".nuget/packages/microsoft.windowsappsdk")
      if let versions = try? fm.contentsOfDirectory(atPath: nugetRoot.path) {
        for ver in versions.sorted(by: >) where ver.hasPrefix("1.6.") {
          let cand = nugetRoot.appendingPathComponent(ver)
          if fm.fileExists(atPath: cand.appendingPathComponent("include/WindowsAppSDK-VersionInfo.h").path) {
            return cand
          }
        }
      }
    }
    return nil
  }

  private static func locateWebView2Winmd() -> URL? {
    let fm = FileManager.default
    if let explicit = ProcessRunner.environmentValue("NATIVEAPI_WEBVIEW2_DIR"), !explicit.isEmpty {
      let cand = URL(fileURLWithPath: explicit).appendingPathComponent("lib/Microsoft.Web.WebView2.Core.winmd")
      if fm.fileExists(atPath: cand.path) { return cand }
    }
    if let userProfile = ProcessRunner.environmentValue("USERPROFILE"), !userProfile.isEmpty {
      let nugetRoot = URL(fileURLWithPath: userProfile)
        .appendingPathComponent(".nuget/packages/microsoft.web.webview2")
      if let versions = try? fm.contentsOfDirectory(atPath: nugetRoot.path) {
        for ver in versions.sorted(by: >) {
          let cand = nugetRoot
            .appendingPathComponent(ver)
            .appendingPathComponent("lib/Microsoft.Web.WebView2.Core.winmd")
          if fm.fileExists(atPath: cand.path) { return cand }
        }
      }
    }
    return nil
  }

  private static func locateCppWinRT(arch: String) -> URL? {
    let fm = FileManager.default
    if let explicit = ProcessRunner.environmentValue("NATIVEAPI_CPPWINRT_EXE"), !explicit.isEmpty {
      let url = URL(fileURLWithPath: explicit)
      if fm.fileExists(atPath: url.path) { return url }
    }
    var extraDirs: [URL] = []
    let kitsBin = URL(fileURLWithPath: "C:\\Program Files (x86)\\Windows Kits\\10\\bin")
    if let versions = try? fm.contentsOfDirectory(atPath: kitsBin.path) {
      for ver in versions.sorted(by: >) where ver.hasPrefix("10.") {
        extraDirs.append(kitsBin.appendingPathComponent("\(ver)/\(arch)"))
      }
    }
    return ProcessRunner.findExecutable(named: ["cppwinrt"], extraDirectories: extraDirs)
  }

  private func locateSwiftExecutable() throws -> URL {
    var extraDirs: [URL] = []
    let fm = FileManager.default
    #if os(Windows)
      if let localAppData = ProcessRunner.environmentValue("LOCALAPPDATA") {
        let toolchainsDir = URL(fileURLWithPath: localAppData).appendingPathComponent("Programs/Swift/Toolchains")
        if let children = try? fm.contentsOfDirectory(at: toolchainsDir, includingPropertiesForKeys: nil) {
          for child in children.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
            extraDirs.append(child.appendingPathComponent("usr/bin"))
          }
        }
      }
    #elseif os(Linux)
      let home = fm.homeDirectoryForCurrentUser
      extraDirs.append(home.appendingPathComponent(".local/share/swiftly/bin"))
      extraDirs.append(home.appendingPathComponent(".local/bin"))
    #endif
    guard let swift = ProcessRunner.findExecutable(named: ["swift"], extraDirectories: extraDirs) else {
      throw BuildBackendError.toolMissing("Could not locate 'swift' compiler executable")
    }
    // Avoid `Circular swiftly proxy invocation` when `xcodebuild` itself is launched via `swift run`
    // under swiftly: resolve the proxy symlink directly to the active toolchain's `usr/bin/swift`.
    let resolved = swift.resolvingSymlinksInPath()
    if resolved.lastPathComponent == "swiftly" {
      if let locResult = try? ProcessRunner.run(executable: resolved, arguments: ["use", "--print-location"]),
         locResult.exitCode == 0
      {
        let toolchainRoot = locResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !toolchainRoot.isEmpty {
          let realSwift = URL(fileURLWithPath: toolchainRoot).appendingPathComponent("usr/bin/swift")
          if fm.isExecutableFile(atPath: realSwift.path) {
            return realSwift
          }
        }
      }
    }
    return swift
  }

  private func resolveWasmToolchainAndSDK(
    preferredSDK: String?
  ) throws -> (executable: URL, prefixArgs: [String], sdkID: String) {
    let cacheKey = preferredSDK ?? ""
    wasmToolchainLock.lock()
    if let cached = cachedWasmToolchain[cacheKey] {
      wasmToolchainLock.unlock()
      return cached
    }
    wasmToolchainLock.unlock()

    let resolved = try resolveWasmToolchainAndSDKUncached(preferredSDK: preferredSDK)
    wasmToolchainLock.lock()
    cachedWasmToolchain[cacheKey] = resolved
    wasmToolchainLock.unlock()
    return resolved
  }

  private func resolveWasmToolchainAndSDKUncached(
    preferredSDK: String?
  ) throws -> (executable: URL, prefixArgs: [String], sdkID: String) {
    let candidates = ToolchainDiscovery.candidateSwiftInvocations(
      toolchainEnvKey: "SWIFT_WASM_TOOLCHAIN",
      fallbackSwift: try? locateSwiftExecutable()
    )
    let defaultSDK = "swift-\(CrossSwiftCatalog.defaultSwiftToolchainVersion)-RELEASE_wasm"

    for (exe, prefix) in candidates {
      guard let sdks = ToolchainDiscovery.listSwiftSDKs(executable: exe, prefixArgs: prefix) else {
        continue
      }

      if let preferred = preferredSDK, !preferred.isEmpty {
        if sdks.contains(preferred) {
          return (exe, prefix, preferred)
        }
      }
      if sdks.contains(defaultSDK) {
        return (exe, prefix, defaultSDK)
      }
      if let matched = sdks.first(where: { $0.hasSuffix("_wasm") && !$0.contains("embedded") }) {
        return (exe, prefix, matched)
      }
    }

    if let preferred = preferredSDK, !preferred.isEmpty, let first = candidates.first {
      return (first.0, first.1, preferred)
    }

    throw BuildBackendError.toolMissing(
      "Could not find an installed Swift Wasm SDK (e.g. swift-6.4.2-RELEASE_wasm). Install one with 'swift sdk install' or set SWIFT_WASM_SDK."
    )
  }

  // swift-corelibs-foundation selects the entire localized dictionary, so a
  // partial InfoPlist.strings hides unrelated keys. Keep this overload internal
  // to each target to avoid ambiguous imports and leave other receivers alone.
  static let desktopBundleLookup = """
    import Foundation
    extension Foundation.Bundle {
      nonisolated func object(forInfoDictionaryKey key: String) -> Any? {
        localizedInfoDictionary?[key] ?? infoDictionary?[key]
      }
    }
    """

  func stageSources(
    project: ResolvedXcodeProject,
    platform: TargetPlatform,
    generatedAssetSymbolsURL: URL?,
    buildRoot: URL,
    foundationMode: FoundationMode = .full
  ) throws {
    let fm = FileManager.default
    let sourcesRoot = buildRoot.appendingPathComponent("Sources")
    try fm.createDirectory(at: sourcesRoot, withIntermediateDirectories: true)

    let shouldPreprocessSwift = (platform == .linux || platform == .windows || platform == .wasm || platform == .harmonyos)
    var expectedRelativePaths = Set<String>()

    for target in project.allTargets {
      let isMain = target.name == project.mainTarget.name
      let targetDir = sourcesRoot.appendingPathComponent(target.name)
      try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)

      var hasNSCacheAlias = false
      var hasDispatchSourceTimerAlias = false
      var hasTimespecAlias = false

      let rootPrefix = project.projectRootURL.standardizedFileURL.path + "/"
      func copySourceList(_ files: [URL], into destRoot: URL, destPrefix: String, preprocessSwift: Bool) throws {
        var usedRelativePaths = Set<String>()
        for (idx, fileURL) in files.enumerated() {
          let stdPath = fileURL.standardizedFileURL.path
          var relPath: String
          if stdPath.hasPrefix(rootPrefix) {
            relPath = String(stdPath.dropFirst(rootPrefix.count))
          } else {
            relPath = "\(idx)_\(fileURL.lastPathComponent)"
          }
          if !usedRelativePaths.insert(relPath).inserted {
            relPath = "\(idx)_\(fileURL.lastPathComponent)"
          }
          let destURL = destRoot.appendingPathComponent(relPath)
          expectedRelativePaths.insert("\(destPrefix)/\(relPath)")
          try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
          if preprocessSwift, let content = Self.cachedSourceText(at: fileURL) {
            if content.contains("typealias NSCache ") || content.contains("typealias NSCache=") {
              hasNSCacheAlias = true
            }
            if content.contains("typealias DispatchSourceTimer ") || content.contains("typealias DispatchSourceTimer=") {
              hasDispatchSourceTimerAlias = true
            }
            if content.contains("typealias timespec ") || content.contains("typealias timespec=") {
              hasTimespecAlias = true
            }
            let rewritten: String
            if platform == .wasm && foundationMode != .full {
              rewritten = Self.rewriteFoundationImport(content, mode: foundationMode)
            } else if (platform == .wasm || platform == .harmonyos) && foundationMode == .full {
              if let importRegex = Self.foundationImportRegex,
                 !content.contains("import CrossFoundation")
              {
                let ns = content as NSString
                rewritten = importRegex.stringByReplacingMatches(
                  in: content,
                  range: NSRange(location: 0, length: ns.length),
                  withTemplate: "$1import Foundation\n$1import CrossFoundation$2"
                )
              } else {
                rewritten = content
              }
            } else {
              let desktop = Self.preprocessSwiftSourceForCrossPlatform(
                content,
                useFoundationEssentials: foundationMode != .full,
                includeCrossFoundation: foundationMode != .none
              )
              rewritten = foundationMode == .none
                ? Self.rewriteFoundationImport(desktop, mode: .none)
                : desktop
            }
            if rewritten != content {
              if (try? fm.destinationOfSymbolicLink(atPath: destURL.path)) != nil {
                try? fm.removeItem(at: destURL)
              }
              try IncrementalFileWriter.writeIfChanged(text: rewritten, to: destURL)
              continue
            }
          }
          try IncrementalFileWriter.syncSymlinkOrCopy(from: fileURL, to: destURL)
        }
      }

      try copySourceList(
        SwiftSourceUtilities.filterSources(target.swiftSources, for: platform),
        into: targetDir,
        destPrefix: target.name,
        preprocessSwift: shouldPreprocessSwift
      )
      if (platform == .windows || platform == .linux) && !target.swiftSources.isEmpty && foundationMode == .full {
        let osGuard = platform == .windows ? "os(Windows)" : "os(Linux)"
        var compatLines: [String] = [
          "// AUTO-GENERATED BY CrossXcodeBuild. DO NOT EDIT.",
          "#if \(osGuard)",
          "import CrossFoundation",
          Self.desktopBundleLookup,
        ]
        if !hasNSCacheAlias {
          compatLines.append("typealias NSCache = CrossFoundation.NSCache")
        }
        if platform == .windows && !hasDispatchSourceTimerAlias {
          compatLines.append("typealias DispatchSourceTimer = CrossFoundation._CrossDispatchSourceTimer")
        }
        if platform == .windows && !hasTimespecAlias {
          compatLines.append("typealias timespec = Darwin._CrossTimespec")
        }
        compatLines.append("#endif")
        let compatURL = targetDir.appendingPathComponent("CrossSwiftTargetCompat.swift")
        expectedRelativePaths.insert("\(target.name)/CrossSwiftTargetCompat.swift")
        try IncrementalFileWriter.writeIfChanged(
          text: compatLines.joined(separator: "\n") + "\n",
          to: compatURL
        )
      } else if platform == .wasm
        && !target.swiftSources.isEmpty
        && (target.importedModules.contains("SwiftUI")
          || (isMain && project.inferredCrossSwiftModules.contains("SwiftUI")))
      {
        let compatLines: [String] = [
          "// AUTO-GENERATED BY CrossXcodeBuild. DO NOT EDIT.",
          "#if os(WASI)",
          "import CrossSwiftUI",
          "typealias DispatchQueue = CrossSwiftUI.WebDispatchQueue",
          "typealias DispatchTime = CrossSwiftUI.WebDispatchTime",
          "typealias DispatchTimeInterval = CrossSwiftUI.WebDispatchTimeInterval",
          "typealias Timer = CrossSwiftUI.WebTimer",
          "typealias RunLoop = CrossSwiftUI.WebRunLoop",
          "#endif",
        ]
        let compatURL = targetDir.appendingPathComponent("CrossSwiftTargetCompat.swift")
        expectedRelativePaths.insert("\(target.name)/CrossSwiftTargetCompat.swift")
        try IncrementalFileWriter.writeIfChanged(
          text: compatLines.joined(separator: "\n") + "\n",
          to: compatURL
        )
      }
      if !target.cSources.isEmpty {
        let cTargetName = target.swiftSources.isEmpty ? target.name : "\(target.name)C"
        let cTargetDir = sourcesRoot.appendingPathComponent(cTargetName)
        try fm.createDirectory(at: cTargetDir, withIntermediateDirectories: true)
        try copySourceList(
          target.cSources,
          into: cTargetDir,
          destPrefix: cTargetName,
          preprocessSwift: false
        )
        let includeDir = cTargetDir.appendingPathComponent("include")
        try fm.createDirectory(at: includeDir, withIntermediateDirectories: true)
      }

      if isMain, let generatedAssetSymbolsURL {
        let dest = targetDir.appendingPathComponent("GeneratedAssetSymbols.swift")
        expectedRelativePaths.insert("\(target.name)/GeneratedAssetSymbols.swift")
        let data = try Data(contentsOf: generatedAssetSymbolsURL)
        if (try? fm.destinationOfSymbolicLink(atPath: dest.path)) != nil {
          try? fm.removeItem(at: dest)
        }
        try IncrementalFileWriter.writeIfChanged(data: data, to: dest)
      }
    }

    IncrementalFileWriter.pruneStaleEntries(under: sourcesRoot, keeping: expectedRelativePaths)
  }

  /// Adapts unmodified macOS Swift source files for non-Darwin desktop toolchains:
  /// - Routes `import Foundation` through `CrossFoundation` so FoundationNetworking,
  ///   FoundationXML, Dispatch, Observation, and LocalizedStringResource are available.
  /// - Strips `@objc` attributes where Objective-C interop is unavailable.
  /// - Rewrites `#selector(...)` expressions to `Selector("...")`.
  public enum FoundationMode: String, Equatable, Sendable {
    case full
    case essentials
    case none
  }

  // MARK: - Hoisted Preprocessing Regexes & Single-Pass Source Cache

  private static let foundationAnyImportRegex = try? NSRegularExpression(
    pattern: #"(?m)^([ \t]*)import[ \t]+Foundation(?:Essentials)?([ \t]*(?://.*)?)$"#
  )
  private static let foundationImportRegex = try? NSRegularExpression(
    pattern: #"(?m)^([ \t]*)import[ \t]+Foundation([ \t]*(?://.*)?)$"#
  )
  private static let appleSubmoduleImportRegex = try? NSRegularExpression(
    pattern: #"(?m)^([ \t]*(?:@_[a-zA-Z]+[ \t]+)?import[ \t]+)(AppKit|Carbon|Cocoa|os)\.[A-Za-z0-9_.]+([ \t]*(?://.*)?)$"#
  )
  private static let foundationQualifiedRegex = try? NSRegularExpression(
    pattern: #"\bFoundation\.(Calendar|FileManager|LocalizedError)\b"#
  )
  private static let kvoNSObjectRegex = try? NSRegularExpression(
    pattern: #"(class[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*:[ \t]*)NSObject\b"#
  )
  private static let objcAttrRegex = try? NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9_])@objc(?:\([^)]*\))?[ \t]*"#
  )
  private static let selectorRegex = try? NSRegularExpression(
    pattern: #"#selector\(([^()\n]*(?:\([^()\n]*\))?[^()\n]*)\)"#
  )
  private static let convCRegex = try? NSRegularExpression(
    pattern: #"@convention\(c\)[ \t]*(\([^)]*(?:CFArray|CFString|CFURL|CFTypeRef|DCSDictionary|AXUIElement|AnyObject)[^)]*\)|[^;\n]*Unmanaged<)"#
  )
  private static let appMainRegex = try? NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9_])@(?:UI|NS)ApplicationMain(?![A-Za-z0-9_])"#
  )
  private static let timerScheduledRegex = try? NSRegularExpression(
    pattern: #"Timer\.scheduledTimer\(\s*timeInterval:\s*([^,\n]+),\s*target:\s*self,\s*selector:\s*Selector\("([A-Za-z_][A-Za-z0-9_]*)"\),\s*userInfo:\s*[^,\n]+,\s*repeats:\s*([^)\n]+)\s*\)"#
  )
  private static let cgWindowBoundsRegex = try? NSRegularExpression(
    pattern: #"([A-Za-z_][A-Za-z0-9_]*)\["kCGWindowBounds"\]\?\["#
  )
  private static let selfAssignRegex = try? NSRegularExpression(
    pattern: #"(?m)^([ \t]*)self\.(firstCopiedAt|lastCopiedAt)[ \t]*=[ \t]*\2([ \t]*)$"#
  )
  private static let appDelegateRegex = try? NSRegularExpression(
    pattern: #"(?m)^([ \t]*(?:(?:public|internal|open)[ \t]+)?class[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*:[ \t]*NSObject[ \t]*,[ \t]*NSApplicationDelegate[^{]*\{)"#
  )
  private static let btnActionRegex = try? NSRegularExpression(
    pattern: #"(?m)^([ \t]*)([A-Za-z_][A-Za-z0-9_.]*\.button\?)\.action[ \t]*=[ \t]*Selector\("([A-Za-z_][A-Za-z0-9_]*)"\)"#
  )
  private static let forEachBindingRegex = try? NSRegularExpression(
    pattern: #"ForEach\(\s*\$([A-Za-z_][A-Za-z0-9_.]*)\s*\)\s*\{\s*\$([A-Za-z_][A-Za-z0-9_]*)\s+in\b"#
  )
  private static let toolbarActionRegex = try? NSRegularExpression(
    pattern: #"(?m)^([ \t]*)([A-Za-z_][A-Za-z0-9_]*)\.action[ \t]*=[ \t]*Selector\("([A-Za-z_][A-Za-z0-9_]*)"\)"#
  )
  private static let extensionDeclRegex = try? NSRegularExpression(
    pattern: #"(?m)^[ \t]*extension[ \t]+([A-Za-z_][A-Za-z0-9_]*)[ \t]*\{"#
  )

  private struct CachedSourceEntry {
    let stamp: String
    let text: String
    var imports: XcodeProjectLoader.ImportAnalysis?
  }

  private static let sourceCacheLock = NSLock()
  private static var sourceCache: [String: CachedSourceEntry] = [:]

  /// Reads a Swift source file once per `(size, mtime)` stamp so repeated build phases
  /// (`resolveFoundationMode`, `prunedProductNames`, `inferredNativeAPIExcludeModules`,
  /// `shouldEnableWasmWindowHost`, `stageSources`) never re-read unchanged files from disk.
  internal static func cachedSourceText(at url: URL) -> String? {
    let key = url.standardizedFileURL.path
    guard let stamp = IncrementalFileWriter.fileStamp(for: url) else {
      return try? String(contentsOf: url, encoding: .utf8)
    }
    sourceCacheLock.lock()
    if let cached = sourceCache[key], cached.stamp == stamp {
      let text = cached.text
      sourceCacheLock.unlock()
      return text
    }
    sourceCacheLock.unlock()

    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    sourceCacheLock.lock()
    if sourceCache.count > 4096 {
      sourceCache.removeAll(keepingCapacity: true)
    }
    sourceCache[key] = CachedSourceEntry(stamp: stamp, text: text, imports: nil)
    sourceCacheLock.unlock()
    return text
  }

  internal static func cachedAnalyzeSwiftImports(in files: [URL]) -> XcodeProjectLoader.ImportAnalysis {
    var combined = XcodeProjectLoader.ImportAnalysis()
    for url in files {
      let key = url.standardizedFileURL.path
      let stamp = IncrementalFileWriter.fileStamp(for: url)
      var perFile: XcodeProjectLoader.ImportAnalysis?
      if let stamp {
        sourceCacheLock.lock()
        if let cached = sourceCache[key], cached.stamp == stamp, let cachedImports = cached.imports {
          perFile = cachedImports
        }
        sourceCacheLock.unlock()
      }
      if perFile == nil {
        guard let text = cachedSourceText(at: url) else { continue }
        var analyzed = XcodeProjectLoader.ImportAnalysis()
        XcodeProjectLoader.analyzeSwiftImports(inText: text, into: &analyzed)
        perFile = analyzed
        if let stamp {
          sourceCacheLock.lock()
          if var existing = sourceCache[key], existing.stamp == stamp {
            existing.imports = analyzed
            sourceCache[key] = existing
          }
          sourceCacheLock.unlock()
        }
      }
      if let perFile {
        combined.unconditionalImports.formUnion(perFile.unconditionalImports)
        combined.conditionalImports.formUnion(perFile.conditionalImports)
        combined.darwinGuardedModules.formUnion(perFile.darwinGuardedModules)
      }
    }
    return combined
  }

  public static func rewriteFoundationImport(_ source: String, mode: FoundationMode) -> String {
    guard mode != .full else {
      return source
    }
    var result = source
    if let importRegex = Self.foundationAnyImportRegex {
      let replacement: String
      switch mode {
      case .none:
        let hasRuntime = result.contains("import SwiftUI") || result.contains("import CrossSwiftUIRuntime")
        replacement = hasRuntime ? "$1// zero-Foundation$2" : "$1import CrossSwiftUIRuntime$2"
      case .essentials:
        replacement = "$1import FoundationEssentials$2"
      case .full:
        return source
      }
      let ns = result as NSString
      result = importRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: replacement
      )
    }
    if mode == .essentials {
      // SwiftUI and FoundationEssentials both export Locale. Select CrossSwiftUIRuntime's
      // PortableLocale so explicit Locale(identifier:) values survive on WASI too.
      let localeImport = "import struct CrossSwiftUIRuntime.Locale"
      if result.contains("Locale") && !result.contains(localeImport) {
        result = localeImport + "\n" + result
      }
    }
    return result
  }

  // These facades pull in AppKit or corelibs Foundation. An explicit lightweight
  // build keeps Apple-only imports behind their original platform guards.
  static let legacyDesktopModules: Set<String> = [
    "AppKit", "UIKit", "Cocoa", "CrossAppKit", "CrossUIKit", "CoreGraphics",
    "CoreFoundation", "ImageIO", "Carbon", "CoreText", "Darwin",
  ]

  public static func preprocessSwiftSourceForCrossPlatform(
    _ source: String,
    useFoundationEssentials: Bool = false,
    includeCrossFoundation: Bool = true
  ) -> String {
    var result = source

    // 1. Replace standalone `import Foundation` lines with `import CrossFoundation`
    //    (or `import FoundationEssentials` when building in lightweight Essentials mode).
    if let importRegex = Self.foundationImportRegex {
      let ns = result as NSString
      let replacement = useFoundationEssentials
        ? "$1import FoundationEssentials$2"
        : "$1import CrossFoundation$2"
      result = importRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: replacement
      )
    }
    // Rewrite Apple Clang submodule imports (e.g. `import AppKit.NSImage`, `import Carbon.HIToolbox`,
    // `import os.log`) to top-level Swift module imports.
    if let submodRegex = Self.appleSubmoduleImportRegex {
      let ns = result as NSString
      result = submodRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "$1$2$3"
      )
    }
    if useFoundationEssentials {
      // SwiftUI and FoundationEssentials both export Locale. Select the runtime
      // type explicitly so even uncontextualized Locale(identifier:) keeps its ID.
      let localeImport = "import struct CrossSwiftUIRuntime.Locale"
      if result.contains("Locale") && !result.contains(localeImport) {
        result = localeImport + "\n" + result
      }
      // Module-qualified references are common in generated Swift bindings.
      if result.contains("Foundation."), let qualRegex = Self.foundationQualifiedRegex {
        let ns = result as NSString
        result = qualRegex.stringByReplacingMatches(
          in: result,
          range: NSRange(location: 0, length: ns.length),
          withTemplate: "FoundationEssentials.$1"
        )
      }
    }
    if includeCrossFoundation && !result.contains("import CrossFoundation") {
      result = "import CrossFoundation\n" + result
    }

    // Rewrite `: NSObject` to `: CrossKVOObject` when a file overrides `observeValue(forKeyPath:...)`
    // because swift-corelibs-foundation's NSObject does not declare `observeValue` as overridable.
    if result.contains("override func observeValue("), let nsObjRegex = Self.kvoNSObjectRegex {
      let ns = result as NSString
      result = nsObjRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "$1CrossKVOObject"
      )
    }

    // 2. Strip `@objc` / `@objc(...)` attributes.
    if result.contains("@objc"), let objcRegex = Self.objcAttrRegex {
      let ns = result as NSString
      result = objcRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: ""
      )
    }

    // 3. Rewrite `#selector(...)` to `Selector("...")`.
    if result.contains("#selector("), let selRegex = Self.selectorRegex {
      let ns = result as NSString
      let matches = selRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
      if !matches.isEmpty {
        var mutable = result
        for match in matches.reversed() {
          guard match.numberOfRanges >= 2 else { continue }
          let inner = ns.substring(with: match.range(at: 1))
            .trimmingCharacters(in: .whitespacesAndNewlines)
          let selectorName = Self.selectorString(from: inner)
          let replacement = "Selector(\"\(selectorName)\")"
          if let range = Range(match.range, in: mutable) {
            mutable.replaceSubrange(range, with: replacement)
          }
        }
        result = mutable
      }
    }

    // 4. Strip `@convention(block)` (Objective-C block interop is unavailable on Linux/Windows).
    if result.contains("@convention(block)") {
      result = result.replacingOccurrences(of: "@convention(block) ", with: "")
      result = result.replacingOccurrences(of: "@convention(block)", with: "")
    }

    // 5. Strip `@convention(c)` on signatures that reference bridged CF/ObjC reference types
    //    (e.g. `Unmanaged<CFArray>`, `CFString`, `AXUIElement`, `AnyObject`), which Swift
    //    rejects without Objective-C interop.
    if result.contains("@convention(c)"), let convCRegex = Self.convCRegex {
      let ns = result as NSString
      result = convCRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "$1"
      )
    }

    // 6. Rewrite legacy `@UIApplicationMain` / `@NSApplicationMain` attributes to `@main`.
    if result.contains("ApplicationMain"), let appMainRegex = Self.appMainRegex {
      let ns = result as NSString
      result = appMainRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "@main"
      )
    }

    // 7. Fold same-file `extension <Class> { ... override ... }` blocks into `class <Class>`
    //    because Swift without ObjC runtime rejects `override` declarations in extensions.
    if result.contains("extension ") && result.contains("override ") {
      result = Self.foldOverridingExtensionsIntoSameFileClass(result)
    }

    // 8. Rewrite `Timer.scheduledTimer(timeInterval: ..., target: self, selector: Selector("fn"), userInfo: ..., repeats: ...)`
    //    into block-based `Timer.scheduledTimer(withTimeInterval: ..., repeats: ...)` so timers actually fire without ObjC runtime.
    if result.contains("Timer.scheduledTimer("), let timerRegex = Self.timerScheduledRegex {
      let ns = result as NSString
      result = timerRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "Timer.scheduledTimer(withTimeInterval: $1, repeats: $3) { [weak self] _ in MainActor.assumeIsolated { self?.$2() } }"
      )
    }

    // 9. Rewrite ObjC dynamic AnyObject subscripting `info["kCGWindowBounds"]?["X"]`
    //    into dictionary cast `(info["kCGWindowBounds"] as? [String: Any])?["X"]`.
    if result.contains(#"["kCGWindowBounds"]?["#), let boundsRegex = Self.cgWindowBoundsRegex {
      let ns = result as NSString
      result = boundsRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "($1[\"kCGWindowBounds\"] as? [String: Any])?["
      )
    }

    // 10. In `@Model` classes, strip redundant self-assignment lines (`self.x = x`) in `init`
    //     when `x` is a stored property with a default value rather than an `init` parameter.
    if result.contains("@Model"), let selfAssignRegex = Self.selfAssignRegex {
      let ns = result as NSString
      result = selfAssignRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "$1// self.$2 = $2$3"
      )
    }

    // 11. On non-Darwin, `NSObject.init()` is not `required`, so a non-final class
    //     conforming to `NSApplicationDelegate` (used with `@NSApplicationDelegateAdaptor`)
    //     needs `required override init()` injected if it doesn't declare one.
    if result.contains("NSApplicationDelegate")
      && !result.contains("required override init()")
      && !result.contains("required init()"),
      let delegateRegex = Self.appDelegateRegex
    {
      let ns = result as NSString
      result = delegateRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: "$1\n  required override init() { super.init() }"
      )
    }

    // 12. Wire `statusItem.button?.action = Selector("fn")` to `actionHandler` so clicking
    //     the native tray icon invokes the zero-arg `@objc` action method without ObjC runtime.
    if result.contains(".button?.action = Selector("), let btnActionRegex = Self.btnActionRegex {
      let ns = result as NSString
      let matches = btnActionRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
      if !matches.isEmpty {
        var mutable = result as NSString
        for match in matches.reversed() {
          let indent = ns.substring(with: match.range(at: 1))
          let receiver = ns.substring(with: match.range(at: 2))
          let methodName = ns.substring(with: match.range(at: 3))
          if result.contains("func \(methodName)()") {
            let line = ns.substring(with: match.range)
            let replacement = "\(line)\n\(indent)\(receiver).actionHandler = { [weak self] _ in self?.\(methodName)() }"
            mutable = mutable.replacingCharacters(in: match.range, with: replacement) as NSString
          }
        }
        result = mutable as String
      }
    }

    // 13. Work around a Swift 6.4+Asserts compiler assertion (`LocalDiscriminator is set multiple times`)
    //     triggered by property-wrapper closure parameters (`ForEach($xs) { $x in ... }`) inside
    //     `@ViewBuilder` closures with nested closures under `-default-isolation MainActor`.
    if result.contains("ForEach($"), let forEachBindingRegex = Self.forEachBindingRegex {
      let ns = result as NSString
      let matches = forEachBindingRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
      if !matches.isEmpty {
        var mutable = result as NSString
        for match in matches.reversed() {
          let coll = ns.substring(with: match.range(at: 1))
          let varName = ns.substring(with: match.range(at: 2))
          // Only rewrite when the projected `$varName` is not referenced later in the file.
          let searchStart = match.range.location + match.range.length
          let tail = ns.substring(from: searchStart)
          if !tail.contains("$\(varName)") {
            let replacement = "ForEach(\(coll)) { \(varName) in"
            mutable = mutable.replacingCharacters(in: match.range, with: replacement) as NSString
          }
        }
        result = mutable as String
      }
    }

    // 14. Wire `toolbarItem.action = Selector("fn")` to `actionHandler` so clicking
    //     an NSToolbarItem invokes its target action without ObjC runtime.
    if result.contains(".action = Selector("), let tbActionRegex = Self.toolbarActionRegex {
      let ns = result as NSString
      let matches = tbActionRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
      if !matches.isEmpty {
        var mutable = result as NSString
        for match in matches.reversed() {
          let indent = ns.substring(with: match.range(at: 1))
          let receiver = ns.substring(with: match.range(at: 2))
          let methodName = ns.substring(with: match.range(at: 3))
          if receiver.lowercased().contains("toolbar"),
             result.contains("func \(methodName)("),
             result.contains("NSToolbarItem)")
          {
            let line = ns.substring(with: match.range)
            let replacement = "\(line)\n\(indent)\(receiver).actionHandler = { [weak self] item in self?.\(methodName)(item) }"
            mutable = mutable.replacingCharacters(in: match.range, with: replacement) as NSString
          }
        }
        result = mutable as String
      }
    }

    return result
  }

  private static func foldOverridingExtensionsIntoSameFileClass(_ source: String) -> String {
    guard let extRegex = Self.extensionDeclRegex else { return source }

    var out = source
    let matches = extRegex.matches(in: out, range: NSRange(location: 0, length: (out as NSString).length))
    for match in matches.reversed() {
      guard let nameRange = Range(match.range(at: 1), in: out) else { continue }
      let className = String(out[nameRange])
      let extOpenBrace = match.range.location + match.range.length - 1
      guard let extCloseBrace = findMatchingBrace(in: out, openIndex: extOpenBrace) else { continue }
      let extBodyRange = NSRange(location: extOpenBrace + 1, length: extCloseBrace - extOpenBrace - 1)
      let extBody = (out as NSString).substring(with: extBodyRange)
      guard extBody.contains("override ") else { continue }

      // Locate the matching class declaration in the same file.
      guard let classRegex = try? NSRegularExpression(
        pattern: #"(?m)^[ \t]*(?:(?:public|internal|private|fileprivate|open|final)[ \t]+)*class[ \t]+"#
          + NSRegularExpression.escapedPattern(for: className)
          + #"\b[^{]*\{"#
      ),
      let classMatch = classRegex.firstMatch(in: out, range: NSRange(location: 0, length: match.range.location))
      else { continue }

      let classOpenBrace = classMatch.range.location + classMatch.range.length - 1
      guard let classCloseBrace = findMatchingBrace(in: out, openIndex: classOpenBrace) else { continue }

      let extFullRange = NSRange(location: match.range.location, length: extCloseBrace - match.range.location + 1)
      var mutable = out as NSString
      mutable = mutable.replacingCharacters(in: extFullRange, with: "") as NSString
      let insertLoc = classCloseBrace
      mutable = mutable.replacingCharacters(
        in: NSRange(location: insertLoc, length: 0),
        with: "\n" + extBody + "\n"
      ) as NSString
      out = mutable as String
    }
    return out
  }

  private static func findMatchingBrace(in text: String, openIndex: Int) -> Int? {
    SwiftSourceUtilities.findMatchingDelimiter(in: text, openIndex: openIndex, open: "{", close: "}")
  }

  private static func selectorString(from expr: String) -> String {
    var trimmed = expr
    if trimmed.hasPrefix("getter:") {
      trimmed = String(trimmed.dropFirst("getter:".count)).trimmingCharacters(in: .whitespaces)
    } else if trimmed.hasPrefix("setter:") {
      trimmed = String(trimmed.dropFirst("setter:".count)).trimmingCharacters(in: .whitespaces)
    }
    // Split off parameter list if present: e.g. `NSResponder.insertTab(_:)` -> `NSResponder.insertTab` + `(_:)`
    let basePart: String
    let paramPart: String
    if let openParen = trimmed.firstIndex(of: "("), let closeParen = trimmed.lastIndex(of: ")") {
      basePart = String(trimmed[..<openParen])
      paramPart = String(trimmed[trimmed.index(after: openParen)..<closeParen])
    } else {
      basePart = trimmed
      paramPart = ""
    }
    let methodName = basePart.split(separator: ".").last.map(String.init) ?? basePart
    if paramPart.isEmpty {
      return methodName
    }
    let labels = paramPart.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
    var out = methodName
    for (idx, label) in labels.enumerated() {
      if idx == 0 {
        out += ":"
      } else if label == "_" {
        out += ":"
      } else {
        out += "\(label):"
      }
    }
    return out
  }

  /// Resolves the `NATIVEAPI_INCLUDE_MODULES` / `NATIVEAPI_EXCLUDE_MODULES`
  /// environment override to pass to `swift build`.
  ///
  /// Precedence:
  /// 1. Explicit caller environment (`NATIVEAPI_INCLUDE_MODULES` or
  ///    `NATIVEAPI_EXCLUDE_MODULES`) — returns `nil` so the caller's environment
  ///    is inherited untouched.
  /// 2. Explicit main-target build setting (`NATIVEAPI_EXCLUDE_MODULES`, then
  ///    `NATIVEAPI_INCLUDE_MODULES`).
  /// 3. Automatic pruning via `inferredNativeAPIExcludeModules(...)`.
  /// Resolves the Foundation linkage mode (`none`, `essentials`, or `full`) for a target.
  /// Resolves the compile-time default `CrossSwiftUIAppearance` (`"iOS27"` or `"macOS27"`)
  /// for a project built through `SwiftPMBackend` (Windows, Linux, Wasm).
  ///
  /// Explicit `CROSS_SWIFTUI_APPEARANCE` overrides take precedence; otherwise
  /// iOS/mobile Xcode projects (such as `MobileUIGallery`) default to `"iOS27"`
  /// while macOS/desktop projects default to `"macOS27"`.
  public static func resolveDefaultAppearance(
    for project: ResolvedXcodeProject,
    environment: [String: String]? = nil
  ) -> String {
    let explicitRaw = environment?["CROSS_SWIFTUI_APPEARANCE"]
      ?? ProcessRunner.environmentValue("CROSS_SWIFTUI_APPEARANCE")
      ?? project.mainTarget.buildSettings["CROSS_SWIFTUI_APPEARANCE"]
    if let explicit = explicitRaw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
       !explicit.isEmpty
    {
      if explicit == "ios27" { return "iOS27" }
      if explicit == "macos27" { return "macOS27" }
    }

    let settings = project.mainTarget.buildSettings
    func normalizedToken(_ value: String) -> String {
      value.split(separator: "/").last.map(String.init) ?? value
    }
    func isDesktopToken(_ value: String) -> Bool {
      let token = normalizedToken(value)
      return token == "macos" || token.hasPrefix("macos") || token.contains("macosx")
    }
    func isMobileToken(_ value: String) -> Bool {
      let token = normalizedToken(value)
      return token == "ios"
        || token.contains("iphone")
        || token.contains("watchos")
        || token.contains("watchsimulator")
        || token.contains("appletv")
        || token.contains("tvos")
        || token.contains("xros")
        || token.contains("xrsimulator")
        || token.contains("visionos")
    }

    let rawSDKRoot = (settings["SDKROOT"] ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    if !rawSDKRoot.isEmpty && rawSDKRoot != "auto" {
      if isMobileToken(rawSDKRoot) { return "iOS27" }
      if isDesktopToken(rawSDKRoot) { return "macOS27" }
    }

    let supportedPlatforms = (settings["SUPPORTED_PLATFORMS"] ?? "")
      .lowercased()
      .split { $0.isWhitespace || $0 == "," }
      .map(String.init)
      .filter { !$0.isEmpty }
    if !supportedPlatforms.isEmpty {
      let supportsDesktop = supportedPlatforms.contains(where: isDesktopToken)
      let supportsMobile = supportedPlatforms.contains(where: isMobileToken)
      if supportsMobile && !supportsDesktop { return "iOS27" }
      if supportsDesktop && !supportsMobile { return "macOS27" }
    }

    let hasMacDeploymentTarget = !(settings["MACOSX_DEPLOYMENT_TARGET"]?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .isEmpty ?? true)
    let hasMobileDeploymentTarget =
      !(settings["IPHONEOS_DEPLOYMENT_TARGET"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
      || !(settings["WATCHOS_DEPLOYMENT_TARGET"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
      || !(settings["TVOS_DEPLOYMENT_TARGET"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
      || !(settings["XROS_DEPLOYMENT_TARGET"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    let hasTargetedDeviceFamily = !(settings["TARGETED_DEVICE_FAMILY"]?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .isEmpty ?? true)

    if (hasMobileDeploymentTarget || hasTargetedDeviceFamily) && !hasMacDeploymentTarget {
      return "iOS27"
    }
    return "macOS27"
  }

  /// CROSS_SWIFTUI_FOUNDATION overrides the project defaults. Windows and Linux can
  /// opt in via CROSS_SWIFTUI_DESKTOP_FOUNDATION without affecting web builds.
  public static func resolveFoundationMode(
    for project: ResolvedXcodeProject,
    platform: TargetPlatform,
    environment: [String: String]? = nil,
    additionalImports: Set<String> = []
  ) -> FoundationMode {
    guard platform == .wasm || platform == .windows || platform == .linux else { return .full }
    let desktopSetting = platform == .windows || platform == .linux
      ? project.mainTarget.buildSettings["CROSS_SWIFTUI_DESKTOP_FOUNDATION"] : nil
    let envVal = environment?["CROSS_SWIFTUI_FOUNDATION"]
      ?? ProcessRunner.environmentValue("CROSS_SWIFTUI_FOUNDATION")
      ?? desktopSetting
      ?? project.mainTarget.buildSettings["CROSS_SWIFTUI_FOUNDATION"]
    if let envVal, !envVal.isEmpty {
      switch envVal.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
      case "none", "zero": return .none
      case "essentials": return .essentials
      case "full": return .full
      default: break
      }
    }
    guard project.inferredCrossSwiftModules.contains("SwiftUI") else { return .full }
    if !project.remotePackages.isEmpty || !project.localPackages.isEmpty {
      return .full
    }

    let desktopHeavyImports: Set<String> = [
      "AppKit", "UIKit", "Cocoa", "CrossAppKit", "CrossUIKit", "CrossFoundation",
      "CoreGraphics", "CoreFoundation", "CoreText", "CoreServices", "ApplicationServices",
      "Carbon", "QuartzCore", "AVFoundation", "AVKit", "Security", "ServiceManagement",
      "JavaScriptCore", "SQLite3", "UniformTypeIdentifiers", "Network", "ImageIO",
      "PDFKit", "QuickLookUI", "QuickLookThumbnailing",
      "FoundationNetworking", "FoundationXML", "Dispatch", "WinSDK", "CoreAudio",
      "AudioToolbox", "CoreMedia", "EventKit", "CloudKit", "CryptoKit", "CommonCrypto",
      "Compression", "Accelerate", "Vision", "NaturalLanguage",
      "AuthenticationServices", "SystemConfiguration", "IOKit",
    ]
    let wasmHeavyImports: Set<String> = [
      "AppKit", "CoreText", "FoundationNetworking", "FoundationXML", "FoundationInternationalization",
    ]
    let disallowedImports = platform == .wasm ? wasmHeavyImports : desktopHeavyImports

    var activeImports = additionalImports
    var allSourceText = ""
    for target in project.allTargets {
      let activeSources = SwiftSourceUtilities.filterSources(target.swiftSources, for: platform)
      if !activeSources.isEmpty {
        let analysis = Self.cachedAnalyzeSwiftImports(in: activeSources)
        activeImports.formUnion(analysis.unconditionalImports)
        activeImports.formUnion(analysis.conditionalImports)
        for url in activeSources {
          if let text = Self.cachedSourceText(at: url) {
            allSourceText.append(text)
            allSourceText.append("\n")
          }
        }
      } else {
        activeImports.formUnion(target.importedModules)
      }
    }
    if !activeImports.isDisjoint(with: disallowedImports) {
      return .full
    }

    var fullFoundationTokens: [String] = [
      "DateFormatter", "ISO8601DateFormatter", "RelativeDateTimeFormatter",
      "ByteCountFormatter", "MeasurementFormatter", "DateComponentsFormatter",
      "NSRegularExpression", "XMLParser", "PropertyListSerialization",
      "NSKeyedArchiver", "NSKeyedUnarchiver", "NSAttributedString",
      "NSMutableAttributedString", "NSString", "NSData", "NSURL",
      "NSCoder", "NSCache", "Process(", "Pipe(", "OperationQueue",
      "CFRunLoop", "CFString", "NotificationCenter.default.addObserver",
      "NotificationCenter.default.post", "Notification.Name",
    ]
    if platform != .wasm {
      fullFoundationTokens += [
        "URLSession", "URLRequest", "HTTPURLResponse",
        "DispatchQueue", "DispatchSource", "DispatchTime",
        "MenuBarExtra", ".commands(", ".commands {",
        "NSApplicationDelegateAdaptor", "UIApplicationDelegateAdaptor",
        "NSViewRepresentable", "UIViewRepresentable",
        "NSViewControllerRepresentable", "UIViewControllerRepresentable",
        "NSHostingView", "UIHostingController", "NSWindow", "NSApp",
      ]
    }
    for token in fullFoundationTokens where allSourceText.contains(token) {
      return .full
    }

    if platform == .wasm || platform == .windows {
      let requiresEssentialsTokens = [
        "JSONDecoder", "JSONEncoder", "PropertyListDecoder", "PropertyListEncoder",
        "URLComponents", "URLQueryItem", "Predicate<", "#Predicate",
        "SortDescriptor", "Measurement<", "PersonNameComponents",
        "DateInterval", "ByteCountFormatStyle", "Regex(",
      ]
      if requiresEssentialsTokens.allSatisfy({ !allSourceText.contains($0) }) {
        return .none
      }
    }
    return .essentials
  }

  /// Enables NativeAPI's WASI multi-window host only when the project uses multi-window
  /// scenes or explicitly requests it (`NATIVEAPI_WASI_WEB=1`), avoiding ~35 MiB of unused
  /// CNativeAPI/libc++ objects in single-window WebAssembly apps.
  public static func shouldEnableWasmWindowHost(
    for project: ResolvedXcodeProject,
    nativeAPISwiftRoot: URL?
  ) -> Bool {
    guard Self.windowHostDirectory(nativeAPISwiftRoot) != nil else { return false }
    if let explicit = project.mainTarget.buildSettings["NATIVEAPI_WASI_WEB"]
      ?? ProcessRunner.environmentValue("NATIVEAPI_WASI_WEB"),
      !explicit.isEmpty
    {
      let norm = explicit.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      if norm == "1" || norm == "YES" || norm == "TRUE" { return true }
      if norm == "0" || norm == "NO" || norm == "FALSE" { return false }
    }
    let markers = [
      "Window(", "openWindow", "dismissWindow", "Settings {", "Settings{",
      "import NativeAPI", "import CNativeAPI",
    ]
    for target in project.allTargets {
      for url in SwiftSourceUtilities.filterSources(target.swiftSources, for: .wasm) {
        guard let text = Self.cachedSourceText(at: url) else { continue }
        if markers.contains(where: { text.contains($0) }) {
          return true
        }
      }
    }
    return false
  }

  public static func resolveNativeAPIModuleFilter(
    for project: ResolvedXcodeProject,
    platform: TargetPlatform,
    environment: [String: String]? = nil,
    additionalImports: Set<String> = [],
    foundationMode: FoundationMode = .full
  ) -> (key: String, value: String)? {
    func envValue(_ key: String) -> String? {
      if let environment {
        return environment[key]
      }
      return ProcessRunner.environmentValue(key)
    }
    if let envInclude = envValue("NATIVEAPI_INCLUDE_MODULES"), !envInclude.isEmpty {
      return nil
    }
    if let envExclude = envValue("NATIVEAPI_EXCLUDE_MODULES"), !envExclude.isEmpty {
      return nil
    }
    if let explicitExclude = project.mainTarget.buildSettings["NATIVEAPI_EXCLUDE_MODULES"],
       !explicitExclude.isEmpty
    {
      return (key: "NATIVEAPI_EXCLUDE_MODULES", value: explicitExclude)
    }
    if let explicitInclude = project.mainTarget.buildSettings["NATIVEAPI_INCLUDE_MODULES"],
       !explicitInclude.isEmpty
    {
      return (key: "NATIVEAPI_INCLUDE_MODULES", value: explicitInclude)
    }
    let excluded = inferredNativeAPIExcludeModules(
      for: project,
      platform: platform,
      environment: environment,
      additionalImports: additionalImports,
      foundationMode: foundationMode
    )
    guard !excluded.isEmpty else { return nil }
    return (key: "NATIVEAPI_EXCLUDE_MODULES", value: excluded.joined(separator: ","))
  }

  /// Computes the list of standalone `NativeAPI` C++/Swift module stems that are
  /// not referenced by `CrossSwiftUI`, `CrossAppKit`, `CrossFoundation`, or the
  /// project's active imported shims, so `nativeapi/bindings/swift/Package.swift`
  /// skips compiling and linking unused native modules.
  public static func inferredNativeAPIExcludeModules(
    for project: ResolvedXcodeProject,
    platform: TargetPlatform,
    environment: [String: String]? = nil,
    additionalImports: Set<String> = [],
    foundationMode: FoundationMode = .full
  ) -> [String] {
    guard platform == .linux || platform == .windows else { return [] }
    let pruned = prunedProductNames(
      project: project,
      platform: platform,
      environment: environment
    )
    let explicitExcludes = explicitExcludedProducts(project: project, environment: environment)
    var activeImports = Set<String>()
    for target in project.allTargets {
      if !target.swiftSources.isEmpty {
        let activeSources = SwiftSourceUtilities.filterSources(target.swiftSources, for: platform)
        let analysis = Self.cachedAnalyzeSwiftImports(in: activeSources)
        activeImports.formUnion(analysis.unconditionalImports)
        activeImports.formUnion(analysis.conditionalImports)
      } else {
        activeImports.formUnion(target.importedModules)
      }
    }
    activeImports.subtract(pruned)
    activeImports.formUnion(additionalImports.subtracting(explicitExcludes))
    // If the app or its dependencies directly import NativeAPI/CNativeAPI, keep the full surface.
    if activeImports.contains("NativeAPI") || activeImports.contains("CNativeAPI") {
      return []
    }
    var excluded: [String] = [
      "accessibility_manager",
      "capture_source",
      "keyboard_monitor",
      "notification_manager",
      "screen_capture",
      "screen_capture_common",
      "screen_capturer",
      "screen_recorder",
    ]
    if !activeImports.contains("AuthenticationServices") {
      // web_auth_session_linux.cpp depends on protocol_handler, so exclude both together.
      excluded.append("web_auth_session")
      excluded.append("protocol_handler")
    }
    if foundationMode != .essentials {
      // CrossSwiftUI's NativeAPIUserDefaultsStore uses NativeAPI.Preferences in essentials mode.
      excluded.append("preferences")
    }
    if !activeImports.contains("ServiceManagement") {
      excluded.append("launch_at_login")
    }
    if !activeImports.contains("Security") {
      excluded.append("secure_storage")
    }
    if foundationMode != .full {
      excluded += [
        "audio_capturer",
        "clipboard",
        "drag_source",
        "drop_target",
        "message_dialog",
        "shortcut",
        "shortcut_manager",
        "tray_icon",
        "tray_manager",
        "device_info",
        "app_info",
        "file_manager",
        "media_picker",
      ]
      if platform == .linux {
        // Upstream NativeAPI `core/src/modules.json` maps Linux `shortcut_portal` -> `["shortcut"]`.
        excluded.append("shortcut_portal")
      }
    }
    return Array(Set(excluded)).sorted()
  }

  private static func explicitExcludedProducts(
    project: ResolvedXcodeProject,
    environment: [String: String]? = nil
  ) -> Set<String> {
    var excluded = Set<String>()
    func addExcludedList(_ raw: String?) {
      guard let raw, !raw.isEmpty else { return }
      for item in raw.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
        let name = item.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
          excluded.insert(name)
        }
      }
    }
    let envRaw = environment != nil
      ? environment?["CROSS_SWIFT_EXCLUDE_PRODUCTS"]
      : ProcessRunner.environmentValue("CROSS_SWIFT_EXCLUDE_PRODUCTS")
    addExcludedList(envRaw)
    for target in project.allTargets {
      addExcludedList(target.buildSettings["CROSS_SWIFT_EXCLUDE_PRODUCTS"])
    }
    return excluded
  }

  private static func collectExternalPackageImports(
    project: ResolvedXcodeProject,
    adaptedRemotePackages: [String: URL],
    adaptedLocalPackages: [String: URL],
    platform: TargetPlatform
  ) -> Set<String> {
    var packageRoots: [URL] = []
    var seen = Set<String>()
    for url in adaptedRemotePackages.values {
      if seen.insert(url.standardizedFileURL.path).inserted {
        packageRoots.append(url)
      }
    }
    for local in project.localPackages {
      let url = adaptedLocalPackages[local.id] ?? local.path
      if seen.insert(url.standardizedFileURL.path).inserted {
        packageRoots.append(url)
      }
    }
    guard !packageRoots.isEmpty else { return [] }
    var swiftFiles: [URL] = []
    for root in packageRoots {
      DirectoryWalker.walk(at: root, skipsHiddenFiles: true) { fileURL, _ in
        let name = fileURL.lastPathComponent
        if name == ".build" || name == ".git" || name == "Tests" || name == "node_modules" {
          return .skipDescendants
        }
        if fileURL.pathExtension.lowercased() == "swift" {
          swiftFiles.append(fileURL)
        }
        return .descend
      }
    }
    let activeSources = SwiftSourceUtilities.filterSources(swiftFiles, for: platform)
    let analysis = Self.cachedAnalyzeSwiftImports(in: activeSources)
    return analysis.unconditionalImports.union(analysis.conditionalImports)
  }

  /// Returns product and shim names explicitly excluded via
  /// `CROSS_SWIFT_EXCLUDE_PRODUCTS` or imported only in platform-excluded
  /// Swift source files (for example `*.macOS.swift` when building for Windows
  /// or Linux), so unused packages and shims are neither adapted nor linked.
  internal static func prunedProductNames(
    project: ResolvedXcodeProject,
    platform: TargetPlatform,
    environment: [String: String]? = nil
  ) -> Set<String> {
    var allImported = Set<String>()
    var activeImported = Set<String>()
    for target in project.allTargets {
      for mod in target.importedModules {
        allImported.insert(mod.replacingOccurrences(of: "-", with: "_"))
      }
      if !target.swiftSources.isEmpty {
        let activeSources = SwiftSourceUtilities.filterSources(target.swiftSources, for: platform)
        let analysis = Self.cachedAnalyzeSwiftImports(in: activeSources)
        for mod in analysis.unconditionalImports.union(analysis.conditionalImports) {
          activeImported.insert(mod.replacingOccurrences(of: "-", with: "_"))
        }
      } else {
        for mod in target.importedModules {
          activeImported.insert(mod.replacingOccurrences(of: "-", with: "_"))
        }
      }
    }
    var pruned = explicitExcludedProducts(project: project, environment: environment)
    for mod in project.inferredCrossSwiftModules
      where mod != "SwiftUI" && mod != "CrossFoundation" && mod != "CrossSwiftUI"
    {
      let normalized = mod.replacingOccurrences(of: "-", with: "_")
      if allImported.contains(normalized) && !activeImported.contains(normalized) {
        pruned.insert(mod)
      }
    }
    for prod in project.productDependencies {
      let normalized = prod.productName.replacingOccurrences(of: "-", with: "_")
      if allImported.contains(normalized) && !activeImported.contains(normalized) {
        pruned.insert(prod.productName)
      }
      if platform == .android
        && (normalized == "NativeAPI" || normalized == "CNativeAPI")
      {
        pruned.insert(prod.productName)
      }
    }
    return pruned
  }

  private func prepareAdaptedPackages(
    desktopEssentials: Bool = false,
    project: ResolvedXcodeProject,
    platform: TargetPlatform,
    buildRoot: URL,
    crossSwiftRoot: URL,
    nativeAPISwiftRoot: URL? = nil,
    quiet: Bool = false
  ) throws -> (remote: [String: URL], local: [String: URL]) {
    var adaptedRemote: [String: URL] = [:]
    var adaptedLocal: [String: URL] = [:]
    let cacheRoot = buildRoot.deletingLastPathComponent().appendingPathComponent("AdaptedPackageCache")
    let stagingRoot = buildRoot.appendingPathComponent("AdaptedPackages")
    let allowedModules = CrossSwiftCatalog.allowedModules(for: platform, forPackageAdaptation: true)

    let consumerRefs = (project.remotePackages.isEmpty && project.localPackages.isEmpty)
      ? nil
      : PackageDependencyAdapter.ConsumerReferences.scan(project: project)

    let prunedProducts = Self.prunedProductNames(project: project, platform: platform)
    var remotesToAdapt = project.remotePackages.filter { remote in
      let pkgProducts = project.productDependencies.filter {
        $0.packageName?.caseInsensitiveCompare(remote.packageName) == .orderedSame
      }
      return pkgProducts.isEmpty || pkgProducts.contains { !prunedProducts.contains($0.productName) }
    }
    if !project.localPackages.isEmpty {
      let pins = XcodeProjectLoader.loadPackageResolvedPins(
        projectURL: project.projectURL,
        projectRootURL: project.projectRootURL
      )
      let transitive = SwiftSourceUtilities.discoverTransitiveRemoteDependencies(
        in: project.localPackages,
        pins: pins
      )
      for candidate in transitive.remotes {
        let alreadyPresent = remotesToAdapt.contains {
          XcodeProjectLoader.normalizeGitURL($0.repositoryURL)
            == XcodeProjectLoader.normalizeGitURL(candidate.repositoryURL)
            || $0.packageName.caseInsensitiveCompare(candidate.packageName) == .orderedSame
        }
        if !alreadyPresent {
          remotesToAdapt.append(candidate)
        }
      }
    }

    var remoteOverrides: [String: URL] = [:]
    for remote in remotesToAdapt {
      if platform == .wasm
        && (remote.packageName.caseInsensitiveCompare("JavaScriptKit") == .orderedSame
          || remote.repositoryURL.lowercased().contains("javascriptkit"))
      {
        continue
      }
      let checkoutDir: URL
      do {
        checkoutDir = try PackageDependencyAdapter.checkoutRemotePackage(
          remote,
          cacheRoot: cacheRoot,
          echoOutput: !quiet
        )
      } catch {
        ProcessRunner.writeStderr(
          "warning: failed to checkout remote package \(remote.repositoryURL) for adaptation: \(error)\n"
        )
        continue
      }
      let slug = ProcessRunner.sanitizedSlug(remote.packageName)
      let outputDir = stagingRoot.appendingPathComponent(slug.isEmpty ? remote.id : slug)
      if let adaptedURL = try PackageDependencyAdapter.adaptCheckoutIfNeeded(
        sourceRoot: checkoutDir,
        outputDirectory: outputDir,
        crossSwiftRoot: crossSwiftRoot,
        consumerReferences: consumerRefs,
        allowedCrossSwiftModules: allowedModules,
        desktopEssentials: desktopEssentials,
        useWasmBundleShim: platform == .wasm || platform == .android || platform == .harmonyos
      ) {
        adaptedRemote[remote.id] = adaptedURL
        remoteOverrides[remote.repositoryURL.lowercased()] = adaptedURL
        remoteOverrides[remote.packageName.lowercased()] = adaptedURL
        let urlLast = remote.repositoryURL
          .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
          .split(separator: "/").last.map(String.init) ?? ""
        let urlSlug = (urlLast.hasSuffix(".git") ? String(urlLast.dropLast(4)) : urlLast).lowercased()
        if !urlSlug.isEmpty {
          remoteOverrides[urlSlug] = adaptedURL
        }
      }
    }

    let normalizedNativeAPI = nativeAPISwiftRoot?.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
    for local in project.localPackages {
      let pkgProducts = project.productDependencies.filter {
        $0.packageName?.caseInsensitiveCompare(local.name) == .orderedSame
      }
      if !pkgProducts.isEmpty && pkgProducts.allSatisfy({ prunedProducts.contains($0.productName) }) {
        continue
      }
      if let normalizedNativeAPI,
         local.path.resolvingSymlinksInPath().standardizedFileURL.path.lowercased() == normalizedNativeAPI
      {
        // NativeAPI is already cross-platform and added directly via `nativeAPISwiftRoot`.
        continue
      }
      let slug = ProcessRunner.sanitizedSlug(local.name)
      let outputDir = stagingRoot.appendingPathComponent(slug.isEmpty ? local.id : slug)
      if let adaptedURL = try PackageDependencyAdapter.adaptCheckoutIfNeeded(
        sourceRoot: local.path,
        outputDirectory: outputDir,
        crossSwiftRoot: crossSwiftRoot,
        consumerReferences: consumerRefs,
        allowedCrossSwiftModules: allowedModules,
        desktopEssentials: desktopEssentials,
        useWasmBundleShim: platform == .wasm || platform == .android || platform == .harmonyos,
        adaptedRemoteOverrides: remoteOverrides,
        resolveRelativePaths: true
      ) {
        adaptedLocal[local.id] = adaptedURL
      }
    }

    return (remote: adaptedRemote, local: adaptedLocal)
  }

  public func generatePackageManifest(
    project: ResolvedXcodeProject,
    platform: TargetPlatform,
    configuration: BuildConfiguration,
    consoleSubsystem: Bool,
    crossSwiftRoot: URL,
    nativeAPISwiftRoot: URL?,
    compiledResourceURL: URL?,
    adaptedRemotePackages: [String: URL] = [:],
    adaptedLocalPackages: [String: URL] = [:],
    foundationMode: FoundationMode = .full,
    useWasmWindowHost: Bool? = nil
  ) -> String {
    let resolvedWasmWindowHost =
      useWasmWindowHost ?? Self.shouldEnableWasmWindowHost(for: project, nativeAPISwiftRoot: nativeAPISwiftRoot)
    let crossSwiftIdentity = crossSwiftRoot.lastPathComponent.lowercased()
    let nativeAPIIdentity = nativeAPISwiftRoot?.lastPathComponent.lowercased() ?? "swift"

    var seenPackageIdentities: Set<String> = [crossSwiftIdentity]
    var packageDecls: [String] = [
      "    .package(path: \(swiftStringLiteral(crossSwiftRoot.path)))"
    ]

    if platform == .wasm {
      packageDecls.append("    \(CrossSwiftCatalog.javaScriptKitPackageDeclaration)")
      seenPackageIdentities.insert("javascriptkit")
    }

    let needsDirectNativeAPI = platform != .android
      && nativeAPISwiftRoot != nil
      && project.allTargets.contains {
        $0.importedModules.contains("NativeAPI") || $0.importedModules.contains("CNativeAPI")
      }
    if needsDirectNativeAPI, let nativeAPISwiftRoot {
      if seenPackageIdentities.insert(nativeAPIIdentity).inserted {
        packageDecls.append("    .package(path: \(swiftStringLiteral(nativeAPISwiftRoot.path)))")
      }
    }

    let prunedProducts = Self.prunedProductNames(project: project, platform: platform)
    for local in project.localPackages {
      let pkgProducts = project.productDependencies.filter {
        $0.packageName?.caseInsensitiveCompare(local.name) == .orderedSame
      }
      if !pkgProducts.isEmpty && pkgProducts.allSatisfy({ prunedProducts.contains($0.productName) }) {
        continue
      }
      let localURL = adaptedLocalPackages[local.id] ?? local.path
      let localIdentity = localURL.lastPathComponent.lowercased()
      if seenPackageIdentities.insert(localIdentity).inserted {
        packageDecls.append("    .package(path: \(swiftStringLiteral(localURL.path)))")
      }
    }

    for remote in project.remotePackages {
      let pkgProducts = project.productDependencies.filter {
        $0.packageName?.caseInsensitiveCompare(remote.packageName) == .orderedSame
      }
      if !pkgProducts.isEmpty && pkgProducts.allSatisfy({ prunedProducts.contains($0.productName) }) {
        continue
      }
      if let adaptedURL = adaptedRemotePackages[remote.id] {
        let adaptedIdentity = adaptedURL.lastPathComponent.lowercased()
        if seenPackageIdentities.insert(adaptedIdentity).inserted {
          packageDecls.append("    .package(path: \(swiftStringLiteral(adaptedURL.path)))")
        }
        continue
      }
      let urlLast = remote.repositoryURL
        .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        .split(separator: "/").last.map(String.init) ?? remote.packageName
      let remoteIdentity = (urlLast.hasSuffix(".git") ? String(urlLast.dropLast(4)) : urlLast)
        .lowercased()
      guard seenPackageIdentities.insert(remoteIdentity).inserted else { continue }
      let reqExpr: String
      if let pinnedVersion = remote.pinnedVersion, !pinnedVersion.isEmpty {
        reqExpr = "exact: \(swiftStringLiteral(pinnedVersion))"
      } else if let pinnedRev = remote.pinnedRevision, !pinnedRev.isEmpty {
        reqExpr = "revision: \(swiftStringLiteral(pinnedRev))"
      } else {
        switch remote.requirement {
        case .upToNextMajor(let v): reqExpr = "from: \(swiftStringLiteral(v))"
        case .upToNextMinor(let v): reqExpr = ".upToNextMinor(from: \(swiftStringLiteral(v)))"
        case .exact(let v): reqExpr = "exact: \(swiftStringLiteral(v))"
        case .range(let from, let to): reqExpr = "\(swiftStringLiteral(from))..<\(swiftStringLiteral(to))"
        case .branch(let b): reqExpr = "branch: \(swiftStringLiteral(b))"
        case .revision(let r): reqExpr = "revision: \(swiftStringLiteral(r))"
        }
      }
      packageDecls.append("    .package(url: \(swiftStringLiteral(remote.repositoryURL)), \(reqExpr))")
    }

    let remoteIdentityByPkgName: [String: String] = Dictionary(
      uniqueKeysWithValues: project.remotePackages.map { pkg in
        if let adaptedURL = adaptedRemotePackages[pkg.id] {
          return (pkg.packageName.lowercased(), adaptedURL.lastPathComponent.lowercased())
        }
        let urlLast = pkg.repositoryURL
          .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
          .split(separator: "/").last.map(String.init) ?? pkg.packageName
        let slug = urlLast.hasSuffix(".git") ? String(urlLast.dropLast(4)) : urlLast
        return (pkg.packageName.lowercased(), slug)
      }
    )
    let localIdentityByPkgName: [String: String] = Dictionary(
      uniqueKeysWithValues: project.localPackages.map { pkg in
        let resolvedURL = adaptedLocalPackages[pkg.id] ?? pkg.path
        return (pkg.name.lowercased(), resolvedURL.lastPathComponent.lowercased())
      }
    )

    let usesSwift6Tools = platform != .wasm && project.allTargets.contains(where: Self.isSwift6Target)
    var targetDecls: [String] = []
    for target in project.allTargets {
      let isMain = target.name == project.mainTarget.name
      let targetUsesSwift6 = usesSwift6Tools && Self.isSwift6Target(target)
      var deps: [String] = []
      var seenDeps = Set<String>()

      func addDep(_ expr: String) {
        if seenDeps.insert(expr).inserted { deps.append("        \(expr)") }
      }

      if !target.cSources.isEmpty && !target.swiftSources.isEmpty {
        let cName = "\(target.name)C"
        targetDecls.append("""
            .target(
              name: \(swiftStringLiteral(cName)),
              publicHeadersPath: "include"
            )
        """)
        addDep(swiftStringLiteral(cName))
      }

      if isMain {
        for internalTarget in project.internalTargets {
          addDep(swiftStringLiteral(internalTarget.name))
        }
      }

      let allowedPlatformModules = CrossSwiftCatalog.allowedModules(for: platform)
      for mod in project.inferredCrossSwiftModules {
        guard allowedPlatformModules.contains(mod) else { continue }
        if foundationMode == .essentials, platform == .windows || platform == .linux,
           Self.legacyDesktopModules.contains(mod) { continue }
        guard !prunedProducts.contains(mod) else { continue }
        if mod == "SQLite3" && platform != .windows && platform != .linux { continue }
        if target.importedModules.contains(mod)
          || (isMain && mod == "SwiftUI" && project.inferredCrossSwiftModules.contains("SwiftUI"))
        {
          addDep(".product(name: \(swiftStringLiteral(mod)), package: \(swiftStringLiteral(crossSwiftIdentity)))")
        }
      }
      if (platform == .linux || platform == .windows || platform == .wasm || platform == .harmonyos)
        && foundationMode != .none
        && (!target.swiftSources.isEmpty
          || target.importedModules.contains("Foundation")
          || target.importedModules.contains("CrossFoundation"))
      {
        addDep(".product(name: \"CrossFoundation\", package: \(swiftStringLiteral(crossSwiftIdentity)))")
      }
      if platform == .wasm && target.importedModules.contains("JavaScriptKit") {
        addDep(".product(name: \"JavaScriptKit\", package: \"javascriptkit\")")
      }
      if platform != .android && nativeAPISwiftRoot != nil {
        if target.importedModules.contains("NativeAPI") {
          addDep(".product(name: \"NativeAPI\", package: \(swiftStringLiteral(nativeAPIIdentity)))")
        }
        if target.importedModules.contains("CNativeAPI") {
          addDep(".product(name: \"CNativeAPI\", package: \(swiftStringLiteral(nativeAPIIdentity)))")
        }
      }

      for prod in project.productDependencies where prod.targetName == target.name {
        if prunedProducts.contains(prod.productName) { continue }
        if let pkgName = prod.packageName?.lowercased() {
          if let localId = localIdentityByPkgName[pkgName] {
            addDep(".product(name: \(swiftStringLiteral(prod.productName)), package: \(swiftStringLiteral(localId)))")
          } else if let remoteId = remoteIdentityByPkgName[pkgName] {
            addDep(".product(name: \(swiftStringLiteral(prod.productName)), package: \(swiftStringLiteral(remoteId)))")
          }
        }
      }

      var swiftSettingsLines: [String] = []
      if foundationMode != .full && (platform == .windows || platform == .linux || platform == .wasm) {
        swiftSettingsLines.append(#"        .define("CROSS_SWIFTUI_ESSENTIALS")"#)
        if foundationMode == .none {
          swiftSettingsLines.append(#"        .define("CROSS_SWIFTUI_ZERO_FOUNDATION")"#)
        }
      }
      if usesSwift6Tools && !targetUsesSwift6 {
        swiftSettingsLines.append("        .swiftLanguageMode(.v5)")
      }
      if !targetUsesSwift6 {
        swiftSettingsLines.append("        .enableUpcomingFeature(\"BareSlashRegexLiterals\")")
        swiftSettingsLines.append("        .enableUpcomingFeature(\"IsolatedDefaultValues\")")
        swiftSettingsLines.append("        .enableUpcomingFeature(\"GlobalActorIsolatedTypesUsability\")")
      }
      for cond in target.activeCompilationConditions {
        if cond == "DEBUG" && configuration != .debug { continue }
        swiftSettingsLines.append("        .define(\(swiftStringLiteral(cond)))")
      }
      if target.defaultActorIsolation?.caseInsensitiveCompare("MainActor") == .orderedSame {
        swiftSettingsLines.append("        .unsafeFlags([\"-Xfrontend\", \"-default-isolation\", \"-Xfrontend\", \"MainActor\"])")
      }

      var linkerSettingLines: [String] = []
      if isMain {
        let extraLibSearchPaths = Self.resolvedLibrarySearchPaths(for: target, projectRoot: project.projectRootURL)
        let extraLibNames = Self.resolvedLinkedLibraries(for: target)

        if platform == .windows {
          var flags = ["-Xlinker", "/STACK:\(CrossSwiftCatalog.defaultStackSizeBytes)"]
          if !consoleSubsystem {
            flags += ["-Xlinker", "/SUBSYSTEM:WINDOWS", "-Xlinker", "/ENTRY:mainCRTStartup"]
          }
          if configuration == .release {
            flags += ["-Xlinker", "/OPT:REF", "-Xlinker", "/OPT:ICF", "-Xlinker", "/DEBUG:NONE"]
          } else {
            // Keep CodeView PDB debugging but drop unreferenced code (and the DLLs only it imports).
            flags += ["-Xlinker", "/OPT:REF"]
          }
          if let compiledResourceURL {
            flags += ["-Xlinker", compiledResourceURL.path]
          }
          for dir in extraLibSearchPaths {
            flags += ["-Xlinker", "/LIBPATH:\(dir.path)"]
          }
          for lib in extraLibNames {
            let resolved = Self.resolveWindowsImportLibrary(named: lib, in: extraLibSearchPaths)
            flags += ["-Xlinker", resolved]
          }
          linkerSettingLines.append("        .unsafeFlags([\(flags.map(swiftStringLiteral).joined(separator: ", "))])")
        } else if platform == .linux {
          var flags = ["-Xlinker", "-rpath", "-Xlinker", "$ORIGIN/lib"]
          if configuration == .release {
            flags += ["-Xlinker", "--gc-sections", "-Xlinker", "-s"]
          }
          for dir in extraLibSearchPaths {
            flags += ["-L\(dir.path)"]
          }
          for lib in extraLibNames {
            flags += ["-l\(lib)"]
          }
          linkerSettingLines.append("        .unsafeFlags([\(flags.map(swiftStringLiteral).joined(separator: ", "))])")
        } else if platform == .android {
          // NativeAPI's Android loop references ALooper_forThread, so the
          // platform library must be a direct dependency: an app library
          // loaded alone (without an FFI dependency that pulls libandroid in)
          // otherwise fails dlopen with "cannot locate symbol".
          var flags: [String] = []
          let ndkPath = ProcessRunner.environmentValue("ANDROID_NDK_HOME")
            ?? ProcessRunner.environmentValue("ANDROID_NDK_ROOT")
          if let ndkPath, !ndkPath.isEmpty {
            let api = ProcessRunner.environmentValue("ANDROID_API_LEVEL") ?? "23"
            let prebuilt = URL(fileURLWithPath: ndkPath)
              .appendingPathComponent("toolchains/llvm/prebuilt")
            let hosts = (try? FileManager.default.contentsOfDirectory(
              at: prebuilt, includingPropertiesForKeys: nil)) ?? []
            for host in hosts {
              for arch in ["aarch64-linux-android", "x86_64-linux-android"] {
                let dir = host.appendingPathComponent("sysroot/usr/lib")
                  .appendingPathComponent(arch).appendingPathComponent(api)
                if FileManager.default.fileExists(
                  atPath: dir.appendingPathComponent("libandroid.so").path) {
                  flags.append("-L\(dir.path)")
                }
              }
            }
          }
          flags += ["-landroid", "-llog"]
          if configuration == .release {
            flags += ["-Xlinker", "--gc-sections"]
          }
          let abis = AndroidBuilder.resolveAndroidABIs(for: project)
          let primaryABI = abis.first ?? "arm64-v8a"
          var addedDirs = Set<String>()
          let fm = FileManager.default
          for lib in extraLibNames {
            var matched = false
            for baseDir in extraLibSearchPaths {
              for candidateDir in [baseDir.appendingPathComponent(primaryABI), baseDir] {
                let soFile = candidateDir.appendingPathComponent("lib\(lib).so")
                let aFile = candidateDir.appendingPathComponent("lib\(lib).a")
                if fm.fileExists(atPath: soFile.path) || fm.fileExists(atPath: aFile.path) {
                  if addedDirs.insert(candidateDir.path).inserted {
                    flags.append("-L\(candidateDir.path)")
                  }
                  flags.append("-l\(lib)")
                  matched = true
                  break
                }
              }
              if matched { break }
            }
          }
          linkerSettingLines.append(
            "        .unsafeFlags([\(flags.map(swiftStringLiteral).joined(separator: ", "))], .when(platforms: [.android]))"
          )
        } else if platform == .wasm {
          var flags = ["-Xlinker", "-z", "-Xlinker", "stack-size=\(CrossSwiftCatalog.defaultStackSizeBytes)"]
          if resolvedWasmWindowHost {
            flags += ["-Xlinker", "--export=nativeapi_window_attach"]
          }
          if configuration == .release {
            flags += ["-Xlinker", "--gc-sections", "-Xlinker", "--strip-all"]
          }
          linkerSettingLines.append(
            "        .unsafeFlags([\(flags.map(swiftStringLiteral).joined(separator: ", "))], .when(platforms: [.wasi]))"
          )
        }
      }

      let declType = (isMain && platform != .android) ? ".executableTarget" : ".target"
      let targetEntryName = isMain ? target.executableName : target.name
      let pathLine = isMain && target.executableName != target.name
        ? ",\n      path: \(swiftStringLiteral("Sources/\(target.name)"))"
        : ""
      let depsSection = deps.isEmpty ? "[]" : "[\n\(deps.joined(separator: ",\n"))\n      ]"
      let swiftSettingsSection = swiftSettingsLines.isEmpty
        ? ""
        : ",\n      swiftSettings: [\n\(swiftSettingsLines.joined(separator: ",\n"))\n      ]"
      let linkerSection = linkerSettingLines.isEmpty
        ? ""
        : ",\n      linkerSettings: [\n\(linkerSettingLines.joined(separator: ",\n"))\n      ]"

      targetDecls.append("""
          \(declType)(
            name: \(swiftStringLiteral(targetEntryName)),
            dependencies: \(depsSection)\(pathLine)\(swiftSettingsSection)\(linkerSection)
          )
      """)
    }

    let execName = project.mainTarget.executableName
    let toolsVersion = usesSwift6Tools ? "6.0" : "5.9"
    let productDecl = platform == .android
      ? ".library(name: \(swiftStringLiteral(execName)), type: .dynamic, targets: [\(swiftStringLiteral(execName))])"
      : ".executable(name: \(swiftStringLiteral(execName)), targets: [\(swiftStringLiteral(execName))])"
    return """
    // swift-tools-version: \(toolsVersion)
    import PackageDescription

    let package = Package(
      name: \(swiftStringLiteral(project.projectName)),
      platforms: [.macOS(.v14)],
      products: [
        \(productDecl)
      ],
      dependencies: [
    \(packageDecls.joined(separator: ",\n"))
      ],
      targets: [
    \(targetDecls.joined(separator: ",\n"))
      ],
      cxxLanguageStandard: .cxx17
    )
    """
  }

  internal static func resolvedLibrarySearchPaths(
    for target: ResolvedTarget,
    projectRoot: URL
  ) -> [URL] {
    var result: [URL] = []
    var seen = Set<String>()
    func appendSearchPath(_ rawPath: String) {
      let cleaned = rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
      if cleaned.isEmpty || cleaned == "$(inherited)" || cleaned == "${inherited}" {
        return
      }
      let expanded = cleaned
        .replacingOccurrences(of: "$(SRCROOT)", with: projectRoot.path)
        .replacingOccurrences(of: "${SRCROOT}", with: projectRoot.path)
        .replacingOccurrences(of: "$(PROJECT_DIR)", with: projectRoot.path)
        .replacingOccurrences(of: "${PROJECT_DIR}", with: projectRoot.path)
      let url = URL(fileURLWithPath: expanded, relativeTo: projectRoot).standardizedFileURL
      if seen.insert(url.path).inserted {
        result.append(url)
      }
    }
    if let raw = target.buildSettings["LIBRARY_SEARCH_PATHS"], !raw.isEmpty {
      for token in splitShellSettingTokens(raw) {
        appendSearchPath(token)
      }
    }
    if let rawLdFlags = target.buildSettings["OTHER_LDFLAGS"], !rawLdFlags.isEmpty {
      let tokens = splitShellSettingTokens(rawLdFlags)
      var idx = 0
      while idx < tokens.count {
        let token = tokens[idx].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        idx += 1
        if token == "-L", idx < tokens.count {
          appendSearchPath(tokens[idx])
          idx += 1
        } else if token.hasPrefix("-L"), token.count > 2 {
          appendSearchPath(String(token.dropFirst(2)))
        }
      }
    }
    return result
  }

  internal static func resolvedLinkedLibraries(for target: ResolvedTarget) -> [String] {
    guard let raw = target.buildSettings["OTHER_LDFLAGS"], !raw.isEmpty else {
      return []
    }
    let tokens = splitShellSettingTokens(raw)
    var libs: [String] = []
    var seen = Set<String>()
    var idx = 0
    while idx < tokens.count {
      let token = tokens[idx].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
      idx += 1
      if token.isEmpty || token == "$(inherited)" || token == "${inherited}" {
        continue
      }
      if token == "-l", idx < tokens.count {
        let name = tokens[idx].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        idx += 1
        if !name.isEmpty && seen.insert(name).inserted {
          libs.append(name)
        }
      } else if token.hasPrefix("-l"), token.count > 2 {
        let name = String(token.dropFirst(2))
        if seen.insert(name).inserted {
          libs.append(name)
        }
      } else if token.hasPrefix("-Wl,-needed-l"), token.count > 13 {
        let name = String(token.dropFirst(13))
        if seen.insert(name).inserted {
          libs.append(name)
        }
      } else if token.hasPrefix("-Wl,-l"), token.count > 6 {
        let name = String(token.dropFirst(6))
        if seen.insert(name).inserted {
          libs.append(name)
        }
      }
    }
    return libs
  }

  private static func resolveWindowsImportLibrary(named lib: String, in searchDirs: [URL]) -> String {
    let fm = FileManager.default
    let candidates = [
      "\(lib).dll.lib",
      "\(lib).lib",
      "lib\(lib).dll.lib",
      "lib\(lib).lib",
    ]
    for dir in searchDirs {
      for candidate in candidates {
        if fm.fileExists(atPath: dir.appendingPathComponent(candidate).path) {
          return candidate
        }
      }
    }
    return "\(lib).lib"
  }

  private static func splitShellSettingTokens(_ raw: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var inQuote: Character? = nil
    for ch in raw {
      if let quote = inQuote {
        if ch == quote {
          inQuote = nil
        } else {
          current.append(ch)
        }
      } else if ch == "\"" || ch == "'" {
        inQuote = ch
      } else if ch.isWhitespace {
        if !current.isEmpty {
          tokens.append(current)
          current = ""
        }
      } else {
        current.append(ch)
      }
    }
    if !current.isEmpty {
      tokens.append(current)
    }
    return tokens
  }

  private static func isSwift6Target(_ target: ResolvedTarget) -> Bool {
    let raw = (target.swiftVersion.isEmpty ? (target.buildSettings["SWIFT_VERSION"] ?? "") : target.swiftVersion)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let firstPart = raw.split(separator: ".").first,
          let major = Int(firstPart)
    else {
      return false
    }
    return major >= 6
  }

  private func swiftStringLiteral(_ value: String) -> String {
    CodegenEscaping.swiftStringLiteral(value)
  }
}
