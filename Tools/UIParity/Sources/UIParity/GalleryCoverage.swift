import Foundation

// MARK: - Plan Export Schema

/// Reference-to-target platform mapping for one gallery family.
public struct GalleryPlatformMatrix: Codable, Equatable, Hashable, Sendable {
  public let gallery: GalleryKind
  public let referencePlatform: ParityPlatform
  public let targetPlatforms: [ParityPlatform]

  public init(
    gallery: GalleryKind,
    referencePlatform: ParityPlatform,
    targetPlatforms: [ParityPlatform]
  ) {
    self.gallery = gallery
    self.referencePlatform = referencePlatform
    self.targetPlatforms = targetPlatforms
  }
}

/// Planned item totals grouped by CrossSwiftUI target platform.
public struct GalleryPlanPlatformSummary: Codable, Equatable, Hashable, Sendable {
  public let targetPlatform: ParityPlatform
  public let galleries: [GalleryKind]
  public let referencePlatforms: [ParityPlatform]
  public let totalPlanItemCount: Int
  public let activePlanItemCount: Int
  public let initialOnlyPlanItemCount: Int
  public let interactivePlanItemCount: Int
  public let excludedPlanItemCount: Int

  public init(
    targetPlatform: ParityPlatform,
    galleries: [GalleryKind],
    referencePlatforms: [ParityPlatform],
    totalPlanItemCount: Int,
    activePlanItemCount: Int,
    initialOnlyPlanItemCount: Int,
    interactivePlanItemCount: Int,
    excludedPlanItemCount: Int
  ) {
    self.targetPlatform = targetPlatform
    self.galleries = galleries
    self.referencePlatforms = referencePlatforms
    self.totalPlanItemCount = totalPlanItemCount
    self.activePlanItemCount = activePlanItemCount
    self.initialOnlyPlanItemCount = initialOnlyPlanItemCount
    self.interactivePlanItemCount = interactivePlanItemCount
    self.excludedPlanItemCount = excludedPlanItemCount
  }
}

/// High-level totals for a declarative UI parity plan.
public struct GalleryPlanSummary: Codable, Equatable, Hashable, Sendable {
  public let totalViews: Int
  public let activeViews: Int
  public let excludedViews: Int
  public let totalPlanItems: Int
  public let activePlanItems: Int
  public let initialOnlyPlanItems: Int
  public let interactivePlanItems: Int
  public let excludedPlanItems: Int
  public let desktopViews: Int
  public let mobileViews: Int
  public let desktopPlanItems: Int
  public let mobilePlanItems: Int

  public init(
    totalViews: Int,
    activeViews: Int,
    excludedViews: Int,
    totalPlanItems: Int,
    activePlanItems: Int,
    initialOnlyPlanItems: Int,
    interactivePlanItems: Int,
    excludedPlanItems: Int,
    desktopViews: Int,
    mobileViews: Int,
    desktopPlanItems: Int,
    mobilePlanItems: Int
  ) {
    self.totalViews = totalViews
    self.activeViews = activeViews
    self.excludedViews = excludedViews
    self.totalPlanItems = totalPlanItems
    self.activePlanItems = activePlanItems
    self.initialOnlyPlanItems = initialOnlyPlanItems
    self.interactivePlanItems = interactivePlanItems
    self.excludedPlanItems = excludedPlanItems
    self.desktopViews = desktopViews
    self.mobileViews = mobileViews
    self.desktopPlanItems = desktopPlanItems
    self.mobilePlanItems = mobilePlanItems
  }
}

/// Complete, declarative parity plan derived from a `GalleryInventory`.
/// Declares what views, states, interactions, exclusions, and platforms must be covered without asserting pass/fail results.
public struct GalleryPlan: Codable, Equatable, Sendable {
  public static let declarativePlanScope = "declarative-parity-plan-not-verification-result"

  public let schemaVersion: Int
  public let planScope: String
  public let desktopItemIDs: [String]
  public let mobileComponentIDs: [String]
  public let platformMatrix: [GalleryPlatformMatrix]
  public let exclusions: [GalleryExclusion]
  public let summary: GalleryPlanSummary
  public let byTargetPlatform: [GalleryPlanPlatformSummary]
  public let interactivePlanItemIDs: [String]
  public let excludedPlanItemIDs: [String]
  public let views: [GalleryViewRecord]
  public let specs: [GalleryStateSpec]

  /// Canonical parity plan derived from `GalleryInventory.standard`.
  public static let standard: GalleryPlan = GalleryPlan(inventory: .standard)

  public init(inventory: GalleryInventory) {
    let activeSpecs = inventory.specs.filter { $0.exclusions.isEmpty }
    let excludedSpecs = inventory.specs.filter { !$0.exclusions.isEmpty }
    let initialOnlySpecs = activeSpecs.filter { $0.setupMode == .initialOnly }
    let interactiveSpecs = activeSpecs.filter { $0.setupMode == .interactive }
    let excludedViewsCount = inventory.views.filter { !$0.exclusions.isEmpty }.count

    let presentGalleries = GalleryKind.allCases.filter { gallery in
      inventory.specs.contains { $0.gallery == gallery }
        || inventory.views.contains { $0.gallery == gallery }
    }
    let matrix = presentGalleries.map { gallery in
      GalleryPlatformMatrix(
        gallery: gallery,
        referencePlatform: gallery.referencePlatform,
        targetPlatforms: gallery.defaultTargetPlatforms
      )
    }

    let presentExclusionSet = Set(
      inventory.views.flatMap(\.exclusions) + inventory.specs.flatMap(\.exclusions))
    let orderedExclusions = GalleryExclusion.allCases.filter { presentExclusionSet.contains($0) }

    let orderedTargets = GalleryCoverage.orderedTargetPlatforms(in: inventory)
    let platformSummaries = orderedTargets.map { target -> GalleryPlanPlatformSummary in
      let matchingSpecs = inventory.specs.filter { $0.targetPlatforms.contains(target) }
      let matchingActive = matchingSpecs.filter { $0.exclusions.isEmpty }
      let matchingGalleries = GalleryKind.allCases.filter { gallery in
        matchingSpecs.contains { $0.gallery == gallery }
      }
      let matchingReferences = ParityPlatform.allCases.filter { platform in
        matchingSpecs.contains { $0.referencePlatform == platform }
      }
      return GalleryPlanPlatformSummary(
        targetPlatform: target,
        galleries: matchingGalleries,
        referencePlatforms: matchingReferences,
        totalPlanItemCount: matchingSpecs.count,
        activePlanItemCount: matchingActive.count,
        initialOnlyPlanItemCount: matchingActive.filter { $0.setupMode == .initialOnly }.count,
        interactivePlanItemCount: matchingActive.filter { $0.setupMode == .interactive }.count,
        excludedPlanItemCount: matchingSpecs.count - matchingActive.count
      )
    }

    self.schemaVersion = inventory.schemaVersion
    self.planScope = Self.declarativePlanScope
    self.desktopItemIDs = inventory.desktopItemIDs
    self.mobileComponentIDs = inventory.mobileComponentIDs
    self.platformMatrix = matrix
    self.exclusions = orderedExclusions
    self.summary = GalleryPlanSummary(
      totalViews: inventory.views.count,
      activeViews: inventory.views.count - excludedViewsCount,
      excludedViews: excludedViewsCount,
      totalPlanItems: inventory.specs.count,
      activePlanItems: activeSpecs.count,
      initialOnlyPlanItems: initialOnlySpecs.count,
      interactivePlanItems: interactiveSpecs.count,
      excludedPlanItems: excludedSpecs.count,
      desktopViews: inventory.views.filter { $0.gallery == .desktop }.count,
      mobileViews: inventory.views.filter { $0.gallery == .mobile }.count,
      desktopPlanItems: inventory.specs.filter { $0.gallery == .desktop }.count,
      mobilePlanItems: inventory.specs.filter { $0.gallery == .mobile }.count
    )
    self.byTargetPlatform = platformSummaries
    self.interactivePlanItemIDs = interactiveSpecs.map(\.id)
    self.excludedPlanItemIDs = excludedSpecs.map(\.id)
    self.views = inventory.views
    self.specs = inventory.specs
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted {
      formatting.insert(.prettyPrinted)
    }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }

