import Foundation

/// Input, schema, target-platform, or duplicate-key errors emitted by `GalleryInteractionCoverage`.
public enum GalleryInteractionCoverageError: Error, Equatable, Sendable, CustomStringConvertible {
  case unreadableFile(role: String, path: String)
  case invalidJSON(role: String, detail: String)
  case unsupportedTargetPlatform(String)
  case unsupportedSchemaVersion(role: String, version: Int)
  case invalidSchema(role: String, reason: String)
  case duplicateKey(role: String, key: String)

  public var description: String {
    switch self {
    case .unreadableFile(let r, let p): return "Unreadable \(r) file '\(p)'"
    case .invalidJSON(let r, let d): return "Invalid \(r) JSON: \(d)"
    case .unsupportedTargetPlatform(let raw): return "Unsupported target platform '\(raw)'; expected Windows, Linux, HarmonyOS PC, or HarmonyOS"
    case .unsupportedSchemaVersion(let r, let v): return "Unsupported \(r) schemaVersion \(v)"
    case .invalidSchema(let r, let why): return "Invalid \(r) schema: \(why)"
    case .duplicateKey(let r, let k): return "Duplicate \(r) key '\(k)'"
    }
  }
}

public enum GalleryInteractionPlanStatus: String, Codable, Equatable, Hashable, Sendable {
  case missing, failed
  case passingPartialAppearances = "passing-partial-appearances"
  case passingAllAppearances = "passing-all-appearances"
}

public enum GalleryInteractionMissingReason: String, Codable, Equatable, Hashable, Sendable {
  case noLinkedSample = "no-linked-sample"
  case appearanceNotLinkedInCoverage = "appearance-not-linked-in-coverage"
  case missingBatchResult = "missing-batch-result"
  case missingEventsFile = "missing-events-file"
}

public enum GalleryInteractionDiagnosticReason: String, Codable, Equatable, Hashable, Sendable {
  case batchFailed = "batch-failed"
  case batchError = "batch-error"
  case targetPlatformMismatch = "target-platform-mismatch"
  case appearanceNotRequiredByPlan = "appearance-not-required-by-plan"
  case appearanceNotLinkedInCoverage = "appearance-not-linked-in-coverage"
  case unknownSpecimen = "unknown-specimen"
  case unlinkedSample = "unlinked-sample"
  case excludedPlanOnly = "excluded-plan-only"
  case staticPlanOnly = "static-plan-only"
}

public struct GalleryInteractionEvidence: Codable, Equatable, Hashable, Sendable {
  public let specimenID, controlKind, eventsFile: String
  public let appearance: ParityAppearance
  public let enabled: Bool
  public let expectedChangeCount, observedChangeCount: Int
  public let planIDs, viewIDs: [String]
}

public struct GalleryInteractionMissing: Codable, Equatable, Hashable, Sendable {
  public let planID: String
  public let viewID, specimenID, eventsFile: String?
  public let appearance: ParityAppearance
  public let reason: GalleryInteractionMissingReason
  public let linkedSpecimenIDs, issueCodes: [String]
}

public struct GalleryInteractionDiagnostic: Codable, Equatable, Hashable, Sendable {
  public let specimenID, controlKind, eventsFile: String
  public let appearance: ParityAppearance
  public let batchStatus: GalleryInteractionBatchItemStatus
  public let reason: GalleryInteractionDiagnosticReason
  public let planIDs, viewIDs, issueCodes: [String]
  public let specimenTargetPlatforms: [ParityPlatform]
  public let requiredAppearances, linkedAppearances: [ParityAppearance]
  public let mismatchCount: Int
}

public struct GalleryInteractionPlanItemCoverage: Codable, Equatable, Hashable, Sendable {
  public let planID, viewName, sourceFile: String
  public let gallery: GalleryKind
  public let viewID: String?
  public let requiresInteractionVerification, planVerified: Bool
  public let requiredAppearances, passedAppearances, failedAppearances, missingAppearances: [ParityAppearance]
  public let linkedSpecimenIDs, passingSpecimenIDs: [String]
  public let status: GalleryInteractionPlanStatus
}

