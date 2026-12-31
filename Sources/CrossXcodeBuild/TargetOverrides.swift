import Foundation

/// Declarative per-destination override rule loaded from a JSON manifest
/// (e.g. `crossswift.overrides.json`).
public struct DestinationOverrideRule: Codable, Equatable, Sendable {
  /// Maps a SwiftPM package name, directory slug, or product name to a local package path.
  public var packagePaths: [String: String]
  /// Source paths or glob patterns (relative to project root or filename/suffix) to exclude.
  public var excludeSources: [String]
  /// Additional Swift/C source files or directories to include for this destination.
  public var includeSources: [String]
  /// Replacement `@main` Swift source file. Existing `@main` files in the target are excluded.
  public var entryFile: String?
  /// Product names to exclude for this destination.
  public var excludeProducts: [String]
  /// Destination-scoped build settings merged before variable expansion.
  public var buildSettings: [String: String]
  /// Optional target name to scope source/entry overrides (defaults to main target for entry/include).
  public var target: String?

  public init(
    packagePaths: [String: String] = [:],
    excludeSources: [String] = [],
    includeSources: [String] = [],
    entryFile: String? = nil,
    excludeProducts: [String] = [],
    buildSettings: [String: String] = [:],
    target: String? = nil
  ) {
    self.packagePaths = packagePaths
    self.excludeSources = excludeSources
    self.includeSources = includeSources
    self.entryFile = entryFile
    self.excludeProducts = excludeProducts
    self.buildSettings = buildSettings
    self.target = target
  }

  private enum CodingKeys: String, CodingKey {
    case packagePaths
    case excludeSources
    case includeSources
    case entryFile
    case excludeProducts
    case buildSettings
    case target
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.packagePaths = try container.decodeIfPresent([String: String].self, forKey: .packagePaths) ?? [:]
    self.excludeSources = try container.decodeIfPresent([String].self, forKey: .excludeSources) ?? []
    self.includeSources = try container.decodeIfPresent([String].self, forKey: .includeSources) ?? []
    self.entryFile = try container.decodeIfPresent(String.self, forKey: .entryFile)
    self.excludeProducts = try container.decodeIfPresent([String].self, forKey: .excludeProducts) ?? []
    self.buildSettings = try container.decodeIfPresent([String: String].self, forKey: .buildSettings) ?? [:]
    self.target = try container.decodeIfPresent(String.self, forKey: .target)
  }
}

/// Root JSON manifest mapping destinations (`wasm`, `windows`, `linux`, `harmonyos`, `android`, `*`)
/// to declarative `DestinationOverrideRule` entries.
public struct ProjectOverrideManifest: Codable, Equatable, Sendable {
  public var destinations: [String: DestinationOverrideRule]

  public init(destinations: [String: DestinationOverrideRule] = [:]) {
    self.destinations = destinations
  }

  private enum CodingKeys: String, CodingKey {
    case destinations
  }

  public init(from decoder: Decoder) throws {
    if let container = try? decoder.container(keyedBy: CodingKeys.self),
       container.contains(.destinations)
    {
      self.destinations = try container.decode([String: DestinationOverrideRule].self, forKey: .destinations)
    } else {
      let single = try decoder.singleValueContainer()
      self.destinations = try single.decode([String: DestinationOverrideRule].self)
    }
  }

  public func matchingRules(for platform: TargetPlatform?) -> [DestinationOverrideRule] {
    var rules: [DestinationOverrideRule] = []
    let lowerByKey = Dictionary(
      destinations.map { ($0.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), $0.value) },
      uniquingKeysWith: { _, latest in latest }
    )
    for wildcard in ["*", "default"] {
      if let rule = lowerByKey[wildcard] {
        rules.append(rule)
      }
    }
    guard let platform else { return rules }
    for alias in Self.aliases(for: platform) {
      if let rule = lowerByKey[alias] {
        rules.append(rule)
      }
    }
    return rules
  }

  public static func aliases(for platform: TargetPlatform) -> [String] {
    switch platform {
    case .wasm:
      return ["wasm", "wasi", "web"]
    case .windows:
      return ["windows", "win32"]
    case .linux:
      return ["linux"]
    case .harmonyos:
      return ["harmonyos", "harmony", "ohos"]
    case .android:
      return ["android"]
    }
  }
}