  public static func decode(from data: Data) throws -> GalleryPlan {
    try JSONDecoder().decode(GalleryPlan.self, from: data)
  }
}

// MARK: - Coverage Schema

/// Sample-to-plan association state for a single plan item.
/// Association never implies behavioral verification or visual/pixel parity pass.
public enum GalleryPlanAssociationStatus: String, Codable, Equatable, Hashable, Sendable {
  /// Explicitly excluded by plan rules (for example, `mobile-liquid-glass`).
  case excluded
  /// Active plan item with no associated reference sample yet.
  case unlinked
  /// Active plan item associated with reference sample(s), but missing one or more required appearances.
  case linkedPartialAppearances = "linked-partial-appearances"
  /// Active plan item associated with reference sample(s) across all required appearances.
  /// Still requires behavioral and cross-platform pixel verification.
  case linkedAllAppearances = "linked-all-appearances"
}

/// Explicit verification marker clarifying that manifest association never equals parity verification.
public enum GalleryVerificationState: String, Codable, Equatable, Hashable, Sendable {
  case unverifiedAssociationOnly = "unverified-association-only"
}

/// Summary of one deduplicated reference manifest page ingested during coverage evaluation.
public struct GalleryManifestInputSummary: Codable, Equatable, Hashable, Sendable {
  public let pageID: String
  public let templateID: String
  public let title: String
  public let gallery: GalleryKind
  public let referencePlatform: ParityPlatform
  public let category: String
  public let appearance: ParityAppearance
  public let cellCount: Int
  public let linkedCellCount: Int
  public let unlinkedCellCount: Int

  public init(
    pageID: String,
    templateID: String,
    title: String,
    gallery: GalleryKind,
    referencePlatform: ParityPlatform,
    category: String,
    appearance: ParityAppearance,
    cellCount: Int,
    linkedCellCount: Int,
    unlinkedCellCount: Int
  ) {
    self.pageID = pageID
    self.templateID = templateID
    self.title = title
    self.gallery = gallery
    self.referencePlatform = referencePlatform
    self.category = category
    self.appearance = appearance
    self.cellCount = cellCount
    self.linkedCellCount = linkedCellCount
    self.unlinkedCellCount = unlinkedCellCount
  }
}

/// Deduplicated record of one reference gallery cell sample across appearances and pages.
public struct GallerySampleAssociation: Codable, Equatable, Hashable, Sendable {
  public let sampleID: String
  public let gallery: GalleryKind
  public let referencePlatform: ParityPlatform
  public let targetPlatforms: [ParityPlatform]
  public let appearances: [ParityAppearance]
  public let pageIDs: [String]
  public let planIDs: [String]

  public init(
    sampleID: String,
    gallery: GalleryKind,
    referencePlatform: ParityPlatform,
    targetPlatforms: [ParityPlatform],
    appearances: [ParityAppearance],
    pageIDs: [String],
    planIDs: [String]
  ) {
    self.sampleID = sampleID
    self.gallery = gallery
    self.referencePlatform = referencePlatform
    self.targetPlatforms = targetPlatforms
    self.appearances = appearances
    self.pageIDs = pageIDs
    self.planIDs = planIDs
  }
}

/// Sample association coverage for one declarative plan item (`GalleryStateSpec`).
public struct GalleryPlanItemCoverage: Codable, Equatable, Hashable, Sendable {
  public let planID: String
  public let gallery: GalleryKind
  public let viewID: String?
  public let viewName: String
  public let sourceFile: String
  public let itemID: String?
  public let control: String
  public let state: String
  public let setupMode: GallerySetupMode
  public let referencePlatform: ParityPlatform
  public let targetPlatforms: [ParityPlatform]
  public let requiredAppearances: [ParityAppearance]
  public let linkedAppearances: [ParityAppearance]
  public let missingAppearances: [ParityAppearance]
  public let sampleIDs: [String]
  public let sampleAppearancesByID: [String: [ParityAppearance]]
  public let exclusions: [GalleryExclusion]
  public let isExcluded: Bool
  public let requiresInteractionVerification: Bool
  public let hasLinkedSamples: Bool
  public let hasAllRequiredAppearances: Bool
  public let associationStatus: GalleryPlanAssociationStatus
  public let verificationState: GalleryVerificationState
  public let behaviorVerified: Bool
  public let pixelVerified: Bool

  public init(
    planID: String,
    gallery: GalleryKind,
    viewID: String?,
    viewName: String,
    sourceFile: String,
    itemID: String?,
    control: String,
    state: String,
    setupMode: GallerySetupMode,
    referencePlatform: ParityPlatform,
    targetPlatforms: [ParityPlatform],
    requiredAppearances: [ParityAppearance],
    linkedAppearances: [ParityAppearance],
    missingAppearances: [ParityAppearance],
    sampleIDs: [String],
    sampleAppearancesByID: [String: [ParityAppearance]],
    exclusions: [GalleryExclusion],
    isExcluded: Bool,
    requiresInteractionVerification: Bool,
    hasLinkedSamples: Bool,
    hasAllRequiredAppearances: Bool,
    associationStatus: GalleryPlanAssociationStatus,
    verificationState: GalleryVerificationState,
    behaviorVerified: Bool,
    pixelVerified: Bool
  ) {
    self.planID = planID
    self.gallery = gallery
    self.viewID = viewID
    self.viewName = viewName
    self.sourceFile = sourceFile
    self.itemID = itemID
    self.control = control
    self.state = state
    self.setupMode = setupMode
    self.referencePlatform = referencePlatform
    self.targetPlatforms = targetPlatforms
    self.requiredAppearances = requiredAppearances
    self.linkedAppearances = linkedAppearances
    self.missingAppearances = missingAppearances
    self.sampleIDs = sampleIDs
    self.sampleAppearancesByID = sampleAppearancesByID
    self.exclusions = exclusions
    self.isExcluded = isExcluded
    self.requiresInteractionVerification = requiresInteractionVerification
    self.hasLinkedSamples = hasLinkedSamples
    self.hasAllRequiredAppearances = hasAllRequiredAppearances
    self.associationStatus = associationStatus
    self.verificationState = verificationState
    self.behaviorVerified = behaviorVerified
    self.pixelVerified = pixelVerified
  }
}

