import CoreGraphics
import Foundation
import ImageIO

// MARK: - Window Activity & Batch Schema

/// Window activation state derived from manifest `windowActivity` or `-simulated-active` stem suffix.
public enum GalleryWindowActivationState: String, Codable, Equatable, Hashable, Sendable {
  case standard
  case simulatedActive = "simulated-active"
}

/// Top-level optional `windowActivity` metadata emitted by ProbeApp manifests.
public struct GalleryWindowActivity: Codable, Equatable, Hashable, Sendable {
  public let requested: String?
  public let effective: String?
  public let isSimulated: Bool?
  public let mode: String?

  public init(
    requested: String? = nil,
    effective: String? = nil,
    isSimulated: Bool? = nil,
    mode: String? = nil
  ) {
    self.requested = requested
    self.effective = effective
    self.isSimulated = isSimulated
    self.mode = mode
  }

  var normalizedEffective: String? {
    guard let trimmed = effective?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty
    else { return nil }
    return trimmed
  }
}

/// Cross-side consistency of `windowActivity.effective` between reference and target manifests.
public enum GalleryWindowActivityStatus: String, Codable, Equatable, Hashable, Sendable {
  case matched
  case effectiveMismatch = "effective-mismatch"
  case missingOnReference = "missing-on-reference"
  case missingOnTarget = "missing-on-target"
  case missingOnBoth = "missing-on-both"
}

/// Structured comparison of reference and target `windowActivity.effective` states.
public struct GalleryWindowActivityComparison: Codable, Equatable, Hashable, Sendable {
  public let status: GalleryWindowActivityStatus
  public let referenceEffective: String?
  public let targetEffective: String?
  public let effectiveMatched: Bool
  public let hasMissingEffective: Bool
  public let isInconsistent: Bool
}

/// Availability of same-scale pixel comparison evidence across a batch run.
public enum GalleryBatchPixelAvailability: String, Codable, Equatable, Hashable, Sendable {
  case allPagesSameScale = "all-pages-same-scale"
  case partialSameScale = "partial-same-scale"
  case noComparablePixels = "no-comparable-pixels"
}

/// Per-page outcome in a batch gallery parity verification run.
public enum GalleryBatchPageStatus: String, Codable, Equatable, Hashable, Sendable {
  case passed
  case pixelDiff = "pixel-diff"
  case unverifiedSameScale = "unverified-same-scale"
  case windowActivityMismatch = "window-activity-mismatch"
  case crossScalePixelUnverified = "cross-scale-pixel-unverified"
  case missingInReference = "missing-in-reference"
  case missingInTarget = "missing-in-target"
  case duplicatePageID = "duplicate-page-id"
  case invalidManifest = "invalid-manifest"
  case metadataMismatch = "metadata-mismatch"
  case missingFrames = "missing-frames"
  case unreadableFrames = "unreadable-frames"
  case displayScaleMismatch = "display-scale-mismatch"
  case unstableFrames = "unstable-frames"
  case comparisonError = "comparison-error"
  case orphanFrames = "orphan-frames"
}

/// Invalid-argument, filesystem safety, or output isolation errors (CLI exit code 2).
public enum GalleryBatchError: Error, Equatable, Sendable, CustomStringConvertible {
  case invalidPath(role: String, path: String, reason: String)
  case pathTraversalRejected(role: String, path: String)
  case symlinkRejected(role: String, path: String)
  case missingDirectory(role: String, path: String)
  case notADirectory(role: String, path: String)
  case emptyDirectory(role: String, path: String)
  case reportDirectoryOverlapsInput(reportPath: String, inputRole: String, inputPath: String)
  case nonEmptyReportDirectory(path: String)
  case unreadableDirectory(role: String, path: String, detail: String)
  case invalidOptions(GalleryMeasurementError)
  case outputWriteFailed(path: String, detail: String)

  public var code: String {
    switch self {
    case .invalidPath: return "invalid-path"
    case .pathTraversalRejected: return "path-traversal-rejected"
    case .symlinkRejected: return "symlink-rejected"
    case .missingDirectory: return "missing-directory"
    case .notADirectory: return "not-a-directory"
    case .emptyDirectory: return "empty-directory"
    case .reportDirectoryOverlapsInput: return "report-directory-overlaps-input"
    case .nonEmptyReportDirectory: return "non-empty-report-directory"
    case .unreadableDirectory: return "unreadable-directory"
    case .invalidOptions: return "invalid-options"
    case .outputWriteFailed: return "output-write-failed"
    }
  }

  public var description: String {
    switch self {
    case .invalidPath(let role, let path, let reason):
      return "[\(code)] Invalid \(role) path '\(path)': \(reason)"
    case .pathTraversalRejected(let role, let path):
      return "[\(code)] Path traversal component rejected for \(role): '\(path)'"
    case .symlinkRejected(let role, let path):
      return "[\(code)] Symbolic link rejected for \(role): '\(path)'"
    case .missingDirectory(let role, let path):
      return "[\(code)] Missing \(role) directory: '\(path)'"
    case .notADirectory(let role, let path):
      return "[\(code)] Expected \(role) path to be a directory: '\(path)'"
    case .emptyDirectory(let role, let path):
      return "[\(code)] \(role) directory contains no *-manifest.json files: '\(path)'"
    case .reportDirectoryOverlapsInput(let reportPath, let inputRole, let inputPath):
      return "[\(code)] Report directory '\(reportPath)' overlaps \(inputRole) directory '\(inputPath)'"
    case .nonEmptyReportDirectory(let path):
      return "[\(code)] Refusing to write into non-empty report directory: '\(path)'"
    case .unreadableDirectory(let role, let path, let detail):
      return "[\(code)] Failed to read \(role) directory '\(path)': \(detail)"
    case .invalidOptions(let error):
      return "[\(code)] \(error)"
    case .outputWriteFailed(let path, let detail):
      return "[\(code)] Failed to write batch output '\(path)': \(detail)"
    }
  }
}

/// 3-frame pixel stability evidence for one side (reference or target) of one page.
public struct GalleryFrameStabilityReport: Codable, Equatable, Sendable {
  public let expectedFrameCount: Int
  public let presentFrameFiles: [String]
  public let missingFrameFiles: [String]
  public let unreadableFrameFiles: [String]
  public let frame0To1Difference: PixelDifference?
  public let frame0To2Difference: PixelDifference?
  public let isStable: Bool
  public let issues: [String]
}

/// Preserved metadata, window activity, scale check, and stability evidence for one side of a page.
public struct GalleryBatchSideSnapshot: Codable, Equatable, Sendable {
  public let stem: String
  public let manifestFile: String?
  public let windowActivation: GalleryWindowActivationState
  public let isSimulatedActive: Bool
  public let windowActivity: GalleryWindowActivity?
  public let manifestDisplayScale: Double?
  public let displayScaleVerified: Bool?
  public var imageWidthPx: Int?
  public var imageHeightPx: Int?
  public var actualScale: Double?
  public let stability: GalleryFrameStabilityReport?
  public let duplicateManifestFiles: [String]
  public let issues: [String]

  fileprivate init(
    stem: String,
    manifestFile: String? = nil,
    windowActivation: GalleryWindowActivationState,
    isSimulatedActive: Bool,
    windowActivity: GalleryWindowActivity? = nil,
    manifestDisplayScale: Double? = nil,
    displayScaleVerified: Bool? = nil,
    imageWidthPx: Int? = nil,
    imageHeightPx: Int? = nil,
    actualScale: Double? = nil,
    stability: GalleryFrameStabilityReport? = nil,
    duplicateManifestFiles: [String] = [],
    issues: [String] = []
  ) {
    self.stem = stem
    self.manifestFile = manifestFile
    self.windowActivation = windowActivation
    self.isSimulatedActive = isSimulatedActive
    self.windowActivity = windowActivity
    self.manifestDisplayScale = manifestDisplayScale
    self.displayScaleVerified = displayScaleVerified
    self.imageWidthPx = imageWidthPx
    self.imageHeightPx = imageHeightPx
    self.actualScale = actualScale
    self.stability = stability
    self.duplicateManifestFiles = duplicateManifestFiles
    self.issues = issues
  }
}

/// Summary extracted from one raw `GalleryPageComparison` persisted to `reportDir`.
public struct GalleryBatchPageComparisonDigest: Codable, Equatable, Sendable {
  public let reportFile: String
  public let pixelComparisonStatus: GalleryPixelComparisonStatus
  public let pixelVerified: Bool
  public let sameScale: Bool
  public let referenceScale: Double
  public let targetScale: Double
  public let summary: GalleryComparisonSummary
  /// Whole-canvas changed pixels (`nil` when scales differ).
  public let changedPixels: Int?
  /// Sum of changed pixels across compared cells (`nil` when scales differ).
  public let sumCellChangedPixels: Int?
  /// Canvas changed pixels outside compared cells (`changedPixels - sumCellChangedPixels`, `nil` when scales differ).
  public let outsideComparedCellsChangedPixels: Int?
  public let maxPixelChannelDelta: Int?
  public let unverifiedReasons: [String]
  public let passed: Bool

  fileprivate init(reportFile: String, comparison: GalleryPageComparison) {
    let sameScale = comparison.pixelComparisonStatus == .compared
    let wholeChanged = comparison.pixelDifference?.changedPixels
    let cellChanged = comparison.summary.totalChangedPixels
    let outsideChanged: Int?
    if let wholeChanged, let cellChanged, wholeChanged >= cellChanged {
      outsideChanged = wholeChanged - cellChanged
    } else {
      outsideChanged = nil
    }

    self.reportFile = reportFile
    self.pixelComparisonStatus = comparison.pixelComparisonStatus
    self.pixelVerified = sameScale
    self.sameScale = sameScale
    self.referenceScale = comparison.referenceScale
    self.targetScale = comparison.targetScale
    self.summary = comparison.summary
    self.changedPixels = wholeChanged
    self.sumCellChangedPixels = cellChanged
    self.outsideComparedCellsChangedPixels = outsideChanged
    self.maxPixelChannelDelta = sameScale
      ? max(
        comparison.pixelDifference?.maximumChannelDelta ?? 0,
        comparison.summary.maxPixelChannelDelta ?? 0)
      : nil
    self.unverifiedReasons = comparison.unverifiedReasons
    self.passed = comparison.passed
  }
}