/// Concrete, path-resolved destination overrides ready to apply to a loaded Xcode project.
public struct ResolvedDestinationOverrides: Equatable, Sendable {
  public var packagePaths: [String: URL]
  public var excludeSources: [String]
  public var includeSources: [URL]
  public var entryFile: URL?
  public var excludeProducts: [String]
  public var buildSettings: [String: String]
  public var targetName: String?
  public var manifestURL: URL?

  public init(
    packagePaths: [String: URL] = [:],
    excludeSources: [String] = [],
    includeSources: [URL] = [],
    entryFile: URL? = nil,
    excludeProducts: [String] = [],
    buildSettings: [String: String] = [:],
    targetName: String? = nil,
    manifestURL: URL? = nil
  ) {
    self.packagePaths = packagePaths
    self.excludeSources = excludeSources
    self.includeSources = includeSources
    self.entryFile = entryFile
    self.excludeProducts = excludeProducts
    self.buildSettings = buildSettings
    self.targetName = targetName
    self.manifestURL = manifestURL
  }

  public var isEmpty: Bool {
    packagePaths.isEmpty
      && excludeSources.isEmpty
      && includeSources.isEmpty
      && entryFile == nil
      && excludeProducts.isEmpty
      && buildSettings.isEmpty
  }

  /// Stable fingerprint used to isolate SwiftPM build directories when overrides differ.
  public var cacheFingerprint: String {
    var parts: [String] = []
    for key in packagePaths.keys.sorted() {
      if let url = packagePaths[key] {
        parts.append("pkg:\(key)=\(url.standardizedFileURL.path)")
      }
    }
    for pattern in excludeSources.sorted() {
      parts.append("exc:\(pattern)")
    }
    for url in includeSources.map({ $0.standardizedFileURL.path }).sorted() {
      parts.append("inc:\(url)")
    }
    if let entry = entryFile?.standardizedFileURL.path {
      parts.append("entry:\(entry)")
    }
    for prod in excludeProducts.sorted() {
      parts.append("exprod:\(prod)")
    }
    for key in buildSettings.keys.sorted() {
      if let val = buildSettings[key] {
        parts.append("set:\(key)=\(val)")
      }
    }
    if let targetName, !targetName.isEmpty {
      parts.append("target:\(targetName)")
    }
    return ProcessRunner.fnv1aHex(parts.joined(separator: "|"))
  }

  /// Extra directories/files referenced by this override set that hot-reload should watch.
  public var watchRoots: [URL] {
    var roots: [URL] = []
    for url in packagePaths.values {
      roots.append(url.standardizedFileURL)
    }
    for url in includeSources {
      var isDir: ObjCBool = false
      if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
        roots.append(url.standardizedFileURL)
      } else {
        roots.append(url.deletingLastPathComponent().standardizedFileURL)
      }
    }
    if let entry = entryFile {
      roots.append(entry.deletingLastPathComponent().standardizedFileURL)
    }
    if let manifest = manifestURL {
      roots.append(manifest.deletingLastPathComponent().standardizedFileURL)
    }
    return roots
  }
}

/// Discovers and merges declarative override manifests with explicit CLI override options.
public enum DestinationOverrideResolver {
  public static let defaultManifestFilenames = [
    "crossswift.overrides.json",
    ".crossswift/overrides.json",
  ]

