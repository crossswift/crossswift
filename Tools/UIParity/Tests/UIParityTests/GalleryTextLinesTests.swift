import CoreGraphics
import Foundation
import UIParity
import XCTest

final class GalleryTextLinesTests: XCTestCase {
  private let white: [UInt8] = [255, 255, 255, 255]
  private let black: [UInt8] = [0, 0, 0, 255]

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

  private func makeTextCell(
    id: String,
    row: Int,
    column: Int,
    xPt: Double,
    yPt: Double,
    widthPt: Double = 152,
    heightPt: Double = 84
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
      category: "content",
      controlKind: "text",
      style: "13pt;width:124;tail:full",
      variant: "text.tail",
      state: "full",
      title: id,
      summary: "Synthetic text cell \(id)",
      controlSize: "regular"
    )
  }

  private func makeManifest(
    appearance: String = "light",
    backgroundHex: String = "#FFFFFF",
    canvasWidthPt: Double = 304,
    canvasHeightPt: Double = 84,
    columns: Int = 2,
    rows: Int = 1,
    cellWidthPt: Double = 152,
    cellHeightPt: Double = 84,
    displayScale: Double? = 2,
    cells: [GalleryCellManifest]
  ) -> GalleryPageManifest {
    GalleryPageManifest(
      pageID: "desktop-text-tail-\(appearance)",
      templateID: "desktop-text-tail",
      title: "Desktop Multiline Text",
      platform: "desktop",
      category: "content",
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

  // MARK: - Fractional Scale (2x vs 1.5x and 2x vs ~1.9x)

  func testFractionalScale2xReferenceVs15xAnd19xTarget() throws {
    let manifest = makeManifest(
      canvasWidthPt: 304,
      canvasHeightPt: 168,
      columns: 2,
      rows: 2,
      cellWidthPt: 152,
      cellHeightPt: 84,
      displayScale: 2,
      cells: [
        makeTextCell(id: "desktop.text.tail.rich.full", row: 0, column: 0, xPt: 0, yPt: 0),
        makeTextCell(id: "desktop.text.tail.rich.twoLines", row: 0, column: 1, xPt: 152, yPt: 0),
        makeTextCell(id: "desktop.text.tail.blank.full", row: 1, column: 0, xPt: 0, yPt: 84),
        makeTextCell(id: "desktop.text.tail.blank.twoLines", row: 1, column: 1, xPt: 152, yPt: 84),
      ]
    )

    // Reference at 2x (608 x 336 px, cell 304 x 168 px):
    // Cell 0 ("rich.full"): 3 lines matching evidence/lines.csv geometry
    //   Line 1: [30, 259) px -> [15.0, 129.5] pt (width 114.5, center 72.25)
    //   Line 2: [28, 260) px -> [14.0, 130.0] pt (width 116.0, center 72.0)
    //   Line 3: [28, 94)  px -> [14.0, 47.0]  pt (width 33.0,  center 30.5)
    // Cell 1 ("rich.twoLines"): 2 lines
    //   Line 1: [30, 259) px -> [15.0, 129.5] pt
    //   Line 2: [28, 268) px -> [14.0, 134.0] pt
    let ref2x = try makeRasterImage(
      width: 608,
      height: 336,
      rects: [
        (GalleryPixelRect(x: 30, y: 20, width: 229, height: 18), black),
        (GalleryPixelRect(x: 28, y: 52, width: 232, height: 18), black),
        (GalleryPixelRect(x: 28, y: 84, width: 66, height: 18), black),
        (GalleryPixelRect(x: 304 + 30, y: 20, width: 229, height: 18), black),
        (GalleryPixelRect(x: 304 + 28, y: 52, width: 240, height: 18), black),
      ]
    )

    // Target at 1.5x (456 x 252 px, cell 228 x 126 px):
    // Cell 0:
    //   Line 1: [22, 194) px -> [14.6666..., 129.3333...] pt
    //   Line 2: [21, 191) px -> [14.0, 127.3333...] pt
    //   Line 3: [21, 70)  px -> [14.0, 46.6666...] pt
    // Cell 1:
    //   Line 1: [22, 194) px -> [14.6666..., 129.3333...] pt
    //   Line 2: [21, 197) px -> [14.0, 131.3333...] pt
    let tgt15x = try makeRasterImage(
      width: 456,
      height: 252,
      rects: [
        (GalleryPixelRect(x: 22, y: 15, width: 172, height: 14), black),
        (GalleryPixelRect(x: 21, y: 39, width: 170, height: 14), black),
        (GalleryPixelRect(x: 21, y: 63, width: 49, height: 14), black),
        (GalleryPixelRect(x: 228 + 22, y: 15, width: 172, height: 14), black),
        (GalleryPixelRect(x: 228 + 21, y: 39, width: 176, height: 14), black),
      ]
    )

    let rows = try GalleryTextLines.compare(manifest: manifest, reference: ref2x, target: tgt15x)
    // Blank cells emit no visible lines; 3 + 2 = 5 flat records.
    XCTAssertEqual(rows.count, 5)

    // Verify exact matches against evidence/lines.csv math.
    let r0 = rows[0]
    XCTAssertEqual(r0.cellID, "desktop.text.tail.rich.full")
    XCTAssertEqual(r0.line, 1)
    XCTAssertEqual(try XCTUnwrap(r0.leftDeltaPt), -1.0 / 3.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r0.rightDeltaPt), -1.0 / 6.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r0.widthDeltaPt), 1.0 / 6.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r0.centerDeltaPt), -0.25, accuracy: 1e-9)

    let r1 = rows[1]
    XCTAssertEqual(r1.cellID, "desktop.text.tail.rich.full")
    XCTAssertEqual(r1.line, 2)
    XCTAssertEqual(try XCTUnwrap(r1.leftDeltaPt), 0.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r1.rightDeltaPt), -8.0 / 3.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r1.widthDeltaPt), -8.0 / 3.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r1.centerDeltaPt), -4.0 / 3.0, accuracy: 1e-9)

    let r2 = rows[2]
    XCTAssertEqual(r2.cellID, "desktop.text.tail.rich.full")
    XCTAssertEqual(r2.line, 3)
    XCTAssertEqual(try XCTUnwrap(r2.leftDeltaPt), 0.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r2.rightDeltaPt), -1.0 / 3.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r2.widthDeltaPt), -1.0 / 3.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(r2.centerDeltaPt), -1.0 / 6.0, accuracy: 1e-9)

    // Also test HarmonyOS-style non-uniform rounded fractional scale (~1.9x: 578 x 319 px for 304 x 168 pt).
    let scale19 = 1.9
    let ref19Target = try makeRasterImage(
      width: 578,
      height: 319,
      rects: [
        (
          GalleryPixelRect(
            x: Int((15.0 * scale19).rounded()),
            y: Int((10.0 * scale19).rounded()),
            width: Int((114.5 * scale19).rounded()),
            height: Int((9.0 * scale19).rounded())
          ),
          black
        ),
        (
          GalleryPixelRect(
            x: Int((14.0 * scale19).rounded()),
            y: Int((26.0 * scale19).rounded()),
            width: Int((116.0 * scale19).rounded()),
            height: Int((9.0 * scale19).rounded())
          ),
          black
        ),
        (
          GalleryPixelRect(
            x: Int((14.0 * scale19).rounded()),
            y: Int((42.0 * scale19).rounded()),
            width: Int((33.0 * scale19).rounded()),
            height: Int((9.0 * scale19).rounded())
          ),
          black
        ),
      ]
    )

    let singleRowManifest = makeManifest(
      canvasWidthPt: 304,
      canvasHeightPt: 168,
      columns: 2,
      rows: 2,
      cellWidthPt: 152,
      cellHeightPt: 84,
      displayScale: 2,
      cells: [
        makeTextCell(id: "desktop.text.tail.rich.full", row: 0, column: 0, xPt: 0, yPt: 0),
        makeTextCell(id: "desktop.text.tail.empty", row: 0, column: 1, xPt: 152, yPt: 0),
      ]
    )
    let fractionalRows = try GalleryTextLines.compare(
      manifest: singleRowManifest, reference: ref2x, target: ref19Target)
    let richRows = fractionalRows.filter { $0.cellID == "desktop.text.tail.rich.full" }
    XCTAssertEqual(richRows.count, 3)
    for row in richRows {
      XCTAssertLessThan(abs(try XCTUnwrap(row.leftDeltaPt)), 0.75)
      XCTAssertLessThan(abs(try XCTUnwrap(row.rightDeltaPt)), 0.75)
      XCTAssertLessThan(abs(try XCTUnwrap(row.widthDeltaPt)), 0.75)
      XCTAssertLessThan(abs(try XCTUnwrap(row.centerDeltaPt)), 0.75)
    }
  }

  // MARK: - Split Row Masked by Whole-Cell Metrics

  func testSplitRowDeltaDetectedWhenMaskedByWholeCellMetrics() throws {
    let manifest = makeManifest(
      canvasWidthPt: 152,
      canvasHeightPt: 84,
      columns: 1,
      rows: 1,
      cellWidthPt: 152,
      cellHeightPt: 84,
      displayScale: 2,
      cells: [makeTextCell(id: "desktop.text.tail.masked", row: 0, column: 0, xPt: 0, yPt: 0)]
    )

    // Reference (2x, 304 x 168 px):
    //   Line 1: xPt [15, 130] (width 115, center 72.5)
    //   Line 2: xPt [15, 130] (width 115, center 72.5)
    // Target (2x, 304 x 168 px):
    //   Line 1: xPt [15, 130] (unchanged -> anchors whole-cell left/right/width/center!)
    //   Line 2: xPt [19, 110] (left +4 pt, right -20 pt, width -24 pt, center -8 pt)
    let ref = try makeRasterImage(
      width: 304,
      height: 168,
      rects: [
        (GalleryPixelRect(x: 30, y: 24, width: 230, height: 18), black),
        (GalleryPixelRect(x: 30, y: 60, width: 230, height: 18), black),
      ]
    )
    let tgt = try makeRasterImage(
      width: 304,
      height: 168,
      rects: [
        (GalleryPixelRect(x: 30, y: 24, width: 230, height: 18), black),
        (GalleryPixelRect(x: 38, y: 60, width: 182, height: 18), black),
      ]
    )

    // Confirm whole-cell geometry comparison masks the row-2 regression completely.
    let wholeCell = try GalleryMeasurements.compare(manifest: manifest, reference: ref, target: tgt)
    let wholeGeom = try XCTUnwrap(wholeCell.cells.first?.geometryComparison)
    XCTAssertEqual(wholeGeom.xPtDelta, 0, accuracy: 1e-9)
    XCTAssertEqual(wholeGeom.widthPtDelta, 0, accuracy: 1e-9)
    XCTAssertEqual(wholeGeom.centerOffsetXPtDelta, 0, accuracy: 1e-9)
    // Strict pixel difference still detects the changed pixels (existing strict behavior preserved).
    XCTAssertFalse(wholeCell.passed)
    XCTAssertGreaterThan(wholeCell.pixelDifference?.changedPixels ?? 0, 0)

    // Per-line comparison exposes the exact row-2 shift and shrink.
    let lines = try GalleryTextLines.compare(manifest: manifest, reference: ref, target: tgt)
    XCTAssertEqual(lines.count, 2)

    XCTAssertEqual(lines[0].line, 1)
    XCTAssertEqual(lines[0].leftDeltaPt, 0)
    XCTAssertEqual(lines[0].rightDeltaPt, 0)
    XCTAssertEqual(lines[0].widthDeltaPt, 0)
    XCTAssertEqual(lines[0].centerDeltaPt, 0)

    XCTAssertEqual(lines[1].line, 2)
    XCTAssertEqual(try XCTUnwrap(lines[1].leftDeltaPt), 4.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(lines[1].rightDeltaPt), -20.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(lines[1].widthDeltaPt), -24.0, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(lines[1].centerDeltaPt), -8.0, accuracy: 1e-9)
  }

  // MARK: - Blank Cells, Missing Cells & Unequal / Unmatched Bands

  func testBlankMissingAndUnequalLineBandsEmitNilDeltasSafely() throws {
    let manifest = makeManifest(
      canvasWidthPt: 304,
      canvasHeightPt: 168,
      columns: 2,
      rows: 2,
      cellWidthPt: 152,
      cellHeightPt: 84,
      displayScale: 1,
      cells: [
        makeTextCell(id: "cell.bothBlank", row: 0, column: 0, xPt: 0, yPt: 0),
        makeTextCell(id: "cell.refOnly", row: 0, column: 1, xPt: 152, yPt: 0),
        makeTextCell(id: "cell.refMore", row: 1, column: 0, xPt: 0, yPt: 84),
        makeTextCell(id: "cell.tgtMore", row: 1, column: 1, xPt: 152, yPt: 84),
      ]
    )

    let ref = try makeRasterImage(
      width: 304,
      height: 168,
      rects: [
        // cell.refOnly: 1 line
        (GalleryPixelRect(x: 152 + 10, y: 12, width: 50, height: 8), black),
        // cell.refMore: 3 lines
        (GalleryPixelRect(x: 10, y: 84 + 10, width: 80, height: 8), black),
        (GalleryPixelRect(x: 10, y: 84 + 26, width: 70, height: 8), black),
        (GalleryPixelRect(x: 10, y: 84 + 42, width: 30, height: 8), black),
        // cell.tgtMore: 1 line
        (GalleryPixelRect(x: 152 + 12, y: 84 + 10, width: 60, height: 8), black),
      ]
    )

    let tgt = try makeRasterImage(
      width: 304,
      height: 168,
      rects: [
        // cell.refOnly: blank in target
        // cell.refMore: 2 lines
        (GalleryPixelRect(x: 10, y: 84 + 10, width: 80, height: 8), black),
        (GalleryPixelRect(x: 12, y: 84 + 26, width: 66, height: 8), black),
        // cell.tgtMore: 2 lines
        (GalleryPixelRect(x: 152 + 12, y: 84 + 10, width: 60, height: 8), black),
        (GalleryPixelRect(x: 152 + 12, y: 84 + 26, width: 40, height: 8), black),
      ]
    )

    let results = try GalleryTextLines.compare(manifest: manifest, reference: ref, target: tgt)
    XCTAssertTrue(results.filter { $0.cellID == "cell.bothBlank" }.isEmpty)

    let refOnly = results.filter { $0.cellID == "cell.refOnly" }
    XCTAssertEqual(refOnly.count, 1)
    XCTAssertEqual(refOnly[0].line, 1)
    XCTAssertEqual(refOnly[0].referenceLeftPt, 10)
    XCTAssertEqual(refOnly[0].referenceRightPt, 60)
    XCTAssertNil(refOnly[0].targetLeftPt)
    XCTAssertNil(refOnly[0].targetRightPt)
    XCTAssertNil(refOnly[0].leftDeltaPt)
    XCTAssertNil(refOnly[0].rightDeltaPt)
    XCTAssertNil(refOnly[0].widthDeltaPt)
    XCTAssertNil(refOnly[0].centerDeltaPt)

    let refMore = results.filter { $0.cellID == "cell.refMore" }
    XCTAssertEqual(refMore.count, 3)
    XCTAssertEqual(refMore[0].centerDeltaPt, 0)
    XCTAssertEqual(refMore[1].leftDeltaPt, 2)
    XCTAssertEqual(refMore[1].rightDeltaPt, -2)
    XCTAssertEqual(refMore[1].widthDeltaPt, -4)
    XCTAssertEqual(refMore[1].centerDeltaPt, 0)
    XCTAssertEqual(refMore[2].line, 3)
    XCTAssertEqual(refMore[2].referenceLeftPt, 10)
    XCTAssertEqual(refMore[2].referenceRightPt, 40)
    XCTAssertNil(refMore[2].targetLeftPt)
    XCTAssertNil(refMore[2].centerDeltaPt)
    XCTAssertNil(refMore[2].widthDeltaPt)

    let tgtMore = results.filter { $0.cellID == "cell.tgtMore" }
    XCTAssertEqual(tgtMore.count, 2)
    XCTAssertEqual(tgtMore[0].centerDeltaPt, 0)
    XCTAssertEqual(tgtMore[1].line, 2)
    XCTAssertNil(tgtMore[1].referenceLeftPt)
    XCTAssertNil(tgtMore[1].referenceRightPt)
    XCTAssertEqual(tgtMore[1].targetLeftPt, 12)
    XCTAssertEqual(tgtMore[1].targetRightPt, 52)
    XCTAssertNil(tgtMore[1].leftDeltaPt)
    XCTAssertNil(tgtMore[1].rightDeltaPt)
    XCTAssertNil(tgtMore[1].widthDeltaPt)
    XCTAssertNil(tgtMore[1].centerDeltaPt)

    // Missing cells across separate manifests / pre-measured arrays are paired safely by cellID.
    let refManifest = makeManifest(
      canvasWidthPt: 152, canvasHeightPt: 84, columns: 1, rows: 1,
      displayScale: 1,
      cells: [makeTextCell(id: "only.in.ref", row: 0, column: 0, xPt: 0, yPt: 0)])
    let tgtManifest = makeManifest(
      canvasWidthPt: 152, canvasHeightPt: 84, columns: 1, rows: 1,
      displayScale: 1,
      cells: [makeTextCell(id: "only.in.tgt", row: 0, column: 0, xPt: 0, yPt: 0)])
    let oneLineImg = try makeRasterImage(
      width: 152, height: 84,
      rects: [(GalleryPixelRect(x: 10, y: 20, width: 40, height: 10), black)])

    let missingCellDiff = try GalleryTextLines.compare(
      referenceManifest: refManifest, reference: oneLineImg,
      targetManifest: tgtManifest, target: oneLineImg)
    XCTAssertEqual(missingCellDiff.count, 2)
    XCTAssertEqual(missingCellDiff[0].cellID, "only.in.ref")
    XCTAssertNil(missingCellDiff[0].centerDeltaPt)
    XCTAssertNil(missingCellDiff[0].targetLeftPt)
    XCTAssertEqual(missingCellDiff[1].cellID, "only.in.tgt")
    XCTAssertNil(missingCellDiff[1].centerDeltaPt)
    XCTAssertNil(missingCellDiff[1].referenceLeftPt)

    // Codable round-trip & explicit null serialization for unmatched deltas.
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let encoded = try encoder.encode(results)
    let jsonText = try XCTUnwrap(String(data: encoded, encoding: .utf8))
    XCTAssertTrue(jsonText.contains("\"centerDeltaPt\" : null"))
    XCTAssertTrue(jsonText.contains("\"widthDeltaPt\" : null"))
    XCTAssertEqual(try JSONDecoder().decode([GalleryTextLineComparison].self, from: encoded), results)
  }

  // MARK: - Dots, Punctuation & Descenders Not Double-Counted

  func testDotsPunctuationAndDescendersAreNotDoubleCountedAsSeparateLines() throws {
    let manifest = makeManifest(
      canvasWidthPt: 304,
      canvasHeightPt: 168,
      columns: 2,
      rows: 2,
      cellWidthPt: 152,
      cellHeightPt: 84,
      displayScale: 2,
      cells: [
        makeTextCell(id: "cell.dotAndDescender", row: 0, column: 0, xPt: 0, yPt: 0),
        makeTextCell(id: "cell.twoLinesWithFragments", row: 0, column: 1, xPt: 152, yPt: 0),
        makeTextCell(id: "cell.exclamation", row: 1, column: 0, xPt: 0, yPt: 84),
        makeTextCell(id: "cell.headingAndSubtitle", row: 1, column: 1, xPt: 152, yPt: 84),
      ]
    )

    // All coordinates at 2x (304 x 168 px per cell; 1 pt = 2 px).
    let img = try makeRasterImage(
      width: 608,
      height: 336,
      rects: [
        // Cell 0 (single line "ijg"):
        //   i/j dot above: y = [20, 23) px (1.5 pt tall), gap 3 px (1.5 pt)
        //   x-height body: y = [26, 40) px (7.0 pt tall), x = [28, 120) px
        //   detached descender tail below: gap 2 px (1.0 pt), y = [42, 46) px (2.0 pt tall), x = [110, 124) px
        (GalleryPixelRect(x: 24, y: 20, width: 4, height: 3), black),
        (GalleryPixelRect(x: 28, y: 26, width: 92, height: 14), black),
        (GalleryPixelRect(x: 110, y: 42, width: 14, height: 4), black),

        // Cell 1 (two lines where line 1 has detached descender and line 2 has detached i-dot):
        //   Line 1 body: y = [20, 36) px (8 pt), descender gap 2 px (1 pt), y = [38, 42) px (2 pt)
        //   Inter-line gap: 5 px (2.5 pt) -> y = 47
        //   Line 2 i-dot: y = [47, 50) px (1.5 pt), dot gap 3 px (1.5 pt)
        //   Line 2 body: y = [53, 67) px (7 pt)
        (GalleryPixelRect(x: 304 + 20, y: 20, width: 140, height: 16), black),
        (GalleryPixelRect(x: 304 + 60, y: 38, width: 12, height: 4), black),
        (GalleryPixelRect(x: 304 + 24, y: 47, width: 4, height: 3), black),
        (GalleryPixelRect(x: 304 + 20, y: 53, width: 100, height: 14), black),

        // Cell 2 (single line punctuation "!" with top stroke + bottom dot):
        //   Top stroke: y = [168 + 20, 168 + 34) px (7 pt), gap 3 px (1.5 pt)
        //   Bottom dot: y = [168 + 37, 168 + 40) px (1.5 pt)
        (GalleryPixelRect(x: 40, y: 168 + 20, width: 4, height: 14), black),
        (GalleryPixelRect(x: 40, y: 168 + 37, width: 4, height: 3), black),

        // Cell 3 (large 24pt heading + 8pt subtitle separated by 5pt gap MUST stay 2 lines):
        (GalleryPixelRect(x: 304 + 20, y: 168 + 16, width: 180, height: 48), black),
        (GalleryPixelRect(x: 304 + 20, y: 168 + 74, width: 120, height: 16), black),
      ]
    )

    let measured = try GalleryTextLines.measure(manifest: manifest, image: img)
    let byID = Dictionary(uniqueKeysWithValues: measured.map { ($0.cellID, $0.lines) })

    // Cell 0: dot + body + detached descender collapse to 1 line spanning union [24, 124) px = [12, 62] pt.
    let c0 = try XCTUnwrap(byID["cell.dotAndDescender"])
    XCTAssertEqual(c0.count, 1)
    XCTAssertEqual(c0[0].leftPt, 12.0, accuracy: 1e-9)
    XCTAssertEqual(c0[0].rightPt, 62.0, accuracy: 1e-9)
    XCTAssertEqual(c0[0].widthPt, 50.0, accuracy: 1e-9)
    XCTAssertEqual(c0[0].centerPt, 37.0, accuracy: 1e-9)

    // Cell 1: exactly 2 lines (descender attaches to line 1, dot attaches to line 2).
    let c1 = try XCTUnwrap(byID["cell.twoLinesWithFragments"])
    XCTAssertEqual(c1.count, 2)
    XCTAssertEqual(c1[0].leftPt, 10.0, accuracy: 1e-9)
    XCTAssertEqual(c1[0].rightPt, 80.0, accuracy: 1e-9)
    XCTAssertEqual(c1[1].leftPt, 10.0, accuracy: 1e-9)
    XCTAssertEqual(c1[1].rightPt, 60.0, accuracy: 1e-9)

    // Cell 2: exclamation mark is 1 line, not 2.
    XCTAssertEqual(byID["cell.exclamation"]?.count, 1)

    // Cell 3: large heading + smaller subtitle remain 2 distinct lines.
    XCTAssertEqual(byID["cell.headingAndSubtitle"]?.count, 2)
  }

  // MARK: - Colored Foreground Text (Channel Threshold 1)

  func testColoredForegroundTextDetectedAtChannelThresholdOneOnLightAndDark() throws {
    // Light background #FFFFFF:
    //   Line 1: faint pastel yellow [255, 255, 254] (channel delta == 1; luma diff ~0.0003 << 0.05!)
    //   Line 2: bright yellow [255, 255, 220] (channel delta == 35; luma diff ~0.01 < 0.05!)
    let lightManifest = makeManifest(
      appearance: "light",
      backgroundHex: "#FFFFFF",
      canvasWidthPt: 100,
      canvasHeightPt: 60,
      columns: 1,
      rows: 1,
      cellWidthPt: 100,
      cellHeightPt: 60,
      displayScale: 1,
      cells: [
        makeTextCell(id: "light.colored", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 100, heightPt: 60)
      ]
    )
    let deltaOneTint: [UInt8] = [255, 255, 254, 255]
    let pastelYellow: [UInt8] = [255, 255, 220, 255]

    let lightRef = try makeRasterImage(
      width: 100,
      height: 60,
      background: white,
      rects: [
        (GalleryPixelRect(x: 10, y: 10, width: 40, height: 8), deltaOneTint),
        (GalleryPixelRect(x: 12, y: 30, width: 50, height: 8), pastelYellow),
      ]
    )
    let lightTgt = try makeRasterImage(
      width: 100,
      height: 60,
      background: white,
      rects: [
        (GalleryPixelRect(x: 12, y: 10, width: 44, height: 8), deltaOneTint),
        (GalleryPixelRect(x: 12, y: 30, width: 40, height: 8), pastelYellow),
      ]
    )

    let lightDiff = try GalleryTextLines.compare(
      manifest: lightManifest, reference: lightRef, target: lightTgt)
    XCTAssertEqual(lightDiff.count, 2)
    XCTAssertEqual(lightDiff[0].leftDeltaPt, 2.0)
    XCTAssertEqual(lightDiff[0].rightDeltaPt, 6.0)
    XCTAssertEqual(lightDiff[0].widthDeltaPt, 4.0)
    XCTAssertEqual(lightDiff[0].centerDeltaPt, 4.0)
    XCTAssertEqual(lightDiff[1].leftDeltaPt, 0.0)
    XCTAssertEqual(lightDiff[1].rightDeltaPt, -10.0)
    XCTAssertEqual(lightDiff[1].widthDeltaPt, -10.0)
    XCTAssertEqual(lightDiff[1].centerDeltaPt, -5.0)

    // Higher explicit threshold excludes the delta-1 line while preserving the delta-35 line.
    let stricter = try GalleryTextLines.compare(
      manifest: lightManifest,
      reference: lightRef,
      target: lightTgt,
      options: GalleryMeasurementOptions(foregroundDeltaThreshold: 2)
    )
    XCTAssertEqual(stricter.count, 1)
    XCTAssertEqual(stricter[0].widthDeltaPt, -10.0)

    // Dark background #000000 with very dark blue [0, 0, 1] (channel delta == 1; luma ~0.0003).
    let darkManifest = makeManifest(
      appearance: "dark",
      backgroundHex: "#000000",
      canvasWidthPt: 100,
      canvasHeightPt: 40,
      columns: 1,
      rows: 1,
      cellWidthPt: 100,
      cellHeightPt: 40,
      displayScale: 1,
      cells: [
        makeTextCell(id: "dark.colored", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 100, heightPt: 40)
      ]
    )
    let darkBlueDeltaOne: [UInt8] = [0, 0, 1, 255]
    let darkRef = try makeRasterImage(
      width: 100,
      height: 40,
      background: black,
      rects: [(GalleryPixelRect(x: 10, y: 12, width: 30, height: 8), darkBlueDeltaOne)]
    )
    let darkTgt = try makeRasterImage(
      width: 100,
      height: 40,
      background: black,
      rects: [(GalleryPixelRect(x: 15, y: 12, width: 30, height: 8), darkBlueDeltaOne)]
    )
    let darkDiff = try GalleryTextLines.compare(
      manifest: darkManifest, reference: darkRef, target: darkTgt)
    XCTAssertEqual(darkDiff.count, 1)
    XCTAssertEqual(darkDiff[0].leftDeltaPt, 5.0)
    XCTAssertEqual(darkDiff[0].rightDeltaPt, 5.0)
    XCTAssertEqual(darkDiff[0].widthDeltaPt, 0.0)
    XCTAssertEqual(darkDiff[0].centerDeltaPt, 5.0)
  }

  // MARK: - Portability Hygiene

  func testGalleryTextLinesFilesContainNoConditionalCompilationDirectives() throws {
    let packageRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    for relative in [
      "Sources/UIParity/GalleryTextLines.swift",
      "Tests/UIParityTests/GalleryTextLinesTests.swift",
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

extension GalleryTextLinesTests {
  func testSameJoinedBandsCannotCertifyTwoLinesAndUnknownLabelCannotPass() throws {
    let manifest = makeManifest(canvasWidthPt: 152, columns: 1, cells: [
      makeTextCell(id: "sample", row: 0, column: 0, xPt: 0, yPt: 0)
    ])
    let ref = try makeRasterImage(width: 304, height: 168, rects: [
      (.init(x: 30, y: 32, width: 88, height: 44), black)
    ])
    // Simulated connected ink, 2 pixels wider at 2x and centered. Both images have
    // one continuous band, so a two-line assertion must remain unverified.
    let target = try makeRasterImage(width: 304, height: 168, rects: [
      (.init(x: 29, y: 32, width: 90, height: 44), [24, 24, 24, 255])
    ])
    let (page, lines) = try GalleryMeasurements.compareWithLines(
      manifest: manifest, reference: ref, target: target)
    XCTAssertEqual(page, try GalleryMeasurements.compare(manifest: manifest, reference: ref, target: target))
    XCTAssertFalse(page.passed)
    XCTAssertEqual(lines.count, 1)
    let rules = """
      {
        "schemaVersion": 1, "platform": "linux", "backend": "native", "appearance": "light",
        "activity": "inactive", "scale": 2, "sourceRevision": "", "build": {},
        "centerPt": 1, "allowSimulatedReference": false,
        "samples": {"sample":{"expectedText":"Title\\nLine","lineCenterPt":1,"visibleBands":2,
                              "widthPt":0.5,"representativeColor":10}}
      }
      """
    let policy = try JSONDecoder().decode(GalleryAcceptancePolicy.self, from: Data(rules.utf8))
    let diagnostics = ControlDiagnosticsReport(
      host: ControlHostDiagnostics(requestedBackend: "native", actualBackend: "native",
        backendFellBack: false, diagnosticsValid: true, mounted: true, isVisible: true,
        hostWindowFocused: false),
      summary: ControlDiagnosticsReport.recomputeSummary(for: []), nodes: [])
    let cell = try XCTUnwrap(GalleryAcceptance.evaluate(
      comparison: page, lines: lines, policy: policy, diagnostics: diagnostics, labels: nil).first)
    XCTAssertEqual(cell.position, .passed)
    XCTAssertEqual(cell.size, .failed)
    XCTAssertEqual(cell.color, .failed)
    XCTAssertEqual(cell.linePosition, .unverified)
    XCTAssertEqual(cell.content, .unverified)
    XCTAssertEqual(cell.verdict, .failed)
  }
}