/// Sample association coverage aggregated per SwiftUI `View` record.
public struct GalleryViewCoverage: Codable, Equatable, Hashable, Sendable {
  public let viewID: String
  public let gallery: GalleryKind
  public let typeName: String
  public let sourceFile: String
  public let role: GalleryViewRole
  public let catalogItemID: String?
  public let exclusions: [GalleryExclusion]
  public let isExcluded: Bool
  public let totalPlanItemCount: Int
  public let activePlanItemCount: Int
  public let linkedPlanItemCount: Int
  public let unlinkedPlanItemCount: Int
  public let interactivePlanItemCount: Int
  public let excludedPlanItemCount: Int
  public let planItemIDs: [String]
  public let linkedPlanItemIDs: [String]
  public let unlinkedPlanItemIDs: [String]
  public let interactivePlanItemIDs: [String]
  public let excludedPlanItemIDs: [String]
  public let sampleIDs: [String]
  public let appearances: [ParityAppearance]
  public let verificationState: GalleryVerificationState
  public let behaviorVerified: Bool
  public let pixelVerified: Bool

  public init(
    viewID: String,
    gallery: GalleryKind,
    typeName: String,
    sourceFile: String,
    role: GalleryViewRole,
    catalogItemID: String?,
    exclusions: [GalleryExclusion],
    isExcluded: Bool,
    totalPlanItemCount: Int,
    activePlanItemCount: Int,
    linkedPlanItemCount: Int,
    unlinkedPlanItemCount: Int,
    interactivePlanItemCount: Int,
    excludedPlanItemCount: Int,
    planItemIDs: [String],
    linkedPlanItemIDs: [String],
    unlinkedPlanItemIDs: [String],
    interactivePlanItemIDs: [String],
    excludedPlanItemIDs: [String],
    sampleIDs: [String],
    appearances: [ParityAppearance],
    verificationState: GalleryVerificationState,
    behaviorVerified: Bool,
    pixelVerified: Bool
  ) {
    self.viewID = viewID
    self.gallery = gallery
    self.typeName = typeName
    self.sourceFile = sourceFile
    self.role = role
    self.catalogItemID = catalogItemID
    self.exclusions = exclusions
    self.isExcluded = isExcluded
    self.totalPlanItemCount = totalPlanItemCount
    self.activePlanItemCount = activePlanItemCount
    self.linkedPlanItemCount = linkedPlanItemCount
    self.unlinkedPlanItemCount = unlinkedPlanItemCount
    self.interactivePlanItemCount = interactivePlanItemCount
    self.excludedPlanItemCount = excludedPlanItemCount
    self.planItemIDs = planItemIDs
    self.linkedPlanItemIDs = linkedPlanItemIDs
    self.unlinkedPlanItemIDs = unlinkedPlanItemIDs
    self.interactivePlanItemIDs = interactivePlanItemIDs
    self.excludedPlanItemIDs = excludedPlanItemIDs
    self.sampleIDs = sampleIDs
    self.appearances = appearances
    self.verificationState = verificationState
    self.behaviorVerified = behaviorVerified
    self.pixelVerified = pixelVerified
  }
}

/// Sample association coverage aggregated per CrossSwiftUI target platform.
public struct GalleryTargetPlatformCoverage: Codable, Equatable, Hashable, Sendable {
  public let targetPlatform: ParityPlatform
  public let galleries: [GalleryKind]
  public let referencePlatforms: [ParityPlatform]
  public let totalPlanItemCount: Int
  public let activePlanItemCount: Int
  public let linkedPlanItemCount: Int
  public let linkedAllAppearancesPlanItemCount: Int
  public let linkedPartialAppearancesPlanItemCount: Int
  public let unlinkedPlanItemCount: Int
  public let interactivePlanItemCount: Int
  public let excludedPlanItemCount: Int
  public let sampleIDs: [String]
  public let appearances: [ParityAppearance]
  public let sampleAppearancesByID: [String: [ParityAppearance]]
  public let unlinkedPlanItemIDs: [String]
  public let interactivePlanItemIDs: [String]
  public let excludedPlanItemIDs: [String]
  public let verificationState: GalleryVerificationState
  public let behaviorVerified: Bool
  public let pixelVerified: Bool

  public init(
    targetPlatform: ParityPlatform,
    galleries: [GalleryKind],
    referencePlatforms: [ParityPlatform],
    totalPlanItemCount: Int,
    activePlanItemCount: Int,
    linkedPlanItemCount: Int,
    linkedAllAppearancesPlanItemCount: Int,
    linkedPartialAppearancesPlanItemCount: Int,
    unlinkedPlanItemCount: Int,
    interactivePlanItemCount: Int,
    excludedPlanItemCount: Int,
    sampleIDs: [String],
    appearances: [ParityAppearance],
    sampleAppearancesByID: [String: [ParityAppearance]],
    unlinkedPlanItemIDs: [String],
    interactivePlanItemIDs: [String],
    excludedPlanItemIDs: [String],
    verificationState: GalleryVerificationState,
    behaviorVerified: Bool,
    pixelVerified: Bool
  ) {
    self.targetPlatform = targetPlatform
    self.galleries = galleries
    self.referencePlatforms = referencePlatforms
    self.totalPlanItemCount = totalPlanItemCount
    self.activePlanItemCount = activePlanItemCount
    self.linkedPlanItemCount = linkedPlanItemCount
    self.linkedAllAppearancesPlanItemCount = linkedAllAppearancesPlanItemCount
    self.linkedPartialAppearancesPlanItemCount = linkedPartialAppearancesPlanItemCount
    self.unlinkedPlanItemCount = unlinkedPlanItemCount
    self.interactivePlanItemCount = interactivePlanItemCount
    self.excludedPlanItemCount = excludedPlanItemCount
    self.sampleIDs = sampleIDs
    self.appearances = appearances
    self.sampleAppearancesByID = sampleAppearancesByID
    self.unlinkedPlanItemIDs = unlinkedPlanItemIDs
    self.interactivePlanItemIDs = interactivePlanItemIDs
    self.excludedPlanItemIDs = excludedPlanItemIDs
    self.verificationState = verificationState
    self.behaviorVerified = behaviorVerified
    self.pixelVerified = pixelVerified
  }
}

