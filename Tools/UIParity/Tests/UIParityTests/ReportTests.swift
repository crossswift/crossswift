import SwiftUI
import XCTest

@testable import UIParity

final class ReportTests: XCTestCase {
  private let size = CGSize(width: 80, height: 32)

  func testLayoutGapsAndStableJSON() throws {
    let report = try ParityReport(
      scene: "pair", scale: 2, canvasSize: size,
      frames: [
        "first": CGRect(x: 2, y: 2, width: 12, height: 6),
        "second": CGRect(x: 17.25, y: 7, width: 12, height: 6),
      ])
    XCTAssertEqual(try report.gap(from: "first", to: "second", along: .horizontal), 3.25)
    XCTAssertEqual(try report.gap(from: "first", to: "second", along: .vertical), -1)
    XCTAssertThrowsError(try report.gap(from: "first", to: "unknown", along: .horizontal))
    let data = try report.jsonData()
    let decoded = try JSONDecoder().decode(ParityReport.self, from: data)
    XCTAssertEqual(try decoded.jsonData(), data)
  }

  func testDuplicateMissingAndInvalidProbes() throws {
    let sample = ProbeLayout.Entry(id: "rect", frame: CGRect(origin: .zero, size: size))
    let layout = ProbeLayout(
      scene: "pair", appearance: "light", scale: 2, size: size,
      entries: [sample, sample], revision: 0, imageSource: .unspecified)
    XCTAssertThrowsError(try layout.report()) {
      XCTAssertEqual($0 as? ParityError, .duplicateProbe("rect"))
    }
    for frames in [[:], [" ": sample.frame], ["bad": CGRect.null]] {
      XCTAssertThrowsError(try ParityReport(scene: "s", scale: 1, canvasSize: size, frames: frames))
    }
    for scale in [0.0, -1.0, .infinity, .nan] {
      XCTAssertThrowsError(
        try ParityReport(
          scene: "s", scale: scale, canvasSize: size, frames: ["rect": sample.frame]))
    }
  }

  @MainActor
  func testRenderedSwiftUIPrimitivesAtTwoScales() async throws {
    for scale in [2.0, 3.0] {
      let canvas = ZStack(alignment: .topLeading) {
        Color.white
        Color.black.frame(width: 40, height: 1 / scale).offset(x: 8, y: 4)
        Color.red.frame(width: 12, height: 8).offset(x: 8, y: 10)
      }.frame(width: size.width, height: size.height).environment(\.displayScale, scale)
      let renderer = ImageRenderer(content: canvas)
      renderer.scale = scale
      let image = try XCTUnwrap(renderer.cgImage)
      var report = try ParityReport(
        scene: "shapes", scale: scale, canvasSize: size,
        frames: [
          "line": CGRect(x: 8, y: 4, width: 40, height: 1 / scale),
          "red": CGRect(x: 8, y: 10, width: 12, height: 8),
        ])
      try report.measureLine("line", in: image, axis: .horizontal, margin: 2)
      try report.measureColor("red", in: image, inset: 1)
      let line = try XCTUnwrap(report.probes["line"]?.line)
      XCTAssertEqual(line.center, 4 * scale + 0.5, accuracy: 0.01)
      XCTAssertEqual(line.thickness, 1, accuracy: 0.01)
      let color = try XCTUnwrap(report.probes["red"]?.color)
      XCTAssertGreaterThan(color.red, color.blue)
      let data = try report.jsonData()
      XCTAssertEqual(try JSONDecoder().decode(ParityReport.self, from: data), report)
      XCTAssertThrowsError(try report.measureColor("red", in: image, inset: 100))
      XCTAssertThrowsError(
        try report.measureLine("line", in: image, axis: .horizontal, margin: 100))
      XCTAssertEqual(try report.jsonData(), data)
      var wrong = try ParityReport(
        scene: "shapes", scale: 1, canvasSize: size, frames: ["red": .zero])
      XCTAssertThrowsError(try wrong.measureColor("red", in: image)) {
        XCTAssertEqual($0 as? ParityError, .imageSizeMismatch)
      }
    }
  }

  @MainActor
  func testEmbeddedSwiftUIResolvesModifierBoundaries() async throws {
    let captured = expectation(description: "SwiftUI resolved child bounds")
    var output: Result<ParityReport, Error>?
    let canvas = HStack(spacing: 7) {
      Color.black.frame(width: 16, height: 8).parityProbe("ink")
        .padding(4).parityProbe("padded")
      Color.white.frame(width: 12, height: 10).parityProbe("other")
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .parityCapture(scene: "padding") { result in
      guard output == nil else { return }
      output = result
      captured.fulfill()
    }
    #if os(macOS)
      let host = NSHostingView(rootView: canvas)
      host.frame = CGRect(origin: .zero, size: size)
      host.layoutSubtreeIfNeeded()
    #else
      let host = UIHostingController(rootView: canvas)
      // UIKit runs SwiftUI appearance tasks only for a mounted host.
      let window: UIWindow
      if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
      {
        window = UIWindow(windowScene: scene)
      } else {
        window = UIWindow(frame: CGRect(origin: .zero, size: size))
      }
      window.rootViewController = host
      window.isHidden = false
      window.layoutIfNeeded()
      defer { window.isHidden = true }
    #endif
    defer { withExtendedLifetime(host) {} }
    await fulfillment(of: [captured], timeout: 3)
    let report = try XCTUnwrap(output).get()
    XCTAssertEqual(report.probes["ink"]?.frame, CGRect(x: 4, y: 4, width: 16, height: 8))
    XCTAssertEqual(report.probes["padded"]?.frame, CGRect(x: 0, y: 0, width: 24, height: 16))
    XCTAssertEqual(try report.gap(from: "padded", to: "other", along: .horizontal), 7)
  }
}
