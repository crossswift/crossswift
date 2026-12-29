import Foundation
import UIParity
import XCTest

final class GalleryInteractionCoverageTests: XCTestCase {
  private struct RawItem: Encodable {
    let specimenID, controlKind, eventsFile: String
    let appearance: ParityAppearance
    let enabled, passed: Bool
    let status: GalleryInteractionBatchItemStatus
    let expectedEventCount, observedEventCount, expectedChangeCount, observedChangeCount, mismatchCount: Int
    let issueCodes: [String]
  }
  private struct RawSummary: Encodable { let totalExpectations, passedCount, failedCount, missingCount, errorCount, totalMismatchCount: Int }
  private struct RawBatch: Encodable {
    let schemaVersion: Int; let verdictScope: String
    let fullGalleryBehaviorVerified, pixelVerified, planVerified, passed: Bool
    let summary: RawSummary; let items: [RawItem]
  }

  private func cell(_ id: String, row: Int, col: Int, platform: String = "desktop", kind: String = "button", planIDs: [String]? = nil) -> GalleryCellManifest {
    GalleryCellManifest(
      id: id, row: row, column: col, xPt: Double(col) * 152, yPt: Double(row) * 84, widthPt: 152, heightPt: 84,
      platform: platform, category: "buttons", controlKind: kind, style: "bordered", variant: "bordered",
      state: "enabled", title: "Sample", summary: id, controlSize: "regular", planIDs: planIDs)
  }

  private func page(_ templateID: String, _ platform: String, _ appearance: String, _ cells: [GalleryCellManifest]) -> GalleryPageManifest {
    let cols = (cells.map(\.column).max() ?? 0) + 1, rows = (cells.map(\.row).max() ?? 0) + 1
    return GalleryPageManifest(
      schemaVersion: 1, pageID: "\(templateID)-\(appearance)", templateID: templateID, title: templateID,
      platform: platform, category: "buttons", appearance: appearance, backgroundHex: appearance == "dark" ? "#000000" : "#FFFFFF",
      canvasWidthPt: Double(cols) * 152, canvasHeightPt: Double(rows) * 84, columns: cols, rows: rows,
      cellWidthPt: 152, cellHeightPt: 84, displayScale: 2, cells: cells)
  }

  private func batchItem(
    _ id: String, _ app: ParityAppearance = .light, kind: String = "button", status: GalleryInteractionBatchItemStatus = .passed,
    mismatches: Int? = nil, issues: [String]? = nil
  ) -> RawItem {
    let ok = status == .passed
    let fallback: [String] = ok ? [] : (status == .missing ? ["missing-events-file"] : (status == .error ? ["invalid-events-json"] : ["change-status-mismatch"]))
    return RawItem(
      specimenID: id, controlKind: kind, eventsFile: GalleryInteractionBatch.eventsFileName(specimenID: id, appearance: app),
      appearance: app, enabled: true, passed: ok, status: status, expectedEventCount: 3, observedEventCount: ok ? 3 : 0,
      expectedChangeCount: 1, observedChangeCount: ok ? 1 : 0, mismatchCount: mismatches ?? (status == .failed ? 1 : 0),
      issueCodes: issues ?? fallback)
  }

  private func batchJSON(_ items: [RawItem], version: Int = 1, fullVerified: Bool = false, passed: Bool? = nil) throws -> Data {
    let p = items.filter { $0.status == .passed }.count
    let s = RawSummary(
      totalExpectations: items.count, passedCount: p, failedCount: items.filter { $0.status == .failed }.count,
      missingCount: items.filter { $0.status == .missing }.count, errorCount: items.filter { $0.status == .error }.count,
      totalMismatchCount: items.reduce(0) { $0 + $1.mismatchCount })
    return try JSONEncoder().encode(RawBatch(
      schemaVersion: version, verdictScope: GalleryInteractionBatchReport.batchScope, fullGalleryBehaviorVerified: fullVerified,
      pixelVerified: false, planVerified: false, passed: passed ?? (p == items.count), summary: s, items: items))
  }

