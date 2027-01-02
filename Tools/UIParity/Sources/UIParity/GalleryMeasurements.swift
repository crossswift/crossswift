import CoreGraphics
import Foundation

// MARK: - Gallery Manifest Schema

/// Manifest entry for a single cell placed on a fixed gallery page canvas.
public struct GalleryCellManifest: Codable, Equatable, Hashable, Sendable {
  public let id: String
  public let row: Int
  public let column: Int
  public let xPt: Double
  public let yPt: Double
  public let widthPt: Double
  public let heightPt: Double
  public let platform: String
  public let category: String
  public let controlKind: String
  public let style: String
  public let variant: String
  public let state: String
  public let title: String
  public let summary: String
  public let controlSize: String
  public let role: String?
  public let tint: String?
  public let isEnabled: Bool
  public let initialIsOn: Bool?
  public let labelsHidden: Bool?
  public let planIDs: [String]?

  public init(
    id: String,
    row: Int,
    column: Int,
    xPt: Double,
    yPt: Double,
    widthPt: Double,
    heightPt: Double,
    platform: String,
    category: String,
    controlKind: String,
    style: String,
    variant: String,
    state: String,
    title: String,
    summary: String,
    controlSize: String,
    role: String? = nil,
    tint: String? = nil,
    isEnabled: Bool = true,
    initialIsOn: Bool? = nil,
    labelsHidden: Bool? = nil,
    planIDs: [String]? = nil
  ) {
    self.id = id
    self.row = row
    self.column = column
    self.xPt = xPt
    self.yPt = yPt
    self.widthPt = widthPt
    self.heightPt = heightPt
    self.platform = platform
    self.category = category
    self.controlKind = controlKind
    self.style = style
    self.variant = variant
    self.state = state
    self.title = title
    self.summary = summary
    self.controlSize = controlSize
    self.role = role
    self.tint = tint
    self.isEnabled = isEnabled
    self.initialIsOn = initialIsOn
    self.labelsHidden = labelsHidden
    self.planIDs = planIDs
  }
}

/// Manifest describing one fixed-layout gallery page and its placed cells.
public struct GalleryPageManifest: Codable, Equatable, Hashable, Sendable {
  public let schemaVersion: Int
  public let pageID: String
  public let templateID: String
  public let title: String
  public let platform: String
  public let category: String
  public let appearance: String
  public let backgroundHex: String
  public let canvasWidthPt: Double
  public let canvasHeightPt: Double
  public let columns: Int
  public let rows: Int
  public let cellWidthPt: Double
  public let cellHeightPt: Double
  public let displayScale: Double?
  public let cells: [GalleryCellManifest]

  public init(
    schemaVersion: Int = 1,
    pageID: String,
    templateID: String,
    title: String,
    platform: String,
    category: String,
    appearance: String,
    backgroundHex: String,
    canvasWidthPt: Double,
    canvasHeightPt: Double,
    columns: Int,
    rows: Int,
    cellWidthPt: Double,
    cellHeightPt: Double,
    displayScale: Double? = nil,
    cells: [GalleryCellManifest]
  ) {
    self.schemaVersion = schemaVersion
    self.pageID = pageID
    self.templateID = templateID
    self.title = title
    self.platform = platform
    self.category = category
    self.appearance = appearance
    self.backgroundHex = backgroundHex
    self.canvasWidthPt = canvasWidthPt
    self.canvasHeightPt = canvasHeightPt
    self.columns = columns
    self.rows = rows
    self.cellWidthPt = cellWidthPt
    self.cellHeightPt = cellHeightPt
    self.displayScale = displayScale
    self.cells = cells
  }

  public static func decode(from data: Data) throws -> GalleryPageManifest {
    try JSONDecoder().decode(GalleryPageManifest.self, from: data)
  }

  /// Validates schema version, metadata, appearance/background polarity, cell IDs, bounds, and overlap.
  public func validate() throws {
    guard schemaVersion == 1 else {
      throw GalleryMeasurementError.unsupportedSchema(schemaVersion)
    }
    for (field, value) in [
      ("pageID", pageID), ("templateID", templateID), ("title", title),
      ("platform", platform), ("category", category), ("appearance", appearance),
      ("backgroundHex", backgroundHex),
    ] {
      guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw GalleryMeasurementError.invalidManifestMetadata(field)
      }
    }
    guard appearance == "light" || appearance == "dark" else {
      throw GalleryMeasurementError.invalidAppearance(appearance)
    }
    guard let background = GalleryRGB(hex: backgroundHex) else {
      throw GalleryMeasurementError.invalidBackgroundHex(backgroundHex)
    }
    let luma = background.luma
    if (appearance == "light" && luma < 0.6) || (appearance == "dark" && luma > 0.4) {
      throw GalleryMeasurementError.backgroundAppearanceMismatch(
        appearance: appearance, backgroundHex: backgroundHex, luma: luma)
    }
    guard canvasWidthPt.isFinite, canvasWidthPt > 0,
      canvasHeightPt.isFinite, canvasHeightPt > 0,
      cellWidthPt.isFinite, cellWidthPt > 0,
      cellHeightPt.isFinite, cellHeightPt > 0,
      columns > 0, rows > 0
    else {
      throw GalleryMeasurementError.invalidManifestMetadata("dimensions")
    }
    if let displayScale, !(displayScale.isFinite && displayScale > 0) {
      throw GalleryMeasurementError.invalidManifestMetadata("displayScale")
    }
    guard !cells.isEmpty else {
      throw GalleryMeasurementError.emptyCells
    }

    let epsilon = 1e-9
    var seenIDs = Set<String>()
    seenIDs.reserveCapacity(cells.count)
    for (index, cell) in cells.enumerated() {
      let trimmedID = cell.id.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedID.isEmpty else {
        throw GalleryMeasurementError.emptyCellID(index: index)
      }
      guard seenIDs.insert(cell.id).inserted else {
        throw GalleryMeasurementError.duplicateCellID(cell.id)
      }
      guard cell.row >= 0, cell.row < rows, cell.column >= 0, cell.column < columns else {
        throw GalleryMeasurementError.invalidCellGridPosition(cellID: cell.id)
      }
      guard cell.xPt.isFinite, cell.yPt.isFinite, cell.widthPt.isFinite, cell.heightPt.isFinite,
        cell.widthPt > 0, cell.heightPt > 0, cell.xPt >= 0, cell.yPt >= 0,
        cell.xPt + cell.widthPt <= canvasWidthPt + epsilon,
        cell.yPt + cell.heightPt <= canvasHeightPt + epsilon
      else {
        throw GalleryMeasurementError.invalidCellRect(cellID: cell.id)
      }
    }

    for i in 0..<cells.count {
      let a = cells[i]
      let aMaxX = a.xPt + a.widthPt
      let aMaxY = a.yPt + a.heightPt
      for j in (i + 1)..<cells.count {
        let b = cells[j]
        let bMaxX = b.xPt + b.widthPt
        let bMaxY = b.yPt + b.heightPt
        if a.xPt < bMaxX - epsilon && b.xPt < aMaxX - epsilon
          && a.yPt < bMaxY - epsilon && b.yPt < aMaxY - epsilon
        {
          throw GalleryMeasurementError.overlappingCells(firstID: a.id, secondID: b.id)
        }
      }
    }
  }
}

// MARK: - Errors & Options

public enum GalleryMeasurementError: Error, Equatable, Sendable, CustomStringConvertible {
  case unsupportedSchema(Int)
  case invalidManifestMetadata(String)
  case invalidAppearance(String)
  case invalidBackgroundHex(String)
  case backgroundAppearanceMismatch(appearance: String, backgroundHex: String, luma: Double)
  case emptyCells
  case emptyCellID(index: Int)
  case duplicateCellID(String)
  case invalidCellGridPosition(cellID: String)
  case invalidCellRect(cellID: String)
  case overlappingCells(firstID: String, secondID: String)
  case invalidOptions(String)
  case invalidImage
  case imageAspectRatioMismatch(
    imageWidth: Int, imageHeight: Int, canvasWidthPt: Double, canvasHeightPt: Double)
  case nonIntegralCellPixelBounds(cellID: String)
  case imageBackgroundAppearanceMismatch(appearance: String, observedHex: String, luma: Double)

  public var description: String {
    switch self {
    case .unsupportedSchema(let version):
      return "Unsupported gallery manifest schemaVersion \(version); expected 1"
    case .invalidManifestMetadata(let field):
      return "Invalid or empty gallery manifest field '\(field)'"
    case .invalidAppearance(let value):
      return "Invalid gallery appearance '\(value)'; expected 'light' or 'dark'"
    case .invalidBackgroundHex(let hex):
      return "Invalid backgroundHex '\(hex)'; expected '#RRGGBB'"
    case .backgroundAppearanceMismatch(let appearance, let hex, let luma):
      return "Manifest backgroundHex \(hex) (luma \(luma)) contradicts appearance '\(appearance)'"
    case .emptyCells:
      return "Gallery manifest must contain at least one cell"
    case .emptyCellID(let index):
      return "Gallery cell at index \(index) has an empty id"
    case .duplicateCellID(let id):
      return "Duplicate gallery cell id '\(id)'"
    case .invalidCellGridPosition(let id):
      return "Gallery cell '\(id)' has row/column outside manifest grid"
    case .invalidCellRect(let id):
      return "Gallery cell '\(id)' has invalid or out-of-canvas rect"
    case .overlappingCells(let first, let second):
      return "Gallery cells '\(first)' and '\(second)' overlap"
    case .invalidOptions(let detail):
      return "Invalid gallery measurement options: \(detail)"
    case .invalidImage:
      return "Image is empty, masked, or cannot be rasterized to sRGB"
    case .imageAspectRatioMismatch(let w, let h, let cw, let ch):
      return "Image size \(w)x\(h) px does not uniformly scale canvas \(cw)x\(ch) pt"
    case .nonIntegralCellPixelBounds(let id):
      return "Gallery cell '\(id)' does not map to integral in-bounds physical pixels"
    case .imageBackgroundAppearanceMismatch(let appearance, let observedHex, let luma):
      return "Observed image background \(observedHex) (luma \(luma)) contradicts manifest appearance '\(appearance)'"
    }
  }
}

