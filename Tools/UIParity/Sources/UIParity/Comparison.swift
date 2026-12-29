import Foundation

/// A comparison of two measurements of the same scene. Signed deltas are actual minus reference.
public struct ParityComparison: Codable, Equatable, Sendable {
  public struct Difference: Codable, Equatable, Sendable {
    public let probe: String
    public let property: String
    public let unit: String
    public let reference, actual, delta: Double
    public let withinTolerance: Bool
  }

  public struct Unverified: Codable, Equatable, Sendable {
    public let probe: String
    public let reason: String
  }

  public enum ComparisonError: Error, Equatable, Sendable {
    case invalidTolerance
    case incompatibleReports(field: String)
  }

  public let scene: String
  public let referenceInputs, actualInputs: [String: Double]?
  public let referenceScale, actualScale, tolerancePoints: Double
  public let missingIDs, unexpectedIDs: [String]
  public let unverified: [Unverified]
  public let differences: [Difference]
  public let passed: Bool

  /// Geometry and line metrics use points. Color channels and brightness are compared exactly.
  /// When scales differ, line metrics are diagnostic only and include the original pixel readings.
  public init(reference: ParityReport, actual: ParityReport, tolerancePoints: Double = 0) throws {
    try reference.validate()
    try actual.validate()
    guard tolerancePoints.isFinite, tolerancePoints >= 0 else {
      throw ComparisonError.invalidTolerance
    }
    for (field, matches) in [
      ("schemaVersion", reference.schemaVersion == actual.schemaVersion),
      ("scene", reference.scene == actual.scene),
      ("framework", reference.framework == actual.framework),
      ("appearance", reference.appearance == actual.appearance),
      ("imageSource", reference.imageSource == actual.imageSource),
      ("canvasSize", reference.canvasSize == actual.canvasSize),
    ] where !matches {
      throw ComparisonError.incompatibleReports(field: field)
    }

    scene = reference.scene
    referenceInputs = reference.inputs
    actualInputs = actual.inputs
    referenceScale = reference.scale
    actualScale = actual.scale
    self.tolerancePoints = tolerancePoints
    let expected = Set(reference.probes.keys)
    let received = Set(actual.probes.keys)
    missingIDs = expected.subtracting(received).sorted()
    unexpectedIDs = received.subtracting(expected).sorted()
    var issues: [Unverified] = []
    var rows: [Difference] = []
    for id in expected.intersection(received).sorted() {
      guard let a = reference.probes[id], let b = actual.probes[id] else { continue }
      func record(
        _ property: String, _ lhs: Double, _ rhs: Double, unit: String = "pt", always: Bool = false
      ) {
        guard always || lhs != rhs else { return }
        let delta = rhs - lhs
        rows.append(
          Difference(
            probe: id, property: property, unit: unit, reference: lhs, actual: rhs,
            delta: delta, withinTolerance: abs(delta) <= (unit == "pt" ? tolerancePoints : 0)))
      }

      record("frame.x", a.frame.origin.x, b.frame.origin.x)
      record("frame.y", a.frame.origin.y, b.frame.origin.y)
      record("frame.width", a.frame.width, b.frame.width)
      record("frame.height", a.frame.height, b.frame.height)
      if let left = a.color, let right = b.color {
        for (name, lhs, rhs, lRange, rRange) in [
          ("red", left.red, right.red, left.redRange, right.redRange),
          ("green", left.green, right.green, left.greenRange, right.greenRange),
          ("blue", left.blue, right.blue, left.blueRange, right.blueRange),
          ("alpha", left.alpha, right.alpha, left.alphaRange, right.alphaRange),
        ] {
          record("color.\(name)", lhs, rhs, unit: "channel")
          record(
            "color.\(name).min", Double(lRange.lowerBound), Double(rRange.lowerBound),
            unit: "channel")
          record(
            "color.\(name).max", Double(lRange.upperBound), Double(rRange.upperBound),
            unit: "channel")
        }
      } else if a.color != nil || b.color != nil {
        let reason = a.color == nil ? "reference.missingColor" : "actual.missingColor"
        issues.append(Unverified(probe: id, reason: reason))
      }

      if let left = a.shape, let right = b.shape {
        if left.kind != right.kind || left.paint != right.paint {
          issues.append(Unverified(probe: id, reason: "shape.configurationMismatch"))
        } else {
          let sameScale = reference.scale == actual.scale
          if !sameScale {
            issues.append(Unverified(probe: id, reason: "shape.scaleMismatch"))
          }
          func length(_ name: String, _ x: Double, _ y: Double) {
            record("shape." + name, x / reference.scale, y / actual.scale)
          }
          func box(_ name: String, _ x: CGRect, _ y: CGRect) {
            length(name + ".x", x.minX, y.minX)
            length(name + ".y", x.minY, y.minY)
            length(name + ".width", x.width, y.width)
            length(name + ".height", x.height, y.height)
          }
          box("bounds", left.bounds, right.bounds)
          if let l = left.innerBounds, let r = right.innerBounds {
            box("innerBounds", l, r)
            length("stroke.left", l.minX - left.bounds.minX, r.minX - right.bounds.minX)
            length("stroke.right", left.bounds.maxX - l.maxX, right.bounds.maxX - r.maxX)
            length("stroke.top", l.minY - left.bounds.minY, r.minY - right.bounds.minY)
            length("stroke.bottom", left.bounds.maxY - l.maxY, right.bounds.maxY - r.maxY)
          }
          if let l = left.corners, let r = right.corners {
            for (name, x, y) in [
              ("topLeft", l.topLeft, r.topLeft), ("topRight", l.topRight, r.topRight),
              ("bottomLeft", l.bottomLeft, r.bottomLeft), ("bottomRight", l.bottomRight, r.bottomRight),
            ] {
              length(name + ".equivalentRadius", x.equivalentRadius, y.equivalentRadius)
              if sameScale {
                record("shape.\(name).missingArea", x.missingArea, y.missingArea, unit: "px²")
                record("shape.\(name).rows", Double(x.rowInsets.count), Double(y.rowInsets.count), unit: "px")
                for (i, pair) in zip(x.rowInsets, y.rowInsets).enumerated() {
                  length("\(name).rowInsets[\(i)]", pair.0, pair.1)
                }
              }
            }
          }
          for (name, x, y) in [("ink", left.ink, right.ink), ("background", left.background, right.background)] {
            record("shape.\(name).red", Double(x.red), Double(y.red), unit: "channel")
            record("shape.\(name).green", Double(x.green), Double(y.green), unit: "channel")
            record("shape.\(name).blue", Double(x.blue), Double(y.blue), unit: "channel")
          }
          record("shape.coverageArea", left.coverageArea / (reference.scale * reference.scale),
            right.coverageArea / (actual.scale * actual.scale), unit: "pt²")
          if sameScale {
            box("pixelBounds", left.pixelBounds, right.pixelBounds)
            record("shape.mixedPixelCount", Double(left.mixedPixelCount), Double(right.mixedPixelCount), unit: "px")
            for (i, pair) in zip(left.mixedHistogram, right.mixedHistogram).enumerated() {
              record("shape.mixedHistogram[\(i)]", Double(pair.0), Double(pair.1), unit: "px")
            }
          }
        }
      } else if a.shape != nil || b.shape != nil {
        let reason = a.shape == nil ? "reference.missingShape" : "actual.missingShape"
        issues.append(Unverified(probe: id, reason: reason))
      }

      if let left = a.line, let right = b.line {
        guard left.axis == right.axis, left.polarity == right.polarity else {
          issues.append(Unverified(probe: id, reason: "line.configurationMismatch"))
          continue
        }
        let differentScale = reference.scale != actual.scale
        if differentScale { issues.append(Unverified(probe: id, reason: "line.scaleMismatch")) }
        for (metric, lhs, rhs) in [
          ("line.center", left.center, right.center),
          ("line.thickness", left.thickness, right.thickness),
        ] {
          if differentScale { record(metric, lhs, rhs, unit: "px", always: true) }
          record(metric, lhs / reference.scale, rhs / actual.scale, always: differentScale)
        }
        if !differentScale, let lRegion = a.lineRegion, let rRegion = b.lineRegion {
          // Compare the two profiles relative to their centers, including any extra edge rows.
          // Only compensate whole pixels. The signed displacement remains in line.center.
          let vertical = left.axis == .vertical
          let lCenter = left.center - (vertical ? lRegion.minX : lRegion.minY)
          let rCenter = right.center - (vertical ? rRegion.minX : rRegion.minY)
          let shift = Int((rCenter - lCenter).rounded())
          let background = left.polarity == .darkOnLight ? 1.0 : 0.0
          let lhs = left.brightness
          let rhs = right.brightness
          for i in min(0, -shift)..<max(lhs.count, rhs.count - shift) {
            let x = lhs.indices.contains(i) ? lhs[i] : background
            let y = rhs.indices.contains(i + shift) ? rhs[i + shift] : background
            record("line.brightness[\(i)]", x, y, unit: "luma")
          }
        }
      } else if a.line != nil || b.line != nil {
        let reason = a.line == nil ? "reference.missingLine" : "actual.missingLine"
        issues.append(Unverified(probe: id, reason: reason))
      }
    }
    unverified = issues
    differences = rows
    passed =
      missingIDs.isEmpty && unexpectedIDs.isEmpty && issues.isEmpty
      && rows.allSatisfy(\.withinTolerance)
  }
}
