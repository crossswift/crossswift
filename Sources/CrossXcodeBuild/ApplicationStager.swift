import Foundation
import CrossSwiftUIRuntime

public struct StagedApplication: Sendable {
  public let project: ResolvedXcodeProject
  public let platform: TargetPlatform
  public let architecture: TargetArchitecture
  public let appName: String
  public let executableName: String
  public let bundleIdentifier: String
  public let version: String
  public let copyright: String?
  public let stageRootDirectory: URL
  public let appBundleDirectory: URL
  public let stagedExecutableURL: URL
  public let resourcesDirectory: URL
  public let windowsIconURL: URL?
  public let desktopEntryURL: URL?
  public let linuxIconsDirectory: URL?
}

public final class ApplicationStager {
  public init() {}

  public func stage(
    project: ResolvedXcodeProject,
    built: BuiltTargetArtifacts,
    builtProductsDirectory: URL? = nil,
    quiet: Bool = false
  ) throws -> StagedApplication {
    let fm = FileManager.default
    let target = project.mainTarget
    let appName = target.productName
    let stageRoot = builtProductsDirectory ?? built.buildDirectory.appendingPathComponent("stage")
    try fm.createDirectory(at: stageRoot, withIntermediateDirectories: true)
    let appDir = stageRoot.appendingPathComponent(appName)
    try fm.createDirectory(at: appDir, withIntermediateDirectories: true)

    var exeDestURL = appDir.appendingPathComponent(built.executableURL.lastPathComponent)
    var resourcesDestURL = appDir.appendingPathComponent("Resources")
    var desktopURL: URL?
    var linuxIconsDir: URL?

    switch built.targetPlatform {
    case .windows:
      if !quiet {
        ProcessRunner.writeStdoutLine("Staging Windows application bundle and runtime DLLs...")
      }
      let exeChanged = try IncrementalFileWriter.copyFileIfChanged(from: built.executableURL, to: exeDestURL)
      if exeChanged && project.configuration == .release {
        stripReleaseBinaryIfPossible(
          executableURL: exeDestURL,
          swiftExecutableURL: built.swiftExecutableURL
        )
      }
      try IncrementalFileWriter.syncDirectory(
        from: built.compiledAssets.resourcesDirectory,
        to: resourcesDestURL
      )
      try copyDesktopBundles(built, to: appDir)
      let extraDLLDirs = SwiftPMBackend.resolvedLibrarySearchPaths(
        for: project.mainTarget,
        projectRoot: project.projectRootURL
      )
      try collectWindowsRuntimeDLLs(
        executableURL: built.executableURL,
        swiftExecutableURL: built.swiftExecutableURL,
        extraSearchDirectories: extraDLLDirs,
        destinationDir: appDir
      )
      if let winui3 = try? SwiftPMBackend.prepareWindowsWinUI3IfAvailable(quiet: true) {
        SwiftPMBackend.stageWindowsWinUI3BootstrapDLL(from: winui3.bootstrapDllURL, into: appDir)
      }
    case .linux:
      if !quiet {
        ProcessRunner.writeStdoutLine("Staging Linux application bundle and runtime libraries...")
      }
      let exeChanged = try IncrementalFileWriter.copyFileIfChanged(from: built.executableURL, to: exeDestURL)
      if exeChanged && project.configuration == .release {
        stripReleaseBinaryIfPossible(
          executableURL: exeDestURL,
          swiftExecutableURL: built.swiftExecutableURL
        )
      }
      #if !os(Windows)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exeDestURL.path)
      #endif
      try IncrementalFileWriter.syncDirectory(
        from: built.compiledAssets.resourcesDirectory,
        to: resourcesDestURL
      )
      try copyDesktopBundles(built, to: appDir)
      let libDir = appDir.appendingPathComponent("lib")
      try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
      let extraLibDirs = SwiftPMBackend.resolvedLibrarySearchPaths(
        for: project.mainTarget,
        projectRoot: project.projectRootURL
      )
      try collectLinuxRuntimeSharedLibraries(
        executableURL: built.executableURL,
        swiftExecutableURL: built.swiftExecutableURL,
        extraSearchDirectories: extraLibDirs,
        libDir: libDir,
        stripLibraries: project.configuration == .release
      )
      desktopURL = try writeLinuxDesktopEntry(
        target: target,
        appDir: appDir
      )
      if !built.compiledAssets.linuxIconVariants.isEmpty {
        let iconsBase = appDir.appendingPathComponent("icons")
        for variant in built.compiledAssets.linuxIconVariants {
          let destDir = iconsBase
            .appendingPathComponent("hicolor/\(variant.size)x\(variant.size)/apps")
          try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
          let destFile = destDir.appendingPathComponent("\(target.bundleIdentifier).png")
          try IncrementalFileWriter.copyFileIfChanged(from: variant.url, to: destFile)
        }
        linuxIconsDir = iconsBase
      }
    case .wasm:
      guard let wasmPkgDir = built.wasmPackageDirectory else {
        throw BuildBackendError.binaryMissing(built.executableURL.path)
      }
      let webAppDir = appDir.appendingPathComponent("app")
      // Incrementally sync PackageToJS outputs while preserving node_modules and package-lock.json
      // so incremental rebuilds avoid wiping and re-running npm install.
      var preserved: Set<String> = ["node_modules", "package-lock.json", ".crossswift-npm-stamp"]
      let hostFiles = built.wasmWindowHostDirectory.map { SwiftPMBackend.webHostFiles(in: $0) } ?? []
      preserved.formUnion(hostFiles)
      try IncrementalFileWriter.syncDirectory(from: wasmPkgDir, to: webAppDir, excluding: preserved)
      if let host = built.wasmWindowHostDirectory {
        for name in hostFiles {
          try IncrementalFileWriter.copyFileIfChanged(
            from: host.appendingPathComponent(name), to: webAppDir.appendingPathComponent(name))
        }
      }
      try stageWasmResourcesOnly(
        project: project,
        compiledAssets: built.compiledAssets,
        adaptedPackageDirectories: built.adaptedRemotePackageDirectories,
        resourcesDestURL: resourcesDestURL
      )

      try ensureWasmNodeModules(in: webAppDir, appDir: appDir, quiet: quiet)
      if project.configuration == .release {
        let stagedWasm = webAppDir.appendingPathComponent("\(target.executableName).wasm")
        if fm.fileExists(atPath: stagedWasm.path) {
          optimizeReleaseWasmIfPossible(wasmURL: stagedWasm, quiet: quiet)
        }
        pruneWasmNodeModulesDevFiles(in: webAppDir.appendingPathComponent("node_modules"))
      }

      let displayName = target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName
      let templateIndexHTML = built.crossSwiftRoot.appendingPathComponent("Web/index.html")
      let indexHTMLURL = appDir.appendingPathComponent("index.html")
      try IncrementalFileWriter.copyFileIfChanged(
        from: built.crossSwiftRoot.appendingPathComponent("Web/crossswift.js"),
        to: appDir.appendingPathComponent("crossswift.js"))
      let template = try String(contentsOf: templateIndexHTML, encoding: .utf8)
      let rendered = template.replacingOccurrences(
        of: "<title>CrossSwiftUI</title>",
        with: "<title>\(CodegenEscaping.html(displayName))</title>"
      )
      try IncrementalFileWriter.writeIfChanged(text: rendered, to: indexHTMLURL)
      exeDestURL = indexHTMLURL
    case .harmonyos:
      guard let harmony = built.harmonyArtifacts else {
        throw BuildBackendError.binaryMissing(built.executableURL.path)
      }
      let hapURL = try HarmonyBuilder.stageProject(
        project: project,
        harmonyArtifacts: harmony,
        compiledAssets: built.compiledAssets,
        crossSwiftRoot: built.crossSwiftRoot,
        destinationDir: appDir,
        quiet: quiet
      )
      exeDestURL = hapURL ?? appDir.appendingPathComponent("runtime/\(target.executableName).o")
      resourcesDestURL = appDir.appendingPathComponent("entry/src/main/resources/rawfile/Resources")
    case .android:
      guard let android = built.androidArtifacts else {
        throw BuildBackendError.binaryMissing(built.executableURL.path)
      }
      let apkURL = try AndroidBuilder.stageProject(
        project: project,
        androidArtifacts: android,
        compiledAssets: built.compiledAssets,
        crossSwiftRoot: built.crossSwiftRoot,
        destinationDir: appDir,
        quiet: quiet
      )
      let firstAbi = android.abis.first ?? "arm64-v8a"
      exeDestURL = apkURL
        ?? appDir.appendingPathComponent("app/src/main/jniLibs/\(firstAbi)/lib\(android.libraryName).so")
      resourcesDestURL = appDir.appendingPathComponent("app/src/main/assets/Resources")
    }

    return StagedApplication(
      project: project,
      platform: built.targetPlatform,
      architecture: built.architecture,
      appName: appName,
      executableName: target.executableName,
      bundleIdentifier: target.bundleIdentifier,
      version: target.marketingVersion,
      copyright: target.copyright,
      stageRootDirectory: stageRoot,
      appBundleDirectory: appDir,
      stagedExecutableURL: exeDestURL,
      resourcesDirectory: resourcesDestURL,
      windowsIconURL: built.compiledAssets.windowsIconURL,
      desktopEntryURL: desktopURL,
      linuxIconsDirectory: linuxIconsDir
    )
  }

