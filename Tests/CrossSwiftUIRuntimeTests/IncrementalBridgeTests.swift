import XCTest
@testable import CrossSwiftUIRuntime

final class IncrementalBridgeTests: XCTestCase {
  func testStablePreorderCanChangeChildAndRootOrderAndThenRemoveNodes() {
    let tracker = SnapshotDeltaTracker<Int, Int>()
    typealias Item = SnapshotTreeItem<Int, Int>
    let a = Item(key: 1, payload: 1, childKeys: [2])
    let b = Item(key: 2, payload: 2)
    XCTAssertEqual(tracker.diff(rootOrder: [1], items: [a, b]).mode, .full)
    let plain = Item(key: 1, payload: 1)
    let roots = tracker.diff(rootOrder: [1, 2], items: [plain, b])
    XCTAssertTrue(roots.rootOrderChanged)
    XCTAssertEqual(roots.childOrders.map(\.children), [[]])
    XCTAssertEqual(tracker.diff(rootOrder: [1, 2], items: [plain, b]).mode, .noop)
    let removed = tracker.diff(rootOrder: [1], items: [plain])
    XCTAssertEqual(removed.removes, [2])
    XCTAssertTrue(removed.childOrders.isEmpty)
    XCTAssertEqual(tracker.diff(rootOrder: [1], items: [a, b]).childOrders.map(\.children), [[2]])
  }

  private struct ToggleView: View {
    @State private var on = false
    var body: some View {
      VStack {
        Button("Toggle") { on.toggle() }
        Text("Status").foregroundColor(on ? .red : .blue)
      }
    }
  }

  @MainActor
  func testMultipleCommitsBetweenEncodesAndStructuralResync() async throws {
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(ToggleView()))
    defer { renderer.unmount() }
    renderer.mount()
    let id = try XCTUnwrap(renderer.firstNodeID(of: .button))
    let initial = renderer.encodeTreeDelta()
    XCTAssertEqual(initial.mode, .full)
    renderer.dispatchTap(id)
    renderer.dispatchTap(id)
    XCTAssertEqual(renderer.encodeTreeDelta().mode, .noop)
    renderer.dispatchTap(id)
    XCTAssertEqual(renderer.encodeTreeDelta().upserts.map(\.props.foreground), [.red])
    renderer.resize(to: Size(width: 150, height: 200))
    let resized = renderer.encodeTreeDelta()
    let all = renderer.encodeTreeDelta(forceFull: true)
    let oldFrames = Dictionary(uniqueKeysWithValues: initial.upserts.map { ($0.id, $0.frame) })
    XCTAssertEqual(resized.upserts.map(\.id), all.upserts.filter { oldFrames[$0.id] != $0.frame }.map(\.id))
    renderer.setRoot(AnyView(Text("New root")))
    let replacement = renderer.encodeTreeDelta()
    XCTAssertTrue(replacement.removes.contains(id))
    XCTAssertEqual(replacement.upserts.map(\.props.text), ["New root"])
    renderer.deltaEncoder.reset()
    XCTAssertEqual(renderer.encodeTreeDelta().mode, .full)
  }

  func testNativeLayoutDoesNotDoubleCount() {
    var stats = NativeRenderStats()
    stats.coalesceMs = 5
    stats.layoutMs = 2
    let monitor = PerfMonitor(warmup: 0)
    monitor.record(nativeStats: stats)
    let snapshot = monitor.snapshot()
    XCTAssertEqual(snapshot.total.mean, 5)
    XCTAssertEqual(snapshot.normalize.mean, 3)
    XCTAssertEqual(snapshot.layout.mean, 2)
  }
}
