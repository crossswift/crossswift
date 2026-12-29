import Foundation
import UIParity
import XCTest

final class GalleryInventoryTests: XCTestCase {
  // MARK: - Repository Drift Detection

  func testStandardInventoryMatchesRepositoryEnumsAndViews() throws {
    let root = repositoryRootURL()
    let desktopDir = "Examples/DesktopUIGallery/DesktopUIGallery"
    let mobileDir = "Examples/MobileUIGallery/Sources"

    let desktopRootSource = try readFile(root, relativePath: "\(desktopDir)/GalleryRootView.swift")
    let actualDesktopItems = SwiftSourceScanner.parseEnumCases(
      named: "GalleryItem",
      in: desktopRootSource
    )
    XCTAssertEqual(actualDesktopItems.count, 25, "Expected 25 Desktop GalleryItem cases")
    XCTAssertEqual(GalleryInventory.standard.desktopItemIDs, actualDesktopItems)

    let mobileModelsSource = try readFile(root, relativePath: "\(mobileDir)/Catalog/CatalogModels.swift")
    let actualMobileComponents = SwiftSourceScanner.parseEnumCases(
      named: "CatalogComponentKind",
      in: mobileModelsSource
    )
    XCTAssertEqual(actualMobileComponents.count, 13, "Expected 13 Mobile CatalogComponentKind cases")
    XCTAssertEqual(GalleryInventory.standard.mobileComponentIDs, actualMobileComponents)

    let desktopViews = try scanViews(in: root, relativeDirectory: desktopDir, gallery: .desktop)
    let mobileViews = try scanViews(in: root, relativeDirectory: mobileDir, gallery: .mobile)
    XCTAssertEqual(desktopViews.count, 29, "Expected 29 Desktop SwiftUI Views from source")
    XCTAssertEqual(mobileViews.count, 15, "Expected 15 Mobile SwiftUI Views from source")
    let actualViews = desktopViews + mobileViews

    // Sanity-check that private and generic views are discovered from source.
    XCTAssertTrue(actualViews.contains { $0.gallery == .desktop && $0.typeName == "GallerySection" && $0.isGeneric })
    XCTAssertTrue(actualViews.contains { $0.gallery == .desktop && $0.typeName == "EnvironmentCounterBadge" && $0.isPrivate })
    XCTAssertTrue(actualViews.contains { $0.gallery == .mobile && $0.typeName == "GalleryRootView" && $0.isPrivate })
    XCTAssertTrue(actualViews.contains { $0.gallery == .mobile && $0.typeName == "GlassShowcase" && $0.isPrivate })
    XCTAssertTrue(actualViews.contains { $0.gallery == .mobile && $0.typeName == "GalleryIconBadge" && $0.isGeneric })
    XCTAssertEqual(GalleryInventory.standard.views(in: .desktop).count, 29)
    XCTAssertEqual(GalleryInventory.standard.views(in: .mobile).count, 15)

    let issues = GalleryInventory.standard.validate(
      expectedDesktopItems: actualDesktopItems,
      expectedMobileComponents: actualMobileComponents,
      expectedViews: actualViews
    )
    XCTAssertEqual(issues, [], "Inventory drifted from repository sources: \(issues)")
    XCTAssertNoThrow(
      try GalleryInventory.standard.assertValid(
        expectedDesktopItems: actualDesktopItems,
        expectedMobileComponents: actualMobileComponents,
        expectedViews: actualViews
      )
    )

    // Verify every referenced source file actually exists in the repository.
    let referencedFiles = Set(
      GalleryInventory.standard.views.map(\.sourceFile)
        + GalleryInventory.standard.specs.map(\.sourceFile)
    )
    for relativePath in referencedFiles.sorted() {
      let fullPath = root.appendingPathComponent(relativePath).path
      XCTAssertTrue(
        FileManager.default.fileExists(atPath: fullPath),
        "Referenced source file does not exist: \(relativePath)"
      )
    }
  }

  // MARK: - State Setup, Interaction, and Platform Coverage