  private func optimizeReleaseWasmIfPossible(wasmURL: URL, quiet: Bool) {
    let extraDirs = [
      URL(fileURLWithPath: "/opt/homebrew/bin"),
      URL(fileURLWithPath: "/usr/local/bin"),
    ]
    guard let wasmOpt = ProcessRunner.findExecutable(
      named: ["wasm-opt"],
      extraDirectories: extraDirs
    ) else { return }
    let tmpOut = wasmURL.appendingPathExtension("opt")
    let args = [
      "-Oz",
      "--converge",
      "--low-memory-unused",
      "--zero-filled-memory",
      // Restrict optimization to browser-supported features. With all features
      // enabled, Binaryen 134 can introduce experimental exact heap types.
      "--enable-bulk-memory",
      "--enable-nontrapping-float-to-int",
      "--enable-sign-ext",
      "--enable-mutable-globals",
      "--enable-reference-types",
      "--enable-multivalue",
      "--enable-simd",
      "--strip-debug",
      "--strip-producers",
      "--strip-dwarf",
      wasmURL.path,
      "-o",
      tmpOut.path,
    ]
    if !quiet {
      ProcessRunner.writeStdoutLine("Optimizing WebAssembly binary with wasm-opt -Oz...")
    }
    if let res = try? ProcessRunner.run(executable: wasmOpt, arguments: args),
       res.exitCode == 0,
       FileManager.default.fileExists(atPath: tmpOut.path)
    {
      try? FileManager.default.removeItem(at: wasmURL)
      try? FileManager.default.moveItem(at: tmpOut, to: wasmURL)
    } else {
      try? FileManager.default.removeItem(at: tmpOut)
    }
  }

