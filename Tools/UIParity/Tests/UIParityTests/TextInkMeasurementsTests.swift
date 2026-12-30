import CoreGraphics
import Foundation
import UIParity
import XCTest

final class TextInkMeasurementsTests: XCTestCase {
  private let white: [UInt8] = [255, 255, 255, 255]
  private let black: [UInt8] = [0, 0, 0, 255]

  private func image(
    width: Int,
    height: Int,
    profile: CFString = CGColorSpace.sRGB,
    pixel: (Int, Int) -> [UInt8]
  ) throws -> CGImage {
    var bytes = [UInt8]()
    bytes.reserveCapacity(width * height * 4)
    for y in 0..<height {
      for x in 0..<width {
        bytes += pixel(x, y)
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
        intent: .defaultIntent))
  }

  private func invertRGB(_ rgba: [UInt8]) -> [UInt8] {
    [255 - rgba[0], 255 - rgba[1], 255 - rgba[2], rgba[3]]
  }

  func testLightAndDarkBackgroundAndPolarityInversion() throws {
    let region = CGRect(x: 1, y: 1, width: 8, height: 6)
    let lightPixel: (Int, Int) -> [UInt8] = { x, y in
      let lx = x - 1
      let ly = y - 1
      guard (0..<8).contains(lx), (0..<6).contains(ly) else {
        // Ink outside the sampled region must not affect region-local measurements.
        return [0, 0, 0, 255]
      }
      if ly == 1 && (lx == 2 || lx == 3) { return [0, 0, 0, 255] }
      if ly == 1 && lx == 4 { return [128, 128, 128, 255] }
      if ly == 2 && lx == 2 { return [255, 0, 0, 255] }
      return [255, 255, 255, 255]
    }
    let lightImage = try image(width: 10, height: 8, pixel: lightPixel)
    let darkImage = try image(width: 10, height: 8) { x, y in
      self.invertRGB(lightPixel(x, y))
    }

    let lightResult = try TextInkMeasurements.measure(
      in: lightImage, region: region, scale: 2.0, background: .light)
    let darkResult = try TextInkMeasurements.measure(
      in: darkImage, region: region, scale: 2.0, background: .dark)

    let expectedUnits: Double = 8_377_870
    let expectedAreaPixels = expectedUnits / 2_550_000
    let expectedCentroidX = 26_034_675 / expectedUnits
    let expectedCentroidY = 14_574_675 / expectedUnits

    for (result, expectedBackground) in [
      (lightResult, TextInkMeasurements.Background.light),
      (darkResult, TextInkMeasurements.Background.dark),
    ] {
      XCTAssertEqual(result.background, expectedBackground)
      XCTAssertEqual(result.scale, 2.0)
      XCTAssertEqual(result.inkThreshold, TextInkMeasurements.defaultInkThreshold)
      XCTAssertEqual(result.regionSizePixels, .init(width: 8, height: 6))
      XCTAssertEqual(result.regionSizePoints, .init(width: 4, height: 3))
      XCTAssertTrue(result.hasInk)
      XCTAssertEqual(
        result.boundingBoxPixels, TextInkMeasurement.Rect(x: 2, y: 1, width: 3, height: 2))
      XCTAssertEqual(
        result.boundingBoxPoints, TextInkMeasurement.Rect(x: 1, y: 0.5, width: 1.5, height: 1))
      XCTAssertEqual(
        result.boundingBoxCenterOffsetPixels, TextInkMeasurement.Offset(dx: -0.5, dy: -1.0))
      XCTAssertEqual(
        result.boundingBoxCenterOffsetPoints, TextInkMeasurement.Offset(dx: -0.25, dy: -0.5))

      let centroidPx = try XCTUnwrap(result.inkCentroidOffsetPixels)
      let centroidPt = try XCTUnwrap(result.inkCentroidOffsetPoints)
      XCTAssertEqual(centroidPx.dx, expectedCentroidX - 4.0, accuracy: 1e-12)
      XCTAssertEqual(centroidPx.dy, expectedCentroidY - 3.0, accuracy: 1e-12)
      XCTAssertEqual(centroidPt.dx, (expectedCentroidX - 4.0) / 2.0, accuracy: 1e-12)
      XCTAssertEqual(centroidPt.dy, (expectedCentroidY - 3.0) / 2.0, accuracy: 1e-12)

      XCTAssertEqual(result.edgeContact, .none)
      XCTAssertFalse(result.edgeContact.any)
      XCTAssertEqual(result.equivalentInkAreaPixels, expectedAreaPixels, accuracy: 1e-12)
      XCTAssertEqual(result.equivalentInkAreaPoints, expectedAreaPixels / 4.0, accuracy: 1e-12)
      XCTAssertEqual(result.regionCoverage, expectedAreaPixels / 48.0, accuracy: 1e-12)
      XCTAssertEqual(
        try XCTUnwrap(result.boundingBoxInkDensity), expectedAreaPixels / 6.0, accuracy: 1e-12)

      XCTAssertEqual(result.lineBands.count, 1)
      let band = result.lineBands[0]
      XCTAssertEqual(band.startYPixels, 1)
      XCTAssertEqual(band.endYPixels, 3)
      XCTAssertEqual(band.heightPixels, 2)
      XCTAssertEqual(band.startYPoints, 0.5)
      XCTAssertEqual(band.endYPoints, 1.5)
      XCTAssertEqual(band.heightPoints, 1.0)
      XCTAssertEqual(band.boundingBoxPixels, .init(x: 2, y: 1, width: 3, height: 2))
      XCTAssertEqual(band.boundingBoxPoints, .init(x: 1, y: 0.5, width: 1.5, height: 1))
      XCTAssertEqual(band.equivalentInkAreaPixels, expectedAreaPixels, accuracy: 1e-12)
      XCTAssertEqual(band.equivalentInkAreaPoints, expectedAreaPixels / 4.0, accuracy: 1e-12)
      XCTAssertEqual(band.bandCoverage, expectedAreaPixels / 16.0, accuracy: 1e-12)
    }

    // Exact polarity symmetry between inverted light and dark renderings.
    XCTAssertEqual(lightResult.boundingBoxPixels, darkResult.boundingBoxPixels)
    XCTAssertEqual(lightResult.equivalentInkAreaPixels, darkResult.equivalentInkAreaPixels)
    XCTAssertEqual(lightResult.inkCentroidOffsetPixels, darkResult.inkCentroidOffsetPixels)
    XCTAssertEqual(lightResult.boundingBoxInkDensity, darkResult.boundingBoxInkDensity)
    XCTAssertEqual(lightResult.lineBands, darkResult.lineBands)
  }