  public static func discoverManifestURL(
    explicitPath: URL?,
    buildSettingOverrides: [String: String],
    projectRootURL: URL
  ) throws -> URL? {
    let fm = FileManager.default
    if let explicitPath {
      let std = explicitPath.standardizedFileURL
      guard fm.fileExists(atPath: std.path) else {
        throw XcodeBuildDriverError.invalidArguments(
          "Overrides file not found at '\(std.path)'"
        )
      }
      return std
    }

    if let rawSetting = buildSettingOverrides["CROSS_SWIFTUI_OVERRIDES"]
      ?? ProcessRunner.environmentValue("CROSS_SWIFTUI_OVERRIDES"),
      !rawSetting.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      let candidate = URL(
        fileURLWithPath: rawSetting.trimmingCharacters(in: .whitespacesAndNewlines),
        relativeTo: projectRootURL
      ).standardizedFileURL
      guard fm.fileExists(atPath: candidate.path) else {
        throw XcodeBuildDriverError.invalidArguments(
          "Overrides file specified by CROSS_SWIFTUI_OVERRIDES not found at '\(candidate.path)'"
        )
      }
      return candidate
    }

    for relativeName in defaultManifestFilenames {
      let candidate = projectRootURL.appendingPathComponent(relativeName).standardizedFileURL
      if fm.fileExists(atPath: candidate.path) {
        return candidate
      }
    }
    return nil
  }

  public static func resolve(
    options: XcodeBuildOptions,
    projectRootURL: URL,
    platform: TargetPlatform?
  ) throws -> ResolvedDestinationOverrides? {
    var resolved = ResolvedDestinationOverrides()

    if let manifestURL = try discoverManifestURL(
      explicitPath: options.overridesPath,
      buildSettingOverrides: options.buildSettingOverrides,
      projectRootURL: projectRootURL
    ) {
      resolved.manifestURL = manifestURL
      let data = try Data(contentsOf: manifestURL)
      let manifest: ProjectOverrideManifest
      do {
        manifest = try JSONDecoder().decode(ProjectOverrideManifest.self, from: data)
      } catch {
        throw XcodeBuildDriverError.invalidArguments(
          "Failed to parse overrides manifest '\(manifestURL.path)': \(error.localizedDescription)"
        )
      }
      let manifestBaseDir = manifestURL.deletingLastPathComponent().standardizedFileURL
      for rule in manifest.matchingRules(for: platform) {
        for (pkgKey, rawPath) in rule.packagePaths {
          resolved.packagePaths[pkgKey] = resolvePath(
            rawPath,
            primaryBase: manifestBaseDir,
            fallbackBase: projectRootURL
          )
        }
        for pattern in rule.excludeSources where !pattern.isEmpty && !resolved.excludeSources.contains(pattern) {
          resolved.excludeSources.append(pattern)
        }
        for rawInclude in rule.includeSources where !rawInclude.isEmpty {
          let url = resolvePath(rawInclude, primaryBase: manifestBaseDir, fallbackBase: projectRootURL)
          if !resolved.includeSources.contains(url) {
            resolved.includeSources.append(url)
          }
        }
        if let rawEntry = rule.entryFile, !rawEntry.isEmpty {
          resolved.entryFile = resolvePath(
            rawEntry,
            primaryBase: manifestBaseDir,
            fallbackBase: projectRootURL
          )
        }
        for product in rule.excludeProducts where !product.isEmpty && !resolved.excludeProducts.contains(product) {
          resolved.excludeProducts.append(product)
        }
        for (k, v) in rule.buildSettings {
          resolved.buildSettings[k] = v
        }
        if let target = rule.target, !target.isEmpty {
          resolved.targetName = target
        }
      }
    }

    // Explicit CLI flags override manifest entries.
    for (pkgKey, pkgURL) in options.packagePathOverrides {
      resolved.packagePaths[pkgKey] = pkgURL.standardizedFileURL
    }
    for pattern in options.excludedSourcePatterns where !pattern.isEmpty && !resolved.excludeSources.contains(pattern) {
      resolved.excludeSources.append(pattern)
    }
    for url in options.includedSourcePaths {
      let std = url.standardizedFileURL
      if !resolved.includeSources.contains(std) {
        resolved.includeSources.append(std)
      }
    }
    if let entry = options.replacementEntryFile {
      resolved.entryFile = entry.standardizedFileURL
    }

    return resolved.isEmpty ? nil : resolved
  }

  private static func resolvePath(
    _ raw: String,
    primaryBase: URL,
    fallbackBase: URL
  ) -> URL {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let primary = URL(fileURLWithPath: trimmed, relativeTo: primaryBase).standardizedFileURL
    if FileManager.default.fileExists(atPath: primary.path) {
      return primary
    }
    let fallback = URL(fileURLWithPath: trimmed, relativeTo: fallbackBase).standardizedFileURL
    if FileManager.default.fileExists(atPath: fallback.path) {
      return fallback
    }
    return primary
  }
}