  func testDistinguishesInitialSetupFromInteractionsAndCoversTraits() {
    let inventory = GalleryInventory.standard

    for gallery in GalleryKind.allCases {
      let initialSpecs = inventory.specs(matching: GalleryQuery(gallery: gallery, setupMode: .initialOnly))
      let interactiveSpecs = inventory.specs(matching: GalleryQuery(gallery: gallery, setupMode: .interactive))
      XCTAssertFalse(initialSpecs.isEmpty, "Expected initialOnly specs for \(gallery.rawValue)")
      XCTAssertFalse(interactiveSpecs.isEmpty, "Expected interactive specs for \(gallery.rawValue)")
      XCTAssertTrue(initialSpecs.allSatisfy { $0.isConfigurableAtInitOnly && $0.interactions.isEmpty })
      XCTAssertTrue(interactiveSpecs.allSatisfy { !$0.isConfigurableAtInitOnly && !$0.interactions.isEmpty })
    }

    let coveredTraits = Set(inventory.specs.flatMap(\.traits))
    let requiredTraits: Set<GalleryStateTrait> = [
      .resting, .hover, .focus, .pressed, .selected, .toggled, .disabled,
      .error, .loading, .empty, .keyboard, .overlay, .gesture, .animated,
      .adaptive, .persistence, .liquidGlass,
    ]
    XCTAssertTrue(
      requiredTraits.isSubset(of: coveredTraits),
      "Missing traits: \(requiredTraits.subtracting(coveredTraits))"
    )

    // Init-only fallback states should not falsely inherit a deep-link launch route.
    XCTAssertNil(inventory.spec(id: "mobile/flows/release/detail/not-found")?.initialState.launchRoute)
    XCTAssertNil(inventory.spec(id: "mobile/flows/subtask/inspector/not-found")?.initialState.launchRoute)
    XCTAssertEqual(
      inventory.spec(id: "mobile/flows/validated-form/form/prefilled-errors")?.initialState.launchRoute,
      "GALLERY_FLOW_SUBPAGE=form-error"
    )
  }

  // MARK: - Platform Matrix & Cross-Gallery Linux Assertions

  func testPlatformMatrixExcludesAndroidAndSpansLinuxAcrossBothGalleries() throws {
    let inventory = GalleryInventory.standard

    XCTAssertEqual(
      Set(ParityPlatform.allCases),
      Set([.macOS27, .iOS27, .windows, .linux, .harmonyPC, .harmonyOS])
    )
    XCTAssertEqual(GalleryKind.desktop.referencePlatform, .macOS27)
    XCTAssertEqual(
      Set(GalleryKind.desktop.defaultTargetPlatforms),
      Set([.windows, .linux, .harmonyPC])
    )
    XCTAssertEqual(GalleryKind.mobile.referencePlatform, .iOS27)
    XCTAssertEqual(
      Set(GalleryKind.mobile.defaultTargetPlatforms),
      Set([.linux, .harmonyOS])
    )

    let desktopSpecs = inventory.specs(in: .desktop)
    let mobileSpecs = inventory.specs(in: .mobile)
    XCTAssertFalse(desktopSpecs.isEmpty)
    XCTAssertFalse(mobileSpecs.isEmpty)

    for spec in desktopSpecs {
      XCTAssertEqual(spec.referencePlatform, .macOS27, "Unexpected desktop reference on \(spec.id)")
      XCTAssertEqual(
        Set(spec.targetPlatforms),
        Set([.windows, .linux, .harmonyPC]),
        "Desktop spec \(spec.id) must target exactly Windows, Linux, HarmonyOS PC"
      )
      XCTAssertEqual(spec.targetPlatforms.count, 3)
    }

    for spec in mobileSpecs {
      XCTAssertEqual(spec.referencePlatform, .iOS27, "Unexpected mobile reference on \(spec.id)")
      XCTAssertEqual(
        Set(spec.targetPlatforms),
        Set([.linux, .harmonyOS]),
        "Mobile spec \(spec.id) must target exactly Linux and HarmonyOS"
      )
      XCTAssertEqual(spec.targetPlatforms.count, 2)
    }

    // Linux must span both Desktop and Mobile galleries with full catalog coverage.
    let linuxSpecs = inventory.specs(matching: GalleryQuery(targetPlatform: .linux))
    let linuxDesktop = linuxSpecs.filter { $0.gallery == .desktop }
    let linuxMobile = linuxSpecs.filter { $0.gallery == .mobile }
    XCTAssertEqual(linuxSpecs.count, inventory.specs.count)
    XCTAssertEqual(linuxDesktop.count, desktopSpecs.count)
    XCTAssertEqual(linuxMobile.count, mobileSpecs.count)
    XCTAssertEqual(Set(linuxDesktop.compactMap(\.itemID)), Set(inventory.desktopItemIDs))
    XCTAssertEqual(Set(linuxMobile.compactMap(\.itemID)), Set(inventory.mobileComponentIDs))

    // Windows & HarmonyOS PC are desktop-only; HarmonyOS is mobile-only.
    let windowsSpecs = inventory.specs(matching: GalleryQuery(targetPlatform: .windows))
    let harmonyPCSpecs = inventory.specs(matching: GalleryQuery(targetPlatform: .harmonyPC))
    let harmonyMobileSpecs = inventory.specs(matching: GalleryQuery(targetPlatform: .harmonyOS))
    XCTAssertEqual(windowsSpecs.count, desktopSpecs.count)
    XCTAssertTrue(windowsSpecs.allSatisfy { $0.gallery == .desktop })
    XCTAssertEqual(harmonyPCSpecs.count, desktopSpecs.count)
    XCTAssertTrue(harmonyPCSpecs.allSatisfy { $0.gallery == .desktop })
    XCTAssertEqual(harmonyMobileSpecs.count, mobileSpecs.count)
    XCTAssertTrue(harmonyMobileSpecs.allSatisfy { $0.gallery == .mobile })

    // No Android branches, targets, or descriptions remain in exported JSON.
    let exported = try XCTUnwrap(String(data: try inventory.jsonData(prettyPrinted: false), encoding: .utf8))
    XCTAssertFalse(exported.localizedCaseInsensitiveContains("android"))
  }

