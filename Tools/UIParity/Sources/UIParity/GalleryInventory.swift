import Foundation

/// Gallery application represented in the UI parity inventory.
public enum GalleryKind: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case desktop
  case mobile

  /// Native Apple reference platform for this gallery.
  public var referencePlatform: ParityPlatform {
    switch self {
    case .desktop: return .macOS27
    case .mobile: return .iOS27
    }
  }

  /// Exact CrossSwiftUI target platforms compared against the native reference.
  public var defaultTargetPlatforms: [ParityPlatform] {
    switch self {
    case .desktop: return [.windows, .linux, .harmonyPC]
    case .mobile: return [.linux, .harmonyOS]
    }
  }
}

/// Platform identifier used for native reference and target parity runs.
public enum ParityPlatform: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case macOS27 = "macOS27"
  case iOS27 = "iOS27"
  case windows = "Windows"
  case linux = "Linux"
  case harmonyPC = "HarmonyOS PC"
  case harmonyOS = "HarmonyOS"
}

/// Color scheme appearance applicable to a gallery state spec.
public enum ParityAppearance: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case light
  case dark
}

/// Structural role of a SwiftUI `View` type inside a gallery target.
public enum GalleryViewRole: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case root
  case itemPage = "item-page"
  case catalogTab = "catalog-tab"
  case catalogDetail = "catalog-detail"
  case flowTab = "flow-tab"
  case flowScreen = "flow-screen"
  case motionTab = "motion-tab"
  case themeTab = "theme-tab"
  case helper
}

/// Explicit opt-out groups that runners can exclude cleanly without hardcoding spec IDs.
public enum GalleryExclusion: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  /// Mobile Liquid Glass showcase, glass FAB, and glass pill material experiments.
  case mobileLiquidGlass = "mobile-liquid-glass"
}

/// Distinguishes states reachable purely via launch/init parameters from states requiring interaction.
public enum GallerySetupMode: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case initialOnly = "initial-only"
  case interactive
}

/// Fine-grained interaction primitive needed to reach a gallery state after initial mount.
public enum GalleryInteractionKind: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case tap
  case press
  case hover
  case focus
  case textInput = "text-input"
  case keyboard
  case select
  case toggle
  case adjust
  case scroll
  case drag
  case pinch
  case swipe
  case contextMenu = "context-menu"
  case presentOverlay = "present-overlay"
  case dismissOverlay = "dismiss-overlay"
  case waitAsync = "wait-async"
  case resize
}

/// One ordered interaction step required to transition a view into a target state.
public struct GalleryInteraction: Codable, Equatable, Hashable, Sendable {
  public let kind: GalleryInteractionKind
  public let target: String
  public let value: String?

  public init(kind: GalleryInteractionKind, target: String, value: String? = nil) {
    self.kind = kind
    self.target = target
    self.value = value
  }

  public static func tap(_ target: String, value: String? = nil) -> Self {
    .init(kind: .tap, target: target, value: value)
  }

  public static func press(_ target: String, value: String? = nil) -> Self {
    .init(kind: .press, target: target, value: value)
  }

  public static func hover(_ target: String, value: String? = nil) -> Self {
    .init(kind: .hover, target: target, value: value)
  }

  public static func focus(_ target: String, value: String? = nil) -> Self {
    .init(kind: .focus, target: target, value: value)
  }

  public static func textInput(_ target: String, value: String) -> Self {
    .init(kind: .textInput, target: target, value: value)
  }

  public static func keyboard(_ target: String, value: String) -> Self {
    .init(kind: .keyboard, target: target, value: value)
  }

  public static func select(_ target: String, value: String) -> Self {
    .init(kind: .select, target: target, value: value)
  }

  public static func toggle(_ target: String, value: String? = nil) -> Self {
    .init(kind: .toggle, target: target, value: value)
  }

  public static func adjust(_ target: String, value: String) -> Self {
    .init(kind: .adjust, target: target, value: value)
  }

  public static func scroll(_ target: String, value: String? = nil) -> Self {
    .init(kind: .scroll, target: target, value: value)
  }

  public static func drag(_ target: String, value: String? = nil) -> Self {
    .init(kind: .drag, target: target, value: value)
  }

  public static func pinch(_ target: String, value: String? = nil) -> Self {
    .init(kind: .pinch, target: target, value: value)
  }

  public static func swipe(_ target: String, value: String) -> Self {
    .init(kind: .swipe, target: target, value: value)
  }

  public static func contextMenu(_ target: String, value: String? = nil) -> Self {
    .init(kind: .contextMenu, target: target, value: value)
  }

  public static func presentOverlay(_ target: String, value: String? = nil) -> Self {
    .init(kind: .presentOverlay, target: target, value: value)
  }

  public static func dismissOverlay(_ target: String, value: String? = nil) -> Self {
    .init(kind: .dismissOverlay, target: target, value: value)
  }

  public static func waitAsync(_ target: String, value: String? = nil) -> Self {
    .init(kind: .waitAsync, target: target, value: value)
  }

  public static func resize(_ target: String, value: String) -> Self {
    .init(kind: .resize, target: target, value: value)
  }
}

/// Semantic state traits for querying and slicing parity coverage.
public enum GalleryStateTrait: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case resting
  case hover
  case focus
  case pressed
  case selected
  case toggled
  case disabled
  case error
  case loading
  case empty
  case keyboard
  case overlay
  case gesture
  case animated
  case adaptive
  case persistence
  case liquidGlass = "liquid-glass"
}

/// Parameters and launch overrides configurable at initialization time without runtime interaction.
public struct GalleryInitialState: Codable, Equatable, Hashable, Sendable {
  public let launchRoute: String?
  public let parameters: [String: String]

  public init(launchRoute: String? = nil, parameters: [String: String] = [:]) {
    self.launchRoute = launchRoute
    self.parameters = parameters
  }
}

/// Catalog entry for a concrete SwiftUI `View` struct (including private and generic views).
public struct GalleryViewRecord: Codable, Equatable, Hashable, Sendable {
  public let id: String
  public let gallery: GalleryKind
  public let sourceFile: String
  public let typeName: String
  public let role: GalleryViewRole
  public let isPrivate: Bool
  public let isGeneric: Bool
  public let catalogItemID: String?
  public let exclusions: [GalleryExclusion]

  public init(
    id: String,
    gallery: GalleryKind,
    sourceFile: String,
    typeName: String,
    role: GalleryViewRole,
    isPrivate: Bool = false,
    isGeneric: Bool = false,
    catalogItemID: String? = nil,
    exclusions: [GalleryExclusion] = []
  ) {
    self.id = id
    self.gallery = gallery
    self.sourceFile = sourceFile
    self.typeName = typeName
    self.role = role
    self.isPrivate = isPrivate
    self.isGeneric = isGeneric
    self.catalogItemID = catalogItemID
    self.exclusions = exclusions
  }

  public var isMobileLiquidGlass: Bool {
    exclusions.contains(.mobileLiquidGlass)
  }
}

/// Declarative, individually runnable state specification for a gallery view or subcontrol.
/// Specifications describe what to capture and never assert prior execution results.
public struct GalleryStateSpec: Codable, Equatable, Hashable, Sendable {
  public let id: String
  public let gallery: GalleryKind
  public let sourceFile: String
  public let viewName: String
  public let itemID: String?
  public let control: String
  public let state: String
  public let summary: String
  public let setupMode: GallerySetupMode
  public let initialState: GalleryInitialState
  public let interactions: [GalleryInteraction]
  public let traits: [GalleryStateTrait]
  public let appearances: [ParityAppearance]
  public let referencePlatform: ParityPlatform
  public let targetPlatforms: [ParityPlatform]
  public let exclusions: [GalleryExclusion]

  public init(
    id: String,
    gallery: GalleryKind,
    sourceFile: String,
    viewName: String,
    itemID: String? = nil,
    control: String,
    state: String,
    summary: String,
    setupMode: GallerySetupMode,
    initialState: GalleryInitialState = GalleryInitialState(),
    interactions: [GalleryInteraction] = [],
    traits: [GalleryStateTrait],
    appearances: [ParityAppearance] = ParityAppearance.allCases,
    referencePlatform: ParityPlatform? = nil,
    targetPlatforms: [ParityPlatform]? = nil,
    exclusions: [GalleryExclusion] = []
  ) {
    self.id = id
    self.gallery = gallery
    self.sourceFile = sourceFile
    self.viewName = viewName
    self.itemID = itemID
    self.control = control
    self.state = state
    self.summary = summary
    self.setupMode = setupMode
    self.initialState = initialState
    self.interactions = interactions
    self.traits = traits
    self.appearances = appearances
    self.referencePlatform = referencePlatform ?? gallery.referencePlatform
    self.targetPlatforms = targetPlatforms ?? gallery.defaultTargetPlatforms
    self.exclusions = exclusions
  }

  public var isConfigurableAtInitOnly: Bool {
    setupMode == .initialOnly && interactions.isEmpty
  }

  public var isMobileLiquidGlass: Bool {
    exclusions.contains(.mobileLiquidGlass)
  }
}

/// Filter criteria for querying `GalleryInventory` specs and producing filtered snapshots.
public struct GalleryQuery: Equatable, Hashable, Sendable {
  public var gallery: GalleryKind?
  public var viewName: String?
  public var sourceFile: String?
  public var itemID: String?
  public var setupMode: GallerySetupMode?
  public var trait: GalleryStateTrait?
  public var interactionKind: GalleryInteractionKind?
  public var appearance: ParityAppearance?
  public var referencePlatform: ParityPlatform?
  public var targetPlatform: ParityPlatform?
  public var excludedFlags: Set<GalleryExclusion>
  public var requiredExclusions: Set<GalleryExclusion>?

  public init(
    gallery: GalleryKind? = nil,
    viewName: String? = nil,
    sourceFile: String? = nil,
    itemID: String? = nil,
    setupMode: GallerySetupMode? = nil,
    trait: GalleryStateTrait? = nil,
    interactionKind: GalleryInteractionKind? = nil,
    appearance: ParityAppearance? = nil,
    referencePlatform: ParityPlatform? = nil,
    targetPlatform: ParityPlatform? = nil,
    excludedFlags: Set<GalleryExclusion> = [],
    excludeMobileLiquidGlass: Bool = false,
    requiredExclusions: Set<GalleryExclusion>? = nil
  ) {
    self.gallery = gallery
    self.viewName = viewName
    self.sourceFile = sourceFile
    self.itemID = itemID
    self.setupMode = setupMode
    self.trait = trait
    self.interactionKind = interactionKind
    self.appearance = appearance
    self.referencePlatform = referencePlatform
    self.targetPlatform = targetPlatform
    var combinedExclusions = excludedFlags
    if excludeMobileLiquidGlass {
      combinedExclusions.insert(.mobileLiquidGlass)
    }
    self.excludedFlags = combinedExclusions
    self.requiredExclusions = requiredExclusions
  }

  public func matches(_ spec: GalleryStateSpec) -> Bool {
    if let gallery, spec.gallery != gallery { return false }
    if let viewName, spec.viewName != viewName { return false }
    if let sourceFile, spec.sourceFile != sourceFile { return false }
    if let itemID, spec.itemID != itemID { return false }
    if let setupMode, spec.setupMode != setupMode { return false }
    if let trait, !spec.traits.contains(trait) { return false }
    if let interactionKind, !spec.interactions.contains(where: { $0.kind == interactionKind }) {
      return false
    }
    if let appearance, !spec.appearances.contains(appearance) { return false }
    if let referencePlatform, spec.referencePlatform != referencePlatform { return false }
    if let targetPlatform, !spec.targetPlatforms.contains(targetPlatform) { return false }
    if !excludedFlags.isEmpty, spec.exclusions.contains(where: { excludedFlags.contains($0) }) {
      return false
    }
    if let requiredExclusions, !requiredExclusions.isEmpty {
      if !requiredExclusions.isSubset(of: Set(spec.exclusions)) { return false }
    }
    return true
  }
}

