import Foundation

/// Explicit mobile rendering toolkit channel selected via `CROSS_MOBILE_TOOLKIT`.
///
/// - `swiftui`: Default iOS 1:1 SwiftUI channel (`CrossSwiftUIRuntime` + `CrossSwiftUI`).
/// - `compose`: Native Android Jetpack Compose Material 3 channel (`CrossNativeToolkitCore` + `SwiftCompose` + `SwiftComposeAndroid`).
/// - `arkui`: Native HarmonyOS ArkUI channel (`CrossNativeToolkitCore` + `SwiftArkUI` + `SwiftArkUIHarmony`).
public enum MobileToolkitChannel: String, CaseIterable, Codable, Hashable, Sendable {
  case swiftui
  case compose
  case arkui

  /// Resolves the active mobile toolkit channel for `project` on `platform`.
  ///
  /// Precedence:
  /// 1. Main-target build setting `CROSS_MOBILE_TOOLKIT` (including CLI `KEY=VALUE` / `-xcconfig` overrides).
  /// 2. Environment variable `CROSS_MOBILE_TOOLKIT`.
  /// 3. Default `.swiftui` when unset or empty.
  public static func resolve(
    for project: ResolvedXcodeProject,
    platform: TargetPlatform,
    environment: [String: String]? = nil
  ) throws -> MobileToolkitChannel {
    let rawSetting = project.mainTarget.buildSettings["CROSS_MOBILE_TOOLKIT"]
      ?? (environment != nil
        ? environment?["CROSS_MOBILE_TOOLKIT"]
        : ProcessRunner.environmentValue("CROSS_MOBILE_TOOLKIT"))
    let normalized = rawSetting?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased() ?? ""

    if normalized.isEmpty || normalized == "swiftui" {
      return .swiftui
    }

    if normalized == "auto" {
      switch platform {
      case .android:
        if NativeToolkitSupport.projectImportsModule("SwiftCompose", in: project) {
          return .compose
        }
        return .swiftui
      case .harmonyos:
        if NativeToolkitSupport.projectImportsModule("SwiftArkUI", in: project) {
          return .arkui
        }
        return .swiftui
      case .windows, .linux, .wasm:
        return .swiftui
      }
    }

    guard let parsed = MobileToolkitChannel(rawValue: normalized) else {
      throw MobileToolkitChannelError.unknownChannel(rawSetting?.trimmingCharacters(in: .whitespacesAndNewlines) ?? normalized)
    }

    switch (parsed, platform) {
    case (.swiftui, _):
      return .swiftui
    case (.compose, .android):
      return .compose
    case (.arkui, .harmonyos):
      return .arkui
    default:
      throw MobileToolkitChannelError.unsupportedPlatform(channel: parsed, platform: platform)
    }
  }
}

public enum MobileToolkitChannelError: Error, LocalizedError, Equatable, Sendable {
  case unknownChannel(String)
  case unsupportedPlatform(channel: MobileToolkitChannel, platform: TargetPlatform)

  public var errorDescription: String? {
    switch self {
    case .unknownChannel(let raw):
      return "Unsupported CROSS_MOBILE_TOOLKIT value '\(raw)' (expected swiftui, compose, arkui, or auto)."
    case .unsupportedPlatform(let channel, let platform):
      let expectedPlatform = channel == .compose ? "Android" : "HarmonyOS"
      return "CROSS_MOBILE_TOOLKIT=\(channel.rawValue) is only supported for \(expectedPlatform) builds (got platform '\(platform.rawValue)')."
    }
  }
}

/// Shared pure-Swift source filtering, local package discovery, and entry detection
/// for the native `SwiftCompose` (Android) and `SwiftArkUI` (HarmonyOS) toolkit channels.
public enum NativeToolkitSupport {
  public struct LocalPackageTarget: Equatable, Sendable {
    public let packageName: String
    public let targetName: String
    public let sourceRoot: URL
    public let swiftSources: [URL]

    public init(
      packageName: String,
      targetName: String,
      sourceRoot: URL,
      swiftSources: [URL]
    ) {
      self.packageName = packageName
      self.targetName = targetName
      self.sourceRoot = sourceRoot
      self.swiftSources = swiftSources
    }
  }

  private static let appleUIModules: Set<String> = [
    "SwiftUI",
    "UIKit",
    "AppKit",
    "Cocoa",
  ]

  private static let importLineRegex = try? NSRegularExpression(
    pattern: #"^\s*(?:@\w+\s+)*import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?([A-Za-z_][A-Za-z0-9_]*)"#
  )

  private static let appleGuardRegex = try? NSRegularExpression(
    pattern: #"\b(?:canImport\(\s*(?:SwiftUI|UIKit|AppKit|Cocoa)\s*\)|os\(\s*(?:iOS|macOS|tvOS|watchOS|visionOS)\s*\))"#
  )

  private static let negatedAppleGuardRegex = try? NSRegularExpression(
    pattern: #"!\s*(?:canImport\(\s*(?:SwiftUI|UIKit|AppKit|Cocoa)\s*\)|os\(\s*(?:iOS|macOS|tvOS|watchOS|visionOS)\s*\))"#
  )

