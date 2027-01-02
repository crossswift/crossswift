import CoreGraphics
import Foundation

/// One visible horizontal text line measured in logical points within a gallery cell.
///
/// Coordinates are relative to the cell's top-left pixel origin divided by the page's resolved `actualScale`.
public struct GalleryTextLineBand: Codable, Equatable, Hashable, Sendable {
  /// 1-based top-to-bottom visible line index within the cell.
  public let line: Int
  public let leftPt: Double
  public let rightPt: Double
  public let widthPt: Double
  public let centerPt: Double
  public let topPt: Double
  public let bottomPt: Double
  public let heightPt: Double
  public let pixelBoundsInCell: GalleryPixelRect

  public init(
    line: Int,
    leftPt: Double,
    rightPt: Double,
    widthPt: Double,
    centerPt: Double,
    topPt: Double,
    bottomPt: Double,
    heightPt: Double,
    pixelBoundsInCell: GalleryPixelRect
  ) {
    self.line = line
    self.leftPt = leftPt
    self.rightPt = rightPt
    self.widthPt = widthPt
    self.centerPt = centerPt
    self.topPt = topPt
    self.bottomPt = bottomPt
    self.heightPt = heightPt
    self.pixelBoundsInCell = pixelBoundsInCell
  }
}

/// Measured visible text lines for one registered gallery cell.
public struct GalleryCellTextLines: Codable, Equatable, Hashable, Sendable {
  public let cellID: String
  public let lines: [GalleryTextLineBand]

  public init(cellID: String, lines: [GalleryTextLineBand]) {
    self.cellID = cellID
    self.lines = lines
  }
}

/// Flat per-line comparison between reference and target renders of a registered gallery cell.
///
/// Signed deltas are `target - reference` in logical points (`pt`).
/// When a line exists on only one side (blank cell, missing cell, or unequal line count),
/// the absent side's bounds and all deltas are `nil`.
public struct GalleryTextLineComparison: Codable, Equatable, Hashable, Sendable {
  public let cellID: String
  /// 1-based visible line index within the cell.
  public let line: Int
  public let referenceLeftPt: Double?
  public let referenceRightPt: Double?
  public let targetLeftPt: Double?
  public let targetRightPt: Double?
  public let leftDeltaPt: Double?
  public let rightDeltaPt: Double?
  public let widthDeltaPt: Double?
  public let centerDeltaPt: Double?

  public init(
    cellID: String,
    line: Int,
    referenceLeftPt: Double?,
    referenceRightPt: Double?,
    targetLeftPt: Double?,
    targetRightPt: Double?,
    leftDeltaPt: Double?,
    rightDeltaPt: Double?,
    widthDeltaPt: Double?,
    centerDeltaPt: Double?
  ) {
    self.cellID = cellID
    self.line = line
    self.referenceLeftPt = referenceLeftPt
    self.referenceRightPt = referenceRightPt
    self.targetLeftPt = targetLeftPt
    self.targetRightPt = targetRightPt
    self.leftDeltaPt = leftDeltaPt
    self.rightDeltaPt = rightDeltaPt
    self.widthDeltaPt = widthDeltaPt
    self.centerDeltaPt = centerDeltaPt
  }

  private enum CodingKeys: String, CodingKey {
    case cellID, line
    case referenceLeftPt, referenceRightPt, targetLeftPt, targetRightPt
    case leftDeltaPt, rightDeltaPt, widthDeltaPt, centerDeltaPt
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(cellID, forKey: .cellID)
    try container.encode(line, forKey: .line)
    try container.encode(referenceLeftPt, forKey: .referenceLeftPt)
    try container.encode(referenceRightPt, forKey: .referenceRightPt)
    try container.encode(targetLeftPt, forKey: .targetLeftPt)
    try container.encode(targetRightPt, forKey: .targetRightPt)
    try container.encode(leftDeltaPt, forKey: .leftDeltaPt)
    try container.encode(rightDeltaPt, forKey: .rightDeltaPt)
    try container.encode(widthDeltaPt, forKey: .widthDeltaPt)
    try container.encode(centerDeltaPt, forKey: .centerDeltaPt)
  }
}