/// Source-scanned expectation for a SwiftUI `View` declaration used to detect inventory drift.
public struct GalleryExpectedView: Codable, Equatable, Hashable, Sendable {
  public let gallery: GalleryKind
  public let sourceFile: String
  public let typeName: String
  public let isPrivate: Bool
  public let isGeneric: Bool

  public init(
    gallery: GalleryKind,
    sourceFile: String,
    typeName: String,
    isPrivate: Bool = false,
    isGeneric: Bool = false
  ) {
    self.gallery = gallery
    self.sourceFile = sourceFile
    self.typeName = typeName
    self.isPrivate = isPrivate
    self.isGeneric = isGeneric
  }
}

/// Structured diagnostic returned by `GalleryInventory.validate(...)`.
public struct GalleryValidationIssue: Codable, Equatable, Hashable, Sendable {
  public enum Kind: String, Codable, Equatable, Hashable, Sendable {
    case unsupportedSchemaVersion = "unsupported-schema-version"
    case duplicateViewID = "duplicate-view-id"
    case duplicateViewSymbol = "duplicate-view-symbol"
    case duplicateSpecID = "duplicate-spec-id"
    case duplicateItemID = "duplicate-item-id"
    case invalidASCIIID = "invalid-ascii-id"
    case invalidIDStructure = "invalid-id-structure"
    case emptyField = "empty-field"
    case missingDesktopItem = "missing-desktop-item"
    case unexpectedDesktopItem = "unexpected-desktop-item"
    case missingMobileComponent = "missing-mobile-component"
    case unexpectedMobileComponent = "unexpected-mobile-component"
    case missingExpectedView = "missing-expected-view"
    case unexpectedView = "unexpected-view"
    case viewMetadataMismatch = "view-metadata-mismatch"
    case uncoveredView = "uncovered-view"
    case orphanSpecView = "orphan-spec-view"
    case setupModeMismatch = "setup-mode-mismatch"
    case invalidAppearances = "invalid-appearances"
    case invalidPlatforms = "invalid-platforms"
    case invalidTraits = "invalid-traits"
    case invalidLiquidGlassExclusion = "invalid-liquid-glass-exclusion"
  }

  public let kind: Kind
  public let subjectID: String
  public let detail: String

  public init(kind: Kind, subjectID: String, detail: String) {
    self.kind = kind
    self.subjectID = subjectID
    self.detail = detail
  }
}

/// Error thrown when asserting inventory validity fails.
public enum GalleryInventoryError: Error, Equatable, Sendable {
  case validationFailed([GalleryValidationIssue])
}

/// Complete, traceable, Codable inventory of DesktopUIGallery and MobileUIGallery views and states.
public struct GalleryInventory: Codable, Equatable, Sendable {
  public let schemaVersion: Int
  public let desktopItemIDs: [String]
  public let mobileComponentIDs: [String]
  public let views: [GalleryViewRecord]
  public let specs: [GalleryStateSpec]

  public init(
    schemaVersion: Int = 1,
    desktopItemIDs: [String],
    mobileComponentIDs: [String],
    views: [GalleryViewRecord],
    specs: [GalleryStateSpec]
  ) {
    self.schemaVersion = schemaVersion
    self.desktopItemIDs = desktopItemIDs
    self.mobileComponentIDs = mobileComponentIDs
    self.views = views
    self.specs = specs
  }

  /// Canonical inventory derived directly from `Examples/DesktopUIGallery` and `Examples/MobileUIGallery`.
  public static let standard: GalleryInventory = GalleryInventoryBuilder.buildStandard()

  // MARK: - Querying

  /// Global case lookup by stable ASCII ID against the canonical inventory.
  public static func spec(id: String) -> GalleryStateSpec? {
    standard.spec(id: id)
  }

  /// Global view lookup by stable ASCII ID against the canonical inventory.
  public static func view(id: String) -> GalleryViewRecord? {
    standard.view(id: id)
  }

  /// Ordered list of all state spec IDs in this inventory.
  public var allSpecIDs: [String] {
    specs.map(\.id)
  }

  /// Dictionary indexing state specs by their stable ASCII ID.
  public var specsByID: [String: GalleryStateSpec] {
    Dictionary(specs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  public func spec(id: String) -> GalleryStateSpec? {
    specs.first { $0.id == id }
  }

  public func view(id: String) -> GalleryViewRecord? {
    views.first { $0.id == id }
  }

  public func view(gallery: GalleryKind, typeName: String) -> GalleryViewRecord? {
    views.first { $0.gallery == gallery && $0.typeName == typeName }
  }

  public func views(
    in gallery: GalleryKind? = nil,
    excludeMobileLiquidGlass: Bool = false
  ) -> [GalleryViewRecord] {
    views.filter { view in
      if let gallery, view.gallery != gallery { return false }
      if excludeMobileLiquidGlass, view.isMobileLiquidGlass { return false }
      return true
    }
  }

  public func specs(matching query: GalleryQuery = GalleryQuery()) -> [GalleryStateSpec] {
    specs.filter { query.matches($0) }
  }

  public func specs(
    in gallery: GalleryKind? = nil,
    excludeMobileLiquidGlass: Bool = false
  ) -> [GalleryStateSpec] {
    specs(matching: GalleryQuery(gallery: gallery, excludeMobileLiquidGlass: excludeMobileLiquidGlass))
  }

  public func specs(
    forView viewName: String,
    in gallery: GalleryKind? = nil,
    excludeMobileLiquidGlass: Bool = false
  ) -> [GalleryStateSpec] {
    specs(
      matching: GalleryQuery(
        gallery: gallery,
        viewName: viewName,
        excludeMobileLiquidGlass: excludeMobileLiquidGlass
      )
    )
  }

  public func specs(
    forItem itemID: String,
    in gallery: GalleryKind,
    excludeMobileLiquidGlass: Bool = false
  ) -> [GalleryStateSpec] {
    specs(
      matching: GalleryQuery(
        gallery: gallery,
        itemID: itemID,
        excludeMobileLiquidGlass: excludeMobileLiquidGlass
      )
    )
  }

  public func mobileLiquidGlassSpecs() -> [GalleryStateSpec] {
    specs(
      matching: GalleryQuery(
        gallery: .mobile,
        requiredExclusions: [.mobileLiquidGlass]
      )
    )
  }

  /// Returns a self-consistent filtered inventory snapshot matching `query`.
  public func filtered(matching query: GalleryQuery) -> GalleryInventory {
    let matchedSpecs = specs(matching: query)
    let matchedViewKeys = Set(matchedSpecs.map { ViewKey($0.gallery, $0.sourceFile, $0.viewName) })
    let matchedViews = views.filter { view in
      guard matchedViewKeys.contains(ViewKey(view.gallery, view.sourceFile, view.typeName)) else {
        return false
      }
      if !query.excludedFlags.isEmpty,
        view.exclusions.contains(where: { query.excludedFlags.contains($0) })
      {
        return false
      }
      return true
    }
    let matchedDesktopItems = Set(matchedSpecs.filter { $0.gallery == .desktop }.compactMap(\.itemID))
    let matchedMobileComponents = Set(matchedSpecs.filter { $0.gallery == .mobile }.compactMap(\.itemID))
    return GalleryInventory(
      schemaVersion: schemaVersion,
      desktopItemIDs: desktopItemIDs.filter { matchedDesktopItems.contains($0) },
      mobileComponentIDs: mobileComponentIDs.filter { matchedMobileComponents.contains($0) },
      views: matchedViews,
      specs: matchedSpecs
    )
  }

  // MARK: - Codable Export & Decode

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted {
      formatting.insert(.prettyPrinted)
    }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }

  public static func decode(from data: Data) throws -> GalleryInventory {
    try JSONDecoder().decode(GalleryInventory.self, from: data)
  }

  // MARK: - Validation

  /// Validates ID format, duplicates, cross-references, setup invariants, and optional source drift.
  public func validate(
    expectedDesktopItems: [String]? = nil,
    expectedMobileComponents: [String]? = nil,
    expectedViews: [GalleryExpectedView]? = nil,
    requireNonLiquidGlassMobileCoverage: Bool = true
  ) -> [GalleryValidationIssue] {
    var issues: [GalleryValidationIssue] = []

    if schemaVersion != 1 {
      issues.append(
        .init(
          kind: .unsupportedSchemaVersion,
          subjectID: "schemaVersion",
          detail: "Expected schemaVersion 1, got \(schemaVersion)"
        )
      )
    }

    validateItemList(
      desktopItemIDs,
      expected: expectedDesktopItems,
      missingKind: .missingDesktopItem,
      unexpectedKind: .unexpectedDesktopItem,
      label: "desktopItemIDs",
      issues: &issues
    )
    validateItemList(
      mobileComponentIDs,
      expected: expectedMobileComponents,
      missingKind: .missingMobileComponent,
      unexpectedKind: .unexpectedMobileComponent,
      label: "mobileComponentIDs",
      issues: &issues
    )

    var seenViewIDs: Set<String> = []
    var viewsByKey: [ViewKey: GalleryViewRecord] = [:]
    for view in views {
      if !Self.isValidASCIIIdentifier(view.id) {
        issues.append(
          .init(kind: .invalidASCIIID, subjectID: view.id, detail: "View ID must be lowercase ASCII")
        )
      }
      if !view.id.hasPrefix("\(view.gallery.rawValue)/view/") {
        issues.append(
          .init(
            kind: .invalidIDStructure,
            subjectID: view.id,
            detail: "View ID must start with \(view.gallery.rawValue)/view/"
          )
        )
      }
      if !seenViewIDs.insert(view.id).inserted {
        issues.append(
          .init(kind: .duplicateViewID, subjectID: view.id, detail: "Duplicate view ID")
        )
      }
      if view.sourceFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || view.typeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        issues.append(
          .init(kind: .emptyField, subjectID: view.id, detail: "View sourceFile/typeName must be non-empty")
        )
      }
      if view.gallery == .desktop, view.isMobileLiquidGlass {
        issues.append(
          .init(
            kind: .invalidLiquidGlassExclusion,
            subjectID: view.id,
            detail: "Desktop views cannot carry mobileLiquidGlass exclusion"
          )
        )
      }
      let key = ViewKey(view.gallery, view.sourceFile, view.typeName)
      if viewsByKey.updateValue(view, forKey: key) != nil {
        issues.append(
          .init(
            kind: .duplicateViewSymbol,
            subjectID: view.id,
            detail: "Duplicate view symbol \(view.gallery.rawValue):\(view.sourceFile):\(view.typeName)"
          )
        )
      }
    }

    if let expectedViews {
      var expectedByKey: [ViewKey: GalleryExpectedView] = [:]
      for expected in expectedViews {
        let key = ViewKey(expected.gallery, expected.sourceFile, expected.typeName)
        expectedByKey[key] = expected
        guard let actual = viewsByKey[key] else {
          issues.append(
            .init(
              kind: .missingExpectedView,
              subjectID: "\(expected.gallery.rawValue)/\(expected.typeName)",
              detail: "Missing view \(expected.typeName) from \(expected.sourceFile)"
            )
          )
          continue
        }
        if actual.isPrivate != expected.isPrivate || actual.isGeneric != expected.isGeneric {
          issues.append(
            .init(
              kind: .viewMetadataMismatch,
              subjectID: actual.id,
              detail: "Expected private=\(expected.isPrivate), generic=\(expected.isGeneric) for \(expected.typeName)"
            )
          )
        }
      }
      for (key, actual) in viewsByKey where expectedByKey[key] == nil {
        issues.append(
          .init(
            kind: .unexpectedView,
            subjectID: actual.id,
            detail: "Inventory view \(actual.typeName) in \(actual.sourceFile) not found in source"
          )
        )
      }
    }

    let desktopItemSet = Set(expectedDesktopItems ?? desktopItemIDs)
    let mobileComponentSet = Set(expectedMobileComponents ?? mobileComponentIDs)
    var seenSpecIDs: Set<String> = []
    var coveredViewKeys: Set<ViewKey> = []
    var coveredDesktopItems: Set<String> = []
    var coveredMobileComponents: Set<String> = []
    var coveredMobileNonGlassComponents: Set<String> = []

    for spec in specs {
      if !Self.isValidASCIIIdentifier(spec.id) {
        issues.append(
          .init(kind: .invalidASCIIID, subjectID: spec.id, detail: "Spec ID must be lowercase ASCII")
        )
      }
      if !spec.id.hasPrefix("\(spec.gallery.rawValue)/")
        || !spec.id.hasSuffix("/\(spec.control)/\(spec.state)")
      {
        issues.append(
          .init(
            kind: .invalidIDStructure,
            subjectID: spec.id,
            detail: "Spec ID must start with \(spec.gallery.rawValue)/ and end with /\(spec.control)/\(spec.state)"
          )
        )
      }
      if !seenSpecIDs.insert(spec.id).inserted {
        issues.append(
          .init(kind: .duplicateSpecID, subjectID: spec.id, detail: "Duplicate spec ID")
        )
      }
      if !Self.isValidASCIIIdentifier(spec.control) || !Self.isValidASCIIIdentifier(spec.state) {
        issues.append(
          .init(
            kind: .invalidASCIIID,
            subjectID: spec.id,
            detail: "Control and state slugs must be lowercase ASCII"
          )
        )
      }
      if spec.sourceFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || spec.viewName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || spec.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        issues.append(
          .init(kind: .emptyField, subjectID: spec.id, detail: "Spec sourceFile/viewName/summary cannot be empty")
        )
      }

      let viewKey = ViewKey(spec.gallery, spec.sourceFile, spec.viewName)
      if let viewRecord = viewsByKey[viewKey] {
        coveredViewKeys.insert(viewKey)
        if viewRecord.isMobileLiquidGlass, !spec.isMobileLiquidGlass {
          issues.append(
            .init(
              kind: .invalidLiquidGlassExclusion,
              subjectID: spec.id,
              detail: "Spec for Liquid Glass view \(viewRecord.typeName) must declare mobileLiquidGlass exclusion"
            )
          )
        }
      } else {
        issues.append(
          .init(
            kind: .orphanSpecView,
            subjectID: spec.id,
            detail: "No registered view matches \(spec.gallery.rawValue):\(spec.sourceFile):\(spec.viewName)"
          )
        )
      }

      switch spec.setupMode {
      case .initialOnly:
        if !spec.interactions.isEmpty {
          issues.append(
            .init(
              kind: .setupModeMismatch,
              subjectID: spec.id,
              detail: "initialOnly spec must not declare runtime interactions"
            )
          )
        }
      case .interactive:
        if spec.interactions.isEmpty {
          issues.append(
            .init(
              kind: .setupModeMismatch,
              subjectID: spec.id,
              detail: "interactive spec must declare at least one interaction step"
            )
          )
        }
      }

      if spec.appearances.isEmpty || Set(spec.appearances).count != spec.appearances.count {
        issues.append(
          .init(kind: .invalidAppearances, subjectID: spec.id, detail: "Appearances must be non-empty and unique")
        )
      }

      let expectedTargets = spec.gallery.defaultTargetPlatforms
      if spec.referencePlatform != spec.gallery.referencePlatform
        || spec.targetPlatforms.count != expectedTargets.count
        || Set(spec.targetPlatforms) != Set(expectedTargets)
        || spec.targetPlatforms.contains(spec.referencePlatform)
      {
        issues.append(
          .init(
            kind: .invalidPlatforms,
            subjectID: spec.id,
            detail: "Platforms must match \(spec.gallery.rawValue) reference and exact target set"
          )
        )
      }

      if spec.traits.isEmpty || Set(spec.traits).count != spec.traits.count {
        issues.append(
          .init(kind: .invalidTraits, subjectID: spec.id, detail: "Traits must be non-empty and unique")
        )
      }

      let hasGlassTrait = spec.traits.contains(.liquidGlass)
      let hasGlassExclusion = spec.isMobileLiquidGlass
      if hasGlassTrait != hasGlassExclusion || (hasGlassExclusion && spec.gallery != .mobile) {
        issues.append(
          .init(
            kind: .invalidLiquidGlassExclusion,
            subjectID: spec.id,
            detail: "liquidGlass trait and mobileLiquidGlass exclusion must align on mobile specs"
          )
        )
      }

      if let itemID = spec.itemID {
        switch spec.gallery {
        case .desktop:
          if desktopItemSet.contains(itemID) {
            coveredDesktopItems.insert(itemID)
          } else {
            issues.append(
              .init(kind: .unexpectedDesktopItem, subjectID: spec.id, detail: "Unknown desktop item \(itemID)")
            )
          }
        case .mobile:
          if mobileComponentSet.contains(itemID) {
            coveredMobileComponents.insert(itemID)
            if !spec.isMobileLiquidGlass {
              coveredMobileNonGlassComponents.insert(itemID)
            }
          } else {
            issues.append(
              .init(kind: .unexpectedMobileComponent, subjectID: spec.id, detail: "Unknown mobile component \(itemID)")
            )
          }
        }
      }
    }

