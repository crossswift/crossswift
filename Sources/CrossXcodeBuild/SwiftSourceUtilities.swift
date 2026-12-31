import Foundation

/// Shared Swift source and `Package.swift` manifest scanning utilities used by
/// project loaders, dependency adapters, and platform builders.
public enum SwiftSourceUtilities {
  /// Filters Swift sources by conventional platform filename suffixes
  /// (`*.macOS.swift`, `*.Windows.swift`, `*.Linux.swift`, `*.Wasm.swift`,
  /// `*.Harmony.swift`, `*.Android.swift`). Files without a recognized
  /// platform suffix are always included.
  public static func filterSources(_ sources: [URL], for platform: TargetPlatform) -> [URL] {
    sources.filter { shouldIncludeSource($0, for: platform) }
  }

  public static func shouldIncludeSource(_ url: URL, for platform: TargetPlatform) -> Bool {
    let lower = url.lastPathComponent.lowercased()
    guard lower.hasSuffix(".swift") else { return true }
    let stem = String(lower.dropLast(".swift".count))
    guard let dot = stem.lastIndex(of: ".") else { return true }
    let tag = String(stem[stem.index(after: dot)...])
    switch tag {
    case "macos", "darwin", "ios":
      return false
    case "windows", "win32":
      return platform == .windows
    case "linux":
      return platform == .linux
    case "wasm", "wasi", "web":
      return platform == .wasm
    case "harmony", "harmonyos", "ohos":
      return platform == .harmonyos
    case "android":
      return platform == .android
    default:
      return true
    }
  }

  private static let mainAppRegex = try? NSRegularExpression(
    pattern: "@main\\s+(?:(?:public|internal|private|fileprivate|final|@MainActor)\\s+)*(?:struct|class|enum)\\s+([A-Za-z_][A-Za-z0-9_]*)",
    options: [.dotMatchesLineSeparators]
  )

