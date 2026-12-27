import Foundation
import XCTest

@testable import CrossXcodeBuild

/// Machine-enforced architectural invariants that keep CrossSwift's build graphs,
/// module catalogs, layer boundaries, and compatibility docs in lockstep.
final class ArchitectureGovernanceTests: XCTestCase {
  private var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  private func loadPackageManifest() throws -> String {
    try String(
      contentsOf: repositoryRoot.appendingPathComponent("Package.swift"),
      encoding: .utf8
    ).replacingOccurrences(of: "\r\n", with: "\n")
  }

  private func extractLibraryProductNames(in slice: String) throws -> [String] {
    let regex = try NSRegularExpression(pattern: #"\.library\(\s*name:\s*"([^"]+)""#)
    let range = NSRange(slice.startIndex..., in: slice)
    return regex.matches(in: slice, range: range).compactMap { match in
      Range(match.range(at: 1), in: slice).map { String(slice[$0]) }
    }
  }

  func testDesktopCatalogMatchesPackageManifestProducts() throws {
    let manifest = try loadPackageManifest()
    let startMarker = "let desktopProducts: [Product] = ["
    guard let startRange = manifest.range(of: startMarker),
          let endRange = manifest.range(of: "\n  ]", range: startRange.upperBound..<manifest.endIndex)
    else {
      XCTFail("Could not locate desktopProducts block in Package.swift")
      return
    }
    let block = String(manifest[startRange.upperBound..<endRange.lowerBound])
    var expected = Set(try extractLibraryProductNames(in: block))
    // SQLite3 is declared per desktop OS outside desktopProducts.
    expected.insert("SQLite3")

    XCTAssertEqual(
      CrossSwiftCatalog.desktopModules,
      expected,
      "CrossSwiftCatalog.orderedDesktopModules drifted from Package.swift desktopProducts + SQLite3"
    )
    XCTAssertEqual(
      CrossSwiftCatalog.orderedDesktopModules.count,
      CrossSwiftCatalog.desktopModules.count,
      "Duplicate module entries in CrossSwiftCatalog.orderedDesktopModules"
    )
    XCTAssertEqual(XcodeProjectLoader.crossSwiftProvidedModules, CrossSwiftCatalog.desktopModules)
    XCTAssertEqual(
      PackageDependencyAdapter.crossSwiftProvidedModules,
      CrossSwiftCatalog.desktopModules.subtracting(CrossSwiftCatalog.implicitAppleAdapterExclusions)
    )
  }

  func testWasmCatalogAndJavaScriptKitVersionMatchPackageManifest() throws {
    let manifest = try loadPackageManifest()
    let jsKitPattern = #"JavaScriptKit\.git",\s*exact:\s*"([^"]+)""#
    let jsKitRegex = try NSRegularExpression(pattern: jsKitPattern)
    let jsKitMatch = try XCTUnwrap(
      jsKitRegex.firstMatch(in: manifest, range: NSRange(manifest.startIndex..., in: manifest)),
      "Could not find JavaScriptKit version pin in Package.swift"
    )
    let versionRange = try XCTUnwrap(Range(jsKitMatch.range(at: 1), in: manifest))
    XCTAssertEqual(
      String(manifest[versionRange]),
      CrossSwiftCatalog.javaScriptKitVersion,
      "CrossSwiftCatalog.javaScriptKitVersion drifted from Package.swift"
    )

    guard let webStart = manifest.range(of: "if buildForWeb {\n  targets += ["),
          let productsStart = manifest.range(of: "products += [", range: webStart.upperBound..<manifest.endIndex),
          let productsEnd = manifest.range(of: "\n  ]", range: productsStart.upperBound..<manifest.endIndex)
    else {
      XCTFail("Could not locate buildForWeb products block in Package.swift")
      return
    }
    let webBlock = String(manifest[productsStart.upperBound..<productsEnd.lowerBound])
    var webProducts = Set(try extractLibraryProductNames(in: webBlock))
    webProducts.insert("CrossSwiftUIRuntime")
    XCTAssertEqual(
      CrossSwiftCatalog.wasmAllowedModules,
      webProducts,
      "CrossSwiftCatalog.wasmAllowedModules drifted from Package.swift buildForWeb products"
    )
  }

  func testHarmonyDesktopShimCatalogCoversAllAppleShimsAndExistingPaths() throws {
    let fm = FileManager.default
    let appleShimsRoot = repositoryRoot.appendingPathComponent("Sources/AppleShims")
    let appleShimDirs = Set(
      try fm.contentsOfDirectory(
        at: appleShimsRoot,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
      )
      .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
      .map(\.lastPathComponent)
    )

    let catalogedSwiftShims = Set(CrossSwiftCatalog.harmonyDesktopSwiftShims.map(\.name))
    let catalogedCShims = Set(CrossSwiftCatalog.harmonyDesktopCShims.map(\.name))
    let catalogedAll = catalogedSwiftShims.union(catalogedCShims)

    let missingFromHarmony = appleShimDirs.subtracting(catalogedAll).sorted()
    XCTAssertEqual(
      missingFromHarmony,
      [],
      "AppleShims directories missing from CrossSwiftCatalog HarmonyOS shim specs: \(missingFromHarmony)"
    )

    for spec in CrossSwiftCatalog.harmonyDesktopSwiftShims {
      let dir = repositoryRoot.appendingPathComponent(spec.relativePath)
      XCTAssertTrue(
        fm.fileExists(atPath: dir.path),
        "Missing HarmonySwiftShimSpec path: \(spec.relativePath)"
      )
    }
    for spec in CrossSwiftCatalog.harmonyDesktopCShims {
      let file = repositoryRoot
        .appendingPathComponent(spec.relativeDirectory)
        .appendingPathComponent(spec.cFile)
      XCTAssertTrue(
        fm.fileExists(atPath: file.path),
        "Missing HarmonyCShimSpec source: \(spec.relativeDirectory)/\(spec.cFile)"
      )
    }
    for relInclude in CrossSwiftCatalog.harmonyDesktopCShimIncludePaths {
      let dir = repositoryRoot.appendingPathComponent(relInclude)
      XCTAssertTrue(
        fm.fileExists(atPath: dir.path),
        "Missing Harmony C shim include path: \(relInclude)"
      )
    }
  }

  func testCrossUICoreImportBoundary() throws {
    let forbiddenImports: Set<String> = [
      "Foundation",
      "FoundationEssentials",
      "SwiftUI",
      "UIKit",
      "AppKit",
      "Cocoa",
      "Combine",
      "Observation",
      "CoreGraphics",
      "CoreFoundation",
      "Dispatch",
      "NativeAPI",
      "CNativeAPI",
      "CrossAppKit",
      "CrossUIKit",
      "CrossSwiftUI",
      "CrossSwiftUIRuntime",
      "CrossUIBridge",
      "SwiftCompose",
      "SwiftArkUI",
      "JavaScriptKit",
      "CGTK4",
    ]
    let importRegex = try NSRegularExpression(
      pattern: #"^\s*(?:@\w+\s+)*import\s+([A-Za-z_][A-Za-z0-9_]*)"#,
      options: [.anchorsMatchLines]
    )
    let coreDir = repositoryRoot.appendingPathComponent("Sources/CrossUICore")
    let swiftFiles = DirectoryWalker.collectFiles(under: coreDir, withExtension: "swift")
    XCTAssertFalse(swiftFiles.isEmpty, "Sources/CrossUICore must contain Swift sources")

    var violations: [String] = []
    for url in swiftFiles {
      let text = try String(contentsOf: url, encoding: .utf8)
      let range = NSRange(text.startIndex..., in: text)
      for match in importRegex.matches(in: text, range: range) {
        guard let modRange = Range(match.range(at: 1), in: text) else { continue }
        let mod = String(text[modRange])
        if forbiddenImports.contains(mod) {
          violations.append("\(url.lastPathComponent) imports forbidden module '\(mod)'")
        }
      }
    }
    XCTAssertEqual(violations, [], "CrossUICore must remain free of Apple SDK and UI framework dependencies")
  }

  func testSwiftUIRuntimeImportBoundary() throws {
    let forbiddenImports: Set<String> = [
      "NativeAPI",
      "CNativeAPI",
      "AppKit",
      "UIKit",
      "CrossAppKit",
      "CrossUIKit",
      "CrossSwiftUI",
      "JavaScriptKit",
      "CGTK4",
    ]
    let importRegex = try NSRegularExpression(
      pattern: #"^\s*(?:@\w+\s+)*import\s+([A-Za-z_][A-Za-z0-9_]*)"#,
      options: [.anchorsMatchLines]
    )
    let runtimeDir = repositoryRoot.appendingPathComponent("Sources/CrossSwiftUIRuntime")
    guard let enumerator = FileManager.default.enumerator(
      at: runtimeDir,
      includingPropertiesForKeys: [.isRegularFileKey],
      options: [.skipsHiddenFiles]
    ) else {
      XCTFail("Failed to enumerate Sources/CrossSwiftUIRuntime")
      return
    }

    var violations: [String] = []
    for case let url as URL in enumerator where url.pathExtension == "swift" {
      let text = try String(contentsOf: url, encoding: .utf8)
      let range = NSRange(text.startIndex..., in: text)
      for match in importRegex.matches(in: text, range: range) {
        guard let modRange = Range(match.range(at: 1), in: text) else { continue }
        let mod = String(text[modRange])
        if forbiddenImports.contains(mod) {
          violations.append("\(url.lastPathComponent) imports forbidden module '\(mod)'")
        }
      }
    }
    XCTAssertEqual(violations, [], "CrossSwiftUIRuntime must remain platform-independent")
  }

  func testCompatEnglishAndChineseDocsStayInParity() throws {
    func parseRows(at relPath: String) throws -> [(symbol: String, status: String)] {
      let text = try String(
        contentsOf: repositoryRoot.appendingPathComponent(relPath),
        encoding: .utf8
      )
      var rows: [(String, String)] = []
      for line in text.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("|") else { continue }
        let cells = trimmed
          .split(separator: "|", omittingEmptySubsequences: false)
          .map { $0.trimmingCharacters(in: .whitespaces) }
        guard cells.count >= 3 else { continue }
        let status = cells[2]
        guard status == "supported" || status == "partial" || status == "missing" else { continue }
        guard let start = cells[1].firstIndex(of: "`"),
              let end = cells[1][cells[1].index(after: start)...].firstIndex(of: "`")
        else { continue }
        rows.append((String(cells[1][cells[1].index(after: start)..<end]), status))
      }
      return rows
    }

    let enRows = try parseRows(at: "docs/COMPAT.md")
    let zhRows = try parseRows(at: "docs/COMPAT-ZH.md")
    XCTAssertEqual(enRows.count, zhRows.count, "Row count mismatch between COMPAT.md and COMPAT-ZH.md")
    for (en, zh) in zip(enRows, zhRows) {
      XCTAssertEqual(en.symbol, zh.symbol, "Symbol order/name drift between COMPAT.md and COMPAT-ZH.md")
      XCTAssertEqual(en.status, zh.status, "Status drift for '\(en.symbol)' between COMPAT.md and COMPAT-ZH.md")
    }
  }

