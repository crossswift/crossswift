#if os(Linux) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import Glibc
import NativeAPI
import XCTest

/// Compare the host's animation driver with frames reported by the compositor.
/// A callback can be superseded by a later update before GTK paints.
final class GTKAnimationBenchmarks: XCTestCase {
  private typealias Handle = UnsafeMutableRawPointer
  private typealias Timeout = @convention(c) (Handle?) -> CInt

  @MainActor
  func testAnimatedLabel() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["CROSSSWIFT_GTK_PERF"] == "1")
    let lib = try XCTUnwrap(dlopen("libgtk-4.so.1", RTLD_LAZY | RTLD_NOLOAD))
    defer { dlclose(lib) }
    func symbol<T>(_ name: String, _ type: T.Type) throws -> T {
      let address = try XCTUnwrap(dlsym(lib, name))
      return unsafeBitCast(address, to: type)
    }
    let now = try symbol("g_get_monotonic_time", (@convention(c) () -> Int64).self)
    let pump = try symbol("g_main_context_iteration", (@convention(c) (Handle?, CInt) -> CInt).self)
    let timeout = try symbol("g_timeout_add", (@convention(c) (UInt32, Timeout, Handle) -> UInt32).self)
    let getClock = try symbol("gtk_widget_get_frame_clock", (@convention(c) (Handle) -> Handle?).self)
    let counter = try symbol("gdk_frame_clock_get_frame_counter", (@convention(c) (Handle) -> Int64).self)
    let timings = try symbol("gdk_frame_clock_get_timings", (@convention(c) (Handle, Int64) -> Handle?).self)
    let presented = try symbol("gdk_frame_timings_get_presentation_time", (@convention(c) (Handle) -> Int64).self)
    let refresh = try symbol("gdk_frame_timings_get_refresh_interval", (@convention(c) (Handle) -> Int64).self)
    func runLoop(_ ms: UInt32) {
      var done = false
      withUnsafeMutablePointer(to: &done) { flag in
        _ = timeout(ms, { data in
          data!.assumingMemoryBound(to: Bool.self).pointee = true
          return 0
        }, flag)
        while !flag.pointee { _ = pump(nil, 1) }
      }
    }
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    window.setResizable(false)
    window.setContentSize(NativeAPI.Size(width: 320, height: 240))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let label = try XCTUnwrap(NativeAPI.Label.create("Frame 0"))
    let content = try XCTUnwrap(window.contentView)
    content.addSubview(label)
    label.setFrame(NativeAPI.Rectangle(x: 10, y: 80, width: 300, height: 70))
    window.showInactive()
    runLoop(1000)
    let clock = try XCTUnwrap(getClock(try XCTUnwrap(window.nativeObject)))
    var events: [Int64] = []
    var commitUs: [Double] = []
    var feedback: [(time: Int64, period: Int64)] = []
    var next = counter(clock) + 1
    var unavailable = 0
    // Read the bounded GDK history before it rolls over. Allow several
    // subsequent frames for asynchronous Wayland feedback.
    func collect(final: Bool) {
      let current = counter(clock)
      while next <= current {
        if let info = timings(clock, next), presented(info) > 0, refresh(info) > 0 {
          feedback.append((presented(info), refresh(info)))
        } else if !final && next + 8 > current {
          break
        } else {
          unavailable += 1
        }
        next += 1
      }
    }
    let start = now()
    let cpu = Glibc.clock()
    XCTAssertTrue(backend.requestAnimationFrame {
      collect(final: false)
      let begin = now()
      events.append(begin)
      label.setText("Frame \(events.count)")
      commitUs.append(Double(now() - begin))
      return begin - start < 4_000_000
    })
    runLoop(4500)
    let cpuUs = (Glibc.clock() - cpu) * 1_000_000 / CLOCKS_PER_SEC
    collect(final: true)
    guard let first = events.first, let last = events.last, last > first else {
      throw XCTSkip("No animation callbacks")
    }
    XCTAssertEqual(label.text, "Frame \(events.count)")
    let frozen = events.count
    runLoop(200)
    XCTAssertEqual(events.count, frozen)
    let times = feedback.filter { $0.time >= first }
    print("[GTK] ticks=\(events.count) timestamps=\(times.count) unavailable=\(unavailable)")
    guard let from = times.first, let to = times.last, to.time > from.time else {
      throw XCTSkip("No compositor timing data")
    }
    var missed = 0
    var intervals = [Double]()
    for (previous, current) in zip(times, times.dropFirst()) {
      let delta = current.time - previous.time
      XCTAssertGreaterThan(delta, 0)
      intervals.append(Double(delta) / 1000)
      missed += max(0, Int((Double(delta) / Double(current.period)).rounded()) - 1)
    }
    func stats(_ ms: [Double]) -> [String: Double] {
      let stat = PerfStat.from(ms)
      return ["mean": stat.mean, "p50": stat.p50, "p95": stat.p95, "p99": stat.p99, "max": stat.max]
    }
    let result: [String: Any] = [
      "scenario": "gtk.animatedLabel", "callbacks": events.count, "frames": times.count,
      "unavailable": unavailable, "missedIntervals": missed, "cpuUs": cpuUs,
      "callbacksHz": Double(events.count - 1) * 1e6 / Double(last - first),
      "observedHz": Double(times.count - 1) * 1e6 / Double(to.time - from.time),
      "commitMs": stats(commitUs.map { $0 / 1000 }), "presentationIntervalMs": stats(intervals),
      "callbackIntervalMs": stats(zip(events, events.dropFirst()).map { Double($1 - $0) / 1000 }),
    ]
    let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
    print("[BENCH] " + String(decoding: data, as: UTF8.self))
  }
}
#endif
