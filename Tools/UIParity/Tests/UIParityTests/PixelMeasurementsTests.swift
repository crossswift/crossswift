import CoreGraphics
import UIParity
import XCTest

final class PixelMeasurementsTests: XCTestCase {
  // Construct pixels in top-down order independently of the SDK's bitmap context.
  private func image(
    width: Int = 6, height: Int = 5, profile: CFString = CGColorSpace.sRGB,
    pixel: (Int, Int) -> [UInt8]
  ) throws -> CGImage {
    var bytes = [UInt8]()
    for y in 0..<height {
      for x in 0..<width { bytes += pixel(x, y) }
    }
    let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
    let space = try XCTUnwrap(CGColorSpace(name: profile))
    return try XCTUnwrap(
      CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
  }

  func testColorConvertsDisplayP3ToSRGB() throws {
    let sample = try image(profile: CGColorSpace.displayP3) { _, _ in [204, 128, 102, 255] }
    let measured = try PixelMeasurements.color(
      in: sample, region: CGRect(x: 2, y: 1, width: 2, height: 2))
    let input = try XCTUnwrap(
      CGColor(
        colorSpace: XCTUnwrap(sample.colorSpace),
        components: [204.0 / 255, 128.0 / 255, 102.0 / 255, 1]))
    let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let expected = try XCTUnwrap(
      input.converted(to: srgb, intent: .defaultIntent, options: nil)?.components)
    XCTAssertEqual(measured.red, Double(expected[0] * 255), accuracy: 1)
    XCTAssertEqual(measured.green, Double(expected[1] * 255), accuracy: 1)
    XCTAssertEqual(measured.blue, Double(expected[2] * 255), accuracy: 1)
  }

  func testRegionUsesTopLeftPixelsAndChannelMedians() throws {
    let sample = try image { x, y in
      guard y == 1 && x > 0 && x < 5 else { return [0, 0, 0, 0] }
      return [[255, 2, 50, 255], [1, 8, 50, 255], [5, 3, 50, 255], [4, 6, 50, 255]][x - 1]
    }
    let color = try PixelMeasurements.color(
      in: sample, region: CGRect(x: 1, y: 1, width: 4, height: 1))
    XCTAssertEqual(color.red, 4.5)
    XCTAssertEqual(color.redRange, 1...255)
    XCTAssertEqual(color.green, 4.5)
    XCTAssertEqual(color.greenRange, 2...8)
    XCTAssertEqual(color.blue, 50)
    XCTAssertEqual(color.alpha, 255)
    XCTAssertEqual(
      try JSONDecoder().decode(PixelColor.self, from: JSONEncoder().encode(color)), color)
  }

  func testUnpremultipliesColorAndRejectsTransparentLineRegions() throws {
    let sample = try image { _, _ in [255, 0, 0, 64] }
    let region = CGRect(x: 5, y: 4, width: 1, height: 1)
    let color = try PixelMeasurements.color(in: sample, region: region)
    XCTAssertEqual(color.red, 255)
    XCTAssertEqual(color.alphaRange, 64...64)
    XCTAssertThrowsError(try PixelMeasurements.line(in: sample, region: region, axis: .horizontal))
    {
      XCTAssertEqual($0 as? PixelMeasurements.MeasurementError, .nonOpaqueLineRegion)
    }
  }

  func testLineDisplacementAndThicknessAreIndependent() throws {
    func horizontal(_ rows: Range<Int>) throws -> PixelLine {
      let sample = try image { _, y in rows.contains(y) ? [0, 0, 0, 255] : [255, 255, 255, 255] }
      return try PixelMeasurements.line(
        in: sample, region: CGRect(x: 2, y: 1, width: 3, height: 4), axis: .horizontal)
    }
    let first = try horizontal(2..<3)
    let shifted = try horizontal(3..<4)
    let thicker = try horizontal(2..<4)
    XCTAssertEqual(first.brightness, [1, 0, 1, 1])
    XCTAssertEqual(first.center, 2.5)
    XCTAssertEqual(shifted.center - first.center, 1)
    XCTAssertEqual(first.thickness, 1)
    XCTAssertEqual(shifted.thickness, first.thickness)
    XCTAssertEqual(thicker.thickness, 2)
    XCTAssertEqual(thicker.center, 3)
  }

  func testLightVerticalLineWithFractionalCoverage() throws {
    let sample = try image { x, _ in
      let gray: UInt8 = x == 3 ? 64 : (x == 4 ? 191 : 0)
      return [gray, gray, gray, 255]
    }
    let line = try PixelMeasurements.line(
      in: sample, region: CGRect(x: 2, y: 1, width: 4, height: 3), axis: .vertical,
      polarity: .lightOnDark)
    XCTAssertEqual(line.brightness, [0, 64.0 / 255, 191.0 / 255, 0])
    XCTAssertEqual(line.thickness, 1, accuracy: 1e-10)
    XCTAssertEqual(line.center, 3.5 + 191.0 / 255, accuracy: 1e-10)
    XCTAssertEqual(try JSONDecoder().decode(PixelLine.self, from: JSONEncoder().encode(line)), line)
  }

  func testEmptySignalAndInvalidRegionsAreErrors() throws {
    let sample = try image { _, _ in [255, 255, 255, 255] }
    let bounds = CGRect(x: 0, y: 0, width: 6, height: 5)
    XCTAssertThrowsError(try PixelMeasurements.line(in: sample, region: bounds, axis: .horizontal))
    {
      XCTAssertEqual($0 as? PixelMeasurements.MeasurementError, .noLineSignal)
    }
    for region in [
      CGRect.zero, .null, .infinite, CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1),
      CGRect(x: 0, y: -1, width: 2, height: 3), CGRect(x: 4, y: 1, width: 3, height: 1),
      CGRect(x: 1, y: 1, width: -1, height: 1), CGRect(x: 0.5, y: 1, width: 2, height: 3),
      CGRect(x: 0, y: 0, width: 1.1, height: 1),
    ] {
      XCTAssertThrowsError(try PixelMeasurements.color(in: sample, region: region)) {
        XCTAssertEqual($0 as? PixelMeasurements.MeasurementError, .invalidRegion)
      }
    }
  }
}