/// Applies resolved destination overrides cleanly in memory without touching `project.pbxproj`.
public enum DestinationOverrideApplier {
  public struct AppliedProjectParts: Sendable {
    public let mainTarget: ResolvedTarget
    public let internalTargets: [ResolvedTarget]
    public let remotePackages: [RemotePackageDependency]
    public let localPackages: [LocalPackageDependency]
    public let productDependencies: [PackageProductDependency]
  }

  public static func apply(
    _ overrides: ResolvedDestinationOverrides,
    mainTarget: ResolvedTarget,
    internalTargets: [ResolvedTarget],
    remotePackages: [RemotePackageDependency],
    localPackages: [LocalPackageDependency],
    productDependencies: [PackageProductDependency],
    projectRootURL: URL
  ) throws -> AppliedProjectParts {
    let updatedMain = try applyTargetOverrides(
      overrides,
      to: mainTarget,
      isMainTarget: true,
      projectRootURL: projectRootURL
    )
    let updatedInternals = try internalTargets.map { target in
      try applyTargetOverrides(
        overrides,
        to: target,
        isMainTarget: false,
        projectRootURL: projectRootURL
      )
    }

    let (updatedRemotes, updatedLocals, updatedProducts) = try applyPackageOverrides(
      overrides.packagePaths,
      remotePackages: remotePackages,
      localPackages: localPackages,
      productDependencies: productDependencies,
      mainTargetName: updatedMain.name
    )

    return AppliedProjectParts(
      mainTarget: updatedMain,
      internalTargets: updatedInternals,
      remotePackages: updatedRemotes,
      localPackages: updatedLocals,
      productDependencies: updatedProducts
    )
  }

  /// Checks whether a source file matches an exclusion pattern.
  /// Supports exact project-relative paths, filenames, path suffixes, directory prefixes,
  /// and glob wildcards (`*`, `**`, `?`).
  public static func matchesExclusionPattern(
    _ rawPattern: String,
    fileURL: URL,
    projectRootURL: URL
  ) -> Bool {
    let pattern = normalizePOSIXPath(rawPattern).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard !pattern.isEmpty else { return false }

    let filePath = normalizePOSIXPath(fileURL.standardizedFileURL.path)
    let rootPath = normalizePOSIXPath(projectRootURL.standardizedFileURL.path)
    let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    let relativePath = filePath.hasPrefix(rootPrefix)
      ? String(filePath.dropFirst(rootPrefix.count))
      : fileURL.lastPathComponent
    let fileName = fileURL.lastPathComponent

    let hasGlob = pattern.contains("*") || pattern.contains("?")
    if !hasGlob {
      if relativePath == pattern || fileName == pattern {
        return true
      }
      if relativePath.hasSuffix("/" + pattern) {
        return true
      }
      if relativePath.hasPrefix(pattern + "/") || relativePath.contains("/" + pattern + "/") {
        return true
      }
      return false
    }

    if globMatch(pattern: pattern, text: relativePath) {
      return true
    }
    if !pattern.contains("/"), globMatch(pattern: pattern, text: fileName) {
      return true
    }
    if !pattern.hasPrefix("**/"), globMatch(pattern: "**/" + pattern, text: relativePath) {
      return true
    }
    return false
  }