/// Explicitly excluded plan item entry (such as Mobile Liquid Glass experiments).
public struct GalleryExcludedPlanItem: Codable, Equatable, Hashable, Sendable {
  public let planID: String
  public let gallery: GalleryKind
  public let viewID: String?
  public let viewName: String
  public let setupMode: GallerySetupMode
  public let exclusions: [GalleryExclusion]
  public let sampleIDs: [String]
  public let linkedAppearances: [ParityAppearance]

  public init(
    planID: String,
    gallery: GalleryKind,
    viewID: String?,
    viewName: String,
    setupMode: GallerySetupMode,
    exclusions: [GalleryExclusion],
    sampleIDs: [String],
    linkedAppearances: [ParityAppearance]
  ) {
    self.planID = planID
    self.gallery = gallery
    self.viewID = viewID
    self.viewName = viewName
    self.setupMode = setupMode
    self.exclusions = exclusions
    self.sampleIDs = sampleIDs
    self.linkedAppearances = linkedAppearances
  }
}

/// Summary totals for a reference-manifest-to-plan coverage report.
public struct GalleryCoverageSummary: Codable, Equatable, Hashable, Sendable {
  public let inputManifestCount: Int
  public let uniquePageCount: Int
  public let duplicateInputManifestCount: Int
  public let uniqueSampleCount: Int
  public let linkedSampleCount: Int
  public let unlinkedSampleCount: Int
  public let totalViews: Int
  public let activeViews: Int
  public let viewsWithLinkedSamples: Int
  public let excludedViews: Int
  public let totalPlanItems: Int
  public let activePlanItems: Int
  public let linkedPlanItems: Int
  public let linkedAllAppearancesPlanItems: Int
  public let linkedPartialAppearancesPlanItems: Int
  public let unlinkedPlanItems: Int
  public let interactiveVerificationPlanItems: Int
  public let excludedPlanItems: Int
  public let behaviorVerifiedPlanItems: Int
  public let pixelVerifiedPlanItems: Int

  public init(
    inputManifestCount: Int,
    uniquePageCount: Int,
    duplicateInputManifestCount: Int,
    uniqueSampleCount: Int,
    linkedSampleCount: Int,
    unlinkedSampleCount: Int,
    totalViews: Int,
    activeViews: Int,
    viewsWithLinkedSamples: Int,
    excludedViews: Int,
    totalPlanItems: Int,
    activePlanItems: Int,
    linkedPlanItems: Int,
    linkedAllAppearancesPlanItems: Int,
    linkedPartialAppearancesPlanItems: Int,
    unlinkedPlanItems: Int,
    interactiveVerificationPlanItems: Int,
    excludedPlanItems: Int,
    behaviorVerifiedPlanItems: Int,
    pixelVerifiedPlanItems: Int
  ) {
    self.inputManifestCount = inputManifestCount
    self.uniquePageCount = uniquePageCount
    self.duplicateInputManifestCount = duplicateInputManifestCount
    self.uniqueSampleCount = uniqueSampleCount
    self.linkedSampleCount = linkedSampleCount
    self.unlinkedSampleCount = unlinkedSampleCount
    self.totalViews = totalViews
    self.activeViews = activeViews
    self.viewsWithLinkedSamples = viewsWithLinkedSamples
    self.excludedViews = excludedViews
    self.totalPlanItems = totalPlanItems
    self.activePlanItems = activePlanItems
    self.linkedPlanItems = linkedPlanItems
    self.linkedAllAppearancesPlanItems = linkedAllAppearancesPlanItems
    self.linkedPartialAppearancesPlanItems = linkedPartialAppearancesPlanItems
    self.unlinkedPlanItems = unlinkedPlanItems
    self.interactiveVerificationPlanItems = interactiveVerificationPlanItems
    self.excludedPlanItems = excludedPlanItems
    self.behaviorVerifiedPlanItems = behaviorVerifiedPlanItems
    self.pixelVerifiedPlanItems = pixelVerifiedPlanItems
  }
}

/// Complete coverage report associating exported Apple reference manifests with a `GalleryInventory`.
/// Reports sample association only and never equates screenshots or manifest entries with behavioral or pixel verification.
public struct GalleryCoverageReport: Codable, Equatable, Sendable {
  public static let associationOnlyScope =
    "sample-association-only-not-behavior-or-pixel-verification"

  public let schemaVersion: Int
  public let verdictScope: String
  public let verificationState: GalleryVerificationState
  public let behaviorVerified: Bool
  public let pixelVerified: Bool
  public let summary: GalleryCoverageSummary
  public let pages: [GalleryManifestInputSummary]
  public let samples: [GallerySampleAssociation]
  public let unlinkedSampleIDs: [String]
  public let byTargetPlatform: [GalleryTargetPlatformCoverage]
  public let byView: [GalleryViewCoverage]
  public let byPlanItem: [GalleryPlanItemCoverage]
  public let unlinkedPlanItemIDs: [String]
  public let partialAppearancePlanItemIDs: [String]
  public let interactiveVerificationPlanItemIDs: [String]
  public let excludedPlanItemIDs: [String]
  public let excludedItems: [GalleryExcludedPlanItem]

  public init(
    schemaVersion: Int = 1,
    verdictScope: String = GalleryCoverageReport.associationOnlyScope,
    verificationState: GalleryVerificationState = .unverifiedAssociationOnly,
    behaviorVerified: Bool = false,
    pixelVerified: Bool = false,
    summary: GalleryCoverageSummary,
    pages: [GalleryManifestInputSummary],
    samples: [GallerySampleAssociation],
    unlinkedSampleIDs: [String],
    byTargetPlatform: [GalleryTargetPlatformCoverage],
    byView: [GalleryViewCoverage],
    byPlanItem: [GalleryPlanItemCoverage],
    unlinkedPlanItemIDs: [String],
    partialAppearancePlanItemIDs: [String],
    interactiveVerificationPlanItemIDs: [String],
    excludedPlanItemIDs: [String],
    excludedItems: [GalleryExcludedPlanItem]
  ) {
    self.schemaVersion = schemaVersion
    self.verdictScope = verdictScope
    self.verificationState = verificationState
    self.behaviorVerified = behaviorVerified
    self.pixelVerified = pixelVerified
    self.summary = summary
    self.pages = pages
    self.samples = samples
    self.unlinkedSampleIDs = unlinkedSampleIDs
    self.byTargetPlatform = byTargetPlatform
    self.byView = byView
    self.byPlanItem = byPlanItem
    self.unlinkedPlanItemIDs = unlinkedPlanItemIDs
    self.partialAppearancePlanItemIDs = partialAppearancePlanItemIDs
    self.interactiveVerificationPlanItemIDs = interactiveVerificationPlanItemIDs
    self.excludedPlanItemIDs = excludedPlanItemIDs
    self.excludedItems = excludedItems
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted {
      formatting.insert(.prettyPrinted)
    }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }

  public static func decode(from data: Data) throws -> GalleryCoverageReport {
    try JSONDecoder().decode(GalleryCoverageReport.self, from: data)
  }
}

// MARK: - Errors

/// Strict validation and I/O errors emitted by `GalleryCoverage`.
public enum GalleryCoverageError: Error, Equatable, Sendable, CustomStringConvertible {
  case unreadableManifestFile(path: String, detail: String)
  case invalidManifestJSON(path: String, detail: String)
  case invalidManifest(pageID: String, error: GalleryMeasurementError)
  case unsupportedManifestPlatform(pageID: String, platform: String)
  case blankCellID(pageID: String, index: Int)
  case cellPlatformMismatch(
    pageID: String, cellID: String, cellPlatform: String, manifestPlatform: String)
  case blankPlanID(pageID: String, cellID: String)
  case unknownPlanID(pageID: String, cellID: String, planID: String)
  case crossGalleryPlanAssociation(
    pageID: String,
    cellID: String,
    cellGallery: GalleryKind,
    planID: String,
    planGallery: GalleryKind
  )
  case conflictingSamplePlatform(
    sampleID: String, existingGallery: GalleryKind, conflictingGallery: GalleryKind)
  case conflictingSamplePlanIDs(
    sampleID: String, existingPlanIDs: [String], conflictingPlanIDs: [String])
  case duplicatePageMetadataMismatch(pageID: String, detail: String)
  case duplicateTemplateAppearanceConflict(
    templateID: String, appearance: ParityAppearance, firstPageID: String, secondPageID: String)
  case conflictingTemplateMetadata(templateID: String, detail: String)

  public var description: String {
    switch self {
    case .unreadableManifestFile(let path, let detail):
      return "Unreadable manifest file '\(path)': \(detail)"
    case .invalidManifestJSON(let path, let detail):
      return "Invalid gallery manifest JSON in '\(path)': \(detail)"
    case .invalidManifest(let pageID, let error):
      let label = pageID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "<unnamed>" : pageID
      return "Invalid gallery manifest '\(label)': \(error)"
    case .unsupportedManifestPlatform(let pageID, let platform):
      return "Manifest '\(pageID)' has unsupported gallery platform '\(platform)'; expected 'desktop' or 'mobile'"
    case .blankCellID(let pageID, let index):
      return "Manifest '\(pageID)' contains a blank cell id at index \(index)"
    case .cellPlatformMismatch(let pageID, let cellID, let cellPlatform, let manifestPlatform):
      return "Cell '\(cellID)' in manifest '\(pageID)' has platform '\(cellPlatform)', which contradicts manifest platform '\(manifestPlatform)'"
    case .blankPlanID(let pageID, let cellID):
      return "Cell '\(cellID)' in manifest '\(pageID)' contains a blank planID"
    case .unknownPlanID(let pageID, let cellID, let planID):
      return "Cell '\(cellID)' in manifest '\(pageID)' references unknown planID '\(planID)'"
    case .crossGalleryPlanAssociation(let pageID, let cellID, let cellGallery, let planID, let planGallery):
      return "Cell '\(cellID)' in \(cellGallery.rawValue) manifest '\(pageID)' cannot associate with \(planGallery.rawValue) planID '\(planID)'"
    case .conflictingSamplePlatform(let sampleID, let existingGallery, let conflictingGallery):
      return "Sample '\(sampleID)' appears under conflicting galleries '\(existingGallery.rawValue)' and '\(conflictingGallery.rawValue)'"
    case .conflictingSamplePlanIDs(let sampleID, let existingPlanIDs, let conflictingPlanIDs):
      return "Sample '\(sampleID)' declares contradictory planIDs \(existingPlanIDs) vs \(conflictingPlanIDs)"
    case .duplicatePageMetadataMismatch(let pageID, let detail):
      return "Duplicate pageID '\(pageID)' has conflicting metadata: \(detail)"
    case .duplicateTemplateAppearanceConflict(let templateID, let appearance, let firstPageID, let secondPageID):
      return "Template '\(templateID)' (\(appearance.rawValue)) is declared by conflicting pageIDs '\(firstPageID)' and '\(secondPageID)'"
    case .conflictingTemplateMetadata(let templateID, let detail):
      return "Template '\(templateID)' has conflicting metadata across appearances: \(detail)"
    }
  }
}

// MARK: - Coverage Evaluation Engine

public enum GalleryCoverage {
  /// Returns the canonical declarative parity plan for the given inventory.
  public static func plan(for inventory: GalleryInventory = .standard) -> GalleryPlan {
    GalleryPlan(inventory: inventory)
  }

  /// Loads one or more manifest JSON files from disk and evaluates plan coverage.
  /// Never ignores unreadable, corrupted, or conflicting files.
  public static func evaluate(
    manifestURLs: [URL],
    inventory: GalleryInventory = .standard
  ) throws -> GalleryCoverageReport {
    var manifests: [GalleryPageManifest] = []
    manifests.reserveCapacity(manifestURLs.count)
    for url in manifestURLs {
      let data: Data
      do {
        data = try Data(contentsOf: url)
      } catch {
        throw GalleryCoverageError.unreadableManifestFile(path: url.path, detail: "\(error)")
      }
      do {
        manifests.append(try GalleryPageManifest.decode(from: data))
      } catch {
        throw GalleryCoverageError.invalidManifestJSON(path: url.path, detail: "\(error)")
      }
    }
    return try evaluate(manifests: manifests, inventory: inventory)
  }