  func testEmptyRegionsAndSubThresholdBehavior() throws {
    let region = CGRect(x: 0, y: 0, width: 10, height: 8)
    let emptyLight = try image(width: 10, height: 8) { _, _ in self.white }
    let emptyDark = try image(width: 10, height: 8) { _, _ in self.black }

    for (sample, background) in [
      (emptyLight, TextInkMeasurements.Background.light),
      (emptyDark, TextInkMeasurements.Background.dark),
    ] {
      let result = try TextInkMeasurements.measure(
        in: sample, region: region, scale: 2.0, background: background)
      XCTAssertFalse(result.hasInk)
      XCTAssertNil(result.boundingBoxPixels)
      XCTAssertNil(result.boundingBoxPoints)
      XCTAssertNil(result.boundingBoxCenterOffsetPixels)
      XCTAssertNil(result.boundingBoxCenterOffsetPoints)
      XCTAssertNil(result.inkCentroidOffsetPixels)
      XCTAssertNil(result.inkCentroidOffsetPoints)
      XCTAssertEqual(result.edgeContact, .none)
      XCTAssertFalse(result.edgeContact.any)
      XCTAssertTrue(result.lineBands.isEmpty)
      XCTAssertEqual(result.equivalentInkAreaPixels, 0)
      XCTAssertEqual(result.equivalentInkAreaPoints, 0)
      XCTAssertEqual(result.regionCoverage, 0)
      XCTAssertNil(result.boundingBoxInkDensity)
    }

    // Faint sub-threshold ink contributes continuous coverage and centroid without triggering a box.
    let faintOnly = try image(width: 10, height: 8) { x, y in
      y == 3 && (x == 2 || x == 3) ? [250, 250, 250, 255] : self.white
    }
    let faintResult = try TextInkMeasurements.measure(
      in: faintOnly, region: region, scale: 2.0, background: .light)
    XCTAssertFalse(faintResult.hasInk)
    XCTAssertNil(faintResult.boundingBoxPixels)
    XCTAssertNil(faintResult.boundingBoxCenterOffsetPixels)
    XCTAssertNil(faintResult.boundingBoxInkDensity)
    XCTAssertEqual(faintResult.edgeContact, .none)
    XCTAssertTrue(faintResult.lineBands.isEmpty)
    XCTAssertEqual(faintResult.equivalentInkAreaPixels, 10.0 / 255.0, accuracy: 1e-12)
    XCTAssertEqual(faintResult.equivalentInkAreaPoints, (10.0 / 255.0) / 4.0, accuracy: 1e-12)
    XCTAssertEqual(faintResult.regionCoverage, (10.0 / 255.0) / 80.0, accuracy: 1e-12)
    let faintCentroidPx = try XCTUnwrap(faintResult.inkCentroidOffsetPixels)
    XCTAssertEqual(faintCentroidPx.dx, -2.0, accuracy: 1e-12)
    XCTAssertEqual(faintCentroidPx.dy, -0.5, accuracy: 1e-12)
    let faintCentroidPt = try XCTUnwrap(faintResult.inkCentroidOffsetPoints)
    XCTAssertEqual(faintCentroidPt.dx, -1.0, accuracy: 1e-12)
    XCTAssertEqual(faintCentroidPt.dy, -0.25, accuracy: 1e-12)

    // Sub-threshold fringe outside a solid 1x1 box keeps boundingBoxInkDensity within (0, 1].
    let solidWithFringe = try image(width: 6, height: 6) { x, y in
      if x == 3 && y == 3 { return self.black }
      if y == 3 && (x == 2 || x == 4) { return [250, 250, 250, 255] }
      return self.white
    }
    let fringeResult = try TextInkMeasurements.measure(
      in: solidWithFringe, region: CGRect(x: 0, y: 0, width: 6, height: 6), scale: 1.0,
      background: .light)
    XCTAssertEqual(
      fringeResult.boundingBoxPixels, TextInkMeasurement.Rect(x: 3, y: 3, width: 1, height: 1))
    XCTAssertEqual(fringeResult.equivalentInkAreaPixels, 1.0 + 10.0 / 255.0, accuracy: 1e-12)
    XCTAssertEqual(try XCTUnwrap(fringeResult.boundingBoxInkDensity), 1.0, accuracy: 1e-12)
  }