public struct GalleryMeasurementOptions: Codable, Equatable, Hashable, Sendable {
  /// Minimum sRGB channel delta (1...255) from declared background to classify an opaque pixel as foreground.
  public let foregroundDeltaThreshold: Int
  /// Maximum sRGB channel delta (0...255) allowed between observed cell border median and declared background.
  public let backgroundDeltaThreshold: Int

  public init(foregroundDeltaThreshold: Int = 1, backgroundDeltaThreshold: Int = 4) {
    self.foregroundDeltaThreshold = foregroundDeltaThreshold
    self.backgroundDeltaThreshold = backgroundDeltaThreshold
  }

  func validate() throws {
    guard (1...255).contains(foregroundDeltaThreshold) else {
      throw GalleryMeasurementError.invalidOptions("foregroundDeltaThreshold must be in 1...255")
    }
    guard (0...255).contains(backgroundDeltaThreshold) else {
      throw GalleryMeasurementError.invalidOptions("backgroundDeltaThreshold must be in 0...255")
    }
  }
}

// MARK: - Primitives & Colors

/// 8-bit sRGB color with canonical uppercase `#RRGGBB` representation.
public struct GalleryRGB: Codable, Equatable, Hashable, Sendable {
  public let red: UInt8
  public let green: UInt8
  public let blue: UInt8
  public let hex: String

  public init(red: UInt8, green: UInt8, blue: UInt8) {
    self.red = red
    self.green = green
    self.blue = blue
    self.hex = Self.formatHex(red: red, green: green, blue: blue)
  }

  public init?(hex raw: String) {
    let bytes = Array(raw.utf8)
    guard bytes.count == 7, bytes[0] == UInt8(ascii: "#") else { return nil }
    guard let rHi = Self.hexNibble(bytes[1]), let rLo = Self.hexNibble(bytes[2]),
      let gHi = Self.hexNibble(bytes[3]), let gLo = Self.hexNibble(bytes[4]),
      let bHi = Self.hexNibble(bytes[5]), let bLo = Self.hexNibble(bytes[6])
    else { return nil }
    self.init(red: (rHi << 4) | rLo, green: (gHi << 4) | gLo, blue: (bHi << 4) | bLo)
  }

  /// Rec. 709 encoded sRGB luma in 0...1.
  public var luma: Double {
    Double(2126 * Int(red) + 7152 * Int(green) + 722 * Int(blue)) / 2_550_000.0
  }

  public var chromaSpan: Int {
    Int(max(red, max(green, blue))) - Int(min(red, min(green, blue)))
  }

  public func maxChannelDelta(to other: GalleryRGB) -> Int {
    max(
      abs(Int(red) - Int(other.red)),
      abs(Int(green) - Int(other.green)),
      abs(Int(blue) - Int(other.blue)))
  }

  private static let hexDigits: [Character] = Array("0123456789ABCDEF")

  private static func formatHex(red: UInt8, green: UInt8, blue: UInt8) -> String {
    var out = "#"
    out.reserveCapacity(7)
    for byte in [red, green, blue] {
      out.append(hexDigits[Int(byte >> 4)])
      out.append(hexDigits[Int(byte & 0x0F)])
    }
    return out
  }

  private static func hexNibble(_ byte: UInt8) -> UInt8? {
    switch byte {
    case UInt8(ascii: "0")...UInt8(ascii: "9"):
      return byte - UInt8(ascii: "0")
    case UInt8(ascii: "a")...UInt8(ascii: "f"):
      return byte - UInt8(ascii: "a") + 10
    case UInt8(ascii: "A")...UInt8(ascii: "F"):
      return byte - UInt8(ascii: "A") + 10
    default:
      return nil
    }
  }
}

/// Signed RGB channel delta (`target - reference`).
public struct GalleryRGBDelta: Codable, Equatable, Hashable, Sendable {
  public let red: Int
  public let green: Int
  public let blue: Int
  public let maxAbsoluteDelta: Int

  public init(reference: GalleryRGB, target: GalleryRGB) {
    let dr = Int(target.red) - Int(reference.red)
    let dg = Int(target.green) - Int(reference.green)
    let db = Int(target.blue) - Int(reference.blue)
    self.red = dr
    self.green = dg
    self.blue = db
    self.maxAbsoluteDelta = max(abs(dr), max(abs(dg), abs(db)))
  }
}

public struct GalleryPixelRect: Codable, Equatable, Hashable, Sendable {
  public let x: Int
  public let y: Int
  public let width: Int
  public let height: Int

  public init(x: Int, y: Int, width: Int, height: Int) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  public var maxX: Int { x + width }
  public var maxY: Int { y + height }
  public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

public struct GalleryRect: Codable, Equatable, Hashable, Sendable {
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

  public var maxX: Double { x + width }
  public var maxY: Double { y + height }
}

public struct GalleryOffset: Codable, Equatable, Hashable, Sendable {
  public let dx: Double
  public let dy: Double

  public init(dx: Double, dy: Double) {
    self.dx = dx
    self.dy = dy
  }
}

public struct GalleryEdgeInsetsPx: Codable, Equatable, Hashable, Sendable {
  public let top: Int
  public let left: Int
  public let bottom: Int
  public let right: Int

  public init(top: Int, left: Int, bottom: Int, right: Int) {
    self.top = top
    self.left = left
    self.bottom = bottom
    self.right = right
  }
}

public struct GalleryEdgeInsetsPt: Codable, Equatable, Hashable, Sendable {
  public let top: Double
  public let left: Double
  public let bottom: Double
  public let right: Double

  public init(top: Double, left: Double, bottom: Double, right: Double) {
    self.top = top
    self.left = left
    self.bottom = bottom
    self.right = right
  }
}

public enum GalleryEdge: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
  case top, left, bottom, right
}

public enum GalleryCellIssue: String, Codable, Equatable, Hashable, Sendable {
  case backgroundMismatch = "background-mismatch"
  case blankCell = "blank-cell"
  case edgeClipped = "edge-clipped"
  case fullyTransparent = "fully-transparent"
  case nonOpaquePixels = "non-opaque-pixels"
}

/// How physical-to-logical scale was resolved for a gallery image against its manifest.
public enum GalleryScaleDerivation: String, Codable, Equatable, Hashable, Sendable {
  /// Exact uniform ratio (`imageWidth / canvasWidthPt == imageHeight / canvasHeightPt`) with integral cells.
  case exactUniform = "exact-uniform"
  /// Declared `manifest.displayScale` rounds within 0.5 px per axis to both actual image dimensions.
  case manifestDisplayScaleRounded = "manifest-display-scale-rounded"
  /// Derived from the non-empty intersection of per-axis ±0.5 px rounding intervals (`round(canvas * s) == image`).
  case canvasBoundsIntersectionRounded = "canvas-bounds-intersection-rounded"
}

/// Traceable evidence for per-axis scales, common-scale derivation, and pixel/point rounding bounds.
public struct GalleryScaleEvidence: Codable, Equatable, Sendable {
  public let derivation: GalleryScaleDerivation
  public let horizontalScale: Double
  public let verticalScale: Double
  public let effectiveScale: Double
  public let commonScaleLowerBound: Double
  public let commonScaleUpperBound: Double
  public let usedManifestDisplayScale: Bool
  /// Signed canvas width residual (`Double(imageWidthPx) - canvasWidthPt * effectiveScale`), in px.
  public let widthRoundingErrorPx: Double
  /// Signed canvas height residual (`Double(imageHeightPx) - canvasHeightPt * effectiveScale`), in px.
  public let heightRoundingErrorPx: Double
  /// Maximum absolute cell-boundary rounding residual across all cells, in px (0 when exact).
  public let maxCellBoundaryRoundingErrorPx: Double
  /// Maximum cell-boundary rounding residual expressed in pt (`maxCellBoundaryRoundingErrorPx / effectiveScale`).
  public let cellBoundaryRoundingErrorPt: Double
  /// Half-pixel quantization uncertainty in pt (`0.5 / effectiveScale`) inherent to discrete pixel bounds.
  public let pixelQuantizationErrorPt: Double
}

/// Signed per-cell edge rounding residuals between mapped integer pixels and logical `pt * scale`.
public struct GalleryCellRoundingEvidence: Codable, Equatable, Sendable {
  public let minXErrorPx: Double
  public let minYErrorPx: Double
  public let maxXErrorPx: Double
  public let maxYErrorPx: Double
  public let maxEdgeErrorPx: Double
  public let maxEdgeErrorPt: Double
  public let widthErrorPt: Double
  public let heightErrorPt: Double

  public static let exact = GalleryCellRoundingEvidence(
    minXErrorPx: 0, minYErrorPx: 0, maxXErrorPx: 0, maxYErrorPx: 0,
    maxEdgeErrorPx: 0, maxEdgeErrorPt: 0, widthErrorPt: 0, heightErrorPt: 0)
}

// MARK: - Measurement Outputs

/// Pixel-measured foreground geometry, ink coverage, and representative colors for one cell.
/// Bounds reflect rendered non-background pixel coverage, not framework layout frames.
public struct GalleryForegroundMeasurement: Codable, Equatable, Sendable {
  public let pixelBoundsInCell: GalleryPixelRect
  public let pixelBoundsInCanvas: GalleryPixelRect
  public let boundsPtInCell: GalleryRect
  public let boundsPtInCanvas: GalleryRect
  /// Bounds of foreground pixels outside the declared background tolerance.
  /// Excludes faint spill from neighboring controls. Nil for low-contrast-only
  /// cells and older reports. Strict bounds and clipping still use all ink.
  public let contrastBoundsPtInCell: GalleryRect?
  public let insetsPx: GalleryEdgeInsetsPx
  public let insetsPt: GalleryEdgeInsetsPt
  /// Foreground pixel bounding-box center minus cell center, in physical pixels.
  public let centerOffsetPx: GalleryOffset
  /// Foreground pixel bounding-box center minus cell center, in logical points.
  public let centerOffsetPt: GalleryOffset
  /// Ink-weighted center of mass minus cell center, in physical pixels.
  public let inkCentroidOffsetPx: GalleryOffset
  /// Ink-weighted center of mass minus cell center, in logical points.
  public let inkCentroidOffsetPt: GalleryOffset
  public let foregroundPixelCount: Int
  public let foregroundCoverageRatio: Double
  /// Sum of per-pixel normalized channel deltas (`max(|dR|,|dG|,|dB|) / 255`), in px².
  public let effectiveInkAreaPx2: Double
  /// Scale-normalized effective ink area (`effectiveInkAreaPx2 / scale²`), in pt².
  public let effectiveInkAreaPt2: Double
  /// Effective ink divided by total cell pixel count, in 0...1.
  public let effectiveInkDensity: Double
  public let meanForegroundDelta: Double
  public let maxForegroundDelta: Int
  /// Median opaque sRGB color in a centered 3x3 patch of the foreground bounds.
  public let foregroundCenterColor: GalleryRGB?
  /// Per-channel median sRGB color across all opaque foreground pixels.
  public let representativeColor: GalleryRGB
  /// Per-channel median sRGB color across high-contrast foreground pixels (`delta >= max(threshold, maxDelta / 2)`).
  public let peakContrastColor: GalleryRGB

