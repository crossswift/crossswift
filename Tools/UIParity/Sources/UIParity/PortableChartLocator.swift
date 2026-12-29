import CoreGraphics
import Foundation
import ImageIO

// MARK: - Options & Diagnostics

/// Configuration for locating the PortableGalleryView 304x672 pt chart between two 304x2 pt #E11DEC bars.
/// Tolerances apply strictly to marker detection and never alter downstream pixel comparison rules.
public struct PortableChartLocatorOptions: Codable, Equatable, Hashable, Sendable {
  public let expectedCanvasWidthPt: Double
  public let expectedCanvasHeightPt: Double
  public let expectedMarkerHeightPt: Double
  public let markerColor: GalleryRGB
  /// Maximum per-channel sRGB delta (0...120) allowed for color-managed marker pixels.
  public let colorTolerance: Int
  /// Maximum edge/size rounding tolerance in physical pixels (0...4) for fractional display scales.
  public let maxRoundingPx: Double
  /// Minimum contiguous horizontal pixel run length considered as a candidate calibration bar.
  public let minMarkerWidthPx: Int
  /// Minimum fraction of pixels inside a candidate bar rect that must match the marker color.
  public let minMarkerFillRatio: Double

  public static let defaultMarkerColor = GalleryRGB(red: 225, green: 29, blue: 236)

  public init(
    expectedCanvasWidthPt: Double = 304,
    expectedCanvasHeightPt: Double = 672,
    expectedMarkerHeightPt: Double = 2,
    markerColor: GalleryRGB = PortableChartLocatorOptions.defaultMarkerColor,
    colorTolerance: Int = 40,
    maxRoundingPx: Double = 2.0,
    minMarkerWidthPx: Int = 32,
    minMarkerFillRatio: Double = 0.95
  ) {
    self.expectedCanvasWidthPt = expectedCanvasWidthPt
    self.expectedCanvasHeightPt = expectedCanvasHeightPt
    self.expectedMarkerHeightPt = expectedMarkerHeightPt
    self.markerColor = markerColor
    self.colorTolerance = colorTolerance
    self.maxRoundingPx = maxRoundingPx
    self.minMarkerWidthPx = minMarkerWidthPx
    self.minMarkerFillRatio = minMarkerFillRatio
  }

  func validate() throws {
    guard expectedCanvasWidthPt.isFinite, expectedCanvasWidthPt > 0,
      expectedCanvasHeightPt.isFinite, expectedCanvasHeightPt > 0,
      expectedMarkerHeightPt.isFinite, expectedMarkerHeightPt > 0
    else {
      throw PortableChartLocatorError.invalidOptions("expected dimensions must be finite and positive")
    }
    guard (0...120).contains(colorTolerance) else {
      throw PortableChartLocatorError.invalidOptions("colorTolerance must be in 0...120")
    }
    guard maxRoundingPx.isFinite, (0...4).contains(maxRoundingPx) else {
      throw PortableChartLocatorError.invalidOptions("maxRoundingPx must be in 0...4")
    }
    guard minMarkerWidthPx >= 1 else {
      throw PortableChartLocatorError.invalidOptions("minMarkerWidthPx must be >= 1")
    }
    guard minMarkerFillRatio.isFinite, minMarkerFillRatio > 0, minMarkerFillRatio <= 1 else {
      throw PortableChartLocatorError.invalidOptions("minMarkerFillRatio must be in (0, 1]")
    }
  }
}

public struct PortableChartMarkerEvidence: Codable, Equatable, Sendable {
  public let rectPx: GalleryPixelRect
  public let matchedPixels: Int
  public let fillRatio: Double
  public let meanColorDelta: Double
  public let maxColorDelta: Int
  public let rowWidthSpreadPx: Int
}

public struct PortableChartEvidence: Codable, Equatable, Sendable {
  public let topMarker: PortableChartMarkerEvidence
  public let bottomMarker: PortableChartMarkerEvidence
  public let horizontalOriginDeltaPx: Int
  public let horizontalWidthDeltaPx: Int
  public let markerHeightDeltaPx: Int
  public let expectedCanvasHeightAtHorizontalScalePx: Double
  public let canvasHeightErrorPx: Double
  public let expectedMarkerHeightPx: Double
  public let topMarkerHeightErrorPx: Double
  public let bottomMarkerHeightErrorPx: Double
  public let scaleRelativeDelta: Double
  public let candidateBarCount: Int
}