  func testInvalidNumbersThresholdsAndTransparencyErrors() throws {
    let validImage = try image(width: 6, height: 5) { x, y in
      x == 2 && y == 2 ? self.black : self.white
    }
    let region = CGRect(x: 0, y: 0, width: 6, height: 5)

    for badScale in [0.0, -0.0, -1.0, -2.5, Double.nan, Double.infinity, -Double.infinity] {
      XCTAssertThrowsError(
        try TextInkMeasurements.measure(
          in: validImage, region: region, scale: badScale, background: .light)
      ) { error in
        XCTAssertEqual(error as? TextInkMeasurements.MeasurementError, .invalidScale)
      }
    }

    for badThreshold in [0.0, -0.0, -0.1, 1.0001, 2.0, Double.nan, Double.infinity, -Double.infinity] {
      XCTAssertThrowsError(
        try TextInkMeasurements.measure(
          in: validImage, region: region, scale: 1.0, background: .light, inkThreshold: badThreshold)
      ) { error in
        XCTAssertEqual(error as? TextInkMeasurements.MeasurementError, .invalidInkThreshold)
      }
    }

    // Threshold == 1.0 is valid and matches only full-coverage solid ink.
    let mixedImage = try image(width: 6, height: 5) { x, y in
      if x == 2 && y == 2 { return self.black }
      if x == 3 && y == 2 { return [1, 1, 1, 255] }
      return self.white
    }
    let strictResult = try TextInkMeasurements.measure(
      in: mixedImage, region: region, scale: 1.0, background: .light, inkThreshold: 1.0)
    XCTAssertEqual(
      strictResult.boundingBoxPixels, TextInkMeasurement.Rect(x: 2, y: 2, width: 1, height: 1))
    XCTAssertEqual(strictResult.equivalentInkAreaPixels, 1.0 + 254.0 / 255.0, accuracy: 1e-12)

    // Non-opaque pixel inside sampled region fails; outside sampled region is ignored.
    let partialAlphaInside = try image(width: 6, height: 5) { x, y in
      x == 4 && y == 3 ? [255, 255, 255, 254] : self.white
    }
    XCTAssertThrowsError(
      try TextInkMeasurements.measure(
        in: partialAlphaInside, region: region, scale: 1.0, background: .light)
    ) { error in
      XCTAssertEqual(error as? TextInkMeasurements.MeasurementError, .nonOpaqueRegion)
    }

    let partialAlphaOutside = try image(width: 6, height: 5) { x, y in
      x == 0 && y == 0 ? [0, 0, 0, 0] : self.white
    }
    let opaqueSubregion = try TextInkMeasurements.measure(
      in: partialAlphaOutside, region: CGRect(x: 1, y: 1, width: 5, height: 4), scale: 1.0,
      background: .light)
    XCTAssertFalse(opaqueSubregion.hasInk)
  }