  private enum CodingKeys: String, CodingKey {
    case pixelBoundsInCell, pixelBoundsInCanvas, boundsPtInCell, boundsPtInCanvas
    case contrastBoundsPtInCell
    case insetsPx, insetsPt, centerOffsetPx, centerOffsetPt
    case inkCentroidOffsetPx, inkCentroidOffsetPt
    case foregroundPixelCount, foregroundCoverageRatio
    case effectiveInkAreaPx2, effectiveInkAreaPt2, effectiveInkDensity
    case meanForegroundDelta, maxForegroundDelta
    case foregroundCenterColor, representativeColor, peakContrastColor
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(pixelBoundsInCell, forKey: .pixelBoundsInCell)
    try container.encode(pixelBoundsInCanvas, forKey: .pixelBoundsInCanvas)
    try container.encode(boundsPtInCell, forKey: .boundsPtInCell)
    try container.encode(boundsPtInCanvas, forKey: .boundsPtInCanvas)
    try container.encodeIfPresent(contrastBoundsPtInCell, forKey: .contrastBoundsPtInCell)
    try container.encode(insetsPx, forKey: .insetsPx)
    try container.encode(insetsPt, forKey: .insetsPt)
    try container.encode(centerOffsetPx, forKey: .centerOffsetPx)
    try container.encode(centerOffsetPt, forKey: .centerOffsetPt)
    try container.encode(inkCentroidOffsetPx, forKey: .inkCentroidOffsetPx)
    try container.encode(inkCentroidOffsetPt, forKey: .inkCentroidOffsetPt)
    try container.encode(foregroundPixelCount, forKey: .foregroundPixelCount)
    try container.encode(foregroundCoverageRatio, forKey: .foregroundCoverageRatio)
    try container.encode(effectiveInkAreaPx2, forKey: .effectiveInkAreaPx2)
    try container.encode(effectiveInkAreaPt2, forKey: .effectiveInkAreaPt2)
    try container.encode(effectiveInkDensity, forKey: .effectiveInkDensity)
    try container.encode(meanForegroundDelta, forKey: .meanForegroundDelta)
    try container.encode(maxForegroundDelta, forKey: .maxForegroundDelta)
    try container.encode(foregroundCenterColor, forKey: .foregroundCenterColor)
    try container.encode(representativeColor, forKey: .representativeColor)
    try container.encode(peakContrastColor, forKey: .peakContrastColor)
  }
}

/// Complete per-cell pixel measurement and measurability diagnostics.
public struct GalleryCellMeasurement: Codable, Equatable, Sendable {
  public let id: String
  public let row: Int
  public let column: Int
  public let controlKind: String
  public let style: String
  public let variant: String
  public let state: String
  public let title: String
  public let measurementBasis: String
  public let cellRectPt: GalleryRect
  public let cellRectPx: GalleryPixelRect
  public let cellRounding: GalleryCellRoundingEvidence
  public let declaredBackground: GalleryRGB
  public let observedBackground: GalleryRGB?
  public let backgroundDeltaMax: Int?
  public let backgroundBorderUniformRatio: Double
  public let cellCenterColor: GalleryRGB?
  public let totalPixelCount: Int
  public let nonOpaquePixelCount: Int
  public let transparentPixelCount: Int
  public let opaqueRatio: Double
  public let borderForegroundPixelCount: Int
  public let clippedEdges: [GalleryEdge]
  public let isClipped: Bool
  public let isBlank: Bool
  public let foreground: GalleryForegroundMeasurement?
  /// True only when the cell is opaque, non-blank, unclipped, and background-consistent.
  /// Measurability never implies visual similarity or parity pass.
  public let isMeasurable: Bool
  public let issues: [GalleryCellIssue]

  private enum CodingKeys: String, CodingKey {
    case id, row, column, controlKind, style, variant, state, title
    case measurementBasis, cellRectPt, cellRectPx, cellRounding
    case declaredBackground, observedBackground, backgroundDeltaMax, backgroundBorderUniformRatio
    case cellCenterColor, totalPixelCount, nonOpaquePixelCount, transparentPixelCount, opaqueRatio
    case borderForegroundPixelCount, clippedEdges, isClipped, isBlank, foreground
    case isMeasurable, issues
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(row, forKey: .row)
    try container.encode(column, forKey: .column)
    try container.encode(controlKind, forKey: .controlKind)
    try container.encode(style, forKey: .style)
    try container.encode(variant, forKey: .variant)
    try container.encode(state, forKey: .state)
    try container.encode(title, forKey: .title)
    try container.encode(measurementBasis, forKey: .measurementBasis)
    try container.encode(cellRectPt, forKey: .cellRectPt)
    try container.encode(cellRectPx, forKey: .cellRectPx)
    try container.encode(cellRounding, forKey: .cellRounding)
    try container.encode(declaredBackground, forKey: .declaredBackground)
    try container.encode(observedBackground, forKey: .observedBackground)
    try container.encode(backgroundDeltaMax, forKey: .backgroundDeltaMax)
    try container.encode(backgroundBorderUniformRatio, forKey: .backgroundBorderUniformRatio)
    try container.encode(cellCenterColor, forKey: .cellCenterColor)
    try container.encode(totalPixelCount, forKey: .totalPixelCount)
    try container.encode(nonOpaquePixelCount, forKey: .nonOpaquePixelCount)
    try container.encode(transparentPixelCount, forKey: .transparentPixelCount)
    try container.encode(opaqueRatio, forKey: .opaqueRatio)
    try container.encode(borderForegroundPixelCount, forKey: .borderForegroundPixelCount)
    try container.encode(clippedEdges, forKey: .clippedEdges)
    try container.encode(isClipped, forKey: .isClipped)
    try container.encode(isBlank, forKey: .isBlank)
    try container.encode(foreground, forKey: .foreground)
    try container.encode(isMeasurable, forKey: .isMeasurable)
    try container.encode(issues, forKey: .issues)
  }
}

public struct GalleryMeasurementSummary: Codable, Equatable, Sendable {
  public let totalCells: Int
  public let measurableCells: Int
  public let unmeasurableCells: Int
  public let blankCells: Int
  public let clippedCells: Int
  public let nonOpaqueCells: Int
  public let backgroundMismatchCells: Int
  public let allCellsMeasurable: Bool
}

/// Complete per-page pixel measurement report. Reports measurability diagnostics only.
public struct GalleryPageMeasurement: Codable, Equatable, Sendable {
  public static let pixelForegroundBasis = "pixel-foreground-bounds"
  public static let measurabilityOnlyScope = "measurability-only-not-visual-parity"

  public let schemaVersion: Int
  public let measurementBasis: String
  public let verdictScope: String
  public let pageID: String
  public let templateID: String
  public let title: String
  public let platform: String
  public let category: String
  public let appearance: String
  public let declaredBackground: GalleryRGB
  public let observedPageBackground: GalleryRGB?
  public let canvasWidthPt: Double
  public let canvasHeightPt: Double
  public let imageWidthPx: Int
  public let imageHeightPx: Int
  public let manifestDisplayScale: Double?
  public let actualScale: Double
  public let horizontalScale: Double
  public let verticalScale: Double
  public let scaleEvidence: GalleryScaleEvidence
  public let options: GalleryMeasurementOptions
  public let summary: GalleryMeasurementSummary
  public let cells: [GalleryCellMeasurement]

  private enum CodingKeys: String, CodingKey {
    case schemaVersion, measurementBasis, verdictScope
    case pageID, templateID, title, platform, category, appearance
    case declaredBackground, observedPageBackground
    case canvasWidthPt, canvasHeightPt, imageWidthPx, imageHeightPx
    case manifestDisplayScale, actualScale, horizontalScale, verticalScale, scaleEvidence
    case options, summary, cells
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(measurementBasis, forKey: .measurementBasis)
    try container.encode(verdictScope, forKey: .verdictScope)
    try container.encode(pageID, forKey: .pageID)
    try container.encode(templateID, forKey: .templateID)
    try container.encode(title, forKey: .title)
    try container.encode(platform, forKey: .platform)
    try container.encode(category, forKey: .category)
    try container.encode(appearance, forKey: .appearance)
    try container.encode(declaredBackground, forKey: .declaredBackground)
    try container.encode(observedPageBackground, forKey: .observedPageBackground)
    try container.encode(canvasWidthPt, forKey: .canvasWidthPt)
    try container.encode(canvasHeightPt, forKey: .canvasHeightPt)
    try container.encode(imageWidthPx, forKey: .imageWidthPx)
    try container.encode(imageHeightPx, forKey: .imageHeightPx)
    try container.encode(manifestDisplayScale, forKey: .manifestDisplayScale)
    try container.encode(actualScale, forKey: .actualScale)
    try container.encode(horizontalScale, forKey: .horizontalScale)
    try container.encode(verticalScale, forKey: .verticalScale)
    try container.encode(scaleEvidence, forKey: .scaleEvidence)
    try container.encode(options, forKey: .options)
    try container.encode(summary, forKey: .summary)
    try container.encode(cells, forKey: .cells)
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted { formatting.insert(.prettyPrinted) }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }
}

// MARK: - Comparison Outputs

public enum GalleryPixelComparisonStatus: String, Codable, Equatable, Hashable, Sendable {
  case compared
  case skippedScaleMismatch = "skipped-scale-mismatch"
}