  /// Evaluates sample-to-plan coverage across one or more decoded reference page manifests.
  public static func evaluate(
    manifests: [GalleryPageManifest],
    inventory: GalleryInventory = .standard
  ) throws -> GalleryCoverageReport {
    let specsByID = inventory.specsByID

    var uniquePagesByID: [String: GalleryPageManifest] = [:]
    var pageIDByTemplateAppearance: [TemplateAppearanceKey: String] = [:]
    var templateMetaByID: [String: TemplateMetadata] = [:]
    var duplicateInputManifestCount = 0

    var samplesByID: [String: SampleAccumulator] = [:]
    var pageSummaries: [GalleryManifestInputSummary] = []

    for manifest in manifests {
      do {
        try manifest.validate()
      } catch let error as GalleryMeasurementError {
        if case .emptyCellID(let index) = error {
          throw GalleryCoverageError.blankCellID(pageID: manifest.pageID, index: index)
        }
        throw GalleryCoverageError.invalidManifest(pageID: manifest.pageID, error: error)
      }

      guard let gallery = GalleryKind(rawValue: manifest.platform) else {
        throw GalleryCoverageError.unsupportedManifestPlatform(
          pageID: manifest.pageID, platform: manifest.platform)
      }
      guard let appearance = ParityAppearance(rawValue: manifest.appearance) else {
        throw GalleryCoverageError.invalidManifest(
          pageID: manifest.pageID, error: .invalidAppearance(manifest.appearance))
      }

      // Deduplicate exact repeated page inputs while rejecting conflicting metadata for the same page or template.
      if let existing = uniquePagesByID[manifest.pageID] {
        if existing == manifest {
          duplicateInputManifestCount += 1
          continue
        }
        throw GalleryCoverageError.duplicatePageMetadataMismatch(
          pageID: manifest.pageID,
          detail: describePageDifference(existing: existing, incoming: manifest)
        )
      }

      let templateAppearanceKey = TemplateAppearanceKey(
        templateID: manifest.templateID, appearance: appearance)
      if let existingPageID = pageIDByTemplateAppearance[templateAppearanceKey] {
        throw GalleryCoverageError.duplicateTemplateAppearanceConflict(
          templateID: manifest.templateID,
          appearance: appearance,
          firstPageID: existingPageID,
          secondPageID: manifest.pageID
        )
      }

      let incomingTemplateMeta = TemplateMetadata(platform: manifest.platform, category: manifest.category)
      if let existingMeta = templateMetaByID[manifest.templateID], existingMeta != incomingTemplateMeta {
        throw GalleryCoverageError.conflictingTemplateMetadata(
          templateID: manifest.templateID,
          detail: "platform/category '\(existingMeta.platform)/\(existingMeta.category)' vs '\(incomingTemplateMeta.platform)/\(incomingTemplateMeta.category)'"
        )
      }

      var linkedCellCount = 0
      var unlinkedCellCount = 0

      // Validate all cells before mutating cross-page accumulators.
      var validatedCells: [(cellID: String, canonicalPlanIDs: [String])] = []
      validatedCells.reserveCapacity(manifest.cells.count)

      for (index, cell) in manifest.cells.enumerated() {
        let trimmedCellID = cell.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCellID.isEmpty, trimmedCellID == cell.id else {
          throw GalleryCoverageError.blankCellID(pageID: manifest.pageID, index: index)
        }
        guard cell.platform == manifest.platform else {
          throw GalleryCoverageError.cellPlatformMismatch(
            pageID: manifest.pageID,
            cellID: cell.id,
            cellPlatform: cell.platform,
            manifestPlatform: manifest.platform
          )
        }

        var canonicalPlanSet: Set<String> = []
        if let rawPlanIDs = cell.planIDs {
          for rawPlanID in rawPlanIDs {
            let trimmedPlanID = rawPlanID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedPlanID.isEmpty else {
              throw GalleryCoverageError.blankPlanID(pageID: manifest.pageID, cellID: cell.id)
            }
            guard let spec = specsByID[rawPlanID] else {
              throw GalleryCoverageError.unknownPlanID(
                pageID: manifest.pageID, cellID: cell.id, planID: rawPlanID)
            }
            guard spec.gallery == gallery else {
              throw GalleryCoverageError.crossGalleryPlanAssociation(
                pageID: manifest.pageID,
                cellID: cell.id,
                cellGallery: gallery,
                planID: rawPlanID,
                planGallery: spec.gallery
              )
            }
            canonicalPlanSet.insert(rawPlanID)
          }
        }

        let canonicalPlanIDs = canonicalPlanSet.sorted()
        if canonicalPlanIDs.isEmpty {
          unlinkedCellCount += 1
        } else {
          linkedCellCount += 1
        }
        validatedCells.append((cellID: cell.id, canonicalPlanIDs: canonicalPlanIDs))
      }

      uniquePagesByID[manifest.pageID] = manifest
      pageIDByTemplateAppearance[templateAppearanceKey] = manifest.pageID
      templateMetaByID[manifest.templateID] = incomingTemplateMeta

      pageSummaries.append(
        GalleryManifestInputSummary(
          pageID: manifest.pageID,
          templateID: manifest.templateID,
          title: manifest.title,
          gallery: gallery,
          referencePlatform: gallery.referencePlatform,
          category: manifest.category,
          appearance: appearance,
          cellCount: manifest.cells.count,
          linkedCellCount: linkedCellCount,
          unlinkedCellCount: unlinkedCellCount
        )
      )

      for validated in validatedCells {
        if var existing = samplesByID[validated.cellID] {
          guard existing.gallery == gallery else {
            throw GalleryCoverageError.conflictingSamplePlatform(
              sampleID: validated.cellID,
              existingGallery: existing.gallery,
              conflictingGallery: gallery
            )
          }
          guard existing.planIDs == validated.canonicalPlanIDs else {
            throw GalleryCoverageError.conflictingSamplePlanIDs(
              sampleID: validated.cellID,
              existingPlanIDs: existing.planIDs,
              conflictingPlanIDs: validated.canonicalPlanIDs
            )
          }
          existing.appearances.insert(appearance)
          existing.pageIDs.insert(manifest.pageID)
          samplesByID[validated.cellID] = existing
        } else {
          samplesByID[validated.cellID] = SampleAccumulator(
            sampleID: validated.cellID,
            gallery: gallery,
            planIDs: validated.canonicalPlanIDs,
            appearances: [appearance],
            pageIDs: [manifest.pageID]
          )
        }
      }
    }

    // Build deterministic sample association records.
    let sortedSamples = samplesByID.values
      .sorted { $0.sampleID < $1.sampleID }
      .map { acc in
        GallerySampleAssociation(
          sampleID: acc.sampleID,
          gallery: acc.gallery,
          referencePlatform: acc.gallery.referencePlatform,
          targetPlatforms: acc.gallery.defaultTargetPlatforms,
          appearances: orderedAppearances(acc.appearances),
          pageIDs: acc.pageIDs.sorted(),
          planIDs: acc.planIDs
        )
      }

    // Index sample associations by planID.
    var samplesByPlanID: [String: [GallerySampleAssociation]] = [:]
    for sample in sortedSamples {
      for planID in sample.planIDs {
        samplesByPlanID[planID, default: []].append(sample)
      }
    }

    // Map views by (gallery, sourceFile, typeName) so Desktop/Mobile views with the same name stay distinct.
    var viewByKey: [ViewKey: GalleryViewRecord] = [:]
    for view in inventory.views {
      viewByKey[ViewKey(view.gallery, view.sourceFile, view.typeName)] = view
    }

    // Evaluate each plan item in inventory order.
    var byPlanItem: [GalleryPlanItemCoverage] = []
    byPlanItem.reserveCapacity(inventory.specs.count)
    var planItemsByViewKey: [ViewKey: [GalleryPlanItemCoverage]] = [:]

    for spec in inventory.specs {
      let viewKey = ViewKey(spec.gallery, spec.sourceFile, spec.viewName)
      let matchedView = viewByKey[viewKey]
      let linkedSamples = samplesByPlanID[spec.id] ?? []

      let sampleIDs = linkedSamples.map(\.sampleID)
      var appearanceUnion: Set<ParityAppearance> = []
      var sampleAppearancesByID: [String: [ParityAppearance]] = [:]
      sampleAppearancesByID.reserveCapacity(linkedSamples.count)
      for sample in linkedSamples {
        sampleAppearancesByID[sample.sampleID] = sample.appearances
        appearanceUnion.formUnion(sample.appearances)
      }

      let linkedAppearances = orderedAppearances(appearanceUnion)
      let requiredAppearances = orderedAppearances(Set(spec.appearances))
      let missingAppearances = requiredAppearances.filter { !appearanceUnion.contains($0) }
      let isExcluded = !spec.exclusions.isEmpty
      let hasLinkedSamples = !sampleIDs.isEmpty
      let hasAllRequiredAppearances = missingAppearances.isEmpty

      let status: GalleryPlanAssociationStatus
      if isExcluded {
        status = .excluded
      } else if !hasLinkedSamples {
        status = .unlinked
      } else if hasAllRequiredAppearances {
        status = .linkedAllAppearances
      } else {
        status = .linkedPartialAppearances
      }

      let itemCoverage = GalleryPlanItemCoverage(
        planID: spec.id,
        gallery: spec.gallery,
        viewID: matchedView?.id,
        viewName: spec.viewName,
        sourceFile: spec.sourceFile,
        itemID: spec.itemID,
        control: spec.control,
        state: spec.state,
        setupMode: spec.setupMode,
        referencePlatform: spec.referencePlatform,
        targetPlatforms: spec.targetPlatforms,
        requiredAppearances: requiredAppearances,
        linkedAppearances: linkedAppearances,
        missingAppearances: missingAppearances,
        sampleIDs: sampleIDs,
        sampleAppearancesByID: sampleAppearancesByID,
        exclusions: spec.exclusions,
        isExcluded: isExcluded,
        requiresInteractionVerification: spec.setupMode == .interactive,
        hasLinkedSamples: hasLinkedSamples,
        hasAllRequiredAppearances: hasAllRequiredAppearances,
        associationStatus: status,
        verificationState: .unverifiedAssociationOnly,
        behaviorVerified: false,
        pixelVerified: false
      )
      byPlanItem.append(itemCoverage)
      planItemsByViewKey[viewKey, default: []].append(itemCoverage)
    }

    // Aggregate per View.
    let byView = inventory.views.map { view -> GalleryViewCoverage in
      let key = ViewKey(view.gallery, view.sourceFile, view.typeName)
      let items = planItemsByViewKey[key] ?? []
      let activeItems = items.filter { !$0.isExcluded }
      let excludedItems = items.filter(\.isExcluded)
      let linkedItems = activeItems.filter(\.hasLinkedSamples)
      let unlinkedItems = activeItems.filter { !$0.hasLinkedSamples }
      let interactiveItems = activeItems.filter(\.requiresInteractionVerification)

      var sampleSet: Set<String> = []
      var appearanceSet: Set<ParityAppearance> = []
      for item in activeItems {
        sampleSet.formUnion(item.sampleIDs)
        appearanceSet.formUnion(item.linkedAppearances)
      }

      return GalleryViewCoverage(
        viewID: view.id,
        gallery: view.gallery,
        typeName: view.typeName,
        sourceFile: view.sourceFile,
        role: view.role,
        catalogItemID: view.catalogItemID,
        exclusions: view.exclusions,
        isExcluded: !view.exclusions.isEmpty,
        totalPlanItemCount: items.count,
        activePlanItemCount: activeItems.count,
        linkedPlanItemCount: linkedItems.count,
        unlinkedPlanItemCount: unlinkedItems.count,
        interactivePlanItemCount: interactiveItems.count,
        excludedPlanItemCount: excludedItems.count,
        planItemIDs: items.map(\.planID),
        linkedPlanItemIDs: linkedItems.map(\.planID),
        unlinkedPlanItemIDs: unlinkedItems.map(\.planID),
        interactivePlanItemIDs: interactiveItems.map(\.planID),
        excludedPlanItemIDs: excludedItems.map(\.planID),
        sampleIDs: sampleSet.sorted(),
        appearances: orderedAppearances(appearanceSet),
        verificationState: .unverifiedAssociationOnly,
        behaviorVerified: false,
        pixelVerified: false
      )
    }

    // Aggregate per target platform.
    let orderedTargets = orderedTargetPlatforms(in: inventory)
    let byTargetPlatform = orderedTargets.map { target -> GalleryTargetPlatformCoverage in
      let items = byPlanItem.filter { $0.targetPlatforms.contains(target) }
      let activeItems = items.filter { !$0.isExcluded }
      let excludedItems = items.filter(\.isExcluded)
      let linkedItems = activeItems.filter(\.hasLinkedSamples)
      let linkedAllItems = linkedItems.filter(\.hasAllRequiredAppearances)
      let linkedPartialItems = linkedItems.filter { !$0.hasAllRequiredAppearances }
      let unlinkedItems = activeItems.filter { !$0.hasLinkedSamples }
      let interactiveItems = activeItems.filter(\.requiresInteractionVerification)

      var sampleAppearances: [String: Set<ParityAppearance>] = [:]
      var appearanceUnion: Set<ParityAppearance> = []
      for item in activeItems {
        for (sampleID, appearances) in item.sampleAppearancesByID {
          sampleAppearances[sampleID, default: []].formUnion(appearances)
          appearanceUnion.formUnion(appearances)
        }
      }

      let sampleIDs = sampleAppearances.keys.sorted()
      let orderedSampleAppearances = Dictionary(
        uniqueKeysWithValues: sampleIDs.map { sampleID in
          (sampleID, orderedAppearances(sampleAppearances[sampleID] ?? []))
        }
      )

      let galleries = GalleryKind.allCases.filter { gallery in
        items.contains { $0.gallery == gallery }
      }
      let referencePlatforms = ParityPlatform.allCases.filter { platform in
        items.contains { $0.referencePlatform == platform }
      }

      return GalleryTargetPlatformCoverage(
        targetPlatform: target,
        galleries: galleries,
        referencePlatforms: referencePlatforms,
        totalPlanItemCount: items.count,
        activePlanItemCount: activeItems.count,
        linkedPlanItemCount: linkedItems.count,
        linkedAllAppearancesPlanItemCount: linkedAllItems.count,
        linkedPartialAppearancesPlanItemCount: linkedPartialItems.count,
        unlinkedPlanItemCount: unlinkedItems.count,
        interactivePlanItemCount: interactiveItems.count,
        excludedPlanItemCount: excludedItems.count,
        sampleIDs: sampleIDs,
        appearances: orderedAppearances(appearanceUnion),
        sampleAppearancesByID: orderedSampleAppearances,
        unlinkedPlanItemIDs: unlinkedItems.map(\.planID),
        interactivePlanItemIDs: interactiveItems.map(\.planID),
        excludedPlanItemIDs: excludedItems.map(\.planID),
        verificationState: .unverifiedAssociationOnly,
        behaviorVerified: false,
        pixelVerified: false
      )
    }

    let activePlanItems = byPlanItem.filter { !$0.isExcluded }
    let excludedPlanItems = byPlanItem.filter(\.isExcluded)
    let linkedPlanItems = activePlanItems.filter(\.hasLinkedSamples)
    let linkedAllAppearancesPlanItems = linkedPlanItems.filter(\.hasAllRequiredAppearances)
    let linkedPartialAppearancesPlanItems = linkedPlanItems.filter { !$0.hasAllRequiredAppearances }
    let unlinkedPlanItems = activePlanItems.filter { !$0.hasLinkedSamples }
    let interactivePlanItems = activePlanItems.filter(\.requiresInteractionVerification)

    let unlinkedSampleIDs = sortedSamples.filter { $0.planIDs.isEmpty }.map(\.sampleID)
    let linkedSampleCount = sortedSamples.count - unlinkedSampleIDs.count

    let excludedViewsCount = byView.filter(\.isExcluded).count
    let viewsWithLinkedSamples = byView.filter { !$0.isExcluded && $0.linkedPlanItemCount > 0 }.count

    let summary = GalleryCoverageSummary(
      inputManifestCount: manifests.count,
      uniquePageCount: pageSummaries.count,
      duplicateInputManifestCount: duplicateInputManifestCount,
      uniqueSampleCount: sortedSamples.count,
      linkedSampleCount: linkedSampleCount,
      unlinkedSampleCount: unlinkedSampleIDs.count,
      totalViews: byView.count,
      activeViews: byView.count - excludedViewsCount,
      viewsWithLinkedSamples: viewsWithLinkedSamples,
      excludedViews: excludedViewsCount,
      totalPlanItems: byPlanItem.count,
      activePlanItems: activePlanItems.count,
      linkedPlanItems: linkedPlanItems.count,
      linkedAllAppearancesPlanItems: linkedAllAppearancesPlanItems.count,
      linkedPartialAppearancesPlanItems: linkedPartialAppearancesPlanItems.count,
      unlinkedPlanItems: unlinkedPlanItems.count,
      interactiveVerificationPlanItems: interactivePlanItems.count,
      excludedPlanItems: excludedPlanItems.count,
      behaviorVerifiedPlanItems: 0,
      pixelVerifiedPlanItems: 0
    )

    let excludedRecords = excludedPlanItems.map { item in
      GalleryExcludedPlanItem(
        planID: item.planID,
        gallery: item.gallery,
        viewID: item.viewID,
        viewName: item.viewName,
        setupMode: item.setupMode,
        exclusions: item.exclusions,
        sampleIDs: item.sampleIDs,
        linkedAppearances: item.linkedAppearances
      )
    }

    return GalleryCoverageReport(
      schemaVersion: 1,
      verdictScope: GalleryCoverageReport.associationOnlyScope,
      verificationState: .unverifiedAssociationOnly,
      behaviorVerified: false,
      pixelVerified: false,
      summary: summary,
      pages: pageSummaries.sorted { $0.pageID < $1.pageID },
      samples: sortedSamples,
      unlinkedSampleIDs: unlinkedSampleIDs,
      byTargetPlatform: byTargetPlatform,
      byView: byView,
      byPlanItem: byPlanItem,
      unlinkedPlanItemIDs: unlinkedPlanItems.map(\.planID),
      partialAppearancePlanItemIDs: linkedPartialAppearancesPlanItems.map(\.planID),
      interactiveVerificationPlanItemIDs: interactivePlanItems.map(\.planID),
      excludedPlanItemIDs: excludedPlanItems.map(\.planID),
      excludedItems: excludedRecords
    )
  }