  func testInvalidRegionsAndEdgeContactBoundaries() throws {
    let blank = try image(width: 6, height: 5) { _, _ in self.white }
    for badRegion in [
      CGRect.zero,
      CGRect.null,
      CGRect.infinite,
      CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1),
      CGRect(x: 0, y: CGFloat.nan, width: 1, height: 1),
      CGRect(x: -1, y: 0, width: 2, height: 2),
      CGRect(x: 0, y: -1, width: 2, height: 2),
      CGRect(x: 4, y: 0, width: 3, height: 2),
      CGRect(x: 0, y: 3, width: 2, height: 3),
      CGRect(x: 1, y: 1, width: -1, height: 2),
      CGRect(x: 1, y: 1, width: 2, height: -1),
      CGRect(x: 0.5, y: 1, width: 2, height: 2),
      CGRect(x: 0, y: 0, width: 2.5, height: 2),
    ] {
      XCTAssertThrowsError(
        try TextInkMeasurements.measure(
          in: blank, region: badRegion, scale: 1.0, background: .light)
      ) { error in
        XCTAssertEqual(error as? TextInkMeasurements.MeasurementError, .invalidRegion)
      }
    }

    let region = CGRect(x: 1, y: 1, width: 6, height: 5)
    func contactForLocalPixel(_ lx: Int, _ ly: Int) throws -> TextInkMeasurement.EdgeContact {
      let sample = try image(width: 8, height: 7) { x, y in
        x == lx + 1 && y == ly + 1 ? self.black : self.white
      }
      return try TextInkMeasurements.measure(
        in: sample, region: region, scale: 1.0, background: .light
      ).edgeContact
    }

    // Inset by 1px on all sides does not trigger any edge contact.
    let insetImage = try image(width: 8, height: 7) { x, y in
      let lx = x - 1
      let ly = y - 1
      return (1..<5).contains(lx) && (1..<4).contains(ly) ? self.black : self.white
    }
    let insetContact = try TextInkMeasurements.measure(
      in: insetImage, region: region, scale: 1.0, background: .light
    ).edgeContact
    XCTAssertEqual(insetContact, .none)
    XCTAssertFalse(insetContact.any)

    XCTAssertEqual(
      try contactForLocalPixel(2, 0),
      .init(top: true, bottom: false, left: false, right: false))
    XCTAssertEqual(
      try contactForLocalPixel(2, 4),
      .init(top: false, bottom: true, left: false, right: false))
    XCTAssertEqual(
      try contactForLocalPixel(0, 2),
      .init(top: false, bottom: false, left: true, right: false))
    XCTAssertEqual(
      try contactForLocalPixel(5, 2),
      .init(top: false, bottom: false, left: false, right: true))

