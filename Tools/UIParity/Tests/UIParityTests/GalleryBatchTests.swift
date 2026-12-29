import CoreGraphics
import Foundation
import ImageIO
import UIParity
import XCTest

final class GalleryBatchTests: XCTestCase {
  private let white: [UInt8] = [255, 255, 255, 255]
  private let black: [UInt8] = [0, 0, 0, 255]
  private let blue: [UInt8] = [0, 122, 255, 255]
  private let blueOffByOne: [UInt8] = [0, 122, 254, 255]
  private let green: [UInt8] = [52, 199, 89, 255]

  private let hostInactiveActivity = GalleryWindowActivity(
    requested: "inactive",
    effective: "inactive",
    isSimulated: false,
    mode: "host-inactive-window"
  )
  private let simulatedActiveActivity = GalleryWindowActivity(
    requested: "active",
    effective: "active",
    isSimulated: true,
    mode: "simulated-control-active-state"
  )
  private let hostForegroundActivity = GalleryWindowActivity(
    requested: "active",
    effective: "active",
    isSimulated: false,
    mode: "host-foreground"
  )

  // MARK: - Real PNG & Fixture Helpers

  private func makeTempRoot(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-batch-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func makeImage(
    width: Int,
    height: Int,
    alphaInfo: CGImageAlphaInfo = .last,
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
        bitmapInfo: CGBitmapInfo(rawValue: alphaInfo.rawValue),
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
    platform: String = "desktop"
  ) -> GalleryCellManifest {
    GalleryCellManifest(
      id: id,
      row: row,
      column: column,
      xPt: xPt,
      yPt: yPt,
      widthPt: widthPt,
      heightPt: heightPt,
      platform: platform,
      category: "buttons",
      controlKind: "button",
      style: "borderedProminent",
      variant: "borderedProminent",
      state: "enabled",
      title: "Action",
      summary: "Synthetic gallery batch cell \(id)",
      controlSize: "regular"
    )
  }

  private func makeManifest(
    pageID: String,
    templateID: String = "desktop-buttons",
    title: String = "Desktop Buttons",
    platform: String = "desktop",
    category: String = "buttons",
    appearance: String = "light",
    backgroundHex: String = "#FFFFFF",
    canvasWidthPt: Double = 80,
    canvasHeightPt: Double = 40,
    columns: Int = 2,
    rows: Int = 1,
    cellWidthPt: Double = 40,
    cellHeightPt: Double = 40,
    displayScale: Double? = 2,
    cells: [GalleryCellManifest]? = nil
  ) -> GalleryPageManifest {
    let resolvedCells =
      cells
      ?? [
        makeCell(
          id: "\(pageID).c0", row: 0, column: 0, xPt: 0, yPt: 0,
          widthPt: cellWidthPt, heightPt: cellHeightPt, platform: platform),
        makeCell(
          id: "\(pageID).c1", row: 0, column: 1, xPt: cellWidthPt, yPt: 0,
          widthPt: cellWidthPt, heightPt: cellHeightPt, platform: platform),
      ]
    return GalleryPageManifest(
      schemaVersion: 1,
      pageID: pageID,
      templateID: templateID,
      title: title,
      platform: platform,
      category: category,
      appearance: appearance,
      backgroundHex: backgroundHex,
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
    let outputData: Data
    if let windowActivity {
      var jsonObject = try XCTUnwrap(
        JSONSerialization.jsonObject(with: baseData) as? [String: Any]
      )
      let activityData = try encoder.encode(windowActivity)
      jsonObject["windowActivity"] = try JSONSerialization.jsonObject(with: activityData)
      outputData = try JSONSerialization.data(
        withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys]
      )
    } else {
      outputData = baseData
    }
    try outputData.write(to: directory.appendingPathComponent("\(stem)-manifest.json"))
  }

  private func writePNG(_ image: CGImage, stem: String, frameIndex: Int, in directory: URL) throws {
    let data = try PortableChartLocator.pngData(for: image)
    try data.write(to: directory.appendingPathComponent("\(stem)-screen-\(frameIndex).png"))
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
      try writePNG(img, stem: stem, frameIndex: index, in: directory)
    }
  }

  private func makeTwoCellImage(
    scale: Double,
    background: [UInt8],
    leftColor: [UInt8],
    rightColor: [UInt8],
    rightShiftPtX: Double = 0,
    alphaInfo: CGImageAlphaInfo = .last
  ) throws -> CGImage {
    let width = Int((80.0 * scale).rounded())
    let height = Int((40.0 * scale).rounded())
    let half = width / 2
    let x0 = Int((10.0 * scale).rounded())
    let x1 = Int((30.0 * scale).rounded())
    let y0 = Int((10.0 * scale).rounded())
    let y1 = Int((30.0 * scale).rounded())
    let shiftPx = Int((rightShiftPtX * scale).rounded())
    return try makeImage(width: width, height: height, alphaInfo: alphaInfo) { x, y in
      if x < half {
        return (x0..<x1).contains(x) && (y0..<y1).contains(y) ? leftColor : background
      } else {
        let lx = x - half
        return ((x0 + shiftPx)..<(x1 + shiftPx)).contains(lx) && (y0..<y1).contains(y)
          ? rightColor : background
      }
    }
  }

  // MARK: - Same-Scale Pass, PageID Alignment, Real windowActivity & PNG Encoding Independence

