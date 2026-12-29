import CoreGraphics
import Foundation
import UIParity

extension ShapePage {
  /// Compare controlled pairs within the same PNG, at the same scale and pixel phase.
  func differences(in image: CGImage, scale: Double) throws -> [String: PixelDifference] {
    let samples = self.samples
    var pairs: [String: PixelDifference] = [:]
    func compare(_ a: Int, _ b: Int) throws {
      func cell(_ i: Int) -> CGRect {
        let w = Self.cell.width * scale
        let h = Self.cell.height * scale
        return CGRect(x: Double(i % 4) * w, y: Double(i / 4) * h, width: w, height: h)
      }
      let key = samples[a].id + " vs " + samples[b].id
      pairs[key] = try PixelMeasurements.difference(
        reference: image, actual: image, referenceRegion: cell(a), actualRegion: cell(b))
    }
    switch self {
    case .paint:
      for row in 0..<12 { try compare(row * 4 + 1, row * 4 + 2) }
      for row in [0, 2, 6, 8, 10] {
        for col in 0..<4 { try compare(row * 4 + col, (row + 1) * 4 + col) }
      }
    case .corners:
      for row in 0..<Self.radii.count {
        let i = row * 4
        try compare(i, i + 1)
        try compare(i + 2, i + 3)
        try compare(i, i + 2)
        try compare(i + 1, i + 3)
      }
      for col in 0..<4 { try compare(40 + col, 44 + col) }
    }
    return pairs
  }

  // IDs and these numeric fields come only from the fixed sample matrix.
  static let header = """
    chart,id,displayScale,geometryScale,declaredRadius,declaredWidth,aaInput,inkRole,red,green,blue,xOffsetPx,yOffsetPx,widthPx,heightPx,leftPx,topPx,rightPx,bottomPx,topLeftRadiusPx,topRightRadiusPx,bottomLeftRadiusPx,bottomRightRadiusPx,areaPx2,mixedPixels
    """

  func csv(_ report: ParityReport, displayScale: Double, geometryScale: Double) throws -> [String] {
    func number(_ x: Double?) -> String {
      guard let x else { return "" }
      return String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), x)
    }
    return try samples.map { sample in
      guard let probe = report.probes[sample.id], let s = probe.shape else {
        throw ParityError.missingProbe(sample.id)
      }
      let r = s.corners
      let stroke = s.strokeWidths
      let declared = sample.kind == .roundedRectangle ? number(sample.radius * geometryScale) : ""
      let aa = sample.layer == .fill ? String(sample.paint.antialiased) : ""
      let ink = sample.layer == .fill ? "center" : "calibration"
      let values = [
        rawValue, sample.id, number(displayScale), number(geometryScale), declared,
        number(sample.paint.lineWidth * geometryScale), aa, ink,
        String(s.ink.red), String(s.ink.green), String(s.ink.blue),
        number(s.bounds.minX - probe.frame.minX * report.scale),
        number(s.bounds.minY - probe.frame.minY * report.scale),
        number(s.bounds.width), number(s.bounds.height),
        number(stroke?.left), number(stroke?.top), number(stroke?.right), number(stroke?.bottom),
        number(r?.topLeft.equivalentRadius), number(r?.topRight.equivalentRadius),
        number(r?.bottomLeft.equivalentRadius), number(r?.bottomRight.equivalentRadius),
        number(s.coverageArea), String(s.mixedPixelCount),
      ]
      return values.joined(separator: ",")
    }
  }
}