    // 1x1 region with ink touches all four edges simultaneously.
    let singlePixel = try image(width: 1, height: 1) { _, _ in self.black }
    let singleResult = try TextInkMeasurements.measure(
      in: singlePixel, region: CGRect(x: 0, y: 0, width: 1, height: 1), scale: 1.0,
      background: .light)
    XCTAssertEqual(
      singleResult.edgeContact, .init(top: true, bottom: true, left: true, right: true))
    XCTAssertTrue(singleResult.edgeContact.any)
  }

  func testSignedCenterOffsetsAndAsymmetricCentroid() throws {
    let region = CGRect(x: 0, y: 0, width: 10, height: 8)

    // Centered 2x2 ink block has exact zero offset.
    let centeredImage = try image(width: 10, height: 8) { x, y in
      (4..<6).contains(x) && (3..<5).contains(y) ? self.black : self.white
    }
    let centered = try TextInkMeasurements.measure(
      in: centeredImage, region: region, scale: 2.0, background: .light)
    XCTAssertEqual(
      centered.boundingBoxCenterOffsetPixels, TextInkMeasurement.Offset(dx: 0, dy: 0))
    XCTAssertEqual(
      centered.boundingBoxCenterOffsetPoints, TextInkMeasurement.Offset(dx: 0, dy: 0))
    XCTAssertEqual(centered.inkCentroidOffsetPixels, TextInkMeasurement.Offset(dx: 0, dy: 0))
    XCTAssertEqual(centered.inkCentroidOffsetPoints, TextInkMeasurement.Offset(dx: 0, dy: 0))

    // Single pixel in each quadrant verifies signed offset directions (+x right, +y down).
    let quadrants: [(Int, Int, Double, Double)] = [
      (1, 1, -3.5, -2.5),
      (8, 1, 3.5, -2.5),
      (1, 6, -3.5, 2.5),
      (8, 6, 3.5, 2.5),
    ]
    for (px, py, expectedDX, expectedDY) in quadrants {
      let sample = try image(width: 10, height: 8) { x, y in
        x == px && y == py ? self.black : self.white
      }
      let result = try TextInkMeasurements.measure(
        in: sample, region: region, scale: 2.0, background: .light)
      XCTAssertEqual(
        result.boundingBoxCenterOffsetPixels,
        TextInkMeasurement.Offset(dx: expectedDX, dy: expectedDY))
      XCTAssertEqual(
        result.boundingBoxCenterOffsetPoints,
        TextInkMeasurement.Offset(dx: expectedDX / 2.0, dy: expectedDY / 2.0))
      XCTAssertEqual(
        result.inkCentroidOffsetPixels,
        TextInkMeasurement.Offset(dx: expectedDX, dy: expectedDY))
      XCTAssertEqual(
        result.inkCentroidOffsetPoints,
        TextInkMeasurement.Offset(dx: expectedDX / 2.0, dy: expectedDY / 2.0))
    }

    // L-shape centered by bounding box has zero box offset but bottom-left centroid offset.
    let lShape = try image(width: 10, height: 8) { x, y in
      let vertical = x == 3 && (2..<6).contains(y)
      let horizontal = y == 5 && (3..<7).contains(x)
      return vertical || horizontal ? self.black : self.white
    }
    let lResult = try TextInkMeasurements.measure(
      in: lShape, region: region, scale: 2.0, background: .light)
    XCTAssertEqual(
      lResult.boundingBoxPixels, TextInkMeasurement.Rect(x: 3, y: 2, width: 4, height: 4))
    XCTAssertEqual(
      lResult.boundingBoxCenterOffsetPixels, TextInkMeasurement.Offset(dx: 0, dy: 0))
    let lCentroidPx = try XCTUnwrap(lResult.inkCentroidOffsetPixels)
    XCTAssertEqual(lCentroidPx.dx, -4.5 / 7.0, accuracy: 1e-12)
    XCTAssertEqual(lCentroidPx.dy, 4.5 / 7.0, accuracy: 1e-12)
    let lCentroidPt = try XCTUnwrap(lResult.inkCentroidOffsetPoints)
    XCTAssertEqual(lCentroidPt.dx, -4.5 / 14.0, accuracy: 1e-12)
    XCTAssertEqual(lCentroidPt.dy, 4.5 / 14.0, accuracy: 1e-12)
  }

  func testHorizontalRowProjectionLineBands() throws {
    let region = CGRect(x: 0, y: 0, width: 12, height: 12)

    // Single-line pattern.
    let singleLineImage = try image(width: 12, height: 12) { x, y in
      (2..<10).contains(x) && (4..<7).contains(y) ? self.black : self.white
    }
    let single = try TextInkMeasurements.measure(
      in: singleLineImage, region: region, scale: 2.0, background: .light)
    XCTAssertEqual(single.lineBands.count, 1)
    XCTAssertEqual(
      single.lineBands[0],
      .init(
        startYPixels: 4,
        endYPixels: 7,
        heightPixels: 3,
        startYPoints: 2.0,
        endYPoints: 3.5,
        heightPoints: 1.5,
        boundingBoxPixels: .init(x: 2, y: 4, width: 8, height: 3),
        boundingBoxPoints: .init(x: 1.0, y: 2.0, width: 4.0, height: 1.5),
        equivalentInkAreaPixels: 24.0,
        equivalentInkAreaPoints: 6.0,
        bandCoverage: 24.0 / 36.0))

    // Three-line pattern separated by blank rows with distinct horizontal spans.
    let multiLineImage = try image(width: 12, height: 12) { x, y in
      if (1..<3).contains(y) && (1..<9).contains(x) { return self.black }
      if (4..<6).contains(y) && (4..<8).contains(x) { return self.black }
      if (8..<11).contains(y) && (5..<11).contains(x) { return self.black }
      return self.white
    }
    let multi = try TextInkMeasurements.measure(
      in: multiLineImage, region: region, scale: 2.0, background: .light)
    XCTAssertEqual(
      multi.boundingBoxPixels, TextInkMeasurement.Rect(x: 1, y: 1, width: 10, height: 10))
    XCTAssertEqual(multi.equivalentInkAreaPixels, 42.0)
    XCTAssertEqual(try XCTUnwrap(multi.boundingBoxInkDensity), 0.42, accuracy: 1e-12)
    XCTAssertEqual(multi.lineBands.count, 3)

    XCTAssertEqual(multi.lineBands[0].startYPixels, 1)
    XCTAssertEqual(multi.lineBands[0].endYPixels, 3)
    XCTAssertEqual(multi.lineBands[0].heightPixels, 2)
    XCTAssertEqual(multi.lineBands[0].startYPoints, 0.5)
    XCTAssertEqual(multi.lineBands[0].endYPoints, 1.5)
    XCTAssertEqual(multi.lineBands[0].heightPoints, 1.0)
    XCTAssertEqual(multi.lineBands[0].boundingBoxPixels, .init(x: 1, y: 1, width: 8, height: 2))
    XCTAssertEqual(multi.lineBands[0].equivalentInkAreaPixels, 16.0)
    XCTAssertEqual(multi.lineBands[0].equivalentInkAreaPoints, 4.0)
    XCTAssertEqual(multi.lineBands[0].bandCoverage, 16.0 / 24.0, accuracy: 1e-12)

    XCTAssertEqual(multi.lineBands[1].startYPixels, 4)
    XCTAssertEqual(multi.lineBands[1].endYPixels, 6)
    XCTAssertEqual(multi.lineBands[1].heightPixels, 2)
    XCTAssertEqual(multi.lineBands[1].boundingBoxPixels, .init(x: 4, y: 4, width: 4, height: 2))
    XCTAssertEqual(multi.lineBands[1].equivalentInkAreaPixels, 8.0)
    XCTAssertEqual(multi.lineBands[1].equivalentInkAreaPoints, 2.0)
    XCTAssertEqual(multi.lineBands[1].bandCoverage, 8.0 / 24.0, accuracy: 1e-12)

    XCTAssertEqual(multi.lineBands[2].startYPixels, 8)
    XCTAssertEqual(multi.lineBands[2].endYPixels, 11)
    XCTAssertEqual(multi.lineBands[2].heightPixels, 3)
    XCTAssertEqual(multi.lineBands[2].startYPoints, 4.0)
    XCTAssertEqual(multi.lineBands[2].endYPoints, 5.5)
    XCTAssertEqual(multi.lineBands[2].heightPoints, 1.5)
    XCTAssertEqual(multi.lineBands[2].boundingBoxPixels, .init(x: 5, y: 8, width: 6, height: 3))
    XCTAssertEqual(multi.lineBands[2].equivalentInkAreaPixels, 18.0)
    XCTAssertEqual(multi.lineBands[2].equivalentInkAreaPoints, 4.5)
    XCTAssertEqual(multi.lineBands[2].bandCoverage, 18.0 / 36.0, accuracy: 1e-12)
  }

  func testNormalizedInkDensityIncreasesWithStrokeHeaviness() throws {
    let region = CGRect(x: 0, y: 0, width: 16, height: 16)

    let thinStroke = try image(width: 16, height: 16) { x, y in
      guard (3..<13).contains(x), (2..<14).contains(y) else { return self.white }
      let stem = x == 3 || x == 12
      let bar = y == 7
      return stem || bar ? self.black : self.white
    }
    let thickStroke = try image(width: 16, height: 16) { x, y in
      guard (3..<13).contains(x), (2..<14).contains(y) else { return self.white }
      let stem = (3..<6).contains(x) || (10..<13).contains(x)
      let bar = (7..<9).contains(y)
      return stem || bar ? self.black : self.white
    }

    let thin = try TextInkMeasurements.measure(
      in: thinStroke, region: region, scale: 2.0, background: .light)
    let thick = try TextInkMeasurements.measure(
      in: thickStroke, region: region, scale: 2.0, background: .light)

    XCTAssertEqual(
      thin.boundingBoxPixels, TextInkMeasurement.Rect(x: 3, y: 2, width: 10, height: 12))
    XCTAssertEqual(thick.boundingBoxPixels, thin.boundingBoxPixels)
    XCTAssertEqual(thick.boundingBoxPoints, thin.boundingBoxPoints)
    XCTAssertEqual(thin.equivalentInkAreaPixels, 32.0)
    XCTAssertEqual(thick.equivalentInkAreaPixels, 80.0)
    let thinDensity = try XCTUnwrap(thin.boundingBoxInkDensity)
    let thickDensity = try XCTUnwrap(thick.boundingBoxInkDensity)
    XCTAssertEqual(thinDensity, 32.0 / 120.0, accuracy: 1e-12)
    XCTAssertEqual(thickDensity, 80.0 / 120.0, accuracy: 1e-12)
    XCTAssertGreaterThan(thickDensity, thinDensity)
    XCTAssertGreaterThan(thick.regionCoverage, thin.regionCoverage)
  }

  func testCrossScaleEquivalence1x2x3x() throws {
    let baseWidth = 14
    let baseHeight = 12
    let padding = 2

    func baseLightPixel(_ lx: Int, _ ly: Int) -> [UInt8] {
      if (ly == 2 || ly == 4) && (0..<8).contains(lx) { return black }
      if ly == 3 && (lx == 0 || lx == 7) { return [102, 102, 102, 255] }
      if (7..<9).contains(ly) && (3..<11).contains(lx) { return black }
      if ly == 9 && (3..<11).contains(lx) { return [153, 153, 153, 255] }
      return white
    }

    func measureScaled(
      scale factor: Int, background: TextInkMeasurements.Background
    ) throws -> TextInkMeasurement {
      let totalWidth = (baseWidth + padding * 2) * factor
      let totalHeight = (baseHeight + padding * 2) * factor
      let region = CGRect(
        x: padding * factor,
        y: padding * factor,
        width: baseWidth * factor,
        height: baseHeight * factor)
      let sample = try image(width: totalWidth, height: totalHeight) { x, y in
        let lx = x / factor - padding
        let ly = y / factor - padding
        let px: [UInt8]
        if (0..<baseWidth).contains(lx) && (0..<baseHeight).contains(ly) {
          px = baseLightPixel(lx, ly)
        } else {
          px = self.white
        }
        return background == .light ? px : self.invertRGB(px)
      }
      return try TextInkMeasurements.measure(
        in: sample, region: region, scale: Double(factor), background: background)
    }

    for background in [TextInkMeasurements.Background.light, .dark] {
      let m1 = try measureScaled(scale: 1, background: background)
      let m2 = try measureScaled(scale: 2, background: background)
      let m3 = try measureScaled(scale: 3, background: background)

      XCTAssertEqual(
        m1.boundingBoxPoints, TextInkMeasurement.Rect(x: 0, y: 2, width: 11, height: 8))
      XCTAssertEqual(m1.edgeContact, .init(top: false, bottom: false, left: true, right: false))
      XCTAssertEqual(m1.equivalentInkAreaPoints, 36.4, accuracy: 1e-12)
      XCTAssertEqual(m1.regionCoverage, 36.4 / 168.0, accuracy: 1e-12)
      XCTAssertEqual(try XCTUnwrap(m1.boundingBoxInkDensity), 36.4 / 88.0, accuracy: 1e-12)
      XCTAssertEqual(m1.lineBands.count, 2)

      for (scaled, factor) in [(m2, 2.0), (m3, 3.0)] {
        XCTAssertEqual(scaled.regionSizePoints, m1.regionSizePoints)
        XCTAssertEqual(scaled.boundingBoxPoints, m1.boundingBoxPoints)
        XCTAssertEqual(scaled.edgeContact, m1.edgeContact)

        let box1 = try XCTUnwrap(m1.boundingBoxPixels)
        let boxS = try XCTUnwrap(scaled.boundingBoxPixels)
        XCTAssertEqual(boxS.x, box1.x * factor, accuracy: 1e-12)
        XCTAssertEqual(boxS.y, box1.y * factor, accuracy: 1e-12)
        XCTAssertEqual(boxS.width, box1.width * factor, accuracy: 1e-12)
        XCTAssertEqual(boxS.height, box1.height * factor, accuracy: 1e-12)

        let boxOffset1 = try XCTUnwrap(m1.boundingBoxCenterOffsetPoints)
        let boxOffsetS = try XCTUnwrap(scaled.boundingBoxCenterOffsetPoints)
        XCTAssertEqual(boxOffsetS.dx, boxOffset1.dx, accuracy: 1e-12)
        XCTAssertEqual(boxOffsetS.dy, boxOffset1.dy, accuracy: 1e-12)

        let centroid1 = try XCTUnwrap(m1.inkCentroidOffsetPoints)
        let centroidS = try XCTUnwrap(scaled.inkCentroidOffsetPoints)
        XCTAssertEqual(centroidS.dx, centroid1.dx, accuracy: 1e-12)
        XCTAssertEqual(centroidS.dy, centroid1.dy, accuracy: 1e-12)

        XCTAssertEqual(
          scaled.equivalentInkAreaPixels, m1.equivalentInkAreaPixels * factor * factor,
          accuracy: 1e-10)
        XCTAssertEqual(scaled.equivalentInkAreaPoints, m1.equivalentInkAreaPoints, accuracy: 1e-12)
        XCTAssertEqual(scaled.regionCoverage, m1.regionCoverage, accuracy: 1e-12)
        XCTAssertEqual(
          try XCTUnwrap(scaled.boundingBoxInkDensity),
          try XCTUnwrap(m1.boundingBoxInkDensity),
          accuracy: 1e-12)

        XCTAssertEqual(scaled.lineBands.count, m1.lineBands.count)
        for (band1, bandS) in zip(m1.lineBands, scaled.lineBands) {
          XCTAssertEqual(bandS.startYPoints, band1.startYPoints, accuracy: 1e-12)
          XCTAssertEqual(bandS.endYPoints, band1.endYPoints, accuracy: 1e-12)
          XCTAssertEqual(bandS.heightPoints, band1.heightPoints, accuracy: 1e-12)
          XCTAssertEqual(bandS.boundingBoxPoints, band1.boundingBoxPoints)
          XCTAssertEqual(
            bandS.equivalentInkAreaPoints, band1.equivalentInkAreaPoints, accuracy: 1e-12)
          XCTAssertEqual(bandS.bandCoverage, band1.bandCoverage, accuracy: 1e-12)
        }
      }
    }
  }

  func testCodableJSONRoundTrip() throws {
    let region = CGRect(x: 0, y: 0, width: 10, height: 10)
    let populatedImage = try image(width: 10, height: 10) { x, y in
      if y == 2 && (2..<8).contains(x) { return self.black }
      if y == 6 && (3..<7).contains(x) { return [128, 128, 128, 255] }
      return self.white
    }
    let emptyImage = try image(width: 10, height: 10) { _, _ in self.black }

    let populated = try TextInkMeasurements.measure(
      in: populatedImage, region: region, scale: 2.0, background: .light)
    let empty = try TextInkMeasurements.measure(
      in: emptyImage, region: region, scale: 3.0, background: .dark)

    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    let decodedPopulated = try decoder.decode(
      TextInkMeasurement.self, from: encoder.encode(populated))
    XCTAssertEqual(decodedPopulated, populated)

    let decodedEmpty = try decoder.decode(TextInkMeasurement.self, from: encoder.encode(empty))
    XCTAssertEqual(decodedEmpty, empty)
  }
}
