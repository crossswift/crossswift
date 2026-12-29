import Foundation
import UIParity

extension AnalyzeShapes {
  struct ShapeCheck: Encodable {
    let id: String
    let expected: String
    let observed: [String: Double]
    let passed: Bool
  }

  /// Necessary conditions observed in the macOS 27 and iOS 27 screen captures.
  /// Passing them does not assert pixel equality with either Apple screenshot.
  static func shapeChecks(in directory: String) throws -> [ShapeCheck] {
    let (paint, image) = try chart(.paint, in: directory)
    let (corners, radiusImage) = try chart(.corners, in: directory)
    guard paint.scale == corners.scale, paint.inputs == corners.inputs,
      paint.platform == corners.platform, paint.systemVersion == corners.systemVersion,
      paint.appearance == "light", corners.appearance == "light",
      paint.framework == "swiftui", corners.framework == "swiftui"
    else { throw ShapePage.SampleError(description: "Incompatible paint and corners reports") }

    for (page, report, source) in [
      (ShapePage.paint, paint, image), (ShapePage.corners, corners, radiusImage),
    ] {
      let measured = try page.report(image: source, scale: report.scale, source: .screenshot)
      guard measured.probes == report.probes else {
        throw ShapePage.SampleError(description: "\(page.rawValue) report does not match the PNG")
      }
    }
    let paintPairs = try ShapePage.paint.differences(in: image, scale: paint.scale)
    let cornerPairs = try ShapePage.corners.differences(in: radiusImage, scale: paint.scale)
    func changed(_ key: String) throws -> Double {
      guard let diff = cornerPairs[key] else { throw ParityError.missingProbe(key) }
      return Double(diff.changedPixels)
    }
    func sample(_ id: String) throws -> (PixelShape, CGRect) {
      guard let probe = paint.probes[id], let shape = probe.shape else {
        throw ParityError.missingProbe(id)
      }
      return (shape, probe.frame.applying(CGAffineTransform(scaleX: paint.scale, y: paint.scale)))
    }
    var results: [ShapeCheck] = []
    func check(_ id: String, _ expected: String, _ observed: [String: Double], _ passed: Bool) {
      results.append(ShapeCheck(id: id, expected: expected, observed: observed, passed: passed))
    }

    let (rect, frame) = try sample("rectangle/black")
    check("rectangle.aligned", "Solid black rectangle covers the aligned frame, without mixed pixels",
      ["widthPx": rect.pixelBounds.width, "heightPx": rect.pixelBounds.height,
       "mixedPixels": Double(rect.mixedPixelCount)],
      rect.ink == .black && rect.pixelBounds == frame && rect.coverageArea == frame.width * frame.height
        && rect.mixedPixelCount == 0)

    let (circle, box) = try sample("circle/black")
    let diameter = min(box.width, box.height)
    let square = CGRect(
      x: box.midX - diameter / 2, y: box.midY - diameter / 2, width: diameter, height: diameter)
    check("circle.inscribedBounds", "Ink occupies the centered square on the shorter axis",
      ["widthPx": circle.pixelBounds.width, "heightPx": circle.pixelBounds.height,
       "diameterPx": diameter], circle.pixelBounds == square.integral)

    for (name, target) in [
      ("blue", PixelShape.RGB(red: 51, green: 102, blue: 204)),
      ("halfOpacity", PixelShape.RGB(red: 128, green: 128, blue: 128)),
    ] {
      let ink = try sample("rectangle/" + name).0.ink
      check("fill." + name, "Center sRGB (\(target.red), \(target.green), \(target.blue))",
        ["red": Double(ink.red), "green": Double(ink.green), "blue": Double(ink.blue)], ink == target)
    }

    let zero = try changed("circular/black/r0 vs continuous/black/r0")
    let styles = try changed("circular/black/r10 vs continuous/black/r10")
    let saturated = try changed("circular/black/r20 vs circular/black/r28")
    check("corners.zero", "Zero-radius styles match", ["changedPixels": zero], zero == 0)
    check("corners.style", "The two black radius-10 fills differ", ["changedPixels": styles], styles > 0)
    check("corners.limit", "Circular fills at radius 20 and 28 match", ["changedPixels": saturated],
      saturated == 0)

    let strokes = paintPairs.filter { $0.key.contains("/stroke") && $0.key.contains("/border") }
    let distinct = strokes.values.filter { !$0.isIdentical }.count
    check("stroke.distinct", "All 12 stroke and strokeBorder pairs differ",
      ["differentPairs": Double(distinct), "pairs": Double(strokes.count)],
      strokes.count == 12 && distinct == 12)
    let (stroke, layout) = try sample("rectangle/strokeOne")
    let (border, borderLayout) = try sample("rectangle/borderOne")
    let b = stroke.bounds
    check("stroke.placement", "Centered stroke extends past all edges, inner stroke stays inside",
      ["strokeWidthPx": b.width, "borderWidthPx": border.bounds.width, "frameWidthPx": layout.width],
      b.minX < layout.minX && b.maxX > layout.maxX && b.minY < layout.minY && b.maxY > layout.maxY
        && border.pixelBounds == borderLayout)

    let on = try sample("rectangle/shifted").0.mixedPixelCount
    let off = try sample("rectangle/shiftedAliased").0.mixedPixelCount
    check("antialiasing.shifted", "Half-pixel rectangle has mixed pixels only when AA is on",
      ["onMixedPixels": Double(on), "offMixedPixels": Double(off)], on > 0 && off == 0)
    return results
  }
}