  private func richCoverage() throws -> GalleryCoverageReport {
    try GalleryCoverage.evaluate(manifests: [
      page("desktop-buttons", "desktop", "light", [
        cell("desktop.buttons.tap", row: 0, col: 0, planIDs: ["desktop/buttons/standard-styles/tap-action"]),
        cell("desktop.buttons.hover", row: 0, col: 1, planIDs: ["desktop/buttons/save-button/hover-tooltip"]),
        cell("desktop.buttons.static", row: 1, col: 0, planIDs: ["desktop/buttons/standard-styles/default"]),
        cell("desktop.buttons.unlinked", row: 1, col: 1, planIDs: nil),
        cell("desktop.toggles.checkbox", row: 2, col: 0, kind: "toggle", planIDs: ["desktop/toggles/checkbox/toggle-on"]),
      ]),
      page("desktop-buttons", "desktop", "dark", [
        cell("desktop.buttons.tap", row: 0, col: 0, planIDs: ["desktop/buttons/standard-styles/tap-action"]),
        cell("desktop.buttons.static", row: 1, col: 0, planIDs: ["desktop/buttons/standard-styles/default"]),
        cell("desktop.root.darkmode", row: 1, col: 1, kind: "toggle", planIDs: ["desktop/root/shell/dark-mode-toggle"]),
        cell("desktop.toggles.checkbox", row: 2, col: 0, kind: "toggle", planIDs: ["desktop/toggles/checkbox/toggle-on"]),
      ]),
      page("mobile-buttons", "mobile", "light", [
        cell("mobile.buttons.loading", row: 0, col: 0, platform: "mobile", planIDs: ["mobile/catalog/buttons/inspector/loading"]),
        cell("mobile.glass.joined", row: 0, col: 1, platform: "mobile", planIDs: ["mobile/catalog/liquid-glass/showcase/joined"]),
      ]),
      page("mobile-buttons", "mobile", "dark", [
        cell("mobile.buttons.loading", row: 0, col: 0, platform: "mobile", planIDs: ["mobile/catalog/buttons/inspector/loading"]),
      ]),
    ])
  }

  func testCorrelationBySpecimenAppearanceViewSummaryAndDiagnosticBuckets() throws {
    let coverage = try richCoverage()
    let batch = try GalleryInteractionBatchReport.decode(from: try batchJSON([
      batchItem("desktop.buttons.tap", .light), batchItem("desktop.buttons.tap", .dark),
      batchItem("desktop.buttons.hover", .light), batchItem("desktop.buttons.hover", .dark),
      batchItem("desktop.root.darkmode", .light, kind: "toggle"),
      batchItem("desktop.toggles.checkbox", .light, kind: "toggle", status: .failed),
      batchItem("desktop.toggles.checkbox", .dark, kind: "toggle", status: .missing),
      batchItem("mobile.buttons.loading", .light), batchItem("desktop.buttons.static", .light),
      batchItem("mobile.glass.joined", .light), batchItem("desktop.buttons.unlinked", .light),
      batchItem("desktop.unknown.ghost", .light),
    ]))

    let report = try GalleryInteractionCoverage.evaluate(coverage: coverage, targetPlatform: .windows, batch: batch)
    XCTAssertFalse(report.fullGalleryBehaviorVerified || report.planVerified || report.pixelVerified || report.staticDemoCountsAsBehavior)
    XCTAssertEqual(report.targetPlatformNote, GalleryInteractionCoverageReport.targetPlatformNote)

    let expectedIDs = GalleryInventory.standard.specs
      .filter { $0.exclusions.isEmpty && $0.setupMode == .interactive && $0.targetPlatforms.contains(.windows) }.map(\.id)
    XCTAssertEqual(report.requiredInteractivePlanItemIDs, expectedIDs)
    XCTAssertEqual(report.byView.reduce(0) { $0 + $1.requiredInteractivePlanItemCount }, expectedIDs.count)

    let plans = Dictionary(uniqueKeysWithValues: report.byPlanItem.map { ($0.planID, $0) })
    XCTAssertEqual(plans["desktop/buttons/standard-styles/tap-action"]?.status, .passingAllAppearances)
    XCTAssertEqual(plans["desktop/buttons/standard-styles/tap-action"]?.planVerified, false)
    XCTAssertEqual(plans["desktop/buttons/save-button/hover-tooltip"]?.status, .passingPartialAppearances)
    XCTAssertEqual(plans["desktop/toggles/checkbox/toggle-on"]?.status, .failed)
    XCTAssertEqual(plans["desktop/root/shell/dark-mode-toggle"]?.status, .missing)

    XCTAssertEqual(report.passingEvidence.map { "\($0.specimenID):\($0.appearance.rawValue)" }, ["desktop.buttons.hover:light", "desktop.buttons.tap:dark", "desktop.buttons.tap:light"])
    XCTAssertEqual(report.failedDiagnostics.map(\.reason), [.batchFailed])
    XCTAssertEqual(report.platformMismatchDiagnostics.map(\.specimenID), ["mobile.buttons.loading"])
    XCTAssertEqual(report.platformMismatchDiagnostics[0].specimenTargetPlatforms, [.linux, .harmonyOS])
    XCTAssertEqual(Set(report.appearanceMismatchDiagnostics.map(\.reason)), [.appearanceNotLinkedInCoverage, .appearanceNotRequiredByPlan])
    XCTAssertEqual(Set(report.unboundDiagnostics.map(\.reason)), [.staticPlanOnly, .excludedPlanOnly, .unlinkedSample, .unknownSpecimen])
    XCTAssertEqual(Set(report.missingDiagnostics.map(\.reason)), [.missingEventsFile, .missingBatchResult, .appearanceNotLinkedInCoverage, .noLinkedSample])

    let buttonsView = try XCTUnwrap(report.byView.first { $0.viewID == "desktop/view/buttons" })
    XCTAssertEqual(buttonsView.requiredInteractivePlanItemCount, 5)
    XCTAssertEqual(buttonsView.passingAllAppearancesPlanItemCount, 1)
    XCTAssertEqual(buttonsView.passingPartialAppearancesPlanItemCount, 1)
    XCTAssertEqual(buttonsView.missingPlanItemCount, 3)
    XCTAssertFalse(buttonsView.fullGalleryBehaviorVerified || buttonsView.planVerified)
  }