  // MARK: - Global Case Lookup & ID Integrity

  func testGlobalCaseLookupAndIDIntegrity() {
    let inventory = GalleryInventory.standard

    XCTAssertEqual(inventory.allSpecIDs.count, inventory.specs.count)
    XCTAssertEqual(Set(inventory.allSpecIDs).count, inventory.specs.count)
    XCTAssertEqual(inventory.specsByID.count, inventory.specs.count)
    XCTAssertNil(GalleryInventory.spec(id: "desktop/does-not-exist/control/state"))
    XCTAssertNil(GalleryInventory.view(id: "mobile/view/does-not-exist"))

    for spec in inventory.specs {
      XCTAssertTrue(GalleryInventory.isValidASCIIIdentifier(spec.id), "Invalid ASCII spec ID: \(spec.id)")
      XCTAssertTrue(
        spec.id.hasPrefix("\(spec.gallery.rawValue)/"),
        "Spec ID missing gallery prefix: \(spec.id)"
      )
      XCTAssertTrue(
        spec.id.hasSuffix("/\(spec.control)/\(spec.state)"),
        "Spec ID missing control/state suffix: \(spec.id)"
      )
      XCTAssertEqual(GalleryInventory.spec(id: spec.id), spec)
      XCTAssertEqual(inventory.spec(id: spec.id), spec)
      XCTAssertEqual(inventory.specsByID[spec.id], spec)
    }

    let viewIDs = inventory.views.map(\.id)
    XCTAssertEqual(Set(viewIDs).count, inventory.views.count)
    for view in inventory.views {
      XCTAssertTrue(GalleryInventory.isValidASCIIIdentifier(view.id), "Invalid ASCII view ID: \(view.id)")
      XCTAssertTrue(
        view.id.hasPrefix("\(view.gallery.rawValue)/view/"),
        "View ID missing gallery/view prefix: \(view.id)"
      )
      XCTAssertEqual(GalleryInventory.view(id: view.id), view)
      XCTAssertEqual(inventory.view(id: view.id), view)
    }
  }

  // MARK: - Mobile Liquid Glass Explicit Exclusion