  private func pruneWasmNodeModulesDevFiles(in nodeModulesDir: URL) {
    let fm = FileManager.default
    guard fm.fileExists(atPath: nodeModulesDir.path),
          let enumerator = fm.enumerator(at: nodeModulesDir, includingPropertiesForKeys: [.isRegularFileKey])
    else { return }
    for case let fileURL as URL in enumerator {
      let name = fileURL.lastPathComponent
      if name.hasSuffix(".tsbuildinfo")
        || name.hasSuffix(".d.ts")
        || name.hasSuffix(".map")
        || name == "tsconfig.json"
        || name.hasPrefix("LICENSE")
        || name.hasPrefix("README")
      {
        try? fm.removeItem(at: fileURL)
      }
    }
  }

  private func stripReleaseBinaryIfPossible(
    executableURL: URL,
    swiftExecutableURL: URL,
    sharedLibrary: Bool = false
  ) {
    let toolchainBin = swiftExecutableURL.deletingLastPathComponent()
    guard let stripTool = ProcessRunner.findExecutable(
      named: ["llvm-strip", "strip"],
      extraDirectories: [toolchainBin]
    ) else { return }
    _ = try? ProcessRunner.run(
      executable: stripTool,
      arguments: [sharedLibrary ? "--strip-unneeded" : "--strip-all", executableURL.path]
    )
  }

  private func copyDesktopBundles(_ built: BuiltTargetArtifacts, to appDir: URL) throws {
    try copySwiftPMResourceBundles(from: built.executableURL.deletingLastPathComponent(), to: appDir)
    for package in built.adaptedRemotePackageDirectories {
      try copySwiftPMResourceBundles(from: package.appendingPathComponent(".crossswift-bundles"), to: appDir)
    }
  }

  private func copySwiftPMResourceBundles(from binDir: URL, to appDir: URL) throws {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(atPath: binDir.path) else { return }
    for entry in entries where entry.hasSuffix(".resources") || entry.hasSuffix(".bundle") {
      let src = binDir.appendingPathComponent(entry)
      let dst = appDir.appendingPathComponent(entry)
      try IncrementalFileWriter.syncDirectory(from: src, to: dst)
    }
  }