/// Classification of cross-side effective window activity alignment, explicitly separating real vs simulated matches.
public enum GalleryWindowActivityMatchKind: String, Codable, Equatable, Hashable, Sendable {
  case realMatch = "real-match"
  case simulatedMatch = "simulated-match"
  case mismatched = "mismatched"
  case missing = "missing"
  case invalid = "invalid"

  public var isValidAndConsistent: Bool {
    self == .realMatch || self == .simulatedMatch
  }
}

/// Independent strict evidence admissibility and credible-pass metrics for one batch page.
public struct GalleryBatchPageStrictEvidence: Codable, Equatable, Hashable, Sendable {
  public let rawPassed: Bool
  public let rawPassedCells: Int
  public let totalCells: Int
  public let sameScale: Bool
  public let completePixels: Bool
  public let noUnverifiedItems: Bool
  public let windowActivityValidAndConsistent: Bool
  public let windowActivityMatchKind: GalleryWindowActivityMatchKind
  public let isRealMatch: Bool
  public let isSimulatedMatch: Bool
  public let isStrictlyAdmissible: Bool
  public let strictCrediblePassed: Bool
  public let strictRealMatchPassed: Bool
  public let strictSimulatedMatchPassed: Bool
  public let strictAdmissibleCells: Int
  public let strictCrediblePassedCells: Int
  public let strictRealMatchPassedCells: Int
  public let strictSimulatedMatchPassedCells: Int
  public let disqualificationReasons: [String]
}

/// Aggregate strict acceptance metrics separating raw pass counts from strictly admissible credible evidence,
/// with explicit disclosure of real matches vs simulated matches.
public struct GalleryBatchStrictEvidenceSummary: Codable, Equatable, Hashable, Sendable {
  public let totalPages: Int
  public let totalCells: Int
  public let rawPassedPages: Int
  public let rawPassedCells: Int
  public let sameScalePages: Int
  public let completePixelPages: Int
  public let noUnverifiedItemPages: Int
  public let validWindowActivityPages: Int
  public let realMatchWindowActivityPages: Int
  public let simulatedMatchWindowActivityPages: Int
  public let mismatchedWindowActivityPages: Int
  public let missingWindowActivityPages: Int
  public let invalidWindowActivityPages: Int
  public let strictAdmissiblePages: Int
  public let strictAdmissibleRealMatchPages: Int
  public let strictAdmissibleSimulatedMatchPages: Int
  public let strictAdmissibleCells: Int
  public let strictCrediblePassedPages: Int
  public let strictRealMatchPassedPages: Int
  public let strictSimulatedMatchPassedPages: Int
  public let strictCrediblePassedCells: Int
  public let strictRealMatchPassedCells: Int
  public let strictSimulatedMatchPassedCells: Int
  public let strictAllPassed: Bool
  public let strictRealMatchAllPassed: Bool
}

/// Shared strict evidence evaluator used by `GalleryBatch` and `GalleryMatrix`.
public enum GalleryBatchStrictEvidence {
  public static let validEffectiveWindowStates: Set<String> = ["active", "inactive"]

  public static func classifyWindowActivity(
    reference: GalleryBatchSideSnapshot?,
    target: GalleryBatchSideSnapshot?,
    windowActivity: GalleryWindowActivityComparison?
  ) -> GalleryWindowActivityMatchKind {
    func trimmedNonEmpty(_ value: String?) -> String? {
      guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
        !trimmed.isEmpty
      else { return nil }
      return trimmed
    }

    let refText = trimmedNonEmpty(
      windowActivity?.referenceEffective ?? reference?.windowActivity?.normalizedEffective)
    let tgtText = trimmedNonEmpty(
      windowActivity?.targetEffective ?? target?.windowActivity?.normalizedEffective)

    guard let refText, let tgtText, windowActivity?.hasMissingEffective != true else {
      return .missing
    }

    let refNorm = refText.lowercased()
    let tgtNorm = tgtText.lowercased()
    guard validEffectiveWindowStates.contains(refNorm),
      validEffectiveWindowStates.contains(tgtNorm)
    else {
      return .invalid
    }

    guard refNorm == tgtNorm else {
      return .mismatched
    }

    if let wa = windowActivity,
      wa.status != .matched || !wa.effectiveMatched || wa.isInconsistent
    {
      return wa.status == .effectiveMismatch ? .mismatched : .invalid
    }

    let refSimulated =
      (reference?.isSimulatedActive == true)
      || (reference?.windowActivation == .simulatedActive)
      || (reference?.windowActivity?.isSimulated == true)
    let tgtSimulated =
      (target?.isSimulatedActive == true)
      || (target?.windowActivation == .simulatedActive)
      || (target?.windowActivity?.isSimulated == true)

    return (refSimulated || tgtSimulated) ? .simulatedMatch : .realMatch
  }

  public static func isSameScale(
    reference: GalleryBatchSideSnapshot?,
    target: GalleryBatchSideSnapshot?,
    comparison: GalleryBatchPageComparisonDigest?
  ) -> Bool {
    guard let cmp = comparison else { return false }
    guard cmp.pixelComparisonStatus == .compared,
      cmp.sameScale,
      cmp.pixelVerified,
      cmp.referenceScale.isFinite, cmp.targetScale.isFinite,
      cmp.referenceScale > 0, cmp.targetScale > 0
    else { return false }
    let scaleTolerance = 1e-6 * max(cmp.referenceScale, cmp.targetScale)
    guard abs(cmp.referenceScale - cmp.targetScale) <= scaleTolerance else { return false }
    guard reference?.displayScaleVerified != false, target?.displayScaleVerified != false else {
      return false
    }
    return true
  }

  public static func hasCompleteFrameCapture(
    reference: GalleryBatchSideSnapshot?,
    target: GalleryBatchSideSnapshot?,
    comparison: GalleryBatchPageComparisonDigest?
  ) -> Bool {
    guard let ref = reference, let tgt = target, let cmp = comparison else { return false }
    guard let refStability = ref.stability, let tgtStability = tgt.stability else { return false }
    for stability in [refStability, tgtStability] {
      guard stability.isStable,
        stability.expectedFrameCount > 0,
        stability.presentFrameFiles.count >= stability.expectedFrameCount,
        stability.missingFrameFiles.isEmpty,
        stability.unreadableFrameFiles.isEmpty,
        stability.issues.isEmpty,
        (stability.expectedFrameCount < 2 || stability.frame0To1Difference?.isIdentical == true),
        (stability.expectedFrameCount < 3 || stability.frame0To2Difference?.isIdentical == true)
      else { return false }
    }
    guard ref.issues.isEmpty, tgt.issues.isEmpty,
      ref.duplicateManifestFiles.isEmpty, tgt.duplicateManifestFiles.isEmpty
    else { return false }
    guard let refW = ref.imageWidthPx, let refH = ref.imageHeightPx,
      let tgtW = tgt.imageWidthPx, let tgtH = tgt.imageHeightPx,
      refW > 0, refH > 0, refW == tgtW, refH == tgtH
    else { return false }
    guard let wholeChanged = cmp.changedPixels,
      let cellChanged = cmp.sumCellChangedPixels,
      let outsideChanged = cmp.outsideComparedCellsChangedPixels,
      wholeChanged >= 0, cellChanged >= 0, outsideChanged >= 0,
      wholeChanged == cellChanged + outsideChanged,
      cmp.summary.totalCells > 0
    else { return false }
    return true
  }

  public static func windowActivityDisqualificationReason(
    for matchKind: GalleryWindowActivityMatchKind
  ) -> String? {
    switch matchKind {
    case .realMatch, .simulatedMatch:
      return nil
    case .mismatched:
      return "window-activity-mismatch"
    case .missing:
      return "window-activity-missing"
    case .invalid:
      return "window-activity-invalid"
    }
  }

  public static func evaluatePage(
    status: GalleryBatchPageStatus,
    passed: Bool,
    reference: GalleryBatchSideSnapshot?,
    target: GalleryBatchSideSnapshot?,
    windowActivity: GalleryWindowActivityComparison?,
    comparison: GalleryBatchPageComparisonDigest?,
    hasPixelCaptureAnomaly: Bool = false
  ) -> GalleryBatchPageStrictEvidence {
    let sameScale = isSameScale(reference: reference, target: target, comparison: comparison)
    let completeCapture = hasCompleteFrameCapture(
      reference: reference, target: target, comparison: comparison)
    let hasNoOutsideCellPixelDiff = comparison?.outsideComparedCellsChangedPixels == 0
    let completePixels =
      sameScale && completeCapture && hasNoOutsideCellPixelDiff && !hasPixelCaptureAnomaly

    let noUnverifiedItems: Bool
    if let comparison {
      noUnverifiedItems =
        comparison.unverifiedReasons.isEmpty && comparison.summary.unverifiedCells == 0
    } else {
      noUnverifiedItems = false
    }

    let matchKind = classifyWindowActivity(
      reference: reference, target: target, windowActivity: windowActivity)
    let windowActivityValid = matchKind.isValidAndConsistent
    let isRealMatch = matchKind == .realMatch
    let isSimulatedMatch = matchKind == .simulatedMatch

    let isStrictlyAdmissible =
      sameScale && completePixels && noUnverifiedItems && windowActivityValid

    let totalCells = comparison?.summary.totalCells ?? 0
    let rawPassedCells = comparison?.summary.passedCells ?? 0

    let strictCrediblePassed: Bool
    if isStrictlyAdmissible, let comparison {
      strictCrediblePassed =
        status == .passed
        && passed
        && comparison.passed
        && comparison.changedPixels == 0
        && comparison.sumCellChangedPixels == 0
        && comparison.outsideComparedCellsChangedPixels == 0
        && comparison.summary.totalCells > 0
        && comparison.summary.failedCells == 0
        && comparison.summary.unverifiedCells == 0
        && comparison.summary.passedCells == comparison.summary.totalCells
    } else {
      strictCrediblePassed = false
    }

    let pageAllowsCellEvidence =
      sameScale
      && completeCapture
      && hasNoOutsideCellPixelDiff
      && (comparison?.unverifiedReasons.isEmpty ?? false)
      && windowActivityValid

    let strictAdmissibleCells: Int
    let strictCrediblePassedCells: Int
    if pageAllowsCellEvidence, let comparison {
      strictAdmissibleCells = max(0, comparison.summary.totalCells - comparison.summary.unverifiedCells)
      strictCrediblePassedCells = min(strictAdmissibleCells, max(0, comparison.summary.passedCells))
    } else {
      strictAdmissibleCells = 0
      strictCrediblePassedCells = 0
    }

    var disqualifications: [String] = []
    if !sameScale { disqualifications.append("scale-mismatch") }
    if !completeCapture || hasPixelCaptureAnomaly { disqualifications.append("incomplete-pixels") }
    if sameScale && completeCapture && !hasNoOutsideCellPixelDiff {
      disqualifications.append("outside-cell-pixel-diff")
    }
    if !noUnverifiedItems { disqualifications.append("unverified-items") }
    if let windowReason = windowActivityDisqualificationReason(for: matchKind) {
      disqualifications.append(windowReason)
    }

    return GalleryBatchPageStrictEvidence(
      rawPassed: passed,
      rawPassedCells: rawPassedCells,
      totalCells: totalCells,
      sameScale: sameScale,
      completePixels: completePixels,
      noUnverifiedItems: noUnverifiedItems,
      windowActivityValidAndConsistent: windowActivityValid,
      windowActivityMatchKind: matchKind,
      isRealMatch: isRealMatch,
      isSimulatedMatch: isSimulatedMatch,
      isStrictlyAdmissible: isStrictlyAdmissible,
      strictCrediblePassed: strictCrediblePassed,
      strictRealMatchPassed: strictCrediblePassed && isRealMatch,
      strictSimulatedMatchPassed: strictCrediblePassed && isSimulatedMatch,
      strictAdmissibleCells: strictAdmissibleCells,
      strictCrediblePassedCells: strictCrediblePassedCells,
      strictRealMatchPassedCells: isRealMatch ? strictCrediblePassedCells : 0,
      strictSimulatedMatchPassedCells: isSimulatedMatch ? strictCrediblePassedCells : 0,
      disqualificationReasons: disqualifications
    )
  }

