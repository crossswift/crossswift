import Foundation

public enum HarmonyFormFactor: String, Equatable, Sendable {
  case mobile
  case desktop
}

public struct HarmonyBuildArtifacts: Sendable {
  public let runtimeDirectory: URL
  public let appObjectURL: URL
  public let internalObjectNames: [String]
  public let staticLinuxSDKURL: URL
  public let nativeAPISwiftRoot: URL?
  public let usesDesktopShims: Bool
  public let usesSwiftArkUI: Bool
  public let isDesktopApp: Bool?

  public init(
    runtimeDirectory: URL,
    appObjectURL: URL,
    internalObjectNames: [String],
    staticLinuxSDKURL: URL,
    nativeAPISwiftRoot: URL? = nil,
    usesDesktopShims: Bool = false,
    usesSwiftArkUI: Bool = false,
    isDesktopApp: Bool? = nil
  ) {
    self.runtimeDirectory = runtimeDirectory
    self.appObjectURL = appObjectURL
    self.internalObjectNames = internalObjectNames
    self.staticLinuxSDKURL = staticLinuxSDKURL
    self.nativeAPISwiftRoot = nativeAPISwiftRoot
    self.usesDesktopShims = usesDesktopShims
    self.usesSwiftArkUI = usesSwiftArkUI
    self.isDesktopApp = isDesktopApp
  }
}

public enum HarmonyBuilder {
  public static func resolveStaticLinuxSDK(crossSwiftRoot: URL) throws -> URL {
    let fm = FileManager.default
    var candidates: [URL] = []

    if let envPath = ProcessRunner.environmentValue("SWIFT_STATIC_LINUX_SDK"), !envPath.isEmpty {
      let url = URL(fileURLWithPath: envPath).standardizedFileURL
      candidates.append(url)
      candidates.append(
        url.appendingPathComponent(
          "swift-6.4.2-RELEASE_static-linux-0.1.0/swift-linux-musl/musl-1.2.5.sdk/aarch64"
        )
      )
    }

    let home = fm.homeDirectoryForCurrentUser
    let sdkRoots = [
      home.appendingPathComponent("Library/org.swift.swiftpm/swift-sdks"),
      home.appendingPathComponent(".swiftpm/swift-sdks"),
    ]
    for root in sdkRoots where fm.fileExists(atPath: root.path) {
      DirectoryWalker.walk(at: root, skipsHiddenFiles: true) { url, _ in
        if url.lastPathComponent == "aarch64",
           url.path.contains("musl-"),
           fm.fileExists(atPath: url.appendingPathComponent("usr/lib/swift_static/linux-static").path)
        {
          candidates.append(url.standardizedFileURL)
          return .skipDescendants
        }
        return .descend
      }
    }

    for candidate in candidates {
      let staticLibs = candidate.appendingPathComponent("usr/lib/swift_static/linux-static")
      if fm.fileExists(atPath: staticLibs.path) {
        return candidate
      }
    }

    throw BuildBackendError.toolMissing(
      "Could not locate the ARM64 Swift Static Linux SDK (musl-1.2.5.sdk/aarch64). Set SWIFT_STATIC_LINUX_SDK or install swift-\(CrossSwiftCatalog.defaultSwiftToolchainVersion)-RELEASE_static-linux-0.1.0."
    )
  }

  public static func locateHarmonySwiftc() throws -> (executable: URL, prefixArgs: [String], suffixArgs: [String]) {
    let fm = FileManager.default
    if let toolchainBin = ProcessRunner.environmentValue("SWIFT_TOOLCHAIN_BIN"), !toolchainBin.isEmpty {
      let swiftc = URL(fileURLWithPath: toolchainBin).appendingPathComponent("swiftc")
      if fm.isExecutableFile(atPath: swiftc.path) {
        return (swiftc, [], [])
      }
    }

    let extraDirs = ToolchainDiscovery.swiftlySearchDirectories()
    if let swiftly = ProcessRunner.findExecutable(named: ["swiftly"], extraDirectories: extraDirs) {
      let toolchain =
        ProcessRunner.environmentValue("SWIFT_HARMONY_TOOLCHAIN")
        ?? CrossSwiftCatalog.defaultSwiftToolchainVersion
      if let check = try? ProcessRunner.run(
        executable: swiftly,
        arguments: ["run", "+\(toolchain)", "swiftc", "--version"]
      ), check.exitCode == 0 {
        return (swiftly, ["run", "+\(toolchain)", "swiftc"], [])
      }
    }

    if let swiftc = ProcessRunner.findExecutable(named: ["swiftc"], extraDirectories: extraDirs) {
      return (swiftc, [], [])
    }

    throw BuildBackendError.toolMissing(
      "Could not locate Swift \(CrossSwiftCatalog.defaultSwiftToolchainVersion) 'swiftc' for HarmonyOS cross-compilation; set SWIFT_TOOLCHAIN_BIN or install via swiftly."
    )
  }

  public static func detectMainAppTypeName(in swiftSources: [URL]) -> String? {
    SwiftSourceUtilities.detectMainAppTypeName(in: swiftSources)
  }

  public static func usesDesktopShims(project: ResolvedXcodeProject) -> Bool {
    let nonSwiftUI = project.inferredCrossSwiftModules.filter {
      $0 != "SwiftUI" && $0 != "CrossSwiftUIRuntime"
    }
    if !nonSwiftUI.isEmpty { return true }
    return project.allTargets.contains { target in
      target.importedModules.contains { CrossSwiftCatalog.desktopIndicatorModules.contains($0) }
    }
  }

