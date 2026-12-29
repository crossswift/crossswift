import CoreGraphics
import Foundation
import ImageIO
import UIParity
import XCTest

final class PortableChartLocatorTests: XCTestCase {
  private let backdrop: [UInt8] = [41, 41, 41, 255]
  private let white: [UInt8] = [255, 255, 255, 255]
  private let marker: [UInt8] = [225, 29, 236, 255]
  private let red: [UInt8] = [255, 0, 0, 255]
  private let blue: [UInt8] = [0, 122, 255, 255]
  private let green: [UInt8] = [52, 199, 89, 255]

  /// Fast raster builder using top-left pixel coordinates and explicit `CGColorSpace`.
  private func makeRasterImage(
    width: Int,
    height: Int,
    profile: CFString = CGColorSpace.sRGB,
    background: [UInt8] = [41, 41, 41, 255],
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
    let space = try XCTUnwrap(CGColorSpace(name: profile))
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

  private func loadPNG(at url: URL) throws -> CGImage {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
  }

  // MARK: - CoreGraphics Top-Left vs Bottom-Left Coordinate Direction

  func testCoreGraphicsBottomUpContextMatchesTopLeftLocatorAndExtraction() throws {
    let width = 360
    let height = 740
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let bitmapInfo =
      CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    let context = try XCTUnwrap(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: bitmapInfo
      )
    )

    func fillTopLeft(_ rect: GalleryPixelRect, rgb: [UInt8]) {
      context.setFillColor(
        red: CGFloat(rgb[0]) / 255.0,
        green: CGFloat(rgb[1]) / 255.0,
        blue: CGFloat(rgb[2]) / 255.0,
        alpha: CGFloat(rgb[3]) / 255.0
      )
      // Convert visual top-left rect to CGContext's native bottom-left coordinate space.
      context.fill(
        CGRect(
          x: rect.x,
          y: height - rect.y - rect.height,
          width: rect.width,
          height: rect.height
        )
      )
    }

    let expectedTop = GalleryPixelRect(x: 28, y: 30, width: 304, height: 2)
    let expectedCanvas = GalleryPixelRect(x: 28, y: 32, width: 304, height: 672)
    let expectedBottom = GalleryPixelRect(x: 28, y: 704, width: 304, height: 2)

    fillTopLeft(GalleryPixelRect(x: 0, y: 0, width: width, height: height), rgb: backdrop)
    fillTopLeft(expectedTop, rgb: marker)
    fillTopLeft(expectedCanvas, rgb: white)
    fillTopLeft(expectedBottom, rgb: marker)
    // Asymmetric landmarks inside canvas to verify upright (non-flipped) extraction.
    fillTopLeft(GalleryPixelRect(x: 38, y: 42, width: 20, height: 20), rgb: red)
    fillTopLeft(GalleryPixelRect(x: 302, y: 674, width: 20, height: 20), rgb: blue)

    let screenshot = try XCTUnwrap(context.makeImage())
    let (location, extracted) = try PortableChartLocator.extractCanvas(from: screenshot)

    XCTAssertEqual(location.coordinateOrigin, PortableChartLocation.topLeftOrigin)
    XCTAssertEqual(location.topMarkerRectPx, expectedTop)
    XCTAssertEqual(location.canvasRectPx, expectedCanvas)
    XCTAssertEqual(location.bottomMarkerRectPx, expectedBottom)
    XCTAssertEqual(location.horizontalScale, 1.0, accuracy: 1e-9)
    XCTAssertEqual(location.verticalScale, 1.0, accuracy: 1e-9)
    XCTAssertEqual(location.effectiveScale, 1.0, accuracy: 1e-9)
    XCTAssertEqual(location.evidence.topMarker.maxColorDelta, 0)
    XCTAssertEqual(location.evidence.bottomMarker.maxColorDelta, 0)
    XCTAssertEqual(location.evidence.canvasHeightErrorPx, 0, accuracy: 1e-9)

    // Extracted canvas must have top-left red and bottom-right blue (no vertical inversion).
    XCTAssertEqual(extracted.width, 304)
    XCTAssertEqual(extracted.height, 672)
    let topLeftColor = try PixelMeasurements.color(
      in: extracted, region: CGRect(x: 10, y: 10, width: 20, height: 20))
    XCTAssertEqual(topLeftColor.red, 255)
    XCTAssertEqual(topLeftColor.green, 0)
    XCTAssertEqual(topLeftColor.blue, 0)

    let bottomRightColor = try PixelMeasurements.color(
      in: extracted, region: CGRect(x: 274, y: 642, width: 20, height: 20))
    XCTAssertEqual(bottomRightColor.red, 0)
    XCTAssertEqual(bottomRightColor.green, 122)
    XCTAssertEqual(bottomRightColor.blue, 255)

    // Exact pixel identity against the original screenshot crop region.
    let diff = try PixelMeasurements.difference(
      reference: screenshot,
      actual: extracted,
      referenceRegion: location.canvasRectPx.cgRect
    )
    XCTAssertTrue(diff.isIdentical)
    XCTAssertEqual(diff.changedPixels, 0)
  }

