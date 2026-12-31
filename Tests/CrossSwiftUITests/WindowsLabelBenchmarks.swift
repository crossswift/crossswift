#if os(Windows) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Dispatch
import Foundation
import NativeAPI
import WinSDK
import XCTest

/// Synchronous NativeAPI costs for the 41 changed labels in the sidebar test.
/// Run the default and CROSSSWIFT_PERF_WIN32=1 cases in separate processes.
final class WindowsLabelBenchmarks: XCTestCase {
  @MainActor
  func testFallbackUsesWin32TextMetrics() async throws {
    NativeAPIViewBackend.prepareApplication()
    let requested = NativeAPI.View.getDefaultBackend()
    try XCTSkipUnless(requested == .winUi3)
    let label = try XCTUnwrap(NativeAPI.Label.create("Record 0-0"))
    defer { label.dispose() }
    try XCTSkipUnless(label.backend == .native, "This host initialized WinUI 3")
    let cases = ["Record 0-0", "Details 1", "文字排版", "Multiple words across lines"]
    func metrics() -> [NativeAPI.Size] {
      cases.enumerated().map { index, text in
        NativeAPI.View.measureText(text, options: .init(
          fontSize: index == 1 ? 24 : 13, fontWeight: index == 0 ? 400 : 600, italic: false,
          maxWidth: index == 3 ? 75 : 0, lineLimit: index == 3 ? 0 : 1,
          lineSpacing: 0, tracking: index == 2 ? 1 : 0, truncationMode: .tail))
      }
    }
    let fallback = metrics()
    defer { _ = NativeAPI.View.setDefaultBackend(requested) }
    XCTAssertTrue(NativeAPI.View.setDefaultBackend(.native))
    for (actual, expected) in zip(fallback, metrics()) {
      XCTAssertGreaterThan(actual.width, 0)
      XCTAssertEqual(actual.width, expected.width)
      XCTAssertEqual(actual.height, expected.height)
    }
  }

  @MainActor
  func testLabelCommit() async throws {
    let environment = ProcessInfo.processInfo.environment
    try XCTSkipUnless(environment["CROSSSWIFT_DESKTOP_PERF"] == "1")
    let savedBackend = NativeAPI.View.getDefaultBackend()
    let forceWin32 = environment["CROSSSWIFT_PERF_WIN32"] == "1"
    if forceWin32 { XCTAssertTrue(NativeAPI.View.setDefaultBackend(.native)) }
    defer { _ = NativeAPI.View.setDefaultBackend(savedBackend) }
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 960, height: 720))
    let root = try XCTUnwrap(window.contentView)
    root.setLayout(.absolute)
    let texts = (0...1).map { page in
      ["Details \(page)"] + (0..<40).map { "Record \(page)-\($0)" }
    }
    let labels = try texts[0].map { try XCTUnwrap(NativeAPI.Label.create($0)) }
    let backend = try XCTUnwrap(labels.first).backend
    print("[HOST] default=\(NativeAPI.View.getDefaultBackend()) content=\(root.backend) label=\(backend)")
    if forceWin32 { XCTAssertEqual(backend, .native) }
    XCTAssertTrue(labels.allSatisfy { $0.backend == backend })
    let ids = labels.map(\.id)
    XCTAssertEqual(Set(ids).count, labels.count)

    // Align the two widths to device pixels. A fractional Win32 readback
    // must not turn the unchanged-frame control into another resize.
    let hwnd = try XCTUnwrap(window.nativeObject).assumingMemoryBound(to: HWND__.self)
    var client = RECT()
    try XCTSkipUnless(GetClientRect(hwnd, &client) && client.right > 0 && window.contentSize.width > 0)
    let scale = Double(client.right) / window.contentSize.width
    func aligned(_ value: Double) -> Double { (value * scale).rounded() / scale }
    let frames = (0...1).map { page in
      ids.indices.map { i in
        let rect = NativeAPI.Rectangle(
          x: aligned(Double(16 + (i / 21) * 460)), y: aligned(Double(12 + (i % 21) * 32)),
          width: aligned(220 + Double(page)), height: aligned(28))
        return NativeAPI.ViewFrameUpdate(viewId: ids[i], frame: rect)
      }
    }
    NativeAPI.View.beginUpdates()
    for (i, label) in labels.enumerated() {
      let font = i == 0 ? CrossSwiftUIRuntime.Font.title : CrossSwiftUIRuntime.Font.body
      label.setFontSize(Double(font.size))
      root.addSubview(label)
    }
    NativeAPI.View.setFrames(frames[0])
    NativeAPI.View.endUpdates(true)
    window.showInactive()
    XCTAssertEqual(root.subviews.count, labels.count)

    var phases = [String: [Double]]()
    func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    func record(_ name: String, _ start: UInt64, _ end: UInt64) {
      phases[name, default: []].append(Double(end - start) / 1e6)
    }
    let tolerance = backend == .native ? 0.51 / scale : 1e-6
    for step in 1...84 {
      let page = step % 2
      let titles = texts[page]
      let updates = frames[page]
      let start = now()
      NativeAPI.View.beginUpdates()
      let textStart = now()
      for i in labels.indices { labels[i].setText(titles[i]) }
      let idStart = now()
      let observedIDs = labels.map(\.id)
      let frameStart = now()
      NativeAPI.View.setFrames(updates)
      let endStart = now()
      NativeAPI.View.endUpdates(true)
      let end = now()

      XCTAssertEqual(observedIDs, ids)
      for i in labels.indices where step == 84 || i == step % labels.count {
        XCTAssertEqual(labels[i].text, titles[i])
        let actual = labels[i].frame
        let expected = updates[i].frame
        XCTAssertEqual(actual.x, expected.x, accuracy: tolerance)
        XCTAssertEqual(actual.y, expected.y, accuracy: tolerance)
        XCTAssertEqual(actual.width, expected.width, accuracy: tolerance)
        XCTAssertEqual(actual.height, expected.height, accuracy: tolerance)
      }

      // Measure an identical batch separately from the real commit.
      NativeAPI.View.beginUpdates()
      let repeatStart = now()
      NativeAPI.View.setFrames(updates)
      let repeatEnd = now()
      NativeAPI.View.endUpdates(true)
      let repeatDone = now()
      if step > 4 {
        record("setText", textStart, idStart)
        record("readIDs", idStart, frameStart)
        record("setFrames", frameStart, endStart)
        record("endUpdates", endStart, end)
        record("commit", start, end)
        record("unchangedFrames", repeatStart, repeatEnd)
        record("unchangedEnd", repeatEnd, repeatDone)
      }
    }

    let counters = [
      "labels": labels.count, "backend": Int(backend.rawValue),
      "scaleMilli": Int((scale * 1000).rounded()),
    ]
    for (phase, series) in phases.sorted(by: { $0.key < $1.key }) {
      let s = PerfStat.from(series)
      let result: [String: Any] = [
        "scenario": "desktop.labels.\(phase)", "samples": s.count, "mean": s.mean,
        "p50": s.p50, "p95": s.p95, "p99": s.p99, "max": s.max, "counters": counters,
      ]
      let json = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
      print("[BENCH] " + String(decoding: json, as: UTF8.self))
    }
  }
}
#endif