  public static func summarize(
    pages: [GalleryBatchPageResult]
  ) -> GalleryBatchStrictEvidenceSummary {
    var totalCells = 0
    var rawPassedPages = 0
    var rawPassedCells = 0
    var sameScalePages = 0
    var completePixelPages = 0
    var noUnverifiedItemPages = 0
    var validWindowActivityPages = 0
    var realMatchWindowActivityPages = 0
    var simulatedMatchWindowActivityPages = 0
    var mismatchedWindowActivityPages = 0
    var missingWindowActivityPages = 0
    var invalidWindowActivityPages = 0
    var strictAdmissiblePages = 0
    var strictAdmissibleRealMatchPages = 0
    var strictAdmissibleSimulatedMatchPages = 0
    var strictAdmissibleCells = 0
    var strictCrediblePassedPages = 0
    var strictRealMatchPassedPages = 0
    var strictSimulatedMatchPassedPages = 0
    var strictCrediblePassedCells = 0
    var strictRealMatchPassedCells = 0
    var strictSimulatedMatchPassedCells = 0

    for page in pages {
      let ev = page.strictEvidence
      totalCells += ev.totalCells
      if ev.rawPassed { rawPassedPages += 1 }
      rawPassedCells += ev.rawPassedCells
      if ev.sameScale { sameScalePages += 1 }
      if ev.completePixels { completePixelPages += 1 }
      if ev.noUnverifiedItems { noUnverifiedItemPages += 1 }
      if ev.windowActivityValidAndConsistent { validWindowActivityPages += 1 }
      switch ev.windowActivityMatchKind {
      case .realMatch:
        realMatchWindowActivityPages += 1
      case .simulatedMatch:
        simulatedMatchWindowActivityPages += 1
      case .mismatched:
        mismatchedWindowActivityPages += 1
      case .missing:
        missingWindowActivityPages += 1
      case .invalid:
        invalidWindowActivityPages += 1
      }
      if ev.isStrictlyAdmissible {
        strictAdmissiblePages += 1
        if ev.isRealMatch { strictAdmissibleRealMatchPages += 1 }
        if ev.isSimulatedMatch { strictAdmissibleSimulatedMatchPages += 1 }
      }
      strictAdmissibleCells += ev.strictAdmissibleCells
      if ev.strictCrediblePassed { strictCrediblePassedPages += 1 }
      if ev.strictRealMatchPassed { strictRealMatchPassedPages += 1 }
      if ev.strictSimulatedMatchPassed { strictSimulatedMatchPassedPages += 1 }
      strictCrediblePassedCells += ev.strictCrediblePassedCells
      strictRealMatchPassedCells += ev.strictRealMatchPassedCells
      strictSimulatedMatchPassedCells += ev.strictSimulatedMatchPassedCells
    }

    let strictAllPassed =
      !pages.isEmpty
      && totalCells > 0
      && strictCrediblePassedPages == pages.count
      && strictCrediblePassedCells == totalCells
    let strictRealMatchAllPassed =
      strictAllPassed
      && strictSimulatedMatchPassedPages == 0
      && strictRealMatchPassedPages == pages.count

    return GalleryBatchStrictEvidenceSummary(
      totalPages: pages.count,
      totalCells: totalCells,
      rawPassedPages: rawPassedPages,
      rawPassedCells: rawPassedCells,
      sameScalePages: sameScalePages,
      completePixelPages: completePixelPages,
      noUnverifiedItemPages: noUnverifiedItemPages,
      validWindowActivityPages: validWindowActivityPages,
      realMatchWindowActivityPages: realMatchWindowActivityPages,
      simulatedMatchWindowActivityPages: simulatedMatchWindowActivityPages,
      mismatchedWindowActivityPages: mismatchedWindowActivityPages,
      missingWindowActivityPages: missingWindowActivityPages,
      invalidWindowActivityPages: invalidWindowActivityPages,
      strictAdmissiblePages: strictAdmissiblePages,
      strictAdmissibleRealMatchPages: strictAdmissibleRealMatchPages,
      strictAdmissibleSimulatedMatchPages: strictAdmissibleSimulatedMatchPages,
      strictAdmissibleCells: strictAdmissibleCells,
      strictCrediblePassedPages: strictCrediblePassedPages,
      strictRealMatchPassedPages: strictRealMatchPassedPages,
      strictSimulatedMatchPassedPages: strictSimulatedMatchPassedPages,
      strictCrediblePassedCells: strictCrediblePassedCells,
      strictRealMatchPassedCells: strictRealMatchPassedCells,
      strictSimulatedMatchPassedCells: strictSimulatedMatchPassedCells,
      strictAllPassed: strictAllPassed,
      strictRealMatchAllPassed: strictRealMatchAllPassed
    )
  }
}

/// Complete batch status and diagnostics for one aligned `pageID` or invalid/orphan directory entry.
public struct GalleryBatchPageResult: Codable, Equatable, Sendable {
  public let pageID: String?
  public let templateID: String?
  public let platform: String?
  public let appearance: String?
  public let status: GalleryBatchPageStatus
  public let passed: Bool
  public let sameScalePassed: Bool
  public let pixelVerified: Bool
  public let reference: GalleryBatchSideSnapshot?
  public let target: GalleryBatchSideSnapshot?
  public let windowActivity: GalleryWindowActivityComparison?
  public let comparison: GalleryBatchPageComparisonDigest?
  public let reasons: [String]
  public let strictEvidence: GalleryBatchPageStrictEvidence

  private enum CodingKeys: String, CodingKey {
    case pageID, templateID, platform, appearance, status, passed, sameScalePassed, pixelVerified
    case reference, target, windowActivity, comparison, reasons, strictEvidence
  }

  public init(
    pageID: String?,
    templateID: String?,
    platform: String?,
    appearance: String?,
    status: GalleryBatchPageStatus,
    passed: Bool,
    sameScalePassed: Bool,
    pixelVerified: Bool,
    reference: GalleryBatchSideSnapshot?,
    target: GalleryBatchSideSnapshot?,
    windowActivity: GalleryWindowActivityComparison?,
    comparison: GalleryBatchPageComparisonDigest?,
    reasons: [String],
    strictEvidence: GalleryBatchPageStrictEvidence? = nil
  ) {
    self.pageID = pageID
    self.templateID = templateID
    self.platform = platform
    self.appearance = appearance
    self.status = status
    self.passed = passed
    self.sameScalePassed = sameScalePassed
    self.pixelVerified = pixelVerified
    self.reference = reference
    self.target = target
    self.windowActivity = windowActivity
    self.comparison = comparison
    self.reasons = reasons
    self.strictEvidence =
      strictEvidence
      ?? GalleryBatchStrictEvidence.evaluatePage(
        status: status,
        passed: passed,
        reference: reference,
        target: target,
        windowActivity: windowActivity,
        comparison: comparison
      )
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let pageID = try container.decodeIfPresent(String.self, forKey: .pageID)
    let templateID = try container.decodeIfPresent(String.self, forKey: .templateID)
    let platform = try container.decodeIfPresent(String.self, forKey: .platform)
    let appearance = try container.decodeIfPresent(String.self, forKey: .appearance)
    let status = try container.decode(GalleryBatchPageStatus.self, forKey: .status)
    let passed = try container.decode(Bool.self, forKey: .passed)
    let sameScalePassed = try container.decode(Bool.self, forKey: .sameScalePassed)
    let pixelVerified = try container.decode(Bool.self, forKey: .pixelVerified)
    let reference = try container.decodeIfPresent(GalleryBatchSideSnapshot.self, forKey: .reference)
    let target = try container.decodeIfPresent(GalleryBatchSideSnapshot.self, forKey: .target)
    let windowActivity = try container.decodeIfPresent(
      GalleryWindowActivityComparison.self, forKey: .windowActivity)
    let comparison = try container.decodeIfPresent(
      GalleryBatchPageComparisonDigest.self, forKey: .comparison)
    let reasons = try container.decode([String].self, forKey: .reasons)
    let decodedEvidence = try container.decodeIfPresent(
      GalleryBatchPageStrictEvidence.self, forKey: .strictEvidence)
    self.init(
      pageID: pageID,
      templateID: templateID,
      platform: platform,
      appearance: appearance,
      status: status,
      passed: passed,
      sameScalePassed: sameScalePassed,
      pixelVerified: pixelVerified,
      reference: reference,
      target: target,
      windowActivity: windowActivity,
      comparison: comparison,
      reasons: reasons,
      strictEvidence: decodedEvidence
    )
  }

