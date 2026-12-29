import CoreGraphics
import XCTest

@testable import UIParity

final class ComparisonTests: XCTestCase {
  private let frame = CGRect(x: 2, y: 2, width: 4, height: 4)

  private func report(
    scale: Double = 2, platform: String = "macOS", frames: [String: CGRect]? = nil
  ) throws -> ParityReport {
    try ParityReport(
      scene: "primitives", platform: platform, appearance: "light", scale: scale,
      canvasSize: CGSize(width: 8, height: 8), frames: frames ?? ["sample": frame])
  }

  private func bitmap(scale: Int = 2, thickness: Int = 0, shift: Int = 0) throws -> CGImage {
    let side = 8 * scale
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: side / 2 + shift, width: side, height: thickness))
    return try XCTUnwrap(context.makeImage())
  }

  func testCrossPlatformGeometryUsesSignedPointDeltasAndInclusiveTolerance() throws {
    let base = try report()
    let changed = try report(
      scale: 3, platform: "Android", frames: ["sample": frame.offsetBy(dx: -0.25, dy: 0)])
    let result = try ParityComparison(reference: base, actual: changed, tolerancePoints: 0.25)
    XCTAssertTrue(result.passed)
    XCTAssertEqual(result.differences.map(\.property), ["frame.x"])
    XCTAssertEqual(result.differences.first?.delta, -0.25)
    XCTAssertEqual(result.differences.first?.unit, "pt")
    XCTAssertFalse(try ParityComparison(reference: base, actual: changed).passed)
    let data = try JSONEncoder().encode(result)
    XCTAssertEqual(try JSONDecoder().decode(ParityComparison.self, from: data), result)
  }

  func testMissingAndUnexpectedProbesAreReportedSeparately() throws {
    let result = try ParityComparison(
      reference: report(), actual: report(frames: ["extra": frame]))
    XCTAssertEqual(result.missingIDs, ["sample"])
    XCTAssertEqual(result.unexpectedIDs, ["extra"])
    XCTAssertFalse(result.passed)
  }

  func testIncompatibleReportsAndInvalidToleranceThrow() throws {
    let reference = try report()
    let offscreen = try ParityReport(
      scene: reference.scene, appearance: "light", imageSource: .offscreen,
      scale: 2, canvasSize: reference.canvasSize, frames: ["sample": frame])
    XCTAssertThrowsError(try ParityComparison(reference: reference, actual: offscreen)) { error in
      XCTAssertEqual(
        error as? ParityComparison.ComparisonError, .incompatibleReports(field: "imageSource"))
    }
    let other = try ParityReport(
      scene: "another", appearance: "light", scale: 2,
      canvasSize: reference.canvasSize, frames: ["sample": frame])
    XCTAssertThrowsError(try ParityComparison(reference: reference, actual: other)) { error in
      XCTAssertEqual(
        error as? ParityComparison.ComparisonError, .incompatibleReports(field: "scene"))
    }
    for tolerance in [-1.0, .infinity, .nan] {
      XCTAssertThrowsError(
        try ParityComparison(
          reference: reference, actual: reference, tolerancePoints: tolerance))
    }
  }

  func testPointsCannotMaskColorChangesOrAbsentSamples() throws {
    var base = try report()
    try base.measureColor("sample", in: bitmap())
    var candidate = try report()
    XCTAssertFalse(try ParityComparison(reference: base, actual: candidate).passed)
    try candidate.measureColor("sample", in: bitmap(thickness: 4))
    let result = try ParityComparison(reference: base, actual: candidate, tolerancePoints: 255)
    XCTAssertFalse(result.passed)
    XCTAssertEqual(
      result.differences.map(\.property),
      [
        "color.red", "color.red.min", "color.green", "color.green.min", "color.blue",
        "color.blue.min",
      ])
    try candidate.measureColor("sample", in: bitmap(thickness: 1))
    let edges = try ParityComparison(reference: base, actual: candidate)
    XCTAssertEqual(
      edges.differences.map(\.property), ["color.red.min", "color.green.min", "color.blue.min"])
  }

  func testPureTranslationAndExtraMarginDoNotChangeLineProfile() throws {
    var base = try report()
    try base.measureLine("sample", in: bitmap(thickness: 1), axis: .horizontal, margin: 1)
    var candidate = try report()
    try candidate.measureLine(
      "sample", in: bitmap(thickness: 1, shift: 1), axis: .horizontal, margin: 2)
    let result = try ParityComparison(reference: base, actual: candidate, tolerancePoints: 0.5)
    XCTAssertTrue(result.passed)
    XCTAssertEqual(result.differences.map(\.property), ["line.center"])
  }

  func testLineProfilesUsePointsAndFlagDifferentSamplingScales() throws {
    func profile(scale: Int, thickness: Int) throws -> ParityReport {
      var result = try report(scale: Double(scale))
      try result.measureLine(
        "sample", in: bitmap(scale: scale, thickness: thickness), axis: .horizontal, margin: 1)
      return result
    }
    let a = try profile(scale: 2, thickness: 1)
    let b = try profile(scale: 2, thickness: 2)
    let diff = try ParityComparison(reference: a, actual: b)
    XCTAssertEqual(diff.differences.first { $0.property == "line.thickness" }?.delta, 0.5)
    XCTAssertTrue(diff.differences.contains { $0.unit == "luma" && !$0.withinTolerance })
    let c = try profile(scale: 3, thickness: 3)
    let mismatch = try ParityComparison(reference: b, actual: c)
    XCTAssertFalse(mismatch.passed)
    XCTAssertEqual(mismatch.unverified.first?.reason, "line.scaleMismatch")
    let thickness = mismatch.differences.filter { $0.property == "line.thickness" }
    XCTAssertEqual(thickness.map(\.unit), ["px", "pt"])
    XCTAssertEqual(thickness.map(\.delta), [1, 0])
  }
}