    for view in views {
      let key = ViewKey(view.gallery, view.sourceFile, view.typeName)
      if !coveredViewKeys.contains(key) {
        issues.append(
          .init(kind: .uncoveredView, subjectID: view.id, detail: "View \(view.typeName) has no state specs")
        )
      }
      if let itemID = view.catalogItemID {
        switch view.gallery {
        case .desktop:
          if !desktopItemSet.contains(itemID) {
            issues.append(
              .init(kind: .unexpectedDesktopItem, subjectID: view.id, detail: "Unknown desktop catalogItemID \(itemID)")
            )
          }
        case .mobile:
          if !mobileComponentSet.contains(itemID) {
            issues.append(
              .init(
                kind: .unexpectedMobileComponent,
                subjectID: view.id,
                detail: "Unknown mobile catalogItemID \(itemID)"
              )
            )
          }
        }
      }
    }

    for item in (expectedDesktopItems ?? desktopItemIDs) where !coveredDesktopItems.contains(item) {
      issues.append(
        .init(kind: .missingDesktopItem, subjectID: item, detail: "Desktop GalleryItem \(item) has no state specs")
      )
    }
    for component in (expectedMobileComponents ?? mobileComponentIDs) {
      if !coveredMobileComponents.contains(component) {
        issues.append(
          .init(
            kind: .missingMobileComponent,
            subjectID: component,
            detail: "Mobile CatalogComponentKind \(component) has no state specs"
          )
        )
      } else if requireNonLiquidGlassMobileCoverage, !coveredMobileNonGlassComponents.contains(component) {
        issues.append(
          .init(
            kind: .missingMobileComponent,
            subjectID: component,
            detail: "Mobile CatalogComponentKind \(component) has no non-Liquid-Glass state specs"
          )
        )
      }
    }

    return issues
  }

  public func assertValid(
    expectedDesktopItems: [String]? = nil,
    expectedMobileComponents: [String]? = nil,
    expectedViews: [GalleryExpectedView]? = nil,
    requireNonLiquidGlassMobileCoverage: Bool = true
  ) throws {
    let issues = validate(
      expectedDesktopItems: expectedDesktopItems,
      expectedMobileComponents: expectedMobileComponents,
      expectedViews: expectedViews,
      requireNonLiquidGlassMobileCoverage: requireNonLiquidGlassMobileCoverage
    )
    if !issues.isEmpty {
      throw GalleryInventoryError.validationFailed(issues)
    }
  }

  /// Strict lowercase ASCII identifier: `[a-z0-9][a-z0-9/._-]*` without consecutive slashes or trailing slash.
  public static func isValidASCIIIdentifier(_ value: String) -> Bool {
    guard let first = value.utf8.first,
      (first >= 0x61 && first <= 0x7A) || (first >= 0x30 && first <= 0x39),
      !value.hasSuffix("/"), !value.contains("//")
    else {
      return false
    }
    return value.utf8.allSatisfy { byte in
      (byte >= 0x61 && byte <= 0x7A)
        || (byte >= 0x30 && byte <= 0x39)
        || byte == 0x2F
        || byte == 0x2D
        || byte == 0x2E
        || byte == 0x5F
    }
  }

  private func validateItemList(
    _ actual: [String],
    expected: [String]?,
    missingKind: GalleryValidationIssue.Kind,
    unexpectedKind: GalleryValidationIssue.Kind,
    label: String,
    issues: inout [GalleryValidationIssue]
  ) {
    var seen: Set<String> = []
    for item in actual where !seen.insert(item).inserted {
      issues.append(.init(kind: .duplicateItemID, subjectID: "\(label)/\(item)", detail: "Duplicate item ID \(item)"))
    }
    guard let expected else { return }
    let actualSet = Set(actual)
    let expectedSet = Set(expected)
    for missing in expected where !actualSet.contains(missing) {
      issues.append(.init(kind: missingKind, subjectID: missing, detail: "Missing \(missing) from \(label)"))
    }
    for unexpected in actual where !expectedSet.contains(unexpected) {
      issues.append(.init(kind: unexpectedKind, subjectID: unexpected, detail: "Unexpected \(unexpected) in \(label)"))
    }
  }

  private struct ViewKey: Hashable {
    let gallery: GalleryKind
    let sourceFile: String
    let typeName: String

    init(_ gallery: GalleryKind, _ sourceFile: String, _ typeName: String) {
      self.gallery = gallery
      self.sourceFile = sourceFile
      self.typeName = typeName
    }
  }
}

// MARK: - Data-Driven Standard Inventory Builder

private enum GalleryInventoryBuilder {
  private static let desktopRoot = "Examples/DesktopUIGallery/DesktopUIGallery"
  private static let mobileRoot = "Examples/MobileUIGallery/Sources"

  private enum RouteOverride {
    case inherit
    case none
    case custom(String)
  }

  private struct ViewScope {
    let gallery: GalleryKind
    let sourceFile: String
    let viewName: String
    let itemID: String?
    let basePath: String
    let defaultRoute: String?

    private func resolveRoute(_ route: RouteOverride) -> String? {
      switch route {
      case .inherit: return defaultRoute
      case .none: return nil
      case .custom(let value): return value
      }
    }

    func initial(
      _ control: String,
      _ state: String = "default",
      summary: String,
      route: RouteOverride = .inherit,
      params: [String: String] = [:],
      traits: [GalleryStateTrait] = [.resting],
      appearances: [ParityAppearance] = ParityAppearance.allCases,
      targets: [ParityPlatform]? = nil,
      exclusions: [GalleryExclusion] = []
    ) -> GalleryStateSpec {
      GalleryStateSpec(
        id: "\(basePath)/\(control)/\(state)",
        gallery: gallery,
        sourceFile: sourceFile,
        viewName: viewName,
        itemID: itemID,
        control: control,
        state: state,
        summary: summary,
        setupMode: .initialOnly,
        initialState: GalleryInitialState(launchRoute: resolveRoute(route), parameters: params),
        interactions: [],
        traits: traits,
        appearances: appearances,
        targetPlatforms: targets,
        exclusions: exclusions
      )
    }

    func interactive(
      _ control: String,
      _ state: String,
      summary: String,
      route: RouteOverride = .inherit,
      params: [String: String] = [:],
      interactions: [GalleryInteraction],
      traits: [GalleryStateTrait],
      appearances: [ParityAppearance] = ParityAppearance.allCases,
      targets: [ParityPlatform]? = nil,
      exclusions: [GalleryExclusion] = []
    ) -> GalleryStateSpec {
      GalleryStateSpec(
        id: "\(basePath)/\(control)/\(state)",
        gallery: gallery,
        sourceFile: sourceFile,
        viewName: viewName,
        itemID: itemID,
        control: control,
        state: state,
        summary: summary,
        setupMode: .interactive,
        initialState: GalleryInitialState(launchRoute: resolveRoute(route), parameters: params),
        interactions: interactions,
        traits: traits,
        appearances: appearances,
        targetPlatforms: targets,
        exclusions: exclusions
      )
    }
  }

