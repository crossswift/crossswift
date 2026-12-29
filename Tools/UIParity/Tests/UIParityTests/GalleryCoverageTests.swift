import Foundation
import UIParity
import XCTest

final class GalleryCoverageTests: XCTestCase {
  // MARK: - Helpers

  private func makeCell(
    id: String,
    row: Int = 0,
    column: Int = 0,
    platform: String = "desktop",
    category: String = "buttons",
    controlKind: String = "button",
    style: String = "bordered",
    variant: String = "bordered",
    state: String = "enabled",
    title: String = "Action",
    planIDs: [String]? = nil
  ) -> GalleryCellManifest {
    GalleryCellManifest(
      id: id,
      row: row,
      column: column,
      xPt: Double(column) * 152,
      yPt: Double(row) * 84,
      widthPt: 152,
      heightPt: 84,
      platform: platform,
      category: category,
      controlKind: controlKind,
      style: style,
      variant: variant,
      state: state,
      title: title,
      summary: "Synthetic sample \(id)",
      controlSize: "regular",
      planIDs: planIDs
    )
  }

  private func makeManifest(
    pageID: String? = nil,
    templateID: String = "desktop-buttons",
    title: String? = nil,
    platform: String = "desktop",
    category: String = "buttons",
    appearance: String = "light",
    backgroundHex: String? = nil,
    columns: Int = 2,
    rows: Int = 2,
    displayScale: Double? = 2,
    cells: [GalleryCellManifest]
  ) -> GalleryPageManifest {
    let resolvedBG = backgroundHex ?? (appearance == "dark" ? "#000000" : "#FFFFFF")
    let resolvedPageID = pageID ?? "\(templateID)-\(appearance)"
    let resolvedTitle = title ?? "\(templateID) · \(appearance)"
    return GalleryPageManifest(
      schemaVersion: 1,
      pageID: resolvedPageID,
      templateID: templateID,
      title: resolvedTitle,
      platform: platform,
      category: category,
      appearance: appearance,
      backgroundHex: resolvedBG,
      canvasWidthPt: Double(columns) * 152,
      canvasHeightPt: Double(rows) * 84,
      columns: columns,
      rows: rows,
      cellWidthPt: 152,
      cellHeightPt: 84,
      displayScale: displayScale,
      cells: cells
    )
  }

  // MARK: - Standard Plan

