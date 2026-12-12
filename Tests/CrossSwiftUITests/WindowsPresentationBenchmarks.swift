#if os(Windows) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Dispatch
import Foundation
import NativeAPI
import WinSDK
import XCTest

/// Opt-in interactive desktop probe. Read one point only while it belongs
/// to our own window. No injected input or stored screenshots.
final class WindowsPresentationBenchmarks: XCTestCase {
  private typealias Paint = CrossSwiftUIRuntime.Color

  private struct Probe: CrossSwiftUIRuntime.View {
    @State private var red = false
    var body: some CrossSwiftUIRuntime.View {
      VStack(spacing: 0) {
        CrossSwiftUIRuntime.Button("Change") { red.toggle() }.frame(width: 240, height: 40)
        CrossSwiftUIRuntime.Rectangle().fill(red ? Paint.red : Paint.blue).frame(width: 240, height: 120)
      }
    }
  }

  private struct Stripes: CrossSwiftUIRuntime.View {
    var body: some CrossSwiftUIRuntime.View {
      CrossSwiftUIRuntime.ScrollView {
        VStack(spacing: 0) {
          ForEach(0..<210, id: \.self) { i in
            CrossSwiftUIRuntime.Rectangle().fill(i.isMultiple(of: 2) ? Paint.blue : Paint.red).frame(width: 200, height: 40)
          }
        }
      }
    }
  }

  @MainActor
  func testActionToPixel() async throws { try measurePixel(scroll: false) }

  @MainActor
  func testScrollToPixel() async throws { try measurePixel(scroll: true) }

  @MainActor
  private func measurePixel(scroll: Bool) throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["CROSSSWIFT_DESKTOP_PERF"] == "1")
    func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    let start = now()
    #if os(Windows)
    let savedBackend = NativeAPI.View.getDefaultBackend()
    if ProcessInfo.processInfo.environment["CROSSSWIFT_PERF_WIN32"] == "1" {
      XCTAssertTrue(NativeAPI.View.setDefaultBackend(.native))
    }
    defer { _ = NativeAPI.View.setDefaultBackend(savedBackend) }
    #endif
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    #if os(Windows)
    let actualBackend = try XCTUnwrap(window.contentView).backend
    print("[HOST] default=\(NativeAPI.View.getDefaultBackend()) content=\(actualBackend)")
    #endif
    window.setContentSize(NativeAPI.Size(width: 240, height: 160))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let renderer = NativeRenderer(backend: backend, root: scroll ? AnyView(Stripes()) : AnyView(Probe()))
    defer { renderer.unmount() }
    backend.onResize = { [weak renderer] size in renderer?.resize(to: size) }
    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 240, height: 160))
    renderer.mount()
    let id = try XCTUnwrap(renderer.firstNodeID(of: scroll ? .scrollView : .button))
    window.center()
    window.showInactive()
    backend.syncSize()
    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 240, height: 160))
    let hwnd = try XCTUnwrap(window.nativeObject).assumingMemoryBound(to: HWND__.self)
    _ = RedrawWindow(hwnd, nil, nil, UINT(RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW))
    let screen = try XCTUnwrap(GetDC(nil))
    defer { _ = ReleaseDC(nil, screen) }
    func waitForPixel(red: Bool) throws {
      var ownedSamples = 0
      var lastPixel: DWORD = 0
      let deadline = now() + 2_000_000_000
      while now() < deadline {
        var message = MSG()
        for _ in 0..<100 {
          guard PeekMessageW(&message, nil, 0, 0, UINT(PM_REMOVE)) else { break }
          _ = TranslateMessage(&message)
          _ = DispatchMessageW(&message)
        }
        var rect = RECT()
        guard GetClientRect(hwnd, &rect) else { break }
        var pt = POINT(x: rect.right / 2, y: rect.bottom * 5 / 8)
        guard ClientToScreen(hwnd, &pt) else { break }
        if GetAncestor(WindowFromPoint(pt), UINT(GA_ROOT)) == hwnd {
          let pixel = GetPixel(screen, pt.x, pt.y)
          ownedSamples += 1
          lastPixel = pixel
          let r = Int(pixel & 255)
          let b = Int((pixel >> 16) & 255)
          if red ? r > b + 80 : b > r + 80 { return }
        }
        _ = SwitchToThread()
      }
      throw XCTSkip("Owned samples \(ownedSamples), last pixel \(lastPixel), expected red \(red)")
    }
    try waitForPixel(red: false)
    let firstMs = Double(now() - start) / 1e6
    var samples: [Double] = []
    let sequence = now()
    for i in 1...180 {
      let begin = now()
      if scroll {
        backend.scrollToOffset(scrollNodeID: id, x: 0, y: Double(i * 40))
      } else {
        renderer.dispatchTap(id)
      }
      try waitForPixel(red: !i.isMultiple(of: 2))
      samples.append(Double(now() - begin) / 1e6)
    }
    let fps = Double(samples.count) * 1e9 / Double(now() - sequence)
    let s = PerfStat.from(samples)
    let report: [String: Any] = [
      "scenario": scroll ? "desktop.scrollPixel" : "desktop.actionPixel",
      "samples": s.count, "mean": s.mean, "p50": s.p50, "p95": s.p95,
      "p99": samples.sorted()[178], "max": s.max, "firstPixelMs": firstMs,
      "observedHz": fps, "over8ms33": samples.filter { $0 > 8.33 }.count,
      "over16ms67": samples.filter { $0 > 16.67 }.count,
    ]
    let data = try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])
    print("[BENCH] " + String(decoding: data, as: UTF8.self))
  }
}
#endif