  func testCrossXcodeBuildEnforcesWindowsSafeDirectoryWalkAndEnvironmentAccess() throws {
    let sourceDir = repositoryRoot.appendingPathComponent("Sources/CrossXcodeBuild")
    let swiftFiles = DirectoryWalker.collectFiles(under: sourceDir, withExtension: "swift")
    XCTAssertFalse(swiftFiles.isEmpty)

    var skipViolations: [String] = []
    var envViolations: [String] = []

    for url in swiftFiles {
      let text = try String(contentsOf: url, encoding: .utf8)
      let strippedComments = SwiftSourceUtilities.stripCommentsPreservingStrings(text)
      if strippedComments.contains(".skipDescendants(") {
        skipViolations.append(url.lastPathComponent)
      }
      if url.lastPathComponent != "ProcessRunner.swift" {
        let codeOutsideTemplates = stripSwiftStringLiterals(strippedComments)
        if codeOutsideTemplates.contains("ProcessInfo.processInfo.environment") {
          envViolations.append(url.lastPathComponent)
        }
      }
    }

    XCTAssertEqual(
      skipViolations,
      [],
      "Use DirectoryWalker instead of FileManager.enumerator.skipDescendants() (broken on Windows): \(skipViolations)"
    )
    XCTAssertEqual(
      envViolations,
      [],
      "Use ProcessRunner.environmentValue(_:) instead of ProcessInfo.processInfo.environment directly (case-sensitive on Windows): \(envViolations)"
    )
  }