/// Verified top-left pixel coordinates and scales of one PortableGalleryView chart canvas.
public struct PortableChartLocation: Codable, Equatable, Sendable {
  public static let topLeftOrigin = "top-left-px"

  public let schemaVersion: Int
  public let coordinateOrigin: String
  public let imageWidthPx: Int
  public let imageHeightPx: Int
  public let expectedCanvasWidthPt: Double
  public let expectedCanvasHeightPt: Double
  public let expectedMarkerHeightPt: Double
  public let markerHex: String
  public let canvasRectPx: GalleryPixelRect
  public let topMarkerRectPx: GalleryPixelRect
  public let bottomMarkerRectPx: GalleryPixelRect
  public let horizontalScale: Double
  public let verticalScale: Double
  public let effectiveScale: Double
  public let evidence: PortableChartEvidence

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted { formatting.insert(.prettyPrinted) }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }
}

public enum PortableChartLocatorError: Error, Equatable, Sendable, CustomStringConvertible {
  case invalidOptions(String)
  case invalidImage
  case noMarkersFound
  case missingMarker(foundCount: Int)
  case truncatedMarker(edge: String, markerRectPx: GalleryPixelRect, expectedHeightPx: Double)
  case misalignedMarkers(candidateCount: Int)
  case aspectRatioMismatch(
    horizontalScale: Double, verticalScale: Double, canvasWidthPx: Int, canvasHeightPx: Int)
  case invalidMarkerHeight(topHeightPx: Int, bottomHeightPx: Int, expectedHeightPx: Double)
  case ambiguousMultipleCharts(matchCount: Int)
  case unexpectedExtraMarkers(extraCount: Int)
  case cropFailed(GalleryPixelRect)
  case outputFileAlreadyExists(String)
  case pngEncodingFailed

  public var code: String {
    switch self {
    case .invalidOptions: return "invalid-options"
    case .invalidImage: return "invalid-image"
    case .noMarkersFound: return "no-markers-found"
    case .missingMarker: return "missing-marker"
    case .truncatedMarker: return "truncated-marker"
    case .misalignedMarkers: return "misaligned-markers"
    case .aspectRatioMismatch: return "aspect-ratio-mismatch"
    case .invalidMarkerHeight: return "invalid-marker-height"
    case .ambiguousMultipleCharts: return "ambiguous-multiple-charts"
    case .unexpectedExtraMarkers: return "unexpected-extra-markers"
    case .cropFailed: return "crop-failed"
    case .outputFileAlreadyExists: return "output-file-already-exists"
    case .pngEncodingFailed: return "png-encoding-failed"
    }
  }

  public var description: String {
    switch self {
    case .invalidOptions(let detail):
      return "Invalid portable chart locator options: \(detail)"
    case .invalidImage:
      return "Image is empty, masked, or cannot be rasterized to sRGB"
    case .noMarkersFound:
      return "No calibration markers matching #E11DEC were found in the screenshot"
    case .missingMarker(let foundCount):
      return "Expected both top and bottom calibration markers, found only \(foundCount)"
    case .truncatedMarker(let edge, let rect, let expected):
      return "Calibration marker at \(edge) edge (\(rect.x),\(rect.y) \(rect.width)x\(rect.height) px) is truncated (expected height ~\(expected) px)"
    case .misalignedMarkers(let count):
      return "Found \(count) candidate marker bars, but none form a horizontally aligned top/bottom pair"
    case .aspectRatioMismatch(let hs, let vs, let w, let h):
      return "Marker pair canvas \(w)x\(h) px has mismatched scales (horizontal=\(hs), vertical=\(vs))"
    case .invalidMarkerHeight(let topH, let bottomH, let expected):
      return "Calibration marker heights (top=\(topH) px, bottom=\(bottomH) px) do not match expected ~\(expected) px"
    case .ambiguousMultipleCharts(let count):
      return "Ambiguous screenshot: found \(count) matching chart marker pairs (multiple windows/charts)"
    case .unexpectedExtraMarkers(let count):
      return "Ambiguous screenshot: found \(count) extra unmatched calibration marker bar(s)"
    case .cropFailed(let rect):
      return "Failed to crop lossless canvas rect \(rect.x),\(rect.y) \(rect.width)x\(rect.height) px"
    case .outputFileAlreadyExists(let path):
      return "Refusing to overwrite existing output file: \(path)"
    case .pngEncodingFailed:
      return "Failed to encode cropped CGImage as lossless PNG"
    }
  }
}