  private static let desktopItems: [(id: String, slug: String, file: String, viewName: String)] = [
    ("buttons", "buttons", "ControlsGalleryViews.swift", "ButtonsGalleryView"),
    ("toggles", "toggles", "ControlsGalleryViews.swift", "TogglesGalleryView"),
    ("pickers", "pickers", "ControlsGalleryViews.swift", "PickersGalleryView"),
    ("slidersAndSteppers", "sliders-steppers", "ControlsGalleryViews.swift", "SlidersAndSteppersGalleryView"),
    ("textInput", "text-input", "ControlsGalleryViews.swift", "TextInputGalleryView"),
    ("menusAndLinks", "menus-links", "ControlsGalleryViews.swift", "MenusAndLinksGalleryView"),
    ("textAndLabels", "text-labels", "ContentGalleryViews.swift", "TextAndLabelsGalleryView"),
    ("imagesAndSymbols", "images-symbols", "ContentGalleryViews.swift", "ImagesAndSymbolsGalleryView"),
    ("progressAndStatus", "progress-status", "ContentGalleryViews.swift", "ProgressAndStatusGalleryView"),
    ("stacksAndDivider", "stacks-divider", "LayoutGalleryViews.swift", "StacksAndDividerGalleryView"),
    ("grids", "grids", "LayoutGalleryViews.swift", "GridsGalleryView"),
    ("scrollAndLazy", "scroll-lazy", "LayoutGalleryViews.swift", "ScrollAndLazyGalleryView"),
    ("listAndForm", "list-form", "LayoutGalleryViews.swift", "ListAndFormGalleryView"),
    ("adaptiveAndGeometry", "adaptive-geometry", "LayoutGalleryViews.swift", "AdaptiveAndGeometryGalleryView"),
    ("navigationAndTabs", "navigation-tabs", "NavigationGalleryViews.swift", "NavigationAndTabsGalleryView"),
    ("presentation", "presentation", "NavigationGalleryViews.swift", "PresentationGalleryView"),
    ("shapesAndCanvas", "shapes-canvas", "GraphicsGalleryViews.swift", "ShapesAndCanvasGalleryView"),
    ("gradientsAndMaterials", "gradients-materials", "GraphicsGalleryViews.swift", "GradientsAndMaterialsGalleryView"),
    ("gesturesAndAnimation", "gestures-animation", "GraphicsGalleryViews.swift", "GesturesAndAnimationGalleryView"),
    ("customLayout", "custom-layout", "AdvancedGalleryViews.swift", "CustomLayoutGalleryView"),
    ("toolbarAndSearch", "toolbar-search", "AdvancedGalleryViews.swift", "ToolbarAndSearchGalleryView"),
    ("keyboardAndFocus", "keyboard-focus", "AdvancedGalleryViews.swift", "KeyboardAndFocusGalleryView"),
    ("stateAndStorage", "state-storage", "AdvancedGalleryViews.swift", "StateAndStorageGalleryView"),
    ("lifecycleAndTask", "lifecycle-task", "AdvancedGalleryViews.swift", "LifecycleAndTaskGalleryView"),
    ("richTextAndLinks", "rich-text-links", "AdvancedGalleryViews.swift", "RichTextAndLinksGalleryView"),
  ]

  private static let mobileComponents: [(id: String, slug: String)] = [
    ("buttons", "buttons"),
    ("menus", "menus"),
    ("toggles", "toggles"),
    ("sliders", "sliders"),
    ("pickers", "pickers"),
    ("datePicker", "date-picker"),
    ("textFields", "text-fields"),
    ("formControls", "form-controls"),
    ("progress", "progress"),
    ("badges", "badges"),
    ("cards", "cards"),
    ("grids", "grids"),
    ("sheets", "sheets"),
  ]

  static func buildStandard() -> GalleryInventory {
    GalleryInventory(
      schemaVersion: 1,
      desktopItemIDs: desktopItems.map(\.id),
      mobileComponentIDs: mobileComponents.map(\.id),
      views: buildDesktopViews() + buildMobileViews(),
      specs: buildDesktopSpecs() + buildMobileSpecs()
    )
  }

  // MARK: - Views

  private static func buildDesktopViews() -> [GalleryViewRecord] {
    let rootFile = "\(desktopRoot)/GalleryRootView.swift"
    let advancedFile = "\(desktopRoot)/AdvancedGalleryViews.swift"
    var records: [GalleryViewRecord] = [
      .init(id: "desktop/view/gallery-root", gallery: .desktop, sourceFile: rootFile, typeName: "GalleryRootView", role: .root),
      .init(id: "desktop/view/gallery-sidebar-row", gallery: .desktop, sourceFile: rootFile, typeName: "GallerySidebarRow", role: .helper),
      .init(id: "desktop/view/gallery-section", gallery: .desktop, sourceFile: rootFile, typeName: "GallerySection", role: .helper, isGeneric: true),
    ]
    records += desktopItems.map { item in
      GalleryViewRecord(
        id: "desktop/view/\(item.slug)",
        gallery: .desktop,
        sourceFile: "\(desktopRoot)/\(item.file)",
        typeName: item.viewName,
        role: .itemPage,
        catalogItemID: item.id
      )
    }
    records.append(
      .init(
        id: "desktop/view/environment-counter-badge",
        gallery: .desktop,
        sourceFile: advancedFile,
        typeName: "EnvironmentCounterBadge",
        role: .helper,
        isPrivate: true
      )
    )
    return records
  }

  private static func buildMobileViews() -> [GalleryViewRecord] {
    func file(_ relative: String) -> String { "\(mobileRoot)/\(relative)" }
    return [
      .init(id: "mobile/view/gallery-root", gallery: .mobile, sourceFile: file("App/MobileUIGalleryApp.swift"), typeName: "GalleryRootView", role: .root, isPrivate: true),
      .init(id: "mobile/view/catalog-tab", gallery: .mobile, sourceFile: file("Catalog/CatalogTabView.swift"), typeName: "CatalogTabView", role: .catalogTab),
      .init(id: "mobile/view/component-detail", gallery: .mobile, sourceFile: file("Catalog/ComponentDetailView.swift"), typeName: "ComponentDetailView", role: .catalogDetail),
      .init(
        id: "mobile/view/glass-showcase",
        gallery: .mobile,
        sourceFile: file("Catalog/ComponentDetailView.swift"),
        typeName: "GlassShowcase",
        role: .helper,
        isPrivate: true,
        exclusions: [.mobileLiquidGlass]
      ),
      .init(id: "mobile/view/flows-tab", gallery: .mobile, sourceFile: file("Flows/FlowsTabView.swift"), typeName: "FlowsTabView", role: .flowTab),
      .init(id: "mobile/view/projects-list-flow", gallery: .mobile, sourceFile: file("Flows/ProjectNavigationFlowView.swift"), typeName: "ProjectsListFlowView", role: .flowScreen),
      .init(id: "mobile/view/release-detail-flow", gallery: .mobile, sourceFile: file("Flows/ProjectNavigationFlowView.swift"), typeName: "ReleaseDetailFlowView", role: .flowScreen),
      .init(id: "mobile/view/subtask-inspector-flow", gallery: .mobile, sourceFile: file("Flows/ProjectNavigationFlowView.swift"), typeName: "SubtaskInspectorFlowView", role: .flowScreen),
      .init(id: "mobile/view/validated-form-flow", gallery: .mobile, sourceFile: file("Flows/ValidatedFormFlowView.swift"), typeName: "ValidatedFormFlowView", role: .flowScreen),
      .init(id: "mobile/view/interactive-list-flow", gallery: .mobile, sourceFile: file("Flows/InteractiveListFlowView.swift"), typeName: "InteractiveListFlowView", role: .flowScreen),
      .init(id: "mobile/view/motion-layout-tab", gallery: .mobile, sourceFile: file("Motion/MotionLayoutTabView.swift"), typeName: "MotionLayoutTabView", role: .motionTab),
      .init(id: "mobile/view/gallery-icon-badge", gallery: .mobile, sourceFile: file("Shared/GallerySharedViews.swift"), typeName: "GalleryIconBadge", role: .helper, isGeneric: true),
      .init(id: "mobile/view/gallery-pill-badge", gallery: .mobile, sourceFile: file("Shared/GallerySharedViews.swift"), typeName: "GalleryPillBadge", role: .helper),
      .init(id: "mobile/view/native-inspector-sheet", gallery: .mobile, sourceFile: file("Shared/GallerySharedViews.swift"), typeName: "NativeInspectorSheet", role: .helper),
      .init(id: "mobile/view/theme-tab", gallery: .mobile, sourceFile: file("Theme/ThemeTabView.swift"), typeName: "ThemeTabView", role: .themeTab),
    ]
  }

  // MARK: - Desktop State Specs

  private static func desktopScope(for itemID: String) -> ViewScope {
    let item = desktopItems.first { $0.id == itemID }!
    return ViewScope(
      gallery: .desktop,
      sourceFile: "\(desktopRoot)/\(item.file)",
      viewName: item.viewName,
      itemID: item.id,
      basePath: "desktop/\(item.slug)",
      defaultRoute: "--page \(item.id)"
    )
  }

