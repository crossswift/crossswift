import CoreGraphics
import Foundation
import ImageIO
import UIParity
import XCTest

final class GalleryMatrixTests: XCTestCase {
  private let white: [UInt8] = [255, 255, 255, 255]
  private let black: [UInt8] = [0, 0, 0, 255]
  private let blue: [UInt8] = [0, 122, 255, 255]
  private let blueOffByOne: [UInt8] = [0, 122, 254, 255]
  private let green: [UInt8] = [52, 199, 89, 255]

  private let hostForeground = GalleryWindowActivity(
    requested: "active", effective: "active", isSimulated: false, mode: "host-foreground")
  private let hostInactive = GalleryWindowActivity(
    requested: "inactive", effective: "inactive", isSimulated: false, mode: "host-inactive-window")
  private let simulatedActive = GalleryWindowActivity(
    requested: "active", effective: "active", isSimulated: true, mode: "simulated-control-active-state")

  // MARK: - Fixture Helpers

  private func makeTempRoot(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-matrix-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func makeImage(width: Int, height: Int, pixel: (Int, Int) -> [UInt8]) throws -> CGImage {
    var bytes = [UInt8]()
    bytes.reserveCapacity(width * height * 4)
    for y in 0..<height {
      for x in 0..<width { bytes.append(contentsOf: pixel(x, y)) }
    }
    let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    return try XCTUnwrap(
      CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
  }

  private func makeTwoCellImage(
    scale: Double, background: [UInt8], leftColor: [UInt8], rightColor: [UInt8],
    rightShiftPtX: Double = 0, canvasWidthPt: Double = 80,
    pixelOverride: ((Int, Int) -> [UInt8]?)? = nil
  ) throws -> CGImage {
    let width = Int((canvasWidthPt * scale).rounded())
    let height = Int((40.0 * scale).rounded())
    let cellW = Int((40.0 * scale).rounded())
    let x0 = Int((10.0 * scale).rounded()), x1 = Int((30.0 * scale).rounded())
    let y0 = Int((10.0 * scale).rounded()), y1 = Int((30.0 * scale).rounded())
    let shiftPx = Int((rightShiftPtX * scale).rounded())
    return try makeImage(width: width, height: height) { x, y in
      if let custom = pixelOverride?(x, y) { return custom }
      if x < cellW {
        return (x0..<x1).contains(x) && (y0..<y1).contains(y) ? leftColor : background
      } else if x < cellW * 2 {
        let lx = x - cellW
        return ((x0 + shiftPx)..<(x1 + shiftPx)).contains(lx) && (y0..<y1).contains(y) ? rightColor : background
      }
      return background
    }
  }

  private func makeCell(
    id: String, row: Int = 0, column: Int, platform: String = "desktop",
    title: String = "Action", state: String = "enabled", planIDs: [String]? = nil
  ) -> GalleryCellManifest {
    GalleryCellManifest(
      id: id, row: row, column: column, xPt: Double(column) * 40, yPt: Double(row) * 40,
      widthPt: 40, heightPt: 40, platform: platform, category: "buttons", controlKind: "button",
      style: "borderedProminent", variant: "borderedProminent", state: state, title: title,
      summary: "Synthetic cell \(id)", controlSize: "regular", planIDs: planIDs)
  }

  private func makeManifest(
    pageID: String, templateID: String = "desktop-buttons", title: String = "Desktop Buttons",
    platform: String = "desktop", appearance: String = "light", backgroundHex: String? = nil,
    canvasWidthPt: Double = 80, displayScale: Double? = 2, cells: [GalleryCellManifest]? = nil
  ) -> GalleryPageManifest {
    let resolvedBG = backgroundHex ?? (appearance == "dark" ? "#000000" : "#FFFFFF")
    let resolvedCells = cells ?? [
      makeCell(id: "\(pageID).c0", column: 0, platform: platform, planIDs: ["\(platform).buttons.primary"]),
      makeCell(id: "\(pageID).c1", column: 1, platform: platform, planIDs: ["\(platform).buttons.secondary", "\(platform).buttons.extra"]),
    ]
    return GalleryPageManifest(
      schemaVersion: 1, pageID: pageID, templateID: templateID, title: title,
      platform: platform, category: "buttons", appearance: appearance, backgroundHex: resolvedBG,
      canvasWidthPt: canvasWidthPt, canvasHeightPt: 40, columns: 2, rows: 1,
      cellWidthPt: 40, cellHeightPt: 40, displayScale: displayScale, cells: resolvedCells)
  }

  private func writePageBundle(
    manifest: GalleryPageManifest, stem: String, windowActivity: GalleryWindowActivity? = nil,
    frames: [CGImage], in directory: URL
  ) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let baseData = try encoder.encode(manifest)
    let outData: Data
    if let windowActivity {
      var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
      obj["windowActivity"] = try JSONSerialization.jsonObject(with: try encoder.encode(windowActivity))
      outData = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
    } else {
      outData = baseData
    }
    try outData.write(to: directory.appendingPathComponent("\(stem)-manifest.json"))
    for (i, img) in frames.enumerated() {
      try PortableChartLocator.pngData(for: img).write(
        to: directory.appendingPathComponent("\(stem)-screen-\(i).png"))
    }
  }

  private func runBatchAndSave(
    refDir: URL, tgtDir: URL, repDir: URL, batchFile: URL
  ) throws -> GalleryBatchReport {
    let report = try GalleryBatch.run(referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)
    try report.jsonData(prettyPrinted: true).write(to: batchFile)
    return report
  }

  /// Strict RFC 4180 CSV parser (CRLF records, double-quote escaping, embedded commas/quotes/newlines).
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
        XCTAssertTrue(field.isEmpty, "Unexpected quote mid-field")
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
    XCTAssertFalse(inQuotes, "Unterminated quoted CSV field")
    XCTAssertTrue(field.isEmpty && row.isEmpty, "CSV must terminate with CRLF")
    return records
  }

