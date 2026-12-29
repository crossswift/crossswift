import CoreGraphics

/// Strict pixel comparison with a 256-bin max RGBA delta histogram and top directional RGBA pairs.
public struct PixelDifferenceHistogram: Codable, Equatable, Sendable {
  public static let maxColorPairs = 8
  public static let defaultUniqueColorPairLimit = 65_536

  /// Premultiplied 8-bit sRGB RGBA sample.
  public struct RGBA: Codable, Equatable, Hashable, Comparable, Sendable {
    public let red, green, blue, alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
      self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
      (lhs.red, lhs.green, lhs.blue, lhs.alpha) < (rhs.red, rhs.green, rhs.blue, rhs.alpha)
    }

    fileprivate init(packed: UInt32) {
      self.init(
        red: UInt8((packed >> 24) & 0xFF), green: UInt8((packed >> 16) & 0xFF),
        blue: UInt8((packed >> 8) & 0xFF), alpha: UInt8(packed & 0xFF))
    }
  }

  /// Directional premultiplied 8-bit sRGB color transition from reference to actual.
  public struct ColorPair: Codable, Equatable, Sendable {
    public let reference, actual: RGBA
    public let count: Int

    public init(reference: RGBA, actual: RGBA, count: Int) {
      self.reference = reference; self.actual = actual; self.count = count
    }
  }

  public let summary: PixelDifference
  /// 256-bin histogram of per-pixel max absolute RGBA channel deltas (index 0...255, including 0).
  public let maxChannelDeltaCounts: [Int]
  /// Up to 8 most frequent directional changed RGBA pairs (count desc, RGBA asc); empty if truncated.
  public let colorPairs: [ColorPair]
  /// True when distinct changed RGBA pairs exceeded `uniqueColorPairLimit` and ranking was dropped.
  public let colorPairsTruncated: Bool
  public let uniqueColorPairLimit: Int

  public var isIdentical: Bool { summary.isIdentical }
  public var changedPixels: Int { summary.changedPixels }
}

extension PixelMeasurements {
  /// Single-pass strict comparison plus max RGBA delta histogram and top directional RGBA pairs.
  public static func differenceHistogram(
    reference: CGImage, actual: CGImage,
    referenceRegion: CGRect? = nil, actualRegion: CGRect? = nil,
    uniqueColorPairLimit: Int = PixelDifferenceHistogram.defaultUniqueColorPairLimit
  ) throws -> PixelDifferenceHistogram {
    let a = referenceRegion ?? CGRect(x: 0, y: 0, width: reference.width, height: reference.height)
    let b = actualRegion ?? CGRect(x: 0, y: 0, width: actual.width, height: actual.height)
    guard a.size == b.size else { throw ParityError.imageSizeMismatch }
    let left = try rasterize(reference, region: a)
    let right = try rasterize(actual, region: b)
    guard let data = right.data else { throw MeasurementError.imageConversionFailed }

    let pairLimit = max(0, uniqueColorPairLimit)
    var count = 0, peak = 0, sum = 0
    var minX = left.width, minY = left.height, maxX = 0, maxY = 0
    var histogram = [Int](repeating: 0, count: 256)
    var pairs: [UInt64: Int] = [:]
    var truncated = false
    try withExtendedLifetime(right) {
      try visit(left) { x, y, p in
        let q = data.advanced(by: y * right.bytesPerRow + 4 * x).assumingMemoryBound(to: UInt8.self)
        let delta = max(
          abs(Int(p[0]) - Int(q[0])), abs(Int(p[1]) - Int(q[1])),
          abs(Int(p[2]) - Int(q[2])), abs(Int(p[3]) - Int(q[3])))
        histogram[delta] += 1
        if delta == 0 { return }
        count += 1; sum += delta; peak = max(peak, delta)
        minX = min(x, minX); minY = min(y, minY)
        maxX = max(x + 1, maxX); maxY = max(y + 1, maxY)
        if truncated { return }
        let ref = (UInt64(p[0]) << 24) | (UInt64(p[1]) << 16) | (UInt64(p[2]) << 8) | UInt64(p[3])
        let act = (UInt64(q[0]) << 24) | (UInt64(q[1]) << 16) | (UInt64(q[2]) << 8) | UInt64(q[3])
        let key = (ref << 32) | act
        if let index = pairs.index(forKey: key) {
          pairs.values[index] += 1
        } else if pairs.count < pairLimit {
          pairs[key] = 1
        } else {
          truncated = true
          pairs.removeAll(keepingCapacity: false)
        }
      }
    }

    var top: [(key: UInt64, count: Int)] = []
    if !truncated {
      let limit = PixelDifferenceHistogram.maxColorPairs
      top.reserveCapacity(limit)
      for (key, pairCount) in pairs {
        if top.count == limit, let last = top.last,
          pairCount < last.count || (pairCount == last.count && key > last.key) { continue }
        let idx = top.firstIndex {
          pairCount > $0.count || (pairCount == $0.count && key < $0.key)
        } ?? top.endIndex
        top.insert((key: key, count: pairCount), at: idx)
        if top.count > limit { top.removeLast() }
      }
    }
    let colorPairs = top.map {
      PixelDifferenceHistogram.ColorPair(
        reference: .init(packed: UInt32(truncatingIfNeeded: $0.key >> 32)),
        actual: .init(packed: UInt32(truncatingIfNeeded: $0.key)), count: $0.count)
    }
    let summary = PixelDifference(
      width: left.width, height: left.height, changedPixels: count, maximumChannelDelta: peak,
      meanMaximumChannelDelta: Double(sum) / Double(left.width * left.height),
      changedBounds: count == 0
        ? nil : CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
    return PixelDifferenceHistogram(
      summary: summary, maxChannelDeltaCounts: histogram, colorPairs: colorPairs,
      colorPairsTruncated: truncated, uniqueColorPairLimit: pairLimit)
  }
}
