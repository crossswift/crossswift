import CoreGraphics
import Foundation
import UIParity
import XCTest

final class GalleryFractionalScaleTests: XCTestCase {
  private let white: [UInt8] = [255, 255, 255, 255]
  private let blue: [UInt8] = [0, 122, 255, 255]
  private let green: [UInt8] = [52, 199, 89, 255]

  private func makeRasterImage(
    width: Int,
    height: Int,
    background: [UInt8] = [255, 255, 255, 255],
    rects: [(GalleryPixelRect, [UInt8])]
  ) throws -> CGImage {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    for i in stride(from: 0, to: bytes.count, by: 4) {
      bytes[i] = background[0]
      bytes[i + 1] = background[1]
      bytes[i + 2] = background[2]
      bytes[i + 3] = background[3]
    }
    for (rect, color) in rects {
      let x0 = max(0, rect.x)
      let y0 = max(0, rect.y)
      let x1 = min(width, rect.maxX)
      let y1 = min(height, rect.maxY)
      guard x0 < x1, y0 < y1 else { continue }
      for y in y0..<y1 {
        let rowOffset = y * width * 4
        for x in x0..<x1 {
          let idx = rowOffset + x * 4
          bytes[idx] = color[0]
          bytes[idx + 1] = color[1]
          bytes[idx + 2] = color[2]
          bytes[idx + 3] = color[3]
        }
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

  private func makeStandard16CellManifest(displayScale: Double?) -> GalleryPageManifest {
    var cells: [GalleryCellManifest] = []
    cells.reserveCapacity(16)
    for row in 0..<8 {
      for col in 0..<2 {
        cells.append(
          GalleryCellManifest(
            id: "desktop.buttons.r\(row).c\(col)",
            row: row,
            column: col,
            xPt: Double(col) * 152,
            yPt: Double(row) * 84,
            widthPt: 152,
            heightPt: 84,
            platform: "desktop",
            category: "buttons",
            controlKind: "button",
            style: "borderedProminent",
            variant: "borderedProminent",
            state: "enabled",
            title: "Action",
            summary: "Button at row \(row), column \(col)",
            controlSize: "regular"
          )
        )
      }
    }
    return GalleryPageManifest(
      pageID: "desktop-buttons-light",
      templateID: "desktop-buttons",
      title: "Desktop Buttons · Light",
      platform: "desktop",
      category: "buttons",
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 304,
      canvasHeightPt: 672,
      columns: 2,
      rows: 8,
      cellWidthPt: 152,
      cellHeightPt: 84,
      displayScale: displayScale,
      cells: cells
    )
  }

  private func renderStandardControls(
    widthPx: Int,
    heightPx: Int,
    scale: Double,
    cell1ShiftXPt: Double = 0,
    cell1Color: [UInt8]? = nil
  ) throws -> CGImage {
    var rects: [(GalleryPixelRect, [UInt8])] = []
    rects.reserveCapacity(16)
    for row in 0..<8 {
      for col in 0..<2 {
        let isCell1 = (row == 0 && col == 1)
        let xPt = Double(col) * 152 + 46 + (isCell1 ? cell1ShiftXPt : 0)
        let yPt = Double(row) * 84 + 28
        let x0 = Int((xPt * scale).rounded())
        let x1 = Int(((xPt + 60) * scale).rounded())
        let y0 = Int((yPt * scale).rounded())
        let y1 = Int(((yPt + 28) * scale).rounded())
        let color = isCell1 ? (cell1Color ?? blue) : blue
        rects.append((GalleryPixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), color))
      }
    }
    return try makeRasterImage(width: widthPx, height: heightPx, rects: rects)
  }

  // MARK: - HarmonyOS PC 578x1277 (~1.9x) Measurement & Shared-Boundary Tiling

  func testHarmonyPC578x1277MeasuresWithManifestScaleAndMac2xFallback() throws {
    let img578 = try renderStandardControls(widthPx: 578, heightPx: 1277, scale: 1.9)

    // 1) Manifest with matching displayScale = 1.9 prefers manifest.displayScale.
    let harmonyManifest = makeStandard16CellManifest(displayScale: 1.9)
    let reportWithDeclared = try GalleryMeasurements.measure(manifest: harmonyManifest, image: img578)

    XCTAssertEqual(reportWithDeclared.actualScale, 1.9, accuracy: 1e-12)
    XCTAssertEqual(reportWithDeclared.horizontalScale, 578.0 / 304.0, accuracy: 1e-12)
    XCTAssertEqual(reportWithDeclared.verticalScale, 1277.0 / 672.0, accuracy: 1e-12)
    XCTAssertEqual(reportWithDeclared.scaleEvidence.derivation, .manifestDisplayScaleRounded)
    XCTAssertTrue(reportWithDeclared.scaleEvidence.usedManifestDisplayScale)
    XCTAssertEqual(reportWithDeclared.scaleEvidence.widthRoundingErrorPx, 0.4, accuracy: 1e-9)
    XCTAssertEqual(reportWithDeclared.scaleEvidence.heightRoundingErrorPx, 0.2, accuracy: 1e-9)
    XCTAssertLessThanOrEqual(reportWithDeclared.scaleEvidence.maxCellBoundaryRoundingErrorPx, 0.5)
    XCTAssertGreaterThan(reportWithDeclared.scaleEvidence.cellBoundaryRoundingErrorPt, 0)
    XCTAssertEqual(
      reportWithDeclared.scaleEvidence.pixelQuantizationErrorPt, 0.5 / 1.9, accuracy: 1e-12)
    XCTAssertTrue(reportWithDeclared.summary.allCellsMeasurable)

    // 2) macOS 2x manifest (displayScale = 2) falls back to the ±0.5 px common-scale intersection.
    let mac2xManifest = makeStandard16CellManifest(displayScale: 2)
    let reportInferred = try GalleryMeasurements.measure(manifest: mac2xManifest, image: img578)

    XCTAssertEqual(reportInferred.scaleEvidence.derivation, .canvasBoundsIntersectionRounded)
    XCTAssertFalse(reportInferred.scaleEvidence.usedManifestDisplayScale)
    XCTAssertEqual(reportInferred.horizontalScale, 578.0 / 304.0, accuracy: 1e-12)
    XCTAssertEqual(reportInferred.verticalScale, 1277.0 / 672.0, accuracy: 1e-12)
    XCTAssertGreaterThanOrEqual(
      reportInferred.actualScale, reportInferred.scaleEvidence.commonScaleLowerBound)
    XCTAssertLessThanOrEqual(
      reportInferred.actualScale, reportInferred.scaleEvidence.commonScaleUpperBound)
    XCTAssertEqual(Int((304.0 * reportInferred.actualScale).rounded()), 578)
    XCTAssertEqual(Int((672.0 * reportInferred.actualScale).rounded()), 1277)
    XCTAssertLessThanOrEqual(abs(reportInferred.scaleEvidence.widthRoundingErrorPx), 0.5)
    XCTAssertLessThanOrEqual(abs(reportInferred.scaleEvidence.heightRoundingErrorPx), 0.5)
    XCTAssertTrue(reportInferred.summary.allCellsMeasurable)

    // 3) Shared-boundary tiling invariant: zero gaps, zero overlaps, 100% coverage for both runs.
    for report in [reportWithDeclared, reportInferred] {
      XCTAssertEqual(report.cells.count, 16)
      var totalArea = 0
      for row in 0..<8 {
        let left = report.cells[row * 2]
        let right = report.cells[row * 2 + 1]
        XCTAssertEqual(left.cellRectPx.x, 0)
        XCTAssertEqual(left.cellRectPx.maxX, right.cellRectPx.x)
        XCTAssertEqual(right.cellRectPx.maxX, 578)
        XCTAssertEqual(left.cellRectPx.y, right.cellRectPx.y)
        XCTAssertEqual(left.cellRectPx.height, right.cellRectPx.height)
        if row == 0 {
          XCTAssertEqual(left.cellRectPx.y, 0)
        } else {
          let above = report.cells[(row - 1) * 2]
          XCTAssertEqual(above.cellRectPx.maxY, left.cellRectPx.y)
        }
        if row == 7 {
          XCTAssertEqual(left.cellRectPx.maxY, 1277)
        }
        totalArea += left.cellRectPx.width * left.cellRectPx.height
        totalArea += right.cellRectPx.width * right.cellRectPx.height
        XCTAssertLessThanOrEqual(left.cellRounding.maxEdgeErrorPx, 0.5 + 1e-9)
        XCTAssertLessThanOrEqual(right.cellRounding.maxEdgeErrorPx, 0.5 + 1e-9)
      }
      XCTAssertEqual(totalArea, 578 * 1277)

      let encoded = try report.jsonData(prettyPrinted: true)
      XCTAssertEqual(try JSONDecoder().decode(GalleryPageMeasurement.self, from: encoded), report)
    }
  }

  // MARK: - Cross-Scale Compare: macOS 2x (608x1344) vs HarmonyOS PC (~1.9x, 578x1277)

  func testCompareMac2xAndHarmonyPC578x1277SkipsPixelsAndReportsNormalizedGeometry() throws {
    let macManifest = makeStandard16CellManifest(displayScale: 2)
    let mac2x = try renderStandardControls(widthPx: 608, heightPx: 1344, scale: 2.0)
    let harmony19 = try renderStandardControls(
      widthPx: 578, heightPx: 1277, scale: 1.9, cell1ShiftXPt: 4.0, cell1Color: green)

    let comparison = try GalleryMeasurements.compare(
      manifest: macManifest, reference: mac2x, target: harmony19)

    XCTAssertEqual(comparison.referenceScale, 2.0, accuracy: 1e-12)
    XCTAssertEqual(comparison.referenceScaleEvidence.derivation, .exactUniform)
    XCTAssertEqual(comparison.targetScaleEvidence.derivation, .canvasBoundsIntersectionRounded)
    XCTAssertEqual(comparison.targetScaleEvidence.horizontalScale, 578.0 / 304.0, accuracy: 1e-12)
    XCTAssertEqual(comparison.targetScaleEvidence.verticalScale, 1277.0 / 672.0, accuracy: 1e-12)
    XCTAssertEqual(comparison.pixelComparisonStatus, .skippedScaleMismatch)
    XCTAssertNil(comparison.pixelDifference)
    XCTAssertEqual(comparison.unverifiedReasons, ["pixelComparison.scaleMismatch"])
    XCTAssertFalse(comparison.passed)

    // Explicit JSON null for skipped pixel difference and full round-trip.
    let jsonData = try comparison.jsonData(prettyPrinted: true)
    let jsonText = try XCTUnwrap(String(data: jsonData, encoding: .utf8))
    XCTAssertTrue(jsonText.contains("\"pixelDifference\" : null"))
    XCTAssertTrue(jsonText.contains("\"canvas-bounds-intersection-rounded\""))
    XCTAssertEqual(
      try JSONDecoder().decode(GalleryPageComparison.self, from: jsonData), comparison)

    // Cell 0: matching logical control stays within sub-point rounding tolerance and zero color delta.
    let c0 = comparison.cells[0]
    XCTAssertNil(c0.pixelDifference)
    let g0 = try XCTUnwrap(c0.geometryComparison)
    XCTAssertLessThan(g0.maxAbsoluteBoundsDeltaPt, 0.75)
    XCTAssertEqual(c0.colorComparison.maxAbsoluteColorDelta, 0)

    // Cell 1: +4 pt horizontal shift and blue -> green color change detected accurately across scales.
    let c1 = comparison.cells[1]
    XCTAssertNil(c1.pixelDifference)
    let g1 = try XCTUnwrap(c1.geometryComparison)
    XCTAssertEqual(g1.xPtDelta, 4.0, accuracy: 0.75)
    XCTAssertEqual(c1.colorComparison.representativeColorDelta?.maxAbsoluteDelta, 166)
  }

  // MARK: - Strict Rejections for Invalid Ratios & Edge Coordinates

  func testRejectsInvalidAspectRatiosAndPreservesStrictExactScaleChecks() throws {
    let manifest = makeStandard16CellManifest(displayScale: 2)

    // Neighbor 577x1277 has a valid common scale (~1.8996 rounds to 577x1277); outside ±0.5 px must fail.
    let validNeighbor = try renderStandardControls(widthPx: 577, heightPx: 1277, scale: 1.8996)
    let neighborReport = try GalleryMeasurements.measure(manifest: manifest, image: validNeighbor)
    XCTAssertEqual(neighborReport.scaleEvidence.derivation, .canvasBoundsIntersectionRounded)

    for (badW, badH) in [
      (576, 1277), (579, 1277), (578, 1275), (578, 1280), (608, 1346), (608, 1300),
    ] {
      let badImage = try makeRasterImage(width: badW, height: badH, rects: [])
      XCTAssertThrowsError(try GalleryMeasurements.measure(manifest: manifest, image: badImage)) {
        error in
        guard case GalleryMeasurementError.imageAspectRatioMismatch = error else {
          XCTFail("Expected imageAspectRatioMismatch for \(badW)x\(badH), got \(error)")
          return
        }
      }
    }

    // Sub-pixel cell collapsing to zero pixel width under a valid rounded scale must be rejected.
    let tinyCellManifest = GalleryPageManifest(
      pageID: "tiny-cell",
      templateID: "tiny-cell",
      title: "Tiny Cell",
      platform: "desktop",
      category: "buttons",
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 304,
      canvasHeightPt: 672,
      columns: 2,
      rows: 1,
      cellWidthPt: 152,
      cellHeightPt: 672,
      displayScale: nil,
      cells: [
        GalleryCellManifest(
          id: "tiny", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 0.1, heightPt: 672,
          platform: "desktop", category: "buttons", controlKind: "button",
          style: "plain", variant: "plain", state: "enabled", title: "T",
          summary: "Subpixel cell", controlSize: "regular")
      ]
    )
    let blank578 = try makeRasterImage(width: 578, height: 1277, rects: [])
    XCTAssertThrowsError(try GalleryMeasurements.measure(manifest: tinyCellManifest, image: blank578)) {
      XCTAssertEqual($0 as? GalleryMeasurementError, .nonIntegralCellPixelBounds(cellID: "tiny"))
    }

    // Non-uniform floating-point shared boundary (101.3333333333 + 202.6666666667 == 304) stays gapless.
    let splitX = 304.0 / 3.0
    let floatBoundaryManifest = GalleryPageManifest(
      pageID: "float-boundary",
      templateID: "float-boundary",
      title: "Float Boundary",
      platform: "desktop",
      category: "buttons",
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 304,
      canvasHeightPt: 672,
      columns: 2,
      rows: 1,
      cellWidthPt: 152,
      cellHeightPt: 672,
      displayScale: 1.9,
      cells: [
        GalleryCellManifest(
          id: "left", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: splitX, heightPt: 672,
          platform: "desktop", category: "buttons", controlKind: "button",
          style: "plain", variant: "plain", state: "enabled", title: "L",
          summary: "Left third", controlSize: "regular"),
        GalleryCellManifest(
          id: "right", row: 0, column: 1, xPt: splitX, yPt: 0, widthPt: 304.0 - splitX, heightPt: 672,
          platform: "desktop", category: "buttons", controlKind: "button",
          style: "plain", variant: "plain", state: "enabled", title: "R",
          summary: "Right two thirds", controlSize: "regular"),
      ]
    )
    let splitImg = try makeRasterImage(
      width: 578,
      height: 1277,
      rects: [
        (GalleryPixelRect(x: 40, y: 100, width: 60, height: 60), blue),
        (GalleryPixelRect(x: 300, y: 100, width: 60, height: 60), green),
      ]
    )
    let splitReport = try GalleryMeasurements.measure(manifest: floatBoundaryManifest, image: splitImg)
    XCTAssertEqual(splitReport.cells[0].cellRectPx.x, 0)
    XCTAssertEqual(splitReport.cells[0].cellRectPx.maxX, splitReport.cells[1].cellRectPx.x)
    XCTAssertEqual(splitReport.cells[1].cellRectPx.maxX, 578)
    XCTAssertTrue(splitReport.summary.allCellsMeasurable)
  }

  // MARK: - Portability Hygiene

  func testFractionalScaleFilesContainNoConditionalCompilationDirectives() throws {
    let packageRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    for relative in [
      "Sources/UIParity/GalleryMeasurements.swift",
      "Tests/UIParityTests/GalleryFractionalScaleTests.swift",
    ] {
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