  func testMobileLiquidGlassCanBeExcludedCleanly() {
    let inventory = GalleryInventory.standard
    let glassSpecs = inventory.mobileLiquidGlassSpecs()
    XCTAssertEqual(glassSpecs.count, 5)
    XCTAssertTrue(glassSpecs.allSatisfy { $0.gallery == .mobile && $0.isMobileLiquidGlass })
    XCTAssertTrue(glassSpecs.allSatisfy {
      $0.referencePlatform == .iOS27 && Set($0.targetPlatforms) == Set([.linux, .harmonyOS])
    })

    let glassViews = Set(glassSpecs.map(\.viewName))
    XCTAssertEqual(glassViews, Set(["GlassShowcase", "ComponentDetailView", "GalleryPillBadge"]))

    let mobileCoreSpecs = inventory.specs(in: .mobile, excludeMobileLiquidGlass: true)
    XCTAssertFalse(mobileCoreSpecs.isEmpty)
    XCTAssertTrue(mobileCoreSpecs.allSatisfy { !$0.isMobileLiquidGlass })
    XCTAssertEqual(
      mobileCoreSpecs.count + glassSpecs.count,
      inventory.specs(in: .mobile).count
    )

    // Excluding Mobile Liquid Glass must NOT exclude regular controls on the same pages.
    let regularMobileButtons = inventory.specs(
      forItem: "buttons",
      in: .mobile,
      excludeMobileLiquidGlass: true
    )
    XCTAssertEqual(
      Set(regularMobileButtons.map(\.id)),
      Set([
        "mobile/catalog/buttons/stage/default",
        "mobile/catalog/buttons/inspector/loading",
        "mobile/catalog/buttons/inspector/disabled-compact-danger",
        "mobile/catalog/buttons/api-usage/collapse-and-copy",
      ])
    )
    let regularPillSpecs = inventory.specs(
      forView: "GalleryPillBadge",
      in: .mobile,
      excludeMobileLiquidGlass: true
    )
    XCTAssertEqual(
      Set(regularPillSpecs.map(\.id)),
      Set([
        "mobile/shared/pill-badge/pill/text-only",
        "mobile/shared/pill-badge/pill/with-icon",
      ])
    )

    // Excluding Mobile Liquid Glass must still retain every CatalogComponentKind.
    let coveredMobileComponents = Set(mobileCoreSpecs.compactMap(\.itemID))
    XCTAssertEqual(coveredMobileComponents, Set(inventory.mobileComponentIDs))

    let coreInventory = inventory.filtered(matching: GalleryQuery(excludeMobileLiquidGlass: true))
    XCTAssertNil(coreInventory.view(gallery: .mobile, typeName: "GlassShowcase"))
    XCTAssertNotNil(coreInventory.view(gallery: .mobile, typeName: "ComponentDetailView"))
    XCTAssertNotNil(coreInventory.view(gallery: .mobile, typeName: "GalleryPillBadge"))
    XCTAssertEqual(coreInventory.desktopItemIDs, inventory.desktopItemIDs)
    XCTAssertEqual(coreInventory.mobileComponentIDs, inventory.mobileComponentIDs)
    XCTAssertEqual(coreInventory.validate(), [])

    let glassOnlyInventory = inventory.filtered(
      matching: GalleryQuery(requiredExclusions: [.mobileLiquidGlass])
    )
    XCTAssertEqual(glassOnlyInventory.specs, glassSpecs)
    XCTAssertEqual(glassOnlyInventory.validate(requireNonLiquidGlassMobileCoverage: false), [])
  }

  // MARK: - Queries