public struct PortableChartErrorDetail: Codable, Equatable, Sendable {
  public let code: String
  public let message: String

  public init(code: String, message: String) {
    self.code = code
    self.message = message
  }

  public init(_ error: PortableChartLocatorError) {
    self.code = error.code
    self.message = error.description
  }
}

/// Structured report emitted by `crossuiparity gallery locate`, carrying either location+evidence or error details.
public struct PortableChartLocateReport: Codable, Equatable, Sendable {
  public let schemaVersion: Int
  public let coordinateOrigin: String
  public let located: Bool
  public let imageWidthPx: Int
  public let imageHeightPx: Int
  public let canvasRectPx: GalleryPixelRect?
  public let topMarkerRectPx: GalleryPixelRect?
  public let bottomMarkerRectPx: GalleryPixelRect?
  public let horizontalScale: Double?
  public let verticalScale: Double?
  public let effectiveScale: Double?
  public let evidence: PortableChartEvidence?
  public let error: PortableChartErrorDetail?

  private enum CodingKeys: String, CodingKey {
    case schemaVersion, coordinateOrigin, located
    case imageWidthPx, imageHeightPx
    case canvasRectPx, topMarkerRectPx, bottomMarkerRectPx
    case horizontalScale, verticalScale, effectiveScale
    case evidence, error
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(coordinateOrigin, forKey: .coordinateOrigin)
    try container.encode(located, forKey: .located)
    try container.encode(imageWidthPx, forKey: .imageWidthPx)
    try container.encode(imageHeightPx, forKey: .imageHeightPx)
    try container.encode(canvasRectPx, forKey: .canvasRectPx)
    try container.encode(topMarkerRectPx, forKey: .topMarkerRectPx)
    try container.encode(bottomMarkerRectPx, forKey: .bottomMarkerRectPx)
    try container.encode(horizontalScale, forKey: .horizontalScale)
    try container.encode(verticalScale, forKey: .verticalScale)
    try container.encode(effectiveScale, forKey: .effectiveScale)
    try container.encode(evidence, forKey: .evidence)
    try container.encode(error, forKey: .error)
  }

  public func jsonData(prettyPrinted: Bool = true) throws -> Data {
    let encoder = JSONEncoder()
    var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if prettyPrinted { formatting.insert(.prettyPrinted) }
    encoder.outputFormatting = formatting
    return try encoder.encode(self)
  }
}

// MARK: - Locator & Lossless Extractor

