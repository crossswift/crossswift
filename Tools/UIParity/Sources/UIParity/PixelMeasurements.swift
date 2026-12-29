import CoreGraphics

/// Per-channel median and extrema in 8-bit, unpremultiplied sRGB.
/// Fully transparent samples have zero RGB. Even sample counts may yield half steps.
public struct PixelColor: Codable, Equatable, Sendable {
  public let red, green, blue, alpha: Double
  public let redRange, greenRange, blueRange, alphaRange: ClosedRange<UInt8>
}

/// A profile across a single straight line that spans the sampled region.
public struct PixelLine: Codable, Equatable, Sendable {
  public let axis: PixelMeasurements.Axis
  public let polarity: PixelMeasurements.Polarity
  /// Mean encoded sRGB luma (0...1) per row or column in increasing coordinate order.
  public let brightness: [Double]
  /// Global y for a horizontal line, x for a vertical line. Pixel zero is centered at 0.5.
  public let center: Double
  /// Equivalent width in fully covered black or white pixels.
  public let thickness: Double
}

/// Measurements on an unscaled CGImage. Regions are integral physical pixels from its top left.
public enum PixelMeasurements {
  public enum Axis: String, Codable, Sendable {
    case horizontal, vertical
  }

  public enum Polarity: String, Codable, Sendable {
    case darkOnLight, lightOnDark
  }

  public enum MeasurementError: Error, Equatable, Sendable {
    case invalidRegion
    case imageConversionFailed
    case nonOpaqueLineRegion
    case noLineSignal
    case nonOpaqueShapeRegion
    case unevenShapeBackground
    case insufficientShapeContrast
    case invalidShapeProfile
  }

  /// Supply an interior region to omit text, shadows and antialiased edges.
  public static func color(in image: CGImage, region: CGRect) throws -> PixelColor {
    let bitmap = try rasterize(image, region: region)
    var red = Histogram()
    var green = Histogram()
    var blue = Histogram()
    var alpha = Histogram()
    try visit(bitmap) { _, _, rgba in
      let a = Int(rgba[3])
      func channel(_ i: Int) -> Int {
        a == 0 ? 0 : min(255, (Int(rgba[i]) * 255 + a / 2) / a)
      }
      red.add(channel(0))
      green.add(channel(1))
      blue.add(channel(2))
      alpha.add(a)
    }
    return PixelColor(
      red: red.median, green: green.median, blue: blue.median, alpha: alpha.median,
      redRange: red.range, greenRange: green.range, blueRange: blue.range, alphaRange: alpha.range)
  }

  /// Measure a black line on white, or the inverse, in a fully composited screenshot.
  /// Include the entire cross-section but exclude line ends and neighboring marks.
  public static func line(
    in image: CGImage, region: CGRect, axis: Axis, polarity: Polarity = .darkOnLight
  ) throws -> PixelLine {
    let bitmap = try rasterize(image, region: region)
    let horizontal = axis == .horizontal
    let samples = horizontal ? bitmap.width : bitmap.height
    var brightness = [Double](repeating: 0, count: horizontal ? bitmap.height : bitmap.width)
    try visit(bitmap) { x, y, rgba in
      guard rgba[3] == 255 else { throw MeasurementError.nonOpaqueLineRegion }
      // Sum integer Rec. 709 coefficients before normalizing so white is exactly 1.
      let luma = 2126 * Int(rgba[0]) + 7152 * Int(rgba[1]) + 722 * Int(rgba[2])
      brightness[horizontal ? y : x] += Double(luma)
    }
    var thickness = 0.0
    var moment = 0.0
    for i in brightness.indices {
      brightness[i] /= Double(samples) * 2_550_000
      let coverage = polarity == .darkOnLight ? 1 - brightness[i] : brightness[i]
      thickness += coverage
      moment += (Double(i) + 0.5) * coverage
    }
    guard thickness > 0 else { throw MeasurementError.noLineSignal }
    let origin = Double(horizontal ? region.origin.y : region.origin.x)
    return PixelLine(
      axis: axis, polarity: polarity, brightness: brightness,
      center: origin + moment / thickness, thickness: thickness)
  }

  static func rasterize(_ image: CGImage, region: CGRect) throws -> CGContext {
    let values = [region.origin.x, region.origin.y, region.size.width, region.size.height]
    guard values.allSatisfy({ $0.isFinite && $0 == $0.rounded() }),
      region.origin.x >= 0, region.origin.y >= 0, region.size.width > 0, region.size.height > 0,
      region.maxX <= CGFloat(image.width), region.maxY <= CGFloat(image.height)
    else { throw MeasurementError.invalidRegion }

    let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard !image.isMask, let crop = image.cropping(to: region),
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let bitmap = CGContext(
        data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: format)
    else { throw MeasurementError.imageConversionFailed }
    bitmap.setBlendMode(.copy)
    bitmap.interpolationQuality = .none
    bitmap.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
    return bitmap
  }

  static func visit(
    _ bitmap: CGContext, _ body: (Int, Int, UnsafePointer<UInt8>) throws -> Void
  ) throws {
    guard let data = bitmap.data else { throw MeasurementError.imageConversionFailed }
    try withExtendedLifetime(bitmap) {
      for y in 0..<bitmap.height {
        let row = data.advanced(by: y * bitmap.bytesPerRow).assumingMemoryBound(to: UInt8.self)
        for x in 0..<bitmap.width {
          try body(x, y, row.advanced(by: x * 4))
        }
      }
    }
  }

  private struct Histogram {
    private var bins = [Int](repeating: 0, count: 256)
    private var count = 0

    mutating func add(_ sample: Int) {
      bins[sample] += 1
      count += 1
    }

    private func value(at rank: Int) -> UInt8 {
      var remaining = rank
      for (value, frequency) in bins.enumerated() {
        if remaining < frequency { return UInt8(value) }
        remaining -= frequency
      }
      preconditionFailure("Sample rank outside histogram")
    }

    var median: Double {
      (Double(value(at: (count - 1) / 2)) + Double(value(at: count / 2))) / 2
    }

    var range: ClosedRange<UInt8> { value(at: 0)...value(at: count - 1) }
  }
}