  func testPublicQueryAPIs() {
    let inventory = GalleryInventory.standard

    let desktopRoot = inventory.view(gallery: .desktop, typeName: "GalleryRootView")
    let mobileRoot = inventory.view(gallery: .mobile, typeName: "GalleryRootView")
    XCTAssertNotNil(desktopRoot)
    XCTAssertNotNil(mobileRoot)
    XCTAssertEqual(desktopRoot?.isPrivate, false)
    XCTAssertEqual(mobileRoot?.isPrivate, true)
    XCTAssertNotEqual(desktopRoot?.id, mobileRoot?.id)

    let desktopButtonSpecs = inventory.specs(forItem: "buttons", in: .desktop)
    XCTAssertGreaterThanOrEqual(desktopButtonSpecs.count, 4)
    XCTAssertTrue(desktopButtonSpecs.allSatisfy { $0.viewName == "ButtonsGalleryView" })

    let mobileButtonAll = inventory.specs(forItem: "buttons", in: .mobile)
    let mobileButtonCore = inventory.specs(
      forItem: "buttons",
      in: .mobile,
      excludeMobileLiquidGlass: true
    )
    XCTAssertGreaterThan(mobileButtonAll.count, mobileButtonCore.count)

    let keyboardSpecs = inventory.specs(matching: GalleryQuery(interactionKind: .keyboard))
    XCTAssertFalse(keyboardSpecs.isEmpty)
    XCTAssertTrue(keyboardSpecs.allSatisfy { spec in
      spec.interactions.contains { $0.kind == .keyboard }
    })

    let harmonySpecs = inventory.specs(matching: GalleryQuery(targetPlatform: .harmonyOS, excludeMobileLiquidGlass: true))
    XCTAssertFalse(harmonySpecs.isEmpty)
    XCTAssertTrue(harmonySpecs.allSatisfy { $0.gallery == .mobile && $0.targetPlatforms.contains(.harmonyOS) })
    XCTAssertTrue(harmonySpecs.allSatisfy { !$0.isMobileLiquidGlass })

    let harmonyPCSpecs = inventory.specs(matching: GalleryQuery(targetPlatform: .harmonyPC))
    XCTAssertFalse(harmonyPCSpecs.isEmpty)
    XCTAssertTrue(harmonyPCSpecs.allSatisfy { $0.gallery == .desktop && $0.targetPlatforms.contains(.harmonyPC) })

    let darkOnlyDesktop = inventory.specs(
      matching: GalleryQuery(gallery: .desktop, appearance: .dark)
    )
    XCTAssertFalse(darkOnlyDesktop.isEmpty)
  }

  // MARK: - Validation Failure Detection

  func testValidationDetectsDuplicatesOmissionsAndMismatches() {
    let validView = GalleryViewRecord(
      id: "desktop/view/sample",
      gallery: .desktop,
      sourceFile: "Examples/DesktopUIGallery/DesktopUIGallery/ControlsGalleryViews.swift",
      typeName: "SampleView",
      role: .itemPage,
      catalogItemID: "buttons"
    )
    let uncoveredView = GalleryViewRecord(
      id: "desktop/view/uncovered",
      gallery: .desktop,
      sourceFile: "Examples/DesktopUIGallery/DesktopUIGallery/ControlsGalleryViews.swift",
      typeName: "UncoveredView",
      role: .helper
    )
    let duplicateSpecA = GalleryStateSpec(
      id: "desktop/sample/control/default",
      gallery: .desktop,
      sourceFile: validView.sourceFile,
      viewName: validView.typeName,
      itemID: "buttons",
      control: "control",
      state: "default",
      summary: "Valid resting state.",
      setupMode: .initialOnly,
      interactions: [],
      traits: [.resting]
    )
    let brokenSpec = GalleryStateSpec(
      id: "desktop/sample/control/default",
      gallery: .desktop,
      sourceFile: validView.sourceFile,
      viewName: "MissingView",
      itemID: "unknownItem",
      control: "Bad Control",
      state: "default",
      summary: "Broken spec with duplicate ID, wrong platforms, and invalid liquid glass.",
      setupMode: .initialOnly,
      interactions: [.tap("button:Go")],
      traits: [.liquidGlass],
      referencePlatform: .iOS27,
      targetPlatforms: [.windows, .linux],
      exclusions: [.mobileLiquidGlass]
    )

    let brokenInventory = GalleryInventory(
      desktopItemIDs: ["buttons"],
      mobileComponentIDs: ["menus"],
      views: [validView, uncoveredView],
      specs: [duplicateSpecA, brokenSpec]
    )

    let issues = brokenInventory.validate(
      expectedDesktopItems: ["buttons", "toggles"],
      expectedMobileComponents: ["menus"]
    )
    let kinds = Set(issues.map(\.kind))
    XCTAssertTrue(kinds.contains(.duplicateSpecID))
    XCTAssertTrue(kinds.contains(.invalidASCIIID))
    XCTAssertTrue(kinds.contains(.invalidIDStructure))
    XCTAssertTrue(kinds.contains(.orphanSpecView))
    XCTAssertTrue(kinds.contains(.uncoveredView))
    XCTAssertTrue(kinds.contains(.setupModeMismatch))
    XCTAssertTrue(kinds.contains(.invalidPlatforms))
    XCTAssertTrue(kinds.contains(.invalidLiquidGlassExclusion))
    XCTAssertTrue(kinds.contains(.missingDesktopItem))
    XCTAssertTrue(kinds.contains(.unexpectedDesktopItem))
    XCTAssertTrue(kinds.contains(.missingMobileComponent))

    XCTAssertThrowsError(try brokenInventory.assertValid()) { error in
      guard case GalleryInventoryError.validationFailed(let reported) = error else {
        XCTFail("Unexpected error: \(error)")
        return
      }
      XCTAssertFalse(reported.isEmpty)
    }
  }