/// Signed point-normalized geometry and ink deltas (`target - reference`).
public struct GalleryGeometryComparison: Codable, Equatable, Sendable {
  public let xPtDelta: Double
  public let yPtDelta: Double
  public let widthPtDelta: Double
  public let heightPtDelta: Double
  public let centerOffsetXPtDelta: Double
  public let centerOffsetYPtDelta: Double
  /// Supplemental center comparison outside the background tolerance.
  public let contrastCenterDeltaPt: GalleryOffset?
  public let inkCentroidOffsetXPtDelta: Double
  public let inkCentroidOffsetYPtDelta: Double
  public let insetTopPtDelta: Double
  public let insetLeftPtDelta: Double
  public let insetBottomPtDelta: Double
  public let insetRightPtDelta: Double
  public let maxAbsoluteBoundsDeltaPt: Double
  public let effectiveInkAreaPt2Delta: Double
  public let effectiveInkDensityDelta: Double
  public let foregroundCoverageRatioDelta: Double
}

/// Signed RGB channel deltas (`target - reference`) across sampled colors.
public struct GalleryColorComparison: Codable, Equatable, Sendable {
  public let observedBackgroundDelta: GalleryRGBDelta?
  public let cellCenterColorDelta: GalleryRGBDelta?
  public let foregroundCenterColorDelta: GalleryRGBDelta?
  public let representativeColorDelta: GalleryRGBDelta?
  public let peakContrastColorDelta: GalleryRGBDelta?
  public let maxAbsoluteColorDelta: Int?

  private enum CodingKeys: String, CodingKey {
    case observedBackgroundDelta, cellCenterColorDelta, foregroundCenterColorDelta
    case representativeColorDelta, peakContrastColorDelta, maxAbsoluteColorDelta
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(observedBackgroundDelta, forKey: .observedBackgroundDelta)
    try container.encode(cellCenterColorDelta, forKey: .cellCenterColorDelta)
    try container.encode(foregroundCenterColorDelta, forKey: .foregroundCenterColorDelta)
    try container.encode(representativeColorDelta, forKey: .representativeColorDelta)
    try container.encode(peakContrastColorDelta, forKey: .peakContrastColorDelta)
    try container.encode(maxAbsoluteColorDelta, forKey: .maxAbsoluteColorDelta)
  }
}

/// Per-cell comparison combining strict pixel diff (when same dimensions) with normalized geometry and color deltas.
public struct GalleryCellComparison: Codable, Equatable, Sendable {
  public let id: String
  public let row: Int
  public let column: Int
  public let controlKind: String
  public let style: String
  public let variant: String
  public let state: String
  public let title: String
  public let pixelComparisonStatus: GalleryPixelComparisonStatus
  public let pixelDifference: PixelDifference?
  public let geometryComparison: GalleryGeometryComparison?
  public let colorComparison: GalleryColorComparison
  public let reference: GalleryCellMeasurement
  public let target: GalleryCellMeasurement
  public let unverifiedReasons: [String]
  public let passed: Bool

  private enum CodingKeys: String, CodingKey {
    case id, row, column, controlKind, style, variant, state, title
    case pixelComparisonStatus, pixelDifference, geometryComparison, colorComparison
    case reference, target, unverifiedReasons, passed
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(row, forKey: .row)
    try container.encode(column, forKey: .column)
    try container.encode(controlKind, forKey: .controlKind)
    try container.encode(style, forKey: .style)
    try container.encode(variant, forKey: .variant)
    try container.encode(state, forKey: .state)
    try container.encode(title, forKey: .title)
    try container.encode(pixelComparisonStatus, forKey: .pixelComparisonStatus)
    try container.encode(pixelDifference, forKey: .pixelDifference)
    try container.encode(geometryComparison, forKey: .geometryComparison)
    try container.encode(colorComparison, forKey: .colorComparison)
    try container.encode(reference, forKey: .reference)
    try container.encode(target, forKey: .target)
    try container.encode(unverifiedReasons, forKey: .unverifiedReasons)
    try container.encode(passed, forKey: .passed)
  }
}

public struct GalleryComparisonSummary: Codable, Equatable, Sendable {
  public let totalCells: Int
  public let passedCells: Int
  public let failedCells: Int
  public let unverifiedCells: Int
  public let pixelChangedCells: Int?
  public let totalChangedPixels: Int?
  public let maxPixelChannelDelta: Int?
  public let maxAbsoluteBoundsDeltaPt: Double?
  public let maxAbsoluteColorDelta: Int?

  private enum CodingKeys: String, CodingKey {
    case totalCells, passedCells, failedCells, unverifiedCells
    case pixelChangedCells, totalChangedPixels, maxPixelChannelDelta
    case maxAbsoluteBoundsDeltaPt, maxAbsoluteColorDelta
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(totalCells, forKey: .totalCells)
    try container.encode(passedCells, forKey: .passedCells)
    try container.encode(failedCells, forKey: .failedCells)
    try container.encode(unverifiedCells, forKey: .unverifiedCells)
    try container.encode(pixelChangedCells, forKey: .pixelChangedCells)
    try container.encode(totalChangedPixels, forKey: .totalChangedPixels)
    try container.encode(maxPixelChannelDelta, forKey: .maxPixelChannelDelta)
    try container.encode(maxAbsoluteBoundsDeltaPt, forKey: .maxAbsoluteBoundsDeltaPt)
    try container.encode(maxAbsoluteColorDelta, forKey: .maxAbsoluteColorDelta)
  }
}

/// Complete page-level gallery comparison. Never interpolates or resamples images.
public struct GalleryPageComparison: Codable, Equatable, Sendable {
  public let schemaVersion: Int
  public let measurementBasis: String
  public let pageID: String
  public let templateID: String
  public let appearance: String
  public let canvasWidthPt: Double
  public let canvasHeightPt: Double
  public let referenceImageWidthPx: Int
  public let referenceImageHeightPx: Int
  public let targetImageWidthPx: Int
  public let targetImageHeightPx: Int
  public let referenceScale: Double
  public let targetScale: Double
  public let referenceScaleEvidence: GalleryScaleEvidence
  public let targetScaleEvidence: GalleryScaleEvidence
  public let pixelComparisonStatus: GalleryPixelComparisonStatus
  public let pixelDifference: PixelDifference?
  public let options: GalleryMeasurementOptions
  public let summary: GalleryComparisonSummary
  public let unverifiedReasons: [String]
  public let passed: Bool
  public let cells: [GalleryCellComparison]

  private enum CodingKeys: String, CodingKey {
    case schemaVersion, measurementBasis, pageID, templateID, appearance
    case canvasWidthPt, canvasHeightPt
    case referenceImageWidthPx, referenceImageHeightPx
    case targetImageWidthPx, targetImageHeightPx
    case referenceScale, targetScale, referenceScaleEvidence, targetScaleEvidence
    case pixelComparisonStatus, pixelDifference, options, summary
    case unverifiedReasons, passed, cells
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(measurementBasis, forKey: .measurementBasis)
    try container.encode(pageID, forKey: .pageID)
    try container.encode(templateID, forKey: .templateID)
    try container.encode(appearance, forKey: .appearance)
    try container.encode(canvasWidthPt, forKey: .canvasWidthPt)
    try container.encode(canvasHeightPt, forKey: .canvasHeightPt)
    try container.encode(referenceImageWidthPx, forKey: .referenceImageWidthPx)
    try container.encode(referenceImageHeightPx, forKey: .referenceImageHeightPx)
    try container.encode(targetImageWidthPx, forKey: .targetImageWidthPx)
    try container.encode(targetImageHeightPx, forKey: .targetImageHeightPx)
    try container.encode(referenceScale, forKey: .referenceScale)
    try container.encode(targetScale, forKey: .targetScale)
    try container.encode(referenceScaleEvidence, forKey: .referenceScaleEvidence)
    try container.encode(targetScaleEvidence, forKey: .targetScaleEvidence)
    try container.encode(pixelComparisonStatus, forKey: .pixelComparisonStatus)
    try container.encode(pixelDifference, forKey: .pixelDifference)
    try container.encode(options, forKey: .options)
    try container.encode(summary, forKey: .summary)
    try container.encode(unverifiedReasons, forKey: .unverifiedReasons)
    try container.encode(passed, forKey: .passed)
    try container.encode(cells, forKey: .cells)
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted { formatting.insert(.prettyPrinted) }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }
}

// MARK: - Measurement & Comparison Engine

public enum GalleryMeasurements {
  /// Measures rendered foreground pixel coverage, offsets, ink, colors, and anomalies per cell.
  public static func measure(
    manifest: GalleryPageManifest,
    image: CGImage,
    options: GalleryMeasurementOptions = .init()
  ) throws -> GalleryPageMeasurement {
    try manifest.validate()
    try options.validate()
    let (measurement, _) = try measureWithBitmap(manifest: manifest, image: image, options: options)
    return measurement
  }

  /// Compares two gallery page renders against the same manifest without resampling or interpolation.
  /// Equal-dimension images receive strict per-cell and whole-canvas pixel diffs plus geometry and color deltas.
  /// Different-scale images report normalized geometry and color deltas with `pixelDifference == nil`.
  public static func compare(
    manifest: GalleryPageManifest,
    reference: CGImage,
    target: CGImage,
    options: GalleryMeasurementOptions = .init()
  ) throws -> GalleryPageComparison {
    try comparePages(manifest: manifest, reference: reference, target: target,
                     options: options, includeLines: false).page
  }

  /// Shares the two normalized bitmaps between strict diff, geometry and ink-band measurements.
  public static func compareWithLines(
    manifest: GalleryPageManifest, reference: CGImage, target: CGImage,
    options: GalleryMeasurementOptions = .init()
  ) throws -> (page: GalleryPageComparison, lines: [GalleryTextLineComparison]) {
    try comparePages(manifest: manifest, reference: reference, target: target,
                     options: options, includeLines: true)
  }

