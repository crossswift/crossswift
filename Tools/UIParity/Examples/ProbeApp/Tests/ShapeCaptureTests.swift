import ImageIO
import SwiftUI
import UIParity
import XCTest

/// Capture only the test canvas. Do not post keyboard or pointer events.
@MainActor
final class ShapeCaptureTests: XCTestCase {
  func testPaint() async throws { try await capture(.paint) }
  func testCorners() async throws { try await capture(.corners) }

  func testInspectorReadsOriginalChartCells() async throws {
    let scale = ChartCapture.inspectorScale
    let cell = ShapePage.cell
    let frame = CGRect(
      x: (cell.width - ShapeSample.size.width) / 2, y: (cell.height - ShapeSample.size.height) / 2,
      width: ShapeSample.size.width, height: ShapeSample.size.height)
    for page in ShapePage.allCases {
      let chart = try ShapeChartSnapshot(page: page, scale: scale)
      let sheet = try page.report(image: chart.image, scale: scale, source: .offscreen)
      for (index, sample) in page.samples.enumerated() {
        var report = try ParityReport(
          scene: "shapes/inspector", appearance: "light", imageSource: .offscreen,
          scale: scale, canvasSize: cell, frames: ["shape": frame])
        let image = try SingleShapeCanvas(page: page, index: index).measure(chart, into: &report)
        try report.validate()
        let cellShape = try XCTUnwrap(report.probes["shape"]?.shape)
        let chartShape = try XCTUnwrap(sheet.probes[sample.id]?.shape)
        XCTAssertEqual(cellShape.mixedHistogram, chartShape.mixedHistogram)
        XCTAssertEqual(cellShape.coverageArea, chartShape.coverageArea)
        XCTAssertEqual(cellShape.ink, chartShape.ink)
        let region = CGRect(
          x: Double(index % 4) * cell.width * scale, y: Double(index / 4) * cell.height * scale,
          width: cell.width * scale, height: cell.height * scale)
        let diff = try PixelMeasurements.difference(
          reference: chart.image, actual: image, referenceRegion: region)
        XCTAssertTrue(
          diff.isIdentical,
          "\(sample.id) differs in \(diff.changedPixels) pixels, max delta \(diff.maximumChannelDelta)")
      }
    }
  }

  private func capture(_ page: ShapePage) async throws {
    let chart = ShapeChart(page: page)
    let capture = try ChartCapture(page: page)
    defer { capture.close() }
    let scale = capture.scale
    try await Task.sleep(for: .milliseconds(650))
    try await capture.prepare()
    var first: ParityReport?
    var firstImage: CGImage?
    for index in 0..<3 {
      let png = try await capture.png()
      let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
      let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
      XCTAssertEqual(image.width, Int(ShapePage.size.width * scale))
      XCTAssertEqual(image.height, Int(ShapePage.size.height * scale))
      let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
      attachment.name = "\(page.rawValue)-screen-\(index).png"
      attachment.lifetime = .keepAlways
      add(attachment)
      let report = try page.report(image: image, scale: scale, source: .screenshot)
      XCTAssertEqual(report.probes.count, 48)
      if let first, let firstImage {
        let pixels = try PixelMeasurements.difference(reference: firstImage, actual: image)
        XCTAssertTrue(pixels.isIdentical, "\(pixels.changedPixels) unstable pixels on frame \(index)")
        let result = try ParityComparison(reference: first, actual: report)
        XCTAssertTrue(result.passed, "Capture changed in \(result.differences.first?.probe ?? "probe set")")
      } else {
        first = report
        firstImage = image
        try attach(report, name: "\(page.rawValue)-screen-0")
      }
      try await Task.sleep(for: .milliseconds(120))
    }
    let renderer = ImageRenderer(content: chart.environment(\.displayScale, scale))
    renderer.scale = scale
    let rendered = try XCTUnwrap(renderer.cgImage)
    let attachment = XCTAttachment(data: try Self.pngData(rendered), uniformTypeIdentifier: "public.png")
    attachment.name = "\(page.rawValue)-offscreen.png"
    attachment.lifetime = .keepAlways
    add(attachment)
    try attach(
      page.report(image: rendered, scale: scale, source: .offscreen),
      name: "\(page.rawValue)-offscreen")
  }

  private func attach(_ report: ParityReport, name: String) throws {
    let attachment = XCTAttachment(data: try report.jsonData(), uniformTypeIdentifier: "public.json")
    attachment.name = name + ".json"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  static func pngData(_ rendered: CGImage) throws -> Data {
    let data = NSMutableData()
    let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, rendered, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return data as Data
  }
}