  fileprivate static func failure(
    pageID: String? = nil,
    manifest: GalleryPageManifest? = nil,
    status: GalleryBatchPageStatus,
    reference: GalleryBatchSideSnapshot? = nil,
    target: GalleryBatchSideSnapshot? = nil,
    windowActivity: GalleryWindowActivityComparison? = nil,
    reasons: [String]
  ) -> Self {
    GalleryBatchPageResult(
      pageID: pageID,
      templateID: manifest?.templateID,
      platform: manifest?.platform,
      appearance: manifest?.appearance,
      status: status,
      passed: false,
      sameScalePassed: false,
      pixelVerified: false,
      reference: reference,
      target: target,
      windowActivity: windowActivity,
      comparison: nil,
      reasons: reasons
    )
  }
}

/// Aggregate batch counts across all discovered pages, cells, pixels, and window activity states.
public struct GalleryBatchSummary: Codable, Equatable, Sendable {
  public let referenceManifestCount: Int
  public let targetManifestCount: Int
  public let totalPages: Int
  public let comparedPages: Int
  public let sameScaleComparedPages: Int
  public let crossScaleComparedPages: Int
  public let passedPages: Int
  public let failedPages: Int
  public let unverifiedPages: Int
  /// Per-status page counts keyed by `GalleryBatchPageStatus.rawValue`.
  public let statusCounts: [String: Int]
  public let windowActivityMismatchPages: Int
  public let missingWindowActivityPages: Int
  public let referenceSimulatedActivePages: Int
  public let targetSimulatedActivePages: Int
  public let totalCells: Int
  public let passedCells: Int
  public let unverifiedCells: Int
  public let failedCells: Int
  /// False when no same-scale pages were compared; pixel totals below are `nil` so `0` is never misread as identical.
  public let hasComparablePixels: Bool
  public let pixelComparisonAvailability: GalleryBatchPixelAvailability
  /// Whole-canvas changed pixels summed across same-scale compared pages (`nil` when `!hasComparablePixels`).
  public let totalChangedPixels: Int?
  /// Sum of per-cell changed pixels across same-scale compared pages (`nil` when `!hasComparablePixels`).
  public let sumCellChangedPixels: Int?
  /// Sum of changed pixels outside compared cells across same-scale compared pages (`nil` when `!hasComparablePixels`).
  public let outsideComparedCellsChangedPixels: Int?
  public let maxPixelChannelDelta: Int?
  public let maxAbsoluteBoundsDeltaPt: Double?
  public let maxAbsoluteColorDelta: Int?
  public let sameScaleAllPassed: Bool
  /// Independent strict evidence summary; optional for backward-compatible decoding of legacy batch summaries.
  public let strictEvidence: GalleryBatchStrictEvidenceSummary?

  fileprivate func withStrictEvidence(
    _ strictEvidence: GalleryBatchStrictEvidenceSummary
  ) -> GalleryBatchSummary {
    GalleryBatchSummary(
      referenceManifestCount: referenceManifestCount,
      targetManifestCount: targetManifestCount,
      totalPages: totalPages,
      comparedPages: comparedPages,
      sameScaleComparedPages: sameScaleComparedPages,
      crossScaleComparedPages: crossScaleComparedPages,
      passedPages: passedPages,
      failedPages: failedPages,
      unverifiedPages: unverifiedPages,
      statusCounts: statusCounts,
      windowActivityMismatchPages: windowActivityMismatchPages,
      missingWindowActivityPages: missingWindowActivityPages,
      referenceSimulatedActivePages: referenceSimulatedActivePages,
      targetSimulatedActivePages: targetSimulatedActivePages,
      totalCells: totalCells,
      passedCells: passedCells,
      unverifiedCells: unverifiedCells,
      failedCells: failedCells,
      hasComparablePixels: hasComparablePixels,
      pixelComparisonAvailability: pixelComparisonAvailability,
      totalChangedPixels: totalChangedPixels,
      sumCellChangedPixels: sumCellChangedPixels,
      outsideComparedCellsChangedPixels: outsideComparedCellsChangedPixels,
      maxPixelChannelDelta: maxPixelChannelDelta,
      maxAbsoluteBoundsDeltaPt: maxAbsoluteBoundsDeltaPt,
      maxAbsoluteColorDelta: maxAbsoluteColorDelta,
      sameScaleAllPassed: sameScaleAllPassed,
      strictEvidence: strictEvidence
    )
  }

  public func pageCount(for status: GalleryBatchPageStatus) -> Int {
    statusCounts[status.rawValue] ?? 0
  }
}

/// Top-level structured summary emitted by `GalleryBatch.run` and `crossuiparity gallery batch`.
public struct GalleryBatchReport: Codable, Equatable, Sendable {
  public static let currentSchemaVersion = 1

  public let schemaVersion: Int
  public let referenceDirectory: String
  public let targetDirectory: String
  public let reportDirectory: String
  public let options: GalleryMeasurementOptions
  public let passed: Bool
  public let sameScaleAllPassed: Bool
  public let summary: GalleryBatchSummary
  public let strictEvidence: GalleryBatchStrictEvidenceSummary
  public let pages: [GalleryBatchPageResult]

  private enum CodingKeys: String, CodingKey {
    case schemaVersion, referenceDirectory, targetDirectory, reportDirectory, options
    case passed, sameScaleAllPassed, summary, strictEvidence, pages
  }

  public init(
    schemaVersion: Int,
    referenceDirectory: String,
    targetDirectory: String,
    reportDirectory: String,
    options: GalleryMeasurementOptions,
    passed: Bool,
    sameScaleAllPassed: Bool,
    summary: GalleryBatchSummary,
    strictEvidence: GalleryBatchStrictEvidenceSummary? = nil,
    pages: [GalleryBatchPageResult]
  ) {
    let resolvedEvidence = strictEvidence ?? GalleryBatchStrictEvidence.summarize(pages: pages)
    self.schemaVersion = schemaVersion
    self.referenceDirectory = referenceDirectory
    self.targetDirectory = targetDirectory
    self.reportDirectory = reportDirectory
    self.options = options
    self.passed = passed
    self.sameScaleAllPassed = sameScaleAllPassed
    self.summary = summary.strictEvidence == nil ? summary.withStrictEvidence(resolvedEvidence) : summary
    self.strictEvidence = resolvedEvidence
    self.pages = pages
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    let referenceDirectory = try container.decode(String.self, forKey: .referenceDirectory)
    let targetDirectory = try container.decode(String.self, forKey: .targetDirectory)
    let reportDirectory = try container.decode(String.self, forKey: .reportDirectory)
    let options = try container.decode(GalleryMeasurementOptions.self, forKey: .options)
    let passed = try container.decode(Bool.self, forKey: .passed)
    let sameScaleAllPassed = try container.decode(Bool.self, forKey: .sameScaleAllPassed)
    let decodedSummary = try container.decode(GalleryBatchSummary.self, forKey: .summary)
    let pages = try container.decode([GalleryBatchPageResult].self, forKey: .pages)
    let decodedEvidence = try container.decodeIfPresent(
      GalleryBatchStrictEvidenceSummary.self, forKey: .strictEvidence)
    self.init(
      schemaVersion: schemaVersion,
      referenceDirectory: referenceDirectory,
      targetDirectory: targetDirectory,
      reportDirectory: reportDirectory,
      options: options,
      passed: passed,
      sameScaleAllPassed: sameScaleAllPassed,
      summary: decodedSummary,
      strictEvidence: decodedEvidence,
      pages: pages
    )
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted { formatting.insert(.prettyPrinted) }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }

  public static func decode(from data: Data) throws -> GalleryBatchReport {
    try JSONDecoder().decode(GalleryBatchReport.self, from: data)
  }
}

// MARK: - Batch Runner

public enum GalleryBatch {
  public static let manifestSuffix = "-manifest.json"
  public static let simulatedActiveSuffix = "-simulated-active"
  public static let requiredFrameIndices = [0, 1, 2]

  /// Runs batch gallery verification from raw filesystem paths, rejecting path traversal before URL normalization.
  public static func run(
    referenceDirectoryPath: String,
    targetDirectoryPath: String,
    reportDirectoryPath: String,
    options: GalleryMeasurementOptions = .init()
  ) throws -> GalleryBatchReport {
    try execute(
      referencePath: try validateRawPath(referenceDirectoryPath, role: "reference"),
      targetPath: try validateRawPath(targetDirectoryPath, role: "target"),
      reportPath: try validateRawPath(reportDirectoryPath, role: "report"),
      options: options
    )
  }

  /// Runs batch gallery verification from local file URLs.
  public static func run(
    referenceDirectory: URL,
    targetDirectory: URL,
    reportDirectory: URL,
    options: GalleryMeasurementOptions = .init()
  ) throws -> GalleryBatchReport {
    try execute(
      referencePath: try validateFileURL(referenceDirectory, role: "reference"),
      targetPath: try validateFileURL(targetDirectory, role: "target"),
      reportPath: try validateFileURL(reportDirectory, role: "report"),
      options: options
    )
  }

  // MARK: - Internal Models

  private struct ManifestWindowActivityEnvelope: Decodable {
    let windowActivity: GalleryWindowActivity?
  }

  private struct FrameFileEntry {
    let index: Int
    let fileName: String
    let path: String
    let isRegularFile: Bool
  }

  private struct ParsedManifestEntry {
    let stem: String
    let manifestFile: String
    let stemWindowActivation: GalleryWindowActivationState
    let windowActivity: GalleryWindowActivity?
    let manifest: GalleryPageManifest?
    let pageID: String?
    let issues: [String]

    var isSimulatedActive: Bool {
      windowActivity?.isSimulated ?? (stemWindowActivation == .simulatedActive)
    }

    var effectiveWindowActivation: GalleryWindowActivationState {
      isSimulatedActive ? .simulatedActive : .standard
    }

    func basicSnapshot() -> GalleryBatchSideSnapshot {
      GalleryBatchSideSnapshot(
        stem: stem,
        manifestFile: manifestFile,
        windowActivation: effectiveWindowActivation,
        isSimulatedActive: isSimulatedActive,
        windowActivity: windowActivity,
        manifestDisplayScale: manifest?.displayScale,
        issues: issues
      )
    }
  }

  private struct ScannedDirectory {
    let canonicalPath: String
    let manifestCount: Int
    let entriesByPageID: [String: [ParsedManifestEntry]]
    let entriesWithoutPageID: [ParsedManifestEntry]
    let framesByStem: [String: [Int: FrameFileEntry]]
    let orphanFrameStems: [(stem: String, frames: [FrameFileEntry])]
  }