  func testStandardPlanMatchesInventoryExclusionsAndPlatformMatrix() throws {
    let plan = GalleryPlan.standard
    let inventory = GalleryInventory.standard

    XCTAssertEqual(plan.schemaVersion, 1)
    XCTAssertEqual(plan.planScope, GalleryPlan.declarativePlanScope)
    XCTAssertEqual(plan.desktopItemIDs, inventory.desktopItemIDs)
    XCTAssertEqual(plan.mobileComponentIDs, inventory.mobileComponentIDs)
    XCTAssertEqual(plan.views, inventory.views)
    XCTAssertEqual(plan.specs, inventory.specs)
    XCTAssertEqual(plan.exclusions, [.mobileLiquidGlass])

    XCTAssertEqual(plan.summary.totalViews, 44)
    XCTAssertEqual(plan.summary.activeViews, 43)
    XCTAssertEqual(plan.summary.excludedViews, 1)
    XCTAssertEqual(plan.summary.desktopViews, 29)
    XCTAssertEqual(plan.summary.mobileViews, 15)
    XCTAssertEqual(plan.summary.totalPlanItems, inventory.specs.count)
    XCTAssertEqual(plan.summary.excludedPlanItems, 5)
    XCTAssertEqual(
      plan.summary.activePlanItems + plan.summary.excludedPlanItems,
      plan.summary.totalPlanItems
    )
    XCTAssertEqual(
      plan.summary.initialOnlyPlanItems + plan.summary.interactivePlanItems,
      plan.summary.activePlanItems
    )
    XCTAssertEqual(plan.excludedPlanItemIDs.count, 5)
    XCTAssertEqual(plan.interactivePlanItemIDs.count, plan.summary.interactivePlanItems)

    // Exact Apple reference -> CrossSwiftUI target platform matrix without Android.
    XCTAssertEqual(
      plan.platformMatrix,
      [
        GalleryPlatformMatrix(
          gallery: .desktop,
          referencePlatform: .macOS27,
          targetPlatforms: [.windows, .linux, .harmonyPC]
        ),
        GalleryPlatformMatrix(
          gallery: .mobile,
          referencePlatform: .iOS27,
          targetPlatforms: [.linux, .harmonyOS]
        ),
      ]
    )

    let targetsByPlatform = Dictionary(
      uniqueKeysWithValues: plan.byTargetPlatform.map { ($0.targetPlatform, $0) })
    XCTAssertEqual(
      Set(targetsByPlatform.keys),
      Set([.windows, .linux, .harmonyPC, .harmonyOS])
    )
    XCTAssertEqual(targetsByPlatform[.windows]?.galleries, [.desktop])
    XCTAssertEqual(targetsByPlatform[.windows]?.excludedPlanItemCount, 0)
    XCTAssertEqual(targetsByPlatform[.harmonyPC]?.galleries, [.desktop])
    XCTAssertEqual(targetsByPlatform[.harmonyPC]?.excludedPlanItemCount, 0)
    XCTAssertEqual(targetsByPlatform[.harmonyOS]?.galleries, [.mobile])
    XCTAssertEqual(targetsByPlatform[.harmonyOS]?.excludedPlanItemCount, 5)
    XCTAssertEqual(targetsByPlatform[.linux]?.galleries, [.desktop, .mobile])
    XCTAssertEqual(targetsByPlatform[.linux]?.totalPlanItemCount, inventory.specs.count)
    XCTAssertEqual(targetsByPlatform[.linux]?.excludedPlanItemCount, 5)

    // Deterministic JSON round-trip and backward compatibility with GalleryInventory.decode.
    let dataA = try plan.jsonData(prettyPrinted: true)
    let dataB = try plan.jsonData(prettyPrinted: true)
    XCTAssertEqual(dataA, dataB)
    XCTAssertEqual(try GalleryPlan.decode(from: dataA), plan)
    XCTAssertEqual(try GalleryInventory.decode(from: dataA), inventory)

    let jsonText = try XCTUnwrap(String(data: dataA, encoding: .utf8))
    XCTAssertFalse(jsonText.localizedCaseInsensitiveContains("android"))
    XCTAssertFalse(jsonText.contains("\"passed\""))
    XCTAssertTrue(jsonText.contains("\"declarative-parity-plan-not-verification-result\""))
  }

  // MARK: - Legacy & Explicit planIDs Manifest Compatibility

