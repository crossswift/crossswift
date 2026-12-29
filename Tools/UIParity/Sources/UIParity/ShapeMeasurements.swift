import CoreGraphics
import Foundation

/// Measurements of one axis-aligned, isolated shape on an opaque, flat background.
/// All coordinates and lengths use the original image's top-left pixel space.
public struct PixelShape: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable { case rectangle, roundedRectangle, circle }
  public enum Paint: String, Codable, Sendable { case fill, stroke }

  public struct RGB: Codable, Equatable, Sendable {
    public let red, green, blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
      self.red = red
      self.green = green
      self.blue = blue
    }

    public static let black = RGB(red: 0, green: 0, blue: 0)
  }

  public struct Corner: Codable, Equatable, Sendable {
    /// Signed area missing from the corresponding quadrant of the axial bounds, in px².
    public let missingArea: Double
    /// Radius of a quarter circle with the same missing area, not a path parameter.
    public let equivalentRadius: Double
    /// Horizontal inset along successive pixel rows, starting at the outermost row.
    public let rowInsets: [Double]
  }

  public struct Corners: Codable, Equatable, Sendable {
    public let topLeft, topRight, bottomLeft, bottomRight: Corner
  }

  public struct StrokeWidths: Equatable, Sendable {
    public let left, top, right, bottom: Double
  }

  public let kind: Kind
  public let paint: Paint
  public let background: RGB
  /// Measured center color for a fill, supplied full-coverage calibration for a stroke.
  public let ink: RGB
  /// Union of pixels with nonzero effective coverage. Includes the AA fringe.
  public let pixelBounds: CGRect
  /// Outer intercepts on the horizontal and vertical center lines, in px.
  public let bounds: CGRect
  /// For strokes only. Subtract from the outer intercepts to recover each edge width.
  public let innerBounds: CGRect?
  /// For filled rectangles and rounded rectangles. No circular-arc assumption in rowInsets.
  public let corners: Corners?
  /// Sum of effective 8-bit sRGB coverages, in px².
  public let coverageArea: Double
  public let mixedPixelCount: Int
  /// Eight equal bins for effective coverages 1...254. Excludes endpoints.
  public let mixedHistogram: [Int]

  /// Inspect width and height independently before interpreting this as a circular radius.
  public var meanRadius: Double? {
    kind == .circle ? (bounds.width + bounds.height) / 4 : nil
  }

  public var strokeWidths: StrokeWidths? {
    guard let innerBounds else { return nil }
    return StrokeWidths(
      left: innerBounds.minX - bounds.minX, top: innerBounds.minY - bounds.minY,
      right: bounds.maxX - innerBounds.maxX, bottom: bounds.maxY - innerBounds.maxY)
  }

  func isValid(in region: CGRect) -> Bool {
    let count = Double(mixedPixelCount)
    let capacity = pixelBounds.width * pixelBounds.height
    guard background != ink, !pixelBounds.isEmpty, pixelBounds == pixelBounds.integral,
      region.insetBy(dx: 1, dy: 1).contains(pixelBounds), !bounds.isEmpty, region.contains(bounds),
      (paint == .stroke) == (innerBounds != nil),
      (paint == .fill && kind != .circle) == (corners != nil),
      coverageArea > 0, coverageArea <= capacity,
      mixedHistogram.count == 8, mixedHistogram.allSatisfy({ $0 >= 0 }),
      mixedHistogram.reduce(0.0, { $0 + Double($1) }) == count, count <= capacity
    else { return false }
    if let innerBounds {
      guard !innerBounds.isEmpty, innerBounds.minX > bounds.minX, innerBounds.maxX < bounds.maxX,
        innerBounds.minY > bounds.minY, innerBounds.maxY < bounds.maxY
      else { return false }
    }
    if let corners {
      for corner in [corners.topLeft, corners.topRight, corners.bottomLeft, corners.bottomRight] {
        guard corner.missingArea.isFinite, corner.equivalentRadius.isFinite,
          corner.equivalentRadius >= 0, !corner.rowInsets.isEmpty,
          Double(corner.rowInsets.count) <= region.height,
          corner.rowInsets.allSatisfy({ (0...bounds.width).contains($0) })
        else { return false }
      }
    }
    return true
  }
}

