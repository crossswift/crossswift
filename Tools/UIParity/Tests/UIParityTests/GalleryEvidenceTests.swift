import CoreGraphics
import Foundation
import ImageIO
import UIParity
import XCTest

final class GalleryEvidenceTests: XCTestCase {
  private let white: [UInt8] = [255, 255, 255, 255]
  private let black: [UInt8] = [0, 0, 0, 255]
  private let blue: [UInt8] = [0, 122, 255, 255]
  private let blueOffByOne: [UInt8] = [0, 122, 254, 255]
  private let green: [UInt8] = [52, 199, 89, 255]
  private let semiRed: [UInt8] = [255, 0, 0, 128]

  private let hostForeground = GalleryWindowActivity(
    requested: "active", effective: "active", isSimulated: false, mode: "host-foreground")
  private let hostInactive = GalleryWindowActivity(
    requested: "inactive", effective: "inactive", isSimulated: false, mode: "host-inactive-window")
  private let simulatedActive = GalleryWindowActivity(
    requested: "active", effective: "active", isSimulated: true, mode: "simulated-control-active-state")
  private let unknownWindowActivity = GalleryWindowActivity(
    requested: "unknown", effective: "unknown", isSimulated: false, mode: "unknown")

  // MARK: - Fixture Helpers

  private func makeTempRoot(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-evidence-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func makeImage(width: Int, height: Int, pixel: (Int, Int) -> [UInt8]) throws -> CGImage {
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

  private func makeTwoCellImage(
    scale: Double,
    background: [UInt8],
    leftColor: [UInt8],
    rightColor: [UInt8],
    canvasWidthPt: Double = 80,
    pixelOverride: ((Int, Int) -> [UInt8]?)? = nil
  ) throws -> CGImage {
    let width = Int((canvasWidthPt * scale).rounded())
    let height = Int((40.0 * scale).rounded())
    let cellW = Int((40.0 * scale).rounded())
    let x0 = Int((10.0 * scale).rounded())
    let x1 = Int((30.0 * scale).rounded())
    let y0 = Int((10.0 * scale).rounded())
    let y1 = Int((30.0 * scale).rounded())
    return try makeImage(width: width, height: height) { x, y in
      if let custom = pixelOverride?(x, y) { return custom }
      if x < cellW {
        return (x0..<x1).contains(x) && (y0..<y1).contains(y) ? leftColor : background
      } else if x < cellW * 2 {
        let lx = x - cellW
        return (x0..<x1).contains(lx) && (y0..<y1).contains(y) ? rightColor : background
      }
      return background
    }
  }

  private func makeCell(
    id: String,
    row: Int = 0,
    column: Int,
    widthPt: Double = 40,
    heightPt: Double = 40,
    platform: String = "mobile"
  ) -> GalleryCellManifest {
    GalleryCellManifest(
      id: id,
      row: row,
      column: column,
      xPt: Double(column) * widthPt,
      yPt: Double(row) * heightPt,
      widthPt: widthPt,
      heightPt: heightPt,
      platform: platform,
      category: "buttons",
      controlKind: "button",
      style: "borderedProminent",
      variant: "borderedProminent",
      state: "enabled",
      title: "Action",
      summary: "Synthetic evidence cell \(id)",
      controlSize: "regular"
    )
  }

  private func makeManifest(
    pageID: String,
    templateID: String = "mobile-buttons",
    platform: String = "mobile",
    appearance: String = "light",
    backgroundHex: String? = nil,
    canvasWidthPt: Double = 80,
    canvasHeightPt: Double = 40,
    columns: Int = 2,
    rows: Int = 1,
    cellWidthPt: Double = 40,
    cellHeightPt: Double = 40,
    displayScale: Double? = 2,
    cells: [GalleryCellManifest]? = nil
  ) -> GalleryPageManifest {
    let resolvedBG = backgroundHex ?? (appearance == "dark" ? "#000000" : "#FFFFFF")
    let resolvedCells =
      cells
      ?? [
        makeCell(
          id: "\(pageID).c0", row: 0, column: 0,
          widthPt: cellWidthPt, heightPt: cellHeightPt, platform: platform),
        makeCell(
          id: "\(pageID).c1", row: 0, column: 1,
          widthPt: cellWidthPt, heightPt: cellHeightPt, platform: platform),
      ]
    return GalleryPageManifest(
      schemaVersion: 1,
      pageID: pageID,
      templateID: templateID,
      title: "Evidence Page \(pageID)",
      platform: platform,
      category: "buttons",
      appearance: appearance,
      backgroundHex: resolvedBG,
      canvasWidthPt: canvasWidthPt,
      canvasHeightPt: canvasHeightPt,
      columns: columns,
      rows: rows,
      cellWidthPt: cellWidthPt,
      cellHeightPt: cellHeightPt,
      displayScale: displayScale,
      cells: resolvedCells
    )
  }

  private func writeManifest(
    _ manifest: GalleryPageManifest,
    stem: String,
    windowActivity: GalleryWindowActivity? = nil,
    in directory: URL
  ) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let baseData = try encoder.encode(manifest)
    let outData: Data
    if let windowActivity {
      var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
      obj["windowActivity"] = try JSONSerialization.jsonObject(
        with: try encoder.encode(windowActivity))
      outData = try JSONSerialization.data(
        withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
    } else {
      outData = baseData
    }
    try outData.write(to: directory.appendingPathComponent("\(stem)-manifest.json"))
  }

  private func writePageBundle(
    manifest: GalleryPageManifest,
    stem: String,
    windowActivity: GalleryWindowActivity? = nil,
    frames: [CGImage],
    in directory: URL
  ) throws {
    try writeManifest(manifest, stem: stem, windowActivity: windowActivity, in: directory)
    for (index, img) in frames.enumerated() {
      try PortableChartLocator.pngData(for: img).write(
        to: directory.appendingPathComponent("\(stem)-screen-\(index).png"))
    }
  }

  private func runBatchAndBuildMatrix(
    root: URL,
    refDir: URL,
    tgtDir: URL,
    repDir: URL
  ) throws -> (GalleryBatchReport, GalleryMatrixReport, URL) {
    let report = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)
    let batchFile = root.appendingPathComponent("batch.json")
    try report.jsonData(prettyPrinted: true).write(to: batchFile)
    let matrix = try GalleryMatrix.build(
      referenceDirectory: refDir, batchReport: batchFile, reportDirectory: repDir)
    return (report, matrix, batchFile)
  }

  private func parseRFC4180(_ csv: String) throws -> [[String]] {
    var records: [[String]] = []
    var row: [String] = []
    var field = ""
    var inQuotes = false
    let chars = Array(csv.unicodeScalars)
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if inQuotes {
        if c == "\"" {
          if i + 1 < chars.count && chars[i + 1] == "\"" {
            field.append("\"")
            i += 2
          } else {
            inQuotes = false
            i += 1
          }
        } else {
          field.unicodeScalars.append(c)
          i += 1
        }
      } else if c == "\"" {
        XCTAssertTrue(field.isEmpty)
        inQuotes = true
        i += 1
      } else if c == "," {
        row.append(field)
        field = ""
        i += 1
      } else if c == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" {
        row.append(field)
        records.append(row)
        row = []
        field = ""
        i += 2
      } else {
        field.unicodeScalars.append(c)
        i += 1
      }
    }
    XCTAssertFalse(inQuotes)
    XCTAssertTrue(field.isEmpty && row.isEmpty)
    return records
  }

  private func rowDict(_ records: [[String]], index: Int) -> [String: String] {
    Dictionary(uniqueKeysWithValues: zip(records[0], records[index]))
  }

  // MARK: - 1. Raw Pass vs Strict Evidence & Real Match vs Simulated Match Disclosure

  func testSeparatesRawPassFromStrictEvidenceAndDisclosesRealVsSimulatedMatches() throws {
    let root = try makeTempRoot("real-vs-simulated")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let lightImg = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: green)
    let oneCellDiffImg = try makeTwoCellImage(
      scale: 2, background: white, leftColor: blue, rightColor: green
    ) { x, y in
      (x == 100 && y == 30) ? self.blueOffByOne : nil
    }

    // p1: real match (active host-foreground vs active host-foreground), identical pixels -> strict real-match pass.
    let m1 = makeManifest(pageID: "p1-real-match-pass", displayScale: 2)
    try writePageBundle(
      manifest: m1, stem: "p1", windowActivity: hostForeground,
      frames: [lightImg, lightImg, lightImg], in: refDir)
    try writePageBundle(
      manifest: m1, stem: "p1", windowActivity: hostForeground,
      frames: [lightImg, lightImg, lightImg], in: tgtDir)

    // p2: simulated match (host-foreground active vs simulated-control-active-state active), identical pixels.
    let m2 = makeManifest(pageID: "p2-simulated-match-pass", displayScale: 2)
    try writePageBundle(
      manifest: m2, stem: "p2", windowActivity: hostForeground,
      frames: [lightImg, lightImg, lightImg], in: refDir)
    try writePageBundle(
      manifest: m2, stem: "p2-simulated-active", windowActivity: simulatedActive,
      frames: [lightImg, lightImg, lightImg], in: tgtDir)

    // p3: real match, cell 0 identical + cell 1 pixel diff -> admissible evidence, page fails, 1 cell credibly passes.
    let m3 = makeManifest(pageID: "p3-real-match-partial-diff", displayScale: 2)
    try writePageBundle(
      manifest: m3, stem: "p3", windowActivity: hostForeground,
      frames: [lightImg, lightImg, lightImg], in: refDir)
    try writePageBundle(
      manifest: m3, stem: "p3", windowActivity: hostForeground,
      frames: [oneCellDiffImg, oneCellDiffImg, oneCellDiffImg], in: tgtDir)

    let (report, matrix, _) = try runBatchAndBuildMatrix(
      root: root, refDir: refDir, tgtDir: tgtDir, repDir: repDir)

    // Original raw stats preserved.
    XCTAssertFalse(report.passed)
    XCTAssertEqual(report.summary.passedPages, 2)
    XCTAssertEqual(report.summary.passedCells, 5)

    // Strict evidence summary.
    let ev = report.strictEvidence
    XCTAssertEqual(report.summary.strictEvidence, ev)
    XCTAssertEqual(ev.totalPages, 3)
    XCTAssertEqual(ev.totalCells, 6)
    XCTAssertEqual(ev.rawPassedPages, 2)
    XCTAssertEqual(ev.rawPassedCells, 5)
    XCTAssertEqual(ev.sameScalePages, 3)
    XCTAssertEqual(ev.completePixelPages, 3)
    XCTAssertEqual(ev.noUnverifiedItemPages, 3)
    XCTAssertEqual(ev.validWindowActivityPages, 3)
    XCTAssertEqual(ev.realMatchWindowActivityPages, 2)
    XCTAssertEqual(ev.simulatedMatchWindowActivityPages, 1)
    XCTAssertEqual(ev.mismatchedWindowActivityPages, 0)
    XCTAssertEqual(ev.missingWindowActivityPages, 0)
    XCTAssertEqual(ev.invalidWindowActivityPages, 0)
    XCTAssertEqual(ev.strictAdmissiblePages, 3)
    XCTAssertEqual(ev.strictAdmissibleRealMatchPages, 2)
    XCTAssertEqual(ev.strictAdmissibleSimulatedMatchPages, 1)
    XCTAssertEqual(ev.strictAdmissibleCells, 6)
    XCTAssertEqual(ev.strictCrediblePassedPages, 2)
    XCTAssertEqual(ev.strictRealMatchPassedPages, 1)
    XCTAssertEqual(ev.strictSimulatedMatchPassedPages, 1)
    XCTAssertEqual(ev.strictCrediblePassedCells, 5)
    XCTAssertEqual(ev.strictRealMatchPassedCells, 3)
    XCTAssertEqual(ev.strictSimulatedMatchPassedCells, 2)
    XCTAssertFalse(ev.strictAllPassed)
    XCTAssertFalse(ev.strictRealMatchAllPassed)

    // Per-page strict evidence checks.
    let p1 = report.pages[0].strictEvidence
    XCTAssertEqual(p1.windowActivityMatchKind, .realMatch)
    XCTAssertTrue(p1.isRealMatch)
    XCTAssertFalse(p1.isSimulatedMatch)
    XCTAssertTrue(p1.isStrictlyAdmissible)
    XCTAssertTrue(p1.strictCrediblePassed)
    XCTAssertTrue(p1.strictRealMatchPassed)
    XCTAssertFalse(p1.strictSimulatedMatchPassed)
    XCTAssertEqual(p1.disqualificationReasons, [])

    let p2 = report.pages[1].strictEvidence
    XCTAssertEqual(p2.windowActivityMatchKind, .simulatedMatch)
    XCTAssertFalse(p2.isRealMatch)
    XCTAssertTrue(p2.isSimulatedMatch)
    XCTAssertTrue(p2.isStrictlyAdmissible)
    XCTAssertTrue(p2.strictCrediblePassed)
    XCTAssertFalse(p2.strictRealMatchPassed)
    XCTAssertTrue(p2.strictSimulatedMatchPassed)
    XCTAssertEqual(p2.disqualificationReasons, [])

    let p3 = report.pages[2].strictEvidence
    XCTAssertEqual(p3.windowActivityMatchKind, .realMatch)
    XCTAssertTrue(p3.isStrictlyAdmissible)
    XCTAssertFalse(p3.strictCrediblePassed)
    XCTAssertEqual(p3.strictAdmissibleCells, 2)
    XCTAssertEqual(p3.strictCrediblePassedCells, 1)
    XCTAssertEqual(p3.strictRealMatchPassedCells, 1)

    // Matrix summary matches batch cell counts identically.
    let mSummary = matrix.strictEvidenceSummary
    XCTAssertEqual(mSummary.totalRows, 6)
    XCTAssertEqual(mSummary.rawPassedRows, ev.rawPassedCells)
    XCTAssertEqual(mSummary.strictAdmissibleRows, ev.strictAdmissibleCells)
    XCTAssertEqual(mSummary.strictCrediblePassedRows, ev.strictCrediblePassedCells)
    XCTAssertEqual(mSummary.strictRealMatchPassedRows, ev.strictRealMatchPassedCells)
    XCTAssertEqual(mSummary.strictSimulatedMatchPassedRows, ev.strictSimulatedMatchPassedCells)
    XCTAssertEqual(mSummary.realMatchWindowActivityRows, 4)
    XCTAssertEqual(mSummary.simulatedMatchWindowActivityRows, 2)

    let records = try parseRFC4180(matrix.csvString())
    let rReal = rowDict(records, index: 1)
    XCTAssertEqual(rReal["window_activity_match_kind"], "real-match")
    XCTAssertEqual(rReal["strict_credible_passed"], "true")
    XCTAssertEqual(rReal["strict_real_match_passed"], "true")
    XCTAssertEqual(rReal["strict_simulated_match_passed"], "false")

    let rSim = rowDict(records, index: 3)
    XCTAssertEqual(rSim["window_activity_match_kind"], "simulated-match")
    XCTAssertEqual(rSim["strict_credible_passed"], "true")
    XCTAssertEqual(rSim["strict_real_match_passed"], "false")
    XCTAssertEqual(rSim["strict_simulated_match_passed"], "true")

    // Verify batch with only simulated match has strictAllPassed == true but strictRealMatchAllPassed == false.
    let simOnlyRoot = try makeTempRoot("sim-only")
    defer { try? FileManager.default.removeItem(at: simOnlyRoot) }
    let simRef = simOnlyRoot.appendingPathComponent("ref", isDirectory: true)
    let simTgt = simOnlyRoot.appendingPathComponent("tgt", isDirectory: true)
    let simRep = simOnlyRoot.appendingPathComponent("rep", isDirectory: true)
    try FileManager.default.createDirectory(at: simRef, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: simTgt, withIntermediateDirectories: true)
    try writePageBundle(
      manifest: m2, stem: "p2", windowActivity: hostForeground,
      frames: [lightImg, lightImg, lightImg], in: simRef)
    try writePageBundle(
      manifest: m2, stem: "p2-simulated-active", windowActivity: simulatedActive,
      frames: [lightImg, lightImg, lightImg], in: simTgt)
    let simReport = try GalleryBatch.run(
      referenceDirectory: simRef, targetDirectory: simTgt, reportDirectory: simRep)
    XCTAssertTrue(simReport.strictEvidence.strictAllPassed)
    XCTAssertFalse(simReport.strictEvidence.strictRealMatchAllPassed)
    XCTAssertEqual(simReport.strictEvidence.strictSimulatedMatchPassedPages, 1)
    XCTAssertEqual(simReport.strictEvidence.strictRealMatchPassedPages, 0)
  }

  // MARK: - 2. Strict Condition Checks: Cross-Scale, Incomplete Pixels, Unverified Items, Outside Overflow

  func testStrictConditionsRejectCrossScaleIncompletePixelsClippingOverflowAndUnverifiedItems() throws {
    let root = try makeTempRoot("strict-conditions")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img1x = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    let img2x = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: green)
    let img15x = try makeTwoCellImage(scale: 1.5, background: white, leftColor: blue, rightColor: green)

    // (a) Cross-scale (2x vs 1.5x) with valid real-match window activity.
    let mCrossRef = makeManifest(pageID: "c1-cross-scale", displayScale: 2)
    let mCrossTgt = makeManifest(pageID: "c1-cross-scale", displayScale: 1.5)
    try writePageBundle(
      manifest: mCrossRef, stem: "c1", windowActivity: hostForeground,
      frames: [img2x, img2x, img2x], in: refDir)
    try writePageBundle(
      manifest: mCrossTgt, stem: "c1", windowActivity: hostForeground,
      frames: [img15x, img15x, img15x], in: tgtDir)

    // (b1) Edge-clipped cell (cell 1 touches right edge x == 79) on same scale with identical pixels.
    let clippedImg = try makeTwoCellImage(
      scale: 1, background: white, leftColor: blue, rightColor: green
    ) { x, y in
      (x >= 60 && (10..<30).contains(y)) ? self.green : nil
    }
    let mClipped = makeManifest(pageID: "c2-edge-clipped", displayScale: 1)
    try writePageBundle(
      manifest: mClipped, stem: "c2", windowActivity: hostForeground,
      frames: [clippedImg, clippedImg, clippedImg], in: refDir)
    try writePageBundle(
      manifest: mClipped, stem: "c2", windowActivity: hostForeground,
      frames: [clippedImg, clippedImg, clippedImg], in: tgtDir)

    // (b2) Non-opaque pixels in cell 1 on same scale with identical pixels.
    let nonOpaqueImg = try makeTwoCellImage(
      scale: 1, background: white, leftColor: blue, rightColor: green
    ) { x, y in
      ((50..<54).contains(x) && (12..<16).contains(y)) ? self.semiRed : nil
    }
    let mNonOpaque = makeManifest(pageID: "c3-non-opaque", displayScale: 1)
    try writePageBundle(
      manifest: mNonOpaque, stem: "c3", windowActivity: hostForeground,
      frames: [nonOpaqueImg, nonOpaqueImg, nonOpaqueImg], in: refDir)
    try writePageBundle(
      manifest: mNonOpaque, stem: "c3", windowActivity: hostForeground,
      frames: [nonOpaqueImg, nonOpaqueImg, nonOpaqueImg], in: tgtDir)

    // (b3) Outside-compared-cells pixel overflow: both cells identical (2 raw passed cells),
    //      3 changed pixels in unoccupied canvas margin -> 0 strict credible passed cells.
    let outsideBase = try makeTwoCellImage(
      scale: 1, background: white, leftColor: blue, rightColor: green, canvasWidthPt: 100)
    let outsideDiff = try makeTwoCellImage(
      scale: 1, background: white, leftColor: blue, rightColor: green, canvasWidthPt: 100
    ) { x, y in
      (y == 10 && (85...87).contains(x)) ? self.blue : nil
    }
    let mOutside = makeManifest(pageID: "c4-outside-overflow", canvasWidthPt: 100, displayScale: 1)
    try writePageBundle(
      manifest: mOutside, stem: "c4", windowActivity: hostForeground,
      frames: [outsideBase, outsideBase, outsideBase], in: refDir)
    try writePageBundle(
      manifest: mOutside, stem: "c4", windowActivity: hostForeground,
      frames: [outsideDiff, outsideDiff, outsideDiff], in: tgtDir)

    // (b4) Missing frame on target side -> incomplete capture.
    let mMissingFrame = makeManifest(pageID: "c5-missing-frame", displayScale: 1)
    try writePageBundle(
      manifest: mMissingFrame, stem: "c5", windowActivity: hostForeground,
      frames: [img1x, img1x, img1x], in: refDir)
    try writeManifest(mMissingFrame, stem: "c5", windowActivity: hostForeground, in: tgtDir)
    try PortableChartLocator.pngData(for: img1x).write(
      to: tgtDir.appendingPathComponent("c5-screen-0.png"))
    try PortableChartLocator.pngData(for: img1x).write(
      to: tgtDir.appendingPathComponent("c5-screen-2.png"))

    // (c) Blank cell (cell 1 blank, cell 0 measurable & identical).
    let blankImg = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: white)
    let mBlank = makeManifest(pageID: "c6-blank-cell", displayScale: 1)
    try writePageBundle(
      manifest: mBlank, stem: "c6", windowActivity: hostForeground,
      frames: [blankImg, blankImg, blankImg], in: refDir)
    try writePageBundle(
      manifest: mBlank, stem: "c6", windowActivity: hostForeground,
      frames: [blankImg, blankImg, blankImg], in: tgtDir)

    let (report, matrix, _) = try runBatchAndBuildMatrix(
      root: root, refDir: refDir, tgtDir: tgtDir, repDir: repDir)

    let byPage = Dictionary(
      uniqueKeysWithValues: report.pages.compactMap { page -> (String, GalleryBatchPageResult)? in
        guard let id = page.pageID else { return nil }
        return (id, page)
      })

    // c1: cross-scale
    let c1 = try XCTUnwrap(byPage["c1-cross-scale"]).strictEvidence
    XCTAssertFalse(c1.sameScale)
    XCTAssertFalse(c1.completePixels)
    XCTAssertFalse(c1.noUnverifiedItems)
    XCTAssertTrue(c1.windowActivityValidAndConsistent)
    XCTAssertEqual(c1.windowActivityMatchKind, .realMatch)
    XCTAssertFalse(c1.isStrictlyAdmissible)
    XCTAssertFalse(c1.strictCrediblePassed)
    XCTAssertEqual(c1.strictCrediblePassedCells, 0)
    XCTAssertTrue(c1.disqualificationReasons.contains("scale-mismatch"))

    // c2: edge-clipped
    let c2 = try XCTUnwrap(byPage["c2-edge-clipped"]).strictEvidence
    XCTAssertTrue(c2.sameScale)
    XCTAssertFalse(c2.completePixels)
    XCTAssertFalse(c2.noUnverifiedItems)
    XCTAssertFalse(c2.isStrictlyAdmissible)
    XCTAssertFalse(c2.strictCrediblePassed)
    XCTAssertTrue(c2.disqualificationReasons.contains("incomplete-pixels"))
    XCTAssertTrue(c2.disqualificationReasons.contains("unverified-items"))
    // Cell 0 is clean & measurable while cell 1 is clipped.
    XCTAssertEqual(c2.rawPassedCells, 1)
    XCTAssertEqual(c2.strictCrediblePassedCells, 1)

    // c3: non-opaque
    let c3 = try XCTUnwrap(byPage["c3-non-opaque"]).strictEvidence
    XCTAssertFalse(c3.completePixels)
    XCTAssertFalse(c3.noUnverifiedItems)
    XCTAssertFalse(c3.isStrictlyAdmissible)
    XCTAssertFalse(c3.strictCrediblePassed)

    // c4: outside-cell pixel overflow blocks BOTH page AND all cells even though rawPassedCells == 2!
    let c4 = try XCTUnwrap(byPage["c4-outside-overflow"]).strictEvidence
    XCTAssertEqual(c4.rawPassedCells, 2)
    XCTAssertTrue(c4.sameScale)
    XCTAssertFalse(c4.completePixels)
    XCTAssertFalse(c4.isStrictlyAdmissible)
    XCTAssertFalse(c4.strictCrediblePassed)
    XCTAssertEqual(c4.strictAdmissibleCells, 0)
    XCTAssertEqual(c4.strictCrediblePassedCells, 0)
    XCTAssertTrue(c4.disqualificationReasons.contains("outside-cell-pixel-diff"))

    // c5: missing frame
    let c5 = try XCTUnwrap(byPage["c5-missing-frame"]).strictEvidence
    XCTAssertFalse(c5.completePixels)
    XCTAssertFalse(c5.isStrictlyAdmissible)
    XCTAssertFalse(c5.strictCrediblePassed)
    XCTAssertTrue(c5.disqualificationReasons.contains("incomplete-pixels"))

    // c6: blank cell
    let c6 = try XCTUnwrap(byPage["c6-blank-cell"]).strictEvidence
    XCTAssertFalse(c6.completePixels)
    XCTAssertFalse(c6.noUnverifiedItems)
    XCTAssertFalse(c6.isStrictlyAdmissible)
    XCTAssertFalse(c6.strictCrediblePassed)
    XCTAssertEqual(c6.strictCrediblePassedCells, 1)

    // Batch strict cell counts match Matrix strict row counts identically.
    XCTAssertEqual(report.strictEvidence.strictCrediblePassedPages, 0)
    XCTAssertEqual(
      report.strictEvidence.strictCrediblePassedCells,
      matrix.strictEvidenceSummary.strictCrediblePassedRows)

    let byCell = Dictionary(uniqueKeysWithValues: matrix.rows.map { ($0.cellID, $0) })
    XCTAssertEqual(byCell["c2-edge-clipped.c1"]?.strictEvidence.completePixels, false)
    XCTAssertEqual(byCell["c2-edge-clipped.c1"]?.strictEvidence.noUnverifiedItems, false)
    XCTAssertEqual(byCell["c2-edge-clipped.c1"]?.strictEvidence.strictCrediblePassed, false)
    XCTAssertEqual(byCell["c4-outside-overflow.c0"]?.strictEvidence.rawPassed, true)
    XCTAssertEqual(byCell["c4-outside-overflow.c0"]?.strictEvidence.completePixels, false)
    XCTAssertEqual(byCell["c4-outside-overflow.c0"]?.strictEvidence.strictCrediblePassed, false)
    XCTAssertEqual(byCell["c6-blank-cell.c1"]?.strictEvidence.strictCrediblePassed, false)
  }

  // MARK: - 3. Window Activity Validity: Active/Inactive Mismatch, Missing & Unknown States

  func testStrictWindowActivityExcludesMismatchedMissingAndUnknownStates() throws {
    let root = try makeTempRoot("window-activity-strict")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)

    // w1: active vs inactive (mismatched) with identical pixels.
    let m1 = makeManifest(pageID: "w1-active-vs-inactive", displayScale: 1)
    try writePageBundle(
      manifest: m1, stem: "w1", windowActivity: hostForeground,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m1, stem: "w1", windowActivity: hostInactive,
      frames: [img, img, img], in: tgtDir)

    // w2: missing on both sides (legacy capture where raw pass stays true, strict evidence rejects!).
    let m2 = makeManifest(pageID: "w2-missing-both", displayScale: 1)
    try writePageBundle(manifest: m2, stem: "w2", windowActivity: nil, frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: m2, stem: "w2", windowActivity: nil, frames: [img, img, img], in: tgtDir)

    // w3: unknown vs unknown (invalid window state, even though strings match!).
    let m3 = makeManifest(pageID: "w3-unknown-both", displayScale: 1)
    try writePageBundle(
      manifest: m3, stem: "w3", windowActivity: unknownWindowActivity,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m3, stem: "w3", windowActivity: unknownWindowActivity,
      frames: [img, img, img], in: tgtDir)

    // w4: inactive vs inactive (consistent known non-simulated window state -> real match).
    let m4 = makeManifest(pageID: "w4-inactive-both", displayScale: 1)
    try writePageBundle(
      manifest: m4, stem: "w4", windowActivity: hostInactive,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m4, stem: "w4", windowActivity: hostInactive,
      frames: [img, img, img], in: tgtDir)

    let (report, matrix, _) = try runBatchAndBuildMatrix(
      root: root, refDir: refDir, tgtDir: tgtDir, repDir: repDir)

    let byPage = Dictionary(
      uniqueKeysWithValues: report.pages.compactMap { page -> (String, GalleryBatchPageResult)? in
        guard let id = page.pageID else { return nil }
        return (id, page)
      })

    // w1: active vs inactive -> 2 raw passed cells, 0 strict credible passed cells.
    let w1 = try XCTUnwrap(byPage["w1-active-vs-inactive"])
    XCTAssertFalse(w1.passed)
    XCTAssertEqual(w1.strictEvidence.rawPassedCells, 2)
    XCTAssertEqual(w1.strictEvidence.windowActivityMatchKind, .mismatched)
    XCTAssertFalse(w1.strictEvidence.windowActivityValidAndConsistent)
    XCTAssertEqual(w1.strictEvidence.strictCrediblePassedCells, 0)
    XCTAssertEqual(w1.strictEvidence.disqualificationReasons, ["window-activity-mismatch"])

    // w2: missing on both -> backward-compatible raw pass remains true, strict credible pass is false/0!
    let w2 = try XCTUnwrap(byPage["w2-missing-both"])
    XCTAssertTrue(w2.passed)
    XCTAssertEqual(w2.strictEvidence.rawPassed, true)
    XCTAssertEqual(w2.strictEvidence.rawPassedCells, 2)
    XCTAssertEqual(w2.strictEvidence.windowActivityMatchKind, .missing)
    XCTAssertFalse(w2.strictEvidence.windowActivityValidAndConsistent)
    XCTAssertFalse(w2.strictEvidence.isStrictlyAdmissible)
    XCTAssertFalse(w2.strictEvidence.strictCrediblePassed)
    XCTAssertEqual(w2.strictEvidence.strictCrediblePassedCells, 0)
    XCTAssertEqual(w2.strictEvidence.disqualificationReasons, ["window-activity-missing"])

    // w3: unknown vs unknown -> invalid window state rejected by strict evidence!
    let w3 = try XCTUnwrap(byPage["w3-unknown-both"])
    XCTAssertEqual(w3.strictEvidence.windowActivityMatchKind, .invalid)
    XCTAssertFalse(w3.strictEvidence.windowActivityValidAndConsistent)
    XCTAssertFalse(w3.strictEvidence.isStrictlyAdmissible)
    XCTAssertFalse(w3.strictEvidence.strictCrediblePassed)
    XCTAssertEqual(w3.strictEvidence.strictCrediblePassedCells, 0)
    XCTAssertEqual(w3.strictEvidence.disqualificationReasons, ["window-activity-invalid"])

    // w4: inactive vs inactive -> valid consistent real match.
    let w4 = try XCTUnwrap(byPage["w4-inactive-both"])
    XCTAssertEqual(w4.strictEvidence.windowActivityMatchKind, .realMatch)
    XCTAssertTrue(w4.strictEvidence.windowActivityValidAndConsistent)
    XCTAssertTrue(w4.strictEvidence.strictCrediblePassed)
    XCTAssertTrue(w4.strictEvidence.strictRealMatchPassed)
    XCTAssertEqual(w4.strictEvidence.strictCrediblePassedCells, 2)

    let ev = report.strictEvidence
    XCTAssertEqual(ev.realMatchWindowActivityPages, 1)
    XCTAssertEqual(ev.simulatedMatchWindowActivityPages, 0)
    XCTAssertEqual(ev.mismatchedWindowActivityPages, 1)
    XCTAssertEqual(ev.missingWindowActivityPages, 1)
    XCTAssertEqual(ev.invalidWindowActivityPages, 1)
    XCTAssertEqual(
      ev.realMatchWindowActivityPages + ev.simulatedMatchWindowActivityPages
        + ev.mismatchedWindowActivityPages + ev.missingWindowActivityPages
        + ev.invalidWindowActivityPages,
      ev.totalPages)
    XCTAssertEqual(ev.strictCrediblePassedPages, 1)
    XCTAssertEqual(ev.strictCrediblePassedCells, 2)

    // Matrix enforces the exact same window-activity gates on every row.
    let ms = matrix.strictEvidenceSummary
    XCTAssertEqual(ms.rawPassedRows, 8)
    XCTAssertEqual(ms.strictCrediblePassedRows, 2)
    XCTAssertEqual(ms.realMatchWindowActivityRows, 2)
    XCTAssertEqual(ms.mismatchedWindowActivityRows, 2)
    XCTAssertEqual(ms.missingWindowActivityRows, 2)
    XCTAssertEqual(ms.invalidWindowActivityRows, 2)
  }

  // MARK: - 4. Real 60-Page Mobile Scenario: All Inactive vs Active, 8 Raw Pass -> 0 Strict Credible Pass

  func testSixtyPageInactiveVsActiveBatchWithEightRawPassesProducesZeroStrictCrediblePasses() throws {
    let root = try makeTempRoot("sixty-page-inactive-vs-active")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    // 2x4 grid (8 cells per page -> 60 pages). On 2 pages, 4 cells are pixel-identical and 4 cells differ -> 8 raw pass.
    // On the remaining 58 pages, all cells differ. Every single page has reference=active vs target=inactive.
    let cellW = 20.0
    let cellH = 20.0
    let makeGridCells: (String) -> [GalleryCellManifest] = { pageID in
      var cells: [GalleryCellManifest] = []
      for r in 0..<4 {
        for c in 0..<2 {
          cells.append(
            self.makeCell(
              id: "\(pageID).r\(r)c\(c)", row: r, column: c,
              widthPt: cellW, heightPt: cellH, platform: "mobile"))
        }
      }
      return cells
    }

    let refGridImg = try makeImage(width: 40, height: 80) { x, y in
      let lx = x % 20
      let ly = y % 20
      return (4..<16).contains(lx) && (4..<16).contains(ly) ? self.blue : self.white
    }
    let allDiffGridImg = try makeImage(width: 40, height: 80) { x, y in
      let lx = x % 20
      let ly = y % 20
      return (4..<16).contains(lx) && (4..<16).contains(ly) ? self.green : self.white
    }
    // Top 2 rows (4 cells) identical to refGridImg; bottom 2 rows (4 cells) differ.
    let fourRawPassGridImg = try makeImage(width: 40, height: 80) { x, y in
      let lx = x % 20
      let ly = y % 20
      guard (4..<16).contains(lx) && (4..<16).contains(ly) else { return self.white }
      return y < 40 ? self.blue : self.green
    }

    for idx in 0..<60 {
      let pageID = String(format: "mobile-page-%02d-light", idx)
      let manifest = makeManifest(
        pageID: pageID,
        templateID: String(format: "mobile-page-%02d", idx),
        platform: "mobile",
        appearance: "light",
        canvasWidthPt: 40,
        canvasHeightPt: 80,
        columns: 2,
        rows: 4,
        cellWidthPt: cellW,
        cellHeightPt: cellH,
        displayScale: 1,
        cells: makeGridCells(pageID)
      )
      try writePageBundle(
        manifest: manifest, stem: pageID, windowActivity: hostForeground,
        frames: [refGridImg, refGridImg, refGridImg], in: refDir)
      let tgtImg = (idx == 58 || idx == 59) ? fourRawPassGridImg : allDiffGridImg
      try writePageBundle(
        manifest: manifest, stem: pageID, windowActivity: hostInactive,
        frames: [tgtImg, tgtImg, tgtImg], in: tgtDir)
    }

    let (report, matrix, _) = try runBatchAndBuildMatrix(
      root: root, refDir: refDir, tgtDir: tgtDir, repDir: repDir)

    // Raw summary preserves 60 pages, 60 window activity mismatches, and 8 raw passed cells.
    XCTAssertFalse(report.passed)
    XCTAssertEqual(report.summary.totalPages, 60)
    XCTAssertEqual(report.summary.comparedPages, 60)
    XCTAssertEqual(report.summary.passedPages, 0)
    XCTAssertEqual(report.summary.passedCells, 8)
    XCTAssertEqual(report.summary.windowActivityMismatchPages, 60)

    // Strict evidence naturally yields 0 strictly credible passes (pages and cells) with zero special-casing.
    let ev = report.strictEvidence
    XCTAssertEqual(ev.totalPages, 60)
    XCTAssertEqual(ev.rawPassedPages, 0)
    XCTAssertEqual(ev.rawPassedCells, 8)
    XCTAssertEqual(ev.sameScalePages, 60)
    XCTAssertEqual(ev.completePixelPages, 60)
    XCTAssertEqual(ev.noUnverifiedItemPages, 60)
    XCTAssertEqual(ev.validWindowActivityPages, 0)
    XCTAssertEqual(ev.realMatchWindowActivityPages, 0)
    XCTAssertEqual(ev.simulatedMatchWindowActivityPages, 0)
    XCTAssertEqual(ev.mismatchedWindowActivityPages, 60)
    XCTAssertEqual(ev.strictAdmissiblePages, 0)
    XCTAssertEqual(ev.strictAdmissibleCells, 0)
    XCTAssertEqual(ev.strictCrediblePassedPages, 0)
    XCTAssertEqual(ev.strictCrediblePassedCells, 0)
    XCTAssertEqual(ev.strictRealMatchPassedPages, 0)
    XCTAssertEqual(ev.strictRealMatchPassedCells, 0)
    XCTAssertEqual(ev.strictSimulatedMatchPassedPages, 0)
    XCTAssertEqual(ev.strictSimulatedMatchPassedCells, 0)
    XCTAssertFalse(ev.strictAllPassed)
    XCTAssertFalse(ev.strictRealMatchAllPassed)

    // Matrix agrees: 8 raw passed rows, 0 strict credible passed rows.
    let ms = matrix.strictEvidenceSummary
    XCTAssertEqual(ms.totalRows, 480)
    XCTAssertEqual(ms.rawPassedRows, 8)
    XCTAssertEqual(ms.exactPassedRows, 0)
    XCTAssertEqual(ms.strictAdmissibleRows, 0)
    XCTAssertEqual(ms.strictCrediblePassedRows, 0)
    XCTAssertEqual(ms.mismatchedWindowActivityRows, 480)

    // Decoding the same 60-page report from legacy JSON (without strictEvidence keys) also yields 8 raw / 0 credible.
    var legacyObj = try XCTUnwrap(
      JSONSerialization.jsonObject(with: try report.jsonData(prettyPrinted: false)) as? [String: Any])
    legacyObj.removeValue(forKey: "strictEvidence")
    var legacySummary = try XCTUnwrap(legacyObj["summary"] as? [String: Any])
    legacySummary.removeValue(forKey: "strictEvidence")
    legacyObj["summary"] = legacySummary
    let legacyPages = try XCTUnwrap(legacyObj["pages"] as? [[String: Any]])
    legacyObj["pages"] = legacyPages.map { page -> [String: Any] in
      var copy = page
      copy.removeValue(forKey: "strictEvidence")
      return copy
    }
    let decodedLegacy60 = try GalleryBatchReport.decode(
      from: try JSONSerialization.data(withJSONObject: legacyObj))
    XCTAssertEqual(decodedLegacy60.summary.passedCells, 8)
    XCTAssertEqual(decodedLegacy60.strictEvidence.rawPassedCells, 8)
    XCTAssertEqual(decodedLegacy60.strictEvidence.strictCrediblePassedPages, 0)
    XCTAssertEqual(decodedLegacy60.strictEvidence.strictCrediblePassedCells, 0)
    XCTAssertEqual(decodedLegacy60.strictEvidence.mismatchedWindowActivityPages, 60)
  }

  // MARK: - 5. Backward-Compatible Legacy JSON Decoding & Preserved CSV Column Order/Semantics

  func testLegacyBatchJSONDecodesWithoutStrictEvidenceAndCSVPreservesLegacyColumns() throws {
    let root = try makeTempRoot("legacy-compat")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: green)
    let m1 = makeManifest(pageID: "compat-real-pass", displayScale: 2)
    try writePageBundle(
      manifest: m1, stem: "compat-real-pass", windowActivity: hostForeground,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m1, stem: "compat-real-pass", windowActivity: hostForeground,
      frames: [img, img, img], in: tgtDir)

    let m2 = makeManifest(pageID: "compat-inactive-mismatch", displayScale: 2)
    try writePageBundle(
      manifest: m2, stem: "compat-inactive-mismatch", windowActivity: hostForeground,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m2, stem: "compat-inactive-mismatch", windowActivity: hostInactive,
      frames: [img, img, img], in: tgtDir)

    let liveReport = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)
    let liveData = try liveReport.jsonData(prettyPrinted: true)

    // Strip all new `strictEvidence` keys to simulate a pre-existing legacy batch.json.
    var rawJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: liveData) as? [String: Any])
    rawJSON.removeValue(forKey: "strictEvidence")
    var rawSummary = try XCTUnwrap(rawJSON["summary"] as? [String: Any])
    rawSummary.removeValue(forKey: "strictEvidence")
    rawJSON["summary"] = rawSummary
    let rawPages = try XCTUnwrap(rawJSON["pages"] as? [[String: Any]])
    rawJSON["pages"] = rawPages.map { page -> [String: Any] in
      var copy = page
      copy.removeValue(forKey: "strictEvidence")
      return copy
    }

    let legacyBatchData = try JSONSerialization.data(
      withJSONObject: rawJSON, options: [.prettyPrinted, .sortedKeys])
    let legacySummaryData = try JSONSerialization.data(
      withJSONObject: rawSummary, options: [.prettyPrinted, .sortedKeys])

    // Standalone legacy GalleryBatchSummary decodes cleanly with nil strictEvidence.
    let decodedStandaloneSummary = try JSONDecoder().decode(
      GalleryBatchSummary.self, from: legacySummaryData)
    XCTAssertNil(decodedStandaloneSummary.strictEvidence)
    XCTAssertEqual(decodedStandaloneSummary.passedCells, 4)
    XCTAssertEqual(decodedStandaloneSummary.passedPages, 1)

    // Full legacy GalleryBatchReport decodes cleanly AND derives accurate strictEvidence automatically.
    let decodedLegacyReport = try GalleryBatchReport.decode(from: legacyBatchData)
    XCTAssertEqual(decodedLegacyReport, liveReport)
    XCTAssertEqual(decodedLegacyReport.summary.passedCells, 4)
    XCTAssertEqual(decodedLegacyReport.strictEvidence.rawPassedCells, 4)
    XCTAssertEqual(decodedLegacyReport.strictEvidence.strictCrediblePassedCells, 2)
    XCTAssertEqual(decodedLegacyReport.strictEvidence.strictRealMatchPassedCells, 2)
    XCTAssertEqual(decodedLegacyReport.strictEvidence.mismatchedWindowActivityPages, 1)

    // Re-encoding and re-decoding round-trips losslessly.
    let reencoded = try decodedLegacyReport.jsonData(prettyPrinted: true)
    XCTAssertEqual(try GalleryBatchReport.decode(from: reencoded), decodedLegacyReport)

    // GalleryMatrix builds cleanly from legacy batch.json and preserves exact 36 legacy CSV columns in order.
    let legacyBatchFile = root.appendingPathComponent("legacy-batch.json")
    try legacyBatchData.write(to: legacyBatchFile)
    let matrix = try GalleryMatrix.build(
      referenceDirectory: refDir, batchReport: legacyBatchFile, reportDirectory: repDir)

    let expectedLegacyHeaders: [String] = [
      "page_id", "template_id", "platform", "appearance",
      "cell_id", "row", "column", "control_kind", "style", "variant", "state", "title",
      "plan_ids", "source_manifest", "comparison_report", "page_status", "row_status",
      "window_activity_status", "reference_window_activity", "target_window_activity",
      "reference_scale", "target_scale", "geometry_measured", "max_bounds_delta_pt",
      "reference_representative_color", "target_representative_color",
      "representative_color_delta", "max_color_delta",
      "pixel_comparison_status", "pixel_verified",
      "changed_pixels", "max_pixel_channel_delta", "mean_pixel_channel_delta",
      "exact_passed", "behavior_verified", "reasons",
    ]
    XCTAssertEqual(GalleryMatrix.legacyCSVHeaders, expectedLegacyHeaders)
    XCTAssertEqual(Array(GalleryMatrix.csvHeaders.prefix(expectedLegacyHeaders.count)), expectedLegacyHeaders)

    let records = try parseRFC4180(matrix.csvString())
    XCTAssertEqual(records[0], GalleryMatrix.csvHeaders)
    XCTAssertEqual(records.count, 5)
    for rec in records {
      XCTAssertEqual(rec.count, GalleryMatrix.csvHeaders.count)
    }

    // Row 1 (compat-inactive-mismatch.c0): legacy columns intact, raw_passed=true, strict_credible_passed=false.
    let mismatchRow = rowDict(records, index: 1)
    XCTAssertEqual(mismatchRow["page_id"], "compat-inactive-mismatch")
    XCTAssertEqual(mismatchRow["page_status"], "window-activity-mismatch")
    XCTAssertEqual(mismatchRow["exact_passed"], "false")
    XCTAssertEqual(mismatchRow["behavior_verified"], "false")
    XCTAssertEqual(mismatchRow["raw_passed"], "true")
    XCTAssertEqual(mismatchRow["window_activity_match_kind"], "mismatched")
    XCTAssertEqual(mismatchRow["strict_admissible"], "false")
    XCTAssertEqual(mismatchRow["strict_credible_passed"], "false")
    XCTAssertEqual(mismatchRow["strict_disqualification_reasons"], "window-activity-mismatch")

    // Row 3 (compat-real-pass.c0): legacy columns intact, raw_passed=true, strict_real_match_passed=true.
    let passRow = rowDict(records, index: 3)
    XCTAssertEqual(passRow["page_id"], "compat-real-pass")
    XCTAssertEqual(passRow["page_status"], "passed")
    XCTAssertEqual(passRow["exact_passed"], "true")
    XCTAssertEqual(passRow["behavior_verified"], "false")
    XCTAssertEqual(passRow["raw_passed"], "true")
    XCTAssertEqual(passRow["window_activity_match_kind"], "real-match")
    XCTAssertEqual(passRow["strict_admissible"], "true")
    XCTAssertEqual(passRow["strict_credible_passed"], "true")
    XCTAssertEqual(passRow["strict_real_match_passed"], "true")
    XCTAssertEqual(passRow["strict_simulated_match_passed"], "false")
    XCTAssertEqual(passRow["strict_disqualification_reasons"], "")
  }
}
