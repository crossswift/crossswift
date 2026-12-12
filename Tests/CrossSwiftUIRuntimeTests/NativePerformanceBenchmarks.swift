import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class NativePerformanceBenchmarks: XCTestCase {
  private struct SidebarPage: View {
    @State private var selection = 0
    var body: some View {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(0..<20, id: \.self) { index in
            Button("Section \(index)") { selection = index }
              .foregroundColor(index == selection ? .blue : .gray)
          }
        }
        .frame(width: 180)
        ScrollView {
          VStack(alignment: .leading, spacing: 6) {
            Text("Details \(selection)").font(.title)
            ForEach(0..<40, id: \.self) { index in
              HStack(spacing: 8) {
                VStack(alignment: .leading) {
                  Text("Record \(selection)-\(index)")
                  Text("Updated \(index) days ago").foregroundColor(.gray)
                }
                Spacer()
                Button("Inspect \(index)") {}
              }
              .padding(6)
              .background(index.isMultiple(of: 2) ? Color.gray.opacity(0.1) : Color.clear)
            }
          }
          .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }

  @MainActor
  func testHotSidebarSwitch() async throws {
    try requirePerformanceRun()
    try runHotSidebar(desktop: false)
    try runHotSidebar(desktop: true)
  }

  @MainActor
  private func runHotSidebar(desktop: Bool) throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    if desktop {
      backend.environment.configureDesktopControls()
      backend.environment.openURL = OpenURLAction { _ in .handled }
    }
    let prefix = desktop ? "desktop.sidebar" : "sidebar"
    let renderer = NativeRenderer(backend: backend, root: AnyView(SidebarPage()))
    defer { renderer.unmount() }
    renderer.resize(to: Size(width: 960, height: 720))
    renderer.mount()
    let buttons = try (0...1).map { index in
      try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.text == "Section \(index)"
      }?.key)
    }
    var elapsed: [Double] = []
    var passes: [NativeRenderStats] = []
    for step in 1...84 {
      let page = step % 2
      backend.resetHistory()
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.dispatchTap(buttons[page])
      let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Record \(page)-39" })
      XCTAssertEqual(backend.beginCommitCount, 1)
      if step > 4 {
        elapsed.append(ms)
        passes.append(renderer.lastStats)
      }
    }
    reportPerformance("\(prefix).switch", samples: elapsed, counters: [
      "nodes": renderer.liveNodeCount,
      "visited": passes.reduce(0) { $0 + $1.visitedCount },
      "frames": passes.reduce(0) { $0 + $1.frameUpdatesCount },
      "created": passes.reduce(0) { $0 + $1.createdCount },
      "removed": passes.reduce(0) { $0 + $1.removedCount },
      "updated": passes.reduce(0) { $0 + $1.updatedCount },
    ])
    reportPerformance("\(prefix).evaluate", samples: passes.map(\.evaluateMs))
    reportPerformance("\(prefix).normalizeThroughCoalesce", samples: passes.map(\.coalesceMs))
    reportPerformance("\(prefix).layout", samples: passes.map(\.layoutMs))
    reportPerformance("\(prefix).reconcile", samples: passes.map(\.reconcileMs))
    reportPerformance("\(prefix).fakeCommit", samples: passes.map(\.commitMs))
  }

  func testSnapshotDiff() throws {
    try requirePerformanceRun()
    typealias Item = SnapshotTreeItem<String, String>
    let tracker = SnapshotDeltaTracker<String, String>()
    let children = (0..<1000).map { "key-\($0)" }
    let frames = (0...1).map { state in
      [Item(key: "root", payload: "", childKeys: children)] +
        children.enumerated().map { index, key in
          Item(key: key, payload: index == 500 ? "Changed \(state)" : "Label \(index)")
        }
    }
    XCTAssertEqual(tracker.diff(rootOrder: ["root"], items: frames[0]).mode, .full)
    var samples: [Double] = []
    for step in 1...204 {
      let frame = frames[step % 2]
      let start = DispatchTime.now().uptimeNanoseconds
      let delta = tracker.diff(rootOrder: ["root"], items: frame)
      let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      XCTAssertEqual(delta.mode, .delta)
      XCTAssertEqual(delta.upserts.map(\.key), ["key-500"])
      XCTAssertTrue(delta.removes.isEmpty && delta.childOrders.isEmpty)
      if step > 4 { samples.append(ms) }
    }
    reportPerformance("bridge.snapshot.1000", samples: samples)
  }

  private struct BridgePage: View {
    @State private var on = false
    var body: some View {
      VStack {
        Button("Toggle") { on.toggle() }
        Text("Value").foregroundColor(on ? .blue : .red)
        ForEach(0..<256, id: \.self) { index in
          Text("Row \(index)")
        }
      }
    }
  }

  @MainActor
  func testRetainedBridge() async throws {
    try requirePerformanceRun()
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(BridgePage()))
    renderer.resize(to: Size(width: 640, height: 480))
    renderer.mount()
    let button = try XCTUnwrap(renderer.firstNodeID(of: .button))
    XCTAssertEqual(renderer.encodeTreeDelta().mode, .full)
    var deltas: [Double] = []
    var noops: [Double] = []
    for step in 1...84 {
      backend.resetHistory()
      renderer.dispatchTap(button)
      let start = DispatchTime.now().uptimeNanoseconds
      let delta = renderer.encodeTreeDelta()
      let mid = DispatchTime.now().uptimeNanoseconds
      let idle = renderer.encodeTreeDelta()
      let end = DispatchTime.now().uptimeNanoseconds
      XCTAssertEqual(delta.mode, .delta)
      XCTAssertEqual(delta.upserts.map(\.props.text), ["Value"])
      XCTAssertEqual(idle.mode, .noop)
      if step > 4 {
        deltas.append(Double(mid - start) / 1e6)
        noops.append(Double(end - mid) / 1e6)
      }
    }
    reportPerformance("bridge.retained.delta", samples: deltas, counters: ["nodes": renderer.liveNodeCount])
    reportPerformance("bridge.retained.noop", samples: noops)
  }
}