  private static func comparePages(
    manifest: GalleryPageManifest, reference: CGImage, target: CGImage,
    options: GalleryMeasurementOptions, includeLines: Bool
  ) throws -> (page: GalleryPageComparison, lines: [GalleryTextLineComparison]) {
    try manifest.validate()
    try options.validate()

    let (refReport, refBitmap) = try measureWithBitmap(
      manifest: manifest, image: reference, options: options)
    let (tgtReport, tgtBitmap) = try measureWithBitmap(
      manifest: manifest, image: target, options: options)

    let sameDimensions =
      refReport.imageWidthPx == tgtReport.imageWidthPx
      && refReport.imageHeightPx == tgtReport.imageHeightPx
    let status: GalleryPixelComparisonStatus =
      sameDimensions ? .compared : .skippedScaleMismatch

    let wholePixelDiff: PixelDifference? =
      sameDimensions
      ? try bitmapDifference(
        left: refBitmap, right: tgtBitmap,
        region: GalleryPixelRect(
          x: 0, y: 0, width: refReport.imageWidthPx, height: refReport.imageHeightPx))
      : nil

    var pageUnverified: [String] = []
    if !sameDimensions {
      pageUnverified.append("pixelComparison.scaleMismatch")
    }

    var cellComparisons: [GalleryCellComparison] = []
    cellComparisons.reserveCapacity(manifest.cells.count)

    var passedCount = 0
    var unverifiedCount = 0
    var pixelChangedCells = 0
    var totalChangedPixels = 0
    var maxPixelChannelDelta = 0
    var maxBoundsDeltaPt: Double?
    var maxColorDelta: Int?

    for (refCell, tgtCell) in zip(refReport.cells, tgtReport.cells) {
      let cellPixelDiff: PixelDifference? =
        sameDimensions
        ? try bitmapDifference(left: refBitmap, right: tgtBitmap, region: refCell.cellRectPx)
        : nil

      let geometryComparison = compareGeometry(reference: refCell.foreground, target: tgtCell.foreground)
      let colorComparison = compareColors(reference: refCell, target: tgtCell)

      var cellUnverified: [String] = []
      if !sameDimensions {
        cellUnverified.append("pixelComparison.scaleMismatch")
      }
      for issue in refCell.issues {
        cellUnverified.append("reference.\(issue.rawValue)")
      }
      for issue in tgtCell.issues {
        cellUnverified.append("target.\(issue.rawValue)")
      }

      let cellPassed =
        sameDimensions
        && cellUnverified.isEmpty
        && (cellPixelDiff?.isIdentical ?? false)

      if cellPassed { passedCount += 1 }
      if !cellUnverified.isEmpty { unverifiedCount += 1 }
      if let diff = cellPixelDiff {
        if !diff.isIdentical { pixelChangedCells += 1 }
        totalChangedPixels += diff.changedPixels
        maxPixelChannelDelta = max(maxPixelChannelDelta, diff.maximumChannelDelta)
      }
      if let geom = geometryComparison {
        maxBoundsDeltaPt = max(maxBoundsDeltaPt ?? 0, geom.maxAbsoluteBoundsDeltaPt)
      }
      if let colorMax = colorComparison.maxAbsoluteColorDelta {
        maxColorDelta = max(maxColorDelta ?? 0, colorMax)
      }

      cellComparisons.append(
        GalleryCellComparison(
          id: refCell.id,
          row: refCell.row,
          column: refCell.column,
          controlKind: refCell.controlKind,
          style: refCell.style,
          variant: refCell.variant,
          state: refCell.state,
          title: refCell.title,
          pixelComparisonStatus: status,
          pixelDifference: cellPixelDiff,
          geometryComparison: geometryComparison,
          colorComparison: colorComparison,
          reference: refCell,
          target: tgtCell,
          unverifiedReasons: cellUnverified,
          passed: cellPassed
        )
      )
    }

    let summary = GalleryComparisonSummary(
      totalCells: cellComparisons.count,
      passedCells: passedCount,
      failedCells: cellComparisons.count - passedCount,
      unverifiedCells: unverifiedCount,
      pixelChangedCells: sameDimensions ? pixelChangedCells : nil,
      totalChangedPixels: sameDimensions ? totalChangedPixels : nil,
      maxPixelChannelDelta: sameDimensions ? maxPixelChannelDelta : nil,
      maxAbsoluteBoundsDeltaPt: maxBoundsDeltaPt,
      maxAbsoluteColorDelta: maxColorDelta
    )

    let pagePassed =
      sameDimensions
      && pageUnverified.isEmpty
      && (wholePixelDiff?.isIdentical ?? false)
      && cellComparisons.allSatisfy(\.passed)

    let comparison = GalleryPageComparison(
      schemaVersion: 1,
      measurementBasis: GalleryPageMeasurement.pixelForegroundBasis,
      pageID: manifest.pageID,
      templateID: manifest.templateID,
      appearance: manifest.appearance,
      canvasWidthPt: manifest.canvasWidthPt,
      canvasHeightPt: manifest.canvasHeightPt,
      referenceImageWidthPx: refReport.imageWidthPx,
      referenceImageHeightPx: refReport.imageHeightPx,
      targetImageWidthPx: tgtReport.imageWidthPx,
      targetImageHeightPx: tgtReport.imageHeightPx,
      referenceScale: refReport.actualScale,
      targetScale: tgtReport.actualScale,
      referenceScaleEvidence: refReport.scaleEvidence,
      targetScaleEvidence: tgtReport.scaleEvidence,
      pixelComparisonStatus: status,
      pixelDifference: wholePixelDiff,
      options: options,
      summary: summary,
      unverifiedReasons: pageUnverified,
      passed: pagePassed,
      cells: cellComparisons
    )
    guard includeLines else { return (comparison, []) }
    let lines = try GalleryTextLines.compare(
      reference: GalleryTextLines.measure(page: refReport, bitmap: refBitmap),
      target: GalleryTextLines.measure(page: tgtReport, bitmap: tgtBitmap))
    return (comparison, lines)
  }

  // MARK: - Internal Pipeline

  static func measureWithBitmap(
    manifest: GalleryPageManifest,
    image: CGImage,
    options: GalleryMeasurementOptions
  ) throws -> (GalleryPageMeasurement, CGContext) {
    guard !image.isMask, image.width > 0, image.height > 0 else {
      throw GalleryMeasurementError.invalidImage
    }
    guard let declaredBackground = GalleryRGB(hex: manifest.backgroundHex) else {
      throw GalleryMeasurementError.invalidBackgroundHex(manifest.backgroundHex)
    }

    let resolvedScale = try resolveScale(
      manifest: manifest, imageWidth: image.width, imageHeight: image.height)
    let actualScale = resolvedScale.effectiveScale

    let mappedCells = try resolveCellPixelRects(
      manifest: manifest,
      scale: actualScale,
      derivation: resolvedScale.derivation,
      imageWidth: image.width,
      imageHeight: image.height)

    let maxCellRoundingPx = mappedCells.map(\.rounding.maxEdgeErrorPx).max() ?? 0
    let scaleEvidence = GalleryScaleEvidence(
      derivation: resolvedScale.derivation,
      horizontalScale: resolvedScale.horizontalScale,
      verticalScale: resolvedScale.verticalScale,
      effectiveScale: actualScale,
      commonScaleLowerBound: resolvedScale.commonLowerBound,
      commonScaleUpperBound: resolvedScale.commonUpperBound,
      usedManifestDisplayScale: resolvedScale.usedManifestDisplayScale,
      widthRoundingErrorPx: Double(image.width) - manifest.canvasWidthPt * actualScale,
      heightRoundingErrorPx: Double(image.height) - manifest.canvasHeightPt * actualScale,
      maxCellBoundaryRoundingErrorPx: maxCellRoundingPx,
      cellBoundaryRoundingErrorPt: maxCellRoundingPx / actualScale,
      pixelQuantizationErrorPt: 0.5 / actualScale
    )

    let fullRegion = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let bitmap: CGContext
    do {
      bitmap = try PixelMeasurements.rasterize(image, region: fullRegion)
    } catch {
      throw GalleryMeasurementError.invalidImage
    }
    guard let baseData = bitmap.data else {
      throw GalleryMeasurementError.invalidImage
    }
    let bytesPerRow = bitmap.bytesPerRow
    let baseBytes = baseData.assumingMemoryBound(to: UInt8.self)

    var pageBorderR = ByteHistogram()
    var pageBorderG = ByteHistogram()
    var pageBorderB = ByteHistogram()
    var pageOpaqueBorderPixels = 0
    var pageExpectedPolarityBorderPixels = 0
    let expectsLight = manifest.appearance == "light"

    var cellMeasurements: [GalleryCellMeasurement] = []
    cellMeasurements.reserveCapacity(manifest.cells.count)

    withExtendedLifetime(bitmap) {
      for (cell, mapped) in zip(manifest.cells, mappedCells) {
        let measured = measureCell(
          cell: cell,
          rectPx: mapped.rect,
          cellRounding: mapped.rounding,
          scale: actualScale,
          declaredBackground: declaredBackground,
          expectsLight: expectsLight,
          options: options,
          baseBytes: baseBytes,
          bytesPerRow: bytesPerRow,
          pageBorderR: &pageBorderR,
          pageBorderG: &pageBorderG,
          pageBorderB: &pageBorderB,
          pageOpaqueBorderPixels: &pageOpaqueBorderPixels,
          pageExpectedPolarityBorderPixels: &pageExpectedPolarityBorderPixels
        )
        cellMeasurements.append(measured)
      }
    }

    let observedPageBackground: GalleryRGB? =
      pageOpaqueBorderPixels > 0
      ? GalleryRGB(
        red: pageBorderR.medianByte,
        green: pageBorderG.medianByte,
        blue: pageBorderB.medianByte)
      : nil

    // Reject whole-page light/dark appearance mismatch (e.g. dark screenshot paired with light manifest).
    if let observedPageBackground, pageOpaqueBorderPixels > 0 {
      let expectedRatio = Double(pageExpectedPolarityBorderPixels) / Double(pageOpaqueBorderPixels)
      let luma = observedPageBackground.luma
      let isNeutralCanvas = observedPageBackground.chromaSpan <= 32
      let wrongPolarity = expectsLight ? (luma <= 0.4) : (luma >= 0.6)
      if wrongPolarity && isNeutralCanvas && expectedRatio < 0.05 {
        throw GalleryMeasurementError.imageBackgroundAppearanceMismatch(
          appearance: manifest.appearance,
          observedHex: observedPageBackground.hex,
          luma: luma)
      }
    }

    let measurableCount = cellMeasurements.filter(\.isMeasurable).count
    let summary = GalleryMeasurementSummary(
      totalCells: cellMeasurements.count,
      measurableCells: measurableCount,
      unmeasurableCells: cellMeasurements.count - measurableCount,
      blankCells: cellMeasurements.filter(\.isBlank).count,
      clippedCells: cellMeasurements.filter(\.isClipped).count,
      nonOpaqueCells: cellMeasurements.filter { $0.nonOpaquePixelCount > 0 }.count,
      backgroundMismatchCells: cellMeasurements.filter {
        $0.issues.contains(.backgroundMismatch)
      }.count,
      allCellsMeasurable: measurableCount == cellMeasurements.count
    )

    let report = GalleryPageMeasurement(
      schemaVersion: 1,
      measurementBasis: GalleryPageMeasurement.pixelForegroundBasis,
      verdictScope: GalleryPageMeasurement.measurabilityOnlyScope,
      pageID: manifest.pageID,
      templateID: manifest.templateID,
      title: manifest.title,
      platform: manifest.platform,
      category: manifest.category,
      appearance: manifest.appearance,
      declaredBackground: declaredBackground,
      observedPageBackground: observedPageBackground,
      canvasWidthPt: manifest.canvasWidthPt,
      canvasHeightPt: manifest.canvasHeightPt,
      imageWidthPx: image.width,
      imageHeightPx: image.height,
      manifestDisplayScale: manifest.displayScale,
      actualScale: actualScale,
      horizontalScale: resolvedScale.horizontalScale,
      verticalScale: resolvedScale.verticalScale,
      scaleEvidence: scaleEvidence,
      options: options,
      summary: summary,
      cells: cellMeasurements
    )
    return (report, bitmap)
  }