  /// Resolves whether a HarmonyOS build targets desktop (`2in1` / PC) or mobile
  /// (`phone`, `tablet`, `2in1`) semantics without conflating desktop form factor
  /// with whether extra Apple-framework compatibility shims must be compiled.
  public static func formFactor(
    for project: ResolvedXcodeProject,
    usesDesktopShims: Bool? = nil
  ) -> HarmonyFormFactor {
    let target = project.mainTarget
    let settings = target.buildSettings

    let rawSDKRoot = (settings["SDKROOT"] ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    if !rawSDKRoot.isEmpty && rawSDKRoot != "auto" {
      if isMobileApplePlatformToken(rawSDKRoot) {
        return .mobile
      }
      if isDesktopApplePlatformToken(rawSDKRoot) {
        return .desktop
      }
    }

    let supportedPlatforms = (settings["SUPPORTED_PLATFORMS"] ?? "")
      .lowercased()
      .split { $0.isWhitespace || $0 == "," }
      .map(String.init)
      .filter { !$0.isEmpty }
    if !supportedPlatforms.isEmpty {
      let supportsDesktop = supportedPlatforms.contains(where: isDesktopApplePlatformToken)
      let supportsMobile = supportedPlatforms.contains(where: isMobileApplePlatformToken)
      if supportsDesktop && !supportsMobile {
        return .desktop
      }
      if supportsMobile && !supportsDesktop {
        return .mobile
      }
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

    if hasMacDeploymentTarget && !hasMobileDeploymentTarget && !hasTargetedDeviceFamily {
      return .desktop
    }
    if (hasMobileDeploymentTarget || hasTargetedDeviceFamily) && !hasMacDeploymentTarget {
      return .mobile
    }

    if target.isAccessoryApp {
      return .desktop
    }

    let resolvedDesktopShims = usesDesktopShims ?? Self.usesDesktopShims(project: project)
    return resolvedDesktopShims ? .desktop : .mobile
  }

  public static func isDesktopApp(
    project: ResolvedXcodeProject,
    usesDesktopShims: Bool? = nil
  ) -> Bool {
    formFactor(for: project, usesDesktopShims: usesDesktopShims) == .desktop
  }

  public static func swiftCompilationConditions(
    for project: ResolvedXcodeProject,
    usesDesktopShims: Bool? = nil
  ) -> [String] {
    let resolvedDesktopShims = usesDesktopShims ?? Self.usesDesktopShims(project: project)
    var conditions = ["CROSS_SWIFTUI_HARMONY"]
    if isDesktopApp(project: project, usesDesktopShims: resolvedDesktopShims) {
      conditions.append("CROSS_SWIFTUI_HARMONY_DESKTOP")
    }
    if resolvedDesktopShims {
      conditions.append("CROSS_SWIFTUI_HARMONY_SHIMS")
    }
    return conditions
  }

  private static func normalizedPlatformToken(_ value: String) -> String {
    value.split(separator: "/").last.map(String.init) ?? value
  }

  private static func isDesktopApplePlatformToken(_ value: String) -> Bool {
    let token = normalizedPlatformToken(value)
    return token == "macos" || token.hasPrefix("macos") || token.contains("macosx")
  }

  private static func isMobileApplePlatformToken(_ value: String) -> Bool {
    let token = normalizedPlatformToken(value)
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

  public static func build(
    project: ResolvedXcodeProject,
    configuration: BuildConfiguration,
    buildRoot: URL,
    compiledAssets: CompiledAssets,
    crossSwiftRoot: URL,
    nativeAPISwiftRoot: URL,
    dependencyPackages: [URL] = [],
    quiet: Bool = false
  ) throws -> HarmonyBuildArtifacts {
    let fm = FileManager.default
    let sdkURL = try resolveStaticLinuxSDK(crossSwiftRoot: crossSwiftRoot)
    let resourcesURL = sdkURL.appendingPathComponent("usr/lib/swift_static")
    let runtimeDir = buildRoot.appendingPathComponent("runtime")
    try fm.createDirectory(at: runtimeDir, withIntermediateDirectories: true)

    let buildOhosScript = nativeAPISwiftRoot.appendingPathComponent("scripts/build-ohos.sh")
    guard fm.fileExists(atPath: buildOhosScript.path) else {
      throw BuildBackendError.toolMissing(
        "Missing HarmonyOS build script at '\(buildOhosScript.path)'."
      )
    }

    let home = fm.homeDirectoryForCurrentUser
    var pathParts = [
      home.appendingPathComponent(".swiftly/bin").path,
      home.appendingPathComponent(".local/share/swiftly/bin").path,
    ]
    if let existing = ProcessRunner.environmentValue("PATH"), !existing.isEmpty {
      pathParts.append(existing)
    }
    let swiftcTool = try locateHarmonySwiftc()
    var envOverrides = ["PATH": pathParts.joined(separator: ":")]
    if ProcessRunner.environmentValue("SWIFT_TOOLCHAIN_BIN")?.isEmpty != false,
       swiftcTool.executable.lastPathComponent == "swiftc"
    {
      envOverrides["SWIFT_TOOLCHAIN_BIN"] = swiftcTool.executable.deletingLastPathComponent().path
    }

    let desktopShims = usesDesktopShims(project: project)
    let desktopApp = isDesktopApp(project: project, usesDesktopShims: desktopShims)
    let harmonyCompileConditions = swiftCompilationConditions(
      for: project,
      usesDesktopShims: desktopShims
    )
    let harmonyDefineFlags = harmonyCompileConditions.flatMap { ["-D", $0] }
    let compileConfigStampURL = buildRoot.appendingPathComponent(".harmony-compile-config.stamp")
    let compileConfigFingerprint = [
      "configuration=\(configuration.rawValue)",
      "desktopApp=\(desktopApp)",
      "desktopShims=\(desktopShims)",
      "defines=\(harmonyCompileConditions.joined(separator: ","))",
    ].joined(separator: "\n") + "\n"
    try IncrementalFileWriter.writeIfChanged(
      text: compileConfigFingerprint,
      to: compileConfigStampURL
    )

    // 1. Build NativeAPI.o and stage Swift/Foundation static archives via nativeapi/bindings/swift/scripts/build-ohos.sh
    let nativeObjURL = runtimeDir.appendingPathComponent("NativeAPI.o")
    let nativeModURL = runtimeDir.appendingPathComponent("NativeAPI.swiftmodule")
    let nativeAPISources = collectSwiftFiles(in: nativeAPISwiftRoot.appendingPathComponent("Sources/NativeAPI"))
    let needsNativeAPIBuild = !isUpToDate(
      outputs: [nativeObjURL, nativeModURL],
      inputs: nativeAPISources + [buildOhosScript]
    )
    if needsNativeAPIBuild {
      let bashURL = ProcessRunner.findExecutable(named: ["bash"]) ?? URL(fileURLWithPath: "/bin/bash")
      let nativeLog = buildRoot.appendingPathComponent("harmony-nativeapi.log")
      if !quiet {
        ProcessRunner.writeStdoutLine(
          "Building HarmonyOS NativeAPI runtime — log: \(nativeLog.path)"
        )
      }
      let nativeRes = try ProcessRunner.run(
        executable: bashURL,
        arguments: [buildOhosScript.path, sdkURL.path, runtimeDir.path],
        workingDirectory: buildRoot,
        environmentOverrides: envOverrides,
        logFile: nativeLog,
        echoOutput: !quiet
      )
      if nativeRes.exitCode != 0 {
        throw ProcessRunnerError.commandFailed(
          command: "bash \(buildOhosScript.path) \(sdkURL.path) \(runtimeDir.path)",
          exitCode: nativeRes.exitCode,
          output: nativeRes.stdout
        )
      }
    }

    func stageSDKArchive(from srcURL: URL) throws {
      guard fm.fileExists(atPath: srcURL.path) else { return }
      let dstURL = runtimeDir.appendingPathComponent(srcURL.lastPathComponent)
      if !fm.fileExists(atPath: dstURL.path) {
        try fm.copyItem(at: srcURL, to: dstURL)
      }
    }

    let swiftStaticLibs = sdkURL.appendingPathComponent("usr/lib/swift_static/linux-static")
    let usrLibs = sdkURL.appendingPathComponent("usr/lib")
    try stageSDKArchive(from: swiftStaticLibs.appendingPathComponent("libswiftObservation.a"))
    if configuration == .debug {
      try stageSDKArchive(from: swiftStaticLibs.appendingPathComponent("libswiftSwiftOnoneSupport.a"))
    }
    if desktopShims {
      for libName in [
        "libFoundationNetworking.a",
        "lib_CFURLSessionInterface.a",
        "libFoundationXML.a",
        "lib_CFXMLInterface.a",
        "libswiftRegexBuilder.a",
      ] {
        try stageSDKArchive(from: swiftStaticLibs.appendingPathComponent(libName))
      }
      for libName in ["libcurl.a", "libssl.a", "libcrypto.a", "libxml2.a"] {
        try stageSDKArchive(from: usrLibs.appendingPathComponent(libName))
      }
    }

    let optFlags: [String] = configuration == .release
      ? ["-Osize", "-Xllvm", "-function-sections", "-Xllvm", "-data-sections"]
      : ["-Onone"]
    let nativeAPIHeaders = nativeAPISwiftRoot.appendingPathComponent("Sources/CNativeAPI/include")
    var cShimIncludeFlags: [String] = []
    if desktopShims {
      for rel in CrossSwiftCatalog.harmonyDesktopCShimIncludePaths {
        let dir = crossSwiftRoot.appendingPathComponent(rel)
        if fm.fileExists(atPath: dir.path) {
          cShimIncludeFlags += ["-I", dir.path]
        }
      }
    }

    // Build host CrossSwiftUIRuntimeMacros compiler plugin so @Entry and #Preview expand during HarmonyOS compilation.
    let macroPluginFlags: [String] = try {
      let macroMain = crossSwiftRoot.appendingPathComponent("Sources/CrossSwiftUIRuntimeMacros/main.swift")
      guard fm.fileExists(atPath: macroMain.path) else { return [] }
      let pluginExe = buildRoot.appendingPathComponent("CrossSwiftUIRuntimeMacros-tool")
      if !fm.isExecutableFile(atPath: pluginExe.path) {
        let hostSwiftc = ProcessRunner.findExecutable(named: ["swiftc"]) ?? swiftcTool.executable
        let hostArgs = (hostSwiftc == swiftcTool.executable ? swiftcTool.prefixArgs : []) + [
          "-O", macroMain.path, "-o", pluginExe.path,
        ]
        let pluginRes = try ProcessRunner.run(
          executable: hostSwiftc,
          arguments: hostArgs,
          workingDirectory: buildRoot,
          environmentOverrides: envOverrides
        )
        if pluginRes.exitCode != 0 {
          return []
        }
      }
      return ["-load-plugin-executable", "\(pluginExe.path)#CrossSwiftUIRuntimeMacros"]
    }()

    func compileSwiftModule(
      moduleName: String,
      outputStem: String,
      sources: [URL],
      extraFlags: [String] = [],
      dependencyOutputs: [URL] = [],
      allowCache: Bool = false
    ) throws -> URL {
      let objURL = runtimeDir.appendingPathComponent("\(outputStem).o")
      let modURL = runtimeDir.appendingPathComponent("\(moduleName).swiftmodule")
      if allowCache && isUpToDate(
        outputs: [objURL, modURL],
        inputs: sources + dependencyOutputs + [compileConfigStampURL]
      ) {
        return objURL
      }
      var args = swiftcTool.prefixArgs + [
        "-target", "aarch64-swift-linux-musl",
        "-sdk", sdkURL.path,
        "-resource-dir", resourcesURL.path,
        "-static-stdlib",
        "-parse-as-library",
        "-whole-module-optimization",
        "-emit-object",
        "-emit-module",
      ] + optFlags + harmonyDefineFlags + [
        "-I", runtimeDir.path,
        "-I", nativeAPIHeaders.path,
      ]
      if desktopShims {
        args += cShimIncludeFlags
      }
      args += [
        "-module-name", moduleName,
        "-emit-module-path", modURL.path,
        "-o", objURL.path,
      ] + macroPluginFlags + extraFlags + sources.map(\.path) + swiftcTool.suffixArgs

      let logURL = buildRoot.appendingPathComponent("harmony-\(moduleName).log")
      if !quiet {
        ProcessRunner.writeStdoutLine(
          "Compiling HarmonyOS module \(moduleName) (\(sources.count) file(s)) — log: \(logURL.path)"
        )
      }
      let res = try ProcessRunner.run(
        executable: swiftcTool.executable,
        arguments: args,
        workingDirectory: buildRoot,
        environmentOverrides: envOverrides,
        logFile: logURL,
        echoOutput: !quiet
      )
      if res.exitCode != 0 {
        throw ProcessRunnerError.commandFailed(
          command: "\(swiftcTool.executable.path) \(args.joined(separator: " "))",
          exitCode: res.exitCode,
          output: res.stdout
        )
      }
      return objURL
    }

    // 2. Compile CrossUICore and CrossSwiftUIRuntime (recursive so subdirectories like NativeEngine/ are included)
    let uiCoreSrcDir = crossSwiftRoot.appendingPathComponent("Sources/CrossUICore")
    let uiCoreSources = collectSwiftFiles(in: uiCoreSrcDir)
    guard !uiCoreSources.isEmpty else {
      throw BuildBackendError.toolMissing(
        "Missing CrossUICore sources at '\(uiCoreSrcDir.path)'."
      )
    }
    _ = try compileSwiftModule(
      moduleName: "CrossUICore",
      outputStem: "CrossUICore",
      sources: uiCoreSources,
      extraFlags: ["-swift-version", "5", "-package-name", "CrossSwift"],
      allowCache: true
    )
    let uiCoreModURL = runtimeDir.appendingPathComponent("CrossUICore.swiftmodule")

    let runtimeSrcDir = crossSwiftRoot.appendingPathComponent("Sources/CrossSwiftUIRuntime")
    let runtimeSources = collectSwiftFiles(in: runtimeSrcDir)
    _ = try compileSwiftModule(
      moduleName: "CrossSwiftUIRuntime",
      outputStem: "CrossSwiftUIRuntime",
      sources: runtimeSources,
      extraFlags: ["-swift-version", "5", "-package-name", "CrossSwift"],
      dependencyOutputs: [uiCoreModURL],
      allowCache: true
    )
    let runtimeModURL = runtimeDir.appendingPathComponent("CrossSwiftUIRuntime.swiftmodule")

    // 3. Locate HarmonyOS backend sources inside the consolidated CrossSwiftUI target
    let harmonySrcDir = crossSwiftRoot.appendingPathComponent("Sources/CrossSwiftUI/Harmony")
    let harmonySources = try fm.contentsOfDirectory(at: harmonySrcDir, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension.lowercased() == "swift" }
      .sorted { $0.path < $1.path }
    guard !harmonySources.isEmpty else {
      throw BuildBackendError.toolMissing(
        "Missing CrossSwiftUI Harmony sources at '\(harmonySrcDir.path)'."
      )
    }

    var internalObjectNames: [String] = []
    var compiledModules: Set<String> = ["CrossUICore", "CrossSwiftUIRuntime", "CrossSwiftUI", "SwiftUI", "NativeAPI"]

    // 3b. Compile desktop Apple-framework compatibility shims & consolidated CrossSwiftUI module
    if desktopShims {
      var compiledModURLs: [URL] = [nativeModURL, uiCoreModURL, runtimeModURL]
      for spec in CrossSwiftCatalog.harmonyDesktopSwiftShims {
        let dir = crossSwiftRoot.appendingPathComponent(spec.relativePath)
        var swiftFiles = collectSwiftFiles(in: dir).filter { !spec.excludes.contains($0.lastPathComponent) }
        if spec.name == "CrossSwiftUI" {
          swiftFiles = harmonySources + swiftFiles
        }
        guard !swiftFiles.isEmpty else { continue }
        _ = try compileSwiftModule(
          moduleName: spec.name,
          outputStem: spec.name,
          sources: swiftFiles,
          extraFlags: ["-swift-version", "5", "-package-name", "CrossSwift"] + spec.extraFlags,
          dependencyOutputs: compiledModURLs,
          allowCache: true
        )
        compiledModURLs.append(runtimeDir.appendingPathComponent("\(spec.name).swiftmodule"))
        compiledModules.insert(spec.name)
        internalObjectNames.append("\(spec.name).o")
      }
      _ = try compileSwiftModule(
        moduleName: "SwiftUI",
        outputStem: "SwiftUI",
        sources: [crossSwiftRoot.appendingPathComponent("Sources/Facades/SwiftUI/SwiftUI.swift")],
        extraFlags: ["-swift-version", "5", "-package-name", "CrossSwift"],
        dependencyOutputs: compiledModURLs,
        allowCache: true
      )
    } else {
      let combineDir = crossSwiftRoot.appendingPathComponent("Sources/AppleShims/Combine")
      let combineSources = collectSwiftFiles(in: combineDir)
      var swiftUIDeps: [URL] = [runtimeModURL]
      if !combineSources.isEmpty {
        _ = try compileSwiftModule(
          moduleName: "Combine",
          outputStem: "Combine",
          sources: combineSources,
          extraFlags: ["-swift-version", "5"],
          dependencyOutputs: [],
          allowCache: true
        )
        let combineModURL = runtimeDir.appendingPathComponent("Combine.swiftmodule")
        compiledModules.insert("Combine")
        internalObjectNames.append("Combine.o")
        swiftUIDeps.append(combineModURL)
      }
      _ = try compileSwiftModule(
        moduleName: "CrossSwiftUI",
        outputStem: "CrossSwiftUI",
        sources: harmonySources,
        extraFlags: ["-swift-version", "5", "-package-name", "CrossSwift"],
        dependencyOutputs: [runtimeModURL],
        allowCache: true
      )
      let crossSwiftUIModURL = runtimeDir.appendingPathComponent("CrossSwiftUI.swiftmodule")
      swiftUIDeps.append(crossSwiftUIModURL)
      // 4. Compile SwiftUI facade
      let swiftUISrc = crossSwiftRoot.appendingPathComponent("Sources/Facades/SwiftUI/SwiftUI.swift")
      _ = try compileSwiftModule(
        moduleName: "SwiftUI",
        outputStem: "SwiftUI",
        sources: [swiftUISrc],
        extraFlags: ["-swift-version", "5"],
        dependencyOutputs: swiftUIDeps,
        allowCache: true
      )
    }

    // 5. Compile compatible remote/local SwiftPM package library targets and internal targets
    var dependencyModURLs: [URL] = [nativeModURL, uiCoreModURL, runtimeModURL]
    let swiftUIModURL = runtimeDir.appendingPathComponent("SwiftUI.swiftmodule")
    if fm.fileExists(atPath: swiftUIModURL.path) {
      dependencyModURLs.append(swiftUIModURL)
    }
    let packageRoots: [URL] = dependencyPackages.isEmpty
      ? project.localPackages.map(\.path)
      : dependencyPackages
    for pkgRoot in packageRoots {
      let targets = PackageDependencyAdapter.listLibraryTargets(in: pkgRoot)
      for targetInfo in targets {
        if compiledModules.contains(targetInfo.name) { continue }
        let targetDir = pkgRoot.appendingPathComponent(targetInfo.relativePath)
        let swiftFiles = collectSwiftFiles(in: targetDir)
        guard !swiftFiles.isEmpty else { continue }
        _ = try compileSwiftModule(
          moduleName: targetInfo.name,
          outputStem: targetInfo.name,
          sources: swiftFiles,
          dependencyOutputs: dependencyModURLs,
          allowCache: true
        )
        dependencyModURLs.append(runtimeDir.appendingPathComponent("\(targetInfo.name).swiftmodule"))
        compiledModules.insert(targetInfo.name)
        internalObjectNames.append("\(targetInfo.name).o")
      }
      // Incrementally sync any staged *.xcassets catalogs from adapted dependency packages into Resources.
      DirectoryWalker.walk(at: pkgRoot, skipsHiddenFiles: true) { url, _ in
        if url.pathExtension.lowercased() == "xcassets" {
          let dst = compiledAssets.resourcesDirectory.appendingPathComponent(url.lastPathComponent)
          try? IncrementalFileWriter.syncDirectory(from: url, to: dst)
          return .skipDescendants
        }
        return .descend
      }
    }

    func prepareTargetSources(target: ResolvedTarget) throws -> [URL] {
      guard desktopShims else { return target.swiftSources }
      let stageDir = buildRoot.appendingPathComponent("HarmonySources/\(target.name)")
      try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
      let rootPrefix = project.projectRootURL.standardizedFileURL.path + "/"
      var usedRel = Set<String>()
      var keptRelPaths = Set<String>()
      var staged: [URL] = []
      var hasNSCacheAlias = false
      var hasDispatchSourceTimerAlias = false
      for (idx, fileURL) in target.swiftSources.enumerated() {
        let stdPath = fileURL.standardizedFileURL.path
        var relPath = stdPath.hasPrefix(rootPrefix)
          ? String(stdPath.dropFirst(rootPrefix.count))
          : "\(idx)_\(fileURL.lastPathComponent)"
        if !usedRel.insert(relPath).inserted {
          relPath = "\(idx)_\(fileURL.lastPathComponent)"
        }
        keptRelPaths.insert(relPath)
        let dst = stageDir.appendingPathComponent(relPath)
        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let content = try? String(contentsOf: fileURL, encoding: .utf8) {
          if content.contains("typealias NSCache ") || content.contains("typealias NSCache=") {
            hasNSCacheAlias = true
          }
          if content.contains("typealias DispatchSourceTimer ")
            || content.contains("typealias DispatchSourceTimer=")
          {
            hasDispatchSourceTimerAlias = true
          }
          let rewritten = SwiftPMBackend.preprocessSwiftSourceForCrossPlatform(content)
          try IncrementalFileWriter.writeIfChanged(text: rewritten, to: dst)
        } else {
          try IncrementalFileWriter.copyFileIfChanged(from: fileURL, to: dst)
        }
        staged.append(dst)
      }
      if (!hasNSCacheAlias || !hasDispatchSourceTimerAlias) && !target.swiftSources.isEmpty {
        let compatRel = "CrossSwiftTargetCompat.swift"
        keptRelPaths.insert(compatRel)
        let compatURL = stageDir.appendingPathComponent(compatRel)
        var compatLines = [
          "// AUTO-GENERATED BY CrossXcodeBuild. DO NOT EDIT.",
          "import CrossFoundation",
        ]
        if !hasNSCacheAlias {
          compatLines.append("typealias NSCache = CrossFoundation.NSCache")
        }
        if !hasDispatchSourceTimerAlias {
          compatLines.append("typealias DispatchSourceTimer = CrossFoundation._CrossDispatchSourceTimer")
        }
        try IncrementalFileWriter.writeIfChanged(text: compatLines.joined(separator: "\n") + "\n", to: compatURL)
        staged.append(compatURL)
      }
      IncrementalFileWriter.pruneStaleEntries(under: stageDir, keeping: keptRelPaths)
      return staged
    }

    func languageModeFlags(for target: ResolvedTarget) -> [String] {
      let raw = (target.swiftVersion.isEmpty ? (target.buildSettings["SWIFT_VERSION"] ?? "") : target.swiftVersion)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let major = raw.split(separator: ".").first.flatMap { Int($0) } ?? 5
      if major >= 6 {
        return ["-swift-version", "6"]
      }
      return [
        "-swift-version", "5",
        "-enable-upcoming-feature", "BareSlashRegexLiterals",
        "-enable-upcoming-feature", "IsolatedDefaultValues",
        "-enable-upcoming-feature", "GlobalActorIsolatedTypesUsability",
      ]
    }

    for target in project.internalTargets where !target.swiftSources.isEmpty {
      var flags = languageModeFlags(for: target)
      for cond in target.activeCompilationConditions {
        if cond == "DEBUG" && configuration != .debug { continue }
        flags += ["-D", cond]
      }
      let targetSources = try prepareTargetSources(target: target)
      _ = try compileSwiftModule(
        moduleName: target.name,
        outputStem: target.name,
        sources: targetSources,
        extraFlags: flags
      )
      internalObjectNames.append("\(target.name).o")
    }

    // 6. Synthesize HarmonyAppHost and compile main target
    let mainTarget = project.mainTarget
    let bridgeDir = buildRoot.appendingPathComponent("HarmonyBridge")
    try fm.createDirectory(at: bridgeDir, withIntermediateDirectories: true)

    let appTypeName = detectMainAppTypeName(in: mainTarget.swiftSources) ?? "\(mainTarget.name)App"
    let hostSwiftURL = bridgeDir.appendingPathComponent("HarmonyAppHost.swift")
    try IncrementalFileWriter.writeIfChanged(
      text: renderHarmonyAppHostSwift(appTypeName: appTypeName, usesDesktopShims: desktopShims),
      to: hostSwiftURL
    )

    var mainSources = try prepareTargetSources(target: mainTarget) + [hostSwiftURL]
    if let generatedSymbols = compiledAssets.generatedSymbolsSwiftURL {
      mainSources.append(generatedSymbols)
    }

    var mainFlags = languageModeFlags(for: mainTarget)
    for cond in mainTarget.activeCompilationConditions {
      if cond == "DEBUG" && configuration != .debug { continue }
      mainFlags += ["-D", cond]
    }
    if mainTarget.defaultActorIsolation?.caseInsensitiveCompare("MainActor") == .orderedSame {
      mainFlags += ["-Xfrontend", "-default-isolation", "-Xfrontend", "MainActor"]
    }

    let appObjectURL = try compileSwiftModule(
      moduleName: mainTarget.executableName,
      outputStem: mainTarget.executableName,
      sources: mainSources,
      extraFlags: mainFlags
    )

    return HarmonyBuildArtifacts(
      runtimeDirectory: runtimeDir,
      appObjectURL: appObjectURL,
      internalObjectNames: internalObjectNames,
      staticLinuxSDKURL: sdkURL,
      nativeAPISwiftRoot: nativeAPISwiftRoot,
      usesDesktopShims: desktopShims,
      isDesktopApp: desktopApp
    )
  }

  internal static func locateDevEcoStudioHome() -> URL? {
    let fm = FileManager.default
    var candidates: [URL] = []
    if let env = ProcessRunner.environmentValue("DEVECO_STUDIO_HOME"), !env.isEmpty {
      candidates.append(URL(fileURLWithPath: env))
    }
    candidates.append(URL(fileURLWithPath: "/Applications/DevEco-Studio.app/Contents"))
    for candidate in candidates {
      if fm.fileExists(atPath: candidate.appendingPathComponent("tools/hvigor/bin/hvigorw.js").path) {
        return candidate
      }
    }
    return nil
  }

  static func renderAppHostCpp(nativeLibName: String) -> String {
    """
    #include <algorithm>
    #include <atomic>
    #include <cerrno>
    #include <cmath>
    #include <condition_variable>
    #include <cstdint>
    #include <cstdlib>
    #include <cstring>
    #include <fstream>
    #include <memory>
    #include <mutex>
    #include <string>
    #include <sys/stat.h>
    #include <unistd.h>
    #include <unordered_map>
    #include <vector>
    #include <zlib.h>
    #include <napi/native_api.h>
    #include <native_drawing/drawing_bitmap.h>
    #include <native_drawing/drawing_brush.h>
    #include <native_drawing/drawing_canvas.h>
    #include <native_drawing/drawing_color.h>
    #include <native_drawing/drawing_font_collection.h>
    #include <native_drawing/drawing_path.h>
    #include <native_drawing/drawing_pen.h>
    #include <native_drawing/drawing_text_typography.h>
    #include "../../application.h"
    #include "ohos_application.h"
    #include "ohos_runtime.h"
    #include "swift_ohos_runtime.h"

    namespace nativeapi::ohos {
    bool AttachWindowStage(napi_env env, napi_value stage);
    std::shared_ptr<nativeapi::Window> AttachWindow(
        napi_env env, napi_value window, nativeapi::WindowId parent, bool primary);
    }

    using Update = void (*)(void*, const char*);
    extern "C" void swift_configure_resources(const char* directory, const char* language);
    extern "C" void swift_mount_app(void* context, Update update, double width, double height,
                                    double pixelsPerPoint);
    extern "C" void swift_mount_surface(std::int32_t surfaceId, void* context, Update update,
                                        double width, double height, double pixelsPerPoint);
    extern "C" void swift_resize_app(double width, double height);
    extern "C" void swift_resize_surface(std::int32_t surfaceId, double width, double height);
    extern "C" void swift_set_color_scheme(std::int32_t isDark);
    extern "C" void swift_set_safe_area_insets(double top, double leading, double bottom, double trailing);
    extern "C" void swift_app_event(std::intptr_t id, std::int32_t event, const char* text);
    extern "C" std::int64_t crossswift_harmony_image_bytes(const char* path, std::uint8_t* out,
                                                           std::size_t capacity);
    extern "C" std::int64_t crossswift_harmony_image_bytes_retain(const char* path, const void** out,
                                                                  std::size_t* sizeOut);
    extern "C" void crossswift_harmony_image_bytes_release(std::int64_t token);
    extern "C" void swift_surface_event(std::int32_t surfaceId, std::intptr_t id,
                                        std::int32_t event, const char* text);
    extern "C" void swift_unmount_app();
    extern "C" void swift_unmount_surface(std::int32_t surfaceId);
    extern "C" __attribute__((weak)) void swift_harmony_window_attached(
        std::int32_t surfaceId, std::uint32_t windowId);
    extern "C" __attribute__((weak)) void swift_reopen_app();

    namespace {
    struct SurfaceSlot {
      std::int32_t surfaceId = 0;
      napi_env env = nullptr;
      napi_ref callback = nullptr;
    };

    std::unordered_map<std::int32_t, std::unique_ptr<SurfaceSlot>> g_surfaces;
    napi_env g_host_env = nullptr;
    napi_ref g_window_host = nullptr;
    std::mutex g_http_mutex;
    napi_ref g_http_host = nullptr;
    napi_threadsafe_function g_http_tsfn = nullptr;
    bool g_cleanup_registered = false;

    std::string g_process_path;
    std::once_flag g_cf_env_once;
    std::atomic<const char*> g_cf_home{nullptr};
    std::atomic<const char*> g_cf_xdg_config_home{nullptr};

    bool IsExistingDirectory(const std::string& path) {
      struct stat st{};
      return stat(path.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
    }

    void PublishCFEnvPaths(const std::string& home, const std::string& configHome) {
      std::call_once(g_cf_env_once, [&]() {
        static std::string storedHome;
        static std::string storedConfigHome;
        storedHome = home;
        if (!storedHome.empty()) {
          g_cf_home.store(storedHome.c_str(), std::memory_order_release);
        }
        storedConfigHome = configHome;
        if (!storedConfigHome.empty()) {
          g_cf_xdg_config_home.store(storedConfigHome.c_str(), std::memory_order_release);
        }
      });
    }
    }  // namespace

    extern "C" const char* __real__CFProcessPath(void);
    extern "C" const char* __wrap__CFProcessPath(void) {
      if (!g_process_path.empty()) return g_process_path.c_str();
      const char* real = __real__CFProcessPath();
      if (real && *real != '\\0') return real;
      return "/data/storage/el1/bundle/\(nativeLibName)";
    }

    extern "C" __attribute__((weak)) const char* __real___CFgetenv(const char* name);
    extern "C" const char* __wrap___CFgetenv(const char* name) {
      if (name != nullptr) {
        const char* configured = nullptr;
        if (std::strcmp(name, "XDG_CONFIG_HOME") == 0) {
          configured = g_cf_xdg_config_home.load(std::memory_order_acquire);
        } else if (std::strcmp(name, "HOME") == 0) {
          configured = g_cf_home.load(std::memory_order_acquire);
        }
        if (configured != nullptr && configured[0] != '\\0') {
          return configured;
        }
      }
      if (__real___CFgetenv != nullptr) {
        return __real___CFgetenv(name);
      }
      return nullptr;
    }

    namespace {

    void ClearPendingException(napi_env env) {
      bool pending = false;
      if (napi_is_exception_pending(env, &pending) == napi_ok && pending) {
        napi_value exc = nullptr;
        napi_get_and_clear_last_exception(env, &exc);
      }
    }

    void UpdateTree(void* context, const char* json) {
      auto* slot = static_cast<SurfaceSlot*>(context);
      if (!slot || !slot->env || !slot->callback) return;
      napi_value callback, receiver, argument;
      if (napi_get_reference_value(slot->env, slot->callback, &callback) != napi_ok ||
          napi_get_undefined(slot->env, &receiver) != napi_ok ||
          napi_create_string_utf8(slot->env, json, NAPI_AUTO_LENGTH, &argument) != napi_ok) return;
      napi_call_function(slot->env, receiver, callback, 1, &argument, nullptr);
      ClearPendingException(slot->env);
    }

    napi_value Undefined(napi_env env) {
      napi_value result;
      return napi_get_undefined(env, &result) == napi_ok ? result : nullptr;
    }

    void UnmountSurfaceSlot(std::int32_t surfaceId) {
      auto it = g_surfaces.find(surfaceId);
      if (it == g_surfaces.end()) return;
      swift_unmount_surface(surfaceId);
      if (it->second && it->second->callback != nullptr) {
        napi_delete_reference(it->second->env, it->second->callback);
        it->second->callback = nullptr;
      }
      g_surfaces.erase(it);
    }

    void UnmountAll(void*) {
      swift_unmount_app();
      for (auto& kv : g_surfaces) {
        if (kv.second && kv.second->callback != nullptr) {
          napi_delete_reference(kv.second->env, kv.second->callback);
          kv.second->callback = nullptr;
        }
      }
      g_surfaces.clear();
      if (g_window_host != nullptr && g_host_env != nullptr) {
        napi_delete_reference(g_host_env, g_window_host);
      }
      g_window_host = nullptr;
      {
        std::lock_guard<std::mutex> lock(g_http_mutex);
        if (g_http_tsfn != nullptr) {
          napi_release_threadsafe_function(g_http_tsfn, napi_tsfn_abort);
          g_http_tsfn = nullptr;
        }
        if (g_http_host != nullptr && g_host_env != nullptr) {
          napi_delete_reference(g_host_env, g_http_host);
          g_http_host = nullptr;
        }
      }
      g_host_env = nullptr;
      g_cleanup_registered = false;
    }

    void EnsureCleanupHook(napi_env env) {
      if (g_cleanup_registered) return;
      if (napi_add_env_cleanup_hook(env, UnmountAll, nullptr) == napi_ok) {
        g_cleanup_registered = true;
      }
    }

    void InvokeWindowHost(const char* method, std::size_t argc, napi_value* argv) {
      if (!g_host_env || !g_window_host) return;
      napi_handle_scope scope = nullptr;
      if (napi_open_handle_scope(g_host_env, &scope) != napi_ok) return;
      napi_value hostObj = nullptr;
      napi_value fn = nullptr;
      napi_valuetype fnType = napi_undefined;
      if (napi_get_reference_value(g_host_env, g_window_host, &hostObj) == napi_ok &&
          napi_get_named_property(g_host_env, hostObj, method, &fn) == napi_ok &&
          napi_typeof(g_host_env, fn, &fnType) == napi_ok && fnType == napi_function) {
        napi_call_function(g_host_env, hostObj, fn, argc, argv, nullptr);
        ClearPendingException(g_host_env);
      }
      napi_close_handle_scope(g_host_env, scope);
    }

    bool Dimensions(napi_env env, const napi_value* args, double& width, double& height) {
      return napi_get_value_double(env, args[0], &width) == napi_ok &&
             napi_get_value_double(env, args[1], &height) == napi_ok &&
             std::isfinite(width) && std::isfinite(height) && width > 0 && height > 0;
    }
    struct PendingHttpRequest {
      std::string method;
      std::string url;
      std::string headersJson;
      std::vector<std::uint8_t> body;
      std::int32_t timeoutMs = 60000;
      std::mutex mutex;
      std::condition_variable cv;
      bool finished = false;
      std::int32_t errorCode = 0;
      std::int32_t statusCode = 0;
      std::string responseHeadersJson;
      std::vector<std::uint8_t> responseBody;
    };

    struct HttpCallbackContext {
      std::shared_ptr<PendingHttpRequest> request;
    };

    void FinalizeHttpCallbackContext(napi_env, void* data, void*) {
      delete static_cast<HttpCallbackContext*>(data);
    }

    napi_value HttpResolveCallback(napi_env env, napi_callback_info info) {
      std::size_t argc = 3;
      napi_value argv[3] = {nullptr, nullptr, nullptr};
      void* rawCtx = nullptr;
      if (napi_get_cb_info(env, info, &argc, argv, nullptr, &rawCtx) != napi_ok || rawCtx == nullptr) {
        return Undefined(env);
      }
      auto* ctx = static_cast<HttpCallbackContext*>(rawCtx);
      auto req = ctx->request;
      if (!req) return Undefined(env);

      std::int32_t status = 200;
      if (argc >= 1) {
        napi_get_value_int32(env, argv[0], &status);
      }
      std::string headersJson = "{}";
      if (argc >= 2) {
        std::size_t len = 0;
        if (napi_get_value_string_utf8(env, argv[1], nullptr, 0, &len) == napi_ok) {
          headersJson.assign(len, '\\0');
          napi_get_value_string_utf8(env, argv[1], headersJson.data(), len + 1, &len);
        }
      }
      std::vector<std::uint8_t> bodyBytes;
      if (argc >= 3) {
        bool isArrayBuffer = false;
        if (napi_is_arraybuffer(env, argv[2], &isArrayBuffer) == napi_ok && isArrayBuffer) {
          void* ptr = nullptr;
          std::size_t byteLen = 0;
          if (napi_get_arraybuffer_info(env, argv[2], &ptr, &byteLen) == napi_ok && ptr != nullptr && byteLen > 0) {
            const auto* bytes = static_cast<const std::uint8_t*>(ptr);
            bodyBytes.assign(bytes, bytes + byteLen);
          }
        }
      }

      {
        std::lock_guard<std::mutex> lock(req->mutex);
        if (!req->finished) {
          req->statusCode = status;
          req->responseHeadersJson = std::move(headersJson);
          req->responseBody = std::move(bodyBytes);
          req->errorCode = 0;
          req->finished = true;
        }
      }
      req->cv.notify_one();
      return Undefined(env);
    }

    napi_value HttpRejectCallback(napi_env env, napi_callback_info info) {
      std::size_t argc = 2;
      napi_value argv[2] = {nullptr, nullptr};
      void* rawCtx = nullptr;
      if (napi_get_cb_info(env, info, &argc, argv, nullptr, &rawCtx) != napi_ok || rawCtx == nullptr) {
        return Undefined(env);
      }
      auto* ctx = static_cast<HttpCallbackContext*>(rawCtx);
      auto req = ctx->request;
      if (!req) return Undefined(env);

      std::int32_t code = 2300999;
      if (argc >= 1) {
        napi_get_value_int32(env, argv[0], &code);
        if (code == 0) code = 2300999;
      }

      {
        std::lock_guard<std::mutex> lock(req->mutex);
        if (!req->finished) {
          req->errorCode = code;
          req->finished = true;
        }
      }
      req->cv.notify_one();
      return Undefined(env);
    }

    void DispatchHttpOnJSThread(napi_env env, napi_value jsCallback, void*, void* data) {
      std::unique_ptr<std::shared_ptr<PendingHttpRequest>> holder(
          static_cast<std::shared_ptr<PendingHttpRequest>*>(data));
      auto req = holder ? *holder : nullptr;
      if (!req) return;

      auto failRequest = [&](std::int32_t code) {
        {
          std::lock_guard<std::mutex> lock(req->mutex);
          if (!req->finished) {
            req->errorCode = code;
            req->finished = true;
          }
        }
        req->cv.notify_one();
      };

      if (!env || !jsCallback) {
        failRequest(-1);
        return;
      }

      napi_handle_scope scope = nullptr;
      if (napi_open_handle_scope(env, &scope) != napi_ok) {
        failRequest(-1);
        return;
      }

      napi_value receiver = nullptr;
      {
        std::lock_guard<std::mutex> lock(g_http_mutex);
        if (g_http_host != nullptr) {
          napi_get_reference_value(env, g_http_host, &receiver);
        }
      }
      if (receiver == nullptr) {
        napi_get_undefined(env, &receiver);
      }

      napi_value argv[7] = {nullptr};
      bool ok =
          napi_create_string_utf8(env, req->method.c_str(), req->method.size(), &argv[0]) == napi_ok &&
          napi_create_string_utf8(env, req->url.c_str(), req->url.size(), &argv[1]) == napi_ok &&
          napi_create_string_utf8(env, req->headersJson.c_str(), req->headersJson.size(), &argv[2]) == napi_ok &&
          napi_create_int32(env, req->timeoutMs, &argv[4]) == napi_ok;

      if (ok) {
        if (!req->body.empty()) {
          void* abPtr = nullptr;
          ok = napi_create_arraybuffer(env, req->body.size(), &abPtr, &argv[3]) == napi_ok;
          if (ok && abPtr != nullptr) {
            std::memcpy(abPtr, req->body.data(), req->body.size());
          }
        } else {
          ok = napi_get_undefined(env, &argv[3]) == napi_ok;
        }
      }

      if (ok) {
        auto* resolveCtx = new HttpCallbackContext{req};
        if (napi_create_function(env, "onResolve", NAPI_AUTO_LENGTH, HttpResolveCallback, resolveCtx, &argv[5]) != napi_ok) {
          delete resolveCtx;
          ok = false;
        } else {
          napi_add_finalizer(env, argv[5], resolveCtx, FinalizeHttpCallbackContext, nullptr, nullptr);
        }
      }

      if (ok) {
        auto* rejectCtx = new HttpCallbackContext{req};
        if (napi_create_function(env, "onReject", NAPI_AUTO_LENGTH, HttpRejectCallback, rejectCtx, &argv[6]) != napi_ok) {
          delete rejectCtx;
          ok = false;
        } else {
          napi_add_finalizer(env, argv[6], rejectCtx, FinalizeHttpCallbackContext, nullptr, nullptr);
        }
      }

      if (!ok || napi_call_function(env, receiver, jsCallback, 7, argv, nullptr) != napi_ok) {
        ClearPendingException(env);
        failRequest(2300999);
      }
      napi_close_handle_scope(env, scope);
    }

    }  // namespace

    extern "C" __attribute__((visibility("default"))) std::int32_t harmony_http_request(
        const char* method,
        const char* url,
        const char* headersJson,
        const std::uint8_t* bodyData,
        std::size_t bodyLength,
        std::int32_t timeoutMs,
        std::int32_t* statusCodeOut,
        char** responseHeadersJsonOut,
        std::uint8_t** responseBodyOut,
        std::size_t* responseBodyLengthOut) {
      if (!url || !statusCodeOut || !responseHeadersJsonOut || !responseBodyOut || !responseBodyLengthOut) {
        return -2;
      }
      *statusCodeOut = 0;
      *responseHeadersJsonOut = nullptr;
      *responseBodyOut = nullptr;
      *responseBodyLengthOut = 0;

      napi_threadsafe_function tsfn = nullptr;
      {
        std::lock_guard<std::mutex> lock(g_http_mutex);
        tsfn = g_http_tsfn;
        if (tsfn != nullptr && napi_acquire_threadsafe_function(tsfn) != napi_ok) {
          tsfn = nullptr;
        }
      }
      if (tsfn == nullptr) {
        return -1;
      }

      auto req = std::make_shared<PendingHttpRequest>();
      req->method = method ? method : "GET";
      req->url = url;
      req->headersJson = headersJson ? headersJson : "{}";
      if (bodyData != nullptr && bodyLength > 0) {
        req->body.assign(bodyData, bodyData + bodyLength);
      }
      req->timeoutMs = timeoutMs > 0 ? timeoutMs : 60000;

      auto* holder = new std::shared_ptr<PendingHttpRequest>(req);
      const napi_status callStatus = napi_call_threadsafe_function(tsfn, holder, napi_tsfn_blocking);
      napi_release_threadsafe_function(tsfn, napi_tsfn_release);
      if (callStatus != napi_ok) {
        delete holder;
        return -1;
      }

      {
        std::unique_lock<std::mutex> lock(req->mutex);
        req->cv.wait(lock, [&]() { return req->finished; });
      }

      if (req->errorCode != 0) {
        return req->errorCode;
      }

      *statusCodeOut = req->statusCode;
      if (!req->responseHeadersJson.empty()) {
        char* hdrCopy = static_cast<char*>(std::malloc(req->responseHeadersJson.size() + 1));
        if (hdrCopy != nullptr) {
          std::memcpy(hdrCopy, req->responseHeadersJson.data(), req->responseHeadersJson.size());
          hdrCopy[req->responseHeadersJson.size()] = '\\0';
          *responseHeadersJsonOut = hdrCopy;
        }
      }
      if (!req->responseBody.empty()) {
        auto* bodyCopy = static_cast<std::uint8_t*>(std::malloc(req->responseBody.size()));
        if (bodyCopy != nullptr) {
          std::memcpy(bodyCopy, req->responseBody.data(), req->responseBody.size());
          *responseBodyOut = bodyCopy;
          *responseBodyLengthOut = req->responseBody.size();
        }
      }
      return 0;
    }

    extern "C" __attribute__((visibility("default"))) void harmony_http_free_response(
        char* responseHeadersJson,
        std::uint8_t* responseBody) {
      std::free(responseHeadersJson);
      std::free(responseBody);
    }

    extern "C" void harmony_host_open_window(
        std::int32_t surfaceId, const char* title,
        double x, double y, double width, double height,
        std::int32_t isTransparent, std::int32_t isTitled,
        std::int32_t isResizable, std::int32_t isFloating, std::int32_t focus) {
      if (!g_host_env || !g_window_host) return;
      napi_handle_scope scope = nullptr;
      if (napi_open_handle_scope(g_host_env, &scope) != napi_ok) return;
      napi_value argv[11];
      if (napi_create_int32(g_host_env, surfaceId, &argv[0]) == napi_ok &&
          napi_create_string_utf8(g_host_env, title ? title : "", NAPI_AUTO_LENGTH, &argv[1]) == napi_ok &&
          napi_create_double(g_host_env, x, &argv[2]) == napi_ok &&
          napi_create_double(g_host_env, y, &argv[3]) == napi_ok &&
          napi_create_double(g_host_env, width, &argv[4]) == napi_ok &&
          napi_create_double(g_host_env, height, &argv[5]) == napi_ok &&
          napi_get_boolean(g_host_env, isTransparent != 0, &argv[6]) == napi_ok &&
          napi_get_boolean(g_host_env, isTitled != 0, &argv[7]) == napi_ok &&
          napi_get_boolean(g_host_env, isResizable != 0, &argv[8]) == napi_ok &&
          napi_get_boolean(g_host_env, isFloating != 0, &argv[9]) == napi_ok &&
          napi_get_boolean(g_host_env, focus != 0, &argv[10]) == napi_ok) {
        InvokeWindowHost("openWindow", 11, argv);
      }
      napi_close_handle_scope(g_host_env, scope);
    }

    extern "C" void harmony_host_update_bounds(
        std::int32_t surfaceId, double x, double y, double width, double height) {
      if (!g_host_env || !g_window_host) return;
      napi_handle_scope scope = nullptr;
      if (napi_open_handle_scope(g_host_env, &scope) != napi_ok) return;
      napi_value argv[5];
      if (napi_create_int32(g_host_env, surfaceId, &argv[0]) == napi_ok &&
          napi_create_double(g_host_env, x, &argv[1]) == napi_ok &&
          napi_create_double(g_host_env, y, &argv[2]) == napi_ok &&
          napi_create_double(g_host_env, width, &argv[3]) == napi_ok &&
          napi_create_double(g_host_env, height, &argv[4]) == napi_ok) {
        InvokeWindowHost("updateBounds", 5, argv);
      }
      napi_close_handle_scope(g_host_env, scope);
    }

    extern "C" void harmony_host_hide_window(std::int32_t surfaceId) {
      if (!g_host_env || !g_window_host) return;
      napi_handle_scope scope = nullptr;
      if (napi_open_handle_scope(g_host_env, &scope) != napi_ok) return;
      napi_value arg = nullptr;
      if (napi_create_int32(g_host_env, surfaceId, &arg) == napi_ok) {
        InvokeWindowHost("hideWindow", 1, &arg);
      }
      napi_close_handle_scope(g_host_env, scope);
    }

    extern "C" void harmony_host_focus_window(std::int32_t surfaceId) {
      if (!g_host_env || !g_window_host) return;
      napi_handle_scope scope = nullptr;
      if (napi_open_handle_scope(g_host_env, &scope) != napi_ok) return;
      napi_value arg = nullptr;
      if (napi_create_int32(g_host_env, surfaceId, &arg) == napi_ok) {
        InvokeWindowHost("focusWindow", 1, &arg);
      }
      napi_close_handle_scope(g_host_env, scope);
    }

    extern "C" void harmony_host_destroy_window(std::int32_t surfaceId) {
      if (!g_host_env || !g_window_host) return;
      napi_handle_scope scope = nullptr;
      if (napi_open_handle_scope(g_host_env, &scope) != napi_ok) return;
      napi_value arg = nullptr;
      if (napi_create_int32(g_host_env, surfaceId, &arg) == napi_ok) {
        InvokeWindowHost("destroyWindow", 1, &arg);
      }
      napi_close_handle_scope(g_host_env, scope);
    }

    extern "C" bool harmony_measure_text(const char* text, const char* family, double fontSize,
                                         int weight, double* width, double* height) {
      auto* fonts = OH_Drawing_GetFontCollectionGlobalInstance();
      std::unique_ptr<OH_Drawing_TypographyStyle, decltype(&OH_Drawing_DestroyTypographyStyle)>
          paragraph(OH_Drawing_CreateTypographyStyle(), OH_Drawing_DestroyTypographyStyle);
      std::unique_ptr<OH_Drawing_TextStyle, decltype(&OH_Drawing_DestroyTextStyle)>
          style(OH_Drawing_CreateTextStyle(), OH_Drawing_DestroyTextStyle);
      if (!fonts || !paragraph || !style) return false;
      OH_Drawing_SetTypographyTextDirection(paragraph.get(), TEXT_DIRECTION_LTR);
      OH_Drawing_SetTextStyleFontSize(style.get(), fontSize);
      OH_Drawing_SetTextStyleFontWeight(style.get(), weight);
      if (*family != '\\0') OH_Drawing_SetTextStyleFontFamilies(style.get(), 1, &family);
      std::unique_ptr<OH_Drawing_TypographyCreate, decltype(&OH_Drawing_DestroyTypographyHandler)>
          builder(OH_Drawing_CreateTypographyHandler(paragraph.get(), fonts), OH_Drawing_DestroyTypographyHandler);
      if (!builder) return false;
      OH_Drawing_TypographyHandlerPushTextStyle(builder.get(), style.get());
      OH_Drawing_TypographyHandlerAddText(builder.get(), *text == '\\0' ? " " : text);
      OH_Drawing_TypographyHandlerPopTextStyle(builder.get());
      std::unique_ptr<OH_Drawing_Typography, decltype(&OH_Drawing_DestroyTypography)>
          layout(OH_Drawing_CreateTypography(builder.get()), OH_Drawing_DestroyTypography);
      if (!layout) return false;
      OH_Drawing_TypographyLayout(layout.get(), INFINITY);
      *width = *text == '\\0' ? 0 : std::ceil(OH_Drawing_TypographyGetLongestLine(layout.get()));
      *height = std::ceil(OH_Drawing_TypographyGetHeight(layout.get()));
      return std::isfinite(*width) && std::isfinite(*height) && *height > 0;
    }

    namespace {
    struct HarmonyOffscreen {
      OH_Drawing_Bitmap* bitmap = nullptr;
      OH_Drawing_Canvas* canvas = nullptr;
      std::int32_t width = 0;
      std::int32_t height = 0;
    };

    void AppendBE32(std::vector<std::uint8_t>& out, std::uint32_t v) {
      out.push_back(static_cast<std::uint8_t>((v >> 24) & 0xFF));
      out.push_back(static_cast<std::uint8_t>((v >> 16) & 0xFF));
      out.push_back(static_cast<std::uint8_t>((v >> 8) & 0xFF));
      out.push_back(static_cast<std::uint8_t>(v & 0xFF));
    }

    void AppendPNGChunk(std::vector<std::uint8_t>& out, const char type[4],
                        const std::uint8_t* data, std::size_t len) {
      AppendBE32(out, static_cast<std::uint32_t>(len));
      out.insert(out.end(), type, type + 4);
      if (len > 0 && data) out.insert(out.end(), data, data + len);
      uLong crc = crc32(0L, Z_NULL, 0);
      crc = crc32(crc, reinterpret_cast<const Bytef*>(type), 4);
      if (len > 0 && data) {
        crc = crc32(crc, reinterpret_cast<const Bytef*>(data), static_cast<uInt>(len));
      }
      AppendBE32(out, static_cast<std::uint32_t>(crc));
    }
    }  // namespace

    extern "C" void* harmony_offscreen_create(std::int32_t width, std::int32_t height) {
      if (width <= 0 || height <= 0 || width > 4096 || height > 4096) return nullptr;
      OH_Drawing_Bitmap* bitmap = OH_Drawing_BitmapCreate();
      if (!bitmap) return nullptr;
      OH_Drawing_BitmapFormat fmt{COLOR_FORMAT_RGBA_8888, ALPHA_FORMAT_PREMUL};
      OH_Drawing_BitmapBuild(bitmap, static_cast<std::uint32_t>(width),
                             static_cast<std::uint32_t>(height), &fmt);
      OH_Drawing_Canvas* canvas = OH_Drawing_CanvasCreate();
      if (!canvas) {
        OH_Drawing_BitmapDestroy(bitmap);
        return nullptr;
      }
      OH_Drawing_CanvasBind(canvas, bitmap);
      OH_Drawing_CanvasClear(canvas, 0x00000000);
      return new HarmonyOffscreen{bitmap, canvas, width, height};
    }

    extern "C" void harmony_offscreen_path(void* raw, const double* cmds, std::int32_t count,
                                           std::uint32_t fillARGB, std::uint32_t strokeARGB,
                                           double strokeWidth) {
      auto* ctx = static_cast<HarmonyOffscreen*>(raw);
      if (!ctx || !ctx->canvas || !cmds || count <= 0) return;
      OH_Drawing_Path* path = OH_Drawing_PathCreate();
      if (!path) return;
      std::int32_t i = 0;
      while (i < count) {
        std::int32_t op = static_cast<std::int32_t>(cmds[i]);
        if (op == 0 && i + 2 < count) {
          OH_Drawing_PathMoveTo(path, static_cast<float>(cmds[i + 1]),
                                static_cast<float>(cmds[i + 2]));
          i += 3;
        } else if (op == 1 && i + 2 < count) {
          OH_Drawing_PathLineTo(path, static_cast<float>(cmds[i + 1]),
                                static_cast<float>(cmds[i + 2]));
          i += 3;
        } else if (op == 2 && i + 6 < count) {
          OH_Drawing_PathCubicTo(path,
                                 static_cast<float>(cmds[i + 1]), static_cast<float>(cmds[i + 2]),
                                 static_cast<float>(cmds[i + 3]), static_cast<float>(cmds[i + 4]),
                                 static_cast<float>(cmds[i + 5]), static_cast<float>(cmds[i + 6]));
          i += 7;
        } else if (op == 3) {
          OH_Drawing_PathClose(path);
          i += 1;
        } else {
          break;
        }
      }
      if ((fillARGB >> 24) != 0) {
        OH_Drawing_Brush* brush = OH_Drawing_BrushCreate();
        if (brush) {
          OH_Drawing_BrushSetAntiAlias(brush, true);
          OH_Drawing_BrushSetColor(brush, OH_Drawing_ColorSetArgb(
              (fillARGB >> 24) & 0xFF, (fillARGB >> 16) & 0xFF,
              (fillARGB >> 8) & 0xFF, fillARGB & 0xFF));
          OH_Drawing_CanvasAttachBrush(ctx->canvas, brush);
          OH_Drawing_CanvasDrawPath(ctx->canvas, path);
          OH_Drawing_CanvasDetachBrush(ctx->canvas);
          OH_Drawing_BrushDestroy(brush);
        }
      }
      if ((strokeARGB >> 24) != 0 && strokeWidth > 0.0) {
        OH_Drawing_Pen* pen = OH_Drawing_PenCreate();
        if (pen) {
          OH_Drawing_PenSetAntiAlias(pen, true);
          OH_Drawing_PenSetColor(pen, OH_Drawing_ColorSetArgb(
              (strokeARGB >> 24) & 0xFF, (strokeARGB >> 16) & 0xFF,
              (strokeARGB >> 8) & 0xFF, strokeARGB & 0xFF));
          OH_Drawing_PenSetWidth(pen, static_cast<float>(strokeWidth));
          OH_Drawing_PenSetCap(pen, LINE_ROUND_CAP);
          OH_Drawing_PenSetJoin(pen, LINE_ROUND_JOIN);
          OH_Drawing_CanvasAttachPen(ctx->canvas, pen);
          OH_Drawing_CanvasDrawPath(ctx->canvas, path);
          OH_Drawing_CanvasDetachPen(ctx->canvas);
          OH_Drawing_PenDestroy(pen);
        }
      }
      OH_Drawing_PathDestroy(path);
    }

    extern "C" std::uint8_t* harmony_offscreen_finish_png(void* raw, std::int32_t* outLen) {
      if (outLen) *outLen = 0;
      std::unique_ptr<HarmonyOffscreen> ctx(static_cast<HarmonyOffscreen*>(raw));
      if (!ctx || !ctx->bitmap || !ctx->canvas || ctx->width <= 0 || ctx->height <= 0) {
        if (ctx) {
          if (ctx->canvas) OH_Drawing_CanvasDestroy(ctx->canvas);
          if (ctx->bitmap) OH_Drawing_BitmapDestroy(ctx->bitmap);
        }
        return nullptr;
      }
      const std::size_t w = static_cast<std::size_t>(ctx->width);
      const std::size_t h = static_cast<std::size_t>(ctx->height);
      const std::size_t rowBytes = w * 4;
      std::vector<std::uint8_t> rgba(rowBytes * h, 0);
      OH_Drawing_Image_Info dstInfo{ctx->width, ctx->height, COLOR_FORMAT_RGBA_8888,
                                    ALPHA_FORMAT_UNPREMUL};
      bool ok = OH_Drawing_BitmapReadPixels(ctx->bitmap, &dstInfo, rgba.data(), rowBytes, 0, 0);
      if (!ok) {
        if (const auto* src =
                static_cast<const std::uint8_t*>(OH_Drawing_BitmapGetPixels(ctx->bitmap))) {
          for (std::size_t i = 0; i < rgba.size(); i += 4) {
            std::uint8_t a = src[i + 3];
            if (a == 0) {
              rgba[i] = rgba[i + 1] = rgba[i + 2] = rgba[i + 3] = 0;
            } else if (a == 255) {
              rgba[i] = src[i];
              rgba[i + 1] = src[i + 1];
              rgba[i + 2] = src[i + 2];
              rgba[i + 3] = 255;
            } else {
              rgba[i] = static_cast<std::uint8_t>(std::min<int>(255, (int(src[i]) * 255 + a / 2) / a));
              rgba[i + 1] = static_cast<std::uint8_t>(std::min<int>(255, (int(src[i + 1]) * 255 + a / 2) / a));
              rgba[i + 2] = static_cast<std::uint8_t>(std::min<int>(255, (int(src[i + 2]) * 255 + a / 2) / a));
              rgba[i + 3] = a;
            }
          }
          ok = true;
        }
      }
      OH_Drawing_CanvasDestroy(ctx->canvas);
      OH_Drawing_BitmapDestroy(ctx->bitmap);
      if (!ok) return nullptr;

      std::vector<std::uint8_t> rawRows((rowBytes + 1) * h);
      for (std::size_t y = 0; y < h; ++y) {
        std::size_t dstOff = y * (rowBytes + 1);
        rawRows[dstOff] = 0;
        std::memcpy(rawRows.data() + dstOff + 1, rgba.data() + y * rowBytes, rowBytes);
      }
      uLongf compLen = compressBound(static_cast<uLong>(rawRows.size()));
      std::vector<std::uint8_t> compressed(compLen);
      if (compress2(compressed.data(), &compLen, rawRows.data(),
                    static_cast<uLong>(rawRows.size()), Z_DEFAULT_COMPRESSION) != Z_OK) {
        return nullptr;
      }
      compressed.resize(compLen);

      std::vector<std::uint8_t> png;
      png.reserve(64 + compressed.size());
      static const std::uint8_t sig[8] = {0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A};
      png.insert(png.end(), sig, sig + 8);
      std::vector<std::uint8_t> ihdr;
      ihdr.reserve(13);
      AppendBE32(ihdr, static_cast<std::uint32_t>(w));
      AppendBE32(ihdr, static_cast<std::uint32_t>(h));
      ihdr.push_back(8);
      ihdr.push_back(6);
      ihdr.push_back(0);
      ihdr.push_back(0);
      ihdr.push_back(0);
      AppendPNGChunk(png, "IHDR", ihdr.data(), ihdr.size());
      AppendPNGChunk(png, "IDAT", compressed.data(), compressed.size());
      AppendPNGChunk(png, "IEND", nullptr, 0);

      auto* result = static_cast<std::uint8_t*>(std::malloc(png.size()));
      if (!result) return nullptr;
      std::memcpy(result, png.data(), png.size());
      if (outLen) *outLen = static_cast<std::int32_t>(png.size());
      return result;
    }

    extern "C" void harmony_free_bytes(std::uint8_t* ptr) {
      std::free(ptr);
    }

    static napi_value SetAbilityContext(napi_env env, napi_callback_info info, bool attach) {
      napi_value context, result;
      size_t count = 1;
      if (napi_get_cb_info(env, info, &count, &context, nullptr, nullptr) != napi_ok || count != 1) {
        napi_throw_type_error(env, nullptr, "Expected the owning UIAbility context");
        return nullptr;
      }
      bool ok = false;
      if (attach) {
        ok = nativeapi::ohos::AttachContext(env, context);
        if (ok) {
          nativeapi::ohos::HandleApplicationLifecycle(
              env, context, nativeapi::ohos::AbilityLifecycle::Create);
        }
      } else {
        ok = nativeapi::ohos::HandleApplicationLifecycle(
            env, context, nativeapi::ohos::AbilityLifecycle::Destroy);
        if (!ok) {
          ok = nativeapi::ohos::DetachContext(env, context);
        }
      }
      return napi_get_boolean(env, ok, &result) == napi_ok ? result : nullptr;
    }

    static napi_value AttachNativeAPI(napi_env env, napi_callback_info info) {
      return SetAbilityContext(env, info, true);
    }

    static napi_value DetachNativeAPI(napi_env env, napi_callback_info info) {
      return SetAbilityContext(env, info, false);
    }

    static napi_value NotifyLifecycle(napi_env env, napi_callback_info info) {
      napi_value args[2], result;
      size_t count = 2;
      std::int32_t state = 0;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 2 ||
          napi_get_value_int32(env, args[1], &state) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected UIAbility context and lifecycle state");
        return nullptr;
      }
      nativeapi::ohos::AbilityLifecycle event =
          state == 1 ? nativeapi::ohos::AbilityLifecycle::Foreground
                     : nativeapi::ohos::AbilityLifecycle::Background;
      const bool ok = nativeapi::ohos::HandleApplicationLifecycle(env, args[0], event);
      return napi_get_boolean(env, ok, &result) == napi_ok ? result : nullptr;
    }

    static napi_value AttachWindowStage(napi_env env, napi_callback_info info) {
      napi_value stage, result;
      size_t count = 1;
      if (napi_get_cb_info(env, info, &count, &stage, nullptr, nullptr) != napi_ok || count != 1) {
        napi_throw_type_error(env, nullptr, "Expected the owning WindowStage");
        return nullptr;
      }
      const bool ok = nativeapi::ohos::AttachWindowStage(env, stage);
      return napi_get_boolean(env, ok, &result) == napi_ok ? result : nullptr;
    }

    static napi_value RegisterWindowHost(napi_env env, napi_callback_info info) {
      napi_value hostObj;
      size_t count = 1;
      if (napi_get_cb_info(env, info, &count, &hostObj, nullptr, nullptr) != napi_ok || count != 1) {
        napi_throw_type_error(env, nullptr, "Expected a HarmonyWindowHost object");
        return nullptr;
      }
      if (g_window_host != nullptr && g_host_env != nullptr) {
        napi_delete_reference(g_host_env, g_window_host);
        g_window_host = nullptr;
      }
      g_host_env = env;
      if (napi_create_reference(env, hostObj, 1, &g_window_host) != napi_ok) return nullptr;
      EnsureCleanupHook(env);
      return Undefined(env);
    }

    static napi_value RegisterHttpHost(napi_env env, napi_callback_info info) {
      napi_value hostObj;
      size_t count = 1;
      if (napi_get_cb_info(env, info, &count, &hostObj, nullptr, nullptr) != napi_ok || count != 1) {
        napi_throw_type_error(env, nullptr, "Expected a HarmonyHttpHost object");
        return nullptr;
      }
      napi_value requestFn = nullptr;
      napi_valuetype fnType = napi_undefined;
      if (napi_get_named_property(env, hostObj, "request", &requestFn) != napi_ok ||
          napi_typeof(env, requestFn, &fnType) != napi_ok || fnType != napi_function) {
        napi_throw_type_error(env, nullptr, "HarmonyHttpHost must provide a request() method");
        return nullptr;
      }
      napi_value resourceName = nullptr;
      if (napi_create_string_utf8(env, "CrossSwiftHttpBridge", NAPI_AUTO_LENGTH, &resourceName) != napi_ok) {
        return nullptr;
      }
      napi_threadsafe_function tsfn = nullptr;
      if (napi_create_threadsafe_function(
              env, requestFn, nullptr, resourceName, 0, 1, nullptr, nullptr, nullptr,
              DispatchHttpOnJSThread, &tsfn) != napi_ok) {
        return nullptr;
      }
      napi_ref hostRef = nullptr;
      if (napi_create_reference(env, hostObj, 1, &hostRef) != napi_ok) {
        napi_release_threadsafe_function(tsfn, napi_tsfn_abort);
        return nullptr;
      }
      {
        std::lock_guard<std::mutex> lock(g_http_mutex);
        if (g_http_tsfn != nullptr) {
          napi_release_threadsafe_function(g_http_tsfn, napi_tsfn_abort);
        }
        if (g_http_host != nullptr && g_host_env != nullptr) {
          napi_delete_reference(g_host_env, g_http_host);
        }
        g_host_env = env;
        g_http_host = hostRef;
        g_http_tsfn = tsfn;
      }
      EnsureCleanupHook(env);
      return Undefined(env);
    }

    static napi_value AttachSurfaceWindowImpl(napi_env env, std::int32_t surfaceId, napi_value win) {
      napi_value result;
      auto attached = nativeapi::ohos::AttachWindow(env, win, nativeapi::IdAllocator::kInvalidId, false);
      const bool ok = attached != nullptr;
      if (ok) {
        if (surfaceId == 0) {
          nativeapi::Application::GetInstance().SetPrimaryWindow(attached);
        }
        if (swift_harmony_window_attached != nullptr) {
          swift_harmony_window_attached(surfaceId, static_cast<std::uint32_t>(attached->GetId()));
        }
      }
      return napi_get_boolean(env, ok, &result) == napi_ok ? result : nullptr;
    }

    static napi_value AttachFloatingWindow(napi_env env, napi_callback_info info) {
      napi_value win;
      size_t count = 1;
      if (napi_get_cb_info(env, info, &count, &win, nullptr, nullptr) != napi_ok || count != 1) {
        napi_throw_type_error(env, nullptr, "Expected a HarmonyOS Window object");
        return nullptr;
      }
      return AttachSurfaceWindowImpl(env, 0, win);
    }

    static napi_value AttachSurfaceWindow(napi_env env, napi_callback_info info) {
      napi_value args[2];
      size_t count = 2;
      std::int32_t surfaceId = 0;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 2 ||
          napi_get_value_int32(env, args[0], &surfaceId) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected a surface ID and HarmonyOS Window object");
        return nullptr;
      }
      return AttachSurfaceWindowImpl(env, surfaceId, args[1]);
    }

    static napi_value MountSurfaceImpl(
        napi_env env, std::int32_t surfaceId, napi_value callbackArg,
        double width, double height, double pixelsPerPoint) {
      if (g_surfaces.find(surfaceId) != g_surfaces.end()) {
        UnmountSurfaceSlot(surfaceId);
      }
      auto slot = std::make_unique<SurfaceSlot>();
      slot->surfaceId = surfaceId;
      slot->env = env;
      if (napi_create_reference(env, callbackArg, 1, &slot->callback) != napi_ok) return nullptr;
      EnsureCleanupHook(env);
      SurfaceSlot* rawSlot = slot.get();
      g_surfaces[surfaceId] = std::move(slot);
      if (surfaceId == 0) {
        swift_mount_app(rawSlot, UpdateTree, width, height, pixelsPerPoint);
      } else {
        swift_mount_surface(surfaceId, rawSlot, UpdateTree, width, height, pixelsPerPoint);
      }
      return Undefined(env);
    }

    static napi_value MountApp(napi_env env, napi_callback_info info) {
      napi_value args[4];
      size_t count = 4;
      double width, height, pixelsPerPoint;
      napi_valuetype type;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 4 ||
          napi_typeof(env, args[0], &type) != napi_ok || type != napi_function ||
          !Dimensions(env, args + 1, width, height) ||
          napi_get_value_double(env, args[3], &pixelsPerPoint) != napi_ok ||
          !std::isfinite(pixelsPerPoint) || pixelsPerPoint <= 0) {
        napi_throw_type_error(env, nullptr, "Expected a tree callback, width, height and pixel density");
        return nullptr;
      }
      return MountSurfaceImpl(env, 0, args[0], width, height, pixelsPerPoint);
    }

    static napi_value MountSurface(napi_env env, napi_callback_info info) {
      napi_value args[5];
      size_t count = 5;
      std::int32_t surfaceId = 0;
      double width, height, pixelsPerPoint;
      napi_valuetype type;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 5 ||
          napi_get_value_int32(env, args[0], &surfaceId) != napi_ok ||
          napi_typeof(env, args[1], &type) != napi_ok || type != napi_function ||
          !Dimensions(env, args + 2, width, height) ||
          napi_get_value_double(env, args[4], &pixelsPerPoint) != napi_ok ||
          !std::isfinite(pixelsPerPoint) || pixelsPerPoint <= 0) {
        napi_throw_type_error(env, nullptr, "Expected a surface ID, tree callback, width, height and pixel density");
        return nullptr;
      }
      return MountSurfaceImpl(env, surfaceId, args[1], width, height, pixelsPerPoint);
    }

    static napi_value ResizeApp(napi_env env, napi_callback_info info) {
      napi_value args[2];
      size_t count = 2;
      double width, height;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok ||
          count != 2 || !Dimensions(env, args, width, height)) {
        napi_throw_type_error(env, nullptr, "Expected a positive window size");
        return nullptr;
      }
      swift_resize_app(width, height);
      return Undefined(env);
    }

    static napi_value ResizeSurface(napi_env env, napi_callback_info info) {
      napi_value args[3];
      size_t count = 3;
      std::int32_t surfaceId = 0;
      double width, height;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 3 ||
          napi_get_value_int32(env, args[0], &surfaceId) != napi_ok ||
          !Dimensions(env, args + 1, width, height)) {
        napi_throw_type_error(env, nullptr, "Expected a surface ID and positive window size");
        return nullptr;
      }
      swift_resize_surface(surfaceId, width, height);
      return Undefined(env);
    }

    static napi_value AppEvent(napi_env env, napi_callback_info info) {
      napi_value args[3];
      size_t count = 3, length;
      std::int64_t id;
      std::int32_t event;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 3 ||
          napi_get_value_int64(env, args[0], &id) != napi_ok ||
          napi_get_value_int32(env, args[1], &event) != napi_ok ||
          napi_get_value_string_utf8(env, args[2], nullptr, 0, &length) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected a Swift node ID, event and text");
        return nullptr;
      }
      std::string text(length + 1, '\\0');
      if (napi_get_value_string_utf8(env, args[2], text.data(), text.size(), nullptr) != napi_ok) return nullptr;
      swift_app_event(id, event, text.c_str());
      return Undefined(env);
    }

    static std::string TextArgument(napi_env env, napi_value value) {
      size_t length = 0;
      if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) return {};
      std::string text(length + 1, '\\0');
      if (napi_get_value_string_utf8(env, value, text.data(), text.size(), nullptr) != napi_ok) return {};
      text.resize(length);
      return text;
    }

    static napi_value ImageBytes(napi_env env, napi_callback_info info) {
      napi_value arg;
      size_t count = 1;
      if (napi_get_cb_info(env, info, &count, &arg, nullptr, nullptr) != napi_ok || count != 1) {
        return Undefined(env);
      }
      const std::string path = TextArgument(env, arg);
      if (path.empty()) return Undefined(env);
      const std::int64_t size = crossswift_harmony_image_bytes(path.c_str(), nullptr, 0);
      if (size <= 0) return Undefined(env);
      void* data = nullptr;
      napi_value buffer;
      if (napi_create_arraybuffer(env, static_cast<std::size_t>(size), &data, &buffer) != napi_ok ||
          data == nullptr) {
        return Undefined(env);
      }
      const std::int64_t copied = crossswift_harmony_image_bytes(
          path.c_str(), static_cast<std::uint8_t*>(data), static_cast<std::size_t>(size));
      if (copied != size) return Undefined(env);
      return buffer;
    }

    struct ImageBytesAsyncJob {
      napi_async_work work = nullptr;
      napi_deferred deferred = nullptr;
      std::string path;
      std::int64_t token = -1;
      const void* data = nullptr;
      std::size_t size = 0;
    };

    static void ReleaseRetainedImageBytes(napi_env, void*, void* hint) {
      crossswift_harmony_image_bytes_release(static_cast<std::int64_t>(reinterpret_cast<std::intptr_t>(hint)));
    }

    static void ExecuteImageBytesAsync(napi_env, void* raw) {
      auto* job = static_cast<ImageBytesAsyncJob*>(raw);
      job->token = crossswift_harmony_image_bytes_retain(job->path.c_str(), &job->data, &job->size);
    }

    static void CompleteImageBytesAsync(napi_env env, napi_status status, void* raw) {
      std::unique_ptr<ImageBytesAsyncJob> job(static_cast<ImageBytesAsyncJob*>(raw));
      napi_value result = Undefined(env);
      if (status == napi_ok && job->token >= 0 && job->data != nullptr && job->size > 0) {
        napi_value buffer = nullptr;
        if (napi_create_external_arraybuffer(
                env, const_cast<void*>(job->data), job->size, ReleaseRetainedImageBytes,
                reinterpret_cast<void*>(static_cast<std::intptr_t>(job->token)), &buffer) == napi_ok) {
          result = buffer;
          job->token = -1;
        }
      }
      if (job->token >= 0) {
        crossswift_harmony_image_bytes_release(job->token);
      }
      napi_resolve_deferred(env, job->deferred, result);
      napi_delete_async_work(env, job->work);
    }

    static napi_value ImageBytesAsync(napi_env env, napi_callback_info info) {
      napi_value promise = nullptr;
      napi_deferred deferred = nullptr;
      if (napi_create_promise(env, &deferred, &promise) != napi_ok) return nullptr;
      napi_value arg = nullptr;
      size_t count = 1;
      if (napi_get_cb_info(env, info, &count, &arg, nullptr, nullptr) != napi_ok || count != 1) {
        napi_resolve_deferred(env, deferred, Undefined(env));
        return promise;
      }
      const std::string path = TextArgument(env, arg);
      if (path.empty()) {
        napi_resolve_deferred(env, deferred, Undefined(env));
        return promise;
      }
      auto* job = new ImageBytesAsyncJob();
      job->deferred = deferred;
      job->path = path;
      napi_value workName = nullptr;
      napi_create_string_utf8(env, "CrossSwiftImageBytesAsync", NAPI_AUTO_LENGTH, &workName);
      if (napi_create_async_work(env, nullptr, workName, ExecuteImageBytesAsync, CompleteImageBytesAsync,
                                 job, &job->work) != napi_ok ||
          napi_queue_async_work(env, job->work) != napi_ok) {
        if (job->work != nullptr) napi_delete_async_work(env, job->work);
        delete job;
        napi_resolve_deferred(env, deferred, Undefined(env));
        return promise;
      }
      return promise;
    }

    static napi_value SurfaceEvent(napi_env env, napi_callback_info info) {
      napi_value args[4];
      size_t count = 4, length;
      std::int32_t surfaceId = 0;
      std::int64_t id;
      std::int32_t event;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 4 ||
          napi_get_value_int32(env, args[0], &surfaceId) != napi_ok ||
          napi_get_value_int64(env, args[1], &id) != napi_ok ||
          napi_get_value_int32(env, args[2], &event) != napi_ok ||
          napi_get_value_string_utf8(env, args[3], nullptr, 0, &length) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected a surface ID, Swift node ID, event and text");
        return nullptr;
      }
      std::string text(length + 1, '\\0');
      if (napi_get_value_string_utf8(env, args[3], text.data(), text.size(), nullptr) != napi_ok) return nullptr;
      swift_surface_event(surfaceId, id, event, text.c_str());
      return Undefined(env);
    }

    static napi_value UnmountApp(napi_env env, napi_callback_info) {
      if (g_cleanup_registered) {
        napi_remove_env_cleanup_hook(env, UnmountAll, nullptr);
      }
      UnmountAll(nullptr);
      return Undefined(env);
    }

    static napi_value UnmountSurface(napi_env env, napi_callback_info info) {
      napi_value arg;
      size_t count = 1;
      std::int32_t surfaceId = 0;
      if (napi_get_cb_info(env, info, &count, &arg, nullptr, nullptr) != napi_ok || count != 1 ||
          napi_get_value_int32(env, arg, &surfaceId) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected a surface ID");
        return nullptr;
      }
      UnmountSurfaceSlot(surfaceId);
      return Undefined(env);
    }

    static napi_value ConfigureResources(napi_env env, napi_callback_info info) {
      napi_value args[2];
      size_t count = 2, dirLen = 0, langLen = 0;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 2 ||
          napi_get_value_string_utf8(env, args[0], nullptr, 0, &dirLen) != napi_ok ||
          napi_get_value_string_utf8(env, args[1], nullptr, 0, &langLen) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected resource directory and language strings");
        return nullptr;
      }
      std::string dir(dirLen + 1, '\\0');
      std::string lang(langLen + 1, '\\0');
      if (napi_get_value_string_utf8(env, args[0], dir.data(), dir.size(), nullptr) != napi_ok ||
          napi_get_value_string_utf8(env, args[1], lang.data(), lang.size(), nullptr) != napi_ok) {
        return nullptr;
      }
      std::string resDir(dir.c_str());
      while (resDir.size() > 1 && resDir.back() == '/') resDir.pop_back();
      if (!resDir.empty() && resDir[0] == '/') {
        std::string contentsDir = resDir + "/Contents";
        mkdir(contentsDir.c_str(), 0755);
        std::string fakeExe = resDir + "/\(nativeLibName)";
        struct stat st{};
        if (stat(fakeExe.c_str(), &st) != 0) {
          std::ofstream marker(fakeExe, std::ios::binary | std::ios::trunc);
        }
        std::string infoPlistDst = contentsDir + "/Info.plist";
        std::string infoPlistRes = contentsDir + "/Resources/Info.plist";
        std::string infoPlistRoot = resDir + "/Info.plist";
        if (stat(infoPlistDst.c_str(), &st) != 0) {
          std::string srcPath;
          if (stat(infoPlistRes.c_str(), &st) == 0) srcPath = infoPlistRes;
          else if (stat(infoPlistRoot.c_str(), &st) == 0) srcPath = infoPlistRoot;
          if (!srcPath.empty()) {
            std::ifstream src(srcPath, std::ios::binary);
            std::ofstream dst(infoPlistDst, std::ios::binary | std::ios::trunc);
            if (src && dst) dst << src.rdbuf();
          }
        }
        g_process_path = fakeExe;
        setenv("CFProcessPath", fakeExe.c_str(), 1);
        setenv("CROSS_SWIFTUI_RESOURCES_DIR", resDir.c_str(), 1);
        auto slash = resDir.rfind('/');
        std::string sandboxHome = (slash != std::string::npos && slash > 0) ? resDir.substr(0, slash) : resDir;
        if (sandboxHome != "/" && IsExistingDirectory(sandboxHome)) {
          setenv("HOME", sandboxHome.c_str(), 1);
          std::string tmpDir = sandboxHome + "/tmp";
          mkdir(tmpDir.c_str(), 0700);
          setenv("TMPDIR", tmpDir.c_str(), 1);
          std::string configHome = sandboxHome + "/.config";
          const bool configReady =
              mkdir(configHome.c_str(), 0700) == 0 ||
              (errno == EEXIST && IsExistingDirectory(configHome));
          if (configReady) {
            setenv("XDG_CONFIG_HOME", configHome.c_str(), 1);
          }
          PublishCFEnvPaths(sandboxHome, configReady ? configHome : std::string());
          setenv("XDG_DATA_HOME", (sandboxHome + "/.local/share").c_str(), 0);
          setenv("XDG_CACHE_HOME", (sandboxHome + "/.cache").c_str(), 0);
        }
      }
      if (lang[0] != '\\0') {
        setenv("CROSSSWIFT_PREFERRED_LANGUAGE", lang.c_str(), 1);
      }
      swift_configure_resources(dir.c_str(), lang.c_str());
      return Undefined(env);
    }

    static napi_value ReopenApp(napi_env env, napi_callback_info) {
      if (swift_reopen_app != nullptr) {
        swift_reopen_app();
      }
      return Undefined(env);
    }

    static napi_value SetColorScheme(napi_env env, napi_callback_info info) {
      napi_value arg;
      size_t count = 1;
      bool isDark = false;
      if (napi_get_cb_info(env, info, &count, &arg, nullptr, nullptr) != napi_ok || count != 1 ||
          napi_get_value_bool(env, arg, &isDark) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected a boolean color scheme flag");
        return nullptr;
      }
      swift_set_color_scheme(isDark ? 1 : 0);
      return Undefined(env);
    }

    static napi_value SetSafeAreaInsets(napi_env env, napi_callback_info info) {
      napi_value args[4];
      size_t count = 4;
      double top = 0, leading = 0, bottom = 0, trailing = 0;
      if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 4 ||
          napi_get_value_double(env, args[0], &top) != napi_ok ||
          napi_get_value_double(env, args[1], &leading) != napi_ok ||
          napi_get_value_double(env, args[2], &bottom) != napi_ok ||
          napi_get_value_double(env, args[3], &trailing) != napi_ok) {
        napi_throw_type_error(env, nullptr, "Expected four numeric safe area insets");
        return nullptr;
      }
      if (!std::isfinite(top)) top = 0;
      if (!std::isfinite(leading)) leading = 0;
      if (!std::isfinite(bottom)) bottom = 0;
      if (!std::isfinite(trailing)) trailing = 0;
      swift_set_safe_area_insets(top, leading, bottom, trailing);
      return Undefined(env);
    }

    static napi_value Init(napi_env env, napi_value exports) {
      if (!nativeapi::ohos::Initialize(env) || !nativeapi::swift_ohos::Initialize(env)) {
        napi_throw_error(env, nullptr, "Cannot initialize NativeAPI and Swift runtime on the ArkTS UI thread");
        return nullptr;
      }
      const napi_property_descriptor properties[] = {
          {"attachNativeAPI", nullptr, AttachNativeAPI, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"detachNativeAPI", nullptr, DetachNativeAPI, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"notifyLifecycle", nullptr, NotifyLifecycle, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"attachWindowStage", nullptr, AttachWindowStage, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"attachFloatingWindow", nullptr, AttachFloatingWindow, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"attachSurfaceWindow", nullptr, AttachSurfaceWindow, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"registerWindowHost", nullptr, RegisterWindowHost, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"registerHttpHost", nullptr, RegisterHttpHost, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"configureResources", nullptr, ConfigureResources, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"mountApp", nullptr, MountApp, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"resizeApp", nullptr, ResizeApp, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"setColorScheme", nullptr, SetColorScheme, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"setSafeAreaInsets", nullptr, SetSafeAreaInsets, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"appEvent", nullptr, AppEvent, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"imageBytes", nullptr, ImageBytes, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"imageBytesAsync", nullptr, ImageBytesAsync, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"unmountApp", nullptr, UnmountApp, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"mountSurface", nullptr, MountSurface, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"resizeSurface", nullptr, ResizeSurface, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"surfaceEvent", nullptr, SurfaceEvent, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"unmountSurface", nullptr, UnmountSurface, nullptr, nullptr, nullptr, napi_default, nullptr},
          {"reopenApp", nullptr, ReopenApp, nullptr, nullptr, nullptr, napi_default, nullptr},
      };
      if (napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties) != napi_ok) return nullptr;
      return exports;
    }

    static napi_module module = {1, 0, nullptr, Init, "\(nativeLibName)", nullptr, {0}};

    __attribute__((constructor)) static void Register() {
      napi_module_register(&module);
    }
    """
  }

  internal static func isUpToDate(outputs: [URL], inputs: [URL]) -> Bool {
    let fm = FileManager.default
    var oldestOutput: Date?
    for out in outputs {
      guard let attrs = try? fm.attributesOfItem(atPath: out.path),
            let mtime = attrs[.modificationDate] as? Date
      else {
        return false
      }
      if let current = oldestOutput {
        if mtime < current { oldestOutput = mtime }
      } else {
        oldestOutput = mtime
      }
    }
    guard let threshold = oldestOutput else { return false }
    for input in inputs {
      guard let attrs = try? fm.attributesOfItem(atPath: input.path),
            let mtime = attrs[.modificationDate] as? Date
      else {
        return false
      }
      if mtime > threshold {
        return false
      }
    }
    return true
  }

  internal static func collectSwiftFiles(in directory: URL) -> [URL] {
    DirectoryWalker.collectFiles(
      under: directory,
      withExtension: "swift",
      skippingDirectoryNames: [],
      skippingDirectoryExtensions: []
    )
  }

  static func writeText(_ text: String, to url: URL) throws {
    try IncrementalFileWriter.writeIfChanged(text: text, to: url)
  }

  static func escapeJSON(_ value: String) -> String {
    CodegenEscaping.json(value)
  }
}