public enum PortableChartLocator {
  /// Strictly locates a unique PortableGalleryView chart canvas bounded by top/bottom #E11DEC markers.
  /// Rejects missing, truncated, misaligned, aspect-mismatched, or duplicate/ambiguous markers without guessing.
  public static func locate(
    in image: CGImage,
    options: PortableChartLocatorOptions = .init()
  ) throws -> PortableChartLocation {
    try options.validate()
    guard !image.isMask, image.width > 0, image.height > 0 else {
      throw PortableChartLocatorError.invalidImage
    }

    let fullRegion = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let bitmap: CGContext
    do {
      bitmap = try PixelMeasurements.rasterize(image, region: fullRegion)
    } catch {
      throw PortableChartLocatorError.invalidImage
    }
    guard let baseData = bitmap.data else {
      throw PortableChartLocatorError.invalidImage
    }

    let bars = withExtendedLifetime(bitmap) {
      detectMarkerBars(
        baseBytes: baseData.assumingMemoryBound(to: UInt8.self),
        bytesPerRow: bitmap.bytesPerRow,
        width: image.width,
        height: image.height,
        options: options
      )
    }

    guard !bars.isEmpty else {
      throw PortableChartLocatorError.noMarkersFound
    }
    guard bars.count >= 2 else {
      throw PortableChartLocatorError.missingMarker(foundCount: bars.count)
    }

    let maxAlignDelta = Int(options.maxRoundingPx.rounded(.up))
    let maxMarkerHeightError = min(options.maxRoundingPx, 1.5)
    let expectedW = options.expectedCanvasWidthPt
    let expectedH = options.expectedCanvasHeightPt
    let expectedBarH = options.expectedMarkerHeightPt

    var validMatches: [(topIndex: Int, bottomIndex: Int, location: PortableChartLocation)] = []
    var firstTruncationError: PortableChartLocatorError?
    var firstHeightError: PortableChartLocatorError?
    var firstAspectError: PortableChartLocatorError?

    for i in 0..<bars.count {
      let top = bars[i]
      for j in (i + 1)..<bars.count {
        let bottom = bars[j]
        guard bottom.rectPx.y > top.rectPx.maxY else { continue }

        let originDelta = abs(top.rectPx.x - bottom.rectPx.x)
        let rightDelta = abs(top.rectPx.maxX - bottom.rectPx.maxX)
        let widthDelta = abs(top.rectPx.width - bottom.rectPx.width)
        guard originDelta <= maxAlignDelta, rightDelta <= maxAlignDelta, widthDelta <= maxAlignDelta
        else { continue }

        let canvasX = max(top.rectPx.x, bottom.rectPx.x)
        let canvasMaxX = min(top.rectPx.maxX, bottom.rectPx.maxX)
        let canvasW = canvasMaxX - canvasX
        let canvasY = top.rectPx.maxY
        let canvasH = bottom.rectPx.y - canvasY
        guard canvasW > 0, canvasH > 0 else { continue }

        let horizontalScale = Double(canvasW) / expectedW
        let verticalScale = Double(canvasH) / expectedH

        // Common uniform scale interval allowing up to `maxRoundingPx` rounding on width & height.
        let sLowW = max(0, Double(canvasW) - options.maxRoundingPx) / expectedW
        let sHighW = (Double(canvasW) + options.maxRoundingPx) / expectedW
        let sLowH = max(0, Double(canvasH) - options.maxRoundingPx) / expectedH
        let sHighH = (Double(canvasH) + options.maxRoundingPx) / expectedH
        let commonLow = max(sLowW, sLowH)
        let commonHigh = min(sHighW, sHighH)

        guard commonLow <= commonHigh else {
          if firstAspectError == nil {
            firstAspectError = .aspectRatioMismatch(
              horizontalScale: horizontalScale,
              verticalScale: verticalScale,
              canvasWidthPx: canvasW,
              canvasHeightPx: canvasH
            )
          }
          continue
        }

        let effectiveScale = (commonLow + commonHigh) / 2.0
        let expectedMarkerHeightPx = expectedBarH * effectiveScale
        let topHeightError = abs(Double(top.rectPx.height) - expectedMarkerHeightPx)
        let bottomHeightError = abs(Double(bottom.rectPx.height) - expectedMarkerHeightPx)
        let markerHeightDelta = abs(top.rectPx.height - bottom.rectPx.height)

        // Reject markers truncated at outer image boundaries.
        if top.rectPx.y == 0 && Double(top.rectPx.height) < expectedMarkerHeightPx - 0.5 {
          if firstTruncationError == nil {
            firstTruncationError = .truncatedMarker(
              edge: "top", markerRectPx: top.rectPx, expectedHeightPx: expectedMarkerHeightPx)
          }
          continue
        }
        if bottom.rectPx.maxY == image.height
          && Double(bottom.rectPx.height) < expectedMarkerHeightPx - 0.5
        {
          if firstTruncationError == nil {
            firstTruncationError = .truncatedMarker(
              edge: "bottom", markerRectPx: bottom.rectPx, expectedHeightPx: expectedMarkerHeightPx)
          }
          continue
        }
        if (canvasX == 0 || canvasMaxX == image.width)
          && Double(canvasW) < expectedW * verticalScale - 0.5
        {
          if firstTruncationError == nil {
            firstTruncationError = .truncatedMarker(
              edge: canvasX == 0 ? "left" : "right",
              markerRectPx: top.rectPx,
              expectedHeightPx: expectedMarkerHeightPx)
          }
          continue
        }

        // Reject markers whose heights disagree with expected 2 pt height (e.g. ScrollView clipping or thick boxes).
        guard topHeightError <= maxMarkerHeightError,
          bottomHeightError <= maxMarkerHeightError,
          markerHeightDelta <= 1
        else {
          if firstHeightError == nil {
            firstHeightError = .invalidMarkerHeight(
              topHeightPx: top.rectPx.height,
              bottomHeightPx: bottom.rectPx.height,
              expectedHeightPx: expectedMarkerHeightPx
            )
          }
          continue
        }

        let canvasRect = GalleryPixelRect(x: canvasX, y: canvasY, width: canvasW, height: canvasH)
        let expectedCanvasHeightAtHScale = expectedH * horizontalScale
        let scaleRelDelta =
          abs(horizontalScale - verticalScale) / max(horizontalScale, verticalScale)

        let evidence = PortableChartEvidence(
          topMarker: top,
          bottomMarker: bottom,
          horizontalOriginDeltaPx: originDelta,
          horizontalWidthDeltaPx: widthDelta,
          markerHeightDeltaPx: markerHeightDelta,
          expectedCanvasHeightAtHorizontalScalePx: expectedCanvasHeightAtHScale,
          canvasHeightErrorPx: abs(Double(canvasH) - expectedCanvasHeightAtHScale),
          expectedMarkerHeightPx: expectedMarkerHeightPx,
          topMarkerHeightErrorPx: topHeightError,
          bottomMarkerHeightErrorPx: bottomHeightError,
          scaleRelativeDelta: scaleRelDelta,
          candidateBarCount: bars.count
        )

        let location = PortableChartLocation(
          schemaVersion: 1,
          coordinateOrigin: PortableChartLocation.topLeftOrigin,
          imageWidthPx: image.width,
          imageHeightPx: image.height,
          expectedCanvasWidthPt: expectedW,
          expectedCanvasHeightPt: expectedH,
          expectedMarkerHeightPt: expectedBarH,
          markerHex: options.markerColor.hex,
          canvasRectPx: canvasRect,
          topMarkerRectPx: top.rectPx,
          bottomMarkerRectPx: bottom.rectPx,
          horizontalScale: horizontalScale,
          verticalScale: verticalScale,
          effectiveScale: effectiveScale,
          evidence: evidence
        )
        validMatches.append((topIndex: i, bottomIndex: j, location: location))
      }
    }

    if validMatches.count > 1 {
      throw PortableChartLocatorError.ambiguousMultipleCharts(matchCount: validMatches.count)
    }

    guard let match = validMatches.first else {
      if let err = firstTruncationError { throw err }
      if let err = firstHeightError { throw err }
      if let err = firstAspectError { throw err }
      throw PortableChartLocatorError.misalignedMarkers(candidateCount: bars.count)
    }

    // Reject screenshots containing substantial extra unmatched marker bars (e.g. partial second window).
    let minSuspiciousWidth = max(options.minMarkerWidthPx, match.location.canvasRectPx.width / 4)
    let extraBarCount = bars.enumerated().filter { index, bar in
      index != match.topIndex && index != match.bottomIndex && bar.rectPx.width >= minSuspiciousWidth
    }.count
    if extraBarCount > 0 {
      throw PortableChartLocatorError.unexpectedExtraMarkers(extraCount: extraBarCount)
    }

    return match.location
  }

