import CoreGraphics

/// Strict comparison of two equal-size pixel regions in premultiplied 8-bit sRGB.
public struct PixelDifference: Codable, Equatable, Sendable {
  public let width, height: Int
  public let changedPixels: Int
  public let maximumChannelDelta: Int
  /// Mean of per-pixel maximum absolute RGBA channel deltas, including unchanged pixels.
  public let meanMaximumChannelDelta: Double
  /// Integral bounding rectangle of changes relative to the compared regions.
  public let changedBounds: CGRect?

  public var isIdentical: Bool { changedPixels == 0 }
}

extension PixelMeasurements {
  /// Compare whole images or corresponding crops without resampling, aligning or blurring.
  public static func difference(
    reference: CGImage, actual: CGImage, referenceRegion: CGRect? = nil, actualRegion: CGRect? = nil
  ) throws -> PixelDifference {
    let a = referenceRegion ?? CGRect(x: 0, y: 0, width: reference.width, height: reference.height)
    let b = actualRegion ?? CGRect(x: 0, y: 0, width: actual.width, height: actual.height)
    guard a.size == b.size else { throw ParityError.imageSizeMismatch }
    let left = try rasterize(reference, region: a)
    let right = try rasterize(actual, region: b)
    guard let data = right.data else { throw MeasurementError.imageConversionFailed }
    var count = 0, peak = 0, sum = 0
    var minX = left.width, minY = left.height, maxX = 0, maxY = 0
    try withExtendedLifetime(right) {
      try visit(left) { x, y, p in
        let q = data.advanced(by: y * right.bytesPerRow + 4 * x).assumingMemoryBound(to: UInt8.self)
        let delta = max(
          abs(Int(p[0]) - Int(q[0])), abs(Int(p[1]) - Int(q[1])),
          abs(Int(p[2]) - Int(q[2])), abs(Int(p[3]) - Int(q[3])))
        if delta == 0 { return }
        count += 1
        sum += delta
        peak = max(peak, delta)
        minX = min(x, minX)
        minY = min(y, minY)
        maxX = max(x + 1, maxX)
        maxY = max(y + 1, maxY)
      }
    }
    return PixelDifference(
      width: left.width, height: left.height, changedPixels: count, maximumChannelDelta: peak,
      meanMaximumChannelDelta: Double(sum) / Double(left.width * left.height),
      changedBounds: count == 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
  }
}
