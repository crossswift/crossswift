#if os(Linux) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import Glibc
import NativeAPI
import XCTest

final class GTKFrameSchedulingTests: XCTestCase {
  private typealias Handle = UnsafeMutableRawPointer
  private typealias Timeout = @convention(c) (Handle?) -> CInt

  @MainActor
  func testWindowFrameClock() async throws {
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
    // Block in GLib until the deadline. Polling would change the idle CPU reading.
    func runLoop(_ milliseconds: UInt32) {
      var done = false
      withUnsafeMutablePointer(to: &done) { flag in
        _ = timeout(milliseconds, { data in
          data!.assumingMemoryBound(to: Bool.self).pointee = true
          return 0
        }, flag)
        while !flag.pointee { _ = pump(nil, 1) }
      }
    }
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    // A fixed-size test window can request a new default size even on tiling desktops.
    window.setResizable(false)
    window.setContentSize(NativeAPI.Size(width: 360, height: 360))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let renderer = NativeRenderer(backend: backend, root: AnyView(Text("Frame clock")))
    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 360, height: 360))
    renderer.mount()
    var widths = [Double]()
    backend.onResize = { size in
      widths.append(size.width)
      renderer.resize(to: size)
    }
    defer {
      backend.onResize = nil
      renderer.unmount()
    }
    window.showInactive()
    let widget = try XCTUnwrap(window.nativeObject)
    // A Wayland session can accept windows without any active outputs.
    // Its stopped clock cannot serve as evidence of idle behavior.
    let display = try symbol("gtk_widget_get_display", (@convention(c) (Handle) -> Handle).self)
    let monitors = try symbol("gdk_display_get_monitors", (@convention(c) (Handle) -> Handle).self)
    let count = try symbol("g_list_model_get_n_items", (@convention(c) (Handle) -> UInt32).self)
    try XCTSkipUnless(count(monitors(display(widget))) > 0, "No active GTK display output")
    let frameClock = try XCTUnwrap(getClock(widget))
    runLoop(700)
    let initial = counter(frameClock)
    guard initial >= 0 else { throw XCTSkip("Window is not mapped") }
    func measureIdle(_ scenario: String) {
      let frame = counter(frameClock)
      let start = now()
      let cpu = Glibc.clock()
      runLoop(2000)
      let cpuUs = (Glibc.clock() - cpu) * 1_000_000 / CLOCKS_PER_SEC
      let frames = counter(frameClock) - frame
      print("[GTK] \(scenario) frames=\(frames) cpuUs=\(cpuUs) wallUs=\(now() - start)")
      XCTAssertEqual(frames, 0, "Unexpected frame activity during \(scenario)")
    }
    measureIdle("label")
    measureIdle("labelSecondWindow")
    let oldWidth = window.contentSize.width
    widths.removeAll()
    window.setContentSize(NativeAPI.Size(width: 440, height: 400))
    let limit = now() + 3_000_000
    repeat { runLoop(100) } while window.contentSize.width == oldWidth && now() < limit
    let didResize = window.contentSize.width != oldWidth
    if didResize {
      runLoop(250)
      XCTAssertGreaterThan(counter(frameClock), initial)
      XCTAssertEqual(widths.last, window.contentSize.width)
    }
    var ticks = [Int64]()
    let begin = now()
    let beforeAnimation = counter(frameClock)
    XCTAssertTrue(backend.requestAnimationFrame { [weak backend] in
      guard let backend else { return false }
      ticks.append(now())
      backend.setBackgroundColor(ticks.count.isMultiple(of: 2) ? .blue : .red)
      return ticks.last! - begin < 2_000_000
    })
    runLoop(2500)
    XCTAssertGreaterThan(ticks.count, 1)
    XCTAssertGreaterThan(counter(frameClock), beforeAnimation)
    print("[GTK] animation ticks=\(ticks.count) wallUs=\(try XCTUnwrap(ticks.last) - begin)")
    let stopped = ticks.count
    measureIdle("stopped")
    XCTAssertEqual(ticks.count, stopped)
    backend.onResize = nil
    renderer.unmount()
    let controls = NativeRenderer(backend: backend, root: AnyView(CrossSwiftUIRuntime.ScrollView {
      VStack {
        CrossSwiftUIRuntime.Button("Press") {}
        CrossSwiftUIRuntime.TextField("Name", text: .constant("Sample"))
      }
    }))
    controls.resize(to: CrossSwiftUIRuntime.Size(width: 440, height: 400))
    controls.mount()
    runLoop(800)
    measureIdle("controls")
    controls.unmount()

    // Changing GTK directly bypasses View.setFrame's synchronous size event.
    // The listener must reconnect after unmapping and detach on removal.
    let setSize = try symbol("gtk_widget_set_size_request", (@convention(c) (Handle, CInt, CInt) -> Void).self)
    let content = try XCTUnwrap(window.contentView)
    let child = try XCTUnwrap(NativeAPI.Label.create("Resize"))
    let label = try XCTUnwrap(child.nativeObject)
    var resized = [Double]()
    let listener = child.addListener { event in
      if case .resized(_, let size) = event { resized.append(size.width) }
    }
    for width in [120, 180] {
      content.addSubview(child)
      runLoop(150)
      resized.removeAll()
      setSize(label, CInt(width), 40)
      runLoop(300)
      XCTAssertEqual(resized, [Double(width)])
      XCTAssertTrue(content.removeSubview(child))
    }
    XCTAssertTrue(child.removeListener(listener))
    content.addSubview(child)
    resized.removeAll()
    setSize(label, 200, 40)
    runLoop(250)
    XCTAssertTrue(resized.isEmpty)
    XCTAssertTrue(content.removeSubview(child))
    try XCTSkipUnless(didResize, "Window manager denied resize")
  }
}
#endif