  // MARK: - Integer, Fractional Scales & Color-Managed Markers

  func testIntegerAndFractionalScalesAndColorManagedMarkers() throws {
    // 1) 2x Retina integer scale with shifted ICC-like magenta marker (delta ~27).
    let iccShiftedMarker: [UInt8] = [209, 56, 230, 255]
    let retina2x = try makeRasterImage(
      width: 660,
      height: 1420,
      rects: [
        (GalleryPixelRect(x: 26, y: 40, width: 608, height: 4), iccShiftedMarker),
        (GalleryPixelRect(x: 26, y: 44, width: 608, height: 1344), white),
        (GalleryPixelRect(x: 26, y: 1388, width: 608, height: 4), iccShiftedMarker),
      ]
    )
    let loc2x = try PortableChartLocator.locate(in: retina2x)
    XCTAssertEqual(loc2x.canvasRectPx, GalleryPixelRect(x: 26, y: 44, width: 608, height: 1344))
    XCTAssertEqual(loc2x.horizontalScale, 2.0, accuracy: 1e-9)
    XCTAssertEqual(loc2x.verticalScale, 2.0, accuracy: 1e-9)
    XCTAssertEqual(loc2x.evidence.topMarker.maxColorDelta, 27)
    XCTAssertEqual(loc2x.evidence.candidateBarCount, 2)

    // 2) 1.25x fractional scale with asymmetric marker height rounding (3 px top, 2 px bottom).
    let frac125 = try makeRasterImage(
      width: 420,
      height: 880,
      rects: [
        (GalleryPixelRect(x: 20, y: 14, width: 380, height: 3), marker),
        (GalleryPixelRect(x: 20, y: 17, width: 380, height: 840), white),
        (GalleryPixelRect(x: 20, y: 857, width: 380, height: 2), marker),
      ]
    )
    let loc125 = try PortableChartLocator.locate(in: frac125)
    XCTAssertEqual(loc125.canvasRectPx, GalleryPixelRect(x: 20, y: 17, width: 380, height: 840))
    XCTAssertEqual(loc125.horizontalScale, 1.25, accuracy: 1e-9)
    XCTAssertEqual(loc125.verticalScale, 1.25, accuracy: 1e-9)
    XCTAssertEqual(loc125.evidence.markerHeightDeltaPx, 1)

    // 3) 1.333x non-exact fractional scale (304*1.333 ≈ 405, 672*1.333 ≈ 896, 2*1.333 ≈ 3).
    let frac133 = try makeRasterImage(
      width: 440,
      height: 930,
      rects: [
        (GalleryPixelRect(x: 16, y: 12, width: 405, height: 3), marker),
        (GalleryPixelRect(x: 16, y: 15, width: 405, height: 896), white),
        (GalleryPixelRect(x: 16, y: 911, width: 405, height: 3), marker),
      ]
    )
    let loc133 = try PortableChartLocator.locate(in: frac133)
    XCTAssertEqual(loc133.canvasRectPx, GalleryPixelRect(x: 16, y: 15, width: 405, height: 896))
    XCTAssertEqual(loc133.horizontalScale, 405.0 / 304.0, accuracy: 1e-9)
    XCTAssertEqual(loc133.verticalScale, 896.0 / 672.0, accuracy: 1e-9)
    XCTAssertLessThan(loc133.evidence.canvasHeightErrorPx, 2.0)

    // 4) Display P3 color-managed screenshot locates marker and preserves Display P3 on extract.
    let p3Screen = try makeRasterImage(
      width: 340,
      height: 710,
      profile: CGColorSpace.displayP3,
      rects: [
        (GalleryPixelRect(x: 18, y: 16, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 18, y: 18, width: 304, height: 672), white),
        (GalleryPixelRect(x: 18, y: 690, width: 304, height: 2), marker),
      ]
    )
    let (p3Loc, p3Canvas) = try PortableChartLocator.extractCanvas(from: p3Screen)
    XCTAssertEqual(p3Loc.canvasRectPx, GalleryPixelRect(x: 18, y: 18, width: 304, height: 672))
    XCTAssertEqual(p3Canvas.colorSpace?.name, CGColorSpace.displayP3)
    XCTAssertGreaterThan(p3Loc.evidence.topMarker.maxColorDelta, 0)
  }