  /// Returns `true` if `project` sources import `moduleName` (either recorded in
  /// `ResolvedTarget.importedModules` or present in Swift source files).
  public static func projectImportsModule(_ moduleName: String, in project: ResolvedXcodeProject) -> Bool {
    if project.allTargets.contains(where: { $0.importedModules.contains(moduleName) }) {
      return true
    }
    guard let regex = importLineRegex else { return false }
    for target in project.allTargets {
      for fileURL in target.swiftSources {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
        let stripped = SwiftSourceUtilities.stripCommentsPreservingStrings(text)
        for line in stripped.components(separatedBy: .newlines) {
          let nsRange = NSRange(line.startIndex..., in: line)
          if let match = regex.firstMatch(in: line, range: nsRange),
             let range = Range(match.range(at: 1), in: line),
             String(line[range]) == moduleName
          {
            return true
          }
        }
      }
    }
    return false
  }

  /// Returns `true` when `sourceText` contains an unconditional import of an
  /// Apple-only UI framework (`SwiftUI`, `UIKit`, `AppKit`, `Cocoa`) outside
  /// `#if canImport(SwiftUI|UIKit|AppKit|Cocoa)` / `#if os(iOS|macOS|...)` guards.
  public static func hasUnconditionalAppleUIImport(in sourceText: String) -> Bool {
    guard let importRegex = importLineRegex else { return false }
    let stripped = SwiftSourceUtilities.stripCommentsPreservingStrings(sourceText)

    struct GuardFrame {
      var isAppleActive: Bool
      var hasInvertedAppleBranch: Bool
    }
    var stack: [GuardFrame] = []

    func classifyCondition(_ condition: String) -> GuardFrame {
      let range = NSRange(condition.startIndex..., in: condition)
      let hasNegated = negatedAppleGuardRegex?.firstMatch(in: condition, range: range) != nil
      if hasNegated {
        // `#if !canImport(SwiftUI)` is pure-Swift in the `if` branch and Apple-only in `#else`.
        return GuardFrame(isAppleActive: false, hasInvertedAppleBranch: true)
      }
      let hasPositive = appleGuardRegex?.firstMatch(in: condition, range: range) != nil
      return GuardFrame(isAppleActive: hasPositive, hasInvertedAppleBranch: false)
    }

    for rawLine in stripped.components(separatedBy: .newlines) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("#if ") || line.hasPrefix("#if\t") {
        let condition = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        stack.append(classifyCondition(condition))
        continue
      }
      if line.hasPrefix("#elseif ") || line.hasPrefix("#elseif\t") {
        let condition = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        if !stack.isEmpty {
          stack[stack.count - 1] = classifyCondition(condition)
        }
        continue
      }
      if line == "#else" || line.hasPrefix("#else ") || line.hasPrefix("#else\t") {
        if !stack.isEmpty {
          let prev = stack[stack.count - 1]
          stack[stack.count - 1] = GuardFrame(
            isAppleActive: prev.hasInvertedAppleBranch,
            hasInvertedAppleBranch: false
          )
        }
        continue
      }
      if line == "#endif" || line.hasPrefix("#endif ") || line.hasPrefix("#endif\t") {
        if !stack.isEmpty {
          stack.removeLast()
        }
        continue
      }

      if stack.contains(where: \.isAppleActive) {
        continue
      }

      let range = NSRange(line.startIndex..., in: line)
      if let match = importRegex.firstMatch(in: line, range: range),
         let modRange = Range(match.range(at: 1), in: line)
      {
        let moduleName = String(line[modRange])
        if appleUIModules.contains(moduleName) {
          return true
        }
      }
    }
    return false
  }

  /// Filters Swift sources down to platform-compatible pure-Swift files, excluding
  /// platform-suffixed files for other OSes and files with unconditional Apple UI imports.
  public static func filterPureSwiftSources(_ sources: [URL], platform: TargetPlatform) -> [URL] {
    SwiftSourceUtilities.filterSources(sources, for: platform).filter { fileURL in
      guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
        return true
      }
      return !hasUnconditionalAppleUIImport(in: text)
    }
  }

  /// Selects the app target's Swift source files for native toolkit compilation.
  ///
  /// When `CROSS_TOOLKIT_SOURCES` (build setting or env var) is set to a comma- or
  /// space-separated list of filenames or relative paths, selects only those files.
  /// Otherwise automatically excludes SwiftUI/UIKit/AppKit-only files so dual-channel
  /// projects (such as `DazzUIMobile/Example`) compile cleanly with zero manual config.
  public static func selectAppSources(
    for target: ResolvedTarget,
    projectRoot: URL,
    platform: TargetPlatform,
    environment: [String: String]? = nil
  ) throws -> [URL] {
    let rawOverride = target.buildSettings["CROSS_TOOLKIT_SOURCES"]
      ?? (environment != nil
        ? environment?["CROSS_TOOLKIT_SOURCES"]
        : ProcessRunner.environmentValue("CROSS_TOOLKIT_SOURCES"))

    if let rawOverride, !rawOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let patterns = ToolchainDiscovery.parseDelimitedList(rawOverride, defaultValue: [])
      let rootPrefix = projectRoot.standardizedFileURL.path + "/"
      var matched: [URL] = []
      var seen = Set<String>()

      for pattern in patterns {
        let normalizedPattern = pattern.replacingOccurrences(of: "\\", with: "/")
        var foundInTarget = false
        for fileURL in target.swiftSources {
          let stdPath = fileURL.standardizedFileURL.path
          let relPath = stdPath.hasPrefix(rootPrefix)
            ? String(stdPath.dropFirst(rootPrefix.count))
            : fileURL.lastPathComponent
          if relPath == normalizedPattern
            || fileURL.lastPathComponent == normalizedPattern
            || stdPath == normalizedPattern
          {
            if seen.insert(stdPath).inserted {
              matched.append(fileURL)
            }
            foundInTarget = true
          }
        }
        if !foundInTarget {
          let candidate = URL(fileURLWithPath: normalizedPattern, relativeTo: projectRoot).standardizedFileURL
          if FileManager.default.fileExists(atPath: candidate.path),
             seen.insert(candidate.path).inserted
          {
            matched.append(candidate)
          }
        }
      }

      guard !matched.isEmpty else {
        throw BuildBackendError.toolMissing(
          "CROSS_TOOLKIT_SOURCES='\(rawOverride)' matched no Swift source files in target '\(target.name)'."
        )
      }
      return matched
    }

    let filtered = filterPureSwiftSources(target.swiftSources, platform: platform)
    guard !filtered.isEmpty else {
      throw BuildBackendError.toolMissing(
        "No pure-Swift sources remained in target '\(target.name)' after excluding SwiftUI/UIKit/AppKit-only files. Guard Apple UI imports with '#if canImport(SwiftUI)' or specify CROSS_TOOLKIT_SOURCES."
      )
    }
    return filtered
  }

  /// Discovers pure-Swift library targets from local SwiftPM packages referenced by `project`.
  public static func collectLocalPackageTargets(
    from project: ResolvedXcodeProject,
    platform: TargetPlatform
  ) -> [LocalPackageTarget] {
    var result: [LocalPackageTarget] = []
    var seenTargetNames = Set<String>()
    let reservedNames: Set<String> = [
      "CrossNativeToolkitCore",
      "SwiftCompose",
      "CSwiftComposeAndroid",
      "SwiftComposeAndroid",
      "SwiftArkUI",
      "SwiftArkUIHarmony",
    ]

    for localPkg in project.localPackages {
      let targets = PackageDependencyAdapter.listLibraryTargets(in: localPkg.path)
      for info in targets {
        guard !reservedNames.contains(info.name),
              seenTargetNames.insert(info.name).inserted
        else { continue }
        let targetDir = localPkg.path.appendingPathComponent(info.relativePath)
        let allSwift = DirectoryWalker.collectFiles(
          under: targetDir,
          withExtension: "swift",
          skippingDirectoryNames: [".build", ".git"],
          skippingDirectoryExtensions: ["xcassets"]
        )
        let pureSwift = filterPureSwiftSources(allSwift, platform: platform)
        guard !pureSwift.isEmpty else { continue }
        result.append(
          LocalPackageTarget(
            packageName: localPkg.name,
            targetName: info.name,
            sourceRoot: targetDir.standardizedFileURL,
            swiftSources: pureSwift
          )
        )
      }
    }
    return result
  }

  /// Returns `true` if any source file defines `@_cdecl("<symbol>")`.
  public static func containsCDeclSymbol(_ symbol: String, in swiftSources: [URL]) -> Bool {
    let needle = "@_cdecl(\"\(symbol)\")"
    for url in swiftSources {
      guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
      let stripped = SwiftSourceUtilities.stripCommentsPreservingStrings(text)
      if stripped.contains(needle) {
        return true
      }
    }
    return false
  }

  /// Returns `true` if any source file defines a function matching `func <name>(`.
  public static func containsFunctionDeclaration(_ name: String, in swiftSources: [URL]) -> Bool {
    let pattern = #"\bfunc\s+"# + NSRegularExpression.escapedPattern(for: name) + #"\s*\("#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
    for url in swiftSources {
      guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
      let stripped = SwiftSourceUtilities.stripCommentsPreservingStrings(text)
      let range = NSRange(stripped.startIndex..., in: stripped)
      if regex.firstMatch(in: stripped, range: range) != nil {
        return true
      }
    }
    return false
  }

  /// Returns `true` if the staged app sources contain a `DazzUIMobile` unified gallery
  /// (`UnifiedGalleryModel` + `buildUnifiedGallery(_:)`).
  public static func containsDazzMobileUnifiedGallery(in swiftSources: [URL]) -> Bool {
    var hasModel = false
    var hasBuilder = false
    for url in swiftSources {
      guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
      let stripped = SwiftSourceUtilities.stripCommentsPreservingStrings(text)
      if stripped.contains("UnifiedGalleryModel") {
        hasModel = true
      }
      if stripped.contains("func buildUnifiedGallery(") {
        hasBuilder = true
      }
      if hasModel && hasBuilder {
        return true
      }
    }
    return false
  }
}