  /// Non-throwing inspection returning a JSON-serializable report with either location+evidence or error.
  public static func inspect(
    in image: CGImage,
    options: PortableChartLocatorOptions = .init()
  ) -> PortableChartLocateReport {
    do {
      let loc = try locate(in: image, options: options)
      return PortableChartLocateReport(
        schemaVersion: 1,
        coordinateOrigin: PortableChartLocation.topLeftOrigin,
        located: true,
        imageWidthPx: loc.imageWidthPx,
        imageHeightPx: loc.imageHeightPx,
        canvasRectPx: loc.canvasRectPx,
        topMarkerRectPx: loc.topMarkerRectPx,
        bottomMarkerRectPx: loc.bottomMarkerRectPx,
        horizontalScale: loc.horizontalScale,
        verticalScale: loc.verticalScale,
        effectiveScale: loc.effectiveScale,
        evidence: loc.evidence,
        error: nil
      )
    } catch let err as PortableChartLocatorError {
      return PortableChartLocateReport(
        schemaVersion: 1,
        coordinateOrigin: PortableChartLocation.topLeftOrigin,
        located: false,
        imageWidthPx: image.width,
        imageHeightPx: image.height,
        canvasRectPx: nil,
        topMarkerRectPx: nil,
        bottomMarkerRectPx: nil,
        horizontalScale: nil,
        verticalScale: nil,
        effectiveScale: nil,
        evidence: nil,
        error: PortableChartErrorDetail(err)
      )
    } catch {
      return PortableChartLocateReport(
        schemaVersion: 1,
        coordinateOrigin: PortableChartLocation.topLeftOrigin,
        located: false,
        imageWidthPx: image.width,
        imageHeightPx: image.height,
        canvasRectPx: nil,
        topMarkerRectPx: nil,
        bottomMarkerRectPx: nil,
        horizontalScale: nil,
        verticalScale: nil,
        effectiveScale: nil,
        evidence: nil,
        error: PortableChartErrorDetail(code: "unexpected-error", message: "\(error)")
      )
    }
  }