/// Per-line horizontal geometry measurements and comparisons for Gallery text cells.
///
/// Reuses `GalleryMeasurements` manifest validation, scale resolution (exact and fractional),
/// shared-boundary cell mapping, and foreground channel threshold (`1` by default).
public enum GalleryTextLines {
  /// Measures visible text line bands for every cell in `manifest`.
  public static func measure(
    manifest: GalleryPageManifest,
    image: CGImage,
    options: GalleryMeasurementOptions = .init()
  ) throws -> [GalleryCellTextLines] {
    try manifest.validate()
    try options.validate()
    let (page, bitmap) = try GalleryMeasurements.measureWithBitmap(
      manifest: manifest, image: image, options: options)
    return try measure(page: page, bitmap: bitmap)
  }

  static func measure(page: GalleryPageMeasurement, bitmap: CGContext) throws -> [GalleryCellTextLines] {
    guard let baseData = bitmap.data else {
      throw GalleryMeasurementError.invalidImage
    }

    let baseBytes = baseData.assumingMemoryBound(to: UInt8.self)
    let bytesPerRow = bitmap.bytesPerRow
    let declaredBackground = page.declaredBackground
    let scale = page.actualScale
    let fgThreshold = page.options.foregroundDeltaThreshold

    return withExtendedLifetime(bitmap) {
      page.cells.map { cell in
        guard !cell.isBlank else {
          return GalleryCellTextLines(cellID: cell.id, lines: [])
        }
        let bands = extractLineBands(
          rectPx: cell.cellRectPx,
          scale: scale,
          declaredBackground: declaredBackground,
          foregroundDeltaThreshold: fgThreshold,
          baseBytes: baseBytes,
          bytesPerRow: bytesPerRow
        )
        return GalleryCellTextLines(cellID: cell.id, lines: bands)
      }
    }
  }

  /// Compares visible text lines per registered gallery cell between reference and target images.
  public static func compare(
    manifest: GalleryPageManifest,
    reference: CGImage,
    target: CGImage,
    options: GalleryMeasurementOptions = .init()
  ) throws -> [GalleryTextLineComparison] {
    let refCells = try measure(manifest: manifest, image: reference, options: options)
    let tgtCells = try measure(manifest: manifest, image: target, options: options)
    return compare(reference: refCells, target: tgtCells)
  }

  /// Compares visible text lines when reference and target images use separate manifests
  /// (for example, differing `displayScale` metadata or partially overlapping cell sets).
  public static func compare(
    referenceManifest: GalleryPageManifest,
    reference: CGImage,
    targetManifest: GalleryPageManifest,
    target: CGImage,
    options: GalleryMeasurementOptions = .init()
  ) throws -> [GalleryTextLineComparison] {
    let refCells = try measure(manifest: referenceManifest, image: reference, options: options)
    let tgtCells = try measure(manifest: targetManifest, image: target, options: options)
    return compare(reference: refCells, target: tgtCells)
  }