  func testLegacyManifestWithoutPlanIDsAndExplicitPlanIDsPreservation() throws {
    let legacyJSON = """
      {
        "appearance" : "light",
        "backgroundHex" : "#FFFFFF",
        "canvasHeightPt" : 84,
        "canvasWidthPt" : 152,
        "category" : "buttons",
        "cellHeightPt" : 84,
        "cellWidthPt" : 152,
        "cells" : [
          {
            "category" : "buttons",
            "column" : 0,
            "controlKind" : "button",
            "controlSize" : "regular",
            "heightPt" : 84,
            "id" : "desktop.buttons.legacy.default",
            "isEnabled" : true,
            "platform" : "desktop",
            "row" : 0,
            "state" : "enabled",
            "style" : "automatic",
            "summary" : "Legacy manifest cell without planIDs",
            "title" : "Action",
            "variant" : "default",
            "widthPt" : 152,
            "xPt" : 0,
            "yPt" : 0
          }
        ],
        "columns" : 1,
        "displayScale" : 2,
        "pageID" : "desktop-buttons-light",
        "platform" : "desktop",
        "rows" : 1,
        "schemaVersion" : 1,
        "templateID" : "desktop-buttons",
        "title" : "Desktop Buttons · Light"
      }
      """

    let legacyManifest = try GalleryPageManifest.decode(from: Data(legacyJSON.utf8))
    XCTAssertNil(legacyManifest.cells[0].planIDs)

    let legacyReport = try GalleryCoverage.evaluate(manifests: [legacyManifest])
    XCTAssertEqual(legacyReport.summary.uniqueSampleCount, 1)
    XCTAssertEqual(legacyReport.summary.linkedSampleCount, 0)
    XCTAssertEqual(legacyReport.summary.unlinkedSampleCount, 1)
    XCTAssertEqual(legacyReport.unlinkedSampleIDs, ["desktop.buttons.legacy.default"])
    XCTAssertEqual(legacyReport.summary.linkedPlanItems, 0)
    XCTAssertEqual(legacyReport.summary.unlinkedPlanItems, legacyReport.summary.activePlanItems)

    // Explicit planIDs exported in manifest JSON must be decoded and preserved without loss.
    let explicitJSON = """
      {
        "appearance" : "light",
        "backgroundHex" : "#FFFFFF",
        "canvasHeightPt" : 84,
        "canvasWidthPt" : 152,
        "category" : "buttons",
        "cellHeightPt" : 84,
        "cellWidthPt" : 152,
        "cells" : [
          {
            "category" : "buttons",
            "column" : 0,
            "controlKind" : "button",
            "controlSize" : "regular",
            "heightPt" : 84,
            "id" : "desktop.buttons.default.enabled",
            "isEnabled" : true,
            "planIDs" : [
              "desktop/buttons/standard-styles/default"
            ],
            "platform" : "desktop",
            "row" : 0,
            "state" : "enabled",
            "style" : "automatic",
            "summary" : "Button cell with explicit planIDs",
            "title" : "Action",
            "variant" : "default",
            "widthPt" : 152,
            "xPt" : 0,
            "yPt" : 0
          }
        ],
        "columns" : 1,
        "displayScale" : 2,
        "pageID" : "desktop-buttons-light",
        "platform" : "desktop",
        "rows" : 1,
        "schemaVersion" : 1,
        "templateID" : "desktop-buttons",
        "title" : "Desktop Buttons · Light"
      }
      """

    let explicitManifest = try GalleryPageManifest.decode(from: Data(explicitJSON.utf8))
    XCTAssertEqual(explicitManifest.cells[0].planIDs, ["desktop/buttons/standard-styles/default"])

    // Re-encoding manifest must not drop planIDs.
    let reencoded = try JSONEncoder().encode(explicitManifest)
    let redecoded = try GalleryPageManifest.decode(from: reencoded)
    XCTAssertEqual(redecoded.cells[0].planIDs, ["desktop/buttons/standard-styles/default"])

    // Source-compatible init without planIDs defaults to nil.
    let sourceInitCell = GalleryCellManifest(
      id: "compat.cell",
      row: 0,
      column: 0,
      xPt: 0,
      yPt: 0,
      widthPt: 152,
      heightPt: 84,
      platform: "desktop",
      category: "buttons",
      controlKind: "button",
      style: "bordered",
      variant: "bordered",
      state: "enabled",
      title: "Compat",
      summary: "Compat cell",
      controlSize: "regular"
    )
    XCTAssertNil(sourceInitCell.planIDs)
  }

  // MARK: - Same-ID Light/Dark Deduplication & Association vs Verification