  /// Losslessly crops the located canvas directly from the original `CGImage` without resampling or recoloring.
  public static func extractCanvas(
    from image: CGImage,
    options: PortableChartLocatorOptions = .init()
  ) throws -> (location: PortableChartLocation, canvas: CGImage) {
    let location = try locate(in: image, options: options)
    guard let cropped = image.cropping(to: location.canvasRectPx.cgRect),
      cropped.width == location.canvasRectPx.width,
      cropped.height == location.canvasRectPx.height
    else {
      throw PortableChartLocatorError.cropFailed(location.canvasRectPx)
    }
    return (location, cropped)
  }

  /// Losslessly crops the located canvas and writes it as a PNG without ever overwriting an existing file.
  @discardableResult
  public static func extractCanvas(
    from image: CGImage,
    to outputURL: URL,
    options: PortableChartLocatorOptions = .init()
  ) throws -> PortableChartLocation {
    if FileManager.default.fileExists(atPath: outputURL.path) {
      throw PortableChartLocatorError.outputFileAlreadyExists(outputURL.path)
    }
    let (location, canvas) = try extractCanvas(from: image, options: options)
    let encoded = try pngData(for: canvas)
    do {
      try encoded.write(to: outputURL, options: .withoutOverwriting)
    } catch let error as CocoaError where error.code == .fileWriteFileExists {
      throw PortableChartLocatorError.outputFileAlreadyExists(outputURL.path)
    }
    return location
  }