  // MARK: - Rejections: Missing, Truncated, Misaligned, Aspect Mismatch, Ambiguous

  func testRejectsMissingTruncatedMisalignedAspectMismatchAndDuplicateWindows() throws {
    // 1) No markers at all.
    let blankScreen = try makeRasterImage(width: 340, height: 710, rects: [])
    XCTAssertThrowsError(try PortableChartLocator.locate(in: blankScreen)) {
      XCTAssertEqual($0 as? PortableChartLocatorError, .noMarkersFound)
    }

    // 2) Only one marker (bottom marker missing/scrolled off).
    let singleMarker = try makeRasterImage(
      width: 340,
      height: 710,
      rects: [
        (GalleryPixelRect(x: 18, y: 16, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 18, y: 18, width: 304, height: 672), white),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: singleMarker)) {
      XCTAssertEqual($0 as? PortableChartLocatorError, .missingMarker(foundCount: 1))
    }

    // 3) Top marker truncated at top image edge (2 px instead of 4 px at 2x).
    let truncatedTop = try makeRasterImage(
      width: 640,
      height: 1360,
      rects: [
        (GalleryPixelRect(x: 16, y: 0, width: 608, height: 2), marker),
        (GalleryPixelRect(x: 16, y: 2, width: 608, height: 1344), white),
        (GalleryPixelRect(x: 16, y: 1346, width: 608, height: 4), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: truncatedTop)) { error in
      guard case PortableChartLocatorError.truncatedMarker(let edge, _, _) = error else {
        XCTFail("Expected truncatedMarker(top), got \(error)")
        return
      }
      XCTAssertEqual(edge, "top")
    }

    // 4) Bottom marker truncated at bottom image edge.
    let truncatedBottom = try makeRasterImage(
      width: 640,
      height: 1358,
      rects: [
        (GalleryPixelRect(x: 16, y: 8, width: 608, height: 4), marker),
        (GalleryPixelRect(x: 16, y: 12, width: 608, height: 1344), white),
        (GalleryPixelRect(x: 16, y: 1356, width: 608, height: 2), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: truncatedBottom)) { error in
      guard case PortableChartLocatorError.truncatedMarker(let edge, _, _) = error else {
        XCTFail("Expected truncatedMarker(bottom), got \(error)")
        return
      }
      XCTAssertEqual(edge, "bottom")
    }

    // 5) Left edge truncated by 1 px at x == 0 (607 px instead of 608 px at 2x).
    let truncatedLeft = try makeRasterImage(
      width: 607,
      height: 1360,
      rects: [
        (GalleryPixelRect(x: 0, y: 4, width: 607, height: 4), marker),
        (GalleryPixelRect(x: 0, y: 8, width: 607, height: 1344), white),
        (GalleryPixelRect(x: 0, y: 1352, width: 607, height: 4), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: truncatedLeft)) { error in
      guard case PortableChartLocatorError.truncatedMarker(let edge, _, _) = error else {
        XCTFail("Expected truncatedMarker(left), got \(error)")
        return
      }
      XCTAssertEqual(edge, "left")
    }

    // 6) Interior ScrollView truncation (top bar clipped to 2 px inside viewport while bottom is 4 px).
    let scrollClipped = try makeRasterImage(
      width: 640,
      height: 1370,
      rects: [
        (GalleryPixelRect(x: 16, y: 10, width: 608, height: 2), marker),
        (GalleryPixelRect(x: 16, y: 12, width: 608, height: 1344), white),
        (GalleryPixelRect(x: 16, y: 1356, width: 608, height: 4), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: scrollClipped)) { error in
      guard case PortableChartLocatorError.invalidMarkerHeight = error else {
        XCTFail("Expected invalidMarkerHeight, got \(error)")
        return
      }
    }

    // 7) Gap / aspect ratio mismatch (canvas height 682 instead of 672 at 1x).
    let badGap = try makeRasterImage(
      width: 340,
      height: 720,
      rects: [
        (GalleryPixelRect(x: 18, y: 10, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 18, y: 12, width: 304, height: 682), white),
        (GalleryPixelRect(x: 18, y: 694, width: 304, height: 2), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: badGap)) { error in
      guard case PortableChartLocatorError.aspectRatioMismatch = error else {
        XCTFail("Expected aspectRatioMismatch, got \(error)")
        return
      }
    }

    // 8) Horizontally misaligned markers.
    let misaligned = try makeRasterImage(
      width: 360,
      height: 710,
      rects: [
        (GalleryPixelRect(x: 10, y: 16, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 40, y: 690, width: 304, height: 2), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: misaligned)) {
      XCTAssertEqual($0 as? PortableChartLocatorError, .misalignedMarkers(candidateCount: 2))
    }

    // 9) Duplicate windows (two complete charts side by side).
    let duplicateWindows = try makeRasterImage(
      width: 700,
      height: 720,
      rects: [
        (GalleryPixelRect(x: 20, y: 16, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 20, y: 18, width: 304, height: 672), white),
        (GalleryPixelRect(x: 20, y: 690, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 360, y: 16, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 360, y: 18, width: 304, height: 672), white),
        (GalleryPixelRect(x: 360, y: 690, width: 304, height: 2), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: duplicateWindows)) {
      XCTAssertEqual($0 as? PortableChartLocatorError, .ambiguousMultipleCharts(matchCount: 2))
    }

    // 10) Partial second window (one complete chart + one extra unmatched bar).
    let extraBar = try makeRasterImage(
      width: 700,
      height: 720,
      rects: [
        (GalleryPixelRect(x: 20, y: 16, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 20, y: 18, width: 304, height: 672), white),
        (GalleryPixelRect(x: 20, y: 690, width: 304, height: 2), marker),
        (GalleryPixelRect(x: 360, y: 16, width: 200, height: 2), marker),
      ]
    )
    XCTAssertThrowsError(try PortableChartLocator.locate(in: extraBar)) {
      XCTAssertEqual($0 as? PortableChartLocatorError, .unexpectedExtraMarkers(extraCount: 1))
    }

    // Inspect JSON report for failure explicitly encodes `null` fields and error detail.
    let failedReport = PortableChartLocator.inspect(in: duplicateWindows)
    XCTAssertFalse(failedReport.located)
    XCTAssertNil(failedReport.canvasRectPx)
    XCTAssertEqual(failedReport.error?.code, "ambiguous-multiple-charts")
    let failedJSON = try XCTUnwrap(String(data: try failedReport.jsonData(), encoding: .utf8))
    XCTAssertTrue(failedJSON.contains("\"canvasRectPx\" : null"))
    XCTAssertTrue(failedJSON.contains("\"ambiguous-multiple-charts\""))
    XCTAssertEqual(
      try JSONDecoder().decode(PortableChartLocateReport.self, from: Data(failedJSON.utf8)),
      failedReport)
  }

  // MARK: - Lossless PNG Export & No-Overwrite Guarantee

  func testLosslessPNGExportPreservesExactPixelsAndNeverOverwrites() throws {
    let canvasOriginX = 24
    let canvasOriginY = 30
    let screenshot = try makeRasterImage(
      width: 360,
      height: 740,
      rects: [
        (GalleryPixelRect(x: canvasOriginX, y: canvasOriginY - 2, width: 304, height: 2), marker),
        (GalleryPixelRect(x: canvasOriginX, y: canvasOriginY, width: 304, height: 672), white),
        (GalleryPixelRect(x: canvasOriginX, y: canvasOriginY + 672, width: 304, height: 2), marker),
        // Synthetic control content inside cells (row 0 col 0 & row 0 col 1).
        (GalleryPixelRect(x: canvasOriginX + 36, y: canvasOriginY + 24, width: 80, height: 36), blue),
        (GalleryPixelRect(x: canvasOriginX + 188, y: canvasOriginY + 24, width: 80, height: 36), green),
      ]
    )

    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("uiparity-locator-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let outURL = tempDir.appendingPathComponent("extracted.png")
    let location = try PortableChartLocator.extractCanvas(from: screenshot, to: outURL)
    XCTAssertEqual(
      location.canvasRectPx,
      GalleryPixelRect(x: canvasOriginX, y: canvasOriginY, width: 304, height: 672))

    // Reload written PNG from disk and assert bit-for-bit pixel identity with source screenshot crop.
    let reloaded = try loadPNG(at: outURL)
    XCTAssertEqual(reloaded.width, 304)
    XCTAssertEqual(reloaded.height, 672)
    let pixelDiff = try PixelMeasurements.difference(
      reference: screenshot,
      actual: reloaded,
      referenceRegion: location.canvasRectPx.cgRect
    )
    XCTAssertTrue(pixelDiff.isIdentical)
    XCTAssertEqual(pixelDiff.changedPixels, 0)
    XCTAssertEqual(pixelDiff.maximumChannelDelta, 0)

    // Feed extracted PNG directly into GalleryMeasurements.compare against an identical reference chart.
    let directChart = try makeRasterImage(
      width: 304,
      height: 672,
      background: white,
      rects: [
        (GalleryPixelRect(x: 36, y: 24, width: 80, height: 36), blue),
        (GalleryPixelRect(x: 188, y: 24, width: 80, height: 36), green),
      ]
    )
    let manifest = GalleryPageManifest(
      pageID: "desktop-buttons-light",
      templateID: "desktop-buttons",
      title: "Desktop Buttons",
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
      displayScale: 1,
      cells: [
        GalleryCellManifest(
          id: "c0", row: 0, column: 0, xPt: 0, yPt: 0, widthPt: 152, heightPt: 84,
          platform: "desktop", category: "buttons", controlKind: "button",
          style: "borderedProminent", variant: "borderedProminent", state: "enabled",
          title: "Blue", summary: "Blue control", controlSize: "regular"),
        GalleryCellManifest(
          id: "c1", row: 0, column: 1, xPt: 152, yPt: 0, widthPt: 152, heightPt: 84,
          platform: "desktop", category: "buttons", controlKind: "button",
          style: "borderedProminent", variant: "tinted.borderedProminent", state: "enabled",
          title: "Green", summary: "Green control", controlSize: "regular"),
      ]
    )
    let comparison = try GalleryMeasurements.compare(
      manifest: manifest, reference: directChart, target: reloaded)
    XCTAssertTrue(comparison.passed)
    XCTAssertEqual(comparison.pixelDifference?.isIdentical, true)

    // Refuses to overwrite existing file and leaves its exact bytes untouched.
    let originalBytes = try Data(contentsOf: outURL)
    XCTAssertThrowsError(try PortableChartLocator.extractCanvas(from: screenshot, to: outURL)) {
      XCTAssertEqual($0 as? PortableChartLocatorError, .outputFileAlreadyExists(outURL.path))
    }
    XCTAssertEqual(try Data(contentsOf: outURL), originalBytes)
  }

  // MARK: - Portability Hygiene

  func testPortableChartLocatorFilesContainNoConditionalCompilationDirectives() throws {
    let packageRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent() // UIParityTests
      .deletingLastPathComponent() // Tests
      .deletingLastPathComponent() // UIParity
    let relativeFiles = [
      "Sources/UIParity/PortableChartLocator.swift",
      "Sources/UIParityCLI/main.swift",
      "Tests/UIParityTests/PortableChartLocatorTests.swift",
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