  func testSameIDLightDarkDeduplicationAndDuplicateInputHandling() throws {
    let lightPage = makeManifest(
      templateID: "desktop-buttons",
      platform: "desktop",
      category: "buttons",
      appearance: "light",
      cells: [
        makeCell(
          id: "desktop.buttons.default.enabled",
          row: 0,
          column: 0,
          planIDs: ["desktop/buttons/standard-styles/default"]
        ),
        makeCell(
          id: "desktop.buttons.lightOnly",
          row: 0,
          column: 1,
          planIDs: ["desktop/toggles/all-styles/default"]
        ),
      ]
    )
    let darkPage = makeManifest(
      templateID: "desktop-buttons",
      platform: "desktop",
      category: "buttons",
      appearance: "dark",
      cells: [
        makeCell(
          id: "desktop.buttons.default.enabled",
          row: 0,
          column: 0,
          planIDs: ["desktop/buttons/standard-styles/default"]
        ),
      ]
    )

    // Pass lightPage twice to verify idempotent deduplication of identical duplicate manifests.
    let report = try GalleryCoverage.evaluate(manifests: [lightPage, darkPage, lightPage])

    XCTAssertEqual(report.verdictScope, GalleryCoverageReport.associationOnlyScope)
    XCTAssertEqual(report.verificationState, .unverifiedAssociationOnly)
    XCTAssertFalse(report.behaviorVerified)
    XCTAssertFalse(report.pixelVerified)
    XCTAssertEqual(report.summary.inputManifestCount, 3)
    XCTAssertEqual(report.summary.uniquePageCount, 2)
    XCTAssertEqual(report.summary.duplicateInputManifestCount, 1)
    XCTAssertEqual(report.summary.uniqueSampleCount, 2)
    XCTAssertEqual(report.summary.linkedSampleCount, 2)
    XCTAssertEqual(report.summary.unlinkedSampleCount, 0)
    XCTAssertEqual(report.summary.linkedPlanItems, 2)
    XCTAssertEqual(report.summary.linkedAllAppearancesPlanItems, 1)
    XCTAssertEqual(report.summary.linkedPartialAppearancesPlanItems, 1)
    XCTAssertEqual(report.summary.behaviorVerifiedPlanItems, 0)
    XCTAssertEqual(report.summary.pixelVerifiedPlanItems, 0)

    let samplesByID = Dictionary(uniqueKeysWithValues: report.samples.map { ($0.sampleID, $0) })
    XCTAssertEqual(
      samplesByID["desktop.buttons.default.enabled"]?.appearances,
      [.light, .dark]
    )
    XCTAssertEqual(
      samplesByID["desktop.buttons.default.enabled"]?.pageIDs,
      ["desktop-buttons-dark", "desktop-buttons-light"]
    )
    XCTAssertEqual(samplesByID["desktop.buttons.lightOnly"]?.appearances, [.light])

    let itemsByID = Dictionary(uniqueKeysWithValues: report.byPlanItem.map { ($0.planID, $0) })
    let buttonsDefault = try XCTUnwrap(itemsByID["desktop/buttons/standard-styles/default"])
    XCTAssertEqual(buttonsDefault.sampleIDs, ["desktop.buttons.default.enabled"])
    XCTAssertEqual(buttonsDefault.linkedAppearances, [.light, .dark])
    XCTAssertEqual(buttonsDefault.missingAppearances, [])
    XCTAssertTrue(buttonsDefault.hasLinkedSamples)
    XCTAssertTrue(buttonsDefault.hasAllRequiredAppearances)
    XCTAssertEqual(buttonsDefault.associationStatus, .linkedAllAppearances)
    XCTAssertEqual(buttonsDefault.verificationState, .unverifiedAssociationOnly)
    XCTAssertFalse(buttonsDefault.behaviorVerified)
    XCTAssertFalse(buttonsDefault.pixelVerified)

    let togglesDefault = try XCTUnwrap(itemsByID["desktop/toggles/all-styles/default"])
    XCTAssertEqual(togglesDefault.sampleIDs, ["desktop.buttons.lightOnly"])
    XCTAssertEqual(togglesDefault.linkedAppearances, [.light])
    XCTAssertEqual(togglesDefault.missingAppearances, [.dark])
    XCTAssertFalse(togglesDefault.hasAllRequiredAppearances)
    XCTAssertEqual(togglesDefault.associationStatus, .linkedPartialAppearances)
    XCTAssertEqual(report.partialAppearancePlanItemIDs, ["desktop/toggles/all-styles/default"])
    XCTAssertFalse(report.unlinkedPlanItemIDs.contains("desktop/buttons/standard-styles/default"))
    XCTAssertFalse(report.unlinkedPlanItemIDs.contains("desktop/toggles/all-styles/default"))

    // Per-view aggregation.
    let viewsByID = Dictionary(uniqueKeysWithValues: report.byView.map { ($0.viewID, $0) })
    let buttonsView = try XCTUnwrap(viewsByID["desktop/view/buttons"])
    XCTAssertEqual(buttonsView.sampleIDs, ["desktop.buttons.default.enabled"])
    XCTAssertEqual(buttonsView.appearances, [.light, .dark])
    XCTAssertEqual(buttonsView.linkedPlanItemCount, 1)
    XCTAssertFalse(buttonsView.behaviorVerified)
    XCTAssertFalse(buttonsView.pixelVerified)

    // Per-target-platform aggregation: Desktop samples count on Windows, Linux, HarmonyOS PC, not HarmonyOS.
    let platformsByID = Dictionary(
      uniqueKeysWithValues: report.byTargetPlatform.map { ($0.targetPlatform, $0) })
    for desktopTarget: ParityPlatform in [.windows, .linux, .harmonyPC] {
      let target = try XCTUnwrap(platformsByID[desktopTarget])
      XCTAssertEqual(
        target.sampleIDs,
        ["desktop.buttons.default.enabled", "desktop.buttons.lightOnly"]
      )
      XCTAssertEqual(target.appearances, [.light, .dark])
      XCTAssertEqual(
        target.sampleAppearancesByID["desktop.buttons.default.enabled"],
        [.light, .dark]
      )
      XCTAssertEqual(target.sampleAppearancesByID["desktop.buttons.lightOnly"], [.light])
      XCTAssertEqual(target.linkedPlanItemCount, 2)
      XCTAssertFalse(target.behaviorVerified)
      XCTAssertFalse(target.pixelVerified)
    }
    let harmonyMobile = try XCTUnwrap(platformsByID[.harmonyOS])
    XCTAssertEqual(harmonyMobile.sampleIDs, [])
    XCTAssertEqual(harmonyMobile.appearances, [])
    XCTAssertEqual(harmonyMobile.linkedPlanItemCount, 0)
  }