  private static func buildDesktopSpecs() -> [GalleryStateSpec] {
    var specs: [GalleryStateSpec] = []
    let rootFile = "\(desktopRoot)/GalleryRootView.swift"

    let root = ViewScope(gallery: .desktop, sourceFile: rootFile, viewName: "GalleryRootView", itemID: nil, basePath: "desktop/root", defaultRoute: "--page buttons")
    specs += [
      root.initial("shell", "default", summary: "NavigationSplitView shell with 6 sidebar sections and Buttons detail header.", params: ["page": "buttons", "darkMode": "false"]),
      root.initial("shell", "launch-page-override", summary: "Initial selection resolved from --page or GALLERY_PAGE launch override.", route: .custom("--page presentation"), params: ["GALLERY_PAGE": "presentation"], traits: [.selected]),
      root.interactive("shell", "sidebar-select", summary: "Selecting another sidebar item updates detail header icon, title, and content.", interactions: [.select("sidebar.pickers", value: "pickers")], traits: [.selected]),
      root.interactive("shell", "dark-mode-toggle", summary: "Toggling header Dark switch applies preferredColorScheme(.dark).", interactions: [.toggle("toggle:Dark", value: "true")], traits: [.toggled], appearances: [.dark]),
    ]

    let sidebarRow = ViewScope(gallery: .desktop, sourceFile: rootFile, viewName: "GallerySidebarRow", itemID: nil, basePath: "desktop/helper/sidebar-row", defaultRoute: nil)
    specs += [
      sidebarRow.initial("row", "resting", summary: "Sidebar row icon badge and medium label initialized for a GalleryItem.", params: ["item": "buttons"]),
      sidebarRow.interactive("row", "selected", summary: "Selected sidebar row highlight contrast in sidebar List.", params: ["item": "buttons"], interactions: [.select("sidebar.buttons", value: "buttons")], traits: [.selected]),
    ]

    let section = ViewScope(gallery: .desktop, sourceFile: rootFile, viewName: "GallerySection", itemID: nil, basePath: "desktop/helper/section", defaultRoute: nil)
    specs += [
      section.initial("card", "with-subtitle", summary: "Generic GallerySection card with title, secondary subtitle, and 16pt contentPadding.", params: ["subtitle": "present", "contentPadding": "16"]),
      section.initial("card", "zero-padding-no-subtitle", summary: "Generic GallerySection card with nil subtitle and 0pt contentPadding for edge-to-edge scroll containers.", params: ["subtitle": "nil", "contentPadding": "0"]),
    ]

    // 1. Buttons
    let buttons = desktopScope(for: "buttons")
    specs += [
      buttons.initial("standard-styles", "default", summary: "Automatic, bordered, borderedProminent, borderless, link styles, roles, sizes, disabled button, custom pill, and ControlGroup.", traits: [.resting, .disabled]),
      buttons.interactive("save-button", "hover-tooltip", summary: "Hovering Save (Cmd+S) reveals .help tooltip and pointer hover feedback.", interactions: [.hover("button:Save")], traits: [.hover]),
      buttons.interactive("standard-styles", "tap-action", summary: "Clicking Prominent button increments tapCount and updates lastAction feedback text.", interactions: [.tap("button:Prominent")], traits: [.toggled]),
      buttons.interactive("save-button", "keyboard-shortcut", summary: "Pressing Cmd+S triggers keyboardShortcut action without pointer click.", interactions: [.keyboard("button:Save", value: "cmd+s")], traits: [.keyboard]),
      buttons.interactive("custom-pill", "pressed", summary: "Holding PillAccentButtonStyle scales to 0.96 and reduces fill opacity to 0.72.", interactions: [.press("button:Custom Style")], traits: [.pressed]),
      buttons.interactive("control-group", "tap-segment", summary: "Clicking Bold inside ControlGroup updates lastAction status.", interactions: [.tap("controlgroup:Bold")], traits: [.selected]),
    ]

    // 2. Toggles
    let toggles = desktopScope(for: "toggles")
    specs += [
      toggles.initial("all-styles", "default", summary: "Checkbox, switch, orange-tinted switch, button toggles, and disabled on/off checkboxes.", traits: [.resting, .disabled]),
      toggles.interactive("checkbox", "toggle-on", summary: "Toggling Show line numbers checkbox from off to on.", interactions: [.toggle("checkbox:Show line numbers", value: "true")], traits: [.toggled]),
      toggles.interactive("switch", "toggle-on", summary: "Toggling Dark Sidebar switch from off to on.", interactions: [.toggle("switch:Dark Sidebar", value: "true")], traits: [.toggled]),
      toggles.interactive("button-toggle", "toggle-on", summary: "Activating Mute Audio .toggleStyle(.button) state.", interactions: [.toggle("toggle-button:Mute Audio", value: "true")], traits: [.toggled]),
    ]

    // 3. Pickers
    let pickers = desktopScope(for: "pickers")
    specs += [
      pickers.initial("all-styles", "default", summary: "Segmented (Icons), menu (System), radioGroup (Balanced), and inline (Medium) pickers."),
      pickers.interactive("segmented", "select", summary: "Selecting Columns (tag 2) in segmented picker updates selected index readout.", interactions: [.select("picker:View Mode", value: "Columns")], traits: [.selected]),
      pickers.interactive("menu", "open-and-select", summary: "Opening Appearance menu picker popup and choosing High Contrast.", interactions: [.presentOverlay("picker:Appearance"), .select("picker:Appearance", value: "High Contrast")], traits: [.overlay, .selected]),
      pickers.interactive("radio-group", "select", summary: "Selecting High Performance in .radioGroup desktop picker.", interactions: [.select("picker:Profile", value: "High Performance")], traits: [.selected]),
      pickers.interactive("inline", "select", summary: "Selecting Comfortable in .inline picker.", interactions: [.select("picker:Density", value: "Comfortable")], traits: [.selected]),
    ]

    // 4. Sliders & Steppers
    let sliders = desktopScope(for: "slidersAndSteppers")
    specs += [
      sliders.initial("all-controls", "default", summary: "Continuous opacity (62%), stepped (40), tinted volume (75%), disabled slider (35%), and numeric/custom steppers.", traits: [.resting, .disabled]),
      sliders.interactive("continuous-slider", "adjust", summary: "Dragging continuous opacity slider to 25% updates live label.", interactions: [.adjust("slider:Opacity", value: "0.25")], traits: [.gesture]),
      sliders.interactive("stepped-slider", "commit", summary: "Dragging stepped slider to 80 and releasing updates committedStep callback.", interactions: [.adjust("slider:Stepped", value: "80")], traits: [.gesture]),
      sliders.interactive("custom-stepper", "increment", summary: "Incrementing Canvas Zoom custom stepper updates percentage up to clamped 200%.", interactions: [.adjust("stepper:Canvas Zoom", value: "+100%")], traits: [.selected]),
    ]

    // 5. Text Input
    let textInput = desktopScope(for: "textInput")
    specs += [
      textInput.initial("fields", "default", summary: "Rounded/plain TextFields, masked SecureField, focus buttons, and multiline TextEditor."),
      textInput.interactive("username", "focus-and-submit", summary: "Focusing Username via @FocusState button, editing text, and pressing Return triggers onSubmit.", interactions: [.tap("button:Focus Username"), .textInput("textfield:Username", value: "Grace Hopper"), .keyboard("textfield:Username", value: "return")], traits: [.focus, .keyboard]),
      textInput.interactive("secure-field", "reveal-password", summary: "Checking Reveal toggle switches SecureField to visible TextField.", interactions: [.toggle("checkbox:Reveal", value: "true")], traits: [.toggled]),
      textInput.interactive("text-editor", "focus-and-edit", summary: "Focusing multiline TextEditor and editing text updates character counter.", interactions: [.focus("texteditor:notes"), .textInput("texteditor:notes", value: "Line 1\nLine 2")], traits: [.focus]),
    ]

    // 6. Menus & Links
    let menus = desktopScope(for: "menusAndLinks")
    specs += [
      menus.initial("controls", "default", summary: "Actions and Export pull-down Menus alongside plain and Label-backed Links."),
      menus.interactive("actions-menu", "open", summary: "Opening Actions pull-down menu displays Divider and destructive Move to Trash item.", interactions: [.presentOverlay("menu:Actions")], traits: [.overlay]),
      menus.interactive("export-menu", "select-svg", summary: "Opening Export menu and choosing Export as SVG updates lastMenuAction.", interactions: [.presentOverlay("menu:Export"), .select("menu:Export", value: "Export as SVG")], traits: [.overlay, .selected]),
    ]

    // 7. Text & Labels
    let textLabels = desktopScope(for: "textAndLabels")
    specs += [
      textLabels.initial("typography", "default", summary: "Font scale, multilingual CJK+emoji body, concatenated Text runs, underline, kerning, lineSpacing, tail truncation, Label styles, and LabeledContent."),
      textLabels.interactive("truncation", "narrow-width", summary: "Constraining viewport width verifies multiline lineSpacing wrap and 1-line tail truncation.", interactions: [.resize("window", value: "width=760")], traits: [.adaptive]),
    ]

    // 8. Images & Symbols
    let images = desktopScope(for: "imagesAndSymbols")
    specs += [
      images.initial("symbols-and-sizes", "default", summary: "12 tinted SF Symbols in adaptive LazyVGrid and 16/24/36/48pt aspect-fit size badges."),
      images.interactive("symbols-grid", "narrow-reflow", summary: "Narrowing viewport reflows adaptive SF Symbol grid columns.", interactions: [.resize("window", value: "width=760")], traits: [.adaptive]),
    ]

    // 9. Progress & Status
    let progress = desktopScope(for: "progressAndStatus")
    specs += [
      progress.initial("indicators", "default", summary: "Determinate bars (65%, 85% green, 35% orange), indeterminate spinners, and ContentUnavailableView.", traits: [.resting, .loading, .empty]),
      progress.interactive("determinate", "advance-and-reset", summary: "Clicking Advance +15% updates bar toward 100% and Reset returns to 0%.", interactions: [.tap("button:Advance +15%"), .tap("button:Reset")], traits: [.loading]),
      progress.interactive("content-unavailable", "clear-filter", summary: "Clicking Clear Filter updates ContentUnavailableView label to all-views.", interactions: [.tap("button:Clear Filter")], traits: [.empty, .toggled]),
    ]

    // 10. Stacks & Divider
    let stacks = desktopScope(for: "stacksAndDivider")
    specs += [
      stacks.initial("alignments-and-zstack", "default", summary: "HStack+Spacer, VStack leading/center/trailing alignments, Divider, and ZStack with Orange in front."),
      stacks.interactive("zstack", "swap-z-order", summary: "Clicking Swap Z-Order promotes Blue rounded rectangle to zIndex(2).", interactions: [.tap("button:Swap Z-Order")], traits: [.toggled]),
    ]

    // 11. Grids
    let grids = desktopScope(for: "grids")
    specs += [
      grids.initial("all-grids", "default", summary: "Aligned Grid/GridRow table, adaptive LazyVGrid 8 color tiles, and 2-row horizontal LazyHGrid."),
      grids.interactive("lazy-vgrid", "narrow-reflow", summary: "Resizing container narrows adaptive LazyVGrid column count.", interactions: [.resize("window", value: "width=760")], traits: [.adaptive]),
      grids.interactive("lazy-hgrid", "horizontal-scroll", summary: "Scrolling LazyHGrid horizontally reveals trailing tiles #9 through #12.", interactions: [.scroll("scrollview:LazyHGrid", value: "trailing")], traits: [.gesture]),
    ]

    // 12. Scroll & Lazy
    let scrollLazy = desktopScope(for: "scrollAndLazy")
    specs += [
      scrollLazy.initial("stacks", "default", summary: "ScrollViewReader LazyVStack (rows 1..30) at top and horizontal LazyHStack gradient cards."),
      scrollLazy.interactive("reader", "jump-to-30", summary: "Clicking Jump to #30 scrolls final row to bottom anchor via ScrollViewReader.", interactions: [.tap("button:Jump to #30")], traits: [.selected]),
      scrollLazy.interactive("horizontal-cards", "scroll", summary: "Scrolling horizontal LazyHStack reveals trailing cards.", interactions: [.scroll("scrollview:LazyHStack", value: "trailing")], traits: [.gesture]),
    ]

    // 13. List & Form
    let listForm = desktopScope(for: "listAndForm")
    specs += [
      listForm.initial("controls", "default", summary: "Bordered selectable List with README.md selected and grouped desktop Form.", traits: [.resting, .selected]),
      listForm.interactive("list", "select-row", summary: "Selecting ControlsGalleryViews.swift updates section footer binding.", interactions: [.select("list:Workspace Files", value: "ControlsGalleryViews.swift")], traits: [.selected]),
      listForm.interactive("form", "edit-settings", summary: "Editing Application Name, toggling diagnostics, and choosing Nightly channel.", interactions: [.focus("textfield:Application Name"), .textInput("textfield:Application Name", value: "ParityApp"), .toggle("toggle:diagnostics", value: "true"), .select("picker:Channel", value: "Nightly")], traits: [.focus, .toggled, .selected]),
    ]

    // 14. Adaptive & Geometry
    let adaptive = desktopScope(for: "adaptiveAndGeometry")
    specs += [
      adaptive.initial("all-containers", "default", summary: "GeometryReader proportional bars, ViewThatFits full horizontal banner (360pt), and live TimelineView.", traits: [.resting, .adaptive, .animated]),
      adaptive.interactive("view-that-fits", "compact-fallback", summary: "Dragging width slider to 200pt switches ViewThatFits to Compact Status.", interactions: [.adjust("slider:Available Width", value: "200")], traits: [.adaptive]),
      adaptive.interactive("view-that-fits", "icon-only-fallback", summary: "Dragging width slider to 110pt switches ViewThatFits to icon-only checkmark.", interactions: [.adjust("slider:Available Width", value: "110")], traits: [.adaptive]),
      adaptive.interactive("timeline", "paused", summary: "Clicking Pause Timeline freezes TimelineView tick updates.", interactions: [.tap("button:Pause Timeline")], traits: [.toggled]),
    ]

    // 15. Navigation & Tabs
    let navTabs = desktopScope(for: "navigationAndTabs")
    specs += [
      navTabs.initial("containers", "default", summary: "TabView on Overview tab (0) and embedded NavigationStack at Root.", traits: [.resting, .selected]),
      navTabs.interactive("tab-view", "select-settings", summary: "Selecting Settings tab (2) switches active card subtree.", interactions: [.select("tabview", value: "Settings")], traits: [.selected]),
      navTabs.interactive("nav-stack", "push-detail", summary: "Clicking Open Inspector Detail pushes destination with back navigation.", interactions: [.tap("link:Open Inspector Detail")], traits: [.selected]),
    ]

    // 16. Presentation
    let presentation = desktopScope(for: "presentation")
    specs += [
      presentation.initial("triggers", "default", summary: "Four popover arrow-edge triggers, modal buttons, and contextMenu target card."),
      presentation.interactive("popover", "arrow-top", summary: "Presenting anchored popover with .top arrowEdge.", interactions: [.presentOverlay("button:Arrow Top")], traits: [.overlay]),
      presentation.interactive("popover", "arrow-bottom", summary: "Presenting anchored popover with .bottom arrowEdge.", interactions: [.presentOverlay("button:Arrow Bottom")], traits: [.overlay]),
      presentation.interactive("popover", "arrow-leading", summary: "Presenting anchored popover with .leading arrowEdge.", interactions: [.presentOverlay("button:Arrow Leading")], traits: [.overlay]),
      presentation.interactive("popover", "arrow-trailing", summary: "Presenting anchored popover with .trailing arrowEdge.", interactions: [.presentOverlay("button:Arrow Trailing")], traits: [.overlay]),
      presentation.interactive("alert", "info", summary: "Presenting Info Alert modal with OK action.", interactions: [.presentOverlay("button:Info Alert")], traits: [.overlay]),
      presentation.interactive("alert", "destructive", summary: "Presenting Destructive Alert with Cancel and destructive Delete buttons.", interactions: [.presentOverlay("button:Destructive Alert")], traits: [.overlay]),
      presentation.interactive("sheet", "presented", summary: "Presenting 360pt Modal Sheet over active window.", interactions: [.presentOverlay("button:Present Sheet")], traits: [.overlay]),
      presentation.interactive("confirmation-dialog", "presented", summary: "Presenting Export Format confirmationDialog.", interactions: [.presentOverlay("button:Confirmation Dialog")], traits: [.overlay]),
      presentation.interactive("context-menu", "open", summary: "Secondary-clicking target surface opens contextMenu with divider and destructive Remove.", interactions: [.contextMenu("card:Right-Click Target Surface")], traits: [.overlay]),
    ]

    // 17. Shapes & Canvas
    let shapes = desktopScope(for: "shapesAndCanvas")
    specs += [
      shapes.initial("primitives", "default", summary: "Seven built-in and custom DiamondShape tiles, 72% trimmed circle ring, and 8-bar Canvas."),
      shapes.interactive("trim-ring", "adjust", summary: "Dragging trim slider to 0.25 updates circular stroke trim and percentage text.", interactions: [.adjust("slider:Trim End", value: "0.25")], traits: [.gesture]),
    ]

    // 18. Gradients & Materials
    let gradients = desktopScope(for: "gradientsAndMaterials")
    specs += [
      gradients.initial("surfaces", "default", summary: "Linear/Radial/Angular gradients, ultraThin/regular/thick materials over vibrant backdrop, and elevated card."),
      gradients.interactive("shadow-opacity", "adjust", summary: "Adjusting shadow radius to 18pt and card opacity to 0.40.", interactions: [.adjust("slider:Shadow Radius", value: "18"), .adjust("slider:Opacity", value: "0.40")], traits: [.gesture]),
    ]

    // 19. Gestures & Animation
    let gestures = desktopScope(for: "gesturesAndAnimation")
    specs += [
      gestures.initial("interactive-cards", "default", summary: "Tap card (0), resting hover card, centered drag puck, and resting 1.0x/0deg box."),
      gestures.interactive("tap-card", "tap", summary: "Clicking blue tap card increments Tap Count.", interactions: [.tap("card:Tap Count")], traits: [.gesture]),
      gestures.interactive("hover-card", "hover", summary: "Moving pointer over hover card activates teal background and onHover(true) copy.", interactions: [.hover("card:Hover Target")], traits: [.hover]),
      gestures.interactive("drag-puck", "drag-clamped", summary: "Dragging orange puck updates live clamped offset translation.", interactions: [.drag("puck:DragGesture", value: "dx=80,dy=-24")], traits: [.gesture]),
      gestures.interactive("animation-box", "expanded", summary: "Clicking Toggle Animation transitions square to purple 1.25x scale and 45deg rotation.", interactions: [.tap("button:Toggle Animation"), .waitAsync("animation:easeInOut", value: "350ms")], traits: [.animated, .toggled]),
    ]

    // 20. Custom Layout
    let customLayout = desktopScope(for: "customLayout")
    specs += [
      customLayout.initial("flow-layout", "default", summary: "Custom FlowLayout wrapping 11 capsule tags at 360pt width and 8pt spacing.", traits: [.resting, .adaptive]),
      customLayout.interactive("flow-layout", "narrow-wide-spacing", summary: "Adjusting width to 200pt and spacing to 16pt triggers multi-row FlowLayout re-wrap.", interactions: [.adjust("slider:Width", value: "200"), .adjust("slider:Spacing", value: "16")], traits: [.adaptive]),
      customLayout.interactive("flow-layout", "add-tag", summary: "Clicking Add Tag appends Tag #1 and recalculates sizeThatFits.", interactions: [.tap("button:Add Tag")], traits: [.adaptive]),
    ]

    // 21. Toolbar & Search
    let toolbarSearch = desktopScope(for: "toolbarAndSearch")
    specs += [
      toolbarSearch.initial("catalog", "default", summary: "9-item component list sorted A->Z with search input and toolbar sort action."),
      toolbarSearch.interactive("search", "filtered-descending", summary: "Typing Layout in search bar and toggling Z->A sort narrows and reverses rows.", interactions: [.focus("textfield:Search"), .textInput("textfield:Search", value: "Layout"), .tap("button:Sort A->Z")], traits: [.focus, .selected]),
      toolbarSearch.interactive("search", "empty-results", summary: "Typing unmatched query renders ContentUnavailableView with Reset Search button.", interactions: [.focus("textfield:Search"), .textInput("textfield:Search", value: "zzzz")], traits: [.empty]),
    ]

    // 22. Keyboard & Focus
    let keyboardFocus = desktopScope(for: "keyboardAndFocus")
    specs += [
      keyboardFocus.initial("command-list", "default", summary: "Unfocused 5-command list with Build Project selected at index 0.", traits: [.resting, .selected]),
      keyboardFocus.interactive("command-list", "focused-arrow-nav", summary: "Focusing command list renders focus border and Down arrows move selection to Open Inspector.", interactions: [.tap("button:Focus Command List"), .keyboard("list:commands", value: "down-arrow"), .keyboard("list:commands", value: "down-arrow")], traits: [.focus, .keyboard, .selected]),
      keyboardFocus.interactive("command-list", "return-and-escape", summary: "Pressing Return executes active command and Escape clears @FocusState.", interactions: [.tap("button:Focus Command List"), .keyboard("list:commands", value: "return"), .keyboard("list:commands", value: "escape")], traits: [.focus, .keyboard]),
      keyboardFocus.interactive("command-list", "shortcut-cmd-r", summary: "Pressing Cmd+R invokes Run Selected keyboardShortcut.", interactions: [.keyboard("button:Run Selected", value: "cmd+r")], traits: [.keyboard]),
    ]

    // 23. State & Storage + private EnvironmentCounterBadge
    let envBadge = ViewScope(
      gallery: .desktop,
      sourceFile: "\(desktopRoot)/AdvancedGalleryViews.swift",
      viewName: "EnvironmentCounterBadge",
      itemID: nil,
      basePath: "desktop/helper/environment-counter-badge",
      defaultRoute: "--page stateAndStorage"
    )
    specs += [
      envBadge.initial("counter", "default", summary: "Private EnvironmentCounterBadge displaying Shared Workspace: 0 with -1/+1 buttons."),
      envBadge.interactive("counter", "increment", summary: "Clicking +1 increments ObservableObject count in EnvironmentCounterBadge.", interactions: [.tap("button:+1")], traits: [.toggled]),
    ]

    let stateStorage = desktopScope(for: "stateAndStorage")
    specs += [
      stateStorage.initial("sections", "default", summary: "@StateObject label field, EnvironmentCounterBadge, and UserDefaults saved note section.", traits: [.resting, .persistence]),
      stateStorage.interactive("shared-object", "edit-label", summary: "Editing Workspace Label propagates live via @EnvironmentObject into child badge.", interactions: [.focus("textfield:Workspace Label"), .textInput("textfield:Workspace Label", value: "Parity Lab")], traits: [.focus]),
      stateStorage.interactive("user-defaults", "save-and-reload", summary: "Editing Saved Note, clicking Save, and Reload confirms UserDefaults round-trip.", interactions: [.focus("textfield:Saved Note"), .textInput("textfield:Saved Note", value: "Verified"), .tap("button:Save"), .tap("button:Reload")], traits: [.persistence]),
    ]

    // 24. Lifecycle & Task
    let lifecycle = desktopScope(for: "lifecycleAndTask")
    specs += [
      lifecycle.initial("task", "initial-loading", summary: "Initial mount begins .task(id: Releases) with ProgressView spinner and mounted child view.", traits: [.loading]),
      lifecycle.interactive("task", "completed", summary: "After 450ms async sleep, Releases task finishes and hides spinner.", interactions: [.waitAsync("task:Releases", value: "500ms")], traits: [.resting]),
      lifecycle.interactive("task", "switch-topic-cancel", summary: "Switching segmented picker to Commits cancels in-flight task and reloads new topic.", interactions: [.select("picker:Topic", value: "Commits"), .waitAsync("task:Commits", value: "500ms")], traits: [.loading, .selected]),
      lifecycle.interactive("child-lifecycle", "unmount-child", summary: "Unchecking Mount Child View removes green child banner and records onDisappear.", interactions: [.toggle("checkbox:Mount Child View", value: "false")], traits: [.toggled]),
    ]

    // 25. Rich Text & OpenURL
    let richText = desktopScope(for: "richTextAndLinks")
    specs += [
      richText.initial("attributed-text", "default", summary: "Text(AttributedString) rendering inline Swift.org and CrossSwiftUI GitHub links."),
      richText.interactive("inline-link", "intercept-open-url", summary: "Clicking inline Swift.org link intercepts URL via OpenURLAction without leaving window.", interactions: [.tap("link:Swift.org")], traits: [.selected]),
    ]

    return specs
  }