  // MARK: - Internal Helpers

  static func orderedTargetPlatforms(in inventory: GalleryInventory) -> [ParityPlatform] {
    let targets = Set(inventory.specs.flatMap(\.targetPlatforms))
    return ParityPlatform.allCases.filter { targets.contains($0) }
  }

  private static func orderedAppearances(_ set: Set<ParityAppearance>) -> [ParityAppearance] {
    ParityAppearance.allCases.filter { set.contains($0) }
  }

  private static func describePageDifference(
    existing: GalleryPageManifest,
    incoming: GalleryPageManifest
  ) -> String {
    var diffs: [String] = []
    if existing.templateID != incoming.templateID {
      diffs.append("templateID '\(existing.templateID)' vs '\(incoming.templateID)'")
    }
    if existing.title != incoming.title {
      diffs.append("title '\(existing.title)' vs '\(incoming.title)'")
    }
    if existing.platform != incoming.platform {
      diffs.append("platform '\(existing.platform)' vs '\(incoming.platform)'")
    }
    if existing.category != incoming.category {
      diffs.append("category '\(existing.category)' vs '\(incoming.category)'")
    }
    if existing.appearance != incoming.appearance {
      diffs.append("appearance '\(existing.appearance)' vs '\(incoming.appearance)'")
    }
    if existing.backgroundHex != incoming.backgroundHex {
      diffs.append("backgroundHex '\(existing.backgroundHex)' vs '\(incoming.backgroundHex)'")
    }
    if existing.canvasWidthPt != incoming.canvasWidthPt
      || existing.canvasHeightPt != incoming.canvasHeightPt
      || existing.columns != incoming.columns
      || existing.rows != incoming.rows
      || existing.cellWidthPt != incoming.cellWidthPt
      || existing.cellHeightPt != incoming.cellHeightPt
      || existing.displayScale != incoming.displayScale
    {
      diffs.append("canvas/grid dimensions or displayScale differ")
    }
    if existing.cells != incoming.cells {
      diffs.append("cells differ (\(existing.cells.count) vs \(incoming.cells.count))")
    }
    return diffs.isEmpty ? "manifest contents differ" : diffs.joined(separator: "; ")
  }

  private struct TemplateAppearanceKey: Hashable {
    let templateID: String
    let appearance: ParityAppearance
  }

  private struct TemplateMetadata: Equatable {
    let platform: String
    let category: String
  }

  private struct SampleAccumulator {
    let sampleID: String
    let gallery: GalleryKind
    let planIDs: [String]
    var appearances: Set<ParityAppearance>
    var pageIDs: Set<String>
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
