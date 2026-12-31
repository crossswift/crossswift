import Foundation

/// Optional compression applied to the staged WebAssembly binary.
public enum WasmCompression: String, CaseIterable, Codable, Hashable, Sendable {
  case none
  case gzip
  case zstd

  public init?(cliValue: String) {
    switch cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "none", "off", "false", "0":
      self = .none
    case "gzip", "gz":
      self = .gzip
    case "zstd", "zst":
      self = .zstd
    default:
      return nil
    }
  }

  public var fileExtension: String? {
    switch self {
    case .none: return nil
    case .gzip: return "gz"
    case .zstd: return "zst"
    }
  }
}

/// Summary of the self-contained WebAssembly bundle produced under `app/`.
public struct WasmBundleResult: Sendable, Equatable {
  public let wasmModuleRelativePath: String
  public let wasmModuleURL: URL
  public let compression: WasmCompression
  public let contentHash: String?
  public let hasFzstdModule: Bool

  public init(
    wasmModuleRelativePath: String,
    wasmModuleURL: URL,
    compression: WasmCompression,
    contentHash: String?,
    hasFzstdModule: Bool
  ) {
    self.wasmModuleRelativePath = wasmModuleRelativePath
    self.wasmModuleURL = wasmModuleURL
    self.compression = compression
    self.contentHash = contentHash
    self.hasFzstdModule = hasFzstdModule
  }
}

/// Packages PackageToJS outputs into a self-contained static web bundle with
/// relative ES module imports, zero `node_modules` residue, and optional
/// content-hashed `.wasm.gz` / `.wasm.zst` compression.
public enum WasmBundler {
  public static let fzstdPackageVersion = "0.1.1"

  private static let bareWasiShimRegex = try? NSRegularExpression(
    pattern: #"(['"])@bjorn3/browser_wasi_shim(?:/(?:dist/)?([^'"]+))?\1"#
  )

