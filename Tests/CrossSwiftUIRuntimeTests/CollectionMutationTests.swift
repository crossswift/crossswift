import XCTest

@testable import CrossSwiftUIRuntime

final class CollectionMutationTests: XCTestCase {
  private final class Source {
    var ids = Array(0..<600)
    var heights: [Int: Int] = [:]
    var builds: [Int: Int] = [:]
    var reads = 0
  }

  private struct Rows: RandomAccessCollection {
    let ids: [Int]
    let model: Source
    var startIndex: Int { ids.startIndex }
    var endIndex: Int { ids.endIndex }
    subscript(index: Int) -> Int {
      model.reads += 1
      return ids[index]
    }
  }

  private struct Page: View {
    let model: Source
    @State private var revision = 0
    var body: some View {
      let _ = revision
      VStack(spacing: 0) {
        Button("Commit") { revision += 1 }
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(Rows(ids: model.ids, model: model), id: \.self) { row in
              model.builds[row, default: 0] += 1
              return Text("Item \(row)").frame(height: Double(model.heights[row] ?? 36))
            }
          }
        }
      }
    }
  }

  @MainActor
  func testIdentityChangesWhileScrolledMatchMeasuredPrefixGeometry() async throws {
    let model = Source()
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(Page(model: model)),
      size: Size(width: 360, height: 440))
    defer { renderer.unmount() }
    renderer.mount()
    let button = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Commit")).id
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    let key = try XCTUnwrap(scroll.children.first?.lazyCacheKey)
    let cache = LazyHeightCache.shared
    renderer.scroll(id: scroll.id, to: Point(x: 0, y: 4000))
    renderer.renderIfNeeded()

    func commit() throws {
      model.builds.removeAll()
      renderer.performTap(button)
      let view = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
      let stack = try XCTUnwrap(view.children.first)
      XCTAssertEqual(stack.lazyCacheKey, key)
      XCTAssertLessThan(stack.children.count, 100)
      let visible = stack.children.filter { !$0.props.isLazyPlaceholder }
      XCTAssertFalse(visible.isEmpty)
      let ids = try visible.map { try XCTUnwrap($0.explicitID?.base as? Int) }
      let first = try XCTUnwrap(model.ids.firstIndex(of: XCTUnwrap(ids.first)))
      XCTAssertEqual(ids, Array(model.ids[first..<(first + ids.count)]))
      var position = stack.frame.minY
      for (index, id) in model.ids.enumerated() {
        let height = cache.estimatedHeight(stack: key, item: id)
        if index >= first && index < first + ids.count {
          let cell = visible[index - first]
          XCTAssertEqual(cell.frame.minY, position, accuracy: 0.01)
          XCTAssertEqual(cell.frame.height, Double(model.heights[id] ?? 36), accuracy: 0.01)
          XCTAssertNotNil(findNode(in: cell, text: "Item \(id)"))
        }
        position += height + 4
      }
      XCTAssertEqual(stack.frame.maxY, position - 4, accuracy: 0.01)
      XCTAssertTrue(stack.children.filter(\.props.isLazyPlaceholder).allSatisfy {
        $0.frame.maxY <= view.frame.minY || $0.frame.minY >= view.frame.maxY
      })
    }

    // Preserve the three signature IDs and change only two interior items.
    model.ids.swapAt(100, 101)
    try commit()
    XCTAssertTrue(model.builds.values.allSatisfy { $0 == 1 })
    model.ids.insert(-1, at: 100)
    try commit()
    XCTAssertEqual(cache.measuredHeight(stack: key, item: -1), 36)
    model.ids.remove(at: 100)
    try commit()
    XCTAssertNil(cache.measuredHeight(stack: key, item: -1))

    // A new snapshot can invalidate both the old order and its uniform
    // height assumption. A mixed snapshot must keep known ID measurements.
    model.ids.reverse()
    model.heights[499] = 68
    try commit()
    XCTAssertEqual(cache.measuredHeight(stack: key, item: 499), 68)
    model.ids.sort { $0 % 13 < $1 % 13 }
    try commit()
    XCTAssertEqual(cache.measuredHeight(stack: key, item: 499), 68)
    model.ids.removeAll { $0.isMultiple(of: 3) || $0 == 499 }
    try commit()
    XCTAssertNil(cache.measuredHeight(stack: key, item: 499))

    // Shrinking below the virtualization threshold must also prune the
    // measured rows from the large snapshot and each subsequent small one.
    let retired = try XCTUnwrap(model.ids.first { cache.measuredHeight(stack: key, item: $0) != nil })
    model.ids = Array(700..<708)
    try commit()
    XCTAssertNil(cache.measuredHeight(stack: key, item: retired))
    XCTAssertNil(cache.indexedTotalAdvance(stack: key))
    model.ids = Array(800..<808)
    try commit()
    XCTAssertNil(cache.measuredHeight(stack: key, item: 700))
  }

  @MainActor
  func testMeasuredSwapOutsideWindowPreservesPrefixGeometry() async throws {
    let model = Source()
    model.heights = [10: 20, 210: 52]
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(Page(model: model)),
      size: Size(width: 360, height: 440))
    defer { renderer.unmount() }
    renderer.mount()
    let button = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Commit")).id
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    let key = try XCTUnwrap(scroll.children.first?.lazyCacheKey)
    let cache = LazyHeightCache.shared
    for y in [8400.0, 4000.0] {
      renderer.scroll(id: scroll.id, to: Point(x: 0, y: y))
      renderer.renderIfNeeded()
    }
    func verify(containsRow10: Bool = true) throws {
      let view = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
      let stack = try XCTUnwrap(view.children.first)
      let rows = stack.children.filter { !$0.props.isLazyPlaceholder }
      let row = try XCTUnwrap(rows.first { $0.explicitID == AnyHashable(100) })
      XCTAssertTrue(rows.allSatisfy {
        $0.explicitID != AnyHashable(10) && $0.explicitID != AnyHashable(210)
      })
      XCTAssertEqual(cache.measuredHeight(stack: key, item: 10), containsRow10 ? 20 : nil)
      XCTAssertEqual(cache.measuredHeight(stack: key, item: 210), 52)
      let expected = model.ids.prefix(100).reduce(0.0) {
        $0 + cache.estimatedHeight(stack: key, item: $1) + 4
      }
      XCTAssertEqual(row.frame.minY - stack.frame.minY, expected, accuracy: 0.01)
      XCTAssertEqual(cache.indexedRangeExtent(stack: key, range: 0..<100, spacing: 4) + 4,
        expected, accuracy: 0.01)
    }
    try verify()

    // The first, middle, last and all visible IDs are unchanged. Only the
    // contribution of measured rows on either side of the viewport moves.
    model.ids.swapAt(10, 210)
    model.reads = 0
    renderer.performTap(button)
    try verify()
    XCTAssertLessThan(model.reads, 200)

    model.ids.swapAt(10, 210)
    model.reads = 0
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    try verify()
    XCTAssertLessThan(model.reads, 200)

    // A previously unseen ID can displace a measured one. Without a change
    // set a generic collection must be searched to distinguish move/delete.
    model.ids[10] = 900
    renderer.performTap(button)
    try verify(containsRow10: false)
  }

  @MainActor
  func testScrollingMixedHeightsDoesNotRevalidatePreviouslyMeasuredRows() async throws {
    let model = Source()
    model.heights = [1: 20, 2: 52]
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(Page(model: model)),
      size: Size(width: 360, height: 440))
    defer { renderer.unmount() }
    renderer.mount()
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    var maximumReads = 0
    for step in 1...100 {
      model.reads = 0
      renderer.scroll(id: scroll.id, to: Point(x: 0, y: Double(step * 160)))
      renderer.renderIfNeeded()
      maximumReads = max(maximumReads, model.reads)
    }
    XCTAssertLessThan(maximumReads, 80)
    let view = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    XCTAssertNotNil(findNode(in: view, text: "Item 400"))
  }

  private final class Token: Hashable {
    static func == (lhs: Token, rhs: Token) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
  }

  func testReusingOnePositionDoesNotRetainDeletedIDsOrWalkAMillionRows() {
    let cache = LazyHeightCache()
    let key = ViewPath()
    weak var deleted: Token?
    for _ in 0..<256 {
      let next = Token()
      var reads = 0
      XCTAssertTrue(cache.prepareExtentIndex(
        stack: key, count: 1_000_000, spacing: 4,
        firstID: 0, midID: 500_000, lastID: 999_999, revalidate: true,
        itemIDAt: { position in
          reads += 1
          return position == 100 ? AnyHashable(next) : AnyHashable(position)
        }))
      XCTAssertNil(deleted)
      XCTAssertLessThanOrEqual(reads, 1)
      XCTAssertTrue(cache.bindExtentIndex(stack: key, itemID: next, at: 100))
      cache.record(stack: key, item: next, height: 36)
      XCTAssertEqual(cache.indexedTotalAdvance(stack: key), 40_000_000)
      deleted = next
    }
  }
}
