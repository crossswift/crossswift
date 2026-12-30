import CoreGraphics
import Foundation

/// Bitmap ink geometry, horizontal row-projection bands, and coverage statistics for a sampled region.
///
/// Coordinate system:
/// - Origin `(0, 0)` is the top-left corner of the sampled `region`.
/// - `+x` points right and `+y` points down.
/// - Physical pixel `(x, y)` spans `[x, x + 1) x [y, y + 1)` with center `(x + 0.5, y + 0.5)`.
/// - Properties suffixed with `Pixels` are in physical pixels (or `px²` for areas).
/// - Properties suffixed with `Points` are in logical points (`pixels / scale`, or `px² / scale²` for areas).
///
/// Scope note:
/// - All metrics are computed directly from rendered sRGB pixel ink coverage without OCR.
/// - They measure rendered ink bounds, row-projection bands, coverage, and normalized ink density;
///   they do not measure font point size, font weight, or typographic baselines.
public struct TextInkMeasurement: Codable, Equatable, Sendable {
  /// Two-dimensional extent in physical pixels or logical points.
  public struct Size: Codable, Equatable, Sendable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
      self.width = width
      self.height = height
    }

    public var area: Double { width * height }
  }

  /// Axis-aligned rectangle relative to the sampled region's top-left origin (`+x` right, `+y` down).
  public struct Rect: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
      self.x = x
      self.y = y
      self.width = width
      self.height = height
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var area: Double { width * height }
  }

  /// Signed offset from the sampled region's center `(width / 2, height / 2)`.
  /// Positive `dx` points right; positive `dy` points down.
  public struct Offset: Codable, Equatable, Sendable {
    public let dx: Double
    public let dy: Double

    public init(dx: Double, dy: Double) {
      self.dx = dx
      self.dy = dy
    }
  }

  /// Flags indicating whether thresholded ink pixels touch any boundary of the sampled region.
  public struct EdgeContact: Codable, Equatable, Sendable {
    public let top: Bool
    public let bottom: Bool
    public let left: Bool
    public let right: Bool

    public init(top: Bool, bottom: Bool, left: Bool, right: Bool) {
      self.top = top
      self.bottom = bottom
      self.left = left
      self.right = right
    }

    public var any: Bool { top || bottom || left || right }

    public static let none = EdgeContact(top: false, bottom: false, left: false, right: false)
  }

  /// One contiguous non-empty horizontal band of rows containing ink at or above `inkThreshold`.
  public struct LineBand: Codable, Equatable, Sendable {
    /// Inclusive top row index relative to the region's top edge, in physical pixels.
    public let startYPixels: Int
    /// Exclusive bottom row index relative to the region's top edge, in physical pixels.
    public let endYPixels: Int
    /// Band height (`endYPixels - startYPixels`), in physical pixels.
    public let heightPixels: Int
    /// Top coordinate relative to the region's top edge, in logical points.
    public let startYPoints: Double
    /// Bottom coordinate relative to the region's top edge, in logical points.
    public let endYPoints: Double
    /// Band height in logical points (`Double(heightPixels) / scale`).
    public let heightPoints: Double
    /// Tight pixel bounding box of thresholded ink within this band, relative to the region origin.
    public let boundingBoxPixels: Rect
    /// Tight logical-point bounding box of thresholded ink within this band, relative to the region origin.
    public let boundingBoxPoints: Rect
    /// Sum of continuous ink coverage across all rows in this band, in physical `px²`.
    public let equivalentInkAreaPixels: Double
    /// Sum of continuous ink coverage across all rows in this band, in logical `pt²`.
    public let equivalentInkAreaPoints: Double
    /// Mean continuous ink coverage across the full region width for this band's rows (`0...1`).
    public let bandCoverage: Double

    public init(
      startYPixels: Int,
      endYPixels: Int,
      heightPixels: Int,
      startYPoints: Double,
      endYPoints: Double,
      heightPoints: Double,
      boundingBoxPixels: Rect,
      boundingBoxPoints: Rect,
      equivalentInkAreaPixels: Double,
      equivalentInkAreaPoints: Double,
      bandCoverage: Double
    ) {
      self.startYPixels = startYPixels
      self.endYPixels = endYPixels
      self.heightPixels = heightPixels
      self.startYPoints = startYPoints
      self.endYPoints = endYPoints
      self.heightPoints = heightPoints
      self.boundingBoxPixels = boundingBoxPixels
      self.boundingBoxPoints = boundingBoxPoints
      self.equivalentInkAreaPixels = equivalentInkAreaPixels
      self.equivalentInkAreaPoints = equivalentInkAreaPoints
      self.bandCoverage = bandCoverage
    }
  }

  public let background: TextInkMeasurements.Background
  public let scale: Double
  public let inkThreshold: Double
  /// Sampled region size in physical pixels.
  public let regionSizePixels: Size
  /// Sampled region size in logical points (`regionSizePixels / scale`).
  public let regionSizePoints: Size
  /// `true` when at least one pixel has continuous ink coverage `>= inkThreshold`.
  public let hasInk: Bool
  /// Tight pixel bounding box of thresholded ink, relative to the region's top-left origin.
  public let boundingBoxPixels: Rect?
  /// Tight logical-point bounding box of thresholded ink, relative to the region's top-left origin.
  public let boundingBoxPoints: Rect?
  /// Signed offset from the region center to the thresholded bounding-box center, in physical pixels.
  public let boundingBoxCenterOffsetPixels: Offset?
  /// Signed offset from the region center to the thresholded bounding-box center, in logical points.
  public let boundingBoxCenterOffsetPoints: Offset?
  /// Signed offset from the region center to the continuous ink-coverage centroid, in physical pixels.
  public let inkCentroidOffsetPixels: Offset?
  /// Signed offset from the region center to the continuous ink-coverage centroid, in logical points.
  public let inkCentroidOffsetPoints: Offset?
  /// Whether thresholded ink touches each edge of the sampled region.
  public let edgeContact: EdgeContact
  /// Top-to-bottom contiguous horizontal row-projection bands containing thresholded ink.
  public let lineBands: [LineBand]
  /// Sum of continuous per-pixel ink coverage across the sampled region, in physical `px²`.
  public let equivalentInkAreaPixels: Double
  /// Equivalent ink area in logical `pt²` (`equivalentInkAreaPixels / (scale * scale)`).
  public let equivalentInkAreaPoints: Double
  /// Mean continuous ink coverage across the entire sampled region (`0...1`).
  public let regionCoverage: Double
  /// Mean continuous ink coverage inside `boundingBoxPixels` (`(0, 1]`, or `nil` when `!hasInk`).
  /// Invariant under integer upscaling and higher for heavier rendered strokes within a comparable box.
  public let boundingBoxInkDensity: Double?

  public init(
    background: TextInkMeasurements.Background,
    scale: Double,
    inkThreshold: Double,
    regionSizePixels: Size,
    regionSizePoints: Size,
    hasInk: Bool,
    boundingBoxPixels: Rect?,
    boundingBoxPoints: Rect?,
    boundingBoxCenterOffsetPixels: Offset?,
    boundingBoxCenterOffsetPoints: Offset?,
    inkCentroidOffsetPixels: Offset?,
    inkCentroidOffsetPoints: Offset?,
    edgeContact: EdgeContact,
    lineBands: [LineBand],
    equivalentInkAreaPixels: Double,
    equivalentInkAreaPoints: Double,
    regionCoverage: Double,
    boundingBoxInkDensity: Double?
  ) {
    self.background = background
    self.scale = scale
    self.inkThreshold = inkThreshold
    self.regionSizePixels = regionSizePixels
    self.regionSizePoints = regionSizePoints
    self.hasInk = hasInk
    self.boundingBoxPixels = boundingBoxPixels
    self.boundingBoxPoints = boundingBoxPoints
    self.boundingBoxCenterOffsetPixels = boundingBoxCenterOffsetPixels
    self.boundingBoxCenterOffsetPoints = boundingBoxCenterOffsetPoints
    self.inkCentroidOffsetPixels = inkCentroidOffsetPixels
    self.inkCentroidOffsetPoints = inkCentroidOffsetPoints
    self.edgeContact = edgeContact
    self.lineBands = lineBands
    self.equivalentInkAreaPixels = equivalentInkAreaPixels
    self.equivalentInkAreaPoints = equivalentInkAreaPoints
    self.regionCoverage = regionCoverage
    self.boundingBoxInkDensity = boundingBoxInkDensity
  }
}