  // MARK: - Codable Export

  func testCodableJSONRoundTrip() throws {
    let standard = GalleryInventory.standard
    let data = try standard.jsonData(prettyPrinted: true)
    let jsonText = try XCTUnwrap(String(data: data, encoding: .utf8))
    XCTAssertTrue(jsonText.contains("\"schemaVersion\" : 1"))
    XCTAssertTrue(jsonText.contains("\"mobile-liquid-glass\""))

    let decoded = try GalleryInventory.decode(from: data)
    XCTAssertEqual(decoded, standard)

    let withoutGlass = standard.filtered(matching: GalleryQuery(excludeMobileLiquidGlass: true))
    let filteredData = try withoutGlass.jsonData(prettyPrinted: false)
    let filteredText = try XCTUnwrap(String(data: filteredData, encoding: .utf8))
    XCTAssertFalse(filteredText.contains("mobile-liquid-glass"))
    XCTAssertEqual(try GalleryInventory.decode(from: filteredData), withoutGlass)
  }

  // MARK: - Portability Hygiene

  func testInventoryFilesContainNoConditionalCompilationDirectives() throws {
    let root = repositoryRootURL()
    let files = [
      "Tools/UIParity/Sources/UIParity/GalleryInventory.swift",
      "Tools/UIParity/Tests/UIParityTests/GalleryInventoryTests.swift",
    ]
    for path in files {
      let content = try readFile(root, relativePath: path)
      let hasDirective = content
        .split(separator: "\n", omittingEmptySubsequences: false)
        .contains { line in
          let trimmed = line.trimmingCharacters(in: .whitespaces)
          return trimmed.hasPrefix("#if ")
            || trimmed.hasPrefix("#elseif ")
            || trimmed == "#else"
            || trimmed == "#endif"
        }
      XCTAssertFalse(hasDirective, "\(path) must not contain conditional compilation directives")
    }
  }

  // MARK: - Source Scanning Helpers

  private func repositoryRootURL() -> URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent() // UIParityTests
      .deletingLastPathComponent() // Tests
      .deletingLastPathComponent() // UIParity
      .deletingLastPathComponent() // Tools
      .deletingLastPathComponent() // repo root
  }

  private func readFile(_ root: URL, relativePath: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
  }

  private func scanViews(
    in root: URL,
    relativeDirectory: String,
    gallery: GalleryKind
  ) throws -> [GalleryExpectedView] {
    let dirURL = root.appendingPathComponent(relativeDirectory)
    guard let enumerator = FileManager.default.enumerator(atPath: dirURL.path) else {
      XCTFail("Failed to enumerate directory: \(relativeDirectory)")
      return []
    }
    var swiftRelativePaths: [String] = []
    for case let item as String in enumerator where item.hasSuffix(".swift") {
      let normalized = item.replacingOccurrences(of: "\\", with: "/")
      swiftRelativePaths.append("\(relativeDirectory)/\(normalized)")
    }
    swiftRelativePaths.sort()

    var discovered: [GalleryExpectedView] = []
    for relativePath in swiftRelativePaths {
      let source = try readFile(root, relativePath: relativePath)
      discovered += SwiftSourceScanner.parseViewStructs(
        in: source,
        gallery: gallery,
        sourceFile: relativePath
      )
    }
    return discovered
  }
}

// MARK: - Lightweight Swift Source Scanner (Foundation-Only)

private enum SwiftSourceScanner {
  private enum Token: Equatable {
    case ident(String)
    case string(String)
    case punct(Character)
    case newline
  }

  private static let modifierKeywords: Set<String> = [
    "private", "fileprivate", "internal", "public", "open", "final", "indirect", "nonisolated",
  ]