  private func collectWindowsRuntimeDLLs(
    executableURL: URL,
    swiftExecutableURL: URL,
    extraSearchDirectories: [URL] = [],
    destinationDir: URL
  ) throws {
    let searchDirs = extraSearchDirectories + windowsRuntimeSearchDirectories(
      executableDir: executableURL.deletingLastPathComponent(),
      swiftExecutableURL: swiftExecutableURL
    )

    var queue: [URL] = [executableURL]
    var scannedFiles = Set<String>()
    var copiedDLLs = Set<String>()

    while !queue.isEmpty {
      let binary = queue.removeFirst()
      let stdPath = binary.standardizedFileURL.path.lowercased()
      guard scannedFiles.insert(stdPath).inserted else { continue }

      let imports = (try? PEImportScanner.directImportedDLLs(at: binary)) ?? []
      for dllName in imports {
        let lower = dllName.lowercased()
        if isWindowsSystemDLL(lower) { continue }
        if copiedDLLs.contains(lower) { continue }
        guard let sourceURL = findDLL(named: dllName, in: searchDirs) else { continue }
        let destURL = destinationDir.appendingPathComponent(sourceURL.lastPathComponent)
        try IncrementalFileWriter.copyFileIfChanged(from: sourceURL, to: destURL)
        copiedDLLs.insert(lower)
        queue.append(sourceURL)
      }
    }

    // Drop Swift runtime DLLs left over from earlier builds that the executable no longer imports.
    let fm = FileManager.default
    let toolchainDirs = Array(
      windowsRuntimeSearchDirectories(
        executableDir: executableURL.deletingLastPathComponent(),
        swiftExecutableURL: swiftExecutableURL
      ).dropFirst()
    )
    for name in (try? fm.contentsOfDirectory(atPath: destinationDir.path)) ?? [] {
      let lower = name.lowercased()
      guard lower.hasSuffix(".dll"), !copiedDLLs.contains(lower),
            findDLL(named: name, in: toolchainDirs) != nil
      else { continue }
      try? fm.removeItem(at: destinationDir.appendingPathComponent(name))
    }
  }

  private func querySwiftRuntimeLibraryPaths(swiftExecutableURL: URL) -> [URL] {
    guard let res = try? ProcessRunner.run(
      executable: swiftExecutableURL,
      arguments: ["-print-target-info"]
    ),
      res.exitCode == 0,
      let data = res.stdout.data(using: .utf8),
      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let paths = json["paths"] as? [String: Any],
      let rawDirs = paths["runtimeLibraryPaths"] as? [String]
    else {
      return []
    }
    var dirs: [URL] = []
    for raw in rawDirs {
      let url = URL(fileURLWithPath: raw)
      dirs.append(url)
      // On Windows, runtime DLLs often sit in ../../bin relative to lib/swift/windows.
      dirs.append(url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("bin"))
    }
    return dirs
  }

  private func windowsRuntimeSearchDirectories(
    executableDir: URL,
    swiftExecutableURL: URL
  ) -> [URL] {
    let fm = FileManager.default
    var dirs: [URL] = [executableDir]
    dirs.append(contentsOf: querySwiftRuntimeLibraryPaths(swiftExecutableURL: swiftExecutableURL))

    // Swift toolchain bin & adjacent runtime dirs:
    // ...\Swift\Toolchains\<ver>\usr\bin -> ...\Swift\Runtimes\<ver>\usr\bin
    let resolvedSwift = swiftExecutableURL.resolvingSymlinksInPath()
    let swiftBinDir = resolvedSwift.deletingLastPathComponent()
    dirs.append(swiftBinDir)

    let toolchainDir = swiftBinDir.deletingLastPathComponent().deletingLastPathComponent()
    let swiftProgramDir = toolchainDir.deletingLastPathComponent().deletingLastPathComponent()
    let runtimesDir = swiftProgramDir.appendingPathComponent("Runtimes")
    if let runtimeVersions = try? fm.contentsOfDirectory(at: runtimesDir, includingPropertiesForKeys: nil) {
      let toolchainTag = toolchainDir.lastPathComponent
      let sorted = runtimeVersions.sorted { a, b in
        let aMatches = toolchainTag.hasPrefix(a.lastPathComponent)
        let bMatches = toolchainTag.hasPrefix(b.lastPathComponent)
        if aMatches != bMatches { return aMatches }
        return a.lastPathComponent > b.lastPathComponent
      }
      for ver in sorted {
        dirs.append(ver.appendingPathComponent("usr/bin"))
      }
    }

    if let sdkRoot = ProcessRunner.environmentValue("SDKROOT"), !sdkRoot.isEmpty {
      dirs.append(URL(fileURLWithPath: sdkRoot).appendingPathComponent("usr/bin"))
    }

    if let pathEnv = ProcessRunner.environmentValue("PATH") {
      for entry in pathEnv.split(separator: ";").map(String.init) {
        let lower = entry.lowercased()
        if lower.contains("\\windows\\system32") || lower.contains("\\windows\\syswow64") {
          continue
        }
        dirs.append(URL(fileURLWithPath: entry))
      }
    }
    return dirs
  }