/// Reusable bitmap ink measurements for rendered text regions in unscaled `CGImage` screenshots.
///
/// Regions use integral physical-pixel coordinates measured from the image's top-left corner.
public enum TextInkMeasurements {
  /// Explicit background polarity for computing per-pixel ink coverage from encoded sRGB luma.
  public enum Background: String, Codable, Equatable, Sendable {
    /// White/light opaque background with darker ink (`inkCoverage = 1 - luma`).
    case light
    /// Black/dark opaque background with lighter ink (`inkCoverage = luma`).
    case dark
  }

  public enum MeasurementError: Error, Equatable, Sendable {
    case invalidRegion
    case invalidScale
    case invalidInkThreshold
    case nonOpaqueRegion
    case imageConversionFailed
  }

  /// Default per-pixel continuous ink coverage threshold used for bounding box, line bands, and edge contact.
  public static let defaultInkThreshold: Double = 0.05

  private static let maxInkUnits: Int64 = 2_550_000
  private static let lumaDenominator: Double = 2_550_000

  /// Measure rendered ink bounds, center offsets, edge contact, horizontal row-projection bands,
  /// continuous coverage, and normalized ink density within `region`.
  ///
  /// - Parameters:
  ///   - image: Unscaled screenshot image to sample.
  ///   - region: Integral physical-pixel rectangle from the image's top-left origin.
  ///   - scale: Positive finite pixels-per-point scale factor.
  ///   - background: Explicit light or dark background polarity.
  ///   - inkThreshold: Finite threshold in `(0, 1]` used for bounding box, row bands, and edge contact.
  ///     Continuous coverage and equivalent ink area always integrate without thresholding.
  public static func measure(
    in image: CGImage,
    region: CGRect,
    scale: Double,
    background: Background,
    inkThreshold: Double = defaultInkThreshold
  ) throws -> TextInkMeasurement {
    guard scale.isFinite, scale > 0 else {
      throw MeasurementError.invalidScale
    }
    guard inkThreshold.isFinite, inkThreshold > 0, inkThreshold <= 1 else {
      throw MeasurementError.invalidInkThreshold
    }

    let bitmap: CGContext
    do {
      bitmap = try PixelMeasurements.rasterize(image, region: region)
    } catch PixelMeasurements.MeasurementError.invalidRegion {
      throw MeasurementError.invalidRegion
    } catch {
      throw MeasurementError.imageConversionFailed
    }

    let width = bitmap.width
    let height = bitmap.height
    let regionSizePixels = TextInkMeasurement.Size(width: Double(width), height: Double(height))
    let regionSizePoints = TextInkMeasurement.Size(
      width: Double(width) / scale, height: Double(height) / scale)

    var totalInkUnits: Int64 = 0
    var weightedX = 0.0
    var weightedY = 0.0
    var rowInkUnits = [Int64](repeating: 0, count: height)
    var rowHasInk = [Bool](repeating: false, count: height)
    var rowMinX = [Int](repeating: width, count: height)
    var rowMaxX = [Int](repeating: 0, count: height)

    var hasInk = false
    var minX = width
    var maxX = 0
    var minY = height
    var maxY = 0

    try visitBitmap(bitmap) { x, y, rgba in
      guard rgba[3] == 255 else {
        throw MeasurementError.nonOpaqueRegion
      }
      let units = inkUnits(rgba, background: background)
      if units > 0 {
        totalInkUnits += units
        rowInkUnits[y] += units
        let weight = Double(units)
        weightedX += (Double(x) + 0.5) * weight
        weightedY += (Double(y) + 0.5) * weight

        let coverage = weight / lumaDenominator
        if coverage >= inkThreshold {
          hasInk = true
          if x < minX { minX = x }
          if x + 1 > maxX { maxX = x + 1 }
          if y < minY { minY = y }
          if y + 1 > maxY { maxY = y + 1 }

          rowHasInk[y] = true
          if x < rowMinX[y] { rowMinX[y] = x }
          if x + 1 > rowMaxX[y] { rowMaxX[y] = x + 1 }
        }
      }
    }

    let equivalentInkAreaPixels = Double(totalInkUnits) / lumaDenominator
    let equivalentInkAreaPoints = equivalentInkAreaPixels / (scale * scale)
    let regionAreaPixels = Double(width) * Double(height)
    let regionCoverage = equivalentInkAreaPixels / regionAreaPixels
    let regionCenterX = Double(width) / 2.0
    let regionCenterY = Double(height) / 2.0

    let inkCentroidOffsetPixels: TextInkMeasurement.Offset?
    let inkCentroidOffsetPoints: TextInkMeasurement.Offset?
    if totalInkUnits > 0 {
      let totalWeight = Double(totalInkUnits)
      let dx = weightedX / totalWeight - regionCenterX
      let dy = weightedY / totalWeight - regionCenterY
      inkCentroidOffsetPixels = TextInkMeasurement.Offset(dx: dx, dy: dy)
      inkCentroidOffsetPoints = TextInkMeasurement.Offset(dx: dx / scale, dy: dy / scale)
    } else {
      inkCentroidOffsetPixels = nil
      inkCentroidOffsetPoints = nil
    }

    guard hasInk else {
      return TextInkMeasurement(
        background: background,
        scale: scale,
        inkThreshold: inkThreshold,
        regionSizePixels: regionSizePixels,
        regionSizePoints: regionSizePoints,
        hasInk: false,
        boundingBoxPixels: nil,
        boundingBoxPoints: nil,
        boundingBoxCenterOffsetPixels: nil,
        boundingBoxCenterOffsetPoints: nil,
        inkCentroidOffsetPixels: inkCentroidOffsetPixels,
        inkCentroidOffsetPoints: inkCentroidOffsetPoints,
        edgeContact: .none,
        lineBands: [],
        equivalentInkAreaPixels: equivalentInkAreaPixels,
        equivalentInkAreaPoints: equivalentInkAreaPoints,
        regionCoverage: regionCoverage,
        boundingBoxInkDensity: nil)
    }

    let boxWidth = maxX - minX
    let boxHeight = maxY - minY
    let boundingBoxPixels = TextInkMeasurement.Rect(
      x: Double(minX),
      y: Double(minY),
      width: Double(boxWidth),
      height: Double(boxHeight))
    let boundingBoxPoints = TextInkMeasurement.Rect(
      x: boundingBoxPixels.x / scale,
      y: boundingBoxPixels.y / scale,
      width: boundingBoxPixels.width / scale,
      height: boundingBoxPixels.height / scale)

    let boxOffsetDX = boundingBoxPixels.midX - regionCenterX
    let boxOffsetDY = boundingBoxPixels.midY - regionCenterY
    let boundingBoxCenterOffsetPixels = TextInkMeasurement.Offset(dx: boxOffsetDX, dy: boxOffsetDY)
    let boundingBoxCenterOffsetPoints = TextInkMeasurement.Offset(
      dx: boxOffsetDX / scale, dy: boxOffsetDY / scale)

    let edgeContact = TextInkMeasurement.EdgeContact(
      top: minY == 0,
      bottom: maxY == height,
      left: minX == 0,
      right: maxX == width)

    var boundingBoxInkUnits: Int64 = 0
    try visitBitmap(bitmap) { x, y, rgba in
      guard x >= minX, x < maxX, y >= minY, y < maxY else { return }
      boundingBoxInkUnits += inkUnits(rgba, background: background)
    }
    let boundingBoxAreaPixels = Double(boxWidth) * Double(boxHeight)
    let boundingBoxInkDensity =
      (Double(boundingBoxInkUnits) / lumaDenominator) / boundingBoxAreaPixels

    var lineBands: [TextInkMeasurement.LineBand] = []
    var row = 0
    while row < height {
      guard rowHasInk[row] else {
        row += 1
        continue
      }
      let startY = row
      var bandMinX = rowMinX[row]
      var bandMaxX = rowMaxX[row]
      var bandInkUnits: Int64 = 0
      while row < height && rowHasInk[row] {
        if rowMinX[row] < bandMinX { bandMinX = rowMinX[row] }
        if rowMaxX[row] > bandMaxX { bandMaxX = rowMaxX[row] }
        bandInkUnits += rowInkUnits[row]
        row += 1
      }
      let endY = row
      let bandHeight = endY - startY
      let bandBoxPixels = TextInkMeasurement.Rect(
        x: Double(bandMinX),
        y: Double(startY),
        width: Double(bandMaxX - bandMinX),
        height: Double(bandHeight))
      let bandBoxPoints = TextInkMeasurement.Rect(
        x: bandBoxPixels.x / scale,
        y: bandBoxPixels.y / scale,
        width: bandBoxPixels.width / scale,
        height: bandBoxPixels.height / scale)
      let bandAreaPixels = Double(bandInkUnits) / lumaDenominator
      let bandAreaPoints = bandAreaPixels / (scale * scale)
      let bandCoverage = bandAreaPixels / (Double(width) * Double(bandHeight))
      lineBands.append(
        TextInkMeasurement.LineBand(
          startYPixels: startY,
          endYPixels: endY,
          heightPixels: bandHeight,
          startYPoints: Double(startY) / scale,
          endYPoints: Double(endY) / scale,
          heightPoints: Double(bandHeight) / scale,
          boundingBoxPixels: bandBoxPixels,
          boundingBoxPoints: bandBoxPoints,
          equivalentInkAreaPixels: bandAreaPixels,
          equivalentInkAreaPoints: bandAreaPoints,
          bandCoverage: bandCoverage))
    }

    return TextInkMeasurement(
      background: background,
      scale: scale,
      inkThreshold: inkThreshold,
      regionSizePixels: regionSizePixels,
      regionSizePoints: regionSizePoints,
      hasInk: true,
      boundingBoxPixels: boundingBoxPixels,
      boundingBoxPoints: boundingBoxPoints,
      boundingBoxCenterOffsetPixels: boundingBoxCenterOffsetPixels,
      boundingBoxCenterOffsetPoints: boundingBoxCenterOffsetPoints,
      inkCentroidOffsetPixels: inkCentroidOffsetPixels,
      inkCentroidOffsetPoints: inkCentroidOffsetPoints,
      edgeContact: edgeContact,
      lineBands: lineBands,
      equivalentInkAreaPixels: equivalentInkAreaPixels,
      equivalentInkAreaPoints: equivalentInkAreaPoints,
      regionCoverage: regionCoverage,
      boundingBoxInkDensity: boundingBoxInkDensity)
  }

  private static func inkUnits(_ rgba: UnsafePointer<UInt8>, background: Background) -> Int64 {
    // Integer Rec. 709 luma matching PixelMeasurements.line so white is 2_550_000 and black is 0.
    let luma = Int64(2126 * Int(rgba[0]) + 7152 * Int(rgba[1]) + 722 * Int(rgba[2]))
    switch background {
    case .light:
      return maxInkUnits - luma
    case .dark:
      return luma
    }
  }

  private static func visitBitmap(
    _ bitmap: CGContext,
    _ body: (Int, Int, UnsafePointer<UInt8>) throws -> Void
  ) throws {
    do {
      try PixelMeasurements.visit(bitmap, body)
    } catch let error as MeasurementError {
      throw error
    } catch {
      throw MeasurementError.imageConversionFailed
    }
  }
}