  private func rowDict(_ records: [[String]], index: Int) -> [String: String] {
    Dictionary(uniqueKeysWithValues: zip(records[0], records[index]))
  }

  // MARK: - 1. Complete Passing Same-Scale Pages & Moved-Directory Readability

  func testPassingSameScalePagesAndMovedMachineReadability() throws {
    let root = try makeTempRoot("passing")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let desktopLight = makeManifest(pageID: "desktop-buttons-light", platform: "desktop", appearance: "light", displayScale: 2)
    let mobileDark = makeManifest(
      pageID: "mobile-buttons-dark", templateID: "mobile-buttons", title: "Mobile Buttons",
      platform: "mobile", appearance: "dark", displayScale: 2)
    let lightImg = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: green)
    let darkImg = try makeTwoCellImage(scale: 2, background: black, leftColor: blue, rightColor: green)

    try writePageBundle(manifest: desktopLight, stem: "desktop-buttons-light", windowActivity: hostForeground, frames: [lightImg, lightImg, lightImg], in: refDir)
    try writePageBundle(manifest: desktopLight, stem: "desktop-buttons-light", windowActivity: simulatedActive, frames: [lightImg, lightImg, lightImg], in: tgtDir)
    try writePageBundle(manifest: mobileDark, stem: "mobile-buttons-dark", windowActivity: hostForeground, frames: [darkImg, darkImg, darkImg], in: refDir)
    try writePageBundle(manifest: mobileDark, stem: "mobile-buttons-dark", windowActivity: hostForeground, frames: [darkImg, darkImg, darkImg], in: tgtDir)

    let batchFile = root.appendingPathComponent("batch.json")
    let batch = try runBatchAndSave(refDir: refDir, tgtDir: tgtDir, repDir: repDir, batchFile: batchFile)
    XCTAssertTrue(batch.passed)

    let matrix = try GalleryMatrix.build(referenceDirectory: refDir, batchReport: batchFile, reportDirectory: repDir)
    let csvA = matrix.csvString()
    let csvB = try String(decoding: GalleryMatrix.csvData(
      referenceDirectoryPath: refDir.path, batchReportPath: batchFile.path, reportDirectoryPath: repDir.path), as: UTF8.self)
    XCTAssertEqual(csvA, csvB)
    XCTAssertTrue(csvA.hasSuffix("\r\n"))