  private func findDLL(named dllName: String, in directories: [URL]) -> URL? {
    let fm = FileManager.default
    for dir in directories {
      let candidate = dir.appendingPathComponent(dllName)
      if fm.fileExists(atPath: candidate.path) {
        return candidate
      }
    }
    return nil
  }

  private func isWindowsSystemDLL(_ lowerName: String) -> Bool {
    if lowerName.hasPrefix("api-ms-win-") || lowerName.hasPrefix("ext-ms-") { return true }
    if lowerName.hasPrefix("vcruntime") || lowerName.hasPrefix("msvcp")
      || lowerName.hasPrefix("concrt") || lowerName.hasPrefix("vcomp")
    {
      return true
    }
    if lowerName.hasPrefix("d3d") { return true }
    let systemNames: Set<String> = [
      "kernel32.dll", "user32.dll", "gdi32.dll", "gdiplus.dll", "advapi32.dll",
      "d2d1.dll", "dwrite.dll",
      "shell32.dll", "ole32.dll", "oleaut32.dll", "uuid.dll", "comctl32.dll",
      "comdlg32.dll", "dwmapi.dll", "imm32.dll", "bcrypt.dll", "crypt32.dll",
      "ncrypt.dll", "shlwapi.dll", "version.dll", "psapi.dll", "winsqlite3.dll",
      "ws2_32.dll", "ntdll.dll", "msvcrt.dll", "ucrtbase.dll", "rpcrt4.dll",
      "sechost.dll", "dbghelp.dll", "winmm.dll", "setupapi.dll", "cfgmgr32.dll",
      "iphlpapi.dll", "userenv.dll", "netapi32.dll", "wtsapi32.dll", "powrprof.dll",
      "uxtheme.dll", "msimg32.dll", "opengl32.dll", "dxgi.dll", "winhttp.dll",
      "wininet.dll", "shcore.dll", "mpr.dll", "normaliz.dll", "wldap32.dll",
    ]
    return systemNames.contains(lowerName)
  }

