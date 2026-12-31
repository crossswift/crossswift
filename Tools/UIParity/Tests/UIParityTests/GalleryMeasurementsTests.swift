import CoreGraphics
import Foundation
import UIParity
import XCTest

final class GalleryMeasurementsTests: XCTestCase {
  private let white: [UInt8] = [255, 255, 255, 255]
  private let black: [UInt8] = [0, 0, 0, 255]
  private let blue: [UInt8] = [0, 122, 255, 255]
  private let green: [UInt8] = [52, 199, 89, 255]

  private func makeImage(
    width: Int,
    height: Int,
    pixel: (Int, Int) -> [UInt8]
  ) throws -> CGImage {
    var bytes = [UInt8]()
    bytes.reserveCapacity(width * height * 4)
    for y in 0..<height {
      for x in 0..<width {
        bytes.append(contentsOf: pixel(x, y))
      }
    }
    let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    return try XCTUnwrap(
      CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
      )
    )
  }

  private func makeCell(
    id: String,
    row: Int,
    column: Int,
    xPt: Double,
    yPt: Double,
    widthPt: Double,
    heightPt: Double,
    title: String = "Button"
  ) -> GalleryCellManifest {
    GalleryCellManifest(
      id: id,
      row: row,
      column: column,
      xPt: xPt,
      yPt: yPt,
      widthPt: widthPt,
      heightPt: heightPt,
      platform: "desktop",
      category: "buttons",
      controlKind: "button",
      style: "bordered",
      variant: "bordered",
      state: "enabled",
      title: title,
      summary: "Synthetic gallery cell \(id)",
      controlSize: "regular"
    )
  }

  private func makeManifest(
    schemaVersion: Int = 1,
    appearance: String = "light",
    backgroundHex: String = "#FFFFFF",
    canvasWidthPt: Double,
    canvasHeightPt: Double,
    columns: Int,
    rows: Int,
    cellWidthPt: Double,
    cellHeightPt: Double,
    displayScale: Double? = 2,
    cells: [GalleryCellManifest]
  ) -> GalleryPageManifest {
    GalleryPageManifest(
      schemaVersion: schemaVersion,
      pageID: "desktop-buttons-\(appearance)",
      templateID: "desktop-buttons",
      title: "Desktop Buttons",
      platform: "desktop",
      category: "buttons",
      appearance: appearance,
      backgroundHex: backgroundHex,
      canvasWidthPt: canvasWidthPt,
      canvasHeightPt: canvasHeightPt,
      columns: columns,
      rows: rows,
      cellWidthPt: cellWidthPt,
      cellHeightPt: cellHeightPt,
      displayScale: displayScale,
      cells: cells
    )
  }

  func testContrastBoundsSeparateFaintNeighborFromActualMovement() throws {
    let cell = makeCell(id: "a", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 16, heightPt: 16)
    let manifest = makeManifest(
      canvasWidthPt: 16, canvasHeightPt: 16, columns: 1, rows: 1,
      cellWidthPt: 16, cellHeightPt: 16, cells: [cell])
    func image(spill: Bool, shift: Int = 0, body: Bool = true) throws -> CGImage {
      try makeImage(width: 32, height: 32) { x, y in
        if spill && x == 4 && y == 0 { return [254, 254, 254, 255] }
        return body && (10..<22).contains(x) && (12..<20).contains(y - shift)
          ? self.black : self.white
      }
    }
    let reference = try image(spill: true)
    let same = try GalleryMeasurements.compare(
      manifest: manifest, reference: reference, target: image(spill: false))
    let result = try XCTUnwrap(same.cells.first)
    XCTAssertEqual(result.geometryComparison?.centerOffsetYPtDelta, 3)
    XCTAssertEqual(result.geometryComparison?.contrastCenterDeltaPt?.dy, 0)
    XCTAssertEqual(result.reference.foreground?.contrastBoundsPtInCell?.height, 4)
    XCTAssertTrue(result.reference.isClipped)
    XCTAssertFalse(result.passed)
    XCTAssertEqual(result.pixelDifference?.changedPixels, 1)

    let moved = try GalleryMeasurements.compare(
      manifest: manifest, reference: reference, target: image(spill: false, shift: 2))
    XCTAssertEqual(moved.cells.first?.geometryComparison?.contrastCenterDeltaPt?.dy, 1)
    let faint = try GalleryMeasurements.compare(
      manifest: manifest, reference: reference, target: image(spill: true, body: false))
    XCTAssertNotNil(faint.cells.first?.target.foreground)
    XCTAssertNil(faint.cells.first?.geometryComparison?.contrastCenterDeltaPt)
  }

  // MARK: - Real Manifest Schema Compatibility

  func testRealPageManifestJSONSchemaDecodesAndMeasures() throws {
    let manifestJSON = """
      {
        "appearance" : "light",
        "backgroundHex" : "#FFFFFF",
        "canvasHeightPt" : 168,
        "canvasWidthPt" : 304,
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
            "platform" : "desktop",
            "row" : 0,
            "state" : "enabled",
            "style" : "automatic",
            "summary" : "Automatic desktop button, enabled",
            "title" : "Action",
            "variant" : "default",
            "widthPt" : 152,
            "xPt" : 0,
            "yPt" : 0
          },
          {
            "category" : "buttons",
            "column" : 1,
            "controlKind" : "button",
            "controlSize" : "regular",
            "heightPt" : 84,
            "id" : "desktop.buttons.destructive.bordered.enabled",
            "isEnabled" : true,
            "platform" : "desktop",
            "role" : "destructive",
            "row" : 0,
            "state" : "enabled",
            "style" : "bordered",
            "summary" : "Destructive bordered desktop button, enabled",
            "title" : "Delete",
            "variant" : "destructive.bordered",
            "widthPt" : 152,
            "xPt" : 152,
            "yPt" : 0
          },
          {
            "category" : "buttons",
            "column" : 0,
            "controlKind" : "button",
            "controlSize" : "regular",
            "heightPt" : 84,
            "id" : "desktop.buttons.tinted.borderedProminent.enabled",
            "isEnabled" : true,
            "platform" : "desktop",
            "row" : 1,
            "state" : "enabled",
            "style" : "borderedProminent",
            "summary" : "Green-tinted bordered prominent desktop button",
            "tint" : "green",
            "title" : "Accent",
            "variant" : "tinted.borderedProminent",
            "widthPt" : 152,
            "xPt" : 0,
            "yPt" : 84
          },
          {
            "category" : "toggles",
            "column" : 1,
            "controlKind" : "toggle",
            "controlSize" : "regular",
            "heightPt" : 84,
            "id" : "desktop.toggles.switch.unlabeled.on",
            "initialIsOn" : true,
            "isEnabled" : true,
            "labelsHidden" : true,
            "platform" : "desktop",
            "row" : 1,
            "state" : "on",
            "style" : "switch",
            "summary" : "Desktop switch toggle with hidden label, on",
            "title" : "Switch",
            "variant" : "switch.unlabeled",
            "widthPt" : 152,
            "xPt" : 152,
            "yPt" : 84
          }
        ],
        "columns" : 2,
        "displayScale" : 2,
        "pageID" : "desktop-buttons-light",
        "platform" : "desktop",
        "rows" : 2,
        "schemaVersion" : 1,
        "templateID" : "desktop-buttons",
        "title" : "Desktop Buttons · Light"
      }
      """

    let manifest = try GalleryPageManifest.decode(from: Data(manifestJSON.utf8))
    XCTAssertNoThrow(try manifest.validate())
    XCTAssertEqual(manifest.cells.count, 4)
    XCTAssertEqual(manifest.cells[1].role, "destructive")
    XCTAssertEqual(manifest.cells[2].tint, "green")
    XCTAssertEqual(manifest.cells[3].initialIsOn, true)
    XCTAssertEqual(manifest.cells[3].labelsHidden, true)

    // 2x image: 608 x 336 px, each cell 304 x 168 px.
    let img = try makeImage(width: 608, height: 336) { x, y in
      let lx = x % 304
      let ly = y % 168
      return (100..<204).contains(lx) && (60..<108).contains(ly) ? self.blue : self.white
    }

    let report = try GalleryMeasurements.measure(manifest: manifest, image: img)
    XCTAssertEqual(report.schemaVersion, 1)
    XCTAssertEqual(report.measurementBasis, GalleryPageMeasurement.pixelForegroundBasis)
    XCTAssertEqual(report.verdictScope, GalleryPageMeasurement.measurabilityOnlyScope)
    XCTAssertEqual(report.actualScale, 2.0)
    XCTAssertEqual(report.manifestDisplayScale, 2.0)
    XCTAssertEqual(report.summary.totalCells, 4)
    XCTAssertEqual(report.summary.measurableCells, 4)
    XCTAssertTrue(report.summary.allCellsMeasurable)
    XCTAssertEqual(report.observedPageBackground, GalleryRGB(red: 255, green: 255, blue: 255))
  }

  // MARK: - Foreground Pixel Bounds, Offsets, Ink, Colors & Stability

  func testMeasurePixelBoundsOffsetsInkAndColorsOnLightAndDark() throws {
    let manifest = makeManifest(
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 100,
      canvasHeightPt: 60,
      columns: 2,
      rows: 1,
      cellWidthPt: 50,
      cellHeightPt: 60,
      displayScale: 2,
      cells: [
        makeCell(id: "cell.centered", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 50, heightPt: 60),
        makeCell(id: "cell.shifted", row: 0, column: 1, xPt: 50, yPt: 0, widthPt: 50, heightPt: 60),
      ]
    )

    // 2x bitmap: 200 x 120 px. Each cell is 100 x 120 px.
    // Cell 0: centered light-gray pill [20..<80, 40..<80] (#E5E5E5, delta 26) with a black bar [44..<56, 56..<64] (#000000, delta 255).
    // Cell 1: shifted half-gray rect [30..<70, 50..<70] (#808080, delta 127) -> dxPx = 0? Wait: centerX = 50 -> shift to [34..<74, 52..<72] so dxPx = +4, dyPx = +2.
    let pillGray: [UInt8] = [229, 229, 229, 255]
    let midGray: [UInt8] = [128, 128, 128, 255]
    let img = try makeImage(width: 200, height: 120) { x, y in
      if x < 100 {
        if (44..<56).contains(x) && (56..<64).contains(y) { return self.black }
        if (20..<80).contains(x) && (40..<80).contains(y) { return pillGray }
        return self.white
      } else {
        let lx = x - 100
        if (34..<74).contains(lx) && (52..<72).contains(y) { return midGray }
        return self.white
      }
    }

    let report = try GalleryMeasurements.measure(manifest: manifest, image: img)
    XCTAssertTrue(report.summary.allCellsMeasurable)

    let cell0 = report.cells[0]
    XCTAssertEqual(cell0.id, "cell.centered")
    XCTAssertEqual(cell0.measurementBasis, "pixel-foreground-bounds")
    XCTAssertTrue(cell0.isMeasurable)
    XCTAssertEqual(cell0.issues, [])
    XCTAssertEqual(cell0.observedBackground, GalleryRGB(red: 255, green: 255, blue: 255))
    XCTAssertEqual(cell0.backgroundDeltaMax, 0)
    XCTAssertEqual(cell0.backgroundBorderUniformRatio, 1.0)
    XCTAssertEqual(cell0.cellCenterColor, GalleryRGB(red: 0, green: 0, blue: 0))

    let fg0 = try XCTUnwrap(cell0.foreground)
    XCTAssertEqual(fg0.pixelBoundsInCell, GalleryPixelRect(x: 20, y: 40, width: 60, height: 40))
    XCTAssertEqual(fg0.pixelBoundsInCanvas, GalleryPixelRect(x: 20, y: 40, width: 60, height: 40))
    XCTAssertEqual(fg0.boundsPtInCell, GalleryRect(x: 10, y: 20, width: 30, height: 20))
    XCTAssertEqual(fg0.insetsPx, GalleryEdgeInsetsPx(top: 40, left: 20, bottom: 40, right: 20))
    XCTAssertEqual(fg0.insetsPt, GalleryEdgeInsetsPt(top: 20, left: 10, bottom: 20, right: 10))
    XCTAssertEqual(fg0.centerOffsetPx, GalleryOffset(dx: 0, dy: 0))
    XCTAssertEqual(fg0.centerOffsetPt, GalleryOffset(dx: 0, dy: 0))
    XCTAssertEqual(fg0.inkCentroidOffsetPx.dx, 0, accuracy: 1e-9)
    XCTAssertEqual(fg0.inkCentroidOffsetPx.dy, 0, accuracy: 1e-9)
    XCTAssertEqual(fg0.foregroundPixelCount, 2400)
    XCTAssertEqual(fg0.representativeColor, GalleryRGB(red: 229, green: 229, blue: 229))
    XCTAssertEqual(fg0.peakContrastColor, GalleryRGB(red: 0, green: 0, blue: 0))
    XCTAssertEqual(fg0.foregroundCenterColor, GalleryRGB(red: 0, green: 0, blue: 0))

    let cell1 = report.cells[1]
    XCTAssertTrue(cell1.isMeasurable)
    let fg1 = try XCTUnwrap(cell1.foreground)
    XCTAssertEqual(fg1.pixelBoundsInCell, GalleryPixelRect(x: 34, y: 52, width: 40, height: 20))
    XCTAssertEqual(fg1.pixelBoundsInCanvas, GalleryPixelRect(x: 134, y: 52, width: 40, height: 20))
    XCTAssertEqual(fg1.boundsPtInCell, GalleryRect(x: 17, y: 26, width: 20, height: 10))
    XCTAssertEqual(fg1.boundsPtInCanvas, GalleryRect(x: 67, y: 26, width: 20, height: 10))
    XCTAssertEqual(fg1.centerOffsetPx, GalleryOffset(dx: 4, dy: 2))
    XCTAssertEqual(fg1.centerOffsetPt, GalleryOffset(dx: 2, dy: 1))
    XCTAssertEqual(fg1.inkCentroidOffsetPt.dx, 2, accuracy: 1e-9)
    XCTAssertEqual(fg1.inkCentroidOffsetPt.dy, 1, accuracy: 1e-9)
    let expectedInkPx2 = Double(40 * 20 * 127) / 255.0
    XCTAssertEqual(fg1.effectiveInkAreaPx2, expectedInkPx2, accuracy: 1e-9)
    XCTAssertEqual(fg1.effectiveInkAreaPt2, expectedInkPx2 / 4.0, accuracy: 1e-9)
    XCTAssertEqual(fg1.meanForegroundDelta, 127.0, accuracy: 1e-9)
    XCTAssertEqual(fg1.maxForegroundDelta, 127)
    XCTAssertEqual(fg1.representativeColor, GalleryRGB(red: 128, green: 128, blue: 128))

    // Deterministic JSON output and Codable round-trip; measure never emits a misleading `passed` key.
    let jsonA = try report.jsonData(prettyPrinted: true)
    let jsonB = try report.jsonData(prettyPrinted: true)
    XCTAssertEqual(jsonA, jsonB)
    let jsonText = try XCTUnwrap(String(data: jsonA, encoding: .utf8))
    XCTAssertFalse(jsonText.contains("\"passed\""))
    XCTAssertTrue(jsonText.contains("\"measurability-only-not-visual-parity\""))
    XCTAssertEqual(try JSONDecoder().decode(GalleryPageMeasurement.self, from: jsonA), report)

    // Dark appearance measurement.
    let darkManifest = makeManifest(
      appearance: "dark",
      backgroundHex: "#000000",
      canvasWidthPt: 40,
      canvasHeightPt: 40,
      columns: 1,
      rows: 1,
      cellWidthPt: 40,
      cellHeightPt: 40,
      displayScale: 1,
      cells: [
        makeCell(id: "dark.cell", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 40, heightPt: 40)
      ]
    )
    let darkImg = try makeImage(width: 40, height: 40) { x, y in
      (10..<30).contains(x) && (12..<28).contains(y) ? self.green : self.black
    }
    let darkReport = try GalleryMeasurements.measure(manifest: darkManifest, image: darkImg)
    XCTAssertTrue(darkReport.summary.allCellsMeasurable)
    XCTAssertEqual(darkReport.observedPageBackground, GalleryRGB(red: 0, green: 0, blue: 0))
    XCTAssertEqual(
      darkReport.cells[0].foreground?.representativeColor,
      GalleryRGB(red: 52, green: 199, blue: 89))
  }

  // MARK: - Anomaly Diagnostics (Blank, Clipped, Transparent, Background Mismatch)

  func testBlankClippedTransparentAndBackgroundAnomaliesCannotPseudoPass() throws {
    let manifest = makeManifest(
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 80,
      canvasHeightPt: 80,
      columns: 2,
      rows: 2,
      cellWidthPt: 40,
      cellHeightPt: 40,
      displayScale: 1,
      cells: [
        makeCell(id: "cell.blank", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 40, heightPt: 40),
        makeCell(id: "cell.clipped", row: 0, column: 1, xPt: 40, yPt: 0, widthPt: 40, heightPt: 40),
        makeCell(id: "cell.partialAlpha", row: 1, column: 0, xPt: 0, yPt: 40, widthPt: 40, heightPt: 40),
        makeCell(id: "cell.transparent", row: 1, column: 1, xPt: 40, yPt: 40, widthPt: 40, heightPt: 40),
      ]
    )

    let semiRed: [UInt8] = [255, 0, 0, 128]
    let clear: [UInt8] = [0, 0, 0, 0]

    let img = try makeImage(width: 80, height: 80) { x, y in
      let col = x / 40
      let row = y / 40
      let lx = x % 40
      let ly = y % 40
      switch (row, col) {
      case (0, 0):
        return self.white // blank cell
      case (0, 1):
        // Touches left (lx == 0) and bottom (ly == 39), leaves top & right white.
        return lx < 20 && ly >= 20 ? self.blue : self.white
      case (1, 0):
        // Opaque control plus a non-opaque patch inside.
        if (10..<14).contains(lx) && (10..<14).contains(ly) { return semiRed }
        if (16..<28).contains(lx) && (16..<28).contains(ly) { return self.black }
        return self.white
      default:
        return clear // fully transparent cell
      }
    }

    let report = try GalleryMeasurements.measure(manifest: manifest, image: img)
    XCTAssertFalse(report.summary.allCellsMeasurable)
    XCTAssertEqual(report.summary.measurableCells, 0)
    XCTAssertEqual(report.summary.unmeasurableCells, 4)
    XCTAssertEqual(report.summary.blankCells, 2)
    XCTAssertEqual(report.summary.clippedCells, 1)
    XCTAssertEqual(report.summary.nonOpaqueCells, 2)

    // Cell 0: blank
    let blank = report.cells[0]
    XCTAssertTrue(blank.isBlank)
    XCTAssertFalse(blank.isMeasurable)
    XCTAssertNil(blank.foreground)
    XCTAssertEqual(blank.issues, [.blankCell])

    // Cell 1: edge-clipped, still diagnosable
    let clipped = report.cells[1]
    XCTAssertTrue(clipped.isClipped)
    XCTAssertEqual(clipped.clippedEdges, [.left, .bottom])
    XCTAssertGreaterThan(clipped.borderForegroundPixelCount, 0)
    XCTAssertFalse(clipped.isMeasurable)
    XCTAssertEqual(clipped.issues, [.edgeClipped])
    XCTAssertEqual(
      clipped.foreground?.pixelBoundsInCell,
      GalleryPixelRect(x: 0, y: 20, width: 20, height: 20))

    // Cell 2: partially transparent, still diagnoses opaque foreground
    let partial = report.cells[2]
    XCTAssertEqual(partial.nonOpaquePixelCount, 16)
    XCTAssertEqual(partial.transparentPixelCount, 0)
    XCTAssertLessThan(partial.opaqueRatio, 1.0)
    XCTAssertFalse(partial.isMeasurable)
    XCTAssertEqual(partial.issues, [.nonOpaquePixels])
    XCTAssertNotNil(partial.foreground)

    // Cell 3: fully transparent
    let transparent = report.cells[3]
    XCTAssertEqual(transparent.transparentPixelCount, 1600)
    XCTAssertEqual(transparent.opaqueRatio, 0)
    XCTAssertNil(transparent.observedBackground)
    XCTAssertNil(transparent.foreground)
    XCTAssertFalse(transparent.isMeasurable)
    XCTAssertEqual(transparent.issues, [.blankCell, .fullyTransparent, .nonOpaquePixels])

    // Explicit JSON null for missing foreground / observedBackground.
    let jsonText = try XCTUnwrap(String(data: try report.jsonData(), encoding: .utf8))
    XCTAssertTrue(jsonText.contains("\"foreground\" : null"))
    XCTAssertTrue(jsonText.contains("\"observedBackground\" : null"))

    // Identical images with anomalies MUST NOT pseudo-pass compare!
    let selfCompare = try GalleryMeasurements.compare(manifest: manifest, reference: img, target: img)
    XCTAssertEqual(selfCompare.pixelComparisonStatus, .compared)
    XCTAssertEqual(selfCompare.pixelDifference?.isIdentical, true)
    XCTAssertFalse(selfCompare.passed)
    XCTAssertEqual(selfCompare.summary.passedCells, 0)
    XCTAssertEqual(selfCompare.summary.unverifiedCells, 4)
    XCTAssertTrue(selfCompare.cells[0].unverifiedReasons.contains("reference.blank-cell"))
    XCTAssertTrue(selfCompare.cells[1].unverifiedReasons.contains("reference.edge-clipped"))
    XCTAssertTrue(selfCompare.cells[2].unverifiedReasons.contains("reference.non-opaque-pixels"))
    XCTAssertTrue(selfCompare.cells[3].unverifiedReasons.contains("reference.fully-transparent"))

    // Per-cell background mismatch on an otherwise valid light page.
    let bgMismatchManifest = makeManifest(
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 80,
      canvasHeightPt: 40,
      columns: 2,
      rows: 1,
      cellWidthPt: 40,
      cellHeightPt: 40,
      displayScale: 1,
      cells: [
        makeCell(id: "cell.ok", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 40, heightPt: 40),
        makeCell(id: "cell.wrongBg", row: 0, column: 1, xPt: 40, yPt: 0, widthPt: 40, heightPt: 40),
      ]
    )
    let grayBg: [UInt8] = [192, 192, 192, 255]
    let bgMismatchImg = try makeImage(width: 80, height: 40) { x, y in
      if x < 40 {
        return (10..<30).contains(x) && (10..<30).contains(y) ? self.blue : self.white
      }
      return grayBg
    }
    let bgReport = try GalleryMeasurements.measure(manifest: bgMismatchManifest, image: bgMismatchImg)
    XCTAssertTrue(bgReport.cells[0].isMeasurable)
    XCTAssertFalse(bgReport.cells[1].isMeasurable)
    XCTAssertTrue(bgReport.cells[1].issues.contains(.backgroundMismatch))
    XCTAssertEqual(bgReport.cells[1].observedBackground, GalleryRGB(red: 192, green: 192, blue: 192))
    XCTAssertEqual(bgReport.summary.backgroundMismatchCells, 1)
  }

  // MARK: - Same-Scale Strict Pixel & Geometry Comparison

  func testSameScaleCompareMatchesStrictPixelDifferenceAndSignedDeltas() throws {
    let manifest = makeManifest(
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 100,
      canvasHeightPt: 50,
      columns: 2,
      rows: 1,
      cellWidthPt: 50,
      cellHeightPt: 50,
      displayScale: 2,
      cells: [
        makeCell(id: "cell.same", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 50, heightPt: 50),
        makeCell(id: "cell.changed", row: 0, column: 1, xPt: 50, yPt: 0, widthPt: 50, heightPt: 50),
      ]
    )

    let ref = try makeImage(width: 200, height: 100) { x, y in
      let lx = x % 100
      return (20..<80).contains(lx) && (30..<70).contains(y) ? self.blue : self.white
    }

    // Identical comparison passes.
    let identical = try GalleryMeasurements.compare(manifest: manifest, reference: ref, target: ref)
    XCTAssertTrue(identical.passed)
    XCTAssertEqual(identical.pixelComparisonStatus, .compared)
    XCTAssertEqual(identical.pixelDifference?.isIdentical, true)
    XCTAssertEqual(identical.summary.passedCells, 2)
    XCTAssertEqual(identical.summary.failedCells, 0)
    XCTAssertEqual(identical.summary.totalChangedPixels, 0)
    XCTAssertEqual(identical.summary.maxAbsoluteBoundsDeltaPt, 0)
    XCTAssertEqual(identical.summary.maxAbsoluteColorDelta, 0)

    // Shift cell 1 right by 2 px (+1 pt) and recolor to green.
    let tgt = try makeImage(width: 200, height: 100) { x, y in
      if x < 100 {
        return (20..<80).contains(x) && (30..<70).contains(y) ? self.blue : self.white
      } else {
        let lx = x - 100
        return (22..<82).contains(lx) && (30..<70).contains(y) ? self.green : self.white
      }
    }

    let diff = try GalleryMeasurements.compare(manifest: manifest, reference: ref, target: tgt)
    XCTAssertFalse(diff.passed)
    XCTAssertEqual(diff.pixelComparisonStatus, .compared)
    XCTAssertEqual(diff.summary.passedCells, 1)
    XCTAssertEqual(diff.summary.failedCells, 1)
    XCTAssertEqual(diff.summary.pixelChangedCells, 1)
    XCTAssertTrue(diff.cells[0].passed)
    XCTAssertFalse(diff.cells[1].passed)

    // Must match PixelMeasurements.difference bit-for-bit on the cell region.
    let expectedCellDiff = try PixelMeasurements.difference(
      reference: ref,
      actual: tgt,
      referenceRegion: CGRect(x: 100, y: 0, width: 100, height: 100),
      actualRegion: CGRect(x: 100, y: 0, width: 100, height: 100)
    )
    XCTAssertEqual(diff.cells[1].pixelDifference, expectedCellDiff)

    let geom = try XCTUnwrap(diff.cells[1].geometryComparison)
    XCTAssertEqual(geom.xPtDelta, 1.0, accuracy: 1e-9)
    XCTAssertEqual(geom.yPtDelta, 0.0, accuracy: 1e-9)
    XCTAssertEqual(geom.widthPtDelta, 0.0, accuracy: 1e-9)
    XCTAssertEqual(geom.heightPtDelta, 0.0, accuracy: 1e-9)
    XCTAssertEqual(geom.centerOffsetXPtDelta, 1.0, accuracy: 1e-9)
    XCTAssertEqual(geom.insetLeftPtDelta, 1.0, accuracy: 1e-9)
    XCTAssertEqual(geom.insetRightPtDelta, -1.0, accuracy: 1e-9)

    let repColorDelta = try XCTUnwrap(diff.cells[1].colorComparison.representativeColorDelta)
    XCTAssertEqual(repColorDelta.red, 52)
    XCTAssertEqual(repColorDelta.green, 77)
    XCTAssertEqual(repColorDelta.blue, -166)
    XCTAssertEqual(repColorDelta.maxAbsoluteDelta, 166)

    // Round-trip comparison JSON.
    let encoded = try diff.jsonData()
    XCTAssertEqual(try JSONDecoder().decode(GalleryPageComparison.self, from: encoded), diff)
  }

  // MARK: - Cross-Scale Comparison (No Interpolation, Explicit Null)

  func testCrossScaleCompareSkipsPixelsWithExplicitNullAndComparesGeometryAndColor() throws {
    let manifest = makeManifest(
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 80,
      canvasHeightPt: 40,
      columns: 2,
      rows: 1,
      cellWidthPt: 40,
      cellHeightPt: 40,
      displayScale: 2,
      cells: [
        makeCell(id: "cell.match", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 40, heightPt: 40),
        makeCell(id: "cell.shift", row: 0, column: 1, xPt: 40, yPt: 0, widthPt: 40, heightPt: 40),
      ]
    )

    // Reference at 2x (160 x 80 px, cells 80 x 80 px).
    // Both cells have a 20 x 20 pt control at (10, 10) pt -> [20..<60, 20..<60] px.
    let ref2x = try makeImage(width: 160, height: 80) { x, y in
      let lx = x % 80
      return (20..<60).contains(lx) && (20..<60).contains(y) ? self.blue : self.white
    }

    // Target at 1.5x (120 x 60 px, cells 60 x 60 px).
    // Cell 0: identical 20 x 20 pt blue control at (10, 10) pt -> [15..<45, 15..<45] px.
    // Cell 1: shifted +2 pt in X to (12, 10) pt -> [18..<48, 15..<45] px, colored green.
    let tgt15x = try makeImage(width: 120, height: 60) { x, y in
      if x < 60 {
        return (15..<45).contains(x) && (15..<45).contains(y) ? self.blue : self.white
      } else {
        let lx = x - 60
        return (18..<48).contains(lx) && (15..<45).contains(y) ? self.green : self.white
      }
    }

    let comparison = try GalleryMeasurements.compare(
      manifest: manifest, reference: ref2x, target: tgt15x)

    XCTAssertEqual(comparison.referenceScale, 2.0)
    XCTAssertEqual(comparison.targetScale, 1.5)
    XCTAssertEqual(comparison.pixelComparisonStatus, .skippedScaleMismatch)
    XCTAssertNil(comparison.pixelDifference)
    XCTAssertEqual(comparison.unverifiedReasons, ["pixelComparison.scaleMismatch"])
    XCTAssertFalse(comparison.passed)
    XCTAssertNil(comparison.summary.pixelChangedCells)
    XCTAssertNil(comparison.summary.totalChangedPixels)
    XCTAssertNil(comparison.summary.maxPixelChannelDelta)

    // Explicit `null` in serialized JSON when pixel comparison is skipped.
    let jsonText = try XCTUnwrap(String(data: try comparison.jsonData(), encoding: .utf8))
    XCTAssertTrue(jsonText.contains("\"pixelComparisonStatus\" : \"skipped-scale-mismatch\""))
    XCTAssertTrue(jsonText.contains("\"pixelDifference\" : null"))

    // Cell 0: zero normalized geometry and color delta across 2x vs 1.5x.
    let c0 = comparison.cells[0]
    XCTAssertNil(c0.pixelDifference)
    XCTAssertFalse(c0.passed)
    XCTAssertEqual(c0.unverifiedReasons, ["pixelComparison.scaleMismatch"])
    let g0 = try XCTUnwrap(c0.geometryComparison)
    XCTAssertEqual(g0.maxAbsoluteBoundsDeltaPt, 0, accuracy: 1e-9)
    XCTAssertEqual(g0.effectiveInkAreaPt2Delta, 0, accuracy: 1e-9)
    XCTAssertEqual(c0.colorComparison.maxAbsoluteColorDelta, 0)

    // Cell 1: +2 pt horizontal shift and exact RGB delta across 2x vs 1.5x.
    let c1 = comparison.cells[1]
    XCTAssertNil(c1.pixelDifference)
    let g1 = try XCTUnwrap(c1.geometryComparison)
    XCTAssertEqual(g1.xPtDelta, 2.0, accuracy: 1e-9)
    XCTAssertEqual(g1.yPtDelta, 0.0, accuracy: 1e-9)
    XCTAssertEqual(g1.widthPtDelta, 0.0, accuracy: 1e-9)
    XCTAssertEqual(g1.centerOffsetXPtDelta, 2.0, accuracy: 1e-9)
    XCTAssertEqual(c1.colorComparison.representativeColorDelta?.maxAbsoluteDelta, 166)
  }

  // MARK: - Malformed Input Validation

  func testRejectsMalformedManifestsAndImages() throws {
    let validCell0 = makeCell(id: "c0", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 20, heightPt: 20)
    let validCell1 = makeCell(id: "c1", row: 0, column: 1, xPt: 20, yPt: 0, widthPt: 20, heightPt: 20)
    let baseManifest = makeManifest(
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20, cells: [validCell0, validCell1])
    let validImg = try makeImage(width: 40, height: 20) { x, y in
      let lx = x % 20
      return (6..<14).contains(lx) && (6..<14).contains(y) ? self.black : self.white
    }

    // Unsupported schema
    let badSchema = makeManifest(
      schemaVersion: 2, canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20, cells: [validCell0])
    XCTAssertThrowsError(try badSchema.validate()) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .unsupportedSchema(2))
    }

    // Empty cell ID
    let emptyID = makeManifest(
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20,
      cells: [makeCell(id: "  ", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 20, heightPt: 20)])
    XCTAssertThrowsError(try emptyID.validate()) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .emptyCellID(index: 0))
    }

    // Duplicate cell ID
    let dupID = makeManifest(
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20,
      cells: [
        validCell0,
        makeCell(id: "c0", row: 0, column: 1, xPt: 20, yPt: 0, widthPt: 20, heightPt: 20),
      ])
    XCTAssertThrowsError(try dupID.validate()) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .duplicateCellID("c0"))
    }

    // Overlapping cell rects
    let overlap = makeManifest(
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20,
      cells: [
        validCell0,
        makeCell(id: "c1", row: 0, column: 1, xPt: 19, yPt: 0, widthPt: 20, heightPt: 20),
      ])
    XCTAssertThrowsError(try overlap.validate()) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .overlappingCells(firstID: "c0", secondID: "c1"))
    }

    // Out-of-canvas cell rect
    let outOfBounds = makeManifest(
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20,
      cells: [makeCell(id: "c0", row: 0, column: 0, xPt: 25, yPt: 0, widthPt: 20, heightPt: 20)])
    XCTAssertThrowsError(try outOfBounds.validate()) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .invalidCellRect(cellID: "c0"))
    }

    // Invalid appearance & backgroundHex & light/dark polarity mismatch
    let badAppearance = makeManifest(
      appearance: "sepia", backgroundHex: "#FFFFFF",
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20, cells: [validCell0])
    XCTAssertThrowsError(try badAppearance.validate()) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .invalidAppearance("sepia"))
    }

    let badHex = makeManifest(
      appearance: "light", backgroundHex: "#FFF",
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20, cells: [validCell0])
    XCTAssertThrowsError(try badHex.validate()) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .invalidBackgroundHex("#FFF"))
    }

    for (appearance, hex) in [("light", "#000000"), ("dark", "#FFFFFF"), ("light", "#808080")] {
      let mismatch = makeManifest(
        appearance: appearance, backgroundHex: hex,
        canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
        cellWidthPt: 20, cellHeightPt: 20, cells: [validCell0])
      XCTAssertThrowsError(try mismatch.validate()) { error in
        guard case GalleryMeasurementError.backgroundAppearanceMismatch = error else {
          XCTFail("Expected backgroundAppearanceMismatch, got \(error)")
          return
        }
      }
    }

    // Image aspect ratio mismatch
    let stretchedImg = try makeImage(width: 40, height: 21) { _, _ in self.white }
    XCTAssertThrowsError(try GalleryMeasurements.measure(manifest: baseManifest, image: stretchedImg)) {
      error in
      guard case GalleryMeasurementError.imageAspectRatioMismatch = error else {
        XCTFail("Expected imageAspectRatioMismatch, got \(error)")
        return
      }
    }

    // Non-integral cell pixel bounds (uniform 1.5x scale on 30x20 canvas, 15 pt cell -> 22.5 px)
    let oddCellManifest = makeManifest(
      canvasWidthPt: 30, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 15, cellHeightPt: 20,
      cells: [
        makeCell(id: "odd0", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 15, heightPt: 20),
        makeCell(id: "odd1", row: 0, column: 1, xPt: 15, yPt: 0, widthPt: 15, heightPt: 20),
      ])
    let img15x = try makeImage(width: 45, height: 30) { _, _ in self.white }
    XCTAssertThrowsError(try GalleryMeasurements.measure(manifest: oddCellManifest, image: img15x)) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .nonIntegralCellPixelBounds(cellID: "odd0"))
    }

    // Dark screenshot paired with light manifest (and vice versa)
    let darkScreenshot = try makeImage(width: 40, height: 20) { x, y in
      let lx = x % 20
      return (6..<14).contains(lx) && (6..<14).contains(y) ? self.white : self.black
    }
    XCTAssertThrowsError(try GalleryMeasurements.measure(manifest: baseManifest, image: darkScreenshot)) {
      error in
      guard case GalleryMeasurementError.imageBackgroundAppearanceMismatch = error else {
        XCTFail("Expected imageBackgroundAppearanceMismatch, got \(error)")
        return
      }
    }

    let darkManifest = makeManifest(
      appearance: "dark", backgroundHex: "#000000",
      canvasWidthPt: 40, canvasHeightPt: 20, columns: 2, rows: 1,
      cellWidthPt: 20, cellHeightPt: 20, cells: [validCell0, validCell1])
    XCTAssertThrowsError(try GalleryMeasurements.measure(manifest: darkManifest, image: validImg)) {
      error in
      guard case GalleryMeasurementError.imageBackgroundAppearanceMismatch = error else {
        XCTFail("Expected imageBackgroundAppearanceMismatch, got \(error)")
        return
      }
    }

    // Invalid options
    XCTAssertThrowsError(
      try GalleryMeasurements.measure(
        manifest: baseManifest, image: validImg,
        options: GalleryMeasurementOptions(foregroundDeltaThreshold: 0))
    ) { error in
      guard case GalleryMeasurementError.invalidOptions = error else {
        XCTFail("Expected invalidOptions, got \(error)")
        return
      }
    }
  }

  // MARK: - Portability Hygiene

  func testGalleryMeasurementFilesContainNoConditionalCompilationDirectives() throws {
    let packageRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent() // UIParityTests
      .deletingLastPathComponent() // Tests
      .deletingLastPathComponent() // UIParity
    let relativeFiles = [
      "Sources/UIParity/GalleryMeasurements.swift",
      "Sources/UIParityCLI/main.swift",
      "Tests/UIParityTests/GalleryMeasurementsTests.swift",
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