  func testTargetFilteringStaticDemoIsolationAndNonOverclaiming() throws {
    let coverage = try richCoverage()
    let batch = try GalleryInteractionBatchReport.decode(from: try batchJSON([
      batchItem("desktop.buttons.tap", .light), batchItem("mobile.buttons.loading", .light),
      batchItem("mobile.buttons.loading", .dark, status: .error),
    ]))

    let linux = try GalleryInteractionCoverage.evaluate(coverage: coverage, targetPlatform: .linux, batch: batch)
    XCTAssertEqual(linux.platformMismatchDiagnostics, [])
    XCTAssertEqual(linux.failedDiagnostics.map(\.reason), [.batchError])
    XCTAssertEqual(linux.byPlanItem.first { $0.planID == "mobile/catalog/buttons/inspector/loading" }?.status, .failed)
    XCTAssertEqual(linux.summary.excludedInteractivePlanItems, 2)

    let harmonyPC = try GalleryInteractionCoverage.evaluate(coverage: coverage, targetPlatform: .harmonyPC, batch: batch)
    XCTAssertTrue(harmonyPC.byPlanItem.allSatisfy { $0.gallery == .desktop })
    XCTAssertEqual(harmonyPC.platformMismatchDiagnostics.count, 2)

    let harmonyOS = try GalleryInteractionCoverage.evaluate(coverage: coverage, targetPlatform: .harmonyOS, batch: batch)
    XCTAssertTrue(harmonyOS.byPlanItem.allSatisfy { $0.gallery == .mobile })
    XCTAssertEqual(harmonyOS.platformMismatchDiagnostics.map(\.specimenID), ["desktop.buttons.tap"])

    let filtered = GalleryInventory.standard.filtered(matching: GalleryQuery(gallery: .desktop, viewName: "ButtonsGalleryView"))
    let mini = GalleryInventory(
      desktopItemIDs: ["buttons"], mobileComponentIDs: [], views: filtered.views,
      specs: [try XCTUnwrap(filtered.spec(id: "desktop/buttons/standard-styles/default")), try XCTUnwrap(filtered.spec(id: "desktop/buttons/standard-styles/tap-action"))])
    let miniCov = try GalleryCoverage.evaluate(manifests: [
      page("desktop-buttons", "desktop", "light", [cell("s.static", row: 0, col: 0, planIDs: [mini.specs[0].id]), cell("s.tap", row: 0, col: 1, planIDs: [mini.specs[1].id])]),
      page("desktop-buttons", "desktop", "dark", [cell("s.static", row: 0, col: 0, planIDs: [mini.specs[0].id]), cell("s.tap", row: 0, col: 1, planIDs: [mini.specs[1].id])]),
    ], inventory: mini)
    let staticOnly = try GalleryInteractionCoverage.evaluate(
      coverage: miniCov, targetPlatform: .windows,
      batch: try GalleryInteractionBatchReport.decode(from: try batchJSON([batchItem("s.static", .light), batchItem("s.static", .dark)])))
    XCTAssertEqual(staticOnly.passingEvidence, []); XCTAssertEqual(staticOnly.summary.missingPlanItems, 1)

    let allPass = try GalleryInteractionCoverage.evaluate(
      coverage: miniCov, targetPlatform: .windows,
      batch: try GalleryInteractionBatchReport.decode(from: try batchJSON([batchItem("s.tap", .light), batchItem("s.tap", .dark)])))
    XCTAssertEqual(allPass.summary.passingAllAppearancesPlanItems, 1)
    XCTAssertFalse(allPass.fullGalleryBehaviorVerified || allPass.planVerified || allPass.byPlanItem[0].planVerified)
  }

