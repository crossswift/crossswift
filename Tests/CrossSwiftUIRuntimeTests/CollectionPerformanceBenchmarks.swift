import Dispatch
import XCTest

@testable import CrossSwiftUIRuntime

final class CollectionPerformanceBenchmarks: XCTestCase {
  private struct Record: Identifiable {
    let id: Int
    let name: String
  }

  /// Exclude model generation. Include the first 12 virtual row bindings so a
  /// renderer that only registers a data source cannot report a complete mount.
  @MainActor
  func testTableMount() async throws {
    try requirePerformanceRun()
    for count in [10_000, 100_000, 1_000_000] {
      let data = (0..<count).map { Record(id: $0, name: "Entry \($0)") }
      var samples = [Double]()
      for iteration in 0..<21 {
        StateRegistry.shared.reset()
        let backend = FakeNativeBackend()
        let renderer = NativeRenderer(backend: backend, root: AnyView(Table(data) {
          TableColumn("Name", value: \.name)
        }))
        defer { renderer.unmount() }
        // A synchronous backend can already render from resize.
        let start = DispatchTime.now().uptimeNanoseconds
        renderer.resize(to: Size(width: 320, height: 360))
        renderer.mount()
        let id = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
        for row in 0..<12 {
          _ = try XCTUnwrap(renderer.bindVirtualRow(listID: id, slotID: UInt64(row + 1), rowIndex: row))
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        if iteration > 0 { samples.append(elapsed) }
        XCTAssertEqual(backend.liveNodes[id]?.props.virtualListCount, count)
        XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Entry 11" })
      }
      reportPerformance("table.\(count).mount", samples: samples)
    }
  }

  private final class Probe { var reads = 0 }

  private struct Rows: RandomAccessCollection {
    let startIndex = 17
    let endIndex: Int
    let probe: Probe
    subscript(index: Int) -> Int {
      probe.reads += 1
      return index - startIndex
    }
  }

  private struct GrowingStack: View {
    let probe: Probe
    @State private var count = 10_000
    var body: some View {
      VStack {
        Button("Append") { count += 1 }
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(Rows(endIndex: count + 17, probe: probe), id: \.self) { index in
              Text("Record \(index)").frame(height: index.isMultiple(of: 2) ? 36 : 52)
            }
          }
        }
      }
    }
  }

  @MainActor
  func testAppendToMixedStack() async throws {
    try requirePerformanceRun()
    StateRegistry.shared.reset()
    let probe = Probe()
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(GrowingStack(probe: probe)),
      size: Size(width: 320, height: 480))
    defer { renderer.unmount() }
    renderer.mount()
    let button = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Append"))
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    let oldHeight = try XCTUnwrap(scroll.children.first).frame.height
    var samples = [Double]()
    var maxReads = 0
    for i in 0..<44 {
      probe.reads = 0
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.performTap(button.id)
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      if i >= 4 { samples.append(elapsed) }
      maxReads = max(maxReads, probe.reads)
    }
    let updated = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    XCTAssertGreaterThan(try XCTUnwrap(updated.children.first).frame.height, oldHeight)
    reportPerformance("lazy.mixed.10000.append", samples: samples, counters: ["maxReads": maxReads])
  }

  /// Exercise the non-native fallback, including offscreen placeholder costs.
  @MainActor
  func testCollectionMount() async throws {
    try requirePerformanceRun()
    for grid in [false, true] {
      var samples = [Double]()
      var maxReads = 0
      for iteration in 0..<21 {
        StateRegistry.shared.reset()
        let rows = Rows(endIndex: 1017, probe: Probe())
        let content = ForEach(rows, id: \.self) { index in
          Text("Row \(index)").frame(height: 36)
        }
        let root = grid
          ? AnyView(ScrollView {
            LazyVGrid(columns: [GridItem(.fixed(120)), GridItem(.fixed(120))]) { content }
          })
          : AnyView(List { content })
        let renderer = Renderer(
          backend: FakeBackend(), root: root, size: Size(width: 320, height: 360))
        defer { renderer.unmount() }
        let start = DispatchTime.now().uptimeNanoseconds
        renderer.mount()
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        if iteration > 0 { samples.append(elapsed) }
        maxReads = max(maxReads, rows.probe.reads)
        XCTAssertNotNil(findNode(in: try XCTUnwrap(renderer.tree), text: "Row 0"))
      }
      reportPerformance("\(grid ? "grid" : "list").1000.mount", samples: samples,
        counters: ["maxReads": maxReads])
    }
  }
}