  // MARK: - Private helpers

  private static func applyTargetOverrides(
    _ overrides: ResolvedDestinationOverrides,
    to target: ResolvedTarget,
    isMainTarget: Bool,
    projectRootURL: URL
  ) throws -> ResolvedTarget {
    let targetMatchesExplicitScope: Bool
    if let scopedName = overrides.targetName, !scopedName.isEmpty {
      targetMatchesExplicitScope = target.name.caseInsensitiveCompare(scopedName) == .orderedSame
    } else {
      targetMatchesExplicitScope = isMainTarget
    }

    let shouldApplyExclusions = overrides.targetName == nil || targetMatchesExplicitScope
    let shouldApplyIncludesAndEntry = targetMatchesExplicitScope

    var swiftSources = target.swiftSources
    var cSources = target.cSources
    var modifiedSources = false

    if shouldApplyExclusions && !overrides.excludeSources.isEmpty {
      let filteredSwift = swiftSources.filter { url in
        !overrides.excludeSources.contains {
          matchesExclusionPattern($0, fileURL: url, projectRootURL: projectRootURL)
        }
      }
      let filteredC = cSources.filter { url in
        !overrides.excludeSources.contains {
          matchesExclusionPattern($0, fileURL: url, projectRootURL: projectRootURL)
        }
      }
      if filteredSwift.count != swiftSources.count || filteredC.count != cSources.count {
        swiftSources = filteredSwift
        cSources = filteredC
        modifiedSources = true
      }
    }

    let fm = FileManager.default
    if shouldApplyIncludesAndEntry, let entryURL = overrides.entryFile {
      let stdEntry = entryURL.standardizedFileURL
      guard fm.fileExists(atPath: stdEntry.path) else {
        throw XcodeBuildDriverError.invalidArguments(
          "Replacement entry file not found at '\(stdEntry.path)'"
        )
      }
      swiftSources.removeAll { existing in
        let stdExisting = existing.standardizedFileURL
        if stdExisting.path == stdEntry.path { return true }
        return SwiftSourceUtilities.containsMainAttribute(at: stdExisting)
      }
      swiftSources.append(stdEntry)
      modifiedSources = true
    }

    if shouldApplyIncludesAndEntry && !overrides.includeSources.isEmpty {
      var existingSwift = Set(swiftSources.map { $0.standardizedFileURL.path })
      var existingC = Set(cSources.map { $0.standardizedFileURL.path })

      func appendFile(_ fileURL: URL) {
        let std = fileURL.standardizedFileURL
        let ext = std.pathExtension.lowercased()
        switch ext {
        case "swift":
          if existingSwift.insert(std.path).inserted {
            swiftSources.append(std)
            modifiedSources = true
          }
        case "c", "cpp", "cc", "cxx", "h", "hpp":
          if existingC.insert(std.path).inserted {
            cSources.append(std)
            modifiedSources = true
          }
        default:
          break
        }
      }

      for includeURL in overrides.includeSources {
        let std = includeURL.standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: std.path, isDirectory: &isDir) else {
          throw XcodeBuildDriverError.invalidArguments(
            "Additional source path not found at '\(std.path)'"
          )
        }
        if isDir.boolValue {
          DirectoryWalker.walk(at: std, skipsHiddenFiles: true) { entry, entryIsDir in
            guard !entryIsDir else { return .descend }
            appendFile(entry)
            return .descend
          }
        } else {
          appendFile(std)
        }
      }
    }

    var settings = target.buildSettings
    var modifiedSettings = false
    if isMainTarget && !overrides.excludeProducts.isEmpty {
      var existing = (settings["CROSS_SWIFT_EXCLUDE_PRODUCTS"] ?? "")
        .split(whereSeparator: { $0 == "," || $0.isWhitespace })
        .map(String.init)
        .filter { !$0.isEmpty }
      for product in overrides.excludeProducts where !existing.contains(product) {
        existing.append(product)
      }
      settings["CROSS_SWIFT_EXCLUDE_PRODUCTS"] = existing.joined(separator: ",")
      modifiedSettings = true
    }

