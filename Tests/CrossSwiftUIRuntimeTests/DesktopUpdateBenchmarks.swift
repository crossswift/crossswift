import Foundation
import XCTest
@testable import CrossSwiftUIRuntime

final class DesktopUpdateBenchmarks: XCTestCase {
  private struct Page: View {
    @State private var tick = 0
    var body: some View {
      VStack {
        Button("Tick \(tick)") { tick += 1 }
        ScrollView {
          VStack(spacing: 0) {
            ForEach(0..<240, id: \.self) { i in Text("Item \(i)").frame(height: 30) }
          }
        }
      }
    }
  }

  @MainActor
  func testTick() async throws {
    try requirePerformanceRun()
    for desktop in [false, true] {
      try measureUpdate(desktop: desktop)
    }
  }

  @MainActor
  private func measureUpdate(desktop: Bool) throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    if desktop { backend.environment.configureDesktopControls() }
    let prefix = desktop ? "desktop.tick" : "tick"
    let renderer = NativeRenderer(backend: backend, root: AnyView(Page()))
    defer { renderer.unmount() }
    renderer.resize(to: Size(width: 360, height: 360))
    renderer.mount()
    let button = try XCTUnwrap(renderer.firstNodeID(of: .button))
    let scroll = try XCTUnwrap(renderer.firstNodeID(of: .scrollView))
    let n = 180
    var elapsed: [Double] = []
    var passes: [NativeRenderStats] = []
    for i in 1...n {
      backend.resetHistory()
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.dispatchTap(button)
      let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      XCTAssertEqual(backend.liveNodes[button]?.props.text, "Tick \(i)")
      XCTAssertEqual(renderer.firstNodeID(of: .scrollView), scroll)
      XCTAssertEqual(backend.beginCommitCount, 1)
      elapsed.append(ms)
      passes.append(renderer.lastStats)
    }
    let live = backend.liveNodes.values.filter { $0.props.text.hasPrefix("Item ") }
    XCTAssertEqual(live.count, 240)
    reportPerformance("\(prefix).total", samples: elapsed, counters: [
      "nodes": renderer.liveNodeCount, "visited": passes.reduce(0) { $0 + $1.visitedCount },
      "frames": passes.reduce(0) { $0 + $1.frameUpdatesCount },
      "created": passes.reduce(0) { $0 + $1.createdCount },
      "removed": passes.reduce(0) { $0 + $1.removedCount },
      "updated": passes.reduce(0) { $0 + $1.updatedCount }])
    reportPerformance("\(prefix).evaluate", samples: passes.map(\.evaluateMs))
    reportPerformance("\(prefix).layout", samples: passes.map(\.layoutMs))
    reportPerformance("\(prefix).coalesce", samples: passes.map(\.coalesceMs))
    reportPerformance("\(prefix).reconcile", samples: passes.map(\.reconcileMs))
    reportPerformance("\(prefix).fakeCommit", samples: passes.map(\.commitMs))
  }
}