  static func parseEnumCases(named enumName: String, in source: String) -> [String] {
    let tokens = tokenize(source)
    var index = 0
    while index + 1 < tokens.count {
      if tokens[index] == .ident("enum"), tokens[index + 1] == .ident(enumName) {
        index += 2
        while index < tokens.count, tokens[index] != .punct("{") {
          index += 1
        }
        guard index < tokens.count else { return [] }
        index += 1 // enter enum body
        var depth = 1
        var cases: [String] = []
        while index < tokens.count, depth > 0 {
          switch tokens[index] {
          case .punct("{"):
            depth += 1
            index += 1
          case .punct("}"):
            depth -= 1
            index += 1
          case .ident("case") where depth == 1:
            index += 1
            cases += parseEnumCaseLine(tokens, index: &index)
          default:
            index += 1
          }
        }
        return cases
      }
      index += 1
    }
    return []
  }

  private static func parseEnumCaseLine(_ tokens: [Token], index: inout Int) -> [String] {
    var result: [String] = []
    while index < tokens.count {
      while index < tokens.count, tokens[index] == .newline { index += 1 }
      guard index < tokens.count, case .ident(let caseName) = tokens[index] else { break }
      index += 1
      var rawValue = caseName
      if index + 1 < tokens.count, tokens[index] == .punct("="), case .string(let literal) = tokens[index + 1] {
        rawValue = literal
        index += 2
      }
      if index < tokens.count, tokens[index] == .punct("(") {
        skipBalanced(tokens, index: &index, open: "(", close: ")")
      }
      result.append(rawValue)
      if index < tokens.count, tokens[index] == .punct(",") {
        index += 1
        continue
      }
      break
    }
    return result
  }

  static func parseViewStructs(
    in source: String,
    gallery: GalleryKind,
    sourceFile: String
  ) -> [GalleryExpectedView] {
    let tokens = tokenize(source)
    var views: [GalleryExpectedView] = []
    var index = 0

    while index < tokens.count {
      guard tokens[index] == .ident("struct") else {
        index += 1
        continue
      }

      // Inspect preceding modifiers/attributes on this declaration.
      var isPrivate = false
      var back = index - 1
      while back >= 0 {
        switch tokens[back] {
        case .newline:
          back -= 1
        case .ident(let word) where modifierKeywords.contains(word):
          if word == "private" || word == "fileprivate" { isPrivate = true }
          back -= 1
        case .ident:
          if back >= 1, tokens[back - 1] == .punct("@") {
            back -= 2
          } else {
            back = -1
          }
        default:
          back = -1
        }
      }

      var cursor = index + 1
      while cursor < tokens.count, tokens[cursor] == .newline { cursor += 1 }
      guard cursor < tokens.count, case .ident(let typeName) = tokens[cursor] else {
        index += 1
        continue
      }
      cursor += 1
      while cursor < tokens.count, tokens[cursor] == .newline { cursor += 1 }

      var isGeneric = false
      if cursor < tokens.count, tokens[cursor] == .punct("<") {
        isGeneric = true
        skipBalanced(tokens, index: &cursor, open: "<", close: ">")
        while cursor < tokens.count, tokens[cursor] == .newline { cursor += 1 }
      }

      if cursor < tokens.count, tokens[cursor] == .punct(":") {
        cursor += 1
        var conformanceTokens: [Token] = []
        var angleDepth = 0
        while cursor < tokens.count {
          let token = tokens[cursor]
          if angleDepth == 0, (token == .punct("{") || token == .ident("where") || token == .punct("}")) {
            break
          }
          if token == .punct("<") { angleDepth += 1 }
          if token == .punct(">") { angleDepth = max(0, angleDepth - 1) }
          conformanceTokens.append(token)
          cursor += 1
        }

        if conformsToView(conformanceTokens) {
          views.append(
            GalleryExpectedView(
              gallery: gallery,
              sourceFile: sourceFile,
              typeName: typeName,
              isPrivate: isPrivate,
              isGeneric: isGeneric
            )
          )
        }
      }

      index = max(index + 1, cursor)
    }

    return views
  }

  private static func conformsToView(_ tokens: [Token]) -> Bool {
    var segments: [[String]] = [[]]
    var angleDepth = 0
    for token in tokens {
      switch token {
      case .punct("<"):
        angleDepth += 1
      case .punct(">"):
        angleDepth = max(0, angleDepth - 1)
      case .punct(",") where angleDepth == 0:
        segments.append([])
      case .ident(let word) where angleDepth == 0:
        segments[segments.count - 1].append(word)
      default:
        break
      }
    }
    return segments.contains { $0 == ["View"] || $0 == ["SwiftUI", "View"] }
  }