  func testSameScaleBatchPassAlignsByPageIDPreservesWindowActivityAndAcceptsDifferentPNGEncodings() throws {
    let root = try makeTempRoot("same-scale-pass")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let lightManifest = makeManifest(
      pageID: "desktop-buttons-light",
      templateID: "desktop-buttons",
      appearance: "light",
      backgroundHex: "#FFFFFF",
      displayScale: 2
    )
    let darkManifest = makeManifest(
      pageID: "desktop-toggles-dark",
      templateID: "desktop-toggles",
      title: "Desktop Toggles",
      category: "toggles",
      appearance: "dark",
      backgroundHex: "#000000",
      displayScale: 2
    )

    // Identical sRGB pixels encoded as 32-bit RGBA (.last), 24-bit RGB (.noneSkipLast), and premultiplied RGBA.
    let lightRGBA = try makeTwoCellImage(
      scale: 2, background: white, leftColor: blue, rightColor: green, alphaInfo: .last)
    let lightRGB24 = try makeTwoCellImage(
      scale: 2, background: white, leftColor: blue, rightColor: green, alphaInfo: .noneSkipLast)
    let lightPremul = try makeTwoCellImage(
      scale: 2, background: white, leftColor: blue, rightColor: green, alphaInfo: .premultipliedLast)

    XCTAssertNotEqual(
      try PortableChartLocator.pngData(for: lightRGBA),
      try PortableChartLocator.pngData(for: lightRGB24),
      "Fixture must use distinct PNG byte encodings"
    )

    let darkImg = try makeTwoCellImage(
      scale: 2, background: black, leftColor: blue, rightColor: green)

    // Page 0: iOS/host-foreground active vs simulated-control-active-state active (both effective == "active").
    try writePageBundle(
      manifest: lightManifest,
      stem: "arbitrary-ref-capture",
      windowActivity: hostForegroundActivity,
      frames: [lightRGBA, lightRGB24, lightPremul],
      in: refDir
    )
    try writePageBundle(
      manifest: lightManifest,
      stem: "desktop-buttons-light-simulated-active",
      windowActivity: simulatedActiveActivity,
      frames: [lightRGB24, lightRGBA, lightRGB24],
      in: tgtDir
    )

    // Page 1: both sides simulated active.
    try writePageBundle(
      manifest: darkManifest,
      stem: "desktop-toggles-dark-simulated-active",
      windowActivity: simulatedActiveActivity,
      frames: [darkImg, darkImg, darkImg],
      in: refDir
    )
    try writePageBundle(
      manifest: darkManifest,
      stem: "desktop-toggles-dark-simulated-active",
      windowActivity: simulatedActiveActivity,
      frames: [darkImg, darkImg, darkImg],
      in: tgtDir
    )

    let report = try GalleryBatch.run(
      referenceDirectoryPath: refDir.path,
      targetDirectoryPath: tgtDir.path,
      reportDirectoryPath: repDir.path
    )

    XCTAssertTrue(report.passed)
    XCTAssertTrue(report.sameScaleAllPassed)
    XCTAssertEqual(report.summary.referenceManifestCount, 2)
    XCTAssertEqual(report.summary.targetManifestCount, 2)
    XCTAssertEqual(report.summary.totalPages, 2)
    XCTAssertEqual(report.summary.comparedPages, 2)
    XCTAssertEqual(report.summary.sameScaleComparedPages, 2)
    XCTAssertEqual(report.summary.crossScaleComparedPages, 0)
    XCTAssertEqual(report.summary.passedPages, 2)
    XCTAssertEqual(report.summary.failedPages, 0)
    XCTAssertEqual(report.summary.unverifiedPages, 0)
    XCTAssertEqual(report.summary.windowActivityMismatchPages, 0)
    XCTAssertEqual(report.summary.missingWindowActivityPages, 0)
    XCTAssertEqual(report.summary.totalCells, 4)
    XCTAssertEqual(report.summary.passedCells, 4)
    XCTAssertEqual(report.summary.unverifiedCells, 0)
    XCTAssertEqual(report.summary.failedCells, 0)
    XCTAssertTrue(report.summary.hasComparablePixels)
    XCTAssertEqual(report.summary.pixelComparisonAvailability, .allPagesSameScale)
    XCTAssertEqual(report.summary.totalChangedPixels, 0)
    XCTAssertEqual(report.summary.sumCellChangedPixels, 0)
    XCTAssertEqual(report.summary.outsideComparedCellsChangedPixels, 0)
    XCTAssertEqual(report.summary.maxPixelChannelDelta, 0)
    XCTAssertEqual(report.summary.referenceSimulatedActivePages, 1)
    XCTAssertEqual(report.summary.targetSimulatedActivePages, 2)

    XCTAssertEqual(report.pages.map(\.pageID), ["desktop-buttons-light", "desktop-toggles-dark"])
    let page0 = report.pages[0]
    XCTAssertEqual(page0.status, .passed)
    XCTAssertTrue(page0.passed)
    XCTAssertEqual(page0.reference?.windowActivity, hostForegroundActivity)
    XCTAssertEqual(page0.reference?.windowActivation, .standard)
    XCTAssertEqual(page0.reference?.isSimulatedActive, false)
    XCTAssertEqual(page0.target?.windowActivity, simulatedActiveActivity)
    XCTAssertEqual(page0.target?.windowActivation, .simulatedActive)
    XCTAssertEqual(page0.target?.isSimulatedActive, true)
    XCTAssertEqual(page0.windowActivity?.status, .matched)
    XCTAssertEqual(page0.windowActivity?.effectiveMatched, true)
    XCTAssertEqual(page0.windowActivity?.referenceEffective, "active")
    XCTAssertEqual(page0.windowActivity?.targetEffective, "active")

    let cmpFile0 = try XCTUnwrap(page0.comparison?.reportFile)
    let decodedCmp0 = try JSONDecoder().decode(
      GalleryPageComparison.self, from: Data(contentsOf: repDir.appendingPathComponent(cmpFile0)))
    XCTAssertEqual(decodedCmp0.pageID, "desktop-buttons-light")
    XCTAssertTrue(decodedCmp0.passed)
    XCTAssertEqual(decodedCmp0.pixelDifference?.changedPixels, 0)

    let jsonA = try report.jsonData(prettyPrinted: true)
    let jsonB = try report.jsonData(prettyPrinted: true)
    XCTAssertEqual(jsonA, jsonB)
    XCTAssertEqual(try GalleryBatchReport.decode(from: jsonA), report)
  }