  private struct ResolvedScale {
    let effectiveScale: Double
    let horizontalScale: Double
    let verticalScale: Double
    let commonLowerBound: Double
    let commonUpperBound: Double
    let derivation: GalleryScaleDerivation
    let usedManifestDisplayScale: Bool
  }

  private static func resolveScale(
    manifest: GalleryPageManifest,
    imageWidth: Int,
    imageHeight: Int
  ) throws -> ResolvedScale {
    let wPt = manifest.canvasWidthPt
    let hPt = manifest.canvasHeightPt
    let scaleX = Double(imageWidth) / wPt
    let scaleY = Double(imageHeight) / hPt
    guard scaleX.isFinite, scaleY.isFinite, scaleX > 0, scaleY > 0 else {
      throw GalleryMeasurementError.imageAspectRatioMismatch(
        imageWidth: imageWidth, imageHeight: imageHeight,
        canvasWidthPt: wPt, canvasHeightPt: hPt)
    }

    let lowX = (Double(imageWidth) - 0.5) / wPt
    let highX = (Double(imageWidth) + 0.5) / wPt
    let lowY = (Double(imageHeight) - 0.5) / hPt
    let highY = (Double(imageHeight) + 0.5) / hPt
    let commonLow = max(lowX, lowY)
    let commonHigh = min(highX, highY)

    // 1) Exact uniform scale preserves strict integral cell bounds and zero rounding tolerance.
    if abs(scaleX - scaleY) <= 1e-6 * max(scaleX, scaleY) {
      let usedManifest =
        manifest.displayScale.map { abs($0 - scaleX) <= 1e-6 * max($0, scaleX) } ?? false
      return ResolvedScale(
        effectiveScale: scaleX,
        horizontalScale: scaleX,
        verticalScale: scaleY,
        commonLowerBound: commonLow,
        commonUpperBound: commonHigh,
        derivation: .exactUniform,
        usedManifestDisplayScale: usedManifest
      )
    }

    // 2) Fractional scale where a common scale rounds within 0.5 px per axis to both actual dimensions.
    guard commonLow > 0, commonLow <= commonHigh else {
      throw GalleryMeasurementError.imageAspectRatioMismatch(
        imageWidth: imageWidth, imageHeight: imageHeight,
        canvasWidthPt: wPt, canvasHeightPt: hPt)
    }

    // Prefer manifest.displayScale if it matches both rounded dimensions within ±0.5 px.
    if let declared = manifest.displayScale,
      abs(Double(imageWidth) - wPt * declared) <= 0.5,
      abs(Double(imageHeight) - hPt * declared) <= 0.5,
      Int((wPt * declared).rounded()) == imageWidth,
      Int((hPt * declared).rounded()) == imageHeight
    {
      return ResolvedScale(
        effectiveScale: declared,
        horizontalScale: scaleX,
        verticalScale: scaleY,
        commonLowerBound: commonLow,
        commonUpperBound: commonHigh,
        derivation: .manifestDisplayScaleRounded,
        usedManifestDisplayScale: true
      )
    }

    let midpoint = (commonLow + commonHigh) / 2.0
    guard Int((wPt * midpoint).rounded()) == imageWidth,
      Int((hPt * midpoint).rounded()) == imageHeight
    else {
      throw GalleryMeasurementError.imageAspectRatioMismatch(
        imageWidth: imageWidth, imageHeight: imageHeight,
        canvasWidthPt: wPt, canvasHeightPt: hPt)
    }
    return ResolvedScale(
      effectiveScale: midpoint,
      horizontalScale: scaleX,
      verticalScale: scaleY,
      commonLowerBound: commonLow,
      commonUpperBound: commonHigh,
      derivation: .canvasBoundsIntersectionRounded,
      usedManifestDisplayScale: false
    )
  }

  private static func resolveCellPixelRects(
    manifest: GalleryPageManifest,
    scale: Double,
    derivation: GalleryScaleDerivation,
    imageWidth: Int,
    imageHeight: Int
  ) throws -> [(rect: GalleryPixelRect, rounding: GalleryCellRoundingEvidence)] {
    if derivation == .exactUniform {
      func integral(_ value: Double) -> Int? {
        guard value.isFinite else { return nil }
        let rounded = value.rounded()
        guard abs(value - rounded) <= 1e-6 else { return nil }
        return Int(rounded)
      }

      var mapped: [(rect: GalleryPixelRect, rounding: GalleryCellRoundingEvidence)] = []
      mapped.reserveCapacity(manifest.cells.count)
      for cell in manifest.cells {
        guard let x = integral(cell.xPt * scale),
          let y = integral(cell.yPt * scale),
          let w = integral(cell.widthPt * scale),
          let h = integral(cell.heightPt * scale),
          x >= 0, y >= 0, w > 0, h > 0,
          x + w <= imageWidth, y + h <= imageHeight
        else {
          throw GalleryMeasurementError.nonIntegralCellPixelBounds(cellID: cell.id)
        }
        mapped.append((GalleryPixelRect(x: x, y: y, width: w, height: h), .exact))
      }
      return mapped
    }

    // Shared-boundary rounding guarantees gapless, non-overlapping coverage across adjacent cells.
    let xCoords = manifest.cells.flatMap { [$0.xPt, $0.xPt + $0.widthPt] }
    let yCoords = manifest.cells.flatMap { [$0.yPt, $0.yPt + $0.heightPt] }
    let xMap = buildSharedBoundaryMap(
      coordinates: xCoords, canvasSpanPt: manifest.canvasWidthPt,
      imageSpanPx: imageWidth, scale: scale)
    let yMap = buildSharedBoundaryMap(
      coordinates: yCoords, canvasSpanPt: manifest.canvasHeightPt,
      imageSpanPx: imageHeight, scale: scale)

    var mapped: [(rect: GalleryPixelRect, rounding: GalleryCellRoundingEvidence)] = []
    mapped.reserveCapacity(manifest.cells.count)
    for cell in manifest.cells {
      let x0 = lookupSharedBoundary(cell.xPt, in: xMap, scale: scale)
      let x1 = lookupSharedBoundary(cell.xPt + cell.widthPt, in: xMap, scale: scale)
      let y0 = lookupSharedBoundary(cell.yPt, in: yMap, scale: scale)
      let y1 = lookupSharedBoundary(cell.yPt + cell.heightPt, in: yMap, scale: scale)
      let w = x1 - x0
      let h = y1 - y0
      guard x0 >= 0, y0 >= 0, w > 0, h > 0, x1 <= imageWidth, y1 <= imageHeight else {
        throw GalleryMeasurementError.nonIntegralCellPixelBounds(cellID: cell.id)
      }
      let minXErr = Double(x0) - cell.xPt * scale
      let minYErr = Double(y0) - cell.yPt * scale
      let maxXErr = Double(x1) - (cell.xPt + cell.widthPt) * scale
      let maxYErr = Double(y1) - (cell.yPt + cell.heightPt) * scale
      let maxEdgeErr = max(max(abs(minXErr), abs(minYErr)), max(abs(maxXErr), abs(maxYErr)))
      let rounding = GalleryCellRoundingEvidence(
        minXErrorPx: minXErr,
        minYErrorPx: minYErr,
        maxXErrorPx: maxXErr,
        maxYErrorPx: maxYErr,
        maxEdgeErrorPx: maxEdgeErr,
        maxEdgeErrorPt: maxEdgeErr / scale,
        widthErrorPt: Double(w) / scale - cell.widthPt,
        heightErrorPt: Double(h) / scale - cell.heightPt
      )
      mapped.append((GalleryPixelRect(x: x0, y: y0, width: w, height: h), rounding))
    }
    return mapped
  }

  private static func buildSharedBoundaryMap(
    coordinates: [Double],
    canvasSpanPt: Double,
    imageSpanPx: Int,
    scale: Double
  ) -> [(coord: Double, pixel: Int)] {
    let sorted = coordinates.sorted()
    var map: [(coord: Double, pixel: Int)] = []
    for value in sorted {
      if let last = map.last, abs(value - last.coord) <= 1e-9 { continue }
      let px: Int
      if abs(value) <= 1e-9 {
        px = 0
      } else if abs(value - canvasSpanPt) <= 1e-9 {
        px = imageSpanPx
      } else {
        px = Int((value * scale).rounded())
      }
      map.append((coord: value, pixel: px))
    }
    return map
  }