extension PixelMeasurements {
  /// The sampling region needs a one-pixel background margin on all four sides.
  /// Its center must be in the solid fill or in the empty interior of a closed stroke.
  /// For strokes use the composited color of a separately measured full-coverage swatch.
  public static func shape(
    in image: CGImage, region: CGRect, kind: PixelShape.Kind,
    paint: PixelShape.Paint = .fill, strokeInk: PixelShape.RGB = .black
  ) throws -> PixelShape {
    let bitmap = try rasterize(image, region: region)
    let w = bitmap.width
    let h = bitmap.height
    guard w >= 5, h >= 5, let data = bitmap.data else { throw MeasurementError.invalidRegion }
    let cx = w / 2
    let cy = h / 2
    func rgb(_ p: UnsafePointer<UInt8>) -> PixelShape.RGB {
      .init(red: p[0], green: p[1], blue: p[2])
    }
    let bg = rgb(data.assumingMemoryBound(to: UInt8.self))
    let center = rgb(data.advanced(by: cy * bitmap.bytesPerRow + cx * 4).assumingMemoryBound(to: UInt8.self))
    let ink = paint == .fill ? center : strokeInk
    let dr = Int(ink.red) - Int(bg.red)
    let dg = Int(ink.green) - Int(bg.green)
    let db = Int(ink.blue) - Int(bg.blue)
    let norm = dr * dr + dg * dg + db * db
    guard max(abs(dr), abs(dg), abs(db)) >= 8 else {
      throw MeasurementError.insufficientShapeContrast
    }
    if paint == .stroke && center != bg { throw MeasurementError.invalidShapeProfile }

    // Aggregate by half-row for the corner curves. The center column is needed for
    // vertical intercepts. No second image or floating-point coverage bitmap is needed.
    var rows = [[Int]](repeating: [Int](repeating: 0, count: h), count: 2)
    var horizontal = [Int](repeating: 0, count: w)
    var vertical = [Int](repeating: 0, count: h)
    var histogram = [Int](repeating: 0, count: 8)
    var minX = w, minY = h, maxX = 0, maxY = 0
    var total = 0
    try visit(bitmap) { x, y, p in
      guard p[3] == 255 else { throw MeasurementError.nonOpaqueShapeRegion }
      if x == 0 || x == w - 1 || y == 0 || y == h - 1 {
        guard rgb(p) == bg else { throw MeasurementError.unevenShapeBackground }
      }
      if rgb(p) == bg { return }
      let dot = (Int(p[0]) - Int(bg.red)) * dr + (Int(p[1]) - Int(bg.green)) * dg
        + (Int(p[2]) - Int(bg.blue)) * db
      let value = min(255, max(0, (255 * dot + norm / 2) / norm))
      guard value > 0 else { return }
      minX = min(minX, x)
      minY = min(minY, y)
      maxX = max(maxX, x + 1)
      maxY = max(maxY, y + 1)
      total += value
      if value < 255 { histogram[value / 32] += 1 }
      rows[x < cx ? 0 : 1][y] += value
      if x == cx { vertical[y] = value }
      if y == cy { horizontal[x] = value }
    }

    // On a fill the integrated signal is the distance from the split to the edge.
    // On a band its integral is thickness. When the run spans multiple pixels
    // reconstruct the partial end pixels from their lengths, not their centers.
    func edge(_ profile: [Int], leading: Bool) throws -> (outer: Double, inner: Double) {
      let split = profile.count / 2
      let range = leading ? 0..<split : split..<profile.count
      var sum = 0
      var first = profile.count
      var last = -1
      var ended = false
      for i in range {
        let v = profile[i]
        if v == 0 {
          if sum > 0 { ended = true }
        } else {
          guard !ended else { throw MeasurementError.invalidShapeProfile }
          sum += v
          first = min(first, i)
          last = i
        }
      }
      guard sum > 0 else { throw MeasurementError.invalidShapeProfile }
      let distance = Double(sum) / 255 * (leading ? -1 : 1)
      if paint == .fill { return (Double(split) + distance, Double(split)) }
      // With just one partially covered pixel the subpixel location is ambiguous.
      // Center it within that pixel and keep the measured width.
      let center = first == last
        ? Double(first) + 0.5
        : (Double(first + 1 + last) + Double(profile[last] - profile[first]) / 255) / 2
      return (center + distance / 2, center - distance / 2)
    }

    let left = try edge(horizontal, leading: true)
    let right = try edge(horizontal, leading: false)
    let top = try edge(vertical, leading: true)
    let bottom = try edge(vertical, leading: false)
    func box(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double) -> CGRect {
      CGRect(x: region.minX + x, y: region.minY + y, width: x2 - x, height: y2 - y)
    }
    let bounds = box(left.outer, top.outer, right.outer, bottom.outer)
    let inner = paint == .stroke ? box(left.inner, top.inner, right.inner, bottom.inner) : nil
    if let inner, inner.isEmpty { throw MeasurementError.invalidShapeProfile }

    func corner(_ side: Int, topSide: Bool) -> PixelShape.Corner {
      let span = side == 0 ? Double(cx) - left.outer : right.outer - Double(cx)
      let depth = topSide ? Double(cy) - top.outer : bottom.outer - Double(cy)
      let range = topSide ? 0..<cy : cy..<h
      let area = Double(rows[side][range].reduce(0, +)) / 255
      let missing = span * depth - area
      var insets: [Double] = []
      for i in range {
        let y = topSide ? i : h - 1 - (i - cy)
        let overlap = min(Double(y + 1), bottom.outer) - max(Double(y), top.outer)
        if overlap > 0 {
          insets.append(max(0, span - Double(rows[side][y]) / (255 * overlap)))
        }
      }
      return .init(
        missingArea: missing, equivalentRadius: sqrt(max(0, missing) / (1 - Double.pi / 4)),
        rowInsets: insets)
    }

    let corners: PixelShape.Corners? = paint == .fill && kind != .circle
      ? .init(
        topLeft: corner(0, topSide: true), topRight: corner(1, topSide: true),
        bottomLeft: corner(0, topSide: false), bottomRight: corner(1, topSide: false))
      : nil
    return PixelShape(
      kind: kind, paint: paint, background: bg, ink: ink,
      pixelBounds: box(Double(minX), Double(minY), Double(maxX), Double(maxY)),
      bounds: bounds, innerBounds: inner, corners: corners, coverageArea: Double(total) / 255,
      mixedPixelCount: histogram.reduce(0, +), mixedHistogram: histogram)
  }
}