  // MARK: - Real windowActivity Mismatch & Missing Metadata Handling

  func testWindowActivityEffectiveMismatchAndMissingStillEmitImageComparisonAndBlockPass() throws {
    let root = try makeTempRoot("window-activity")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    let imgDiff = try makeImage(width: 80, height: 40) { x, y in
      if x == 15 && y == 15 { return self.blueOffByOne }
      if x < 40 {
        return (10..<30).contains(x) && (10..<30).contains(y) ? self.blue : self.white
      } else {
        let lx = x - 40
        return (10..<30).contains(lx) && (10..<30).contains(y) ? self.green : self.white
      }
    }

    // 1) Identical pixels, but ref is host-inactive-window ("inactive") and tgt is simulated active ("active").
    // Must still emit GalleryPageComparison, preserve both windowActivity objects, and block pass!
    let m1 = makeManifest(pageID: "p1-inactive-vs-active-zero-diff", displayScale: 1)
    try writePageBundle(
      manifest: m1, stem: "p1-ref", windowActivity: hostInactiveActivity,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m1, stem: "p1-tgt-simulated-active", windowActivity: simulatedActiveActivity,
      frames: [img, img, img], in: tgtDir)

    // 2) Active vs inactive WITH actual pixel diff: still emits image comparison and reports both pixelDiff and activity mismatch.
    let m2 = makeManifest(pageID: "p2-active-vs-inactive-pixel-diff", displayScale: 1)
    try writePageBundle(
      manifest: m2, stem: "p2-ref", windowActivity: hostForegroundActivity,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m2, stem: "p2-tgt", windowActivity: hostInactiveActivity,
      frames: [imgDiff, imgDiff, imgDiff], in: tgtDir)

    // 3) One-sided missing windowActivity: ref has host-foreground, tgt omits windowActivity -> marked missing & blocked.
    let m3 = makeManifest(pageID: "p3-missing-target-activity", displayScale: 1)
    try writePageBundle(
      manifest: m3, stem: "p3-ref", windowActivity: hostForegroundActivity,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m3, stem: "p3-tgt", windowActivity: nil,
      frames: [img, img, img], in: tgtDir)

    // 4) Both sides missing windowActivity, but stems disagree (standard vs -simulated-active) -> marked missing & blocked.
    let m4 = makeManifest(pageID: "p4-missing-both-stem-conflict", displayScale: 1)
    try writePageBundle(
      manifest: m4, stem: "p4-ref", windowActivity: nil,
      frames: [img, img, img], in: refDir)
    try writePageBundle(
      manifest: m4, stem: "p4-tgt-simulated-active", windowActivity: nil,
      frames: [img, img, img], in: tgtDir)

    let report = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)

    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.sameScaleAllPassed)
    XCTAssertEqual(report.summary.comparedPages, 4)
    XCTAssertEqual(report.summary.passedPages, 0)
    XCTAssertEqual(report.summary.windowActivityMismatchPages, 4)
    XCTAssertEqual(report.summary.missingWindowActivityPages, 2)
    XCTAssertEqual(report.summary.totalChangedPixels, 1)
    XCTAssertEqual(report.summary.sumCellChangedPixels, 1)
    XCTAssertEqual(report.summary.outsideComparedCellsChangedPixels, 0)

    let p1 = report.pages[0]
    XCTAssertEqual(p1.status, .windowActivityMismatch)
    XCTAssertFalse(p1.passed)
    XCTAssertNotNil(p1.comparison)
    XCTAssertEqual(p1.comparison?.changedPixels, 0)
    XCTAssertEqual(p1.reference?.windowActivity, hostInactiveActivity)
    XCTAssertEqual(p1.target?.windowActivity, simulatedActiveActivity)
    XCTAssertEqual(p1.windowActivity?.status, .effectiveMismatch)
    XCTAssertEqual(p1.windowActivity?.referenceEffective, "inactive")
    XCTAssertEqual(p1.windowActivity?.targetEffective, "active")
    XCTAssertTrue(p1.reasons.contains("windowActivity.effectiveMismatch(reference=inactive,target=active)"))
    XCTAssertTrue(
      FileManager.default.fileExists(
        atPath: repDir.appendingPathComponent(try XCTUnwrap(p1.comparison?.reportFile)).path)
    )

    let p2 = report.pages[1]
    XCTAssertEqual(p2.status, .pixelDiff)
    XCTAssertFalse(p2.passed)
    XCTAssertEqual(p2.comparison?.changedPixels, 1)
    XCTAssertEqual(p2.windowActivity?.status, .effectiveMismatch)
    XCTAssertTrue(p2.reasons.contains("windowActivity.effectiveMismatch(reference=active,target=inactive)"))

    let p3 = report.pages[2]
    XCTAssertEqual(p3.status, .windowActivityMismatch)
    XCTAssertFalse(p3.passed)
    XCTAssertNotNil(p3.comparison)
    XCTAssertEqual(p3.windowActivity?.status, .missingOnTarget)
    XCTAssertEqual(p3.windowActivity?.hasMissingEffective, true)
    XCTAssertTrue(p3.reasons.contains("windowActivity.effectiveMissing(target)"))

    let p4 = report.pages[3]
    XCTAssertEqual(p4.status, .windowActivityMismatch)
    XCTAssertFalse(p4.passed)
    XCTAssertNotNil(p4.comparison)
    XCTAssertEqual(p4.windowActivity?.status, .missingOnBoth)
    XCTAssertEqual(p4.windowActivity?.isInconsistent, true)
  }

  // MARK: - Unoccupied Canvas Overflow Pixels vs Per-Cell Changed Pixels

  func testDistinguishesWholeCanvasSumCellAndOutsideComparedCellsChangedPixels() throws {
    let root = try makeTempRoot("outside-cell-pixels")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    // Canvas is 100x40 pt at 1x, with two 40x40 cells covering x in 0..<80 and unoccupied canvas margin x in 80..<100.
    let makeMarginManifest: (String) -> GalleryPageManifest = { pageID in
      self.makeManifest(
        pageID: pageID,
        canvasWidthPt: 100,
        canvasHeightPt: 40,
        columns: 2,
        rows: 1,
        cellWidthPt: 40,
        cellHeightPt: 40,
        displayScale: 1
      )
    }

    let baseImg = try makeImage(width: 100, height: 40) { x, y in
      if x < 40 {
        return (10..<30).contains(x) && (10..<30).contains(y) ? self.blue : self.white
      } else if x < 80 {
        let lx = x - 40
        return (10..<30).contains(lx) && (10..<30).contains(y) ? self.green : self.white
      }
      return self.white
    }

    // Page 0: 3 changed pixels strictly outside compared cells (x = 85..87, y = 10); all cells identical.
    let outsideOnlyImg = try makeImage(width: 100, height: 40) { x, y in
      if y == 10 && (85...87).contains(x) { return self.blue }
      if x < 40 {
        return (10..<30).contains(x) && (10..<30).contains(y) ? self.blue : self.white
      } else if x < 80 {
        let lx = x - 40
        return (10..<30).contains(lx) && (10..<30).contains(y) ? self.green : self.white
      }
      return self.white
    }

    // Page 1: 1 changed pixel inside cell 0 (15, 15) + 2 changed pixels outside compared cells (90..91, 20).
    let mixedImg = try makeImage(width: 100, height: 40) { x, y in
      if x == 15 && y == 15 { return self.blueOffByOne }
      if y == 20 && (90...91).contains(x) { return self.blueOffByOne }
      if x < 40 {
        return (10..<30).contains(x) && (10..<30).contains(y) ? self.blue : self.white
      } else if x < 80 {
        let lx = x - 40
        return (10..<30).contains(lx) && (10..<30).contains(y) ? self.green : self.white
      }
      return self.white
    }

    let m0 = makeMarginManifest("p0-outside-only")
    try writePageBundle(
      manifest: m0, stem: "p0", windowActivity: hostForegroundActivity,
      frames: [baseImg, baseImg, baseImg], in: refDir)
    try writePageBundle(
      manifest: m0, stem: "p0", windowActivity: hostForegroundActivity,
      frames: [outsideOnlyImg, outsideOnlyImg, outsideOnlyImg], in: tgtDir)

    let m1 = makeMarginManifest("p1-mixed-inside-and-outside")
    try writePageBundle(
      manifest: m1, stem: "p1", windowActivity: hostForegroundActivity,
      frames: [baseImg, baseImg, baseImg], in: refDir)
    try writePageBundle(
      manifest: m1, stem: "p1", windowActivity: hostForegroundActivity,
      frames: [mixedImg, mixedImg, mixedImg], in: tgtDir)

    let report = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)

    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.sameScaleAllPassed)
    XCTAssertTrue(report.summary.hasComparablePixels)
    XCTAssertEqual(report.summary.pixelComparisonAvailability, .allPagesSameScale)
    XCTAssertEqual(report.summary.totalChangedPixels, 6)
    XCTAssertEqual(report.summary.sumCellChangedPixels, 1)
    XCTAssertEqual(report.summary.outsideComparedCellsChangedPixels, 5)
    XCTAssertEqual(report.summary.maxPixelChannelDelta, 255)

    let p0 = report.pages[0]
    XCTAssertEqual(p0.status, .pixelDiff)
    XCTAssertFalse(p0.passed)
    XCTAssertEqual(p0.comparison?.summary.passedCells, 2)
    XCTAssertEqual(p0.comparison?.summary.failedCells, 0)
    XCTAssertEqual(p0.comparison?.changedPixels, 3)
    XCTAssertEqual(p0.comparison?.sumCellChangedPixels, 0)
    XCTAssertEqual(p0.comparison?.outsideComparedCellsChangedPixels, 3)
    XCTAssertEqual(p0.comparison?.maxPixelChannelDelta, 255)

    let p1 = report.pages[1]
    XCTAssertEqual(p1.status, .pixelDiff)
    XCTAssertEqual(p1.comparison?.changedPixels, 3)
    XCTAssertEqual(p1.comparison?.sumCellChangedPixels, 1)
    XCTAssertEqual(p1.comparison?.outsideComparedCellsChangedPixels, 2)
  }

  // MARK: - Same-Scale Zero Tolerance & Unmeasurable Cell Protection

  func testSameScaleZeroToleranceDetectsSinglePixelDiffAndUnmeasurableBlankCell() throws {
    let root = try makeTempRoot("same-scale-diff")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let diffManifest = makeManifest(pageID: "page-a-diff", displayScale: 1)
    let refImg = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    let tgtImgOnePixel = try makeImage(width: 80, height: 40) { x, y in
      if x == 15 && y == 15 { return self.blueOffByOne }
      if x < 40 {
        return (10..<30).contains(x) && (10..<30).contains(y) ? self.blue : self.white
      } else {
        let lx = x - 40
        return (10..<30).contains(lx) && (10..<30).contains(y) ? self.green : self.white
      }
    }
    try writePageBundle(manifest: diffManifest, stem: "page-a-diff", frames: [refImg, refImg, refImg], in: refDir)
    try writePageBundle(
      manifest: diffManifest, stem: "page-a-diff",
      frames: [tgtImgOnePixel, tgtImgOnePixel, tgtImgOnePixel], in: tgtDir)

    let blankManifest = makeManifest(pageID: "page-b-blank", displayScale: 1)
    let blankCellImg = try makeTwoCellImage(
      scale: 1, background: white, leftColor: blue, rightColor: white)
    try writePageBundle(
      manifest: blankManifest, stem: "page-b-blank",
      frames: [blankCellImg, blankCellImg, blankCellImg], in: refDir)
    try writePageBundle(
      manifest: blankManifest, stem: "page-b-blank",
      frames: [blankCellImg, blankCellImg, blankCellImg], in: tgtDir)

    let report = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)

    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.sameScaleAllPassed)
    XCTAssertEqual(report.summary.comparedPages, 2)
    XCTAssertEqual(report.summary.sameScaleComparedPages, 2)
    XCTAssertEqual(report.summary.passedPages, 0)
    XCTAssertEqual(report.summary.failedPages, 2)
    XCTAssertEqual(report.summary.unverifiedPages, 1)
    XCTAssertTrue(report.summary.hasComparablePixels)
    XCTAssertEqual(report.summary.totalChangedPixels, 1)
    XCTAssertEqual(report.summary.sumCellChangedPixels, 1)
    XCTAssertEqual(report.summary.outsideComparedCellsChangedPixels, 0)
    XCTAssertEqual(report.summary.maxPixelChannelDelta, 1)
    XCTAssertEqual(report.summary.passedCells, 2)
    XCTAssertEqual(report.summary.unverifiedCells, 1)
    XCTAssertEqual(report.summary.failedCells, 2)

    XCTAssertEqual(report.pages[0].status, .pixelDiff)
    XCTAssertEqual(report.pages[0].comparison?.changedPixels, 1)
    XCTAssertEqual(report.pages[1].status, .unverifiedSameScale)
    XCTAssertEqual(report.pages[1].comparison?.summary.unverifiedCells, 1)
  }

  // MARK: - Heterogeneous Scale (Cross-Scale): Geometry & Color Only, No Comparable Pixels

  func testCrossScaleComparesGeometryAndColorMarksNoComparablePixelsAndNeverFalsePasses() throws {
    let root = try makeTempRoot("cross-scale")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let refManifest = makeManifest(pageID: "cross-page-diff", displayScale: 2)
    let tgtManifest = makeManifest(pageID: "cross-page-diff", displayScale: 1.5)
    let ref2x = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: blue)
    let tgt15x = try makeTwoCellImage(
      scale: 1.5, background: white, leftColor: blue, rightColor: green, rightShiftPtX: 2)
    try writePageBundle(
      manifest: refManifest, stem: "ref-2x", windowActivity: hostForegroundActivity,
      frames: [ref2x, ref2x, ref2x], in: refDir)
    try writePageBundle(
      manifest: tgtManifest, stem: "tgt-15x-simulated-active", windowActivity: simulatedActiveActivity,
      frames: [tgt15x, tgt15x, tgt15x], in: tgtDir)

    let refZero = makeManifest(pageID: "cross-page-zero-delta", displayScale: 2)
    let tgtZero = makeManifest(pageID: "cross-page-zero-delta", displayScale: 1)
    let refZeroImg = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: green)
    let tgtZeroImg = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    try writePageBundle(
      manifest: refZero, stem: "zero-2x", windowActivity: hostForegroundActivity,
      frames: [refZeroImg, refZeroImg, refZeroImg], in: refDir)
    try writePageBundle(
      manifest: tgtZero, stem: "zero-1x", windowActivity: hostForegroundActivity,
      frames: [tgtZeroImg, tgtZeroImg, tgtZeroImg], in: tgtDir)

    let report = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)

    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.sameScaleAllPassed)
    XCTAssertEqual(report.summary.totalPages, 2)
    XCTAssertEqual(report.summary.comparedPages, 2)
    XCTAssertEqual(report.summary.sameScaleComparedPages, 0)
    XCTAssertEqual(report.summary.crossScaleComparedPages, 2)
    XCTAssertEqual(report.summary.passedPages, 0)
    XCTAssertEqual(report.summary.unverifiedPages, 2)
    XCTAssertEqual(report.summary.failedPages, 2)
    XCTAssertEqual(report.summary.unverifiedCells, 4)
    XCTAssertEqual(report.summary.passedCells, 0)

    // With zero same-scale pages, pixel counts must be nil (never 0) and availability explicitly noComparablePixels.
    XCTAssertFalse(report.summary.hasComparablePixels)
    XCTAssertEqual(report.summary.pixelComparisonAvailability, .noComparablePixels)
    XCTAssertNil(report.summary.totalChangedPixels)
    XCTAssertNil(report.summary.sumCellChangedPixels)
    XCTAssertNil(report.summary.outsideComparedCellsChangedPixels)
    XCTAssertNil(report.summary.maxPixelChannelDelta)

    let reportJSON = try XCTUnwrap(String(data: try report.jsonData(), encoding: .utf8))
    XCTAssertTrue(reportJSON.contains("\"hasComparablePixels\" : false"))
    XCTAssertTrue(reportJSON.contains("\"pixelComparisonAvailability\" : \"no-comparable-pixels\""))
    XCTAssertFalse(reportJSON.contains("\"totalChangedPixels\" : 0"))

    let diffPage = report.pages[0]
    XCTAssertEqual(diffPage.status, .crossScalePixelUnverified)
    XCTAssertFalse(diffPage.passed)
    XCTAssertFalse(diffPage.pixelVerified)
    XCTAssertEqual(diffPage.comparison?.pixelComparisonStatus, .skippedScaleMismatch)
    XCTAssertNil(diffPage.comparison?.changedPixels)
    XCTAssertNil(diffPage.comparison?.sumCellChangedPixels)
    XCTAssertNil(diffPage.comparison?.outsideComparedCellsChangedPixels)
    XCTAssertEqual(try XCTUnwrap(diffPage.comparison?.summary.maxAbsoluteBoundsDeltaPt), 2.0, accuracy: 1e-9)
    XCTAssertEqual(diffPage.comparison?.summary.maxAbsoluteColorDelta, 166)

    let rawJSON = try String(
      contentsOf: repDir.appendingPathComponent(try XCTUnwrap(diffPage.comparison?.reportFile)),
      encoding: .utf8
    )
    XCTAssertTrue(rawJSON.contains("\"pixelComparisonStatus\" : \"skipped-scale-mismatch\""))
    XCTAssertTrue(rawJSON.contains("\"pixelDifference\" : null"))

    let zeroPage = report.pages[1]
    XCTAssertEqual(zeroPage.status, .crossScalePixelUnverified)
    XCTAssertFalse(zeroPage.passed)
    XCTAssertEqual(try XCTUnwrap(zeroPage.comparison?.summary.maxAbsoluteBoundsDeltaPt), 0.0, accuracy: 1e-9)
    XCTAssertEqual(zeroPage.comparison?.summary.maxAbsoluteColorDelta, 0)
  }

  // MARK: - Frame Stability, Missing Frames & DisplayScale Verification

  func testRejectsUnstableFramesMissingFramesFrameSizeDriftAndDisplayScaleMismatch() throws {
    let root = try makeTempRoot("stability-and-scale")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img1x = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    let img1xDrifted = try makeImage(width: 80, height: 40) { x, y in
      if x == 12 && y == 12 { return self.blueOffByOne }
      if x < 40 {
        return (10..<30).contains(x) && (10..<30).contains(y) ? self.blue : self.white
      } else {
        let lx = x - 40
        return (10..<30).contains(lx) && (10..<30).contains(y) ? self.green : self.white
      }
    }
    let img2x = try makeTwoCellImage(scale: 2, background: white, leftColor: blue, rightColor: green)

    let mUnstable = makeManifest(pageID: "p1-unstable", displayScale: 1)
    try writePageBundle(manifest: mUnstable, stem: "p1-unstable", frames: [img1x, img1x, img1x], in: refDir)
    try writePageBundle(
      manifest: mUnstable, stem: "p1-unstable", frames: [img1x, img1x, img1xDrifted], in: tgtDir)

    let mMissingFrame = makeManifest(pageID: "p2-missing-frame", displayScale: 1)
    try writePageBundle(
      manifest: mMissingFrame, stem: "p2-missing-frame", frames: [img1x, img1x, img1x], in: refDir)
    try writeManifest(mMissingFrame, stem: "p2-missing-frame", in: tgtDir)
    try writePNG(img1x, stem: "p2-missing-frame", frameIndex: 0, in: tgtDir)
    try writePNG(img1x, stem: "p2-missing-frame", frameIndex: 2, in: tgtDir)

    let mScaleRef = makeManifest(pageID: "p3-bad-scale", displayScale: 1)
    let mScaleTgt = makeManifest(pageID: "p3-bad-scale", displayScale: 2)
    try writePageBundle(manifest: mScaleRef, stem: "p3-bad-scale", frames: [img1x, img1x, img1x], in: refDir)
    try writePageBundle(manifest: mScaleTgt, stem: "p3-bad-scale", frames: [img1x, img1x, img1x], in: tgtDir)

    let mSizeDrift = makeManifest(pageID: "p4-frame-size-drift", displayScale: 1)
    try writePageBundle(
      manifest: mSizeDrift, stem: "p4-frame-size-drift", frames: [img1x, img2x, img1x], in: refDir)
    try writePageBundle(
      manifest: mSizeDrift, stem: "p4-frame-size-drift", frames: [img1x, img1x, img1x], in: tgtDir)

    let report = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)

    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.sameScaleAllPassed)
    XCTAssertFalse(report.summary.hasComparablePixels)
    XCTAssertEqual(report.summary.pixelComparisonAvailability, .noComparablePixels)
    XCTAssertNil(report.summary.totalChangedPixels)
    XCTAssertEqual(report.summary.comparedPages, 0)
    XCTAssertEqual(report.summary.pageCount(for: .unstableFrames), 2)
    XCTAssertEqual(report.summary.pageCount(for: .missingFrames), 1)
    XCTAssertEqual(report.summary.pageCount(for: .displayScaleMismatch), 1)

    XCTAssertEqual(report.pages[0].status, .unstableFrames)
    XCTAssertEqual(report.pages[0].target?.stability?.isStable, false)
    XCTAssertEqual(report.pages[0].target?.stability?.frame0To2Difference?.changedPixels, 1)

    XCTAssertEqual(report.pages[1].status, .missingFrames)
    XCTAssertEqual(report.pages[1].target?.stability?.missingFrameFiles, ["p2-missing-frame-screen-1.png"])

    XCTAssertEqual(report.pages[2].status, .displayScaleMismatch)
    XCTAssertEqual(report.pages[2].reference?.displayScaleVerified, true)
    XCTAssertEqual(report.pages[2].target?.displayScaleVerified, false)

    XCTAssertEqual(report.pages[3].status, .unstableFrames)
    XCTAssertEqual(report.pages[3].reference?.stability?.isStable, false)

    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: repDir.path), [])
  }

  // MARK: - Missing/Extra Pages, Duplicate IDs, Metadata Mismatch, Corrupt Manifest & Orphans

  func testRejectsMissingExtraDuplicateMetadataMismatchCorruptManifestAndOrphanFrames() throws {
    let root = try makeTempRoot("structural-failures")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let repDir = root.appendingPathComponent("reports", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)

    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)

    let refOnly = makeManifest(pageID: "page-only-in-ref", displayScale: 1)
    let tgtOnly = makeManifest(pageID: "page-only-in-tgt", displayScale: 1)
    try writePageBundle(manifest: refOnly, stem: "same-filename", frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: tgtOnly, stem: "same-filename", frames: [img, img, img], in: tgtDir)

    let dupManifest = makeManifest(pageID: "page-duplicate", displayScale: 1)
    try writePageBundle(manifest: dupManifest, stem: "dup-ref", frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: dupManifest, stem: "dup-tgt", frames: [img, img, img], in: tgtDir)
    try writePageBundle(
      manifest: dupManifest, stem: "dup-tgt-simulated-active", frames: [img, img, img], in: tgtDir)

    let metaRef = makeManifest(
      pageID: "page-meta-mismatch", templateID: "tpl-a", platform: "desktop",
      appearance: "light", backgroundHex: "#FFFFFF", displayScale: 1)
    let metaTgt = makeManifest(
      pageID: "page-meta-mismatch", templateID: "tpl-b", platform: "mobile",
      appearance: "light", backgroundHex: "#FAFAFA", displayScale: 1)
    try writePageBundle(manifest: metaRef, stem: "meta-ref", frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: metaTgt, stem: "meta-tgt", frames: [img, img, img], in: tgtDir)

    try Data("{ not-valid-json".utf8).write(
      to: refDir.appendingPathComponent("corrupt-manifest.json"))
    try writePNG(img, stem: "orphan-capture", frameIndex: 0, in: tgtDir)

    let report = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: repDir)

    XCTAssertFalse(report.passed)
    XCTAssertFalse(report.sameScaleAllPassed)
    XCTAssertEqual(report.summary.comparedPages, 0)
    XCTAssertEqual(report.summary.pageCount(for: .missingInTarget), 1)
    XCTAssertEqual(report.summary.pageCount(for: .missingInReference), 1)
    XCTAssertEqual(report.summary.pageCount(for: .duplicatePageID), 1)
    XCTAssertEqual(report.summary.pageCount(for: .metadataMismatch), 1)
    XCTAssertEqual(report.summary.pageCount(for: .invalidManifest), 1)
    XCTAssertEqual(report.summary.pageCount(for: .orphanFrames), 1)

    let byID = Dictionary(
      uniqueKeysWithValues: report.pages.compactMap { page -> (String, GalleryBatchPageResult)? in
        guard let id = page.pageID else { return nil }
        return (id, page)
      }
    )
    XCTAssertEqual(byID["page-only-in-ref"]?.status, .missingInTarget)
    XCTAssertEqual(byID["page-only-in-tgt"]?.status, .missingInReference)
    XCTAssertEqual(byID["page-duplicate"]?.status, .duplicatePageID)
    XCTAssertEqual(
      byID["page-duplicate"]?.target?.duplicateManifestFiles,
      ["dup-tgt-manifest.json", "dup-tgt-simulated-active-manifest.json"]
    )
    XCTAssertEqual(byID["page-meta-mismatch"]?.status, .metadataMismatch)
    let metaReasons = byID["page-meta-mismatch"]?.reasons.joined(separator: ";") ?? ""
    XCTAssertTrue(metaReasons.contains("metadata.templateIDMismatch"))
    XCTAssertTrue(metaReasons.contains("metadata.platformMismatch"))
    XCTAssertTrue(metaReasons.contains("metadata.backgroundHexMismatch"))

    XCTAssertTrue(report.pages.contains { $0.status == .invalidManifest })
    XCTAssertTrue(report.pages.contains { $0.status == .orphanFrames })
  }

  // MARK: - Path Safety, Symlinks, Empty Directories & Output Isolation

  func testSecurityRejectsEmptyDirectoriesPathTraversalSymlinksAndOutputOverlapOrOverwrite() throws {
    let root = try makeTempRoot("security")
    defer { try? FileManager.default.removeItem(at: root) }

    let refDir = root.appendingPathComponent("ref", isDirectory: true)
    let tgtDir = root.appendingPathComponent("tgt", isDirectory: true)
    let emptyDir = root.appendingPathComponent("empty", isDirectory: true)
    let existingEmptyReportDir = root.appendingPathComponent("existing-empty-report", isDirectory: true)
    let nonEmptyReportDir = root.appendingPathComponent("non-empty-report", isDirectory: true)
    try FileManager.default.createDirectory(at: refDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: tgtDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: existingEmptyReportDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: nonEmptyReportDir, withIntermediateDirectories: true)

    let manifest = makeManifest(pageID: "safe-page", displayScale: 1)
    let img = try makeTwoCellImage(scale: 1, background: white, leftColor: blue, rightColor: green)
    try writePageBundle(manifest: manifest, stem: "safe-page", frames: [img, img, img], in: refDir)
    try writePageBundle(manifest: manifest, stem: "safe-page", frames: [img, img, img], in: tgtDir)

    let unusedReport = root.appendingPathComponent("unused-report", isDirectory: true)
    XCTAssertThrowsError(
      try GalleryBatch.run(
        referenceDirectory: emptyDir, targetDirectory: tgtDir, reportDirectory: unusedReport)
    ) { error in
      guard case GalleryBatchError.emptyDirectory(let role, _) = error else {
        XCTFail("Expected emptyDirectory, got \(error)")
        return
      }
      XCTAssertEqual(role, "reference")
    }
    XCTAssertFalse(FileManager.default.fileExists(atPath: unusedReport.path))

    XCTAssertThrowsError(
      try GalleryBatch.run(
        referenceDirectoryPath: refDir.path + "/../ref",
        targetDirectoryPath: tgtDir.path,
        reportDirectoryPath: unusedReport.path
      )
    ) { error in
      guard case GalleryBatchError.pathTraversalRejected(let role, _) = error else {
        XCTFail("Expected pathTraversalRejected, got \(error)")
        return
      }
      XCTAssertEqual(role, "reference")
    }

    let remoteURL = try XCTUnwrap(URL(string: "https://example.com/ref"))
    XCTAssertThrowsError(
      try GalleryBatch.run(
        referenceDirectory: remoteURL, targetDirectory: tgtDir, reportDirectory: unusedReport)
    ) { error in
      guard case GalleryBatchError.invalidPath(let role, _, _) = error else {
        XCTFail("Expected invalidPath, got \(error)")
        return
      }
      XCTAssertEqual(role, "reference")
    }

    let symRefDir = root.appendingPathComponent("sym-ref")
    try FileManager.default.createSymbolicLink(atPath: symRefDir.path, withDestinationPath: refDir.path)
    XCTAssertThrowsError(
      try GalleryBatch.run(
        referenceDirectoryPath: symRefDir.path,
        targetDirectoryPath: tgtDir.path,
        reportDirectoryPath: unusedReport.path
      )
    ) { error in
      guard case GalleryBatchError.symlinkRejected(let role, _) = error else {
        XCTFail("Expected symlinkRejected, got \(error)")
        return
      }
      XCTAssertEqual(role, "reference")
    }

    let symReportDir = root.appendingPathComponent("sym-report")
    try FileManager.default.createSymbolicLink(
      atPath: symReportDir.path, withDestinationPath: existingEmptyReportDir.path)
    XCTAssertThrowsError(
      try GalleryBatch.run(
        referenceDirectoryPath: refDir.path,
        targetDirectoryPath: tgtDir.path,
        reportDirectoryPath: symReportDir.path
      )
    ) { error in
      guard case GalleryBatchError.symlinkRejected(let role, _) = error else {
        XCTFail("Expected symlinkRejected(report), got \(error)")
        return
      }
      XCTAssertEqual(role, "report")
    }

    let dirWithSymFile = root.appendingPathComponent("dir-with-sym-file", isDirectory: true)
    try FileManager.default.createDirectory(at: dirWithSymFile, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: dirWithSymFile.appendingPathComponent("safe-page-manifest.json").path,
      withDestinationPath: refDir.appendingPathComponent("safe-page-manifest.json").path
    )
    XCTAssertThrowsError(
      try GalleryBatch.run(
        referenceDirectory: dirWithSymFile, targetDirectory: tgtDir, reportDirectory: unusedReport)
    ) { error in
      guard case GalleryBatchError.symlinkRejected(let role, _) = error else {
        XCTFail("Expected symlinkRejected for child symlink, got \(error)")
        return
      }
      XCTAssertEqual(role, "reference")
    }

    for overlapping in [refDir, refDir.appendingPathComponent("sub-report"), root, tgtDir] {
      XCTAssertThrowsError(
        try GalleryBatch.run(
          referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: overlapping)
      ) { error in
        guard case GalleryBatchError.reportDirectoryOverlapsInput = error else {
          XCTFail("Expected reportDirectoryOverlapsInput for \(overlapping.path), got \(error)")
          return
        }
      }
    }

    let sentinelURL = nonEmptyReportDir.appendingPathComponent("user-file.txt")
    let sentinelBytes = Data("do-not-overwrite".utf8)
    try sentinelBytes.write(to: sentinelURL)
    XCTAssertThrowsError(
      try GalleryBatch.run(
        referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: nonEmptyReportDir)
    ) { error in
      guard case GalleryBatchError.nonEmptyReportDirectory = error else {
        XCTFail("Expected nonEmptyReportDirectory, got \(error)")
        return
      }
    }
    XCTAssertEqual(try Data(contentsOf: sentinelURL), sentinelBytes)

    let okReport = try GalleryBatch.run(
      referenceDirectory: refDir, targetDirectory: tgtDir, reportDirectory: existingEmptyReportDir)
    XCTAssertTrue(okReport.passed)
  }
}