  /// Encodes a `CGImage` losslessly to PNG bytes without resampling or color-space conversion.
  public static func pngData(for image: CGImage) throws -> Data {
    let buffer = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
      buffer as CFMutableData, "public.png" as CFString, 1, nil)
    else {
      throw PortableChartLocatorError.pngEncodingFailed
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
      throw PortableChartLocatorError.pngEncodingFailed
    }
    return buffer as Data
  }

  // MARK: - Internal Single-Pass Marker Bar Scanner

  private struct RowRun {
    let xStart: Int
    let xEnd: Int
    let deltaSum: Int
    let maxDelta: Int
  }

  private struct BarAccumulator {
    var minX: Int
    var maxX: Int
    var minY: Int
    var maxY: Int
    var matchedPixels: Int
    var deltaSum: Int
    var maxDelta: Int
    var minRowWidth: Int
    var maxRowWidth: Int

    mutating func append(_ run: RowRun, row y: Int) {
      if run.xStart < minX { minX = run.xStart }
      if run.xEnd > maxX { maxX = run.xEnd }
      maxY = y + 1
      let width = run.xEnd - run.xStart
      matchedPixels += width
      deltaSum += run.deltaSum
      if run.maxDelta > maxDelta { maxDelta = run.maxDelta }
      if width < minRowWidth { minRowWidth = width }
      if width > maxRowWidth { maxRowWidth = width }
    }

    func finalize() -> PortableChartMarkerEvidence {
      let rect = GalleryPixelRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
      let area = rect.width * rect.height
      return PortableChartMarkerEvidence(
        rectPx: rect,
        matchedPixels: matchedPixels,
        fillRatio: Double(matchedPixels) / Double(area),
        meanColorDelta: Double(deltaSum) / Double(matchedPixels),
        maxColorDelta: maxDelta,
        rowWidthSpreadPx: maxRowWidth - minRowWidth
      )
    }
  }

  private static func detectMarkerBars(
    baseBytes: UnsafePointer<UInt8>,
    bytesPerRow: Int,
    width: Int,
    height: Int,
    options: PortableChartLocatorOptions
  ) -> [PortableChartMarkerEvidence] {
    let targetR = Int(options.markerColor.red)
    let targetG = Int(options.markerColor.green)
    let targetB = Int(options.markerColor.blue)
    let tolerance = options.colorTolerance
    let minWidth = options.minMarkerWidthPx
    let maxEdgeSpread = Int(options.maxRoundingPx.rounded(.up))

    // Enforce magenta chroma separation only when using default-like magenta markers.
    let enforceMagentaChroma = (targetR - targetG >= 120) && (targetB - targetG >= 120)
    let minChromaDelta = max(0, min(targetR - targetG, targetB - targetG) - 2 * tolerance - 16)
    let maxAllowedG = min(255, targetG + tolerance)
    let minAllowedG = max(0, targetG - tolerance)

    var active: [BarAccumulator] = []
    var finished: [BarAccumulator] = []
    var rowRuns: [RowRun] = []

    for y in 0..<height {
      rowRuns.removeAll(keepingCapacity: true)
      let rowPtr = baseBytes.advanced(by: y * bytesPerRow)

      var x = 0
      while x < width {
        let p = rowPtr.advanced(by: x * 4)
        let g = Int(p[1])
        if g <= maxAllowedG && g >= minAllowedG && p[3] == 255 {
          let r = Int(p[0])
          let b = Int(p[2])
          let delta = max(abs(r - targetR), max(abs(g - targetG), abs(b - targetB)))
          let chromaOK = !enforceMagentaChroma || ((r - g) >= minChromaDelta && (b - g) >= minChromaDelta)
          if delta <= tolerance && chromaOK {
            let start = x
            var runDeltaSum = delta
            var runMaxDelta = delta
            x += 1
            while x < width {
              let q = rowPtr.advanced(by: x * 4)
              let qg = Int(q[1])
              guard qg <= maxAllowedG && qg >= minAllowedG && q[3] == 255 else { break }
              let qr = Int(q[0])
              let qb = Int(q[2])
              let qd = max(abs(qr - targetR), max(abs(qg - targetG), abs(qb - targetB)))
              let qChromaOK = !enforceMagentaChroma || ((qr - qg) >= minChromaDelta && (qb - qg) >= minChromaDelta)
              guard qd <= tolerance && qChromaOK else { break }
              runDeltaSum += qd
              if qd > runMaxDelta { runMaxDelta = qd }
              x += 1
            }
            if x - start >= minWidth {
              rowRuns.append(RowRun(xStart: start, xEnd: x, deltaSum: runDeltaSum, maxDelta: runMaxDelta))
            }
            continue
          }
        }
        x += 1
      }

      if rowRuns.isEmpty {
        if !active.isEmpty {
          finished.append(contentsOf: active)
          active.removeAll(keepingCapacity: true)
        }
        continue
      }

      var nextActive: [BarAccumulator] = []
      var consumed = [Bool](repeating: false, count: active.count)

      for run in rowRuns {
        var matchedIndex: Int?
        for idx in active.indices where !consumed[idx] {
          let acc = active[idx]
          if abs(run.xStart - acc.minX) <= maxEdgeSpread
            && abs(run.xEnd - acc.maxX) <= maxEdgeSpread
          {
            matchedIndex = idx
            break
          }
        }
        if let idx = matchedIndex {
          consumed[idx] = true
          var updated = active[idx]
          updated.append(run, row: y)
          nextActive.append(updated)
        } else {
          let w = run.xEnd - run.xStart
          nextActive.append(
            BarAccumulator(
              minX: run.xStart,
              maxX: run.xEnd,
              minY: y,
              maxY: y + 1,
              matchedPixels: w,
              deltaSum: run.deltaSum,
              maxDelta: run.maxDelta,
              minRowWidth: w,
              maxRowWidth: w
            )
          )
        }
      }

      for idx in active.indices where !consumed[idx] {
        finished.append(active[idx])
      }
      active = nextActive
    }

    finished.append(contentsOf: active)

    return finished
      .map { $0.finalize() }
      .filter { bar in
        bar.fillRatio >= options.minMarkerFillRatio && bar.rowWidthSpreadPx <= maxEdgeSpread
      }
      .sorted { lhs, rhs in
        if lhs.rectPx.y != rhs.rectPx.y { return lhs.rectPx.y < rhs.rectPx.y }
        return lhs.rectPx.x < rhs.rectPx.x
      }
  }
}