  /// Compares pre-measured per-cell text lines paired by `cellID`.
  /// Preserves reference cell order and appends any cell IDs present only in `target`.
  public static func compare(
    reference: [GalleryCellTextLines],
    target: [GalleryCellTextLines]
  ) -> [GalleryTextLineComparison] {
    let refByID = Dictionary(
      reference.map { ($0.cellID, $0.lines) },
      uniquingKeysWith: { first, _ in first }
    )
    let tgtByID = Dictionary(
      target.map { ($0.cellID, $0.lines) },
      uniquingKeysWith: { first, _ in first }
    )

    var orderedCellIDs: [String] = []
    orderedCellIDs.reserveCapacity(refByID.count + tgtByID.count)
    var seen = Set<String>()
    seen.reserveCapacity(refByID.count + tgtByID.count)

    for cell in reference where seen.insert(cell.cellID).inserted {
      orderedCellIDs.append(cell.cellID)
    }
    for cell in target where seen.insert(cell.cellID).inserted {
      orderedCellIDs.append(cell.cellID)
    }

    var results: [GalleryTextLineComparison] = []
    for cellID in orderedCellIDs {
      let refLines = refByID[cellID] ?? []
      let tgtLines = tgtByID[cellID] ?? []
      let lineCount = max(refLines.count, tgtLines.count)
      guard lineCount > 0 else { continue }

      for idx in 0..<lineCount {
        let refBand = idx < refLines.count ? refLines[idx] : nil
        let tgtBand = idx < tgtLines.count ? tgtLines[idx] : nil

        let leftDelta: Double?
        let rightDelta: Double?
        let widthDelta: Double?
        let centerDelta: Double?
        if let r = refBand, let t = tgtBand {
          leftDelta = t.leftPt - r.leftPt
          rightDelta = t.rightPt - r.rightPt
          widthDelta = t.widthPt - r.widthPt
          centerDelta = t.centerPt - r.centerPt
        } else {
          leftDelta = nil
          rightDelta = nil
          widthDelta = nil
          centerDelta = nil
        }

        results.append(
          GalleryTextLineComparison(
            cellID: cellID,
            line: idx + 1,
            referenceLeftPt: refBand?.leftPt,
            referenceRightPt: refBand?.rightPt,
            targetLeftPt: tgtBand?.leftPt,
            targetRightPt: tgtBand?.rightPt,
            leftDeltaPt: leftDelta,
            rightDeltaPt: rightDelta,
            widthDeltaPt: widthDelta,
            centerDeltaPt: centerDelta
          )
        )
      }
    }
    return results
  }

  // MARK: - Row Projection & Fragment Merging

  private struct LineCluster {
    let startY: Int
    let endY: Int
    let minX: Int
    let maxX: Int
    /// Tallest constituent raw band height (in px), kept stable so merged diacritics/descenders
    /// do not inflate the merge window into neighboring text lines.
    let coreHeightPx: Int

    var heightPx: Int { endY - startY }
  }