public struct GalleryInteractionViewCoverage: Codable, Equatable, Hashable, Sendable {
  public let viewID, typeName, sourceFile: String
  public let gallery: GalleryKind
  public let requiredInteractivePlanItemCount, passingAllAppearancesPlanItemCount: Int
  public let passingPartialAppearancesPlanItemCount, withPassingEvidencePlanItemCount: Int
  public let failedPlanItemCount, missingPlanItemCount: Int
  public let requiredInteractivePlanItemIDs, passingSpecimenIDs: [String]
  public let passedAppearances: [ParityAppearance]
  public let fullGalleryBehaviorVerified, planVerified: Bool
}

public struct GalleryInteractionCoverageSummary: Codable, Equatable, Hashable, Sendable {
  public let targetPlatform: ParityPlatform
  public let totalInteractiveViews, viewsWithPassingEvidence, totalInteractivePlanItems: Int
  public let passingAllAppearancesPlanItems, passingPartialAppearancesPlanItems, failedPlanItems, missingPlanItems: Int
  public let excludedInteractivePlanItems, totalBatchItems, passingEvidenceCount, missingDiagnosticCount: Int
  public let failedDiagnosticCount, platformMismatchCount, appearanceMismatchCount, unboundDiagnosticCount: Int
}

/// Joins `GalleryCoverageReport` and `GalleryInteractionBatchReport` by exact `(specimenID, appearance)`
/// for one caller-declared target platform. Passing actions never claim `fullGalleryBehaviorVerified`
/// or `planVerified`, and static demos never count as behavioral verification.
public struct GalleryInteractionCoverageReport: Codable, Equatable, Sendable {
  public static let currentSchemaVersion = 1
  public static let coverageScope = "single-specimen-interaction-coverage-only-not-full-gallery-behavior-pixel-or-plan-verification"
  public static let targetPlatformNote = "Target platform is declared by the caller; GalleryInteractionBatchReport does not record runtime host platform."

  public let schemaVersion: Int
  public let verdictScope, targetPlatformNote: String
  public let targetPlatform: ParityPlatform
  public let fullGalleryBehaviorVerified, planVerified, pixelVerified, staticDemoCountsAsBehavior: Bool
  public let summary: GalleryInteractionCoverageSummary
  public let requiredInteractivePlanItemIDs: [String]
  public let byView: [GalleryInteractionViewCoverage]
  public let byPlanItem: [GalleryInteractionPlanItemCoverage]
  public let passingEvidence: [GalleryInteractionEvidence]
  public let missingDiagnostics: [GalleryInteractionMissing]
  public let failedDiagnostics, platformMismatchDiagnostics: [GalleryInteractionDiagnostic]
  public let appearanceMismatchDiagnostics, unboundDiagnostics: [GalleryInteractionDiagnostic]

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = prettyPrinted ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }

  public static func decode(from data: Data) throws -> Self { try JSONDecoder().decode(Self.self, from: data) }
}

public enum GalleryInteractionCoverage {
  public static let supportedTargetPlatforms: [ParityPlatform] = [.windows, .linux, .harmonyPC, .harmonyOS]

  public static func parseTargetPlatform(_ raw: String) throws -> ParityPlatform {
    guard let platform = ParityPlatform(rawValue: raw), supportedTargetPlatforms.contains(platform) else {
      throw GalleryInteractionCoverageError.unsupportedTargetPlatform(raw)
    }
    return platform
  }

