import Foundation

extension SwiftSourceUtilities {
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
    pattern: #"^\s*(?:(?:@\w+|public|internal|private|package)\s+)*import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?([A-Za-z_][A-Za-z0-9_]*)"#
  )

  /// Evaluate the platform tests that determine the available UI dependencies.
  /// A compiler condition that is unknown here keeps both branches eligible.
  private static func matches(_ condition: String, on platform: TargetPlatform) -> Bool? {
    let expression = condition.filter { !$0.isWhitespace }
    var depth = 0
    var conjunction: String.Index?
    for i in expression.indices {
      switch expression[i] {
      case "(": depth += 1
      case ")": depth -= 1
      case "|" where depth == 0 && expression[i...].hasPrefix("||"):
        let left = matches(String(expression[..<i]), on: platform)
        let right = matches(String(expression[i...].dropFirst(2)), on: platform)
        if left == true || right == true { return true }
        return left == nil || right == nil ? nil : false
      case "&" where depth == 0 && expression[i...].hasPrefix("&&"): conjunction = i
      default: break
      }
    }
    if let i = conjunction {
      let left = matches(String(expression[..<i]), on: platform)
      let right = matches(String(expression[i...].dropFirst(2)), on: platform)
      if left == false || right == false { return false }
      return left == nil || right == nil ? nil : true
    }
    if expression.first == "!" { return matches(String(expression.dropFirst()), on: platform).map { !$0 } }
    if expression.first == "(", expression.last == ")" {
      return matches(String(expression.dropFirst().dropLast()), on: platform)
    }
    switch expression {
    case "canImport(CrossUICore)": return true
    case "canImport(SwiftCompose)", "os(Android)": return platform == .android
    case "canImport(SwiftArkUI)": return platform == .harmonyos
    case "os(Linux)": return platform == .linux || platform == .harmonyos
    case "os(Windows)": return platform == .windows
    case "os(WASI)": return platform == .wasm
    case "os(iOS)", "os(macOS)", "os(tvOS)", "os(watchOS)", "os(visionOS)",
         "canImport(Darwin)", "canImport(SwiftUI)", "canImport(UIKit)",
         "canImport(AppKit)", "canImport(Cocoa)", "false": return false
    case "true": return true
    default: return nil
    }
  }

  static func mobileImports(in source: String, for platform: TargetPlatform) -> Set<String> {
    guard let regex = importLineRegex else { return [] }
    var branches: [(active: Bool, taken: Bool)] = []
    var modules = Set<String>()
    var inLiteral = false
    for raw in stripCommentsPreservingStrings(source).components(separatedBy: .newlines) {
      let line = raw.trimmingCharacters(in: .whitespaces)
      let delimiterCount = line.components(separatedBy: "\"\"\"").count - 1
      if delimiterCount % 2 == 1 { inLiteral.toggle() }
      if inLiteral || delimiterCount > 0 { continue }
      let parts = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
      guard let keyword = parts.first else { continue }
      switch keyword {
      case "#if", "#elseif":
        let taken = keyword == "#elseif" && branches.popLast()?.taken == true
        let match = matches(String(parts.last!), on: platform)
        branches.append((!taken && match != false, taken || match == true))
      case "#else":
        if let previous = branches.popLast() { branches.append((!previous.taken, true)) }
      case "#endif": _ = branches.popLast()
      default:
        guard !branches.contains(where: { !$0.active }),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let name = Range(match.range(at: 1), in: line) else { continue }
        modules.insert(String(line[name]))
      }
    }
    return modules
  }

  /// Project metadata combines imports from all destinations. Resolve only files
  /// selected for this build, including platform-specific app entry files.
  static func nativeImports(in project: ResolvedXcodeProject, for platform: TargetPlatform) -> Set<String> {
    let modules: Set<String> = ["SwiftCompose", "SwiftArkUI"]
    var result = Set<String>()
    for target in project.allTargets {
      if target.swiftSources.isEmpty {
        result.formUnion(modules.intersection(target.importedModules))
        continue
      }
      for file in filterSources(target.swiftSources, for: platform) {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
        result.formUnion(modules.intersection(mobileImports(in: text, for: platform)))
      }
    }
    return result
  }

  static func validateNativeImports(_ modules: Set<String>, for platform: TargetPlatform) throws {
    for (module, required) in [("SwiftCompose", TargetPlatform.android), ("SwiftArkUI", .harmonyos)]
      where modules.contains(module) && platform != required {
      throw BuildBackendError.toolMissing(
        "\(module) requires \(required.rawValue). Check imports in sources selected for \(platform.rawValue)."
      )
    }
  }

  static func hasUnconditionalAppleUIImport(in text: String, platform: TargetPlatform) -> Bool {
    !appleUIModules.isDisjoint(with: mobileImports(in: text, for: platform))
  }

  /// Filters Swift sources down to platform-compatible pure-Swift files, excluding
  /// platform-suffixed files for other OSes and files with unconditional Apple UI imports.
  public static func filterPureSwiftSources(_ sources: [URL], platform: TargetPlatform) -> [URL] {
    SwiftSourceUtilities.filterSources(sources, for: platform).filter { fileURL in
      guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
        return true
      }
      return !hasUnconditionalAppleUIImport(in: text, platform: platform)
    }
  }

  static func selectAppSources(for target: ResolvedTarget, platform: TargetPlatform) throws -> [URL] {
    let filtered = filterPureSwiftSources(target.swiftSources, platform: platform)
    guard !filtered.isEmpty else {
      throw BuildBackendError.toolMissing(
        "No pure-Swift sources remained in target '\(target.name)' after excluding SwiftUI/UIKit/AppKit-only files. Guard Apple UI imports with '#if canImport(SwiftUI)'."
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
      "CrossUICore",
      "CrossUIBridge",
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
}