  private func collectLinuxRuntimeSharedLibraries(
    executableURL: URL,
    swiftExecutableURL: URL,
    extraSearchDirectories: [URL] = [],
    libDir: URL,
    stripLibraries: Bool
  ) throws {
    let fm = FileManager.default
    guard let lddURL = ProcessRunner.findExecutable(named: ["ldd"]) else { return }

    var envOverrides: [String: String] = [:]
    var ldPaths = extraSearchDirectories.map(\.path)
    for path in querySwiftRuntimeLibraryPaths(swiftExecutableURL: swiftExecutableURL).map(\.path)
    where !ldPaths.contains(path) {
      ldPaths.append(path)
    }
    let fallbackLibDir = swiftExecutableURL
      .resolvingSymlinksInPath()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("lib/swift/linux")
    if fm.fileExists(atPath: fallbackLibDir.path) && !ldPaths.contains(fallbackLibDir.path) {
      ldPaths.append(fallbackLibDir.path)
    }
    if let existingLD = ProcessRunner.environmentValue("LD_LIBRARY_PATH"), !existingLD.isEmpty {
      ldPaths.append(existingLD)
    }
    if !ldPaths.isEmpty {
      envOverrides["LD_LIBRARY_PATH"] = ldPaths.joined(separator: ":")
    }

    let res = try ProcessRunner.run(
      executable: lddURL,
      arguments: [executableURL.path],
      environmentOverrides: envOverrides
    )
    guard res.exitCode == 0 else { return }

    for rawLine in res.stdout.components(separatedBy: .newlines) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      guard let arrow = line.range(of: "=>") else { continue }
      let soname = String(line[..<arrow.lowerBound]).trimmingCharacters(in: .whitespaces)
      let rhs = String(line[arrow.upperBound...]).trimmingCharacters(in: .whitespaces)
      guard let pathToken = rhs.split(whereSeparator: \.isWhitespace).first.map(String.init),
            pathToken.hasPrefix("/")
      else {
        continue
      }
      guard Self.shouldBundleLinuxLibrary(
        soname: soname,
        resolvedPath: pathToken,
        extraSearchDirectories: extraSearchDirectories
      ) else {
        continue
      }
      let srcURL = URL(fileURLWithPath: pathToken)
      let destURL = libDir.appendingPathComponent(soname)
      let resolvedSrc = srcURL.resolvingSymlinksInPath()
      let stampURL = libDir.appendingPathComponent(".\(soname).stamp")
      let srcStamp = IncrementalFileWriter.fileStamp(for: resolvedSrc)
      let alreadyCurrent =
        fm.fileExists(atPath: destURL.path)
        && srcStamp != nil
        && (try? String(contentsOf: stampURL, encoding: .utf8)) == srcStamp
      if !alreadyCurrent {
        try IncrementalFileWriter.copyFileIfChanged(from: resolvedSrc, to: destURL)
        // Only strip the private staging copy, never the toolchain or a dependency.
        if stripLibraries {
          stripReleaseBinaryIfPossible(
            executableURL: destURL, swiftExecutableURL: swiftExecutableURL, sharedLibrary: true
          )
        }
        if let srcStamp {
          _ = try? IncrementalFileWriter.writeIfChanged(text: srcStamp, to: stampURL)
        }
      }
    }
  }

  internal static func shouldBundleLinuxLibrary(
    soname: String,
    resolvedPath: String,
    extraSearchDirectories: [URL] = []
  ) -> Bool {
    let lowerName = soname.lowercased()
    let swiftPrefixes = [
      "libswift",
      "libfoundation",
      "lib_foundation",
      "libdispatch",
      "libblocksruntime",
      "libicu",
      "lib_icu",
      "libxctarget",
    ]
    if swiftPrefixes.contains(where: { lowerName.hasPrefix($0) }) {
      return true
    }
    if resolvedPath.contains("/swift") || resolvedPath.contains("/swiftly/") {
      return true
    }
    let normalizedResolved = URL(fileURLWithPath: resolvedPath).standardizedFileURL.path
    for dir in extraSearchDirectories {
      let base = dir.standardizedFileURL.path
      let prefix = base.hasSuffix("/") ? base : base + "/"
      if normalizedResolved.hasPrefix(prefix) {
        return true
      }
    }
    return false
  }

  private func writeLinuxDesktopEntry(target: ResolvedTarget, appDir: URL) throws -> URL {
    let displayName = target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName
    let categories = mapAppleCategoryToFreedesktop(target.categoryType)
    let contents = """
    [Desktop Entry]
    Type=Application
    Name=\(displayName)
    Exec=\(target.executableName)
    Icon=\(target.bundleIdentifier)
    Terminal=false
    Categories=\(categories)
    StartupWMClass=\(target.executableName)
    """
    let url = appDir.appendingPathComponent("\(target.bundleIdentifier).desktop")
    try IncrementalFileWriter.writeIfChanged(text: contents, to: url)
    return url
  }

  private func mapAppleCategoryToFreedesktop(_ appleCategory: String?) -> String {
    guard let appleCategory = appleCategory?.lowercased() else {
      return "Utility;"
    }
    if appleCategory.contains("developer-tools") { return "Development;" }
    if appleCategory.contains("graphics-design") || appleCategory.contains("photography") {
      return "Graphics;"
    }
    if appleCategory.contains("music") || appleCategory.contains("video") {
      return "AudioVideo;"
    }
    if appleCategory.contains("education") { return "Education;" }
    if appleCategory.contains("games") { return "Game;" }
    if appleCategory.contains("social-networking") { return "Network;" }
    if appleCategory.contains("finance") || appleCategory.contains("productivity") {
      return "Office;"
    }
    return "Utility;"
  }

  /// Fast resource-only Wasm staging path used by both full staging and hot-reload
  /// resource refresh without touching `app/` or triggering Wasm compilation.
  public func stageWasmResourcesOnly(
    project: ResolvedXcodeProject,
    compiledAssets: CompiledAssets,
    adaptedPackageDirectories: [URL],
    resourcesDestURL: URL
  ) throws {
    try IncrementalFileWriter.syncDirectory(
      from: compiledAssets.resourcesDirectory,
      to: resourcesDestURL,
      excluding: ["_web_assets", "web-manifest.json"]
    )
    try stageWasmWebManifest(
      project: project,
      adaptedPackageDirectories: adaptedPackageDirectories,
      resourcesDestURL: resourcesDestURL
    )
  }

  private func ensureWasmNodeModules(in webAppDir: URL, appDir: URL, quiet: Bool) throws {
    let fm = FileManager.default
    let packageJSONURL = webAppDir.appendingPathComponent("package.json")
    let stampURL = webAppDir.appendingPathComponent(".crossswift-npm-stamp")
    let nodeModulesDir = webAppDir.appendingPathComponent("node_modules")
    let expectedShim = nodeModulesDir.appendingPathComponent("@bjorn3/browser_wasi_shim/dist/index.js")
    let packageJSONText = (try? String(contentsOf: packageJSONURL, encoding: .utf8)) ?? ""

    if let existingStamp = try? String(contentsOf: stampURL, encoding: .utf8),
       existingStamp == packageJSONText,
       fm.fileExists(atPath: nodeModulesDir.path),
       (fm.fileExists(atPath: expectedShim.path)
         || ((try? fm.contentsOfDirectory(atPath: nodeModulesDir.path).isEmpty) == false))
    {
      return
    }

    let home = fm.homeDirectoryForCurrentUser
    #if os(Windows)
      let npmCandidates = ["npm.cmd", "npm"]
    #else
      let npmCandidates = ["npm"]
    #endif
    if let npmURL = ProcessRunner.findExecutable(
      named: npmCandidates,
      extraDirectories: [
        home.appendingPathComponent(".vite-plus/bin"),
        URL(fileURLWithPath: "/opt/homebrew/bin"),
        URL(fileURLWithPath: "/usr/local/bin"),
      ]
    ) {
      if !quiet {
        ProcessRunner.writeStdoutLine("Installing WebAssembly runtime dependencies (npm)...")
      }
      let npmResult = try ProcessRunner.run(
        executable: npmURL,
        arguments: [
          "install",
          "--prefix", webAppDir.path,
          "--ignore-scripts",
          "--omit=dev",
          "--no-audit",
          "--no-fund",
        ],
        workingDirectory: appDir,
        echoOutput: !quiet
      )
      if npmResult.exitCode != 0 {
        throw ProcessRunnerError.commandFailed(
          command: "\(npmURL.path) install --prefix \(webAppDir.path)",
          exitCode: npmResult.exitCode,
          output: npmResult.stdout + "\n" + npmResult.stderr
        )
      }
      try IncrementalFileWriter.writeIfChanged(text: packageJSONText, to: stampURL)
    }
  }

  private func stageWasmWebManifest(
    project: ResolvedXcodeProject,
    adaptedPackageDirectories: [URL],
    resourcesDestURL: URL
  ) throws {
    let fm = FileManager.default
    var images: [String: String] = [:]
    var xcstrings: [String] = []
    var lprojTables: [String: [String: [String: String]]] = [:]
    let webAssetsDir = resourcesDestURL.appendingPathComponent("_web_assets")
    var keptWebAssets = Set<String>()

    func registerLprojDirectory(_ lprojURL: URL, overwriteExisting: Bool) {
      let lang = lprojURL.deletingPathExtension().lastPathComponent
      guard !lang.isEmpty,
            let entries = try? fm.contentsOfDirectory(atPath: lprojURL.path)
      else { return }
      for entry in entries.sorted() where entry.lowercased().hasSuffix(".strings") {
        let tableName = String(entry.dropLast(".strings".count))
        guard !tableName.isEmpty else { continue }
        let fileURL = lprojURL.appendingPathComponent(entry)
        guard let data = try? Data(contentsOf: fileURL),
              let pairs = StringsFileParser.parse(data: data),
              !pairs.isEmpty
        else { continue }
        var table = lprojTables[lang]?[tableName] ?? [:]
        for (k, v) in pairs {
          if overwriteExisting || table[k] == nil {
            table[k] = v
          }
        }
        lprojTables[lang, default: [:]][tableName] = table
      }
    }

    func relativeResourceURL(for url: URL) -> String? {
      let base = resourcesDestURL.standardizedFileURL.path
      let full = url.standardizedFileURL.path
      let prefix = base.hasSuffix("/") ? base : base + "/"
      guard full.hasPrefix(prefix) else { return nil }
      let rel = String(full.dropFirst(prefix.count))
      let encoded = rel.split(separator: "/").map { seg in
        String(seg).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(seg)
      }.joined(separator: "/")
      return "./Resources/" + encoded
    }

    func resolveImagesetFile(in imagesetURL: URL) -> URL? {
      let contentsURL = imagesetURL.appendingPathComponent("Contents.json")
      var candidates: [(url: URL, priority: Int)] = []
      if let data = try? Data(contentsOf: contentsURL),
         let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
         let entries = json["images"] as? [[String: Any]]
      {
        for entry in entries {
          guard let filename = entry["filename"] as? String, !filename.isEmpty else { continue }
          let fileURL = imagesetURL.appendingPathComponent(filename)
          guard fm.fileExists(atPath: fileURL.path) else { continue }
          let ext = fileURL.pathExtension.lowercased()
          let scale = (entry["scale"] as? String) ?? ""
          let priority: Int
          switch ext {
          case "svg": priority = 100
          case "pdf": priority = 90
          case "png", "webp", "jpg", "jpeg":
            if scale == "3x" { priority = 80 }
            else if scale == "2x" { priority = 70 }
            else { priority = 60 }
          default: priority = 10
          }
          candidates.append((fileURL, priority))
        }
      }
      if let best = candidates.max(by: { $0.priority < $1.priority }) {
        return best.url
      }
      if let files = try? fm.contentsOfDirectory(at: imagesetURL, includingPropertiesForKeys: nil) {
        return files.first {
          let ext = $0.pathExtension.lowercased()
          return ext == "svg" || ext == "pdf" || ext == "png" || ext == "webp" || ext == "jpg" || ext == "jpeg"
        }
      }
      return nil
    }

    func scanCatalogs(under root: URL, isInsideResources: Bool) {
      DirectoryWalker.walk(at: root, skipsHiddenFiles: true) { url, _ in
        let name = url.lastPathComponent
        if name == ".build" || name == ".git" || name == "node_modules" {
          return .skipDescendants
        }
        let lower = name.lowercased()
        if isInsideResources && lower.hasSuffix(".xcstrings") {
          if let text = try? String(contentsOf: url, encoding: .utf8) {
            xcstrings.append(text)
          }
          return .descend
        }
        if lower.hasSuffix(".lproj") {
          registerLprojDirectory(url, overwriteExisting: isInsideResources)
          return .skipDescendants
        }
        if lower.hasSuffix(".imageset") {
          let assetName = String(name.dropLast(".imageset".count))
          guard !assetName.isEmpty, images[assetName] == nil else { return .skipDescendants }
          guard let fileURL = resolveImagesetFile(in: url) else { return .skipDescendants }
          let ext = fileURL.pathExtension.lowercased()
          if ext == "pdf" {
            let safeName = ProcessRunner.sanitizedSlug(assetName) + "-" + ProcessRunner.fnv1aHex(assetName) + ".svg"
            let svgURL = webAssetsDir.appendingPathComponent(safeName)
            let stampName = safeName + ".stamp"
            let stampURL = webAssetsDir.appendingPathComponent(stampName)
            let srcStamp = IncrementalFileWriter.fileStamp(for: fileURL).map { "\(fileURL.path)|\($0)" }
            if let srcStamp,
               fm.fileExists(atPath: svgURL.path),
               (try? String(contentsOf: stampURL, encoding: .utf8)) == srcStamp
            {
              keptWebAssets.insert(safeName)
              keptWebAssets.insert(stampName)
              if let rel = relativeResourceURL(for: svgURL) {
                images[assetName] = rel
              }
            } else if let vector = PDFVectorParser.parse(filePath: fileURL.path) {
              try? fm.createDirectory(at: webAssetsDir, withIntermediateDirectories: true)
              keptWebAssets.insert(safeName)
              keptWebAssets.insert(stampName)
              _ = try? IncrementalFileWriter.writeIfChanged(text: vector.toSVG(), to: svgURL)
              if let srcStamp {
                _ = try? IncrementalFileWriter.writeIfChanged(text: srcStamp, to: stampURL)
              }
              if let rel = relativeResourceURL(for: svgURL) {
                images[assetName] = rel
              }
            }
          } else if isInsideResources, let rel = relativeResourceURL(for: fileURL) {
            images[assetName] = rel
          } else {
            try? fm.createDirectory(at: webAssetsDir, withIntermediateDirectories: true)
            let safeName = ProcessRunner.sanitizedSlug(assetName) + "-" + ProcessRunner.fnv1aHex(assetName) + "." + ext
            let dstURL = webAssetsDir.appendingPathComponent(safeName)
            keptWebAssets.insert(safeName)
            if (try? IncrementalFileWriter.copyFileIfChanged(from: fileURL, to: dstURL)) != nil,
               let rel = relativeResourceURL(for: dstURL)
            {
              images[assetName] = rel
            }
          }
          return .skipDescendants
        }
        return .descend
      }
    }

    scanCatalogs(under: resourcesDestURL, isInsideResources: true)
    for adaptedDir in adaptedPackageDirectories {
      scanCatalogs(under: adaptedDir, isInsideResources: false)
    }
    for localPkg in project.localPackages {
      scanCatalogs(under: localPkg.path, isInsideResources: false)
    }

    if fm.fileExists(atPath: webAssetsDir.path) {
      IncrementalFileWriter.pruneStaleEntries(under: webAssetsDir, keeping: keptWebAssets)
    }

    var payload: [String: Any] = [
      "images": images,
      "xcstrings": xcstrings,
    ]
    if !lprojTables.isEmpty {
      payload["lproj"] = lprojTables
    }
    let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    let manifestURL = resourcesDestURL.appendingPathComponent("web-manifest.json")
    try IncrementalFileWriter.writeIfChanged(data: jsonData, to: manifestURL)
  }
}