  public static func evaluate(coverageURL: URL, targetPlatform: ParityPlatform, batchURL: URL) throws -> GalleryInteractionCoverageReport {
    let covData: Data; do { covData = try Data(contentsOf: coverageURL) } catch { throw GalleryInteractionCoverageError.unreadableFile(role: "coverage", path: coverageURL.path) }
    let batchData: Data; do { batchData = try Data(contentsOf: batchURL) } catch { throw GalleryInteractionCoverageError.unreadableFile(role: "batch", path: batchURL.path) }
    return try evaluate(coverageData: covData, targetPlatform: targetPlatform, batchData: batchData)
  }

  public static func evaluate(coverageData: Data, targetPlatform: ParityPlatform, batchData: Data) throws -> GalleryInteractionCoverageReport {
    let coverage: GalleryCoverageReport; do { coverage = try GalleryCoverageReport.decode(from: coverageData) } catch { throw GalleryInteractionCoverageError.invalidJSON(role: "coverage", detail: "malformed coverage report") }
    let batch: GalleryInteractionBatchReport; do { batch = try GalleryInteractionBatchReport.decode(from: batchData) } catch { throw GalleryInteractionCoverageError.invalidJSON(role: "batch", detail: "malformed interaction batch report") }
    return try evaluate(coverage: coverage, targetPlatform: targetPlatform, batch: batch)
  }