  func testURLRoundTripPartialCoverageAndStrictRejections() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uiparity-icov-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let cov = try richCoverage(), covData = try cov.jsonData()
    let covURL = dir.appendingPathComponent("coverage.json"), batchURL = dir.appendingPathComponent("batch.json")
    try covData.write(to: covURL); try batchJSON([], passed: false).write(to: batchURL)

    let zero = try GalleryInteractionCoverage.evaluate(coverageURL: covURL, targetPlatform: .windows, batchURL: batchURL)
    XCTAssertEqual(zero.summary.missingPlanItems, zero.summary.totalInteractivePlanItems)
    XCTAssertEqual(try GalleryInteractionCoverageReport.decode(from: try zero.jsonData()), zero)

    for bad in ["macOS27", "iOS27", "Android", "windows", ""] {
      XCTAssertThrowsError(try GalleryInteractionCoverage.parseTargetPlatform(bad)) { XCTAssertEqual($0 as? GalleryInteractionCoverageError, .unsupportedTargetPlatform(bad)) }
    }
    let emptyBatch = try GalleryInteractionBatchReport.decode(from: try batchJSON([]))
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverage: cov, targetPlatform: .macOS27, batch: emptyBatch)) {
      XCTAssertEqual($0 as? GalleryInteractionCoverageError, .unsupportedTargetPlatform("macOS27"))
    }
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverageURL: dir.appendingPathComponent("missing.json"), targetPlatform: .linux, batchURL: batchURL)) {
      guard case GalleryInteractionCoverageError.unreadableFile = $0 else { return XCTFail("\($0)") }
    }
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverageData: Data("{".utf8), targetPlatform: .linux, batchData: try batchJSON([]))) {
      guard case GalleryInteractionCoverageError.invalidJSON = $0 else { return XCTFail("\($0)") }
    }
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverageData: covData, targetPlatform: .linux, batchData: try batchJSON([], version: 2))) {
      XCTAssertEqual($0 as? GalleryInteractionCoverageError, .unsupportedSchemaVersion(role: "batch", version: 2))
    }
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverageData: covData, targetPlatform: .linux, batchData: try batchJSON([], fullVerified: true))) {
      guard case GalleryInteractionCoverageError.invalidSchema(role: "batch", _) = $0 else { return XCTFail("\($0)") }
    }
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverageData: covData, targetPlatform: .linux, batchData: try batchJSON([batchItem("a", .light, mismatches: 1, issues: [])]))) {
      guard case GalleryInteractionCoverageError.invalidSchema(role: "batch", _) = $0 else { return XCTFail("\($0)") }
    }
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverageData: covData, targetPlatform: .linux, batchData: try batchJSON([batchItem("a", .light), batchItem("a", .light)]))) {
      XCTAssertEqual($0 as? GalleryInteractionCoverageError, .duplicateKey(role: "batch item", key: "a:light"))
    }

    var covObj = try XCTUnwrap(JSONSerialization.jsonObject(with: covData) as? [String: Any])
    covObj["schemaVersion"] = 9
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverageData: try JSONSerialization.data(withJSONObject: covObj), targetPlatform: .linux, batchData: try batchJSON([]))) {
      XCTAssertEqual($0 as? GalleryInteractionCoverageError, .unsupportedSchemaVersion(role: "coverage", version: 9))
    }
    let dupPlanCov = GalleryCoverageReport(
      summary: cov.summary, pages: cov.pages, samples: cov.samples, unlinkedSampleIDs: cov.unlinkedSampleIDs,
      byTargetPlatform: cov.byTargetPlatform, byView: cov.byView, byPlanItem: cov.byPlanItem + [cov.byPlanItem[0]],
      unlinkedPlanItemIDs: cov.unlinkedPlanItemIDs, partialAppearancePlanItemIDs: cov.partialAppearancePlanItemIDs,
      interactiveVerificationPlanItemIDs: cov.interactiveVerificationPlanItemIDs, excludedPlanItemIDs: cov.excludedPlanItemIDs, excludedItems: cov.excludedItems)
    XCTAssertThrowsError(try GalleryInteractionCoverage.evaluate(coverage: dupPlanCov, targetPlatform: .linux, batch: emptyBatch)) {
      XCTAssertEqual($0 as? GalleryInteractionCoverageError, .duplicateKey(role: "coverage planID", key: cov.byPlanItem[0].planID))
    }
  }
}