  private static func lookupSharedBoundary(
    _ value: Double,
    in map: [(coord: Double, pixel: Int)],
    scale: Double
  ) -> Int {
    for entry in map where abs(entry.coord - value) <= 1e-9 {
      return entry.pixel
    }
    return Int((value * scale).rounded())
  }

  private static func measureCell(
    cell: GalleryCellManifest,
    rectPx: GalleryPixelRect,
    cellRounding: GalleryCellRoundingEvidence,
    scale: Double,
    declaredBackground: GalleryRGB,
    expectsLight: Bool,
    options: GalleryMeasurementOptions,
    baseBytes: UnsafePointer<UInt8>,
    bytesPerRow: Int,
    pageBorderR: inout ByteHistogram,
    pageBorderG: inout ByteHistogram,
    pageBorderB: inout ByteHistogram,
    pageOpaqueBorderPixels: inout Int,
    pageExpectedPolarityBorderPixels: inout Int
  ) -> GalleryCellMeasurement {
    let w = rectPx.width
    let h = rectPx.height
    let totalPixels = w * h
    let bgR = Int(declaredBackground.red)
    let bgG = Int(declaredBackground.green)
    let bgB = Int(declaredBackground.blue)
    let fgThreshold = options.foregroundDeltaThreshold

    var nonOpaqueCount = 0
    var transparentCount = 0

    var borderR = ByteHistogram()
    var borderG = ByteHistogram()
    var borderB = ByteHistogram()
    var borderTotal = 0
    var borderUniformCount = 0
    var borderForegroundCount = 0

    var fgCount = 0
    var fgDeltaSum = 0
    var maxFgDelta = 0
    var contrastLeft = w, contrastTop = h, contrastRight = 0, contrastBottom = 0
    var minX = w
    var minY = h
    var maxX = 0
    var maxY = 0
    var inkWeightedX = 0.0
    var inkWeightedY = 0.0
    var fgHistR = ByteHistogram()
    var fgHistG = ByteHistogram()
    var fgHistB = ByteHistogram()

    for y in 0..<h {
      let rowPtr = baseBytes.advanced(by: (rectPx.y + y) * bytesPerRow + rectPx.x * 4)
      let onHorizontalEdge = (y == 0 || y == h - 1)
      for x in 0..<w {
        let p = rowPtr.advanced(by: x * 4)
        let r = p[0]
        let g = p[1]
        let b = p[2]
        let a = p[3]
        let onBorder = onHorizontalEdge || x == 0 || x == w - 1
        if onBorder { borderTotal += 1 }

        if a < 255 {
          nonOpaqueCount += 1
          if a == 0 { transparentCount += 1 }
          continue
        }

        let delta = max(abs(Int(r) - bgR), max(abs(Int(g) - bgG), abs(Int(b) - bgB)))

        if onBorder {
          borderR.add(r)
          borderG.add(g)
          borderB.add(b)
          pageBorderR.add(r)
          pageBorderG.add(g)
          pageBorderB.add(b)
          pageOpaqueBorderPixels += 1
          let luma2550000 = 2126 * Int(r) + 7152 * Int(g) + 722 * Int(b)
          if expectsLight ? (luma2550000 >= 1_275_000) : (luma2550000 <= 1_275_000) {
            pageExpectedPolarityBorderPixels += 1
          }
          if delta < fgThreshold {
            borderUniformCount += 1
          } else {
            borderForegroundCount += 1
          }
        }

        if delta >= fgThreshold {
          fgCount += 1
          fgDeltaSum += delta
          if delta > options.backgroundDeltaThreshold {
            contrastLeft = min(contrastLeft, x)
            contrastTop = min(contrastTop, y)
            contrastRight = max(contrastRight, x + 1)
            contrastBottom = max(contrastBottom, y + 1)
          }
          if delta > maxFgDelta { maxFgDelta = delta }
          if x < minX { minX = x }
          if y < minY { minY = y }
          if x + 1 > maxX { maxX = x + 1 }
          if y + 1 > maxY { maxY = y + 1 }
          let weight = Double(delta)
          inkWeightedX += (Double(x) + 0.5) * weight
          inkWeightedY += (Double(y) + 0.5) * weight
          fgHistR.add(r)
          fgHistG.add(g)
          fgHistB.add(b)
        }
      }
    }

    let centerPtr = baseBytes.advanced(
      by: (rectPx.y + h / 2) * bytesPerRow + (rectPx.x + w / 2) * 4)
    let cellCenterColor: GalleryRGB? =
      centerPtr[3] == 255
      ? GalleryRGB(red: centerPtr[0], green: centerPtr[1], blue: centerPtr[2])
      : nil

    let observedBackground: GalleryRGB? =
      borderR.count > 0
      ? GalleryRGB(red: borderR.medianByte, green: borderG.medianByte, blue: borderB.medianByte)
      : nil
    let backgroundDeltaMax = observedBackground?.maxChannelDelta(to: declaredBackground)
    let borderUniformRatio = borderTotal > 0 ? Double(borderUniformCount) / Double(borderTotal) : 0

    var clippedEdges: [GalleryEdge] = []
    let foreground: GalleryForegroundMeasurement?
    if fgCount > 0 {
      if minY == 0 { clippedEdges.append(.top) }
      if minX == 0 { clippedEdges.append(.left) }
      if maxY == h { clippedEdges.append(.bottom) }
      if maxX == w { clippedEdges.append(.right) }

      let fgW = maxX - minX
      let fgH = maxY - minY
      let pixelBoundsInCell = GalleryPixelRect(x: minX, y: minY, width: fgW, height: fgH)
      let pixelBoundsInCanvas = GalleryPixelRect(
        x: rectPx.x + minX, y: rectPx.y + minY, width: fgW, height: fgH)
      let boundsPtInCell = GalleryRect(
        x: Double(minX) / scale, y: Double(minY) / scale,
        width: Double(fgW) / scale, height: Double(fgH) / scale)
      let boundsPtInCanvas = GalleryRect(
        x: Double(rectPx.x + minX) / scale, y: Double(rectPx.y + minY) / scale,
        width: Double(fgW) / scale, height: Double(fgH) / scale)

      let insetsPx = GalleryEdgeInsetsPx(
        top: minY, left: minX, bottom: h - maxY, right: w - maxX)
      let insetsPt = GalleryEdgeInsetsPt(
        top: Double(insetsPx.top) / scale,
        left: Double(insetsPx.left) / scale,
        bottom: Double(insetsPx.bottom) / scale,
        right: Double(insetsPx.right) / scale)

      let cellCenterX = Double(w) / 2.0
      let cellCenterY = Double(h) / 2.0
      let boxCenterDxPx = Double(minX + maxX) / 2.0 - cellCenterX
      let boxCenterDyPx = Double(minY + maxY) / 2.0 - cellCenterY
      let inkDxPx = inkWeightedX / Double(fgDeltaSum) - cellCenterX
      let inkDyPx = inkWeightedY / Double(fgDeltaSum) - cellCenterY

      let effectiveInkPx2 = Double(fgDeltaSum) / 255.0
      let effectiveInkPt2 = effectiveInkPx2 / (scale * scale)

      let representativeColor = GalleryRGB(
        red: fgHistR.medianByte, green: fgHistG.medianByte, blue: fgHistB.medianByte)

      let fgCenterColor = sampleOpaqueMedian(
        baseBytes: baseBytes,
        bytesPerRow: bytesPerRow,
        originX: rectPx.x,
        originY: rectPx.y,
        minX: max(minX, (minX + maxX) / 2 - 1),
        maxX: min(maxX, (minX + maxX) / 2 + 2),
        minY: max(minY, (minY + maxY) / 2 - 1),
        maxY: min(maxY, (minY + maxY) / 2 + 2))

      let peakThreshold = max(fgThreshold, (maxFgDelta + 1) / 2)
      let peakContrastColor: GalleryRGB
      if peakThreshold <= fgThreshold {
        peakContrastColor = representativeColor
      } else {
        peakContrastColor = samplePeakForegroundMedian(
          baseBytes: baseBytes,
          bytesPerRow: bytesPerRow,
          originX: rectPx.x,
          originY: rectPx.y,
          minX: minX,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          bgR: bgR,
          bgG: bgG,
          bgB: bgB,
          threshold: peakThreshold) ?? representativeColor
      }

      foreground = GalleryForegroundMeasurement(
        pixelBoundsInCell: pixelBoundsInCell,
        pixelBoundsInCanvas: pixelBoundsInCanvas,
        boundsPtInCell: boundsPtInCell,
        boundsPtInCanvas: boundsPtInCanvas,
        contrastBoundsPtInCell: contrastLeft < contrastRight
          ? GalleryRect(
            x: Double(contrastLeft) / scale, y: Double(contrastTop) / scale,
            width: Double(contrastRight - contrastLeft) / scale,
            height: Double(contrastBottom - contrastTop) / scale)
          : nil,
        insetsPx: insetsPx,
        insetsPt: insetsPt,
        centerOffsetPx: GalleryOffset(dx: boxCenterDxPx, dy: boxCenterDyPx),
        centerOffsetPt: GalleryOffset(dx: boxCenterDxPx / scale, dy: boxCenterDyPx / scale),
        inkCentroidOffsetPx: GalleryOffset(dx: inkDxPx, dy: inkDyPx),
        inkCentroidOffsetPt: GalleryOffset(dx: inkDxPx / scale, dy: inkDyPx / scale),
        foregroundPixelCount: fgCount,
        foregroundCoverageRatio: Double(fgCount) / Double(totalPixels),
        effectiveInkAreaPx2: effectiveInkPx2,
        effectiveInkAreaPt2: effectiveInkPt2,
        effectiveInkDensity: effectiveInkPx2 / Double(totalPixels),
        meanForegroundDelta: Double(fgDeltaSum) / Double(fgCount),
        maxForegroundDelta: maxFgDelta,
        foregroundCenterColor: fgCenterColor,
        representativeColor: representativeColor,
        peakContrastColor: peakContrastColor
      )
    } else {
      foreground = nil
    }

    var issues: [GalleryCellIssue] = []
    if nonOpaqueCount > 0 {
      issues.append(.nonOpaquePixels)
      if transparentCount == totalPixels {
        issues.append(.fullyTransparent)
      }
    }
    if fgCount == 0 {
      issues.append(.blankCell)
    }
    if !clippedEdges.isEmpty {
      issues.append(.edgeClipped)
    }
    if let delta = backgroundDeltaMax, delta > options.backgroundDeltaThreshold {
      issues.append(.backgroundMismatch)
    }
    issues.sort { $0.rawValue < $1.rawValue }

    return GalleryCellMeasurement(
      id: cell.id,
      row: cell.row,
      column: cell.column,
      controlKind: cell.controlKind,
      style: cell.style,
      variant: cell.variant,
      state: cell.state,
      title: cell.title,
      measurementBasis: GalleryPageMeasurement.pixelForegroundBasis,
      cellRectPt: GalleryRect(
        x: cell.xPt, y: cell.yPt, width: cell.widthPt, height: cell.heightPt),
      cellRectPx: rectPx,
      cellRounding: cellRounding,
      declaredBackground: declaredBackground,
      observedBackground: observedBackground,
      backgroundDeltaMax: backgroundDeltaMax,
      backgroundBorderUniformRatio: borderUniformRatio,
      cellCenterColor: cellCenterColor,
      totalPixelCount: totalPixels,
      nonOpaquePixelCount: nonOpaqueCount,
      transparentPixelCount: transparentCount,
      opaqueRatio: Double(totalPixels - nonOpaqueCount) / Double(totalPixels),
      borderForegroundPixelCount: borderForegroundCount,
      clippedEdges: clippedEdges,
      isClipped: !clippedEdges.isEmpty,
      isBlank: fgCount == 0,
      foreground: foreground,
      isMeasurable: issues.isEmpty,
      issues: issues
    )
  }