  public static func evaluate(
    coverage: GalleryCoverageReport, targetPlatform: ParityPlatform, batch: GalleryInteractionBatchReport
  ) throws -> GalleryInteractionCoverageReport {
    guard supportedTargetPlatforms.contains(targetPlatform) else { throw GalleryInteractionCoverageError.unsupportedTargetPlatform(targetPlatform.rawValue) }
    let (plansByID, samplesByID, viewsByID) = try validateCoverage(coverage)
    try validateBatch(batch)

    let targetPlans = coverage.byPlanItem.filter { !$0.isExcluded && $0.requiresInteractionVerification && $0.targetPlatforms.contains(targetPlatform) }
    let excludedInteractive = coverage.byPlanItem.filter { $0.isExcluded && $0.requiresInteractionVerification && $0.targetPlatforms.contains(targetPlatform) }.count

    var passing: [GalleryInteractionEvidence] = [], missing: [GalleryInteractionMissing] = []
    var failed: [GalleryInteractionDiagnostic] = [], platformMismatch: [GalleryInteractionDiagnostic] = []
    var appearanceMismatch: [GalleryInteractionDiagnostic] = [], unbound: [GalleryInteractionDiagnostic] = []
    var accByPlan = Dictionary(uniqueKeysWithValues: targetPlans.map { ($0.planID, PlanAcc()) })

    for item in batch.items.sorted(by: { ($0.specimenID, $0.appearance.rawValue) < ($1.specimenID, $1.appearance.rawValue) }) {
      func diag(
        _ reason: GalleryInteractionDiagnosticReason, plans: [String] = [], views: [String] = [],
        targets: [ParityPlatform] = [], req: [ParityAppearance] = [], linked: [ParityAppearance] = []
      ) -> GalleryInteractionDiagnostic {
        GalleryInteractionDiagnostic(
          specimenID: item.specimenID, controlKind: item.controlKind, eventsFile: item.eventsFile,
          appearance: item.appearance, batchStatus: item.status, reason: reason, planIDs: plans, viewIDs: views,
          issueCodes: item.issueCodes, specimenTargetPlatforms: targets, requiredAppearances: req,
          linkedAppearances: linked, mismatchCount: item.mismatchCount)
      }
      guard let sample = samplesByID[item.specimenID] else { unbound.append(diag(.unknownSpecimen)); continue }
      guard !sample.planIDs.isEmpty else { unbound.append(diag(.unlinkedSample)); continue }
      let linkedPlans = sample.planIDs.compactMap { plansByID[$0] }, activePlans = linkedPlans.filter { !$0.isExcluded }
      guard !activePlans.isEmpty else { unbound.append(diag(.excludedPlanOnly, plans: linkedPlans.map(\.planID).sorted())); continue }
      let interactivePlans = activePlans.filter(\.requiresInteractionVerification)
      guard !interactivePlans.isEmpty else { unbound.append(diag(.staticPlanOnly, plans: activePlans.map(\.planID).sorted())); continue }
      let targetMatched = interactivePlans.filter { $0.targetPlatforms.contains(targetPlatform) }
      guard !targetMatched.isEmpty else {
        platformMismatch.append(diag(.targetPlatformMismatch, plans: interactivePlans.map(\.planID).sorted(), targets: orderedPlatforms(Set(interactivePlans.flatMap(\.targetPlatforms)))))
        continue
      }

      var exactPlans: [GalleryPlanItemCoverage] = []
      for plan in targetMatched {
        let linkedApps = orderedAppearances(Set(plan.sampleAppearancesByID[item.specimenID] ?? []))
        let reqApps = orderedAppearances(Set(plan.requiredAppearances))
        if !reqApps.contains(item.appearance) {
          appearanceMismatch.append(diag(.appearanceNotRequiredByPlan, plans: [plan.planID], views: plan.viewID.map { [$0] } ?? [], req: reqApps, linked: linkedApps))
        } else if !linkedApps.contains(item.appearance) {
          appearanceMismatch.append(diag(.appearanceNotLinkedInCoverage, plans: [plan.planID], views: plan.viewID.map { [$0] } ?? [], req: reqApps, linked: linkedApps))
        } else {
          exactPlans.append(plan)
        }
      }
      guard !exactPlans.isEmpty else { continue }

      let planIDs = exactPlans.map(\.planID).sorted(), viewIDs = Set(exactPlans.compactMap(\.viewID)).sorted()
      switch item.status {
      case .passed:
        passing.append(GalleryInteractionEvidence(
          specimenID: item.specimenID, controlKind: item.controlKind, eventsFile: item.eventsFile,
          appearance: item.appearance, enabled: item.enabled, expectedChangeCount: item.expectedChangeCount,
          observedChangeCount: item.observedChangeCount, planIDs: planIDs, viewIDs: viewIDs))
        for plan in exactPlans { accByPlan[plan.planID]?.passed.insert(item.appearance); accByPlan[plan.planID]?.passingSpecimens.insert(item.specimenID) }
      case .failed, .error:
        failed.append(diag(item.status == .failed ? .batchFailed : .batchError, plans: planIDs, views: viewIDs))
        for plan in exactPlans { accByPlan[plan.planID]?.failed.insert(item.appearance) }
      case .missing:
        for plan in exactPlans {
          accByPlan[plan.planID]?.missingBatch.insert(item.appearance)
          let linked = plan.sampleIDs.filter { (plan.sampleAppearancesByID[$0] ?? []).contains(item.appearance) }.sorted()
          missing.append(GalleryInteractionMissing(
            planID: plan.planID, viewID: plan.viewID, specimenID: item.specimenID, eventsFile: item.eventsFile,
            appearance: item.appearance, reason: .missingEventsFile, linkedSpecimenIDs: linked, issueCodes: item.issueCodes))
        }
      }
    }

    var byPlanItem: [GalleryInteractionPlanItemCoverage] = [], itemsByView: [String: [GalleryInteractionPlanItemCoverage]] = [:]
    for plan in targetPlans {
      let acc = accByPlan[plan.planID] ?? PlanAcc(), req = orderedAppearances(Set(plan.requiredAppearances))
      let passedApps = req.filter { acc.passed.contains($0) }, failedApps = req.filter { acc.failed.contains($0) }
      let missingApps = req.filter { !acc.passed.contains($0) && !acc.failed.contains($0) }
      for app in missingApps where !acc.missingBatch.contains(app) {
        let linked = plan.sampleIDs.filter { (plan.sampleAppearancesByID[$0] ?? []).contains(app) }.sorted()
        let reason: GalleryInteractionMissingReason = plan.sampleIDs.isEmpty ? .noLinkedSample : (linked.isEmpty ? .appearanceNotLinkedInCoverage : .missingBatchResult)
        missing.append(GalleryInteractionMissing(
          planID: plan.planID, viewID: plan.viewID, specimenID: linked.count == 1 ? linked[0] : nil, eventsFile: nil,
          appearance: app, reason: reason, linkedSpecimenIDs: linked, issueCodes: []))
      }
      let status: GalleryInteractionPlanStatus = !failedApps.isEmpty ? .failed : (passedApps.isEmpty ? .missing : (missingApps.isEmpty ? .passingAllAppearances : .passingPartialAppearances))
      let row = GalleryInteractionPlanItemCoverage(
        planID: plan.planID, viewName: plan.viewName, sourceFile: plan.sourceFile, gallery: plan.gallery, viewID: plan.viewID,
        requiresInteractionVerification: true, planVerified: false, requiredAppearances: req, passedAppearances: passedApps,
        failedAppearances: failedApps, missingAppearances: missingApps, linkedSpecimenIDs: plan.sampleIDs.sorted(),
        passingSpecimenIDs: acc.passingSpecimens.sorted(), status: status)
      byPlanItem.append(row)
      itemsByView[plan.viewID ?? "\(plan.gallery.rawValue):\(plan.sourceFile):\(plan.viewName)", default: []].append(row)
    }

    let orderedViewIDs = coverage.byView.filter { !$0.isExcluded && itemsByView[$0.viewID] != nil }.map(\.viewID)
      + itemsByView.keys.sorted().filter { viewsByID[$0] == nil || viewsByID[$0]?.isExcluded == true }
    let byView = orderedViewIDs.compactMap { viewID -> GalleryInteractionViewCoverage? in
      guard let items = itemsByView[viewID], let first = items.first else { return nil }
      let v = viewsByID[viewID]
      return GalleryInteractionViewCoverage(
        viewID: viewID, typeName: v?.typeName ?? first.viewName, sourceFile: v?.sourceFile ?? first.sourceFile,
        gallery: v?.gallery ?? first.gallery, requiredInteractivePlanItemCount: items.count,
        passingAllAppearancesPlanItemCount: items.filter { $0.status == .passingAllAppearances }.count,
        passingPartialAppearancesPlanItemCount: items.filter { $0.status == .passingPartialAppearances }.count,
        withPassingEvidencePlanItemCount: items.filter { !$0.passedAppearances.isEmpty }.count,
        failedPlanItemCount: items.filter { $0.status == .failed }.count,
        missingPlanItemCount: items.filter { $0.status == .missing }.count,
        requiredInteractivePlanItemIDs: items.map(\.planID), passingSpecimenIDs: Set(items.flatMap(\.passingSpecimenIDs)).sorted(),
        passedAppearances: orderedAppearances(Set(items.flatMap(\.passedAppearances))), fullGalleryBehaviorVerified: false, planVerified: false)
    }

    missing.sort { ($0.planID, $0.appearance.rawValue, $0.specimenID ?? "", $0.reason.rawValue) < ($1.planID, $1.appearance.rawValue, $1.specimenID ?? "", $1.reason.rawValue) }
    appearanceMismatch.sort { ($0.specimenID, $0.appearance.rawValue, $0.planIDs.first ?? "") < ($1.specimenID, $1.appearance.rawValue, $1.planIDs.first ?? "") }

    let summary = GalleryInteractionCoverageSummary(
      targetPlatform: targetPlatform, totalInteractiveViews: byView.count,
      viewsWithPassingEvidence: byView.filter { $0.withPassingEvidencePlanItemCount > 0 }.count,
      totalInteractivePlanItems: byPlanItem.count,
      passingAllAppearancesPlanItems: byPlanItem.filter { $0.status == .passingAllAppearances }.count,
      passingPartialAppearancesPlanItems: byPlanItem.filter { $0.status == .passingPartialAppearances }.count,
      failedPlanItems: byPlanItem.filter { $0.status == .failed }.count,
      missingPlanItems: byPlanItem.filter { $0.status == .missing }.count,
      excludedInteractivePlanItems: excludedInteractive, totalBatchItems: batch.items.count,
      passingEvidenceCount: passing.count, missingDiagnosticCount: missing.count, failedDiagnosticCount: failed.count,
      platformMismatchCount: platformMismatch.count, appearanceMismatchCount: appearanceMismatch.count, unboundDiagnosticCount: unbound.count)

    return GalleryInteractionCoverageReport(
      schemaVersion: GalleryInteractionCoverageReport.currentSchemaVersion, verdictScope: GalleryInteractionCoverageReport.coverageScope,
      targetPlatformNote: GalleryInteractionCoverageReport.targetPlatformNote, targetPlatform: targetPlatform,
      fullGalleryBehaviorVerified: false, planVerified: false, pixelVerified: false, staticDemoCountsAsBehavior: false,
      summary: summary, requiredInteractivePlanItemIDs: byPlanItem.map(\.planID), byView: byView, byPlanItem: byPlanItem,
      passingEvidence: passing, missingDiagnostics: missing, failedDiagnostics: failed,
      platformMismatchDiagnostics: platformMismatch, appearanceMismatchDiagnostics: appearanceMismatch, unboundDiagnostics: unbound)
  }