  private static func skipBalanced(
    _ tokens: [Token],
    index: inout Int,
    open: Character,
    close: Character
  ) {
    guard index < tokens.count, tokens[index] == .punct(open) else { return }
    var depth = 1
    index += 1
    while index < tokens.count, depth > 0 {
      if tokens[index] == .punct(open) {
        depth += 1
      } else if tokens[index] == .punct(close) {
        depth -= 1
      }
      index += 1
    }
  }

  private static func tokenize(_ source: String) -> [Token] {
    let chars = Array(source)
    var tokens: [Token] = []
    var index = 0
    consumeTokens(chars, index: &index, stopOnClosingParen: false, tokens: &tokens)
    return tokens
  }

  private static func consumeTokens(
    _ chars: [Character],
    index: inout Int,
    stopOnClosingParen: Bool,
    tokens: inout [Token]
  ) {
    var parenDepth = stopOnClosingParen ? 1 : 0
    while index < chars.count {
      let ch = chars[index]

      if ch == "\n" {
        if !stopOnClosingParen { tokens.append(.newline) }
        index += 1
        continue
      }

      if ch == " " || ch == "\t" || ch == "\r" {
        index += 1
        continue
      }

      // Line comment
      if ch == "/", index + 1 < chars.count, chars[index + 1] == "/" {
        index += 2
        while index < chars.count, chars[index] != "\n" { index += 1 }
        continue
      }

      // Nested block comment
      if ch == "/", index + 1 < chars.count, chars[index + 1] == "*" {
        index += 2
        var commentDepth = 1
        while index < chars.count, commentDepth > 0 {
          if chars[index] == "/", index + 1 < chars.count, chars[index + 1] == "*" {
            commentDepth += 1
            index += 2
          } else if chars[index] == "*", index + 1 < chars.count, chars[index + 1] == "/" {
            commentDepth -= 1
            index += 2
          } else {
            index += 1
          }
        }
        continue
      }

      // Multiline string literal
      if ch == "\"", index + 2 < chars.count, chars[index + 1] == "\"", chars[index + 2] == "\"" {
        index += 3
        let value = consumeStringBody(chars, index: &index, multiline: true)
        if !stopOnClosingParen { tokens.append(.string(value)) }
        continue
      }

      // Single-line string literal
      if ch == "\"" {
        index += 1
        let value = consumeStringBody(chars, index: &index, multiline: false)
        if !stopOnClosingParen { tokens.append(.string(value)) }
        continue
      }

      if stopOnClosingParen {
        if ch == "(" {
          parenDepth += 1
        } else if ch == ")" {
          parenDepth -= 1
          index += 1
          if parenDepth == 0 { return }
          continue
        }
        index += 1
        continue
      }

      if ch.isLetter || ch == "_" {
        let start = index
        index += 1
        while index < chars.count, chars[index].isLetter || chars[index].isNumber || chars[index] == "_" {
          index += 1
        }
        tokens.append(.ident(String(chars[start..<index])))
        continue
      }

      if ch.isNumber {
        index += 1
        while index < chars.count, chars[index].isNumber || chars[index] == "_" {
          index += 1
        }
        continue
      }

      tokens.append(.punct(ch))
      index += 1
    }
  }

  private static func consumeStringBody(
    _ chars: [Character],
    index: inout Int,
    multiline: Bool
  ) -> String {
    var buffer = ""
    while index < chars.count {
      let ch = chars[index]
      if ch == "\\" {
        if index + 1 < chars.count, chars[index + 1] == "(" {
          index += 2
          var ignored: [Token] = []
          consumeTokens(chars, index: &index, stopOnClosingParen: true, tokens: &ignored)
          continue
        }
        if index + 1 < chars.count {
          buffer.append(chars[index + 1])
          index += 2
          continue
        }
        index += 1
        continue
      }
      if multiline {
        if ch == "\"", index + 2 < chars.count, chars[index + 1] == "\"", chars[index + 2] == "\"" {
          index += 3
          return buffer
        }
      } else if ch == "\"" {
        index += 1
        return buffer
      }
      buffer.append(ch)
      index += 1
    }
    return buffer
  }
}