  // MARK: - Mobile State Specs

  private static func mobileCatalogScope(for componentID: String) -> ViewScope {
    let entry = mobileComponents.first { $0.id == componentID }!
    return ViewScope(
      gallery: .mobile,
      sourceFile: "\(mobileRoot)/Catalog/ComponentDetailView.swift",
      viewName: "ComponentDetailView",
      itemID: entry.id,
      basePath: "mobile/catalog/\(entry.slug)",
      defaultRoute: "GALLERY_DETAIL=\(entry.id)"
    )
  }

  private static func buildMobileSpecs() -> [GalleryStateSpec] {
    var specs: [GalleryStateSpec] = []
    func file(_ relative: String) -> String { "\(mobileRoot)/\(relative)" }

    // Root shell (private GalleryRootView)
    let root = ViewScope(gallery: .mobile, sourceFile: file("App/MobileUIGalleryApp.swift"), viewName: "GalleryRootView", itemID: nil, basePath: "mobile/root", defaultRoute: "GALLERY_TAB=catalog")
    specs += [
      root.initial("tabs", "catalog-default", summary: "Private 4-tab TabView shell launching on Catalog tab.", params: ["GALLERY_TAB": "catalog"], traits: [.resting, .selected]),
      root.interactive("tabs", "switch-tab", summary: "Selecting Flows, Motion, and Theme tabs switches active NavigationStack.", interactions: [.select("tabbar", value: "flows"), .select("tabbar", value: "motion"), .select("tabbar", value: "theme")], traits: [.selected]),
      root.initial("sheet", "launch-presented", summary: "Launching with GALLERY_SHEET=1 presents NativeInspectorSheet over active tab.", route: .custom("GALLERY_SHEET=1"), params: ["GALLERY_SHEET": "1"], traits: [.overlay]),
    ]

    // CatalogTabView
    let catalogTab = ViewScope(gallery: .mobile, sourceFile: file("Catalog/CatalogTabView.swift"), viewName: "CatalogTabView", itemID: nil, basePath: "mobile/catalog/tab", defaultRoute: "GALLERY_TAB=catalog")
    specs += [
      catalogTab.initial("list", "default", summary: "Unscrolled insetGrouped Catalog list with SwiftLogo header, 3 quick-jump chips, 6 categories, and 13 rows."),
      catalogTab.interactive("search", "filtered", summary: "Typing picker into .searchable bar filters catalog to matching categories.", interactions: [.focus("searchbar:Catalog"), .textInput("searchbar:Catalog", value: "picker")], traits: [.focus, .selected]),
      catalogTab.interactive("search", "empty", summary: "Typing unmatched search text shows ContentUnavailableView.search placeholder.", interactions: [.focus("searchbar:Catalog"), .textInput("searchbar:Catalog", value: "zzzz")], traits: [.focus, .empty]),
      catalogTab.interactive("quick-jump", "push-detail", summary: "Tapping Pickers quick-jump chip pushes ComponentDetailView(.pickers).", interactions: [.tap("button:Pickers")], traits: [.selected]),
      catalogTab.initial("launch", "detail-deep-link", summary: "Launching with GALLERY_DETAIL=sheets consumes pendingDetailID on appear.", route: .custom("GALLERY_DETAIL=sheets"), params: ["GALLERY_DETAIL": "sheets"], traits: [.selected]),
    ]

    // 13 CatalogComponentKind stages inside ComponentDetailView
    let buttons = mobileCatalogScope(for: "buttons")
    specs += [
      buttons.initial("stage", "default", summary: "Prominent, bordered, borderless, destructive reset, and mini/small/regular buttons with inspector and snippet."),
      buttons.interactive("inspector", "loading", summary: "Enabling Inspector Loading shows spinner in header badge and Prominent button.", interactions: [.toggle("inspector:Loading", value: "true")], traits: [.loading]),
      buttons.interactive("inspector", "disabled-compact-danger", summary: "Enabling Disabled, Compact, and Danger tone updates stage tint, controlSize, and 0.55 opacity.", interactions: [.select("inspector:Tone", value: "Danger"), .toggle("inspector:Disabled", value: "true"), .toggle("inspector:Compact", value: "true")], traits: [.disabled, .adaptive, .selected]),
      buttons.interactive("api-usage", "collapse-and-copy", summary: "Tapping Snapshot API shows transient copied feedback and collapsing DisclosureGroup hides code.", interactions: [.tap("button:Snapshot API"), .toggle("disclosure:Swift API Usage", value: "false")], traits: [.toggled]),
      buttons.initial("liquid-glass", "fab", summary: "Bottom-trailing + button styled with .glassEffect(.regular.interactive(), in: Circle()).", traits: [.resting, .liquidGlass], exclusions: [.mobileLiquidGlass]),
    ]

    // Private GlassShowcase inside ComponentDetailView.swift (explicitly tagged mobileLiquidGlass)
    let glass = ViewScope(
      gallery: .mobile,
      sourceFile: file("Catalog/ComponentDetailView.swift"),
      viewName: "GlassShowcase",
      itemID: "buttons",
      basePath: "mobile/catalog/liquid-glass",
      defaultRoute: "GALLERY_DETAIL=buttons"
    )
    specs += [
      glass.initial("showcase", "separated", summary: "GlassEffectContainer separated state with sparkle, tinted Glass label, heart, and .glass/.glassProminent buttons.", traits: [.resting, .liquidGlass], exclusions: [.mobileLiquidGlass]),
      glass.interactive("showcase", "joined", summary: "Tapping Join merges glassEffectUnion elements with matchedGeometry/materialize transitions.", interactions: [.tap("button:Join"), .waitAsync("animation:glass-union", value: "300ms")], traits: [.animated, .toggled, .liquidGlass], exclusions: [.mobileLiquidGlass]),
      glass.interactive("showcase", "context-menu", summary: "Long-pressing interactive glass label opens contextMenu (Reset count / Add one).", interactions: [.contextMenu("label:Long press for actions")], traits: [.overlay, .liquidGlass], exclusions: [.mobileLiquidGlass]),
    ]

    let menus = mobileCatalogScope(for: "menus")
    specs += [
      menus.initial("stage", "default", summary: "Prominent Role pull-down Menu button and 3-action ControlGroup."),
      menus.interactive("role-menu", "open-and-select", summary: "Opening Role Menu and selecting destructive Revoke Access updates role label to Viewer.", interactions: [.presentOverlay("menu:Role"), .select("menu:Role", value: "Revoke Access")], traits: [.overlay, .selected]),
    ]

    let toggles = mobileCatalogScope(for: "toggles")
    specs += [
      toggles.initial("stage", "default", summary: "Release Notifications switch (on) and two .toggleStyle(.button) toggles."),
      toggles.interactive("controls", "toggle-states", summary: "Flipping Release Notifications off and activating Pin Banner button toggle.", interactions: [.toggle("switch:Release Notifications", value: "false"), .toggle("toggle-button:Pin Banner", value: "true")], traits: [.toggled]),
    ]

    let sliders = mobileCatalogScope(for: "sliders")
    specs += [
      sliders.initial("stage", "default", summary: "Continuous volume slider (64%), stepped quality slider (60 fps), and Replica Count stepper (3)."),
      sliders.interactive("controls", "adjust", summary: "Adjusting volume slider to 25%, stepped slider to 120 fps, and incrementing stepper.", interactions: [.adjust("slider:Volume", value: "0.25"), .adjust("slider:Stepped Quality", value: "120"), .adjust("stepper:Replica Count", value: "+1")], traits: [.gesture]),
    ]

    let pickers = mobileCatalogScope(for: "pickers")
    specs += [
      pickers.initial("stage", "default", summary: "Segmented (Standard), menu (Beta), and clipped wheel (Beta) pickers.", traits: [.resting, .selected]),
      pickers.interactive("controls", "select-options", summary: "Selecting Pro in segmented bar and Stable in wheel/menu channel picker.", interactions: [.select("picker:Mode", value: "Pro"), .select("picker:Channel", value: "Stable")], traits: [.selected]),
    ]

    let datePicker = mobileCatalogScope(for: "datePicker")
    specs += [
      datePicker.initial("stage", "default", summary: "Compact DatePicker with date and hourAndMinute components plus formatted summary."),
      datePicker.interactive("calendar", "open-and-select", summary: "Opening compact DatePicker popover and picking a new target launch date.", interactions: [.presentOverlay("datepicker:Target Launch"), .select("datepicker:Target Launch", value: "+7d")], traits: [.overlay, .selected]),
    ]

    let textFields = mobileCatalogScope(for: "textFields")
    specs += [
      textFields.initial("stage", "default", summary: "Rounded Release title TextField, masked SecureField with eye button, and vertical multiline TextField."),
      textFields.interactive("release-title", "focus-and-edit", summary: "Focusing Release title field and editing text.", interactions: [.focus("textfield:Release title"), .textInput("textfield:Release title", value: "CrossSwiftUI 1.0")], traits: [.focus]),
      textFields.interactive("secure-field", "reveal-password", summary: "Tapping eye toggle reveals signing secret in plain TextField.", interactions: [.tap("button:Toggle password visibility")], traits: [.toggled]),
    ]

    let formControls = mobileCatalogScope(for: "formControls")
    specs += [
      formControls.initial("stage", "default", summary: "Three LabeledContent rows with dividers and Swift 6 Strict GalleryPillBadge."),
      formControls.interactive("inspector", "icons-off", summary: "Turning Inspector Icons off switches Concurrency label from Label to plain Text.", interactions: [.toggle("inspector:Icons", value: "false")], traits: [.toggled]),
    ]

    let progress = mobileCatalogScope(for: "progress")
    specs += [
      progress.initial("stage", "default", summary: "Linear ProgressView (72%), accessoryCircular Gauge, indeterminate spinner, and value slider.", traits: [.resting, .loading]),
      progress.interactive("slider", "adjust-progress", summary: "Dragging progress slider to 25% updates both linear bar and circular gauge.", interactions: [.adjust("slider:Archive Upload", value: "0.25")], traits: [.loading, .gesture]),
    ]

    let badges = mobileCatalogScope(for: "badges")
    specs += [
      badges.initial("stage", "default", summary: "Three semantic GalleryPillBadge pills and elevated Empty State Pattern card.", traits: [.resting, .empty]),
      badges.interactive("inspector", "icons-off", summary: "Turning Inspector Icons off removes leading SF Symbols from pill badges.", interactions: [.toggle("inspector:Icons", value: "false")], traits: [.toggled]),
    ]

    let cards = mobileCatalogScope(for: "cards")
    specs += [
      cards.initial("stage", "default", summary: "Latency/Frame Rate metric tiles and expanded Release Notes DisclosureGroup."),
      cards.interactive("disclosure", "collapsed", summary: "Tapping DisclosureGroup header collapses Release Notes Preview.", interactions: [.toggle("disclosure:Release Notes Preview", value: "false")], traits: [.toggled]),
    ]

    let grids = mobileCatalogScope(for: "grids")
    specs += [
      grids.initial("stage", "default", summary: "Adaptive LazyVGrid (minimum 105pt) rendering 4 elevated surface tiles.", traits: [.resting, .adaptive]),
      grids.interactive("inspector", "compact-reflow", summary: "Enabling Compact (85pt min) and widening viewport reflows grid columns.", interactions: [.toggle("inspector:Compact", value: "true"), .resize("viewport", value: "landscape")], traits: [.adaptive]),
    ]

    let sheets = mobileCatalogScope(for: "sheets")
    specs += [
      sheets.initial("stage", "default", summary: "Sheet, Alert, Dialog, and Inspect Popover triggers with lastOverlayEvent caption."),
      sheets.interactive("alert", "presented", summary: "Tapping Alert presents Publish Component Snapshot? native alert.", interactions: [.presentOverlay("button:Alert")], traits: [.overlay]),
      sheets.interactive("dialog", "presented", summary: "Tapping Dialog presents Export Asset confirmationDialog with destructive action.", interactions: [.presentOverlay("button:Dialog")], traits: [.overlay]),
      sheets.interactive("popover", "presented", summary: "Tapping Inspect Popover presents compact-adapted Native Popover.", interactions: [.presentOverlay("button:Inspect Popover")], traits: [.overlay]),
    ]

    // Flows
    let flowsTab = ViewScope(gallery: .mobile, sourceFile: file("Flows/FlowsTabView.swift"), viewName: "FlowsTabView", itemID: nil, basePath: "mobile/flows/tab", defaultRoute: "GALLERY_TAB=flows")
    specs += [
      flowsTab.initial("hub", "default", summary: "Flows overview hub with readiness summary, 3 Real App Scenarios, and 3 Direct State Previews."),
      flowsTab.interactive("hub", "post-submit-banner", summary: "Completing Validated Form Flow displays green Scheduled banner on Flows hub.", interactions: [.tap("link:Validated Form Flow"), .tap("button:Autofill Valid"), .tap("button:Validate & Schedule Release"), .dismissOverlay("alert:Release Scheduled")], traits: [.selected]),
    ]

    let projectsFlow = ViewScope(gallery: .mobile, sourceFile: file("Flows/ProjectNavigationFlowView.swift"), viewName: "ProjectsListFlowView", itemID: nil, basePath: "mobile/flows/projects", defaultRoute: "GALLERY_FLOW_SUBPAGE=projects")
    specs += [
      projectsFlow.initial("list", "level-1", summary: "Level 1 Projects list with 3 projects, completion pills, and tinted progress bars."),
    ]

    let releaseFlow = ViewScope(gallery: .mobile, sourceFile: file("Flows/ProjectNavigationFlowView.swift"), viewName: "ReleaseDetailFlowView", itemID: nil, basePath: "mobile/flows/release", defaultRoute: "GALLERY_FLOW_SUBPAGE=release")
    specs += [
      releaseFlow.initial("detail", "level-2", summary: "Level 2 Release Detail for swiftui-kit with metadata, progress bar, blocker pills, and subtasks.", params: ["projectID": "swiftui-kit"]),
      releaseFlow.initial("detail", "not-found", summary: "ReleaseDetailFlowView fallback ContentUnavailableView when projectID is unknown.", route: .none, params: ["projectID": "missing"], traits: [.empty, .error]),
    ]

    let subtaskFlow = ViewScope(gallery: .mobile, sourceFile: file("Flows/ProjectNavigationFlowView.swift"), viewName: "SubtaskInspectorFlowView", itemID: nil, basePath: "mobile/flows/subtask", defaultRoute: "GALLERY_FLOW_SUBPAGE=subtask")
    specs += [
      subtaskFlow.initial("inspector", "verified-disabled-cta", summary: "Level 3 Subtask Inspector for already-verified sub-hig with disabled Mark Verified button.", params: ["projectID": "swiftui-kit", "subtaskID": "sub-hig"], traits: [.resting, .disabled]),
      subtaskFlow.interactive("inspector", "edit-and-verify", summary: "Editing inProgress subtask fields, toggling blocker, and tapping Mark Verified & Return.", route: .none, params: ["projectID": "swiftui-kit", "subtaskID": "sub-sheet"], interactions: [.focus("textfield:Subtask Title"), .textInput("textfield:Subtask Title", value: "Verified sheet detents"), .select("picker:Status", value: "In Progress"), .toggle("toggle:Release Blocker", value: "false"), .tap("button:Mark Verified & Return")], traits: [.focus, .selected, .toggled]),
      subtaskFlow.initial("inspector", "not-found", summary: "SubtaskInspectorFlowView fallback ContentUnavailableView when subtask cannot be located.", route: .none, params: ["projectID": "missing", "subtaskID": "missing"], traits: [.empty, .error]),
    ]

    let formFlow = ViewScope(gallery: .mobile, sourceFile: file("Flows/ValidatedFormFlowView.swift"), viewName: "ValidatedFormFlowView", itemID: nil, basePath: "mobile/flows/validated-form", defaultRoute: "GALLERY_FLOW_SUBPAGE=form")
    specs += [
      formFlow.initial("form", "blank", summary: "Clean Release Form with empty fields and no inline errors.", params: ["prefillValidationErrors": "false"]),
      formFlow.initial("form", "prefilled-errors", summary: "Release Form prefilled with invalid email, short notes, and unchecked terms showing red banner and inline errors.", route: .custom("GALLERY_FLOW_SUBPAGE=form-error"), params: ["prefillValidationErrors": "true"], traits: [.error]),
      formFlow.interactive("form", "focus-keyboard-progression", summary: "Focusing Project Name and advancing via Next submitLabel and keyboard chevron/Done toolbar.", interactions: [.focus("textfield:Project Name"), .keyboard("textfield:Project Name", value: "next"), .keyboard("toolbar:keyboard", value: "chevron-down"), .keyboard("toolbar:keyboard", value: "done")], traits: [.focus, .keyboard]),
      formFlow.interactive("form", "autofill-and-submit", summary: "Tapping Autofill Valid and submitting shows green Validation Passed banner and Release Scheduled alert.", interactions: [.tap("button:Autofill Valid"), .tap("button:Validate & Schedule Release")], traits: [.overlay, .selected]),
    ]

    let listFlow = ViewScope(gallery: .mobile, sourceFile: file("Flows/InteractiveListFlowView.swift"), viewName: "InteractiveListFlowView", itemID: nil, basePath: "mobile/flows/interactive-list", defaultRoute: "GALLERY_FLOW_SUBPAGE=list")
    specs += [
      listFlow.initial("state-machine", "loaded", summary: "Loaded state showing Pinned and Workspace Queue sections with priority badges.", params: ["initialState": "loaded"]),
      listFlow.initial("state-machine", "loading", summary: "Loading state showing ProgressView and 3 redacted placeholder rows.", route: .custom("GALLERY_FLOW_SUBPAGE=list-loading"), params: ["initialState": "loading"], traits: [.loading]),
      listFlow.initial("state-machine", "empty", summary: "Empty state displaying ContentUnavailableView with Restore Sample Tasks CTA.", route: .custom("GALLERY_FLOW_SUBPAGE=list-empty"), params: ["initialState": "empty"], traits: [.empty]),
      listFlow.initial("state-machine", "error", summary: "Error state displaying Sync Interrupted ContentUnavailableView with Retry Sync CTA.", route: .custom("GALLERY_FLOW_SUBPAGE=list-error"), params: ["initialState": "error"], traits: [.error]),
      listFlow.interactive("row", "swipe-actions", summary: "Leading swipe Complete/Pin and trailing swipe Archive/Delete mutate sections and badges.", interactions: [.swipe("row:task-0", value: "leading:Complete"), .swipe("row:task-1", value: "trailing:Archive")], traits: [.gesture, .toggled]),
      listFlow.interactive("list", "pull-to-refresh", summary: "Pulling down triggers .refreshable async sync and updates timestamp.", interactions: [.scroll("list:Interactive List", value: "pull-to-refresh"), .waitAsync("refreshable", value: "600ms")], traits: [.gesture, .loading]),
    ]

    // Motion & Layout
    let motion = ViewScope(gallery: .mobile, sourceFile: file("Motion/MotionLayoutTabView.swift"), viewName: "MotionLayoutTabView", itemID: nil, basePath: "mobile/motion", defaultRoute: "GALLERY_TAB=motion")
    specs += [
      motion.initial("layout", "portrait-default", summary: "Sticky material section headers, compact ViewThatFits bar, 2-column LazyVGrid, collapsed matchedGeometry card, sliders, and gesture canvas.", traits: [.resting, .adaptive]),
      motion.interactive("layout", "landscape-wide", summary: "Landscape width switches ViewThatFits to single-line wide bar and expands LazyVGrid to 4 columns.", interactions: [.resize("viewport", value: "landscape")], traits: [.adaptive]),
      motion.interactive("hero-card", "expanded", summary: "Tapping Matched Geometry card morphs badge and title into expanded layout with spring physics.", interactions: [.tap("card:Matched Geometry Transition"), .waitAsync("animation:spring", value: "450ms")], traits: [.animated, .toggled]),
      motion.interactive("grid", "select-tile-and-bouncy-preset", summary: "Selecting a pattern tile highlights its border and Bouncy preset updates spring parameters.", interactions: [.select("grid:pattern-tiles", value: "geometry"), .tap("button:Bouncy")], traits: [.selected, .animated]),
      motion.interactive("gesture-canvas", "drag-and-pinch", summary: "Dragging orb and applying MagnifyGesture tests clamped offset and scale bounds.", interactions: [.drag("orb:Drag / Pinch", value: "dx=60,dy=-20"), .pinch("orb:Drag / Pinch", value: "scale=1.35")], traits: [.gesture]),
    ]

    // Shared helper views
    let iconBadge = ViewScope(gallery: .mobile, sourceFile: file("Shared/GallerySharedViews.swift"), viewName: "GalleryIconBadge", itemID: nil, basePath: "mobile/shared/icon-badge", defaultRoute: nil)
    specs += [
      iconBadge.initial("icon", "sf-symbol", summary: "Generic GalleryIconBadge initialized via Image systemName convenience init.", params: ["icon": "systemName:capsule.inset.filled", "size": "30"]),
      iconBadge.initial("icon", "custom-template-image", summary: "Generic GalleryIconBadge initialized with templated SwiftLogo asset Image.", params: ["icon": "asset:SwiftLogo", "size": "38"]),
    ]

    let pillBadge = ViewScope(gallery: .mobile, sourceFile: file("Shared/GallerySharedViews.swift"), viewName: "GalleryPillBadge", itemID: nil, basePath: "mobile/shared/pill-badge", defaultRoute: nil)
    specs += [
      pillBadge.initial("pill", "text-only", summary: "Tinted capsule pill badge without leading symbol.", params: ["title": "Blue", "systemImage": "nil"]),
      pillBadge.initial("pill", "with-icon", summary: "Tinted capsule pill badge with leading SF Symbol.", params: ["title": "Verified", "systemImage": "checkmark.seal.fill"]),
      pillBadge.initial("pill", "liquid-glass", summary: "Capsule pill badge rendered with .glassEffect(.regular.tint(...), in: Capsule()).", params: ["title": "Beta", "material": "glass"], traits: [.resting, .liquidGlass], exclusions: [.mobileLiquidGlass]),
    ]

    let inspectorSheet = ViewScope(gallery: .mobile, sourceFile: file("Shared/GallerySharedViews.swift"), viewName: "NativeInspectorSheet", itemID: nil, basePath: "mobile/shared/inspector-sheet", defaultRoute: "GALLERY_SHEET=1")
    specs += [
      inspectorSheet.initial("sheet", "medium-detent", summary: "NativeInspectorSheet presented at .medium detent with appearance picker, accent swatches, toggles, and safeAreaInset Apply bar.", params: ["GALLERY_SHEET": "1", "detent": "medium"], traits: [.overlay, .resting]),
      inspectorSheet.interactive("sheet", "large-detent", summary: "Dragging grabber expands NativeInspectorSheet to .large detent revealing reset action.", interactions: [.drag("sheet:drag-indicator", value: "detent=large")], traits: [.overlay, .adaptive]),
      inspectorSheet.interactive("sheet", "configure-and-apply", summary: "Selecting accent, toggling Compact Density and Translucent Backdrop, and tapping Apply Settings.", interactions: [.select("swatch:accent", value: "Coral"), .toggle("toggle:Compact Row Density", value: "true"), .toggle("toggle:Translucent Sheet Backdrop", value: "false"), .tap("button:Apply Settings")], traits: [.overlay, .selected, .toggled]),
    ]

    // ThemeTabView
    let themeTab = ViewScope(gallery: .mobile, sourceFile: file("Theme/ThemeTabView.swift"), viewName: "ThemeTabView", itemID: nil, basePath: "mobile/theme", defaultRoute: "GALLERY_TAB=theme")
    specs += [
      themeTab.initial("sections", "default", summary: "Appearance segmented picker, 4 surface swatches, 4 accent circles, density typography preview, semantic tokens, and sheet trigger."),
      themeTab.interactive("accent-density", "coral-compact", summary: "Choosing Coral accent and Compact density updates active token, swatches, and row spacing.", interactions: [.select("swatch:accent", value: "Coral"), .select("picker:Density", value: "Compact")], traits: [.selected, .adaptive]),
      themeTab.interactive("appearance", "override-scheme", summary: "Switching Appearance segmented picker between Light and Dark updates swatches and footer style readout.", interactions: [.select("picker:Appearance", value: "Dark")], traits: [.selected], appearances: [.dark]),
      themeTab.interactive("actions", "open-inspector-and-reset", summary: "Opening Native Inspector Sheet from Theme tab and resetting defaults via toolbar Reset.", interactions: [.presentOverlay("button:Open Native Inspector Sheet"), .dismissOverlay("button:Done"), .tap("button:Reset")], traits: [.overlay]),
    ]

    return specs
  }
}