  private static func extractLineBands(
    rectPx: GalleryPixelRect,
    scale: Double,
    declaredBackground: GalleryRGB,
    foregroundDeltaThreshold: Int,
    baseBytes: UnsafePointer<UInt8>,
    bytesPerRow: Int
  ) -> [GalleryTextLineBand] {
    let w = rectPx.width
    let h = rectPx.height
    guard w > 0, h > 0 else { return [] }

    let bgR = Int(declaredBackground.red)
    let bgG = Int(declaredBackground.green)
    let bgB = Int(declaredBackground.blue)

    var rowHasForeground = [Bool](repeating: false, count: h)
    var rowMinX = [Int](repeating: w, count: h)
    var rowMaxX = [Int](repeating: 0, count: h)

    for y in 0..<h {
      let rowPtr = baseBytes.advanced(by: (rectPx.y + y) * bytesPerRow + rectPx.x * 4)
      var minX = w
      var maxX = 0
      for x in 0..<w {
        let p = rowPtr.advanced(by: x * 4)
        guard p[3] == 255 else { continue }
        let delta = max(
          abs(Int(p[0]) - bgR),
          max(abs(Int(p[1]) - bgG), abs(Int(p[2]) - bgB))
        )
        if delta >= foregroundDeltaThreshold {
          if x < minX { minX = x }
          if x + 1 > maxX { maxX = x + 1 }
        }
      }
      if minX < maxX {
        rowHasForeground[y] = true
        rowMinX[y] = minX
        rowMaxX[y] = maxX
      }
    }

    var clusters: [LineCluster] = []
    var row = 0
    while row < h {
      guard rowHasForeground[row] else {
        row += 1
        continue
      }
      let startY = row
      var minX = rowMinX[row]
      var maxX = rowMaxX[row]
      while row < h && rowHasForeground[row] {
        if rowMinX[row] < minX { minX = rowMinX[row] }
        if rowMaxX[row] > maxX { maxX = rowMaxX[row] }
        row += 1
      }
      let endY = row
      clusters.append(
        LineCluster(
          startY: startY,
          endY: endY,
          minX: minX,
          maxX: maxX,
          coreHeightPx: endY - startY
        )
      )
    }

    guard !clusters.isEmpty else { return [] }

    // Merge detached small vertical fragments (i/j tittles, diacritics, punctuation dots,
    // detached descender tails) into their closest adjacent main text body.
    // Merging smallest vertical gaps first prevents a fragment from attaching across a wider
    // inter-line gap to an adjacent line.
    while clusters.count > 1 {
      var bestIndex: Int?
      var bestGapPx = Int.max

      for i in 0..<(clusters.count - 1) {
        let upper = clusters[i]
        let lower = clusters[i + 1]
        let gapPx = lower.startY - upper.endY
        guard canMergeFragment(upper: upper, lower: lower, gapPx: gapPx, scale: scale) else {
          continue
        }
        if gapPx < bestGapPx {
          bestGapPx = gapPx
          bestIndex = i
        }
      }

      guard let mergeIndex = bestIndex else { break }
      let upper = clusters[mergeIndex]
      let lower = clusters[mergeIndex + 1]
      clusters[mergeIndex] = LineCluster(
        startY: upper.startY,
        endY: lower.endY,
        minX: min(upper.minX, lower.minX),
        maxX: max(upper.maxX, lower.maxX),
        coreHeightPx: max(upper.coreHeightPx, lower.coreHeightPx)
      )
      clusters.remove(at: mergeIndex + 1)
    }

    return clusters.enumerated().map { index, cluster in
      let leftPt = Double(cluster.minX) / scale
      let rightPt = Double(cluster.maxX) / scale
      let widthPt = Double(cluster.maxX - cluster.minX) / scale
      let centerPt = Double(cluster.minX + cluster.maxX) / (2.0 * scale)
      let topPt = Double(cluster.startY) / scale
      let bottomPt = Double(cluster.endY) / scale
      let heightPt = Double(cluster.heightPx) / scale
      let boundsPx = GalleryPixelRect(
        x: cluster.minX,
        y: cluster.startY,
        width: cluster.maxX - cluster.minX,
        height: cluster.heightPx
      )
      return GalleryTextLineBand(
        line: index + 1,
        leftPt: leftPt,
        rightPt: rightPt,
        widthPt: widthPt,
        centerPt: centerPt,
        topPt: topPt,
        bottomPt: bottomPt,
        heightPt: heightPt,
        pixelBoundsInCell: boundsPx
      )
    }
  }

  private static func canMergeFragment(
    upper: LineCluster,
    lower: LineCluster,
    gapPx: Int,
    scale: Double
  ) -> Bool {
    guard gapPx >= 0 else { return false }

    let fragmentHeightPt: Double
    let bodyCoreHeightPt: Double
    if upper.coreHeightPx < lower.coreHeightPx {
      fragmentHeightPt = Double(upper.heightPx) / scale
      bodyCoreHeightPt = Double(lower.coreHeightPx) / scale
    } else if lower.coreHeightPx < upper.coreHeightPx {
      fragmentHeightPt = Double(lower.heightPx) / scale
      bodyCoreHeightPt = Double(upper.coreHeightPx) / scale
    } else {
      return false
    }

    let gapPt = Double(gapPx) / scale
    guard fragmentHeightPt <= min(4.5, bodyCoreHeightPt * 0.5) else { return false }
    guard gapPt <= min(3.0, bodyCoreHeightPt * 0.45) else { return false }

    let mergedHeightPt = Double(lower.endY - upper.startY) / scale
    guard mergedHeightPt <= max(bodyCoreHeightPt * 2.2, bodyCoreHeightPt + 6.0) else {
      return false
    }
    return true
  }
}
