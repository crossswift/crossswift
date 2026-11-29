#if os(Windows)
import CrossSwiftUI
import NativeAPI
import SwiftUIRuntime
import WinSDK
import XCTest

final class WinUIBackendTests: XCTestCase {
  func testWinUIBackendMountsCounterAndTenThousandRowVirtualList() throws {
    try MainActor.assumeIsolated {
    guard WinUIBackend.isAvailable else {
      throw XCTSkip("CrossSwiftUIWinUI.dll not present; run scripts/build-winui3.ps1 to enable WinUI 3 tests")
    }

    WindowsDrawingBackend.prepareApplication()
    var evaluatedRows = 0

    struct ProbeView: SwiftUIRuntime.View {
      let onRowEval: () -> Void
      @State private var count = 0
      @State private var enabled = true

      var body: some SwiftUIRuntime.View {
        VStack(spacing: 8) {
          HStack(spacing: 8) {
            Text("Count: \(count)")
            Button("Increment") { count += 1 }
            Toggle("Active", isOn: $enabled)
          }
          ScrollView {
            LazyVStack(spacing: 4) {
              ForEach(0..<10_000, id: \.self) { index in
                RowItem(index: index, onEval: onRowEval)
              }
            }
          }
        }
        .padding(12)
      }
    }

    struct RowItem: SwiftUIRuntime.View {
      let index: Int
      let onEval: () -> Void
      var body: some SwiftUIRuntime.View {
        let _ = onEval()
        return HStack(spacing: 8) {
          Text("Item #\(index)")
          Spacer()
          Text("Value \(index)")
        }
        .padding(6)
      }
    }

    let window = try XCTUnwrap(NativeAPI.Window.create())
    window.setContentSize(NativeAPI.Size(width: 640, height: 480))
    guard let backend = WinUIBackend(window: window) else {
      XCTFail("WinUIBackend failed to initialize: \(WinUIBackend.lastError)")
      return
    }

    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ProbeView { evaluatedRows += 1 })
    )
    renderer.mount()
    window.show()
    backend.syncSize()

    // Pump the Win32/DispatcherQueue message loop briefly so WinUI 3's
    // ItemsRepeater performs its initial viewport realization pass.
    let deadline = GetTickCount64() + 300
    var msg = MSG()
    while GetTickCount64() < deadline {
      while PeekMessageW(&msg, nil, 0, 0, UINT(PM_REMOVE)) {
        TranslateMessage(&msg)
        DispatchMessageW(&msg)
      }
      if evaluatedRows > 0 { break }
      Sleep(5)
    }

    defer {
      renderer.unmount()
      _ = window.close()
    }

    // ItemsRepeater must actually bind visible rows AND never materialize all 10,000.
    print("[WinUIBackendTests] 10,000-row virtual list initial evaluatedRows=\(evaluatedRows)")
    XCTAssertGreaterThan(evaluatedRows, 0, "WinUI 3 ItemsRepeater should bind visible viewport rows")
    XCTAssertLessThan(evaluatedRows, 200, "WinUI 3 ItemsRepeater must virtualize 10,000 rows")
    XCTAssertNotNil(renderer.rootNodeID)

    // Scroll 100 steps through the 10,000-row list on real WinUI 3 ScrollViewer + ItemsRepeater
    // and measure per-step frame times (median / P95) plus recycled slot stability.
    let scrollID = try XCTUnwrap(renderer.firstNodeID(of: .scrollView))
    var stepTimesMs: [Double] = []
    let beforeScrollEvals = evaluatedRows
    for step in 1...100 {
      let t0 = Date.timeIntervalSinceReferenceDate
      backend.scrollToOffset(scrollNodeID: scrollID, x: 0, y: Double(step * 48), animated: false)
      while PeekMessageW(&msg, nil, 0, 0, UINT(PM_REMOVE)) {
        TranslateMessage(&msg)
        DispatchMessageW(&msg)
      }
      let dt = (Date.timeIntervalSinceReferenceDate - t0) * 1000.0
      stepTimesMs.append(dt)
    }
    stepTimesMs.sort()
    let p50 = stepTimesMs[stepTimesMs.count / 2]
    let p95 = stepTimesMs[Int(Double(stepTimesMs.count) * 0.95)]
    let maxMs = stepTimesMs.last ?? 0
    print(String(
      format: "[WinUIBackendTests] 100-step 10k-row scroll: p50=%.2fms p95=%.2fms max=%.2fms evalDelta=%d liveNodes=%d",
      p50, p95, maxMs, evaluatedRows - beforeScrollEvals, renderer.liveNodeCount
    ))
    XCTAssertLessThan(renderer.liveNodeCount, 400, "Recycled WinUI 3 row pool must keep live node count bounded")
    }
  }
}
#endif
