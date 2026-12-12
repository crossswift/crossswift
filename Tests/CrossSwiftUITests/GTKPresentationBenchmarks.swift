#if os(Linux) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import Glibc
import NativeAPI
import XCTest

/// GTK frame feedback is optional. Never substitute frame-start, prediction,
/// or a callback arrival time for a missing compositor presentation time.
final class GTKPresentationBenchmarks: XCTestCase {
  private typealias Handle = UnsafeMutableRawPointer
  private struct Page: CrossSwiftUIRuntime.View {
    @State private var tick = 0
    var body: some CrossSwiftUIRuntime.View {
      VStack {
        CrossSwiftUIRuntime.Button("Tick \(tick)") { tick += 1 }
        CrossSwiftUIRuntime.ScrollView {
          VStack(spacing: 0) {
            ForEach(0..<240, id: \.self) { i in Text("Item \(i)").frame(height: 30) }
          }
        }
      }
    }
  }

  @MainActor
  func testGTKFeedback() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["CROSSSWIFT_GTK_PERF"] == "1")
    let lib = try XCTUnwrap(dlopen("libgtk-4.so.1", RTLD_LAZY | RTLD_NOLOAD))
    defer { dlclose(lib) }
    func symbol<T>(_ name: String, _ type: T.Type) throws -> T {
      let address = try XCTUnwrap(dlsym(lib, name))
      return unsafeBitCast(address, to: type)
    }
    let now = try symbol("g_get_monotonic_time", (@convention(c) () -> Int64).self)
    let pump = try symbol("g_main_context_iteration", (@convention(c) (Handle?, CInt) -> CInt).self)
    let getClock = try symbol("gtk_widget_get_frame_clock", (@convention(c) (Handle) -> Handle?).self)
    let counter = try symbol("gdk_frame_clock_get_frame_counter", (@convention(c) (Handle) -> Int64).self)
    let timings = try symbol("gdk_frame_clock_get_timings", (@convention(c) (Handle, Int64) -> Handle?).self)
    let presented = try symbol("gdk_frame_timings_get_presentation_time", (@convention(c) (Handle) -> Int64).self)
    let refresh = try symbol("gdk_frame_timings_get_refresh_interval", (@convention(c) (Handle) -> Int64).self)
    let start = now()
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 360, height: 360))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let renderer = NativeRenderer(backend: backend, root: AnyView(Page()))
    defer { renderer.unmount() }
    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 360, height: 360))
    renderer.mount()
    let button = try XCTUnwrap(renderer.firstNodeID(of: .button))
    let scroll = try XCTUnwrap(renderer.firstNodeID(of: .scrollView))
    window.showInactive()
    let widget = try XCTUnwrap(window.nativeObject)
    guard let clock = getClock(widget) else { throw XCTSkip("GTK frame clock unavailable") }

    func step() {
      if pump(nil, 0) == 0 { usleep(200) }
    }
    func waitForNextFrame(_ last: Int64) throws -> Int64 {
      let until = now() + 2_000_000
      while counter(clock) <= last && now() < until { step() }
      let current = counter(clock)
      guard current > last else { throw XCTSkip("No GTK frame progress") }
      return current
    }
    // The initial clock counter may refer to an unpainted realization
    // frame. Give the compositor subsequent frames to deliver feedback.
    let requestDraw = try symbol("gtk_widget_queue_draw", (@convention(c) (Handle) -> Void).self)
    let first = try waitForNextFrame(-1)
    let timeout = now() + 2_000_000
    var firstPaint: Int64?
    var nextDraw = now()
    while firstPaint == nil && now() < timeout {
      step()
      let current = counter(clock)
      for frame in max(first, current - 15)...current {
        if let info = timings(clock, frame), presented(info) >= start {
          firstPaint = presented(info)
          break
        }
      }
      if now() >= nextDraw {
        requestDraw(widget)
        nextDraw = now() + 50_000
      }
    }
    guard let firstPaint else {
      throw XCTSkip("No GTK presentation timestamps across \(counter(clock) - first + 1) frames")
    }

    // A frame can be produced by unrelated activity. Verify that each
    // operation actually reached its GTK widget before crediting the sample.
    let child = try symbol("gtk_widget_get_first_child", (@convention(c) (Handle) -> Handle?).self)
    let sibling = try symbol("gtk_widget_get_next_sibling", (@convention(c) (Handle) -> Handle?).self)
    let isA = try symbol("g_type_check_instance_is_a", (@convention(c) (Handle, UInt) -> CInt).self)
    func find(_ root: Handle, _ type: UInt, matching: (Handle) -> Bool = { _ in true }) -> Handle? {
      if isA(root, type) != 0 && matching(root) { return root }
      var current = child(root)
      while let item = current {
        if let result = find(item, type, matching: matching) { return result }
        current = sibling(item)
      }
      return nil
    }
    let scrollType = try symbol("gtk_scrolled_window_get_type", (@convention(c) () -> UInt).self)
    let labelType = try symbol("gtk_label_get_type", (@convention(c) () -> UInt).self)
    let labelText = try symbol("gtk_label_get_text", (@convention(c) (Handle) -> UnsafePointer<CChar>?).self)
    let adjustment = try symbol("gtk_scrolled_window_get_vadjustment", (@convention(c) (Handle) -> Handle?).self)
    let position = try symbol("gtk_adjustment_get_value", (@convention(c) (Handle) -> Double).self)
    let scroller = try XCTUnwrap(find(widget, scrollType()))
    for scrolling in [false, true] {
      let count = scrolling ? 1200 : 180
      var synchronous = [Double]()
      var pending = [(time: Int64, observed: Int64, frame: Int64)]()
      var readback = [Double]()
      var pumpWait = [Double]()
      var afterObservation = [Double]()
      var samples = [Double]()
      var times = [Int64]()
      var missed = 0
      func collect() {
        while let item = pending.first, let info = timings(clock, item.frame) {
          let end = presented(info)
          guard end >= item.time else { break }
          if let previous = times.last, refresh(info) > 0 {
            missed += max(0, Int((Double(end - previous) / Double(refresh(info))).rounded()) - 1)
          }
          // The pump may return after the compositor timestamp. Keep this
          // difference signed and separate from actual presentation latency.
          afterObservation.append(Double(end - item.observed) / 1000)
          times.append(end)
          samples.append(Double(end - item.time) / 1000)
          pending.removeFirst()
        }
      }
      for i in 1...count {
        // Reverse before the bottom so every sample changes the viewport.
        let y = Double(180 - abs(i % 360 - 180)) * 30
        let frame = counter(clock)
        let begin = now()
        if scrolling { backend.scrollToOffset(scrollNodeID: scroll, x: 0, y: y) }
        else { renderer.dispatchTap(button) }
        let committed = now()
        if scrolling {
          let actual = position(try XCTUnwrap(adjustment(scroller)))
          guard abs(actual - y) < 0.5 else {
            return XCTFail("Requested scroll position \(y), GTK reports \(actual)")
          }
        } else {
          let label = try XCTUnwrap(find(widget, labelType()) { item in
            labelText(item).map { String(cString: $0).hasPrefix("Tick ") } ?? false
          })
          let actual = String(cString: try XCTUnwrap(labelText(label)))
          guard actual == "Tick \(i)" else { return XCTFail("Unexpected button label \(actual)") }
        }
        let checked = now()
        let nextFrame = try waitForNextFrame(frame)
        let observed = now()
        synchronous.append(Double(committed - begin) / 1000)
        readback.append(Double(checked - committed) / 1000)
        pumpWait.append(Double(observed - checked) / 1000)
        pending.append((begin, observed, nextFrame))
        collect()
        if pending.count > 8 { throw XCTSkip("Incomplete GTK frame feedback") }
      }
      let deadline = now() + 1_000_000
      while !pending.isEmpty && now() < deadline {
        step()
        collect()
      }
      guard samples.count == count, let from = times.first, let to = times.last, to > from else {
        throw XCTSkip("Missing presentation feedback")
      }
      func stats(_ values: [Double]) -> [String: Double] {
        let stat = PerfStat.from(values)
        return ["mean": stat.mean, "p50": stat.p50, "p95": stat.p95,
                "p99": stat.p99, "max": stat.max]
      }
      // The four phases telescope for each sample, unlike their percentiles.
      for i in samples.indices {
        let total = synchronous[i] + readback[i] + pumpWait[i] + afterObservation[i]
        XCTAssertEqual(total, samples[i], accuracy: 0.000001)
      }
      let s = PerfStat.from(samples)
      let result: [String: Any] = [
        "scenario": scrolling ? "gtk.scroll" : "gtk.action", "samples": samples.count,
        "mean": s.mean, "p50": s.p50, "p95": s.p95, "p99": s.p99, "max": s.max,
        "syncMs": stats(synchronous), "readbackMs": stats(readback),
        "pumpUntilFrameAdvanceMs": stats(pumpWait),
        "presentationMinusObservationMs": stats(afterObservation),
        "observedAfterPresentation": afterObservation.filter { $0 < 0 }.count,
        "firstReportedFrameMs": Double(firstPaint - start) / 1000,
        "observedHz": Double(times.count - 1) * 1e6 / Double(to - from),
        "missedIntervals": missed, "over8ms33": samples.filter { $0 > 8.33 }.count,
        "over16ms67": samples.filter { $0 > 16.67 }.count,
      ]
      let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
      print("[BENCH] " + String(decoding: data, as: UTF8.self))
    }
  }
}
#endif