  private static let anyMainAttributeRegex = try? NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9_])@(?:main|NSApplicationMain|UIApplicationMain)(?![A-Za-z0-9_])"#
  )

  /// Returns `true` when Swift source text declares an active `@main`,
  /// `@NSApplicationMain`, or `@UIApplicationMain` entry point outside comments and strings.
  public static func containsMainAttribute(in text: String) -> Bool {
    guard let regex = anyMainAttributeRegex else { return false }
    let stripped = stripCommentsPreservingStrings(text)
    let range = NSRange(stripped.startIndex..., in: stripped)
    return regex.firstMatch(in: stripped, range: range) != nil
  }

  public static func containsMainAttribute(at url: URL) -> Bool {
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
    return containsMainAttribute(in: text)
  }

  /// Finds the type name annotated with `@main` across Swift source files.
  public static func detectMainAppTypeName(in swiftSources: [URL]) -> String? {
    guard let regex = mainAppRegex else { return nil }
    for url in swiftSources {
      guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
      let range = NSRange(text.startIndex..., in: text)
      if let match = regex.firstMatch(in: text, range: range),
         let nameRange = Range(match.range(at: 1), in: text)
      {
        return String(text[nameRange])
      }
    }
    return nil
  }

  /// Strips Swift `//` line comments and nested `/* ... */` block comments while
  /// preserving double-quoted string literals intact (so URLs like `https://...`
  /// are never treated as comments).
  public static func stripCommentsPreservingStrings(_ text: String) -> String {
    let chars = Array(text)
    let count = chars.count
    var out: [Character] = []
    out.reserveCapacity(count)
    var i = 0
    while i < count {
      if chars[i] == "\"" {
        out.append(chars[i])
        i += 1
        while i < count {
          if chars[i] == "\\" && i + 1 < count {
            out.append(chars[i])
            out.append(chars[i + 1])
            i += 2
            continue
          }
          out.append(chars[i])
          if chars[i] == "\"" {
            i += 1
            break
          }
          i += 1
        }
        continue
      }
      if chars[i] == "/" && i + 1 < count && chars[i + 1] == "/" {
        i += 2
        while i < count && !chars[i].isNewline { i += 1 }
        continue
      }
      if chars[i] == "/" && i + 1 < count && chars[i + 1] == "*" {
        var depth = 1
        i += 2
        while i < count && depth > 0 {
          if chars[i] == "/" && i + 1 < count && chars[i + 1] == "*" {
            depth += 1
            i += 2
          } else if chars[i] == "*" && i + 1 < count && chars[i + 1] == "/" {
            depth -= 1
            i += 2
          } else {
            i += 1
          }
        }
        continue
      }
      out.append(chars[i])
      i += 1
    }
    return String(out)
  }

  /// Finds the UTF-16 offset of the matching closing delimiter (`}`, `)`, `]`),
  /// ignoring characters inside double-quoted string literals.
  public static func findMatchingDelimiter(
    in text: String,
    openIndex: Int,
    open: UInt16,
    close: UInt16
  ) -> Int? {
    let units = Array(text.utf16)
    guard openIndex >= 0, openIndex < units.count, units[openIndex] == open else { return nil }
    var depth = 0
    var inString = false
    var escaped = false
    var i = openIndex
    while i < units.count {
      let b = units[i]
      if inString {
        if escaped {
          escaped = false
        } else if b == 0x5C {
          escaped = true
        } else if b == 0x22 {
          inString = false
        }
      } else {
        if b == 0x22 {
          inString = true
        } else if b == open {
          depth += 1
        } else if b == close {
          depth -= 1
          if depth == 0 { return i }
        }
      }
      i += 1
    }
    return nil
  }

  public static func findMatchingDelimiter(
    in text: String,
    openIndex: Int,
    open: Character,
    close: Character
  ) -> Int? {
    guard let o = open.asciiValue, let c = close.asciiValue else { return nil }
    return findMatchingDelimiter(in: text, openIndex: openIndex, open: UInt16(o), close: UInt16(c))
  }

  /// Extracts balanced parenthesized call expressions beginning with `marker`
  /// (e.g. `.package(` or `.product(`), ignoring string literal interiors.
  public static func extractParenthesizedCalls(marker: String, in text: String) -> [String] {
    let chars = Array(text)
    let markerChars = Array(marker)
    let count = chars.count
    var results: [String] = []
    var i = 0

    func matchesMarker(at idx: Int) -> Bool {
      guard idx + markerChars.count <= count else { return false }
      for k in 0..<markerChars.count where chars[idx + k] != markerChars[k] { return false }
      return true
    }

    while i < count {
      if chars[i] == "\"" {
        i += 1
        while i < count {
          if chars[i] == "\\" { i += 2; continue }
          if chars[i] == "\"" { i += 1; break }
          i += 1
        }
        continue
      }
      if matchesMarker(at: i) {
        let start = i
        var j = i + markerChars.count
        var depth = 1
        while j < count && depth > 0 {
          if chars[j] == "\"" {
            j += 1
            while j < count {
              if chars[j] == "\\" { j += 2; continue }
              if chars[j] == "\"" { j += 1; break }
              j += 1
            }
            continue
          }
          if chars[j] == "(" {
            depth += 1
          } else if chars[j] == ")" {
            depth -= 1
          }
          j += 1
        }
        results.append(String(chars[start..<j]))
        i = j
        continue
      }
      i += 1
    }
    return results
  }

  /// Scans local SwiftPM packages' `Package.swift` manifests (recursively across literal
  /// relative local dependencies) to discover transitive remote `.package(url: ...)`
  /// declarations and `.product(name: ..., package: ...)` product mappings.
  internal static func discoverTransitiveRemoteDependencies(
    in localPackages: [LocalPackageDependency],
    pins: [XcodeProjectLoader.PackageResolvedPin] = []
  ) -> XcodeProjectLoader.TransitiveRemoteDiscovery {
    var visitedDirs = Set<String>()
    var remotesByNormalizedURL: [String: RemotePackageDependency] = [:]
    var productToPackageKey: [String: String] = [:]

    func scanPackage(at packageRoot: URL, accumulatedPins: [XcodeProjectLoader.PackageResolvedPin]) {
      let stdPath = packageRoot.standardizedFileURL.path
      guard visitedDirs.insert(stdPath).inserted else { return }

      let manifestURL = packageRoot.appendingPathComponent("Package.swift")
      guard let rawManifest = try? String(contentsOf: manifestURL, encoding: .utf8) else { return }

      var effectivePins = accumulatedPins
      let localResolved = packageRoot.appendingPathComponent("Package.resolved")
      if FileManager.default.fileExists(atPath: localResolved.path) {
        effectivePins.append(
          contentsOf: XcodeProjectLoader.loadPackageResolvedPins(
            projectURL: packageRoot,
            projectRootURL: packageRoot
          )
        )
      }

      let manifest = stripCommentsPreservingStrings(rawManifest)
      let packageCalls = extractParenthesizedCalls(marker: ".package(", in: manifest)
      for call in packageCalls {
        if let url = extractFirstRegexGroup(#"\burl\s*:\s*"([^"]+)""#, in: call) {
          let normURL = XcodeProjectLoader.normalizeGitURL(url)
          let explicitName = extractFirstRegexGroup(#"\bname\s*:\s*"([^"]+)""#, in: call)
          let urlSlug = XcodeProjectLoader.packageNameFromURL(url)
          let pkgName = explicitName ?? urlSlug
          let requirement = parseSwiftPMRequirement(from: call)
          let pin = effectivePins.first(where: {
            XcodeProjectLoader.normalizeGitURL($0.location) == normURL
              || $0.identity == urlSlug.lowercased()
              || $0.identity == pkgName.lowercased()
          })
          if remotesByNormalizedURL[normURL] == nil {
            remotesByNormalizedURL[normURL] = RemotePackageDependency(
              id: "transitive:\(urlSlug.lowercased())",
              repositoryURL: url,
              packageName: urlSlug,
              requirement: requirement,
              pinnedRevision: pin?.revision,
              pinnedVersion: pin?.version
            )
          }
        } else if let relPath = extractFirstRegexGroup(#"\bpath\s*:\s*"([^"]+)""#, in: call),
                  !relPath.isEmpty,
                  !relPath.contains("\\(")
        {
          let childDir = URL(fileURLWithPath: relPath, relativeTo: packageRoot).standardizedFileURL
          if FileManager.default.fileExists(atPath: childDir.appendingPathComponent("Package.swift").path) {
            scanPackage(at: childDir, accumulatedPins: effectivePins)
          }
        }
      }

      let productCalls = extractParenthesizedCalls(marker: ".product(", in: manifest)
      for call in productCalls {
        guard let prodName = extractFirstRegexGroup(#"\bname\s*:\s*"([^"]+)""#, in: call),
              let pkgRef = extractFirstRegexGroup(#"\bpackage\s*:\s*"([^"]+)""#, in: call),
              !prodName.isEmpty,
              !pkgRef.isEmpty
        else {
          continue
        }
        if productToPackageKey[prodName] == nil {
          productToPackageKey[prodName] = pkgRef.lowercased()
        }
      }
    }

    for local in localPackages {
      scanPackage(at: local.path, accumulatedPins: pins)
    }

    return XcodeProjectLoader.TransitiveRemoteDiscovery(
      remotes: Array(remotesByNormalizedURL.values).sorted { $0.packageName < $1.packageName },
      productToPackageKey: productToPackageKey
    )
  }

  private static func parseSwiftPMRequirement(from packageCall: String) -> PackageRequirement {
    if let rev = extractFirstRegexGroup(#"\brevision\s*:\s*"([^"]+)""#, in: packageCall) {
      return .revision(rev)
    }
    if let branch = extractFirstRegexGroup(#"\bbranch\s*:\s*"([^"]+)""#, in: packageCall) {
      return .branch(branch)
    }
    if let exact = extractFirstRegexGroup(#"\bexact\s*:\s*"([^"]+)""#, in: packageCall) {
      return .exact(exact)
    }
    if let upMinor = extractFirstRegexGroup(#"\.upToNextMinor\s*\(\s*from\s*:\s*"([^"]+)""#, in: packageCall) {
      return .upToNextMinor(upMinor)
    }
    if let from = extractFirstRegexGroup(#"\bfrom\s*:\s*"([^"]+)""#, in: packageCall) {
      return .upToNextMajor(from)
    }
    if let regex = try? NSRegularExpression(pattern: #""([^"]+)"\s*\.\.<\s*"([^"]+)""#),
       let match = regex.firstMatch(in: packageCall, range: NSRange(packageCall.startIndex..., in: packageCall)),
       let r1 = Range(match.range(at: 1), in: packageCall),
       let r2 = Range(match.range(at: 2), in: packageCall)
    {
      return .range(from: String(packageCall[r1]), to: String(packageCall[r2]))
    }
    return .upToNextMajor("1.0.0")
  }

  private static func extractFirstRegexGroup(_ pattern: String, in text: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          let range = Range(match.range(at: 1), in: text)
    else {
      return nil
    }
    return String(text[range])
  }
}