    let records = try parseRFC4180(csvA)
    XCTAssertEqual(records[0], GalleryMatrix.csvHeaders)
    XCTAssertEqual(records.count, 5) // header + 4 cells

    let r0 = rowDict(records, index: 1)
    XCTAssertEqual(r0["page_id"], "desktop-buttons-light")
    XCTAssertEqual(r0["platform"], "desktop")
    XCTAssertEqual(r0["appearance"], "light")
    XCTAssertEqual(r0["cell_id"], "desktop-buttons-light.c0")
    XCTAssertEqual(r0["plan_ids"], "desktop.buttons.primary")
    XCTAssertEqual(r0["source_manifest"], "desktop-buttons-light-manifest.json")
    XCTAssertEqual(r0["comparison_report"], "desktop-buttons-light-comparison.json")
    XCTAssertEqual(r0["page_status"], "passed")
    XCTAssertEqual(r0["row_status"], "passed")
    XCTAssertEqual(r0["window_activity_status"], "matched")
    XCTAssertEqual(r0["geometry_measured"], "true")
    XCTAssertEqual(r0["max_bounds_delta_pt"], "0.0")
    XCTAssertEqual(r0["reference_representative_color"], "#007AFF")
    XCTAssertEqual(r0["target_representative_color"], "#007AFF")
    XCTAssertEqual(r0["representative_color_delta"], "0")
    XCTAssertEqual(r0["pixel_comparison_status"], "compared")
    XCTAssertEqual(r0["pixel_verified"], "true")
    XCTAssertEqual(r0["changed_pixels"], "0")
    XCTAssertEqual(r0["max_pixel_channel_delta"], "0")
    XCTAssertEqual(r0["mean_pixel_channel_delta"], "0.0")
    XCTAssertEqual(r0["exact_passed"], "true")
    XCTAssertEqual(r0["behavior_verified"], "false")
    XCTAssertEqual(r0["reasons"], "")

    let r3 = rowDict(records, index: 4)
    XCTAssertEqual(r3["platform"], "mobile")
    XCTAssertEqual(r3["appearance"], "dark")
    XCTAssertEqual(r3["plan_ids"], "mobile.buttons.secondary;mobile.buttons.extra")
    XCTAssertEqual(r3["exact_passed"], "true")
    XCTAssertEqual(r3["behavior_verified"], "false")

    // Relocate referenceDir, batch.json, and reportDir to a different tree and remove originals
    // to prove batch.reportDirectory is never read and moved artifacts work cleanly.
    let moved = root.appendingPathComponent("moved-machine", isDirectory: true)
    let movedRef = moved.appendingPathComponent("ref-copy", isDirectory: true)
    let movedRep = moved.appendingPathComponent("rep-copy", isDirectory: true)
    let movedBatch = moved.appendingPathComponent("batch-copy.json")
    try FileManager.default.createDirectory(at: moved, withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: refDir, to: movedRef)
    try FileManager.default.copyItem(at: repDir, to: movedRep)
    try FileManager.default.copyItem(at: batchFile, to: movedBatch)
    try FileManager.default.removeItem(at: refDir)
    try FileManager.default.removeItem(at: repDir)