  /// Resolves the effective Wasm compression mode from CLI flags, project build settings,
  /// or environment variables.
  public static func resolveCompression(
    options: XcodeBuildOptions,
    project: ResolvedXcodeProject
  ) throws -> WasmCompression {
    if let explicit = options.wasmCompression {
      return explicit
    }
    let rawSetting = project.mainTarget.buildSettings["CROSS_SWIFTUI_WASM_COMPRESS"]
      ?? project.mainTarget.buildSettings["CROSS_SWIFT_WASM_COMPRESS"]
      ?? ProcessRunner.environmentValue("CROSS_SWIFTUI_WASM_COMPRESS")
    guard let rawSetting else {
      return .none
    }
    let trimmed = rawSetting.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return .none
    }
    guard let parsed = WasmCompression(cliValue: trimmed) else {
      throw XcodeBuildDriverError.invalidArguments(
        "Unsupported Wasm compression '\(trimmed)' (expected none, gzip, or zstd)."
      )
    }
    return parsed
  }

  /// Stages PackageToJS outputs into `webAppDir` as a self-contained static ES module
  /// bundle without bare npm specifiers or `node_modules` inside the output directory.
  @discardableResult
  public static func stageSelfContainedWasmApp(
    wasmPackageDirectory: URL,
    webAppDirectory: URL,
    npmCacheDirectory: URL,
    executableName: String,
    projectRootURL: URL,
    crossSwiftRoot: URL,
    windowHostDirectory: URL?,
    configuration: BuildConfiguration,
    compression: WasmCompression = .none,
    quiet: Bool = false
  ) throws -> WasmBundleResult {
    let fm = FileManager.default
    try fm.createDirectory(at: webAppDirectory, withIntermediateDirectories: true)

    let hostFiles = windowHostDirectory.map { SwiftPMBackend.webHostFiles(in: $0) } ?? []
    let existingCompressed = existingCompressedWasmFilenames(
      in: webAppDirectory,
      executableName: executableName
    )

    var excludedFromSync: Set<String> = [
      "node_modules",
      "package.json",
      "package-lock.json",
      ".crossswift-npm-stamp",
      "wasi-shim",
      "fzstd.mjs",
      "fzstd.LICENSE",
    ]
    excludedFromSync.formUnion(hostFiles)
    excludedFromSync.formUnion(existingCompressed)

    try IncrementalFileWriter.syncDirectory(
      from: wasmPackageDirectory,
      to: webAppDirectory,
      excluding: excludedFromSync
    )

    // Remove any private npm artifacts left behind by earlier builds.
    for artifact in ["node_modules", "package.json", "package-lock.json", ".crossswift-npm-stamp"] {
      let leftover = webAppDirectory.appendingPathComponent(artifact)
      if fm.fileExists(atPath: leftover.path) {
        try? fm.removeItem(at: leftover)
      }
    }

    if let hostDir = windowHostDirectory {
      for name in hostFiles {
        try IncrementalFileWriter.copyFileIfChanged(
          from: hostDir.appendingPathComponent(name),
          to: webAppDirectory.appendingPathComponent(name)
        )
      }
    }

    // 1. Vendor @bjorn3/browser_wasi_shim/dist into app/wasi-shim/ as relative ES modules.
    let shimPackageDir = try resolveWasiShimPackageDirectory(
      wasmPackageDirectory: wasmPackageDirectory,
      npmCacheDirectory: npmCacheDirectory,
      quiet: quiet
    )
    try bundleWasiShim(from: shimPackageDir, into: webAppDirectory.appendingPathComponent("wasi-shim"))

    // 2. Rewrite bare @bjorn3/browser_wasi_shim specifiers in all staged JS modules.
    try rewriteBareWasiShimImports(in: webAppDirectory)

    // 3. Optimize Release Wasm binary before optional compression.
    let stagedWasmURL = webAppDirectory.appendingPathComponent("\(executableName).wasm")
    if configuration == .release && fm.fileExists(atPath: stagedWasmURL.path) {
      optimizeReleaseWasmIfPossible(wasmURL: stagedWasmURL, quiet: quiet)
    }

    // 4. Optional Wasm compression with content-hashed filenames and instantiate.js update.
    switch compression {
    case .none:
      removeCompressedWasmArtifacts(in: webAppDirectory, executableName: executableName, keeping: nil)
      removeFzstdArtifacts(in: webAppDirectory)
      return WasmBundleResult(
        wasmModuleRelativePath: "\(executableName).wasm",
        wasmModuleURL: stagedWasmURL,
        compression: .none,
        contentHash: nil,
        hasFzstdModule: false
      )

    case .gzip, .zstd:
      guard fm.fileExists(atPath: stagedWasmURL.path) else {
        throw BuildBackendError.binaryMissing(stagedWasmURL.path)
      }

      let compressedData: Data
      let hasFzstd: Bool
      if compression == .zstd {
        compressedData = try compressWithZstd(wasmURL: stagedWasmURL, quiet: quiet)
        try bundleFzstdModule(
          wasmPackageDirectory: wasmPackageDirectory,
          projectRootURL: projectRootURL,
          crossSwiftRoot: crossSwiftRoot,
          npmCacheDirectory: npmCacheDirectory,
          into: webAppDirectory,
          quiet: quiet
        )
        hasFzstd = true
      } else {
        compressedData = try compressWithGzip(wasmURL: stagedWasmURL, quiet: quiet)
        removeFzstdArtifacts(in: webAppDirectory)
        hasFzstd = false
      }

      let fullDigest = sha256Hex(of: compressedData)
      let shortHash = String(fullDigest.prefix(16))
      let ext = compression.fileExtension ?? "gz"
      let hashedFilename = "\(executableName).\(shortHash).wasm.\(ext)"
      let hashedURL = webAppDirectory.appendingPathComponent(hashedFilename)

      try IncrementalFileWriter.writeIfChanged(data: compressedData, to: hashedURL)
      try? fm.removeItem(at: stagedWasmURL)
      removeCompressedWasmArtifacts(
        in: webAppDirectory,
        executableName: executableName,
        keeping: hashedFilename
      )

      try rewriteWasmModuleReferences(
        in: webAppDirectory,
        executableName: executableName,
        newModuleRelativePath: hashedFilename
      )

      return WasmBundleResult(
        wasmModuleRelativePath: hashedFilename,
        wasmModuleURL: hashedURL,
        compression: compression,
        contentHash: shortHash,
        hasFzstdModule: hasFzstd
      )
    }
  }

  /// Rewrites all bare `@bjorn3/browser_wasi_shim` specifiers in `.js` / `.mjs` files
  /// under `webAppDirectory` (skipping `wasi-shim/`) to relative ES module paths.
  public static func rewriteBareWasiShimImports(in webAppDirectory: URL) throws {
    guard let regex = bareWasiShimRegex else { return }
    let rootURL = webAppDirectory.standardizedFileURL
    let wasiShimDir = rootURL.appendingPathComponent("wasi-shim").standardizedFileURL

    var jsFiles: [URL] = []
    DirectoryWalker.walk(at: rootURL, skipsHiddenFiles: true) { url, isDir in
      if isDir {
        let name = url.lastPathComponent
        if name == "wasi-shim" || name == "node_modules" {
          return .skipDescendants
        }
        return .descend
      }
      let ext = url.pathExtension.lowercased()
      if ext == "js" || ext == "mjs" {
        jsFiles.append(url.standardizedFileURL)
      }
      return .descend
    }

    for fileURL in jsFiles {
      guard let content = try? String(contentsOf: fileURL, encoding: .utf8),
            content.contains("@bjorn3/browser_wasi_shim")
      else {
        continue
      }

      let baseDir = fileURL.deletingLastPathComponent().standardizedFileURL
      let relativeShimDir = relativePOSIXPath(from: baseDir, to: wasiShimDir)
      let ns = content as NSString
      let matches = regex.matches(in: content, range: NSRange(location: 0, length: ns.length))
      guard !matches.isEmpty else { continue }

      var updated = content
      for match in matches.reversed() {
        guard let fullRange = Range(match.range, in: updated),
              let quoteRange = Range(match.range(at: 1), in: content)
        else {
          continue
        }
        let quote = String(content[quoteRange])
        var targetFile = "index.js"
        if match.numberOfRanges >= 3,
           match.range(at: 2).location != NSNotFound,
           let subRange = Range(match.range(at: 2), in: content)
        {
          let subpath = String(content[subRange])
          if !subpath.isEmpty {
            targetFile = subpath.hasSuffix(".js") || subpath.hasSuffix(".mjs")
              ? subpath
              : "\(subpath).js"
          }
        }
        let relativeImport = "\(relativeShimDir)/\(targetFile)"
        updated.replaceSubrange(fullRange, with: "\(quote)\(relativeImport)\(quote)")
      }

      if updated != content {
        try IncrementalFileWriter.writeIfChanged(text: updated, to: fileURL)
      }
    }
  }

  /// Rewrites quoted references to `<executableName>.wasm` inside `instantiate.js`
  /// (and `index.js` if present) so `MODULE_PATH` points to the hashed compressed asset.
  public static func rewriteWasmModuleReferences(
    in webAppDirectory: URL,
    executableName: String,
    newModuleRelativePath: String
  ) throws {
    let fm = FileManager.default
    let candidates = [
      webAppDirectory.appendingPathComponent("instantiate.js"),
      webAppDirectory.appendingPathComponent("index.js"),
    ]
    let escapedName = NSRegularExpression.escapedPattern(for: executableName)
    guard let regex = try? NSRegularExpression(
      pattern: #"(['"])(\./)?"# + escapedName + #"\.wasm\1"#
    ) else {
      return
    }

    for fileURL in candidates where fm.fileExists(atPath: fileURL.path) {
      let content = try String(contentsOf: fileURL, encoding: .utf8)
      let ns = content as NSString
      let matches = regex.matches(in: content, range: NSRange(location: 0, length: ns.length))
      guard !matches.isEmpty else { continue }
      var updated = content
      for match in matches.reversed() {
        guard let fullRange = Range(match.range, in: updated),
              let quoteRange = Range(match.range(at: 1), in: content)
        else {
          continue
        }
        let quote = String(content[quoteRange])
        let prefix: String
        if match.numberOfRanges >= 3,
           match.range(at: 2).location != NSNotFound,
           let prefixRange = Range(match.range(at: 2), in: content)
        {
          prefix = String(content[prefixRange])
        } else {
          prefix = ""
        }
        updated.replaceSubrange(fullRange, with: "\(quote)\(prefix)\(newModuleRelativePath)\(quote)")
      }
      if updated != content {
        try IncrementalFileWriter.writeIfChanged(text: updated, to: fileURL)
      }
    }
  }

  /// Computes a lowercase hexadecimal SHA-256 digest without platform-specific crypto frameworks.
  public static func sha256Hex(of data: Data) -> String {
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  // MARK: - Private helpers

  private static func resolveWasiShimPackageDirectory(
    wasmPackageDirectory: URL,
    npmCacheDirectory: URL,
    quiet: Bool
  ) throws -> URL {
    let fm = FileManager.default
    let preinstalled = wasmPackageDirectory
      .appendingPathComponent("node_modules/@bjorn3/browser_wasi_shim")
    if fm.fileExists(atPath: preinstalled.appendingPathComponent("dist/index.js").path) {
      return preinstalled
    }

    let sourcePackageJSON = wasmPackageDirectory.appendingPathComponent("package.json")
    try fm.createDirectory(at: npmCacheDirectory, withIntermediateDirectories: true)
    let cachePackageJSON = npmCacheDirectory.appendingPathComponent("package.json")
    let stampURL = npmCacheDirectory.appendingPathComponent(".crossswift-npm-stamp")
    let cachedShim = npmCacheDirectory.appendingPathComponent("node_modules/@bjorn3/browser_wasi_shim")
    let cachedShimEntry = cachedShim.appendingPathComponent("dist/index.js")

    let packageJSONText: String
    if fm.fileExists(atPath: sourcePackageJSON.path),
       let text = try? String(contentsOf: sourcePackageJSON, encoding: .utf8),
       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      packageJSONText = text
    } else {
      packageJSONText = """
      {
        "private": true,
        "dependencies": {
          "@bjorn3/browser_wasi_shim": "^0.4.2"
        }
      }
      """
    }

    try IncrementalFileWriter.writeIfChanged(text: packageJSONText, to: cachePackageJSON)

    if let existingStamp = try? String(contentsOf: stampURL, encoding: .utf8),
       existingStamp == packageJSONText,
       fm.fileExists(atPath: cachedShimEntry.path)
    {
      return cachedShim
    }

    guard let npmURL = findNPMExecutable() else {
      throw BuildBackendError.toolMissing(
        "Could not locate 'npm' to install @bjorn3/browser_wasi_shim for WebAssembly bundling."
      )
    }

    if !quiet {
      ProcessRunner.writeStdoutLine("Installing WebAssembly runtime dependencies (npm cache)...")
    }
    let npmResult = try ProcessRunner.run(
      executable: npmURL,
      arguments: [
        "install",
        "--prefix", npmCacheDirectory.path,
        "--ignore-scripts",
        "--omit=dev",
        "--no-audit",
        "--no-fund",
      ],
      workingDirectory: npmCacheDirectory,
      echoOutput: !quiet
    )
    if npmResult.exitCode != 0 {
      throw ProcessRunnerError.commandFailed(
        command: "\(npmURL.path) install --prefix \(npmCacheDirectory.path)",
        exitCode: npmResult.exitCode,
        output: npmResult.stdout + "\n" + npmResult.stderr
      )
    }
    guard fm.fileExists(atPath: cachedShimEntry.path) else {
      throw BuildBackendError.binaryMissing(cachedShimEntry.path)
    }
    try IncrementalFileWriter.writeIfChanged(text: packageJSONText, to: stampURL)
    return cachedShim
  }

  private static func bundleWasiShim(from shimPackageDir: URL, into destinationDir: URL) throws {
    let fm = FileManager.default
    let distDir = shimPackageDir.appendingPathComponent("dist")
    guard fm.fileExists(atPath: distDir.appendingPathComponent("index.js").path) else {
      throw BuildBackendError.binaryMissing(distDir.appendingPathComponent("index.js").path)
    }
    try fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)

    var keptRelativePaths = Set<String>()
    let distBase = distDir.standardizedFileURL.path
    let distPrefix = distBase.hasSuffix("/") ? distBase : distBase + "/"

    var filesToCopy: [(src: URL, rel: String)] = []
    DirectoryWalker.walk(at: distDir, skipsHiddenFiles: true) { url, isDir in
      guard !isDir else { return .descend }
      let name = url.lastPathComponent
      if shouldSkipDevArtifact(named: name) {
        return .descend
      }
      let std = url.standardizedFileURL.path
      guard std.hasPrefix(distPrefix) else { return .descend }
      let rel = String(std.dropFirst(distPrefix.count))
      filesToCopy.append((url, rel))
      return .descend
    }

    for entry in filesToCopy {
      keptRelativePaths.insert(entry.rel)
      try IncrementalFileWriter.copyFileIfChanged(
        from: entry.src,
        to: destinationDir.appendingPathComponent(entry.rel)
      )
    }

    if let topLevel = try? fm.contentsOfDirectory(atPath: shimPackageDir.path) {
      for name in topLevel.sorted() where name.uppercased().hasPrefix("LICENSE") {
        let src = shimPackageDir.appendingPathComponent(name)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: src.path, isDirectory: &isDir), !isDir.boolValue {
          keptRelativePaths.insert(name)
          try IncrementalFileWriter.copyFileIfChanged(
            from: src,
            to: destinationDir.appendingPathComponent(name)
          )
        }
      }
    }

    IncrementalFileWriter.pruneStaleEntries(under: destinationDir, keeping: keptRelativePaths)
  }

  private static func shouldSkipDevArtifact(named name: String) -> Bool {
    name.hasSuffix(".tsbuildinfo")
      || name.hasSuffix(".d.ts")
      || name.hasSuffix(".map")
      || name == "tsconfig.json"
  }

  private static func bundleFzstdModule(
    wasmPackageDirectory: URL,
    projectRootURL: URL,
    crossSwiftRoot: URL,
    npmCacheDirectory: URL,
    into webAppDirectory: URL,
    quiet: Bool
  ) throws {
    let fm = FileManager.default
    let (moduleURL, licenseURL) = try resolveFzstdFiles(
      wasmPackageDirectory: wasmPackageDirectory,
      projectRootURL: projectRootURL,
      crossSwiftRoot: crossSwiftRoot,
      npmCacheDirectory: npmCacheDirectory,
      quiet: quiet
    )
    try IncrementalFileWriter.copyFileIfChanged(
      from: moduleURL,
      to: webAppDirectory.appendingPathComponent("fzstd.mjs")
    )
    if let licenseURL, fm.fileExists(atPath: licenseURL.path) {
      try IncrementalFileWriter.copyFileIfChanged(
        from: licenseURL,
        to: webAppDirectory.appendingPathComponent("fzstd.LICENSE")
      )
    }
  }

  private static func resolveFzstdFiles(
    wasmPackageDirectory: URL,
    projectRootURL: URL,
    crossSwiftRoot: URL,
    npmCacheDirectory: URL,
    quiet: Bool
  ) throws -> (module: URL, license: URL?) {
    let fm = FileManager.default

    func checkPackageDir(_ pkgDir: URL) -> (URL, URL?)? {
      let mod = pkgDir.appendingPathComponent("esm/index.mjs")
      guard fm.fileExists(atPath: mod.path) else { return nil }
      let lic = pkgDir.appendingPathComponent("LICENSE")
      return (mod, fm.fileExists(atPath: lic.path) ? lic : nil)
    }

    if let envPath = ProcessRunner.environmentValue("CROSS_SWIFTUI_FZSTD_PATH"), !envPath.isEmpty {
      let url = URL(fileURLWithPath: envPath)
      if fm.fileExists(atPath: url.path) {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
          if let found = checkPackageDir(url) { return found }
        } else {
          let lic = url.deletingLastPathComponent().appendingPathComponent("fzstd.LICENSE")
          return (url, fm.fileExists(atPath: lic.path) ? lic : nil)
        }
      }
    }

    let preBundled = wasmPackageDirectory.appendingPathComponent("fzstd.mjs")
    if fm.fileExists(atPath: preBundled.path) {
      let lic = wasmPackageDirectory.appendingPathComponent("fzstd.LICENSE")
      return (preBundled, fm.fileExists(atPath: lic.path) ? lic : nil)
    }

    if let found = checkPackageDir(wasmPackageDirectory.appendingPathComponent("node_modules/fzstd")) {
      return found
    }

    var cursor = projectRootURL.standardizedFileURL
    for _ in 0..<5 {
      if let found = checkPackageDir(cursor.appendingPathComponent("node_modules/fzstd")) {
        return found
      }
      let parent = cursor.deletingLastPathComponent()
      if parent.path == cursor.path { break }
      cursor = parent
    }

    let repoBundled = crossSwiftRoot.appendingPathComponent("Web/fzstd.mjs")
    if fm.fileExists(atPath: repoBundled.path) {
      let lic = crossSwiftRoot.appendingPathComponent("Web/fzstd.LICENSE")
      return (repoBundled, fm.fileExists(atPath: lic.path) ? lic : nil)
    }

    let fzstdCacheDir = npmCacheDirectory.appendingPathComponent("fzstd-cache")
    let cachedPkgDir = fzstdCacheDir.appendingPathComponent("node_modules/fzstd")
    if let found = checkPackageDir(cachedPkgDir) {
      return found
    }

    guard let npmURL = findNPMExecutable() else {
      throw BuildBackendError.toolMissing(
        "Could not locate 'npm' (or an existing fzstd.mjs) to bundle the zstd browser decoder for --compress zstd."
      )
    }

    try fm.createDirectory(at: fzstdCacheDir, withIntermediateDirectories: true)
    let fzstdPkgJSON = """
    {
      "private": true,
      "dependencies": {
        "fzstd": "\(fzstdPackageVersion)"
      }
    }
    """
    try IncrementalFileWriter.writeIfChanged(
      text: fzstdPkgJSON,
      to: fzstdCacheDir.appendingPathComponent("package.json")
    )

    if !quiet {
      ProcessRunner.writeStdoutLine("Installing fzstd decoder for --compress zstd (npm cache)...")
    }
    let res = try ProcessRunner.run(
      executable: npmURL,
      arguments: [
        "install",
        "--prefix", fzstdCacheDir.path,
        "--ignore-scripts",
        "--omit=dev",
        "--no-audit",
        "--no-fund",
      ],
      workingDirectory: fzstdCacheDir,
      echoOutput: !quiet
    )
    if res.exitCode != 0 {
      throw ProcessRunnerError.commandFailed(
        command: "\(npmURL.path) install --prefix \(fzstdCacheDir.path) fzstd",
        exitCode: res.exitCode,
        output: res.stdout + "\n" + res.stderr
      )
    }
    guard let found = checkPackageDir(cachedPkgDir) else {
      throw BuildBackendError.binaryMissing(cachedPkgDir.appendingPathComponent("esm/index.mjs").path)
    }
    return found
  }

  private static func compressWithGzip(wasmURL: URL, quiet: Bool) throws -> Data {
    let extraDirs = [
      URL(fileURLWithPath: "/usr/bin"),
      URL(fileURLWithPath: "/opt/homebrew/bin"),
      URL(fileURLWithPath: "/usr/local/bin"),
    ]
    guard let gzipExe = ProcessRunner.findExecutable(named: ["gzip"], extraDirectories: extraDirs) else {
      throw BuildBackendError.toolMissing("Could not locate 'gzip' executable required for --compress gzip.")
    }

    let fm = FileManager.default
    let tmpDir = fm.temporaryDirectory.appendingPathComponent("crossswift-gzip-\(UUID().uuidString)")
    try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmpDir) }

    let tmpInput = tmpDir.appendingPathComponent(wasmURL.lastPathComponent)
    try fm.copyItem(at: wasmURL, to: tmpInput)

    if !quiet {
      ProcessRunner.writeStdoutLine("Compressing \(wasmURL.lastPathComponent) with gzip -9...")
    }
    try ProcessRunner.runChecked(
      executable: gzipExe,
      arguments: ["-n", "-9", "-f", tmpInput.path],
      commandDescription: "\(gzipExe.path) -n -9 -f \(tmpInput.path)"
    )

    let tmpGz = tmpDir.appendingPathComponent(wasmURL.lastPathComponent + ".gz")
    guard fm.fileExists(atPath: tmpGz.path) else {
      throw BuildBackendError.binaryMissing(tmpGz.path)
    }
    return try Data(contentsOf: tmpGz)
  }

  private static func compressWithZstd(wasmURL: URL, quiet: Bool) throws -> Data {
    let extraDirs = [
      URL(fileURLWithPath: "/opt/homebrew/bin"),
      URL(fileURLWithPath: "/usr/local/bin"),
      URL(fileURLWithPath: "/usr/bin"),
    ]
    guard let zstdExe = ProcessRunner.findExecutable(named: ["zstd"], extraDirectories: extraDirs) else {
      throw BuildBackendError.toolMissing("Could not locate 'zstd' executable required for --compress zstd.")
    }

    let fm = FileManager.default
    let tmpDir = fm.temporaryDirectory.appendingPathComponent("crossswift-zstd-\(UUID().uuidString)")
    try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmpDir) }

    let tmpOut = tmpDir.appendingPathComponent(wasmURL.lastPathComponent + ".zst")
    if !quiet {
      ProcessRunner.writeStdoutLine("Compressing \(wasmURL.lastPathComponent) with zstd -19...")
    }
    // Cap sliding window at 2 MiB (wlog=21) so streaming decode stays low-memory in browsers.
    try ProcessRunner.runChecked(
      executable: zstdExe,
      arguments: ["-q", "-19", "--zstd=wlog=21", "-f", "-o", tmpOut.path, wasmURL.path],
      commandDescription: "\(zstdExe.path) -q -19 --zstd=wlog=21 -f -o \(tmpOut.path) \(wasmURL.path)"
    )
    guard fm.fileExists(atPath: tmpOut.path) else {
      throw BuildBackendError.binaryMissing(tmpOut.path)
    }
    return try Data(contentsOf: tmpOut)
  }

  private static func existingCompressedWasmFilenames(
    in directory: URL,
    executableName: String
  ) -> Set<String> {
    let fm = FileManager.default
    let entries = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
    let prefix = "\(executableName)."
    return Set(entries.filter { name in
      name.hasPrefix(prefix) && (name.hasSuffix(".wasm.gz") || name.hasSuffix(".wasm.zst"))
    })
  }

  private static func removeCompressedWasmArtifacts(
    in directory: URL,
    executableName: String,
    keeping keptFilename: String?
  ) {
    let fm = FileManager.default
    for name in existingCompressedWasmFilenames(in: directory, executableName: executableName) {
      if name == keptFilename { continue }
      try? fm.removeItem(at: directory.appendingPathComponent(name))
    }
  }

  private static func removeFzstdArtifacts(in directory: URL) {
    let fm = FileManager.default
    for name in ["fzstd.mjs", "fzstd.LICENSE"] {
      let url = directory.appendingPathComponent(name)
      if fm.fileExists(atPath: url.path) {
        try? fm.removeItem(at: url)
      }
    }
  }

  private static func optimizeReleaseWasmIfPossible(wasmURL: URL, quiet: Bool) {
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

  private static func findNPMExecutable() -> URL? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    #if os(Windows)
      let npmCandidates = ["npm.cmd", "npm"]
    #else
      let npmCandidates = ["npm"]
    #endif
    return ProcessRunner.findExecutable(
      named: npmCandidates,
      extraDirectories: [
        home.appendingPathComponent(".vite-plus/bin"),
        URL(fileURLWithPath: "/opt/homebrew/bin"),
        URL(fileURLWithPath: "/usr/local/bin"),
      ]
    )
  }

  private static func relativePOSIXPath(from baseDirectory: URL, to targetURL: URL) -> String {
    let fromParts = baseDirectory.standardizedFileURL.path
      .replacingOccurrences(of: "\\", with: "/")
      .split(separator: "/")
      .map(String.init)
    let toParts = targetURL.standardizedFileURL.path
      .replacingOccurrences(of: "\\", with: "/")
      .split(separator: "/")
      .map(String.init)

    var common = 0
    while common < fromParts.count && common < toParts.count && fromParts[common] == toParts[common] {
      common += 1
    }

    let upCount = fromParts.count - common
    let downParts = toParts[common...]
    if upCount == 0 {
      return "./" + downParts.joined(separator: "/")
    }
    let ups = Array(repeating: "..", count: upCount)
    return (ups + downParts).joined(separator: "/")
  }

  // MARK: - Portable SHA-256 (FIPS 180-4)

  private enum SHA256 {
    private static let k: [UInt32] = [
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hash(data: Data) -> [UInt8] {
      var h: [UInt32] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
      ]

      var bytes = [UInt8](data)
      let bitLength = UInt64(bytes.count) &* 8
      bytes.append(0x80)
      while bytes.count % 64 != 56 {
        bytes.append(0x00)
      }
      for shift in stride(from: 56, through: 0, by: -8) {
        bytes.append(UInt8(truncatingIfNeeded: bitLength >> shift))
      }

      var w = [UInt32](repeating: 0, count: 64)
      var offset = 0
      while offset < bytes.count {
        for i in 0..<16 {
          let j = offset + i * 4
          w[i] = (UInt32(bytes[j]) << 24)
            | (UInt32(bytes[j + 1]) << 16)
            | (UInt32(bytes[j + 2]) << 8)
            | UInt32(bytes[j + 3])
        }
        for i in 16..<64 {
          let s0 = rotateRight(w[i - 15], by: 7) ^ rotateRight(w[i - 15], by: 18) ^ (w[i - 15] >> 3)
          let s1 = rotateRight(w[i - 2], by: 17) ^ rotateRight(w[i - 2], by: 19) ^ (w[i - 2] >> 10)
          w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }

        var a = h[0], b = h[1], c = h[2], d = h[3]
        var e = h[4], f = h[5], g = h[6], hh = h[7]

        for i in 0..<64 {
          let s1 = rotateRight(e, by: 6) ^ rotateRight(e, by: 11) ^ rotateRight(e, by: 25)
          let ch = (e & f) ^ ((~e) & g)
          let temp1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
          let s0 = rotateRight(a, by: 2) ^ rotateRight(a, by: 13) ^ rotateRight(a, by: 22)
          let maj = (a & b) ^ (a & c) ^ (b & c)
          let temp2 = s0 &+ maj

          hh = g
          g = f
          f = e
          e = d &+ temp1
          d = c
          c = b
          b = a
          a = temp1 &+ temp2
        }

        h[0] = h[0] &+ a
        h[1] = h[1] &+ b
        h[2] = h[2] &+ c
        h[3] = h[3] &+ d
        h[4] = h[4] &+ e
        h[5] = h[5] &+ f
        h[6] = h[6] &+ g
        h[7] = h[7] &+ hh
        offset += 64
      }

      var out: [UInt8] = []
      out.reserveCapacity(32)
      for word in h {
        out.append(UInt8(truncatingIfNeeded: word >> 24))
        out.append(UInt8(truncatingIfNeeded: word >> 16))
        out.append(UInt8(truncatingIfNeeded: word >> 8))
        out.append(UInt8(truncatingIfNeeded: word))
      }
      return out
    }

    @inline(__always)
    private static func rotateRight(_ value: UInt32, by count: UInt32) -> UInt32 {
      (value >> count) | (value << (32 - count))
    }
  }
}