  // MARK: - Interactive Verification & Mobile Liquid Glass Exclusions

  func testInteractiveVerificationAndMobileLiquidGlassExclusions() throws {
    let desktopLight = makeManifest(
      templateID: "desktop-buttons",
      platform: "desktop",
      category: "buttons",
      appearance: "light",
      cells: [
        makeCell(
          id: "desktop.buttons.default.enabled",
          row: 0,
          column: 0,
          platform: "desktop",
          planIDs: ["desktop/buttons/standard-styles/default"]
        ),
      ]
    )

    let mobileCells = [
      makeCell(
        id: "mobile.buttons.stage.default",
        row: 0,
        column: 0,
        platform: "mobile",
        category: "buttons",
        planIDs: ["mobile/catalog/buttons/stage/default"]
      ),
      makeCell(
        id: "mobile.buttons.inspector.loading",
        row: 0,
        column: 1,
        platform: "mobile",
        category: "buttons",
        planIDs: ["mobile/catalog/buttons/inspector/loading"]
      ),
      makeCell(
        id: "mobile.buttons.liquidGlass.fab",
        row: 1,
        column: 0,
        platform: "mobile",
        category: "buttons",
        planIDs: ["mobile/catalog/buttons/liquid-glass/fab"]
      ),
    ]
    let mobileLight = makeManifest(
      templateID: "mobile-buttons",
      platform: "mobile",
      category: "buttons",
      appearance: "light",
      cells: mobileCells
    )
    let mobileDark = makeManifest(
      templateID: "mobile-buttons",
      platform: "mobile",
      category: "buttons",
      appearance: "dark",
      cells: mobileCells
    )

    let report = try GalleryCoverage.evaluate(manifests: [desktopLight, mobileLight, mobileDark])

    // Excluded Mobile Liquid Glass specs stay isolated in excludedItems and never appear in unlinked or interactive lists.
    XCTAssertEqual(report.summary.excludedPlanItems, 5)
    XCTAssertEqual(report.excludedPlanItemIDs.count, 5)
    XCTAssertEqual(report.excludedItems.count, 5)
    for excludedID in report.excludedPlanItemIDs {
      XCTAssertFalse(report.unlinkedPlanItemIDs.contains(excludedID))
      XCTAssertFalse(report.interactiveVerificationPlanItemIDs.contains(excludedID))
    }

    let excludedByID = Dictionary(
      uniqueKeysWithValues: report.excludedItems.map { ($0.planID, $0) })
    let glassFab = try XCTUnwrap(excludedByID["mobile/catalog/buttons/liquid-glass/fab"])
    XCTAssertEqual(glassFab.exclusions, [.mobileLiquidGlass])
    XCTAssertEqual(glassFab.sampleIDs, ["mobile.buttons.liquidGlass.fab"])
    XCTAssertEqual(glassFab.linkedAppearances, [.light, .dark])

    // Interactive spec linked to both light & dark samples STILL requires interactive verification and is NOT verified.
    let itemsByID = Dictionary(uniqueKeysWithValues: report.byPlanItem.map { ($0.planID, $0) })
    let loadingSpec = try XCTUnwrap(itemsByID["mobile/catalog/buttons/inspector/loading"])
    XCTAssertEqual(loadingSpec.associationStatus, .linkedAllAppearances)
    XCTAssertTrue(loadingSpec.requiresInteractionVerification)
    XCTAssertFalse(loadingSpec.behaviorVerified)
    XCTAssertFalse(loadingSpec.pixelVerified)
    XCTAssertTrue(
      report.interactiveVerificationPlanItemIDs.contains("mobile/catalog/buttons/inspector/loading")
    )

    let glassFabItem = try XCTUnwrap(itemsByID["mobile/catalog/buttons/liquid-glass/fab"])
    XCTAssertEqual(glassFabItem.associationStatus, .excluded)
    XCTAssertTrue(glassFabItem.isExcluded)

    // GlassShowcase is marked excluded; ComponentDetailView remains active with 2 active linked specs and 1 excluded spec.
    let viewsByID = Dictionary(uniqueKeysWithValues: report.byView.map { ($0.viewID, $0) })
    let glassShowcase = try XCTUnwrap(viewsByID["mobile/view/glass-showcase"])
    XCTAssertTrue(glassShowcase.isExcluded)
    XCTAssertEqual(glassShowcase.activePlanItemCount, 0)
    XCTAssertEqual(glassShowcase.excludedPlanItemCount, 3)

    let componentDetail = try XCTUnwrap(viewsByID["mobile/view/component-detail"])
    XCTAssertFalse(componentDetail.isExcluded)
    XCTAssertEqual(componentDetail.excludedPlanItemCount, 1)
    XCTAssertEqual(componentDetail.linkedPlanItemCount, 2)
    XCTAssertEqual(
      componentDetail.sampleIDs,
      ["mobile.buttons.inspector.loading", "mobile.buttons.stage.default"]
    )

    // Cross-gallery target platform aggregation: Linux combines active desktop + mobile samples; HarmonyOS gets mobile active only.
    let platformsByID = Dictionary(
      uniqueKeysWithValues: report.byTargetPlatform.map { ($0.targetPlatform, $0) })
    let linux = try XCTUnwrap(platformsByID[.linux])
    XCTAssertEqual(
      linux.sampleIDs,
      [
        "desktop.buttons.default.enabled",
        "mobile.buttons.inspector.loading",
        "mobile.buttons.stage.default",
      ]
    )
    XCTAssertEqual(linux.appearances, [.light, .dark])
    XCTAssertEqual(linux.linkedPlanItemCount, 3)
    XCTAssertEqual(linux.excludedPlanItemCount, 5)

    let harmonyOS = try XCTUnwrap(platformsByID[.harmonyOS])
    XCTAssertEqual(
      harmonyOS.sampleIDs,
      ["mobile.buttons.inspector.loading", "mobile.buttons.stage.default"]
    )
    XCTAssertEqual(harmonyOS.appearances, [.light, .dark])
    XCTAssertEqual(harmonyOS.linkedPlanItemCount, 2)
    XCTAssertEqual(harmonyOS.excludedPlanItemCount, 5)
  }