  private struct PlanAcc {
    var passed: Set<ParityAppearance> = [], failed: Set<ParityAppearance> = [], missingBatch: Set<ParityAppearance> = []
    var passingSpecimens: Set<String> = []
  }

  private static func validateCoverage(_ coverage: GalleryCoverageReport) throws -> (
    [String: GalleryPlanItemCoverage], [String: GallerySampleAssociation], [String: GalleryViewCoverage]
  ) {
    guard coverage.schemaVersion == 1 else { throw GalleryInteractionCoverageError.unsupportedSchemaVersion(role: "coverage", version: coverage.schemaVersion) }
    guard coverage.verdictScope == GalleryCoverageReport.associationOnlyScope,
      coverage.verificationState == .unverifiedAssociationOnly, !coverage.behaviorVerified, !coverage.pixelVerified
    else { throw GalleryInteractionCoverageError.invalidSchema(role: "coverage", reason: "invalid verdictScope or verification flags") }

    var viewsByID: [String: GalleryViewCoverage] = [:], plansByID: [String: GalleryPlanItemCoverage] = [:], samplesByID: [String: GallerySampleAssociation] = [:]
    for v in coverage.byView {
      guard isTrimmedNonEmpty(v.viewID) else { throw GalleryInteractionCoverageError.invalidSchema(role: "coverage", reason: "blank viewID") }
      guard viewsByID.updateValue(v, forKey: v.viewID) == nil else { throw GalleryInteractionCoverageError.duplicateKey(role: "coverage viewID", key: v.viewID) }
    }
    for p in coverage.byPlanItem {
      guard isTrimmedNonEmpty(p.planID) else { throw GalleryInteractionCoverageError.invalidSchema(role: "coverage", reason: "blank planID") }
      guard plansByID.updateValue(p, forKey: p.planID) == nil else { throw GalleryInteractionCoverageError.duplicateKey(role: "coverage planID", key: p.planID) }
      guard p.requiresInteractionVerification == (p.setupMode == .interactive), p.isExcluded == !p.exclusions.isEmpty,
        !p.requiredAppearances.isEmpty, Set(p.requiredAppearances).count == p.requiredAppearances.count,
        Set(p.targetPlatforms).count == p.targetPlatforms.count, p.targetPlatforms.allSatisfy({ supportedTargetPlatforms.contains($0) }),
        Set(p.sampleIDs).count == p.sampleIDs.count, Set(p.sampleAppearancesByID.keys) == Set(p.sampleIDs)
      else { throw GalleryInteractionCoverageError.invalidSchema(role: "coverage", reason: "inconsistent plan '\(p.planID)'") }
    }
    for s in coverage.samples {
      guard isTrimmedNonEmpty(s.sampleID) else { throw GalleryInteractionCoverageError.invalidSchema(role: "coverage", reason: "blank sampleID") }
      guard samplesByID.updateValue(s, forKey: s.sampleID) == nil else { throw GalleryInteractionCoverageError.duplicateKey(role: "coverage sampleID", key: s.sampleID) }
      guard !s.appearances.isEmpty, Set(s.appearances).count == s.appearances.count,
        Set(s.planIDs).count == s.planIDs.count, s.planIDs.allSatisfy({ plansByID[$0] != nil })
      else { throw GalleryInteractionCoverageError.invalidSchema(role: "coverage", reason: "inconsistent sample '\(s.sampleID)'") }
    }
    return (plansByID, samplesByID, viewsByID)
  }