    guard modifiedSources || modifiedSettings else {
      return target
    }

    let sortedSwift = swiftSources.sorted { $0.path < $1.path }
    let sortedC = cSources.sorted { $0.path < $1.path }
    let importedModules: [String]
    if modifiedSources {
      let imports = XcodeProjectLoader.analyzeSwiftImports(in: sortedSwift)
      importedModules = Array(imports.unconditionalImports.union(imports.conditionalImports)).sorted()
    } else {
      importedModules = target.importedModules
    }

    return ResolvedTarget(
      name: target.name,
      productName: target.productName,
      executableName: target.executableName,
      bundleIdentifier: target.bundleIdentifier,
      marketingVersion: target.marketingVersion,
      buildVersion: target.buildVersion,
      productType: target.productType,
      swiftVersion: target.swiftVersion,
      defaultActorIsolation: target.defaultActorIsolation,
      activeCompilationConditions: target.activeCompilationConditions,
      preprocessorDefinitions: target.preprocessorDefinitions,
      infoPlistFile: target.infoPlistFile,
      infoPlistKeys: target.infoPlistKeys,
      copyright: target.copyright,
      categoryType: target.categoryType,
      isAccessoryApp: target.isAccessoryApp,
      generateAssetSymbols: target.generateAssetSymbols,
      appIconName: target.appIconName,
      swiftSources: sortedSwift,
      cSources: sortedC,
      assetCatalogs: target.assetCatalogs,
      stringCatalogs: target.stringCatalogs,
      otherResources: target.otherResources,
      buildSettings: settings,
      importedModules: importedModules
    )
  }

  private static func applyPackageOverrides(
    _ packagePaths: [String: URL],
    remotePackages: [RemotePackageDependency],
    localPackages: [LocalPackageDependency],
    productDependencies: [PackageProductDependency],
    mainTargetName: String
  ) throws -> ([RemotePackageDependency], [LocalPackageDependency], [PackageProductDependency]) {
    guard !packagePaths.isEmpty else {
      return (remotePackages, localPackages, productDependencies)
    }

    let fm = FileManager.default
    var remotes = remotePackages
    var locals = localPackages
    var products = productDependencies

    for key in packagePaths.keys.sorted() {
      guard let rawURL = packagePaths[key] else { continue }
      let replacementURL = rawURL.standardizedFileURL
      let manifestPath = replacementURL.appendingPathComponent("Package.swift").path
      guard fm.fileExists(atPath: manifestPath) else {
        throw XcodeBuildDriverError.invalidArguments(
          "Package override for '\(key)' must point to a SwiftPM package containing Package.swift (not found at '\(replacementURL.path)')"
        )
      }

      let replacementName = XcodeProjectLoader.readPackageName(at: replacementURL)
        ?? replacementURL.lastPathComponent
      let normalizedKey = normalizePOSIXPath(key).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()

      // Identify package names matched directly or via product dependencies.
      var matchedPackageNames = Set<String>()
      for prod in products where prod.productName.lowercased() == normalizedKey {
        if let pkgName = prod.packageName {
          matchedPackageNames.insert(pkgName.lowercased())
        }
      }

      var matchedAny = false

      // 1. Remap matching local packages.
      for idx in locals.indices {
        let pkg = locals[idx]
        let pkgPathNorm = normalizePOSIXPath(pkg.path.standardizedFileURL.path).lowercased()
        let matches = pkg.name.lowercased() == normalizedKey
          || pkg.path.lastPathComponent.lowercased() == normalizedKey
          || pkgPathNorm.hasSuffix("/" + normalizedKey)
          || matchedPackageNames.contains(pkg.name.lowercased())
        if matches {
          let oldName = pkg.name
          locals[idx] = LocalPackageDependency(
            id: pkg.id,
            name: replacementName,
            path: replacementURL
          )
          rewriteProductPackageName(from: oldName, to: replacementName, in: &products)
          matchedAny = true
        }
      }

      // 2. Remap matching remote packages to a local package dependency.
      var remainingRemotes: [RemotePackageDependency] = []
      for remote in remotes {
        let urlSlug = XcodeProjectLoader.packageNameFromURL(remote.repositoryURL).lowercased()
        let matches = remote.packageName.lowercased() == normalizedKey
          || urlSlug == normalizedKey
          || matchedPackageNames.contains(remote.packageName.lowercased())
        if matches {
          matchedAny = true
          if !locals.contains(where: { $0.path.standardizedFileURL.path == replacementURL.path }) {
            locals.append(
              LocalPackageDependency(
                id: "override:\(remote.id)",
                name: replacementName,
                path: replacementURL
              )
            )
          }
          rewriteProductPackageName(from: remote.packageName, to: replacementName, in: &products)
        } else {
          remainingRemotes.append(remote)
        }
      }
      remotes = remainingRemotes

      // 3. If the override specifies a package not yet referenced, attach it as a local package
      //    and bind matching orphan products or add a product dependency for the main target.
      if !matchedAny {
        let alreadyPresent = locals.contains {
          $0.path.standardizedFileURL.path == replacementURL.path
        }
        if !alreadyPresent {
          locals.append(
            LocalPackageDependency(
              id: "override:\(normalizedKey)",
              name: replacementName,
              path: replacementURL
            )
          )
        }
        var rebound = false
        for idx in products.indices {
          if products[idx].productName.lowercased() == normalizedKey
            || products[idx].packageName?.lowercased() == normalizedKey
          {
            products[idx] = PackageProductDependency(
              productName: products[idx].productName,
              packageName: replacementName,
              targetName: products[idx].targetName
            )
            rebound = true
          }
        }
        if !rebound {
          products.append(
            PackageProductDependency(
              productName: key,
              packageName: replacementName,
              targetName: mainTargetName
            )
          )
        }
      }
    }

    // Deduplicate local packages by lowercased name so SwiftPM manifest dictionaries never collide.
    var dedupLocals: [LocalPackageDependency] = []
    var seenLocalNames = Set<String>()
    for local in locals {
      if seenLocalNames.insert(local.name.lowercased()).inserted {
        dedupLocals.append(local)
      }
    }

    return (remotes, dedupLocals, products)
  }

  private static func rewriteProductPackageName(
    from oldName: String,
    to newName: String,
    in products: inout [PackageProductDependency]
  ) {
    for idx in products.indices {
      if products[idx].packageName?.caseInsensitiveCompare(oldName) == .orderedSame {
        products[idx] = PackageProductDependency(
          productName: products[idx].productName,
          packageName: newName,
          targetName: products[idx].targetName
        )
      }
    }
  }

  private static func normalizePOSIXPath(_ path: String) -> String {
    path.replacingOccurrences(of: "\\", with: "/")
  }

  /// Matches a POSIX glob pattern supporting `*` (single segment), `**` (multi-segment), and `?`.
  internal static func globMatch(pattern: String, text: String) -> Bool {
    var regexPattern = "^"
    let chars = Array(pattern)
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if c == "*" {
        if i + 1 < chars.count && chars[i + 1] == "*" {
          if i + 2 < chars.count && chars[i + 2] == "/" {
            regexPattern += "(?:.*/)?"
            i += 3
          } else {
            regexPattern += ".*"
            i += 2
          }
        } else {
          regexPattern += "[^/]*"
          i += 1
        }
      } else if c == "?" {
        regexPattern += "[^/]"
        i += 1
      } else {
        regexPattern += NSRegularExpression.escapedPattern(for: String(c))
        i += 1
      }
    }
    regexPattern += "$"
    guard let regex = try? NSRegularExpression(pattern: regexPattern) else {
      return false
    }
    let range = NSRange(text.startIndex..., in: text)
    return regex.firstMatch(in: text, range: range) != nil
  }
}
