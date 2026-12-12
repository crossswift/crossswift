import Dispatch
import XCTest
@testable import CrossSwiftUIRuntime

/// Time the framework's reaction to a model change independently of building
/// the model. Validate the actual cells and their coordinates after each pass.
final class CollectionMutationBenchmarks: XCTestCase {
  private final class Model {
    var ids: [Int]
    var revisions: [Int: Int] = [:]
    var mixed = false
    var reads = 0
    var builds = 0
    init(_ ids: [Int]) { self.ids = ids }
  }

  private struct Rows: RandomAccessCollection {
    let ids: [Int]
    let model: Model
    var startIndex: Int { ids.startIndex }
    var endIndex: Int { ids.endIndex }
    subscript(index: Int) -> Int {
      model.reads += 1
      return ids[index]
    }
  }

  private struct Page: View {
    let model: Model
    @State private var revision = 0
    var body: some View {
      let _ = revision
      VStack(spacing: 0) {
        Button("Apply") { revision += 1 }
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(Rows(ids: model.ids, model: model), id: \.self) { id in
              model.builds += 1
              return Text("ID \(id) v\(model.revisions[id, default: 0])")
                .frame(height: model.mixed && id.isMultiple(of: 2) ? 52 : 36)
            }
          }
        }
      }
    }
  }

  /// Distinct measured heights must follow their IDs through an arbitrary
  /// reorder. Exercise the exact remap path separately from uniform rows.
  @MainActor
  func testMixedHeightReorderWhileScrolled() async throws {
    try requirePerformanceRun()
    let base = Array(0..<100_000)
    let sorted = base.sorted { $0 % 127 < $1 % 127 }
    StateRegistry.shared.reset()
    let model = Model(base)
    model.mixed = true
    let backend = FakeBackend()
    let renderer = Renderer(backend: backend, root: AnyView(Page(model: model)),
      size: Size(width: 320, height: 480))
    defer { renderer.unmount() }
    renderer.mount()
    let button = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Apply")).id
    let scrollID = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll)).id
    renderer.scroll(id: scrollID, to: Point(x: 0, y: 480_000))
    renderer.renderIfNeeded()
    var times: [Double] = []
    var maxReads = 0
    var maxBuilds = 0
    for iteration in 0..<24 {
      backend.reset()
      model.ids = iteration.isMultiple(of: 2) ? sorted : base
      model.reads = 0
      model.builds = 0
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.performTap(button)
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      if iteration >= 4 { times.append(elapsed) }
      maxReads = max(maxReads, model.reads)
      maxBuilds = max(maxBuilds, model.builds)
      let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
      let stack = try XCTUnwrap(scroll.children.first)
      let cells = stack.children.filter { !$0.props.isLazyPlaceholder }
      let ids = try cells.map { try XCTUnwrap($0.explicitID?.base as? Int) }
      let first = try XCTUnwrap(model.ids.firstIndex(of: XCTUnwrap(ids.first)))
      XCTAssertEqual(ids, Array(model.ids[first..<(first + ids.count)]))
      XCTAssertLessThan(cells.count, 80)
      for (id, cell) in zip(ids, cells) {
        XCTAssertEqual(cell.frame.height, id.isMultiple(of: 2) ? 52 : 36, accuracy: 0.01)
      }
      XCTAssertTrue(stack.children.filter(\.props.isLazyPlaceholder).allSatisfy {
        $0.frame.maxY <= scroll.frame.minY || $0.frame.minY >= scroll.frame.maxY
      })
    }
    reportPerformance("lazy.mixed.100000.reorder", samples: times,
      counters: ["maxReads": maxReads, "maxBuilds": maxBuilds])
  }

  @MainActor
  func testMutationsInScrolledMillionRows() async throws {
    try requirePerformanceRun()
    let base = Array(0..<1_000_000)
    let first = 100_000
    var inserted = base
    inserted.insert(-1, at: first)
    let sorted = base.sorted { $0 % 127 < $1 % 127 }
    let filtered = sorted.filter { !$0.isMultiple(of: 5) }

    StateRegistry.shared.reset()
    let model = Model(base)
    let backend = FakeBackend()
    let renderer = Renderer(backend: backend, root: AnyView(Page(model: model)),
      size: Size(width: 320, height: 480))
    defer { renderer.unmount() }
    renderer.mount()
    let button = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Apply")).id
    let scrollID = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll)).id
    renderer.scroll(id: scrollID, to: Point(x: 0, y: Double(first * 40)))
    renderer.renderIfNeeded()

    var timings: [String: [Double]] = [:]
    var reads: [String: Int] = [:]
    var builds: [String: Int] = [:]
    func commit(_ operation: String, _ ids: [Int], warmup: Bool) throws {
      backend.reset()
      model.ids = ids
      model.reads = 0
      model.builds = 0
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.performTap(button)
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      if !warmup {
        timings[operation, default: []].append(elapsed)
        reads[operation] = max(reads[operation, default: 0], model.reads)
        builds[operation] = max(builds[operation, default: 0], model.builds)
      }
      let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
      let stack = try XCTUnwrap(scroll.children.first)
      XCTAssertEqual(stack.frame.height, Double(ids.count * 40 - 4), accuracy: 0.1)
      XCTAssertLessThan(stack.children.count, 80)
      XCTAssertLessThan(model.builds, 80)
      for offset in 0..<10 {
        let id = ids[first + offset]
        let label = "ID \(id) v\(model.revisions[id, default: 0])"
        let cell = try XCTUnwrap(findNode(in: stack, text: label))
        XCTAssertEqual(cell.frame.minY + cell.frame.height / 2, scroll.frame.minY + Double(offset * 40 + 18), accuracy: 0.1)
      }
    }
    for step in 0..<21 {
      try commit("insert", inserted, warmup: step == 0)
      try commit("delete", base, warmup: step == 0)
      try commit("sort", sorted, warmup: step == 0)
      try commit("filter", filtered, warmup: step == 0)
      try commit("restore", base, warmup: step == 0)
    }

    // A reproducible burst of 1000 writes. Every fourth write hits a visible
    // ID and the rest are chosen from the entire model.
    var seed: UInt64 = 0xA51CE
    let resources = BenchmarkResources()
    for step in 0..<1000 {
      seed = seed &* 6364136223846793005 &+ 1
      let id = step.isMultiple(of: 4) ? first + Int(seed >> 32) % 10 : Int(seed >> 32) % base.count
      model.revisions[id, default: 0] += 1
      try commit("random", base, warmup: false)
    }
    let changes = withExtendedLifetime((inserted, sorted, filtered)) { resources.changes() }
    for operation in timings.keys.sorted() {
      var counters = operation == "random" ? changes : [:]
      counters["maxReads"] = reads[operation]
      counters["maxBuilds"] = builds[operation]
      reportPerformance("lazy.scrolled.1000000.\(operation)", samples: timings[operation]!, counters: counters)
    }
  }
}