    let movedMatrix = try GalleryMatrix.build(
      referenceDirectoryPath: movedRef.path, batchReportPath: movedBatch.path, reportDirectoryPath: movedRep.path)
    XCTAssertEqual(movedMatrix.csvString(), csvA)
  }

  // MARK: - 2. Cross-Scale: Geometry/Color Present, Skipped Pixels Strictly Empty, Never Passes

  func testCrossScaleSeparatesGeometryFromSkippedPixelsAndNeverPasses() throws {
    let root = try makeTempRoot("cross-scale")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let refM = makeManifest(pageID: "cross-diff", displayScale: 2)
    let tgtM = makeManifest(pageID: "cross-diff", displayScale: 1.5)
    let refImg = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: blue)
    let tgtImg = try makeTwoCellImage(scale: 1.5, background: white, leftColor: blue, rightColor: green, rightShiftPtX: 2)
    try writePageBundle(manifest: refM, stem: "ref", windowActivity: hostForeground, frames: [refImg, refImg, refImg], in: refDir)
    try writePageBundle(manifest: tgtM, stem: "tgt", windowActivity: hostForeground, frames: [tgtImg, tgtImg, tgtImg], in: tgtDir)

    let batchFile = root.appendingPathComponent("batch.json")
    _ = try runBatchAndSave(refDir: refDir, tgtDir: tgtDir, repDir: repDir, batchFile: batchFile)

    let matrix = try GalleryMatrix.build(referenceDirectory: refDir, batchReport: batchFile, reportDirectory: repDir)
    let records = try parseRFC4180(matrix.csvString())
    XCTAssertEqual(records.count, 3)

    let c0 = rowDict(records, index: 1)
    XCTAssertEqual(c0["page_status"], "cross-scale-pixel-unverified")
    XCTAssertEqual(c0["row_status"], "cross-scale-pixel-unverified")
    XCTAssertEqual(c0["reference_scale"], "2.0")
    XCTAssertEqual(c0["target_scale"], "1.5")
    XCTAssertEqual(c0["geometry_measured"], "true")
    XCTAssertEqual(c0["max_bounds_delta_pt"], "0.0")
    XCTAssertEqual(c0["representative_color_delta"], "0")
    XCTAssertEqual(c0["pixel_comparison_status"], "skipped-scale-mismatch")
    XCTAssertEqual(c0["pixel_verified"], "false")
    XCTAssertEqual(c0["changed_pixels"], "")
    XCTAssertEqual(c0["max_pixel_channel_delta"], "")
    XCTAssertEqual(c0["mean_pixel_channel_delta"], "")
    XCTAssertEqual(c0["exact_passed"], "false")
    XCTAssertEqual(c0["behavior_verified"], "false")

    let c1 = rowDict(records, index: 2)
    XCTAssertEqual(c1["max_bounds_delta_pt"], "2.0")
    XCTAssertEqual(c1["representative_color_delta"], "166")
    XCTAssertEqual(c1["changed_pixels"], "")
    XCTAssertEqual(c1["max_pixel_channel_delta"], "")
    XCTAssertEqual(c1["mean_pixel_channel_delta"], "")
    XCTAssertEqual(c1["exact_passed"], "false")
  }

  // MARK: - 3. Missing Pages, Failure Details, Blank Cells, Outside Overflow & Duplicate Reference

  func testMissingPagesFailureDetailsBlankCellOutsidePixelsAndDuplicateRefManifests() throws {
    let root = try makeTempRoot("failures")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    let blankImg = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: white)
    let outsideBase = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green, canvasWidthPt: 100)
    let outsideDiff = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green, canvasWidthPt: 100) { x, y in
      (y == 10 && (85...87).contains(x)) ? self.blue : nil
    }

    // p1: missing in target
    try writePageBundle(manifest: makeManifest(pageID: "p1-missing-target", displayScale: 1), stem: "p1", frames: [img, img, img], in: refDir)
    // p2: blank cell on same scale
    let m2 = makeManifest(pageID: "p2-blank", displayScale: 1)
    try writePageBundle(manifest: m2, stem: "p2", windowActivity: hostForeground, frames: [blankImg, blankImg, blankImg], in: refDir)
    try writePageBundle(manifest: m2, stem: "p2", windowActivity: hostForeground, frames: [blankImg, blankImg, blankImg], in: tgtDir)
    // p3: changed pixels outside compared cells
    let m3 = makeManifest(pageID: "p3-outside", canvasWidthPt: 100, displayScale: 1)
    try writePageBundle(manifest: m3, stem: "p3", windowActivity: hostForeground, frames: [outsideBase, outsideBase, outsideBase], in: refDir)
    try writePageBundle(manifest: m3, stem: "p3", windowActivity: hostForeground, frames: [outsideDiff, outsideDiff, outsideDiff], in: tgtDir)
    // p4: duplicate reference manifests
    let m4 = makeManifest(pageID: "p4-dup", displayScale: 1)
    try writePageBundle(manifest: m4, stem: "p4-a", frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: m4, stem: "p4-b", frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: m4, stem: "p4-tgt", frames: [img, img, img], in: tgtDir)
    // p5: target-only page (missing in reference) + orphan frame
    try writePageBundle(manifest: makeManifest(pageID: "p5-missing-ref", displayScale: 1), stem: "p5", frames: [img, img, img], in: tgtDir)
    try PortableChartLocator.pngData(for: img).write(to: tgtDir.appendingPathComponent("orphan-capture-screen-0.png"))

    let batchFile = root.appendingPathComponent("batch.json")
    _ = try runBatchAndSave(refDir: refDir, tgtDir: tgtDir, repDir: repDir, batchFile: batchFile)

    // Add p6 to referenceDir AFTER batch so it is missing-in-batch.
    try writePageBundle(manifest: makeManifest(pageID: "p6-missing-in-batch", displayScale: 1), stem: "p6", frames: [img, img, img], in: refDir)

    let matrix = try GalleryMatrix.build(referenceDirectory: refDir, batchReport: batchFile, reportDirectory: repDir)
    let byCell = Dictionary(uniqueKeysWithValues: matrix.rows.compactMap { row -> (String, GalleryMatrixRow)? in
      row.cellID.isEmpty ? nil : ("\(row.sourceManifest)::\(row.cellID)", row)
    })

    // Missing in target
    let p1c0 = try XCTUnwrap(byCell["p1-manifest.json::p1-missing-target.c0"])
    XCTAssertEqual(p1c0.rowStatus, "missing-in-target")
    XCTAssertFalse(p1c0.exactPassed)
    XCTAssertNil(p1c0.changedPixels)

    // Blank cell never passes; measurable neighbor passes
    XCTAssertTrue(try XCTUnwrap(byCell["p2-manifest.json::p2-blank.c0"]).exactPassed)
    let p2c1 = try XCTUnwrap(byCell["p2-manifest.json::p2-blank.c1"])
    XCTAssertEqual(p2c1.rowStatus, "unverified-cell")
    XCTAssertFalse(p2c1.exactPassed)
    XCTAssertFalse(p2c1.geometryMeasured)
    XCTAssertTrue(p2c1.reasons.contains("reference.blank-cell"))

    // Outside-cell pixel overflow blocks exact pass even though cell changedPixels == 0
    let p3c0 = try XCTUnwrap(byCell["p3-manifest.json::p3-outside.c0"])
    XCTAssertEqual(p3c0.changedPixels, 0)
    XCTAssertEqual(p3c0.rowStatus, "outside-cell-pixel-diff")
    XCTAssertFalse(p3c0.exactPassed)
    XCTAssertTrue(p3c0.reasons.contains("outside-compared-cells-changed-pixels(3)"))

    // Duplicate reference manifests: BOTH files emitted without silent overwrite
    let dupA = try XCTUnwrap(byCell["p4-a-manifest.json::p4-dup.c0"])
    let dupB = try XCTUnwrap(byCell["p4-b-manifest.json::p4-dup.c0"])
    XCTAssertEqual(dupA.rowStatus, "duplicate-page-id")
    XCTAssertEqual(dupB.rowStatus, "duplicate-page-id")
    XCTAssertFalse(dupA.exactPassed)
    XCTAssertFalse(dupB.exactPassed)

    // Missing in batch
    let p6c0 = try XCTUnwrap(byCell["p6-manifest.json::p6-missing-in-batch.c0"])
    XCTAssertEqual(p6c0.pageStatus, "missing-in-batch")
    XCTAssertEqual(p6c0.rowStatus, "missing-in-batch")
    XCTAssertFalse(p6c0.exactPassed)

    // Batch-only failures preserved as page-level rows
    XCTAssertTrue(matrix.rows.contains { $0.pageID == "p5-missing-ref" && $0.rowStatus == "missing-in-reference" && !$0.exactPassed })
    XCTAssertTrue(matrix.rows.contains { $0.rowStatus == "orphan-frames" && !$0.exactPassed })
  }

  // MARK: - 4. Window Activity Mismatch Blocks Exact Pass Even With Zero Pixel Diff

  func testWindowActivityMismatchBlocksPassEvenWithZeroPixelDiff() throws {
    let root = try makeTempRoot("activity")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    let imgDiff = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green) { x, y in
      (x == 15 && y == 15) ? self.blueOffByOne : nil
    }

    let m1 = makeManifest(pageID: "p1-activity-zero-diff", displayScale: 1)
    try writePageBundle(manifest: m1, stem: "p1", windowActivity: hostInactive, frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: m1, stem: "p1-simulated-active", windowActivity: simulatedActive, frames: [img, img, img], in: tgtDir)

    let m2 = makeManifest(pageID: "p2-activity-and-pixel-diff", displayScale: 1)
    try writePageBundle(manifest: m2, stem: "p2", windowActivity: hostForeground, frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: m2, stem: "p2", windowActivity: hostInactive, frames: [imgDiff, imgDiff, imgDiff], in: tgtDir)

    let batchFile = root.appendingPathComponent("batch.json")
    _ = try runBatchAndSave(refDir: refDir, tgtDir: tgtDir, repDir: repDir, batchFile: batchFile)

    let matrix = try GalleryMatrix.build(referenceDirectory: refDir, batchReport: batchFile, reportDirectory: repDir)
    XCTAssertEqual(matrix.rows.count, 4)

    let p1c0 = matrix.rows[0]
    XCTAssertEqual(p1c0.pageStatus, "window-activity-mismatch")
    XCTAssertEqual(p1c0.rowStatus, "window-activity-mismatch")
    XCTAssertEqual(p1c0.windowActivityStatus, "effective-mismatch")
    XCTAssertEqual(p1c0.referenceWindowActivity, "inactive")
    XCTAssertEqual(p1c0.targetWindowActivity, "active")
    XCTAssertEqual(p1c0.changedPixels, 0)
    XCTAssertTrue(p1c0.pixelVerified)
    XCTAssertFalse(p1c0.exactPassed)
    XCTAssertFalse(p1c0.behaviorVerified)
    XCTAssertTrue(p1c0.reasons.contains("windowActivity.effectiveMismatch(reference=inactive,target=active)"))

    let p2c0 = matrix.rows[2]
    XCTAssertEqual(p2c0.rowStatus, "pixel-diff")
    XCTAssertEqual(p2c0.changedPixels, 1)
    XCTAssertFalse(p2c0.exactPassed)
    XCTAssertTrue(p2c0.reasons.contains { $0.hasPrefix("windowActivity.effectiveMismatch") })
    XCTAssertTrue(p2c0.reasons.contains { $0.hasPrefix("cell.pixel-diff") })

    let p2c1 = matrix.rows[3]
    XCTAssertEqual(p2c1.rowStatus, "window-activity-mismatch")
    XCTAssertEqual(p2c1.changedPixels, 0)
    XCTAssertFalse(p2c1.exactPassed)
  }

  // MARK: - 5. RFC 4180 Quoting & Spreadsheet Formula Injection Neutralization

  func testRFC4180QuotingAndSpreadsheetFormulaInjectionNeutralization() throws {
    XCTAssertEqual(GalleryMatrix.formatCSVField("=SUM(A1)"), "'=SUM(A1)")
    XCTAssertEqual(GalleryMatrix.formatCSVField("+cmd|' /C calc'!A0"), "'+cmd|' /C calc'!A0")
    XCTAssertEqual(GalleryMatrix.formatCSVField("-2+3"), "'-2+3")
    XCTAssertEqual(GalleryMatrix.formatCSVField("@SUM(1,2)"), "\"'@SUM(1,2)\"")
    XCTAssertEqual(GalleryMatrix.formatCSVField("\t=1+1"), "'\t=1+1")
    XCTAssertEqual(GalleryMatrix.formatCSVField("\r\n=1+1"), "\"'\r\n=1+1\"")
    XCTAssertEqual(GalleryMatrix.formatCSVField("  =HYPERLINK(\"x\",\"y\")"), "\"'  =HYPERLINK(\"\"x\"\",\"\"y\"\")\"")
    XCTAssertEqual(GalleryMatrix.formatCSVField("Plain, \"Quoted\"\nLine2"), "\"Plain, \"\"Quoted\"\"\nLine2\"")
    XCTAssertEqual(GalleryMatrix.formatCSVField("#007AFF"), "#007AFF")

    let root = try makeTempRoot("csv-injection")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let cells = [
      makeCell(id: "c0", column: 0, title: "=1+1, \"quoted\"\r\nline2", state: "+enabled", planIDs: ["@plan.a", "plan,b"]),
      makeCell(id: "c1", column: 1, title: "-2+3\nnext", state: "\t=cmd", planIDs: ["  =plan.c"]),
    ]
    let manifest = makeManifest(pageID: "csv-special", displayScale: 1, cells: cells)
    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    try writePageBundle(manifest: manifest, stem: "csv-special", windowActivity: hostForeground, frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: manifest, stem: "csv-special", windowActivity: hostForeground, frames: [img, img, img], in: tgtDir)

    let batchFile = root.appendingPathComponent("batch.json")
    _ = try runBatchAndSave(refDir: refDir, tgtDir: tgtDir, repDir: repDir, batchFile: batchFile)

    let csv = try GalleryMatrix.build(referenceDirectory: refDir, batchReport: batchFile, reportDirectory: repDir).csvString()
    let records = try parseRFC4180(csv)
    XCTAssertEqual(records.count, 3)
    for rec in records { XCTAssertEqual(rec.count, GalleryMatrix.csvHeaders.count) }

    let r0 = rowDict(records, index: 1)
    XCTAssertEqual(r0["title"], "'=1+1, \"quoted\"\r\nline2")
    XCTAssertEqual(r0["state"], "'+enabled")
    XCTAssertEqual(r0["plan_ids"], "'@plan.a;plan,b")
    XCTAssertEqual(r0["changed_pixels"], "0")

    let r1 = rowDict(records, index: 2)
    XCTAssertEqual(r1["title"], "'-2+3\nnext")
    XCTAssertEqual(r1["state"], "'\t=cmd")
    XCTAssertEqual(r1["plan_ids"], "'  =plan.c")
  }

  // MARK: - 6. Report Mismatch, Path Traversal & Symlink Security Rejections

  func testReportMismatchesPathTraversalAndSymlinkRejections() throws {
    let root = try makeTempRoot("mismatch-and-security")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let manifest = makeManifest(pageID: "safe-page", displayScale: 1)
    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    try writePageBundle(manifest: manifest, stem: "safe-page", windowActivity: hostForeground, frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: manifest, stem: "safe-page", windowActivity: hostForeground, frames: [img, img, img], in: tgtDir)

    let batchFile = root.appendingPathComponent("batch.json")
    let report = try runBatchAndSave(refDir: refDir, tgtDir: tgtDir, repDir: repDir, batchFile: batchFile)
    let cmpFile = repDir.appendingPathComponent(try XCTUnwrap(report.pages.first?.comparison?.reportFile))
    let originalCmpData = try Data(contentsOf: cmpFile)
    let originalBatchData = try Data(contentsOf: batchFile)

    func assertMatrixError(
      ref: String? = nil, batch: String? = nil, rep: String? = nil,
      check: (GalleryMatrixError) -> Bool, file: StaticString = #filePath, line: UInt = #line
    ) {
      XCTAssertThrowsError(
        try GalleryMatrix.build(
          referenceDirectoryPath: ref ?? refDir.path,
          batchReportPath: batch ?? batchFile.path,
          reportDirectoryPath: rep ?? repDir.path),
        file: file, line: line
      ) { error in
        guard let matrixErr = error as? GalleryMatrixError else {
          XCTFail("Expected GalleryMatrixError, got \(error)", file: file, line: line)
          return
        }
        XCTAssertTrue(check(matrixErr), "Unexpected error \(matrixErr)", file: file, line: line)
      }
    }

    // (a) Reordered cells in comparison JSON -> reportMismatch
    var cmpJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: originalCmpData) as? [String: Any])
    var cmpCells = try XCTUnwrap(cmpJSON["cells"] as? [[String: Any]])
    cmpCells.reverse()
    cmpJSON["cells"] = cmpCells
    try JSONSerialization.data(withJSONObject: cmpJSON).write(to: cmpFile)
    assertMatrixError { if case .reportMismatch = $0 { return true }; return false }

    // (b) Wrong appearance in comparison JSON -> reportMismatch
    var wrongTheme = try XCTUnwrap(JSONSerialization.jsonObject(with: originalCmpData) as? [String: Any])
    wrongTheme["appearance"] = "dark"
    try JSONSerialization.data(withJSONObject: wrongTheme).write(to: cmpFile)
    assertMatrixError { if case .reportMismatch = $0 { return true }; return false }
    try originalCmpData.write(to: cmpFile)

    // (c) Duplicate pageID in batch.json (conflicting evidence, no silent overwrite) -> reportMismatch
    var dupBatch = try XCTUnwrap(JSONSerialization.jsonObject(with: originalBatchData) as? [String: Any])
    let pages = try XCTUnwrap(dupBatch["pages"] as? [[String: Any]])
    dupBatch["pages"] = pages + pages
    var summary = try XCTUnwrap(dupBatch["summary"] as? [String: Any])
    summary["totalPages"] = 2
    dupBatch["summary"] = summary
    let dupBatchFile = root.appendingPathComponent("dup-batch.json")
    try JSONSerialization.data(withJSONObject: dupBatch).write(to: dupBatchFile)
    assertMatrixError(batch: dupBatchFile.path) { if case .reportMismatch = $0 { return true }; return false }

    // (d) Tampered reportFile attempting directory traversal -> pathTraversalRejected
    var escapeBatch = try XCTUnwrap(JSONSerialization.jsonObject(with: originalBatchData) as? [String: Any])
    var escapePages = try XCTUnwrap(escapeBatch["pages"] as? [[String: Any]])
    var escapeCmp = try XCTUnwrap(escapePages[0]["comparison"] as? [String: Any])
    escapeCmp["reportFile"] = "../outside-comparison.json"
    escapePages[0]["comparison"] = escapeCmp
    escapeBatch["pages"] = escapePages
    let escapeBatchFile = root.appendingPathComponent("escape-batch.json")
    try JSONSerialization.data(withJSONObject: escapeBatch).write(to: escapeBatchFile)
    assertMatrixError(batch: escapeBatchFile.path) {
      if case .pathTraversalRejected(let role, _) = $0 { return role == "reportFile" }; return false
    }

    // (e) Symlinks on input dirs, batch file, child manifest, and child comparison report -> symlinkRejected
    let symRef = root.appendingPathComponent("sym-ref")
    let symBatch = root.appendingPathComponent("sym-batch.json")
    let symRep = root.appendingPathComponent("sym-rep")
    try FileManager.default.createSymbolicLink(atPath: symRef.path, withDestinationPath: refDir.path)
    try FileManager.default.createSymbolicLink(atPath: symBatch.path, withDestinationPath: batchFile.path)
    try FileManager.default.createSymbolicLink(atPath: symRep.path, withDestinationPath: repDir.path)
    assertMatrixError(ref: symRef.path) { if case .symlinkRejected(let r, _) = $0 { return r == "reference" }; return false }
    assertMatrixError(batch: symBatch.path) { if case .symlinkRejected(let r, _) = $0 { return r == "batch" }; return false }
    assertMatrixError(rep: symRep.path) { if case .symlinkRejected(let r, _) = $0 { return r == "report" }; return false }

    let symChildRepDir = root.appendingPathComponent("sym-child-rep", isDirectory: true)
    try FileManager.default.createDirectory(at: symChildRepDir, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: symChildRepDir.appendingPathComponent(cmpFile.lastPathComponent).path,
      withDestinationPath: cmpFile.path)
    assertMatrixError(rep: symChildRepDir.path) {
      if case .symlinkRejected(let r, _) = $0 { return r == "reportFile" }; return false
    }

    let symChildRefDir = root.appendingPathComponent("sym-child-ref", isDirectory: true)
    try FileManager.default.createDirectory(at: symChildRefDir, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: symChildRefDir.appendingPathComponent("safe-page-manifest.json").path,
      withDestinationPath: refDir.appendingPathComponent("safe-page-manifest.json").path)
    assertMatrixError(ref: symChildRefDir.path) {
      if case .symlinkRejected(let r, _) = $0 { return r == "reference" }; return false
    }

    // (f) Path traversal in CLI-style arguments -> pathTraversalRejected
    assertMatrixError(ref: refDir.path + "/../ref") {
      if case .pathTraversalRejected(let r, _) = $0 { return r == "reference" }; return false
    }
  }
}