  private struct SideEvaluation {
    let snapshot: GalleryBatchSideSnapshot
    let frame0: CGImage?
    let hasMissingFrames: Bool
    let hasUnreadableFrames: Bool
    let displayScaleFailed: Bool
    let stabilityFailed: Bool
  }

  private static func execute(
    referencePath: String,
    targetPath: String,
    reportPath: String,
    options: GalleryMeasurementOptions
  ) throws -> GalleryBatchReport {
    do {
      try options.validate()
    } catch let error as GalleryMeasurementError {
      throw GalleryBatchError.invalidOptions(error)
    }

    let refScan = try scanDirectory(atPath: referencePath, role: "reference")
    let tgtScan = try scanDirectory(atPath: targetPath, role: "target")
    let canonicalReportPath = try prepareReportDirectory(
      atPath: reportPath,
      referenceCanonicalPath: refScan.canonicalPath,
      targetCanonicalPath: tgtScan.canonicalPath
    )

    let reportDirectoryURL = URL(fileURLWithPath: canonicalReportPath, isDirectory: true)
    var usedLowercaseReportNames: Set<String> = []
    let allPageIDs = Set(refScan.entriesByPageID.keys).union(tgtScan.entriesByPageID.keys).sorted()
    var pageResults: [GalleryBatchPageResult] = []
    pageResults.reserveCapacity(allPageIDs.count)

    // Process strictly one page at a time in deterministic sorted pageID order.
    for pageID in allPageIDs {
      pageResults.append(
        try processAlignedPage(
          pageID: pageID,
          referenceEntries: refScan.entriesByPageID[pageID] ?? [],
          targetEntries: tgtScan.entriesByPageID[pageID] ?? [],
          referenceFramesByStem: refScan.framesByStem,
          targetFramesByStem: tgtScan.framesByStem,
          reportDirectoryURL: reportDirectoryURL,
          usedLowercaseReportNames: &usedLowercaseReportNames,
          options: options
        )
      )
    }

    for (isRef, scan) in [(true, refScan), (false, tgtScan)] {
      let side = isRef ? "reference" : "target"
      for entry in scan.entriesWithoutPageID {
        let snap = entry.basicSnapshot()
        pageResults.append(
          .failure(
            status: .invalidManifest,
            reference: isRef ? snap : nil,
            target: isRef ? nil : snap,
            reasons: entry.issues
          )
        )
      }
      for orphan in scan.orphanFrameStems {
        let activation = stemActivation(for: orphan.stem)
        let files = orphan.frames.map(\.fileName).joined(separator: ",")
        let reason = "\(side).orphan-frames(stem=\(orphan.stem),files=\(files))"
        let snap = GalleryBatchSideSnapshot(
          stem: orphan.stem,
          windowActivation: activation,
          isSimulatedActive: activation == .simulatedActive,
          issues: [reason]
        )
        pageResults.append(
          .failure(
            status: .orphanFrames,
            reference: isRef ? snap : nil,
            target: isRef ? nil : snap,
            reasons: [reason]
          )
        )
      }
    }

    let summary = buildSummary(
      referenceManifestCount: refScan.manifestCount,
      targetManifestCount: tgtScan.manifestCount,
      pages: pageResults
    )

    return GalleryBatchReport(
      schemaVersion: GalleryBatchReport.currentSchemaVersion,
      referenceDirectory: refScan.canonicalPath,
      targetDirectory: tgtScan.canonicalPath,
      reportDirectory: canonicalReportPath,
      options: options,
      passed: summary.sameScaleAllPassed,
      sameScaleAllPassed: summary.sameScaleAllPassed,
      summary: summary,
      strictEvidence: summary.strictEvidence,
      pages: pageResults
    )
  }

  // MARK: - Path Safety & Directory Scanning

