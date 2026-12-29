import CoreGraphics
import UIParity
import XCTest

final class ShapeMeasurementsTests: XCTestCase {
  private let region = CGRect(x: 1, y: 1, width: 18, height: 14)
  private let box = CGRect(x: 4, y: 3, width: 12, height: 10)

  // Pixel coordinates are intentionally not generated with a SwiftUI shape.
  private func image(_ sample: (Int, Int) -> [UInt8]) throws -> CGImage {
    let bytes = (0..<16).flatMap { y in (0..<20).flatMap { x in sample(x, y) } }
    return try XCTUnwrap(
      CGImage(
        width: 20, height: 16, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 80,
        space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData)), decode: nil,
        shouldInterpolate: false, intent: .defaultIntent))
  }

  private let black: [UInt8] = [0, 0, 0, 255]
  private let white: [UInt8] = [255, 255, 255, 255]

  func testColorAndFractionalCoverageAreIndependent() throws {
    let sample = try image { x, y in
      guard (3..<13).contains(y) else { return white }
      if x == 4 || x == 16 { return [153, 178, 230, 255] }
      return (5..<16).contains(x) ? [51, 102, 204, 255] : white
    }
    let result = try PixelMeasurements.shape(in: sample, region: region, kind: .rectangle)
    XCTAssertEqual(result.ink, .init(red: 51, green: 102, blue: 204))
    XCTAssertEqual(result.background, .init(red: 255, green: 255, blue: 255))
    XCTAssertEqual(result.bounds.minX, 4.5, accuracy: 0.01)
    XCTAssertEqual(result.bounds.width, 12, accuracy: 0.01)
    XCTAssertEqual(result.bounds.minY, 3)
    XCTAssertEqual(result.pixelBounds, CGRect(x: 4, y: 3, width: 13, height: 10))
    XCTAssertEqual(result.mixedPixelCount, 20)
    XCTAssertEqual(result.mixedHistogram.reduce(0, +), 20)
    XCTAssertEqual(result.coverageArea, 120, accuracy: 0.1)
    XCTAssertNil(result.innerBounds)
  }

  func testCornerAreaAndInsetsDoNotAssumeSymmetry() throws {
    let sample = try image { x, y in
      guard (4..<16).contains(x), (3..<13).contains(y) else { return white }
      if y == 3 && x < 6 || y == 4 && x == 4 || y == 12 && x == 15 { return white }
      return black
    }
    let result = try PixelMeasurements.shape(in: sample, region: region, kind: .roundedRectangle)
    XCTAssertEqual(result.bounds, box)
    let corners = try XCTUnwrap(result.corners)
    XCTAssertEqual(corners.topLeft.missingArea, 3)
    XCTAssertEqual(corners.topLeft.equivalentRadius, sqrt(3 / (1 - Double.pi / 4)), accuracy: 1e-9)
    XCTAssertEqual(corners.topLeft.rowInsets, [2, 1, 0, 0, 0])
    XCTAssertEqual(corners.bottomRight.rowInsets, [1, 0, 0, 0, 0])
    XCTAssertEqual(corners.topRight.missingArea, 0)
    XCTAssertEqual(corners.bottomLeft.missingArea, 0)
    XCTAssertEqual(result.coverageArea, 116)
  }

  func testCircleUsesInkBoundsInsteadOfViewSize() throws {
    let sample = try image { x, y in
      let dx = Double(x) + 0.5 - 10
      let dy = Double(y) + 0.5 - 8
      return dx * dx + dy * dy < 16 ? black : white
    }
    let result = try PixelMeasurements.shape(in: sample, region: region, kind: .circle)
    XCTAssertEqual(result.bounds, CGRect(x: 6, y: 4, width: 8, height: 8))
    XCTAssertEqual(result.meanRadius, 4)
    XCTAssertNil(result.corners)
  }

  func testStrokeInterceptsAndSubpixelBand() throws {
    let sample = try image { x, y in
      guard (4..<16).contains(x), (3..<13).contains(y) else { return white }
      if x == 4 || x == 15 || y == 3 || y == 12 { return black }
      if x == 5 || x == 14 || y == 4 || y == 11 { return [128, 128, 128, 255] }
      return white
    }
    let result = try PixelMeasurements.shape(in: sample, region: region, kind: .rectangle, paint: .stroke)
    let inner = try XCTUnwrap(result.innerBounds)
    XCTAssertEqual(result.bounds.minX, 4, accuracy: 1e-8)
    XCTAssertEqual(result.bounds.maxY, 13, accuracy: 1e-8)
    XCTAssertEqual(inner.minX - result.bounds.minX, 1.5, accuracy: 0.01)
    XCTAssertEqual(result.bounds.maxY - inner.maxY, 1.5, accuracy: 0.01)
    XCTAssertNil(result.corners)
    let thin = try image { x, y in
      guard (4..<16).contains(x), (3..<13).contains(y) else { return black }
      return x == 4 || x == 15 || y == 3 || y == 12 ? [128, 0, 0, 255] : black
    }
    let band = try PixelMeasurements.shape(
      in: thin, region: region, kind: .rectangle, paint: .stroke,
      strokeInk: .init(red: 255, green: 0, blue: 0))
    XCTAssertEqual(try XCTUnwrap(band.innerBounds).minX - band.bounds.minX, 128 / 255.0, accuracy: 1e-8)
    XCTAssertEqual(band.mixedPixelCount, 40)
  }

  func testRejectsClippedTransparentMissingAndWrongPaint() throws {
    let solid = try image { x, y in
      (4..<16).contains(x) && (3..<13).contains(y) ? black : white
    }
    for (sample, expected) in [
      (try image { _, _ in white }, PixelMeasurements.MeasurementError.insufficientShapeContrast),
      (try image { x, y in x < 15 && y > 2 && y < 13 ? black : white }, .unevenShapeBackground),
      (try image { x, y in
        if x == 2 && y == 3 { return [0, 0, 0, 0] }
        return (4..<16).contains(x) && (3..<13).contains(y) ? black : white
      }, .nonOpaqueShapeRegion),
    ] {
      XCTAssertThrowsError(try PixelMeasurements.shape(in: sample, region: region, kind: .rectangle)) {
        XCTAssertEqual($0 as? PixelMeasurements.MeasurementError, expected)
      }
    }
    XCTAssertThrowsError(try PixelMeasurements.shape(in: solid, region: region, kind: .circle, paint: .stroke))
    XCTAssertThrowsError(try PixelMeasurements.shape(in: solid, region: .zero, kind: .rectangle))
  }

  func testExactPixelComparisonUsesCropLocalBoundsAndRequiresEqualSizes() throws {
    let base = try image { _, _ in white }
    let other = try image { x, y in x == 5 && y == 6 ? [255, 155, 255, 255] : white }
    let diff = try PixelMeasurements.difference(
      reference: base, actual: other, referenceRegion: region, actualRegion: region)
    XCTAssertEqual(diff.changedPixels, 1)
    XCTAssertEqual(diff.maximumChannelDelta, 100)
    XCTAssertEqual(diff.meanMaximumChannelDelta, 100 / (18.0 * 14.0), accuracy: 1e-10)
    XCTAssertEqual(diff.changedBounds, CGRect(x: 4, y: 5, width: 1, height: 1))
    let identical = try PixelMeasurements.difference(reference: other, actual: other)
    XCTAssertTrue(identical.isIdentical)
    XCTAssertNil(identical.changedBounds)
    XCTAssertThrowsError(try PixelMeasurements.difference(reference: other, actual: base, actualRegion: box)) {
      XCTAssertEqual($0 as? ParityError, .imageSizeMismatch)
    }
  }

  func testShapeReportRoundTripAndCurveChangesAtEqualArea() throws {
    let a = try image { x, y in
      (4..<16).contains(x) && (3..<13).contains(y) && !(x < 6 && y == 3) ? black : white
    }
    let b = try image { x, y in
      (4..<16).contains(x) && (3..<13).contains(y) && !(x == 4 && y < 5) ? black : white
    }
    var original = try ParityReport(
      scene: "shape", scale: 1, canvasSize: CGSize(width: 20, height: 16), frames: ["sample": box])
    var actual = original
    try original.measureShape("sample", in: a, kind: .roundedRectangle, margin: 2)
    let decoded = try JSONDecoder().decode(ParityReport.self, from: original.jsonData())
    XCTAssertTrue(try ParityComparison(reference: decoded, actual: original).passed)
    XCTAssertEqual(
      try ParityComparison(reference: original, actual: actual).unverified.first?.reason,
      "actual.missingShape")
    try actual.measureShape("sample", in: b, kind: .roundedRectangle, margin: 2)
    let changes = try ParityComparison(reference: original, actual: actual)
    XCTAssertFalse(changes.passed)
    XCTAssertEqual(changes.differences.map(\.property), ["shape.topLeft.rowInsets[0]", "shape.topLeft.rowInsets[1]"])
    try actual.measureShape("sample", in: b, kind: .circle, margin: 2)
    XCTAssertEqual(
      try ParityComparison(reference: original, actual: actual).unverified.first?.reason,
      "shape.configurationMismatch")
    XCTAssertThrowsError(try actual.measureShape("sample", in: b, kind: .circle, margin: -1))
    XCTAssertThrowsError(try actual.measureShape("missing", in: b, kind: .circle))
  }

  func testDifferentScalesKeepGeometryAndFlagAntialiasing() throws {
    let im = try image { x, y in (4..<16).contains(x) && (3..<13).contains(y) ? black : white }
    let half = try XCTUnwrap(im.cropping(to: CGRect(x: 0, y: 0, width: 10, height: 8)))
    let canvas = CGSize(width: 10, height: 8)
    let frame = CGRect(x: 2, y: 2, width: 6, height: 4)
    var a = try ParityReport(scene: "shape", scale: 1, canvasSize: canvas, frames: ["box": frame])
    var b = try ParityReport(scene: "shape", scale: 2, canvasSize: canvas, frames: ["box": frame])
    let small = try image { x, y in (2..<8).contains(x) && (2..<6).contains(y) ? black : white }
    let crop = try XCTUnwrap(small.cropping(to: CGRect(origin: .zero, size: canvas)))
    try a.measureShape("box", in: crop, kind: .rectangle, margin: 2)
    XCTAssertThrowsError(try b.measureShape("box", in: half, kind: .rectangle, margin: 2))
    try b.measureShape("box", in: im, kind: .rectangle, margin: 2)
    let diff = try ParityComparison(reference: a, actual: b)
    XCTAssertEqual(diff.unverified.first?.reason, "shape.scaleMismatch")
    XCTAssertEqual(diff.differences.first { $0.property == "shape.bounds.height" }?.delta, 1)
    XCTAssertFalse(diff.passed)
  }
}
