import func CrossSwiftUIRuntime.defaultApplicationIdentifier
import Foundation

public struct AndroidBuildArtifacts: Sendable {
  public let jniLibsDirectory: URL
  public let abis: [String]
  public let libraryName: String
  public let androidPackageName: String
  public let configuration: BuildConfiguration
  public let androidSDKURL: URL?
  public let androidNDKURL: URL
  public let apiLevel: Int
  public let usesSwiftCompose: Bool

  public init(
    jniLibsDirectory: URL,
    abis: [String],
    libraryName: String,
    androidPackageName: String,
    configuration: BuildConfiguration,
    androidSDKURL: URL?,
    androidNDKURL: URL,
    apiLevel: Int = 23,
    usesSwiftCompose: Bool = false
  ) {
    self.jniLibsDirectory = jniLibsDirectory
    self.abis = abis
    self.libraryName = libraryName
    self.androidPackageName = androidPackageName
    self.configuration = configuration
    self.androidSDKURL = androidSDKURL
    self.androidNDKURL = androidNDKURL
    self.apiLevel = apiLevel
    self.usesSwiftCompose = usesSwiftCompose
  }
}

public enum AndroidBuilder {
  private static let javaKeywords: Set<String> = [
    "abstract", "assert", "boolean", "break", "byte", "case", "catch", "char", "class",
    "const", "continue", "default", "do", "double", "else", "enum", "extends", "final",
    "finally", "float", "for", "goto", "if", "implements", "import", "instanceof", "int",
    "interface", "long", "native", "new", "package", "private", "protected", "public",
    "return", "short", "static", "strictfp", "super", "switch", "synchronized", "this",
    "throw", "throws", "transient", "try", "void", "volatile", "while", "true", "false",
    "null",
  ]

  public static func sanitizedAndroidPackageName(from bundleIdentifier: String) -> String {
    let identifier = bundleIdentifier.split(separator: ".").count >= 2
      ? bundleIdentifier : defaultApplicationIdentifier(for: bundleIdentifier)
    let rawSegments = identifier
      .lowercased()
      .split(separator: ".")
      .map { segment -> String in
        var cleaned = segment.unicodeScalars.map { scalar -> Character in
          if (scalar >= "a" && scalar <= "z") || (scalar >= "0" && scalar <= "9") || scalar == "_" {
            return Character(scalar)
          }
          return "_"
        }
        if cleaned.isEmpty {
          cleaned = Array("app")
        } else if let first = cleaned.first, first.isNumber || first == "_" {
          cleaned.insert("a", at: 0)
        }
        var str = String(cleaned)
        if javaKeywords.contains(str) {
          str += "_"
        }
        return str
      }
      .filter { !$0.isEmpty }

    return rawSegments.joined(separator: ".")
  }

  public static func jniMangledName(_ name: String) -> String {
    name
      .replacingOccurrences(of: "_", with: "_1")
      .replacingOccurrences(of: ".", with: "_")
  }

  public static func resolveAndroidABIs(for project: ResolvedXcodeProject) -> [String] {
    let raw = project.mainTarget.buildSettings["ANDROID_ABIS"]
      ?? ProcessRunner.environmentValue("ANDROID_ABIS")
    return ToolchainDiscovery.parseDelimitedList(raw, defaultValue: ["arm64-v8a"])
  }