  private static func validateBatch(_ batch: GalleryInteractionBatchReport) throws {
    guard batch.schemaVersion == GalleryInteractionExpectation.currentSchemaVersion else {
      throw GalleryInteractionCoverageError.unsupportedSchemaVersion(role: "batch", version: batch.schemaVersion)
    }
    guard batch.verdictScope == GalleryInteractionBatchReport.batchScope,
      !batch.fullGalleryBehaviorVerified, !batch.pixelVerified, !batch.planVerified
    else { throw GalleryInteractionCoverageError.invalidSchema(role: "batch", reason: "invalid verdictScope or verification flags") }

    var seen: Set<String> = []
    var passed = 0, failed = 0, missing = 0, errors = 0, mismatches = 0
    for item in batch.items {
      guard isTrimmedNonEmpty(item.specimenID), isTrimmedNonEmpty(item.controlKind), isTrimmedNonEmpty(item.eventsFile) else {
        throw GalleryInteractionCoverageError.invalidSchema(role: "batch", reason: "blank specimenID, controlKind, or eventsFile")
      }
      guard seen.insert("\(item.specimenID)\0\(item.appearance.rawValue)").inserted else {
        throw GalleryInteractionCoverageError.duplicateKey(role: "batch item", key: "\(item.specimenID):\(item.appearance.rawValue)")
      }
      guard item.passed == (item.status == .passed), item.mismatchCount >= 0,
        item.status != .passed || (item.mismatchCount == 0 && item.issueCodes.isEmpty)
      else { throw GalleryInteractionCoverageError.invalidSchema(role: "batch", reason: "contradictory status in '\(item.specimenID)'") }
      switch item.status {
      case .passed: passed += 1
      case .failed: failed += 1
      case .missing: missing += 1
      case .error: errors += 1
      }
      mismatches += item.mismatchCount
    }
    let s = batch.summary
    guard s.totalExpectations == batch.items.count, s.passedCount == passed, s.failedCount == failed,
      s.missingCount == missing, s.errorCount == errors, s.totalMismatchCount == mismatches,
      batch.items.isEmpty || batch.passed == (passed == batch.items.count)
    else { throw GalleryInteractionCoverageError.invalidSchema(role: "batch", reason: "summary contradicts items") }
  }

  private static func isTrimmedNonEmpty(_ v: String) -> Bool { !v.isEmpty && v.trimmingCharacters(in: .whitespacesAndNewlines) == v }
  private static func orderedAppearances(_ set: Set<ParityAppearance>) -> [ParityAppearance] { ParityAppearance.allCases.filter { set.contains($0) } }
  private static func orderedPlatforms(_ set: Set<ParityPlatform>) -> [ParityPlatform] { ParityPlatform.allCases.filter { set.contains($0) } }
}
