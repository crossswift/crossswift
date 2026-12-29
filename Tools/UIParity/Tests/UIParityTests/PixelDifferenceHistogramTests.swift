import CoreGraphics
import Foundation
import UIParity
import XCTest

final class PixelDifferenceHistogramTests: XCTestCase {
  private func image(
    width: Int, height: Int, pixel: (Int, Int) -> [UInt8]
  ) throws -> CGImage {
    var bytes = [UInt8]()
    bytes.reserveCapacity(width * height * 4)
    for y in 0..<height { for x in 0..<width { bytes += pixel(x, y) } }
    let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    return try XCTUnwrap(
      CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
  }

  private func pair(
    _ r: [UInt8], _ a: [UInt8], _ count: Int
  ) -> PixelDifferenceHistogram.ColorPair {
    .init(
      reference: .init(red: r[0], green: r[1], blue: r[2], alpha: r[3]),
      actual: .init(red: a[0], green: a[1], blue: a[2], alpha: a[3]), count: count)
  }

  func testIdenticalImagesHaveFullZeroBinAndEmptyPairs() throws {
    let a = try image(width: 3, height: 2) { x, y in [UInt8(x * 40), UInt8(y * 80), 100, 255] }
    let result = try PixelMeasurements.differenceHistogram(reference: a, actual: a)
    XCTAssertTrue(result.isIdentical)
    XCTAssertEqual(result.summary, try PixelMeasurements.difference(reference: a, actual: a))
    XCTAssertEqual(result.maxChannelDeltaCounts.count, 256)
    XCTAssertEqual(result.maxChannelDeltaCounts[0], 6)
    XCTAssertTrue(result.maxChannelDeltaCounts.dropFirst().allSatisfy { $0 == 0 })
    XCTAssertTrue(result.colorPairs.isEmpty)
    XCTAssertFalse(result.colorPairsTruncated)
    let roundTrip = try JSONDecoder().decode(
      PixelDifferenceHistogram.self, from: JSONEncoder().encode(result))
    XCTAssertEqual(roundTrip, result)
  }

  func testAlphaChangesPreservePremultipliedRGBAInPairs() throws {
    let ref = try image(width: 3, height: 1) { x, _ in [[0, 0, 0, 0], [0, 0, 0, 200], [64, 0, 0, 128]][x] }
    let act = try image(width: 3, height: 1) { x, _ in [[0, 0, 0, 100], [0, 0, 0, 100], [64, 0, 0, 255]][x] }
    let result = try PixelMeasurements.differenceHistogram(reference: ref, actual: act)
    XCTAssertEqual(result.changedPixels, 3)
    XCTAssertEqual(result.maxChannelDeltaCounts[0], 0)
    XCTAssertEqual(result.maxChannelDeltaCounts[100], 2)
    XCTAssertEqual(result.maxChannelDeltaCounts[127], 1)
    XCTAssertEqual(result.colorPairs, [
      pair([0, 0, 0, 0], [0, 0, 0, 100], 1),
      pair([0, 0, 0, 200], [0, 0, 0, 100], 1),
      pair([64, 0, 0, 128], [64, 0, 0, 255], 1),
    ])
  }

  func testSmallDifferencesHistogramAndDirectionalPairs() throws {
    let ref = try image(width: 4, height: 2) { x, y in
      (x == 2 && y == 0) ? [12, 20, 30, 255] : [10, 20, 30, 255]
    }
    let act = try image(width: 4, height: 2) { x, y in
      if y == 1 { return [10, 20, 30, 255] }
      return [[12, 20, 30, 255], [12, 20, 30, 255], [10, 20, 30, 255], [10, 20, 50, 255]][x]
    }
    let result = try PixelMeasurements.differenceHistogram(reference: ref, actual: act)
    XCTAssertEqual(result.summary, try PixelMeasurements.difference(reference: ref, actual: act))
    XCTAssertEqual(result.maxChannelDeltaCounts[0], 4)
    XCTAssertEqual(result.maxChannelDeltaCounts[2], 3)
    XCTAssertEqual(result.maxChannelDeltaCounts[20], 1)
    XCTAssertEqual(result.maxChannelDeltaCounts.reduce(0, +), 8)
    XCTAssertEqual(result.colorPairs, [
      pair([10, 20, 30, 255], [12, 20, 30, 255], 2),
      pair([10, 20, 30, 255], [10, 20, 50, 255], 1),
      pair([12, 20, 30, 255], [10, 20, 30, 255], 1),
    ])
  }

  func testTieBreakingAndTopEightCapAreDeterministic() throws {
    let ref = try image(width: 10, height: 1) { x, _ in
      x < 2 ? [1, 0, 0, 255] : [UInt8(12 - x), 0, 0, 255]
    }
    let act = try image(width: 10, height: 1) { x, _ in
      x == 0 ? [5, 0, 0, 255] : (x == 1 ? [2, 0, 0, 255] : [0, 0, 0, 255])
    }
    let result = try PixelMeasurements.differenceHistogram(reference: ref, actual: act)
    XCTAssertEqual(result.colorPairs.count, 8)
    XCTAssertFalse(result.colorPairsTruncated)
    let expected = [pair([1, 0, 0, 255], [2, 0, 0, 255], 1), pair([1, 0, 0, 255], [5, 0, 0, 255], 1)]
      + (UInt8(3)...8).map { pair([$0, 0, 0, 255], [0, 0, 0, 255], 1) }
    XCTAssertEqual(result.colorPairs, expected)
  }

  func testSizeMismatchThrowsAndExceedingUniquePairLimitTruncates() throws {
    let small = try image(width: 2, height: 2) { _, _ in [0, 0, 0, 255] }
    let wide = try image(width: 3, height: 2) { _, _ in [0, 0, 0, 255] }
    XCTAssertThrowsError(try PixelMeasurements.differenceHistogram(reference: small, actual: wide)) {
      XCTAssertEqual($0 as? ParityError, .imageSizeMismatch)
    }
    let ref = try image(width: 5, height: 1) { x, _ in [UInt8(x == 0 ? 1 : x), 0, 0, 255] }
    let act = try image(width: 5, height: 1) { _, _ in [0, 0, 0, 255] }
    let atLimit = try PixelMeasurements.differenceHistogram(
      reference: ref, actual: act, uniqueColorPairLimit: 4)
    XCTAssertFalse(atLimit.colorPairsTruncated)
    XCTAssertEqual(atLimit.colorPairs.count, 4)
    XCTAssertEqual(atLimit.colorPairs[0].count, 2)
    let overLimit = try PixelMeasurements.differenceHistogram(
      reference: ref, actual: act, uniqueColorPairLimit: 3)
    XCTAssertTrue(overLimit.colorPairsTruncated)
    XCTAssertEqual(overLimit.uniqueColorPairLimit, 3)
    XCTAssertTrue(overLimit.colorPairs.isEmpty)
    XCTAssertEqual(overLimit.summary, atLimit.summary)
    XCTAssertEqual(overLimit.maxChannelDeltaCounts, atLimit.maxChannelDeltaCounts)
  }
}