  private static func stripTrailingSlashes(_ path: String) -> String {
    var trimmed = path
    while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed.removeLast() }
    return trimmed
  }

  private static func validateRawPath(_ rawPath: String, role: String) throws -> String {
    guard !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw GalleryBatchError.invalidPath(role: role, path: rawPath, reason: "path must be non-empty")
    }
    guard !rawPath.contains("\0") else {
      throw GalleryBatchError.invalidPath(role: role, path: rawPath, reason: "path contains NUL byte")
    }
    guard !rawPath.split(whereSeparator: { $0 == "/" || $0 == "\\" }).contains("..") else {
      throw GalleryBatchError.pathTraversalRejected(role: role, path: rawPath)
    }
    return rawPath
  }

  private static func validateFileURL(_ url: URL, role: String) throws -> String {
    guard url.isFileURL else {
      throw GalleryBatchError.invalidPath(
        role: role, path: url.absoluteString, reason: "URL must use the local file scheme")
    }
    guard !url.pathComponents.contains(".."),
      !url.absoluteString.contains("/../"),
      !url.absoluteString.hasSuffix("/..")
    else {
      throw GalleryBatchError.pathTraversalRejected(role: role, path: url.absoluteString)
    }
    return try validateRawPath(url.path, role: role)
  }

  private static func itemType(atPath path: String, role: String) throws -> FileAttributeType? {
    do {
      let attrs = try FileManager.default.attributesOfItem(atPath: stripTrailingSlashes(path))
      return attrs[.type] as? FileAttributeType
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return nil
    } catch let error as NSError
      where (error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError)
        || (error.domain == NSPOSIXErrorDomain && error.code == 2)
    {
      return nil
    } catch {
      throw GalleryBatchError.unreadableDirectory(role: role, path: path, detail: "\(error)")
    }
  }

  private static func requireDirectoryType(
    atPath path: String,
    role: String,
    allowMissing: Bool
  ) throws -> Bool {
    guard let type = try itemType(atPath: path, role: role) else {
      if allowMissing { return false }
      throw GalleryBatchError.missingDirectory(role: role, path: path)
    }
    if type == .typeSymbolicLink {
      throw GalleryBatchError.symlinkRejected(role: role, path: path)
    }
    guard type == .typeDirectory else {
      throw GalleryBatchError.notADirectory(role: role, path: path)
    }
    return true
  }

  private static func canonicalPathForExisting(_ path: String) -> String {
    stripTrailingSlashes(
      URL(fileURLWithPath: stripTrailingSlashes(path))
        .resolvingSymlinksInPath().standardizedFileURL.path)
  }

  private static func canonicalPathForPossiblyMissing(_ path: String) -> String {
    var current = URL(fileURLWithPath: stripTrailingSlashes(path)).standardizedFileURL
    var tail: [String] = []
    while !FileManager.default.fileExists(atPath: current.path) {
      let parent = current.deletingLastPathComponent()
      if parent.path == current.path { break }
      tail.append(current.lastPathComponent)
      current = parent
    }
    var resolved = current.resolvingSymlinksInPath().standardizedFileURL
    for component in tail.reversed() { resolved.appendPathComponent(component) }
    return stripTrailingSlashes(resolved.path)
  }

  private static func isPath(_ candidate: String, sameOrInside ancestor: String) -> Bool {
    let lhs = stripTrailingSlashes(candidate)
    let rhs = stripTrailingSlashes(ancestor)
    return lhs == rhs || rhs == "/" || lhs.hasPrefix(rhs + "/")
  }

  private static func prepareReportDirectory(
    atPath reportPath: String,
    referenceCanonicalPath: String,
    targetCanonicalPath: String
  ) throws -> String {
    let exists = try requireDirectoryType(atPath: reportPath, role: "report", allowMissing: true)
    let resolvedReportPath = exists
      ? canonicalPathForExisting(reportPath)
      : canonicalPathForPossiblyMissing(reportPath)

    for (inputRole, inputPath) in [
      ("reference", referenceCanonicalPath),
      ("target", targetCanonicalPath),
    ] {
      if isPath(resolvedReportPath, sameOrInside: inputPath)
        || isPath(inputPath, sameOrInside: resolvedReportPath)
      {
        throw GalleryBatchError.reportDirectoryOverlapsInput(
          reportPath: reportPath, inputRole: inputRole, inputPath: inputPath)
      }
    }

    let fm = FileManager.default
    if exists {
      let contents: [String]
      do {
        contents = try fm.contentsOfDirectory(atPath: resolvedReportPath)
      } catch {
        throw GalleryBatchError.unreadableDirectory(
          role: "report", path: reportPath, detail: "\(error)")
      }
      guard contents.isEmpty else {
        throw GalleryBatchError.nonEmptyReportDirectory(path: reportPath)
      }
      return resolvedReportPath
    }

    do {
      try fm.createDirectory(atPath: resolvedReportPath, withIntermediateDirectories: true)
    } catch {
      throw GalleryBatchError.outputWriteFailed(path: reportPath, detail: "\(error)")
    }
    return canonicalPathForExisting(resolvedReportPath)
  }

  private static func scanDirectory(atPath path: String, role: String) throws -> ScannedDirectory {
    _ = try requireDirectoryType(atPath: path, role: role, allowMissing: false)
    let canonicalDir = canonicalPathForExisting(path)
    let dirURL = URL(fileURLWithPath: canonicalDir, isDirectory: true)

    let entryNames: [String]
    do {
      entryNames = try FileManager.default.contentsOfDirectory(atPath: canonicalDir).sorted()
    } catch {
      throw GalleryBatchError.unreadableDirectory(role: role, path: path, detail: "\(error)")
    }

    var manifestCandidates: [(fileName: String, stem: String, path: String, isRegularFile: Bool)] = []
    var framesByStem: [String: [Int: FrameFileEntry]] = [:]

    for entry in entryNames {
      guard !entry.isEmpty, entry != ".", entry != "..",
        !entry.contains("/"), !entry.contains("\\")
      else {
        throw GalleryBatchError.pathTraversalRejected(role: role, path: entry)
      }

      let childPath = dirURL.appendingPathComponent(entry).path
      let childType = try itemType(atPath: childPath, role: role)
      if childType == .typeSymbolicLink {
        throw GalleryBatchError.symlinkRejected(role: role, path: childPath)
      }
      let resolvedChild = canonicalPathForExisting(childPath)
      guard isPath(resolvedChild, sameOrInside: canonicalDir) else {
        throw GalleryBatchError.pathTraversalRejected(role: role, path: childPath)
      }

      let isRegular = childType == .typeRegular
      if entry.hasSuffix(manifestSuffix) {
        let stem = String(entry.dropLast(manifestSuffix.count))
        manifestCandidates.append((entry, stem, resolvedChild, isRegular))
      } else if let (stem, frameIndex) = parseFrameFileName(entry) {
        framesByStem[stem, default: [:]][frameIndex] = FrameFileEntry(
          index: frameIndex, fileName: entry, path: resolvedChild, isRegularFile: isRegular)
      }
    }

    guard !manifestCandidates.isEmpty else {
      throw GalleryBatchError.emptyDirectory(role: role, path: path)
    }

    var entriesByPageID: [String: [ParsedManifestEntry]] = [:]
    var entriesWithoutPageID: [ParsedManifestEntry] = []
    var manifestStems: Set<String> = []

    for candidate in manifestCandidates {
      if !candidate.stem.isEmpty { manifestStems.insert(candidate.stem) }
      let parsed = parseManifestCandidate(candidate, side: role)
      if let pageID = parsed.pageID {
        entriesByPageID[pageID, default: []].append(parsed)
      } else {
        entriesWithoutPageID.append(parsed)
      }
    }

    let orphanStems = framesByStem.keys
      .filter { !manifestStems.contains($0) }
      .sorted()
      .map { stem in
        (stem: stem, frames: (framesByStem[stem] ?? [:]).values.sorted { $0.index < $1.index })
      }

    return ScannedDirectory(
      canonicalPath: canonicalDir,
      manifestCount: manifestCandidates.count,
      entriesByPageID: entriesByPageID,
      entriesWithoutPageID: entriesWithoutPageID,
      framesByStem: framesByStem,
      orphanFrameStems: orphanStems
    )
  }

  private static func parseFrameFileName(_ fileName: String) -> (stem: String, index: Int)? {
    for index in requiredFrameIndices {
      let suffix = "-screen-\(index).png"
      if fileName.hasSuffix(suffix) {
        let stem = String(fileName.dropLast(suffix.count))
        return stem.isEmpty ? nil : (stem, index)
      }
    }
    return nil
  }

  private static func stemActivation(for stem: String) -> GalleryWindowActivationState {
    stem.hasSuffix(simulatedActiveSuffix) ? .simulatedActive : .standard
  }

  private static func isSafePageID(_ pageID: String) -> Bool {
    let trimmed = pageID.trimmingCharacters(in: .whitespacesAndNewlines)
    return !trimmed.isEmpty && trimmed == pageID
      && pageID != "." && pageID != ".."
      && !pageID.contains("/") && !pageID.contains("\\") && !pageID.contains("\0")
  }

  private static func parseManifestCandidate(
    _ candidate: (fileName: String, stem: String, path: String, isRegularFile: Bool),
    side: String
  ) -> ParsedManifestEntry {
    let stemAct = stemActivation(for: candidate.stem)
    var issues: [String] = []

    func makeEntry(
      windowActivity: GalleryWindowActivity? = nil,
      manifest: GalleryPageManifest? = nil,
      pageID: String? = nil
    ) -> ParsedManifestEntry {
      ParsedManifestEntry(
        stem: candidate.stem,
        manifestFile: candidate.fileName,
        stemWindowActivation: stemAct,
        windowActivity: windowActivity,
        manifest: manifest,
        pageID: pageID,
        issues: issues
      )
    }

    if candidate.stem.isEmpty {
      issues.append("\(side).invalid-manifest-filename(\(candidate.fileName))")
    }
    guard candidate.isRegularFile else {
      issues.append("\(side).manifest-not-regular-file(\(candidate.fileName))")
      return makeEntry()
    }

    let data: Data
    do {
      data = try Data(contentsOf: URL(fileURLWithPath: candidate.path))
    } catch {
      issues.append("\(side).unreadable-manifest(\(candidate.fileName): \(error.localizedDescription))")
      return makeEntry()
    }

    let decoded: GalleryPageManifest
    let windowActivity: GalleryWindowActivity?
    do {
      decoded = try GalleryPageManifest.decode(from: data)
      windowActivity = try JSONDecoder()
        .decode(ManifestWindowActivityEnvelope.self, from: data).windowActivity
    } catch {
      issues.append("\(side).invalid-manifest-json(\(candidate.fileName): \(error.localizedDescription))")
      return makeEntry()
    }

    let safeID = isSafePageID(decoded.pageID) ? decoded.pageID : nil
    if safeID == nil { issues.append("\(side).invalid-page-id(\(candidate.fileName))") }

    do {
      try decoded.validate()
    } catch {
      issues.append("\(side).invalid-manifest(\(candidate.fileName): \(error))")
      return makeEntry(windowActivity: windowActivity, pageID: safeID)
    }

    return makeEntry(
      windowActivity: windowActivity,
      manifest: issues.isEmpty ? decoded : nil,
      pageID: safeID
    )
  }

  // MARK: - Single-Page Alignment, Window Activity, Stability & Comparison

  private static func processAlignedPage(
    pageID: String,
    referenceEntries: [ParsedManifestEntry],
    targetEntries: [ParsedManifestEntry],
    referenceFramesByStem: [String: [Int: FrameFileEntry]],
    targetFramesByStem: [String: [Int: FrameFileEntry]],
    reportDirectoryURL: URL,
    usedLowercaseReportNames: inout Set<String>,
    options: GalleryMeasurementOptions
  ) throws -> GalleryBatchPageResult {
    if referenceEntries.count > 1 || targetEntries.count > 1 {
      var reasons: [String] = []
      let refSnap = makeDuplicateOrBasicSnapshot(entries: referenceEntries, side: "reference", reasons: &reasons)
      let tgtSnap = makeDuplicateOrBasicSnapshot(entries: targetEntries, side: "target", reasons: &reasons)
      if referenceEntries.isEmpty { reasons.append("missing-in-reference") }
      if targetEntries.isEmpty { reasons.append("missing-in-target") }
      return .failure(
        pageID: pageID,
        manifest: referenceEntries.first?.manifest ?? targetEntries.first?.manifest,
        status: .duplicatePageID,
        reference: refSnap,
        target: tgtSnap,
        reasons: reasons
      )
    }

    let refEntry = referenceEntries.first
    let tgtEntry = targetEntries.first

    if refEntry == nil || tgtEntry == nil {
      let present = (refEntry ?? tgtEntry)!
      let missingTarget = tgtEntry == nil
      return .failure(
        pageID: pageID,
        manifest: present.manifest,
        status: present.manifest == nil
          ? .invalidManifest
          : (missingTarget ? .missingInTarget : .missingInReference),
        reference: refEntry?.basicSnapshot(),
        target: tgtEntry?.basicSnapshot(),
        reasons: present.issues + [missingTarget ? "missing-in-target" : "missing-in-reference"]
      )
    }

    guard let refEntry, let tgtEntry,
      let refManifest = refEntry.manifest, let tgtManifest = tgtEntry.manifest
    else {
      return .failure(
        pageID: pageID,
        manifest: refEntry?.manifest ?? tgtEntry?.manifest,
        status: .invalidManifest,
        reference: refEntry?.basicSnapshot(),
        target: tgtEntry?.basicSnapshot(),
        reasons: (refEntry?.issues ?? []) + (tgtEntry?.issues ?? [])
      )
    }

    let (activityComparison, activityReasons) = compareWindowActivity(
      reference: refEntry, target: tgtEntry)
    let metadataMismatches = compareComparableMetadata(reference: refManifest, target: tgtManifest)
    let metadataOK = metadataMismatches.isEmpty

    let refEval = evaluateSide(
      sideLabel: "reference",
      entry: refEntry,
      manifest: refManifest,
      frames: referenceFramesByStem[refEntry.stem] ?? [:],
      retainFrame0IfReady: metadataOK
    )
    let tgtEval = evaluateSide(
      sideLabel: "target",
      entry: tgtEntry,
      manifest: tgtManifest,
      frames: targetFramesByStem[tgtEntry.stem] ?? [:],
      retainFrame0IfReady: metadataOK && refEval.frame0 != nil
    )

    var reasons = metadataMismatches + activityReasons + refEval.snapshot.issues + tgtEval.snapshot.issues
    let preflightFailure: GalleryBatchPageStatus?
    if !metadataOK {
      preflightFailure = .metadataMismatch
    } else if refEval.hasMissingFrames || tgtEval.hasMissingFrames {
      preflightFailure = .missingFrames
    } else if refEval.hasUnreadableFrames || tgtEval.hasUnreadableFrames {
      preflightFailure = .unreadableFrames
    } else if refEval.displayScaleFailed || tgtEval.displayScaleFailed {
      preflightFailure = .displayScaleMismatch
    } else if refEval.stabilityFailed || tgtEval.stabilityFailed {
      preflightFailure = .unstableFrames
    } else {
      preflightFailure = nil
    }

    guard preflightFailure == nil, let refFrame0 = refEval.frame0, let tgtFrame0 = tgtEval.frame0 else {
      return .failure(
        pageID: pageID,
        manifest: refManifest,
        status: preflightFailure ?? .unstableFrames,
        reference: refEval.snapshot,
        target: tgtEval.snapshot,
        windowActivity: activityComparison,
        reasons: reasons
      )
    }

    // Run image comparison even when windowActivity effective states differ so visual diffs remain inspectable.
    let comparison: GalleryPageComparison
    do {
      comparison = try GalleryMeasurements.compare(
        manifest: refManifest, reference: refFrame0, target: tgtFrame0, options: options)
    } catch {
      reasons.append("comparison.error(\(error))")
      return .failure(
        pageID: pageID,
        manifest: refManifest,
        status: .comparisonError,
        reference: refEval.snapshot,
        target: tgtEval.snapshot,
        windowActivity: activityComparison,
        reasons: reasons
      )
    }

    let reportFileName = try writePageComparison(
      comparison,
      pageID: pageID,
      to: reportDirectoryURL,
      usedLowercaseReportNames: &usedLowercaseReportNames
    )
    let digest = GalleryBatchPageComparisonDigest(reportFile: reportFileName, comparison: comparison)

    reasons.append(contentsOf: comparison.unverifiedReasons)
    let status: GalleryBatchPageStatus
    if !digest.sameScale {
      status = .crossScalePixelUnverified
    } else if (digest.changedPixels ?? 0) > 0 {
      status = .pixelDiff
      reasons.append(
        "pixel-diff(changedPixels=\(digest.changedPixels ?? 0),maxChannelDelta=\(digest.maxPixelChannelDelta ?? 0))"
      )
    } else if comparison.summary.unverifiedCells > 0 {
      status = .unverifiedSameScale
      reasons.append("unverified-cells(\(comparison.summary.unverifiedCells))")
    } else if activityComparison.isInconsistent {
      status = .windowActivityMismatch
    } else {
      status = comparison.passed ? .passed : .unverifiedSameScale
    }

    var refSnapshot = refEval.snapshot
    refSnapshot.imageWidthPx = comparison.referenceImageWidthPx
    refSnapshot.imageHeightPx = comparison.referenceImageHeightPx
    refSnapshot.actualScale = comparison.referenceScale

    var tgtSnapshot = tgtEval.snapshot
    tgtSnapshot.imageWidthPx = comparison.targetImageWidthPx
    tgtSnapshot.imageHeightPx = comparison.targetImageHeightPx
    tgtSnapshot.actualScale = comparison.targetScale

    let pagePassed = digest.sameScale && comparison.passed && !activityComparison.isInconsistent
    let hasPixelCaptureAnomaly = comparison.cells.contains {
      $0.reference.isClipped || $0.target.isClipped
        || $0.reference.isBlank || $0.target.isBlank
        || $0.reference.nonOpaquePixelCount > 0 || $0.target.nonOpaquePixelCount > 0
    }
    let strictEvidence = GalleryBatchStrictEvidence.evaluatePage(
      status: status,
      passed: pagePassed,
      reference: refSnapshot,
      target: tgtSnapshot,
      windowActivity: activityComparison,
      comparison: digest,
      hasPixelCaptureAnomaly: hasPixelCaptureAnomaly
    )
    return GalleryBatchPageResult(
      pageID: pageID,
      templateID: refManifest.templateID,
      platform: refManifest.platform,
      appearance: refManifest.appearance,
      status: status,
      passed: pagePassed,
      sameScalePassed: pagePassed,
      pixelVerified: digest.sameScale,
      reference: refSnapshot,
      target: tgtSnapshot,
      windowActivity: activityComparison,
      comparison: digest,
      reasons: reasons,
      strictEvidence: strictEvidence
    )
  }

  private static func compareWindowActivity(
    reference: ParsedManifestEntry,
    target: ParsedManifestEntry
  ) -> (GalleryWindowActivityComparison, [String]) {
    let refEff = reference.windowActivity?.normalizedEffective
    let tgtEff = target.windowActivity?.normalizedEffective

    let status: GalleryWindowActivityStatus
    let isInconsistent: Bool
    var reasons: [String] = []

    switch (refEff, tgtEff) {
    case (let r?, let t?) where r == t:
      status = .matched
      isInconsistent = false
    case (let r?, let t?):
      status = .effectiveMismatch
      isInconsistent = true
      reasons.append("windowActivity.effectiveMismatch(reference=\(r),target=\(t))")
    case (nil, _?):
      status = .missingOnReference
      isInconsistent = true
      reasons.append("windowActivity.effectiveMissing(reference)")
    case (_?, nil):
      status = .missingOnTarget
      isInconsistent = true
      reasons.append("windowActivity.effectiveMissing(target)")
    case (nil, nil):
      status = .missingOnBoth
      isInconsistent = reference.stemWindowActivation != target.stemWindowActivation
      if isInconsistent {
        reasons.append("windowActivity.effectiveMissing(reference,target)")
        reasons.append(
          "windowActivity.stemMismatch(reference=\(reference.stemWindowActivation.rawValue),target=\(target.stemWindowActivation.rawValue))"
        )
      }
    }

    let comparison = GalleryWindowActivityComparison(
      status: status,
      referenceEffective: refEff,
      targetEffective: tgtEff,
      effectiveMatched: status == .matched,
      hasMissingEffective: refEff == nil || tgtEff == nil,
      isInconsistent: isInconsistent
    )
    return (comparison, reasons)
  }

  private static func compareComparableMetadata(
    reference: GalleryPageManifest,
    target: GalleryPageManifest
  ) -> [String] {
    var mismatches: [String] = []
    func check(_ matches: Bool, _ reason: @autoclosure () -> String) {
      if !matches { mismatches.append(reason()) }
    }

    check(
      reference.schemaVersion == target.schemaVersion,
      "metadata.schemaVersionMismatch(reference=\(reference.schemaVersion),target=\(target.schemaVersion))")
    check(reference.pageID == target.pageID, "metadata.pageIDMismatch")
    check(
      reference.templateID == target.templateID,
      "metadata.templateIDMismatch(reference=\(reference.templateID),target=\(target.templateID))")
    check(reference.title == target.title, "metadata.titleMismatch")
    check(
      reference.platform == target.platform,
      "metadata.platformMismatch(reference=\(reference.platform),target=\(target.platform))")
    check(
      reference.category == target.category,
      "metadata.categoryMismatch(reference=\(reference.category),target=\(target.category))")
    check(
      reference.appearance == target.appearance,
      "metadata.appearanceMismatch(reference=\(reference.appearance),target=\(target.appearance))")
    check(
      GalleryRGB(hex: reference.backgroundHex) == GalleryRGB(hex: target.backgroundHex),
      "metadata.backgroundHexMismatch(reference=\(reference.backgroundHex),target=\(target.backgroundHex))")
    check(
      reference.canvasWidthPt == target.canvasWidthPt
        && reference.canvasHeightPt == target.canvasHeightPt,
      "metadata.canvasSizeMismatch(reference=\(reference.canvasWidthPt)x\(reference.canvasHeightPt),target=\(target.canvasWidthPt)x\(target.canvasHeightPt))")
    check(
      reference.columns == target.columns && reference.rows == target.rows,
      "metadata.gridMismatch(reference=\(reference.columns)x\(reference.rows),target=\(target.columns)x\(target.rows))")
    check(
      reference.cellWidthPt == target.cellWidthPt && reference.cellHeightPt == target.cellHeightPt,
      "metadata.cellSizeMismatch(reference=\(reference.cellWidthPt)x\(reference.cellHeightPt),target=\(target.cellWidthPt)x\(target.cellHeightPt))")

    if reference.cells != target.cells {
      if reference.cells.count != target.cells.count {
        mismatches.append(
          "metadata.cellsCountMismatch(reference=\(reference.cells.count),target=\(target.cells.count))")
      } else if let idx = zip(reference.cells, target.cells).enumerated()
        .first(where: { $0.element.0 != $0.element.1 })?.offset
      {
        mismatches.append(
          "metadata.cellsMismatch(index=\(idx),referenceID=\(reference.cells[idx].id),targetID=\(target.cells[idx].id))")
      } else {
        mismatches.append("metadata.cellsMismatch")
      }
    }
    return mismatches
  }

  private static func displayScaleMatchesImage(
    manifest: GalleryPageManifest,
    width: Int,
    height: Int
  ) -> Bool {
    guard let declaredScale = manifest.displayScale else { return true }
    let expectedW = manifest.canvasWidthPt * declaredScale
    let expectedH = manifest.canvasHeightPt * declaredScale
    guard expectedW.isFinite, expectedH.isFinite, width > 0, height > 0 else { return false }
    return abs(Double(width) - expectedW) <= 0.5
      && abs(Double(height) - expectedH) <= 0.5
      && Int(expectedW.rounded()) == width
      && Int(expectedH.rounded()) == height
  }

  private static func loadCGImage(atPath path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else {
      return nil
    }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  private static func evaluateSide(
    sideLabel: String,
    entry: ParsedManifestEntry,
    manifest: GalleryPageManifest,
    frames: [Int: FrameFileEntry],
    retainFrame0IfReady: Bool
  ) -> SideEvaluation {
    var presentFiles: [String] = []
    var missingFiles: [String] = []
    var unreadableFiles: [String] = []
    var stabilityIssues: [String] = []
    var sideIssues: [String] = []

    func recordIssue(_ message: String) {
      stabilityIssues.append(message)
      sideIssues.append(message)
    }

    for index in requiredFrameIndices {
      let expectedName = "\(entry.stem)-screen-\(index).png"
      guard let frameEntry = frames[index] else {
        missingFiles.append(expectedName)
        recordIssue("\(sideLabel).missing-frame(\(expectedName))")
        continue
      }
      presentFiles.append(frameEntry.fileName)
      if !frameEntry.isRegularFile {
        unreadableFiles.append(frameEntry.fileName)
        recordIssue("\(sideLabel).non-regular-frame(\(frameEntry.fileName))")
      }
    }

    var frame0: CGImage?
    if let f0 = frames[0], f0.isRegularFile {
      frame0 = loadCGImage(atPath: f0.path)
      if frame0 == nil {
        unreadableFiles.append(f0.fileName)
        recordIssue("\(sideLabel).unreadable-frame(\(f0.fileName))")
      }
    }

    var displayScaleVerified: Bool?
    var displayScaleFailed = false
    if let img0 = frame0, let declared = manifest.displayScale {
      let ok = displayScaleMatchesImage(manifest: manifest, width: img0.width, height: img0.height)
      displayScaleVerified = ok
      if !ok {
        displayScaleFailed = true
        sideIssues.append(
          "\(sideLabel).display-scale-mismatch(declared=\(declared),image=\(img0.width)x\(img0.height),canvas=\(manifest.canvasWidthPt)x\(manifest.canvasHeightPt))"
        )
      }
    }

    var diffs: [Int: PixelDifference] = [:]
    var stabilityFailed = false

    // Decode frames 1 and 2 sequentially so at most two CGImages are resident at once.
    for index in [1, 2] {
      guard let frameEntry = frames[index], frameEntry.isRegularFile else { continue }
      guard let imgN = loadCGImage(atPath: frameEntry.path) else {
        unreadableFiles.append(frameEntry.fileName)
        recordIssue("\(sideLabel).unreadable-frame(\(frameEntry.fileName))")
        continue
      }
      guard let img0 = frame0 else { continue }
      do {
        let diff = try PixelMeasurements.difference(reference: img0, actual: imgN)
        diffs[index] = diff
        if !diff.isIdentical {
          stabilityFailed = true
          recordIssue(
            "\(sideLabel).unstable-frame(\(index),changedPixels=\(diff.changedPixels),maxChannelDelta=\(diff.maximumChannelDelta))"
          )
        }
      } catch ParityError.imageSizeMismatch {
        stabilityFailed = true
        recordIssue(
          "\(sideLabel).frame-size-mismatch(\(index),frame0=\(img0.width)x\(img0.height),frame\(index)=\(imgN.width)x\(imgN.height))"
        )
      } catch {
        stabilityFailed = true
        recordIssue("\(sideLabel).stability-check-failed(\(index),\(error))")
      }
    }

    let isStable =
      missingFiles.isEmpty
      && unreadableFiles.isEmpty
      && (diffs[1]?.isIdentical == true)
      && (diffs[2]?.isIdentical == true)

    let stability = GalleryFrameStabilityReport(
      expectedFrameCount: requiredFrameIndices.count,
      presentFrameFiles: presentFiles,
      missingFrameFiles: missingFiles,
      unreadableFrameFiles: unreadableFiles,
      frame0To1Difference: diffs[1],
      frame0To2Difference: diffs[2],
      isStable: isStable,
      issues: stabilityIssues
    )

    let snapshot = GalleryBatchSideSnapshot(
      stem: entry.stem,
      manifestFile: entry.manifestFile,
      windowActivation: entry.effectiveWindowActivation,
      isSimulatedActive: entry.isSimulatedActive,
      windowActivity: entry.windowActivity,
      manifestDisplayScale: manifest.displayScale,
      displayScaleVerified: displayScaleVerified,
      imageWidthPx: frame0?.width,
      imageHeightPx: frame0?.height,
      actualScale: frame0.map { Double($0.width) / manifest.canvasWidthPt },
      stability: stability,
      issues: sideIssues
    )

    let keepFrame0 = retainFrame0IfReady && isStable && !displayScaleFailed
    return SideEvaluation(
      snapshot: snapshot,
      frame0: keepFrame0 ? frame0 : nil,
      hasMissingFrames: !missingFiles.isEmpty,
      hasUnreadableFrames: !unreadableFiles.isEmpty,
      displayScaleFailed: displayScaleFailed,
      stabilityFailed: stabilityFailed || (!isStable && missingFiles.isEmpty && unreadableFiles.isEmpty)
    )
  }

  private static func writePageComparison(
    _ comparison: GalleryPageComparison,
    pageID: String,
    to reportDirectoryURL: URL,
    usedLowercaseReportNames: inout Set<String>
  ) throws -> String {
    var fileName = "\(pageID)-comparison.json"
    if usedLowercaseReportNames.contains(fileName.lowercased()) {
      fileName = "\(pageID)-\(fnv1a64Hex(pageID))-comparison.json"
    }
    usedLowercaseReportNames.insert(fileName.lowercased())

    let fileURL = reportDirectoryURL.appendingPathComponent(fileName)
    let parentPath = stripTrailingSlashes(fileURL.deletingLastPathComponent().standardizedFileURL.path)
    let reportPath = stripTrailingSlashes(reportDirectoryURL.standardizedFileURL.path)
    guard parentPath == reportPath else {
      throw GalleryBatchError.pathTraversalRejected(role: "report", path: fileURL.path)
    }
    guard !FileManager.default.fileExists(atPath: fileURL.path) else {
      throw GalleryBatchError.outputWriteFailed(
        path: fileURL.path, detail: "refusing to overwrite existing comparison report")
    }

    do {
      let data = try comparison.jsonData(prettyPrinted: true) + Data([0x0A])
      try data.write(to: fileURL, options: .withoutOverwriting)
    } catch {
      throw GalleryBatchError.outputWriteFailed(path: fileURL.path, detail: "\(error)")
    }
    return fileName
  }

  private static func fnv1a64Hex(_ text: String) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in text.utf8 {
      hash ^= UInt64(byte)
      hash &*= 0x100000001b3
    }
    return String(hash, radix: 16, uppercase: false)
  }

  private static func makeDuplicateOrBasicSnapshot(
    entries: [ParsedManifestEntry],
    side: String,
    reasons: inout [String]
  ) -> GalleryBatchSideSnapshot? {
    guard let first = entries.first else { return nil }
    if entries.count == 1 {
      reasons.append(contentsOf: first.issues)
      return first.basicSnapshot()
    }
    let files = entries.map(\.manifestFile).sorted()
    let combinedIssues = ["\(side).duplicate-page-id(\(files.joined(separator: ",")))"]
      + entries.flatMap(\.issues)
    reasons.append(contentsOf: combinedIssues)
    return GalleryBatchSideSnapshot(
      stem: first.stem,
      manifestFile: first.manifestFile,
      windowActivation: first.effectiveWindowActivation,
      isSimulatedActive: entries.contains(where: \.isSimulatedActive),
      windowActivity: first.windowActivity,
      manifestDisplayScale: first.manifest?.displayScale,
      duplicateManifestFiles: files,
      issues: combinedIssues
    )
  }

  // MARK: - Summary Aggregation

  private static func buildSummary(
    referenceManifestCount: Int,
    targetManifestCount: Int,
    pages: [GalleryBatchPageResult]
  ) -> GalleryBatchSummary {
    var comparedPages = 0
    var sameScaleComparedPages = 0
    var crossScaleComparedPages = 0
    var passedPages = 0
    var failedPages = 0
    var unverifiedPages = 0
    var statusCounts: [String: Int] = [:]
    var windowActivityMismatchPages = 0
    var missingWindowActivityPages = 0
    var referenceSimulatedActivePages = 0
    var targetSimulatedActivePages = 0

    var totalCells = 0
    var passedCells = 0
    var unverifiedCells = 0
    var failedCells = 0
    var wholeChangedSum = 0
    var cellChangedSum = 0
    var outsideChangedSum = 0
    var outsideAdditiveValid = true
    var maxPixelChannelDelta: Int?
    var maxBoundsDeltaPt: Double?
    var maxColorDelta: Int?

    for page in pages {
      statusCounts[page.status.rawValue, default: 0] += 1
      if page.reference?.isSimulatedActive == true { referenceSimulatedActivePages += 1 }
      if page.target?.isSimulatedActive == true { targetSimulatedActivePages += 1 }
      if page.windowActivity?.isInconsistent == true { windowActivityMismatchPages += 1 }
      if page.windowActivity?.hasMissingEffective == true { missingWindowActivityPages += 1 }

      if page.passed { passedPages += 1 } else { failedPages += 1 }
      switch page.status {
      case .unverifiedSameScale, .crossScalePixelUnverified, .windowActivityMismatch:
        unverifiedPages += 1
      default:
        break
      }

      guard let cmp = page.comparison else { continue }
      comparedPages += 1
      if cmp.sameScale {
        sameScaleComparedPages += 1
        if let whole = cmp.changedPixels { wholeChangedSum += whole }
        if let cells = cmp.sumCellChangedPixels { cellChangedSum += cells }
        if let outside = cmp.outsideComparedCellsChangedPixels {
          outsideChangedSum += outside
        } else {
          outsideAdditiveValid = false
        }
        if let delta = cmp.maxPixelChannelDelta {
          maxPixelChannelDelta = max(maxPixelChannelDelta ?? 0, delta)
        }
      } else {
        crossScaleComparedPages += 1
      }
      totalCells += cmp.summary.totalCells
      passedCells += cmp.summary.passedCells
      unverifiedCells += cmp.summary.unverifiedCells
      failedCells += cmp.summary.failedCells
      if let bounds = cmp.summary.maxAbsoluteBoundsDeltaPt {
        maxBoundsDeltaPt = max(maxBoundsDeltaPt ?? 0, bounds)
      }
      if let color = cmp.summary.maxAbsoluteColorDelta {
        maxColorDelta = max(maxColorDelta ?? 0, color)
      }
    }

    let hasComparablePixels = sameScaleComparedPages > 0
    let pixelAvailability: GalleryBatchPixelAvailability
    if !hasComparablePixels {
      pixelAvailability = .noComparablePixels
    } else if sameScaleComparedPages == pages.count {
      pixelAvailability = .allPagesSameScale
    } else {
      pixelAvailability = .partialSameScale
    }

    let totalChangedPixels: Int? = hasComparablePixels ? wholeChangedSum : nil
    let sumCellChangedPixels: Int? = hasComparablePixels ? cellChangedSum : nil
    let outsideChangedPixels: Int? =
      (hasComparablePixels && outsideAdditiveValid) ? outsideChangedSum : nil

    let sameScaleAllPassed =
      !pages.isEmpty
      && pixelAvailability == .allPagesSameScale
      && comparedPages == pages.count
      && crossScaleComparedPages == 0
      && passedPages == pages.count
      && failedPages == 0
      && unverifiedPages == 0
      && windowActivityMismatchPages == 0
      && totalCells > 0
      && passedCells == totalCells
      && unverifiedCells == 0
      && failedCells == 0
      && totalChangedPixels == 0
      && sumCellChangedPixels == 0
      && outsideChangedPixels == 0

    let strictEvidence = GalleryBatchStrictEvidence.summarize(pages: pages)

    return GalleryBatchSummary(
      referenceManifestCount: referenceManifestCount,
      targetManifestCount: targetManifestCount,
      totalPages: pages.count,
      comparedPages: comparedPages,
      sameScaleComparedPages: sameScaleComparedPages,
      crossScaleComparedPages: crossScaleComparedPages,
      passedPages: passedPages,
      failedPages: failedPages,
      unverifiedPages: unverifiedPages,
      statusCounts: statusCounts,
      windowActivityMismatchPages: windowActivityMismatchPages,
      missingWindowActivityPages: missingWindowActivityPages,
      referenceSimulatedActivePages: referenceSimulatedActivePages,
      targetSimulatedActivePages: targetSimulatedActivePages,
      totalCells: totalCells,
      passedCells: passedCells,
      unverifiedCells: unverifiedCells,
      failedCells: failedCells,
      hasComparablePixels: hasComparablePixels,
      pixelComparisonAvailability: pixelAvailability,
      totalChangedPixels: totalChangedPixels,
      sumCellChangedPixels: sumCellChangedPixels,
      outsideComparedCellsChangedPixels: outsideChangedPixels,
      maxPixelChannelDelta: maxPixelChannelDelta,
      maxAbsoluteBoundsDeltaPt: maxBoundsDeltaPt,
      maxAbsoluteColorDelta: maxColorDelta,
      sameScaleAllPassed: sameScaleAllPassed,
      strictEvidence: strictEvidence
    )
  }
}