  // MARK: - Invalid IDs, Contradictory Associations & Cross-Gallery Errors

  func testRejectsUnknownBlankContradictoryAndCrossGalleryPlanIDs() {
    // 1. Unknown planID
    let unknownPlan = makeManifest(
      cells: [makeCell(id: "desktop.btn.unknown", planIDs: ["desktop/does-not-exist/btn/default"])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [unknownPlan])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .unknownPlanID(
          pageID: "desktop-buttons-light",
          cellID: "desktop.btn.unknown",
          planID: "desktop/does-not-exist/btn/default"
        )
      )
    }

    // 2. Blank planID
    let blankPlan = makeManifest(
      cells: [makeCell(id: "desktop.btn.blankPlan", planIDs: ["   "])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [blankPlan])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .blankPlanID(pageID: "desktop-buttons-light", cellID: "desktop.btn.blankPlan")
      )
    }

    // 3. Blank cell ID
    let blankCell = makeManifest(
      cells: [makeCell(id: "   ", planIDs: ["desktop/buttons/standard-styles/default"])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [blankCell])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .blankCellID(pageID: "desktop-buttons-light", index: 0)
      )
    }

    // 4. Contradictory planIDs for the same sample ID across light and dark manifests
    let lightA = makeManifest(
      appearance: "light",
      cells: [makeCell(id: "desktop.shared", planIDs: ["desktop/buttons/standard-styles/default"])]
    )
    let darkConflict = makeManifest(
      appearance: "dark",
      cells: [makeCell(id: "desktop.shared", planIDs: ["desktop/toggles/all-styles/default"])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [lightA, darkConflict])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .conflictingSamplePlanIDs(
          sampleID: "desktop.shared",
          existingPlanIDs: ["desktop/buttons/standard-styles/default"],
          conflictingPlanIDs: ["desktop/toggles/all-styles/default"]
        )
      )
    }

    // 5. Contradictory planIDs when one appearance declares planIDs and the other omits them
    let darkMissingPlan = makeManifest(
      appearance: "dark",
      cells: [makeCell(id: "desktop.shared", planIDs: nil)]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [lightA, darkMissingPlan])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .conflictingSamplePlanIDs(
          sampleID: "desktop.shared",
          existingPlanIDs: ["desktop/buttons/standard-styles/default"],
          conflictingPlanIDs: []
        )
      )
    }

    // 6. Cross-gallery misassociation (desktop cell -> mobile planID, and mobile cell -> desktop planID)
    let desktopToMobile = makeManifest(
      platform: "desktop",
      cells: [makeCell(id: "desktop.wrongGallery", platform: "desktop", planIDs: ["mobile/catalog/buttons/stage/default"])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [desktopToMobile])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .crossGalleryPlanAssociation(
          pageID: "desktop-buttons-light",
          cellID: "desktop.wrongGallery",
          cellGallery: .desktop,
          planID: "mobile/catalog/buttons/stage/default",
          planGallery: .mobile
        )
      )
    }

    let mobileToDesktop = makeManifest(
      templateID: "mobile-buttons",
      platform: "mobile",
      cells: [makeCell(id: "mobile.wrongGallery", platform: "mobile", planIDs: ["desktop/buttons/standard-styles/default"])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [mobileToDesktop])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .crossGalleryPlanAssociation(
          pageID: "mobile-buttons-light",
          cellID: "mobile.wrongGallery",
          cellGallery: .mobile,
          planID: "desktop/buttons/standard-styles/default",
          planGallery: .desktop
        )
      )
    }
  }

  // MARK: - Platform Mismatches, Duplicate Page Conflicts & Corrupted Files

  func testRejectsPlatformMismatchesDuplicatePageConflictsAndCorruptedFiles() throws {
    // 1. Unsupported manifest platform
    let androidManifest = makeManifest(
      templateID: "android-buttons",
      platform: "android",
      cells: [makeCell(id: "android.btn", platform: "android")]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [androidManifest])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .unsupportedManifestPlatform(pageID: "android-buttons-light", platform: "android")
      )
    }

    // 2. Cell platform contradicts manifest platform
    let cellPlatformConflict = makeManifest(
      platform: "desktop",
      cells: [makeCell(id: "mixed.cell", platform: "mobile")]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [cellPlatformConflict])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .cellPlatformMismatch(
          pageID: "desktop-buttons-light",
          cellID: "mixed.cell",
          cellPlatform: "mobile",
          manifestPlatform: "desktop"
        )
      )
    }

    // 3. Same sample ID under desktop and mobile manifests
    let desktopPage = makeManifest(
      templateID: "desktop-buttons",
      platform: "desktop",
      cells: [makeCell(id: "shared.id", platform: "desktop")]
    )
    let mobilePage = makeManifest(
      templateID: "mobile-buttons",
      platform: "mobile",
      cells: [makeCell(id: "shared.id", platform: "mobile")]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [desktopPage, mobilePage])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .conflictingSamplePlatform(
          sampleID: "shared.id",
          existingGallery: .desktop,
          conflictingGallery: .mobile
        )
      )
    }

    // 4. Duplicate pageID with differing metadata
    let pageA = makeManifest(
      pageID: "desktop-buttons-light",
      templateID: "desktop-buttons",
      title: "Desktop Buttons · Light",
      cells: [makeCell(id: "c0", planIDs: ["desktop/buttons/standard-styles/default"])]
    )
    let pageADifferentTitle = makeManifest(
      pageID: "desktop-buttons-light",
      templateID: "desktop-buttons",
      title: "Desktop Buttons · Light (Edited)",
      cells: [makeCell(id: "c0", planIDs: ["desktop/buttons/standard-styles/default"])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [pageA, pageADifferentTitle])) { error in
      guard case GalleryCoverageError.duplicatePageMetadataMismatch(let pageID, _) = error else {
        XCTFail("Expected duplicatePageMetadataMismatch, got \(error)")
        return
      }
      XCTAssertEqual(pageID, "desktop-buttons-light")
    }

    // 5. Same (templateID, appearance) with different pageID
    let pageB = makeManifest(
      pageID: "desktop-buttons-light-alt",
      templateID: "desktop-buttons",
      cells: [makeCell(id: "c1", planIDs: ["desktop/buttons/standard-styles/default"])]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [pageA, pageB])) { error in
      XCTAssertEqual(
        error as? GalleryCoverageError,
        .duplicateTemplateAppearanceConflict(
          templateID: "desktop-buttons",
          appearance: .light,
          firstPageID: "desktop-buttons-light",
          secondPageID: "desktop-buttons-light-alt"
        )
      )
    }

    // 6. Same templateID across light and dark with conflicting category/platform
    let darkDifferentCategory = makeManifest(
      templateID: "desktop-buttons",
      platform: "desktop",
      category: "toggles",
      appearance: "dark",
      cells: [makeCell(id: "c2", category: "toggles")]
    )
    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifests: [pageA, darkDifferentCategory])) { error in
      guard case GalleryCoverageError.conflictingTemplateMetadata(let templateID, _) = error else {
        XCTFail("Expected conflictingTemplateMetadata, got \(error)")
        return
      }
      XCTAssertEqual(templateID, "desktop-buttons")
    }

    // 7. Corrupted and missing files on disk must never be ignored
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-coverage-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let validURL = tempDir.appendingPathComponent("valid.json")
    let corruptURL = tempDir.appendingPathComponent("corrupt.json")
    let missingURL = tempDir.appendingPathComponent("missing.json")
    try JSONEncoder().encode(pageA).write(to: validURL)
    try Data("{not valid json".utf8).write(to: corruptURL)

    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifestURLs: [validURL, corruptURL])) { error in
      guard case GalleryCoverageError.invalidManifestJSON(let path, _) = error else {
        XCTFail("Expected invalidManifestJSON, got \(error)")
        return
      }
      XCTAssertEqual(path, corruptURL.path)
    }

    XCTAssertThrowsError(try GalleryCoverage.evaluate(manifestURLs: [validURL, missingURL])) { error in
      guard case GalleryCoverageError.unreadableManifestFile(let path, _) = error else {
        XCTFail("Expected unreadableManifestFile, got \(error)")
        return
      }
      XCTAssertEqual(path, missingURL.path)
    }
  }

  // MARK: - JSON Round-Trip & Determinism

  func testCoverageReportJSONRoundTripAndDeterminism() throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-coverage-roundtrip-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let lightManifest = makeManifest(
      templateID: "desktop-buttons",
      appearance: "light",
      cells: [
        makeCell(
          id: "desktop.buttons.default.enabled",
          planIDs: ["desktop/buttons/standard-styles/default"]
        ),
      ]
    )
    let darkManifest = makeManifest(
      templateID: "desktop-buttons",
      appearance: "dark",
      cells: [
        makeCell(
          id: "desktop.buttons.default.enabled",
          planIDs: ["desktop/buttons/standard-styles/default"]
        ),
      ]
    )

    let lightURL = tempDir.appendingPathComponent("desktop-buttons-light.json")
    let darkURL = tempDir.appendingPathComponent("desktop-buttons-dark.json")
    try JSONEncoder().encode(lightManifest).write(to: lightURL)
    try JSONEncoder().encode(darkManifest).write(to: darkURL)

    let report = try GalleryCoverage.evaluate(manifestURLs: [lightURL, darkURL])
    let jsonA = try report.jsonData(prettyPrinted: true)
    let jsonB = try report.jsonData(prettyPrinted: true)
    XCTAssertEqual(jsonA, jsonB)

    let decoded = try GalleryCoverageReport.decode(from: jsonA)
    XCTAssertEqual(decoded, report)

    let jsonText = try XCTUnwrap(String(data: jsonA, encoding: .utf8))
    XCTAssertTrue(jsonText.contains("\"sample-association-only-not-behavior-or-pixel-verification\""))
    XCTAssertTrue(jsonText.contains("\"unverified-association-only\""))
    XCTAssertTrue(jsonText.contains("\"mobile-liquid-glass\""))
    XCTAssertFalse(jsonText.contains("\"passed\""))
    XCTAssertFalse(jsonText.localizedCaseInsensitiveContains("android"))
  }

  // MARK: - Portability Hygiene

  func testCoverageFilesContainNoConditionalCompilationDirectives() throws {
    let packageRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent() // UIParityTests
      .deletingLastPathComponent() // Tests
      .deletingLastPathComponent() // UIParity
    let relativeFiles = [
      "Sources/UIParity/GalleryMeasurements.swift",
      "Sources/UIParity/GalleryCoverage.swift",
      "Sources/UIParityCLI/main.swift",
      "Tests/UIParityTests/GalleryCoverageTests.swift",
    ]
    for relative in relativeFiles {
      let content = try String(
        contentsOf: packageRoot.appendingPathComponent(relative), encoding: .utf8)
      let hasDirective = content
        .split(separator: "\n", omittingEmptySubsequences: false)
        .contains { line in
          let trimmed = line.trimmingCharacters(in: .whitespaces)
          return trimmed.hasPrefix("#if ")
            || trimmed.hasPrefix("#elseif ")
            || trimmed == "#else"
            || trimmed == "#endif"
        }
      XCTAssertFalse(hasDirective, "\(relative) must not contain #if directives")
    }
  }
}