  private static func sampleOpaqueMedian(
    baseBytes: UnsafePointer<UInt8>,
    bytesPerRow: Int,
    originX: Int,
    originY: Int,
    minX: Int,
    maxX: Int,
    minY: Int,
    maxY: Int
  ) -> GalleryRGB? {
    guard minX < maxX, minY < maxY else { return nil }
    var hr = ByteHistogram()
    var hg = ByteHistogram()
    var hb = ByteHistogram()
    for y in minY..<maxY {
      let rowPtr = baseBytes.advanced(by: (originY + y) * bytesPerRow + originX * 4)
      for x in minX..<maxX {
        let p = rowPtr.advanced(by: x * 4)
        if p[3] == 255 {
          hr.add(p[0])
          hg.add(p[1])
          hb.add(p[2])
        }
      }
    }
    guard hr.count > 0 else { return nil }
    return GalleryRGB(red: hr.medianByte, green: hg.medianByte, blue: hb.medianByte)
  }

  private static func samplePeakForegroundMedian(
    baseBytes: UnsafePointer<UInt8>,
    bytesPerRow: Int,
    originX: Int,
    originY: Int,
    minX: Int,
    maxX: Int,
    minY: Int,
    maxY: Int,
    bgR: Int,
    bgG: Int,
    bgB: Int,
    threshold: Int
  ) -> GalleryRGB? {
    var hr = ByteHistogram()
    var hg = ByteHistogram()
    var hb = ByteHistogram()
    for y in minY..<maxY {
      let rowPtr = baseBytes.advanced(by: (originY + y) * bytesPerRow + originX * 4)
      for x in minX..<maxX {
        let p = rowPtr.advanced(by: x * 4)
        guard p[3] == 255 else { continue }
        let delta = max(abs(Int(p[0]) - bgR), max(abs(Int(p[1]) - bgG), abs(Int(p[2]) - bgB)))
        if delta >= threshold {
          hr.add(p[0])
          hg.add(p[1])
          hb.add(p[2])
        }
      }
    }
    guard hr.count > 0 else { return nil }
    return GalleryRGB(red: hr.medianByte, green: hg.medianByte, blue: hb.medianByte)
  }

  private static func bitmapDifference(
    left: CGContext,
    right: CGContext,
    region: GalleryPixelRect
  ) throws -> PixelDifference {
    guard left.width == right.width, left.height == right.height else {
      throw ParityError.imageSizeMismatch
    }
    guard let leftData = left.data, let rightData = right.data else {
      throw PixelMeasurements.MeasurementError.imageConversionFailed
    }
    let leftBytes = leftData.assumingMemoryBound(to: UInt8.self)
    let rightBytes = rightData.assumingMemoryBound(to: UInt8.self)
    let leftStride = left.bytesPerRow
    let rightStride = right.bytesPerRow
    let w = region.width
    let h = region.height

    var count = 0
    var peak = 0
    var sum = 0
    var minX = w
    var minY = h
    var maxX = 0
    var maxY = 0

    withExtendedLifetime((left, right)) {
      for y in 0..<h {
        let lRow = leftBytes.advanced(by: (region.y + y) * leftStride + region.x * 4)
        let rRow = rightBytes.advanced(by: (region.y + y) * rightStride + region.x * 4)
        for x in 0..<w {
          let p = lRow.advanced(by: x * 4)
          let q = rRow.advanced(by: x * 4)
          let delta = max(
            max(abs(Int(p[0]) - Int(q[0])), abs(Int(p[1]) - Int(q[1]))),
            max(abs(Int(p[2]) - Int(q[2])), abs(Int(p[3]) - Int(q[3]))))
          if delta == 0 { continue }
          count += 1
          sum += delta
          if delta > peak { peak = delta }
          if x < minX { minX = x }
          if y < minY { minY = y }
          if x + 1 > maxX { maxX = x + 1 }
          if y + 1 > maxY { maxY = y + 1 }
        }
      }
    }

    return PixelDifference(
      width: w,
      height: h,
      changedPixels: count,
      maximumChannelDelta: peak,
      meanMaximumChannelDelta: Double(sum) / Double(w * h),
      changedBounds: count == 0
        ? nil
        : CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
  }

  private static func compareGeometry(
    reference: GalleryForegroundMeasurement?,
    target: GalleryForegroundMeasurement?
  ) -> GalleryGeometryComparison? {
    guard let a = reference, let b = target else { return nil }
    let dx = b.boundsPtInCell.x - a.boundsPtInCell.x
    let dy = b.boundsPtInCell.y - a.boundsPtInCell.y
    let dw = b.boundsPtInCell.width - a.boundsPtInCell.width
    let dh = b.boundsPtInCell.height - a.boundsPtInCell.height
    let contrastDelta: GalleryOffset?
    if let ref = a.contrastBoundsPtInCell, let tgt = b.contrastBoundsPtInCell {
      contrastDelta = GalleryOffset(
        dx: tgt.x - ref.x + (tgt.width - ref.width) / 2,
        dy: tgt.y - ref.y + (tgt.height - ref.height) / 2)
    } else {
      contrastDelta = nil
    }
    return GalleryGeometryComparison(
      xPtDelta: dx,
      yPtDelta: dy,
      widthPtDelta: dw,
      heightPtDelta: dh,
      centerOffsetXPtDelta: b.centerOffsetPt.dx - a.centerOffsetPt.dx,
      centerOffsetYPtDelta: b.centerOffsetPt.dy - a.centerOffsetPt.dy,
      contrastCenterDeltaPt: contrastDelta,
      inkCentroidOffsetXPtDelta: b.inkCentroidOffsetPt.dx - a.inkCentroidOffsetPt.dx,
      inkCentroidOffsetYPtDelta: b.inkCentroidOffsetPt.dy - a.inkCentroidOffsetPt.dy,
      insetTopPtDelta: b.insetsPt.top - a.insetsPt.top,
      insetLeftPtDelta: b.insetsPt.left - a.insetsPt.left,
      insetBottomPtDelta: b.insetsPt.bottom - a.insetsPt.bottom,
      insetRightPtDelta: b.insetsPt.right - a.insetsPt.right,
      maxAbsoluteBoundsDeltaPt: max(max(abs(dx), abs(dy)), max(abs(dw), abs(dh))),
      effectiveInkAreaPt2Delta: b.effectiveInkAreaPt2 - a.effectiveInkAreaPt2,
      effectiveInkDensityDelta: b.effectiveInkDensity - a.effectiveInkDensity,
      foregroundCoverageRatioDelta: b.foregroundCoverageRatio - a.foregroundCoverageRatio
    )
  }

  private static func compareColors(
    reference: GalleryCellMeasurement,
    target: GalleryCellMeasurement
  ) -> GalleryColorComparison {
    func delta(_ lhs: GalleryRGB?, _ rhs: GalleryRGB?) -> GalleryRGBDelta? {
      guard let lhs, let rhs else { return nil }
      return GalleryRGBDelta(reference: lhs, target: rhs)
    }

    let bg = delta(reference.observedBackground, target.observedBackground)
    let cellCenter = delta(reference.cellCenterColor, target.cellCenterColor)
    let fgCenter = delta(
      reference.foreground?.foregroundCenterColor, target.foreground?.foregroundCenterColor)
    let rep = delta(
      reference.foreground?.representativeColor, target.foreground?.representativeColor)
    let peak = delta(
      reference.foreground?.peakContrastColor, target.foreground?.peakContrastColor)

    let maxDelta = [bg, cellCenter, fgCenter, rep, peak]
      .compactMap { $0?.maxAbsoluteDelta }
      .max()

    return GalleryColorComparison(
      observedBackgroundDelta: bg,
      cellCenterColorDelta: cellCenter,
      foregroundCenterColorDelta: fgCenter,
      representativeColorDelta: rep,
      peakContrastColorDelta: peak,
      maxAbsoluteColorDelta: maxDelta
    )
  }

  private struct ByteHistogram {
    private var bins = [Int](repeating: 0, count: 256)
    private(set) var count = 0

    mutating func add(_ sample: UInt8) {
      bins[Int(sample)] += 1
      count += 1
    }

    private func value(at rank: Int) -> UInt8 {
      var remaining = rank
      for value in 0..<256 {
        let frequency = bins[value]
        if remaining < frequency { return UInt8(value) }
        remaining -= frequency
      }
      preconditionFailure("Sample rank outside histogram")
    }

    var medianByte: UInt8 {
      let lo = Int(value(at: (count - 1) / 2))
      let hi = Int(value(at: count / 2))
      return UInt8((lo + hi + 1) / 2)
    }
  }
}