  public static func resolveAndroidAPILevel(
    for project: ResolvedXcodeProject,
    defaultLevel: Int = 23
  ) -> Int {
    let raw = project.mainTarget.buildSettings["ANDROID_API_LEVEL"]
      ?? ProcessRunner.environmentValue("ANDROID_API_LEVEL")
    if let raw, let parsed = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)), parsed >= 21 {
      return parsed
    }
    return defaultLevel
  }

  public static func resolveAndroidSDK() -> URL? {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    var candidates: [URL] = []
    if let envHome = ProcessRunner.environmentValue("ANDROID_HOME"), !envHome.isEmpty {
      candidates.append(URL(fileURLWithPath: envHome))
    }
    if let envRoot = ProcessRunner.environmentValue("ANDROID_SDK_ROOT"), !envRoot.isEmpty {
      candidates.append(URL(fileURLWithPath: envRoot))
    }
    candidates.append(home.appendingPathComponent("Library/Android/sdk"))
    candidates.append(home.appendingPathComponent("Android/Sdk"))

    for candidate in candidates {
      var isDir: ObjCBool = false
      if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
        return candidate.standardizedFileURL
      }
    }
    return nil
  }

  static func supportsSwiftRuntime(ndkProperties: String) -> Bool {
    for line in ndkProperties.split(whereSeparator: \.isNewline) {
      let pair = line.split(separator: "=", maxSplits: 1)
      guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces) == "Pkg.Revision" else { continue }
      let major = pair[1].trimmingCharacters(in: .whitespaces).prefix(while: \.isNumber)
      return (Int(major) ?? 0) >= 30
    }
    return false
  }

  public static func resolveAndroidNDK(
    sdkURL: URL?,
    crossSwiftRoot: URL
  ) throws -> (ndkURL: URL, llvmPrebuiltURL: URL) {
    let fm = FileManager.default
    var candidates: [URL] = []
    if let envNDK = ProcessRunner.environmentValue("ANDROID_NDK_HOME"), !envNDK.isEmpty {
      candidates.append(URL(fileURLWithPath: envNDK))
    }
    if let envNDKRoot = ProcessRunner.environmentValue("ANDROID_NDK_ROOT"), !envNDKRoot.isEmpty {
      candidates.append(URL(fileURLWithPath: envNDKRoot))
    }
    let cachedToolsDir = crossSwiftRoot.appendingPathComponent(".build/android-tools")
    if let toolEntries = try? fm.contentsOfDirectory(at: cachedToolsDir, includingPropertiesForKeys: nil) {
      for entry in toolEntries
        .filter({ $0.lastPathComponent.hasPrefix("android-ndk-") })
        .sorted(by: { $0.lastPathComponent > $1.lastPathComponent })
      {
        candidates.append(entry)
      }
    }
    if let sdkURL {
      let ndkParent = sdkURL.appendingPathComponent("ndk")
      if let versions = try? fm.contentsOfDirectory(at: ndkParent, includingPropertiesForKeys: nil) {
        for ver in versions.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
          candidates.append(ver)
        }
      }
    }

    // Swift 6.4.2 references libc++ symbols exported by NDK r30.
    // An older runtime can link successfully but fail when Android loads the app.
    for candidate in candidates {
      let properties = candidate.appendingPathComponent("source.properties")
      guard let text = try? String(contentsOf: properties, encoding: .utf8),
            supportsSwiftRuntime(ndkProperties: text) else { continue }
      let prebuiltParent = candidate.appendingPathComponent("toolchains/llvm/prebuilt")
      if let prebuilts = try? fm.contentsOfDirectory(at: prebuiltParent, includingPropertiesForKeys: nil) {
        for prebuilt in prebuilts {
          let stripBin = prebuilt.appendingPathComponent("bin/llvm-strip")
          if fm.isExecutableFile(atPath: stripBin.path) {
            return (candidate.standardizedFileURL, prebuilt.standardizedFileURL)
          }
        }
      }
    }

    throw BuildBackendError.toolMissing(
      "Swift requires Android NDK r30 or newer with llvm-strip. Set ANDROID_NDK_HOME or install an NDK under ANDROID_HOME/ndk."
    )
  }

  public static func resolveAndroidToolchainAndSDK(
    preferredSDK: String?,
    preferredSDKsPath: String?,
    crossSwiftRoot: URL
  ) throws -> (executable: URL, prefixArgs: [String], sdkID: String, sdksPath: String?) {
    let fm = FileManager.default
    let swiftCandidates = ToolchainDiscovery.candidateSwiftInvocations(
      toolchainEnvKey: "SWIFT_ANDROID_TOOLCHAIN"
    )

    var sdkPathCandidates: [String?] = []
    if let explicit = preferredSDKsPath, !explicit.isEmpty {
      sdkPathCandidates.append(explicit)
    }
    let cachedToolsDir = crossSwiftRoot.appendingPathComponent(".build/android-tools")
    if fm.fileExists(atPath: cachedToolsDir.path) {
      sdkPathCandidates.append(cachedToolsDir.path)
    }
    sdkPathCandidates.append(nil)

    let defaultSDK = "swift-\(CrossSwiftCatalog.defaultSwiftToolchainVersion)-RELEASE_android"
    for (exe, prefix) in swiftCandidates {
      for sdksPath in sdkPathCandidates {
        guard let sdks = ToolchainDiscovery.listSwiftSDKs(
          executable: exe,
          prefixArgs: prefix,
          sdksPath: sdksPath
        ) else {
          continue
        }

        if let preferred = preferredSDK, !preferred.isEmpty, sdks.contains(preferred) {
          return (exe, prefix, preferred, sdksPath)
        }
        if sdks.contains(defaultSDK) {
          return (exe, prefix, defaultSDK, sdksPath)
        }
        if let matched = sdks.first(where: { $0.hasSuffix("_android") }) {
          return (exe, prefix, matched, sdksPath)
        }
      }
    }

    throw BuildBackendError.toolMissing(
      "Could not find an installed Swift SDK for Android (e.g. \(defaultSDK)). Install one with 'swift sdk install' or set SWIFTUI_ANDROID_SDKS_PATH."
    )
  }

  public static func build(
    project: ResolvedXcodeProject,
    configuration: BuildConfiguration,
    buildRoot: URL,
    scratchDir: URL,
    crossSwiftRoot: URL,
    quiet: Bool = false
  ) throws -> AndroidBuildArtifacts {
    let fm = FileManager.default
    let androidSDK = resolveAndroidSDK()
    let (ndkURL, llvmPrebuilt) = try resolveAndroidNDK(
      sdkURL: androidSDK,
      crossSwiftRoot: crossSwiftRoot
    )
    let stripBin = llvmPrebuilt.appendingPathComponent("bin/llvm-strip")

    let (swiftTool, prefixArgs, androidSwiftSDK, sdksPath) = try resolveAndroidToolchainAndSDK(
      preferredSDK: project.mainTarget.buildSettings["SWIFT_ANDROID_SDK"]
        ?? ProcessRunner.environmentValue("SWIFT_ANDROID_SDK"),
      preferredSDKsPath: project.mainTarget.buildSettings["SWIFTUI_ANDROID_SDKS_PATH"]
        ?? ProcessRunner.environmentValue("SWIFTUI_ANDROID_SDKS_PATH"),
      crossSwiftRoot: crossSwiftRoot
    )

    let mainTarget = project.mainTarget
    let androidPackageName = sanitizedAndroidPackageName(from: mainTarget.bundleIdentifier)
    let appTypeName = SwiftSourceUtilities.detectMainAppTypeName(in: mainTarget.swiftSources)
      ?? "\(mainTarget.name)App"

    let mainSourcesDir = buildRoot.appendingPathComponent("Sources/\(mainTarget.name)")
    try fm.createDirectory(at: mainSourcesDir, withIntermediateDirectories: true)
    let hostSwiftURL = mainSourcesDir.appendingPathComponent("AndroidAppHost.swift")
    try IncrementalFileWriter.writeIfChanged(
      text: renderAndroidAppHostSwift(
        appTypeName: appTypeName,
        androidPackageName: androidPackageName
      ),
      to: hostSwiftURL
    )

    let abis = resolveAndroidABIs(for: project)
    let jniLibsDir = buildRoot.appendingPathComponent("jniLibs")
    try fm.createDirectory(at: jniLibsDir, withIntermediateDirectories: true)
    if let existingABIs = try? fm.contentsOfDirectory(atPath: jniLibsDir.path) {
      let activeABIs = Set(abis)
      for entry in existingABIs where !activeABIs.contains(entry) {
        try? fm.removeItem(at: jniLibsDir.appendingPathComponent(entry))
      }
    }

    let libName = mainTarget.executableName
    let apiLevelInt = resolveAndroidAPILevel(
      for: project,
      defaultLevel: AndroidLiquidGlassModule.enabled(mainTarget.buildSettings)
        ? AndroidLiquidGlassModule.minimumAPI : 23
    )
    let apiLevel = String(apiLevelInt)

    let extraLibSearchPaths = SwiftPMBackend.resolvedLibrarySearchPaths(
      for: mainTarget, projectRoot: project.projectRootURL
    )
    let extraLibNames = SwiftPMBackend.resolvedLinkedLibraries(for: mainTarget)

    let usesNativeAPI: Bool = {
      if ProcessRunner.environmentValue("NATIVEAPI_ANDROID") == "1" {
        return true
      }
      if project.allTargets.contains(where: {
        $0.importedModules.contains("NativeAPI") || $0.importedModules.contains("CNativeAPI")
      }) {
        return true
      }
      let adaptedRoot = buildRoot.appendingPathComponent("AdaptedPackages")
      if let entries = try? fm.contentsOfDirectory(at: adaptedRoot, includingPropertiesForKeys: nil) {
        for entry in entries {
          let manifest = entry.appendingPathComponent("Package.swift")
          if let text = try? String(contentsOf: manifest, encoding: .utf8),
             text.contains("\"NativeAPI\"") {
            return true
          }
        }
      }
      return false
    }()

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

      let abiScratch = scratchDir.appendingPathComponent("android-\(abi)")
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

      // Collect any extra native .so libraries for this ABI so they are staged into jniLibs.
      var extraSharedLibraries: [(name: String, path: URL)] = []
      for lib in extraLibNames {
        var matched = false
        for baseDir in extraLibSearchPaths {
          for candidateDir in [baseDir.appendingPathComponent(abi), baseDir] {
            let soFile = candidateDir.appendingPathComponent("lib\(lib).so")
            if fm.fileExists(atPath: soFile.path) {
              extraSharedLibraries.append((name: "lib\(lib).so", path: soFile))
              matched = true
              break
            }
          }
          if matched { break }
        }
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

      let logURL = buildRoot.appendingPathComponent("swift-android-\(abi).log")
      if !quiet {
        ProcessRunner.writeStdoutLine(
          "Building Android \(abi) target \(libName) (\(configuration.rawValue)) — log: \(logURL.path)"
        )
      }
      var swiftEnv = [
        "CROSS_SWIFTUI_ANDROID": "1",
        "ANDROID_NDK_HOME": ndkURL.path,
        "ANDROID_NDK_ROOT": ndkURL.path,
      ]
      if usesNativeAPI {
        swiftEnv["NATIVEAPI_ANDROID"] = "1"
        if let nativeAPIPath = ProcessRunner.environmentValue("NATIVEAPI_SWIFT_PATH"), !nativeAPIPath.isEmpty {
          swiftEnv["NATIVEAPI_SWIFT_PATH"] = nativeAPIPath
        }
      }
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
      try runStripIfNeeded(stripBin: stripBin, input: builtSO, output: strippedSO)

      for extra in extraSharedLibraries {
        let strippedExtra = abiOutDir.appendingPathComponent(extra.name)
        try runStripIfNeeded(stripBin: stripBin, input: extra.path, output: strippedExtra)
      }

      let cxxShared = llvmPrebuilt.appendingPathComponent(
        "sysroot/usr/lib/\(arch)-linux-android/libc++_shared.so"
      )
      guard fm.fileExists(atPath: cxxShared.path) else {
        throw BuildBackendError.binaryMissing(cxxShared.path)
      }
      let strippedCxx = abiOutDir.appendingPathComponent("libc++_shared.so")
      try runStripIfNeeded(stripBin: stripBin, input: cxxShared, output: strippedCxx)
    }

    return AndroidBuildArtifacts(
      jniLibsDirectory: jniLibsDir,
      abis: abis,
      libraryName: libName,
      androidPackageName: androidPackageName,
      configuration: configuration,
      androidSDKURL: androidSDK,
      androidNDKURL: ndkURL,
      apiLevel: apiLevelInt
    )
  }

  internal static func resolveJavaHome() -> URL? {
    let fm = FileManager.default
    if let envJava = ProcessRunner.environmentValue("JAVA_HOME"), !envJava.isEmpty {
      let url = URL(fileURLWithPath: envJava)
      if fm.isExecutableFile(atPath: url.appendingPathComponent("bin/java").path) {
        return url
      }
    }
    let brewJDK17 = URL(fileURLWithPath: "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home")
    if fm.isExecutableFile(atPath: brewJDK17.appendingPathComponent("bin/java").path) {
      return brewJDK17
    }
    let javaHomeExe = URL(fileURLWithPath: "/usr/libexec/java_home")
    if fm.isExecutableFile(atPath: javaHomeExe.path) {
      for args in [["-v", "17"], []] {
        if let res = try? ProcessRunner.run(executable: javaHomeExe, arguments: args),
           res.exitCode == 0
        {
          let path = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
          if !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            if fm.isExecutableFile(atPath: url.appendingPathComponent("bin/java").path) {
              return url
            }
          }
        }
      }
    }
    return nil
  }

  internal static func runStripIfNeeded(stripBin: URL, input: URL, output: URL) throws {
    let stampURL = output.appendingPathExtension("stamp")
    let stamp = IncrementalFileWriter.fileStamp(for: input)
    if let stamp,
       FileManager.default.fileExists(atPath: output.path),
       (try? String(contentsOf: stampURL, encoding: .utf8)) == stamp
    {
      return
    }
    try ProcessRunner.runChecked(
      executable: stripBin,
      arguments: ["--strip-unneeded", input.path, "-o", output.path]
    )
    if let stamp {
      _ = try? IncrementalFileWriter.writeIfChanged(text: stamp, to: stampURL)
    }
  }

  static func escapeGroovy(_ value: String) -> String { CodegenEscaping.groovySingleQuoted(value) }
  static func escapeKotlin(_ value: String) -> String { CodegenEscaping.kotlinString(value) }
  static func escapeXML(_ value: String) -> String { CodegenEscaping.xml(value) }
}