  func testCrossSwiftUIHasNoLegacyBackendSelectionOrGTK3References() throws {
    let sourceDir = repositoryRoot.appendingPathComponent("Sources/CrossSwiftUI")
    let swiftFiles = DirectoryWalker.collectFiles(under: sourceDir, withExtension: "swift")
    XCTAssertFalse(swiftFiles.isEmpty)

    var violations: [String] = []
    for url in swiftFiles {
      let text = try String(contentsOf: url, encoding: .utf8)
      let code = SwiftSourceUtilities.stripCommentsPreservingStrings(text)
      if code.contains(#"environment["CROSS_SWIFTUI_BACKEND"]"#) || code.contains("CGTK3") {
        violations.append(url.lastPathComponent)
      }
    }
    XCTAssertEqual(
      violations,
      [],
      "CrossSwiftUI must not reference legacy CROSS_SWIFTUI_BACKEND selection or CGTK3: \(violations)"
    )
  }

  func testMainActorXCTestCasesUseAsyncTestMethods() throws {
    let testsDir = repositoryRoot.appendingPathComponent("Tests")
    let swiftFiles = DirectoryWalker.collectFiles(under: testsDir, withExtension: "swift")
    XCTAssertFalse(swiftFiles.isEmpty)

    var violations: [String] = []
    for url in swiftFiles {
      let text = try String(contentsOf: url, encoding: .utf8)
      let lines = text.components(separatedBy: .newlines)
      var inMainActorTestClass = false
      var pendingMainActor = false
      for (idx, line) in lines.enumerated() {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("@MainActor"), trimmed.contains("class "), trimmed.contains("XCTestCase") {
          inMainActorTestClass = true
          pendingMainActor = false
          continue
        }
        if trimmed == "@MainActor" {
          pendingMainActor = true
          continue
        }
        if pendingMainActor, trimmed.contains("class "), trimmed.contains("XCTestCase") {
          inMainActorTestClass = true
          pendingMainActor = false
          continue
        }
        if pendingMainActor, trimmed.hasPrefix("func test") {
          if !trimmed.contains("async") {
            violations.append("\(url.lastPathComponent):\(idx + 1): \(trimmed)")
          }
          pendingMainActor = false
          continue
        }
        if trimmed.hasPrefix("@MainActor"), trimmed.contains("func test") {
          if !trimmed.contains("async") {
            violations.append("\(url.lastPathComponent):\(idx + 1): \(trimmed)")
          }
          pendingMainActor = false
          continue
        }
        if trimmed.hasPrefix("final class ") || trimmed.hasPrefix("class ") {
          inMainActorTestClass = false
        }
        if inMainActorTestClass, trimmed.hasPrefix("func test"), !trimmed.contains("async") {
          violations.append("\(url.lastPathComponent):\(idx + 1): \(trimmed)")
        }
        if !trimmed.isEmpty, !trimmed.hasPrefix("@"), !trimmed.hasPrefix("//") {
          pendingMainActor = false
        }
      }
    }
    XCTAssertEqual(
      violations,
      [],
      "@MainActor XCTestCase test methods must be async for swift-corelibs-xctest on Linux/Windows: \(violations)"
    )
  }

  /// Replaces single-line and multiline Swift string literals with empty quotes so
  /// static governance checks inspect host code rather than embedded code templates.
  private func stripSwiftStringLiterals(_ text: String) -> String {
    let chars = Array(text)
    let count = chars.count
    var out: [Character] = []
    out.reserveCapacity(count)
    var i = 0
    while i < count {
      if i + 2 < count && chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
        i += 3
        while i + 2 < count {
          if chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
            i += 3
            break
          }
          i += 1
        }
        out.append(contentsOf: "\"\"")
        continue
      }
      if chars[i] == "\"" {
        i += 1
        while i < count {
          if chars[i] == "\\" && i + 1 < count {
            i += 2
            continue
          }
          if chars[i] == "\"" {
            i += 1
            break
          }
          i += 1
        }
        out.append(contentsOf: "\"\"")
        continue
      }
      out.append(chars[i])
      i += 1
    }
    return String(out)
  }
}
