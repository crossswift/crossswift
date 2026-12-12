import XCTest

@testable import CrossSwiftUIRuntime

final class CollectionVirtualizationTests: XCTestCase {
  private final class Probe { var reads = 0 }
  private struct Rows: RandomAccessCollection {
    let startIndex = 37
    let endIndex = 1_000_037
    let probe: Probe
    subscript(index: Int) -> Int {
      probe.reads += 1
      return index - startIndex
    }
  }

  @MainActor
  func testMixedFirstViewportDoesNotReadTheOffscreenGap() async throws {
    let rows = Rows(probe: Probe())
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
      LazyVStack(spacing: 4) {
        ForEach(rows, id: \.self) { index in
          Text("Row \(index)").frame(height: index.isMultiple(of: 2) ? 36 : 52)
        }
      }
    }), size: Size(width: 320, height: 480))
    defer { renderer.unmount() }
    renderer.mount()
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    let stack = try XCTUnwrap(scroll.children.first)
    XCTAssertLessThan(rows.probe.reads, 100)
    let visible = stack.children.filter { !$0.props.isLazyPlaceholder }
    let measured = visible.reduce(0.0) { $0 + $1.frame.height }
    let average = measured / Double(visible.count)
    XCTAssertEqual(stack.frame.height, (average + 4) * Double(rows.count) - 4, accuracy: 0.01)
    rows.probe.reads = 0
    renderer.scroll(id: scroll.id, to: Point(x: 0, y: 16_000_000))
    renderer.renderIfNeeded()
    XCTAssertLessThan(rows.probe.reads, 200)
    let updated = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    let actual = try XCTUnwrap(updated.children.first)
    XCTAssertTrue(actual.children.contains { !$0.props.isLazyPlaceholder && $0.frame.minY < 480 && $0.frame.maxY > 0 })
    XCTAssertTrue(actual.children.filter(\.props.isLazyPlaceholder).allSatisfy {
      $0.frame.minY >= 480 || $0.frame.maxY <= 0
    })
  }

  @MainActor
  func testListScrollKeepsSelectionOnTheCorrectRow() async throws {
    let rows = Rows(probe: Probe())
    var selected: Int?
    let selection = Binding<Int?>(get: { selected }, set: { selected = $0 })
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(List(selection: selection) {
      ForEach(rows, id: \.self) { index in
        Text("Entry \(index)").frame(height: 30).tag(index)
      }
    }), size: Size(width: 320, height: 360))
    defer { renderer.unmount() }
    renderer.mount()
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    XCTAssertLessThan(rows.probe.reads, 100)
    rows.probe.reads = 0
    renderer.scroll(id: scroll.id, to: Point(x: 0, y: 21_000))
    renderer.renderIfNeeded()
    XCTAssertLessThan(rows.probe.reads, 100)
    let button = try XCTUnwrap(allNodes(XCTUnwrap(renderer.tree)).first {
      $0.kind == .styledButton && $0.frame.minY > 0 && $0.frame.maxY < 360
    })
    let id = try XCTUnwrap(button.explicitID?.base as? Int)
    XCTAssertGreaterThan(id, 100)
    XCTAssertNotNil(findNode(in: button, text: "Entry \(id)"))
    renderer.performTap(button.id)
    XCTAssertEqual(selected, id)
  }

  @MainActor
  func testUnmountReleasesOnlyTheOwningRootsMeasurements() async throws {
    func mount() -> Renderer {
      let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
        LazyVStack {
          ForEach(0..<100) { index in Text("Entry \(index)").frame(height: 30) }
        }
      }), size: Size(width: 320, height: 360))
      renderer.mount()
      return renderer
    }
    let first = mount(), second = mount()
    defer { second.unmount() }
    let a = try XCTUnwrap(first.tree?.children.first?.lazyCacheKey)
    let b = try XCTUnwrap(second.tree?.children.first?.lazyCacheKey)
    let cache = LazyHeightCache.shared
    XCTAssertTrue(cache.hasSamples(stack: a))
    XCTAssertNotNil(cache.indexedTotalAdvance(stack: a))
    first.unmount()
    XCTAssertFalse(cache.hasSamples(stack: a))
    XCTAssertNil(cache.indexedTotalAdvance(stack: a))
    XCTAssertNil(cache.stackViewport(stack: a))
    XCTAssertTrue(cache.hasSamples(stack: b))
    XCTAssertNotNil(cache.indexedTotalAdvance(stack: b))
  }

  @MainActor
  func testGridRealizesOnlyViewportLinesAndPreservesTrackGeometry() async throws {
    for vertical in [true, false] {
      let rows = Rows(probe: Probe())
      let cells = ForEach(rows, id: \.self) { index in
        Text("Cell \(index)").frame(width: 60, height: 40)
      }
      let root = vertical
        ? AnyView(ScrollView {
          LazyVGrid(columns: [GridItem(.fixed(80)), GridItem(.fixed(80))], spacing: 4) { cells }
        })
        : AnyView(ScrollView(.horizontal) {
          LazyHGrid(rows: [GridItem(.fixed(40)), GridItem(.fixed(40))], spacing: 4) { cells }
        })
      let renderer = Renderer(
        backend: FakeBackend(), root: root, size: Size(width: 320, height: 360))
      defer { renderer.unmount() }
      renderer.mount()
      let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
      let content = try XCTUnwrap(scroll.children.first)
      let step = vertical ? 44.0 : 64.0
      XCTAssertEqual(vertical ? content.frame.height : content.frame.width,
        500_000 * step - 4, accuracy: 0.1)
      XCTAssertLessThan(rows.probe.reads, 160)
      rows.probe.reads = 0
      let offset = 200_000 * step
      renderer.scroll(id: scroll.id, to: vertical ? Point(x: 0, y: offset) : Point(x: offset, y: 0))
      renderer.renderIfNeeded()
      let updated = try XCTUnwrap(renderer.tree)
      let a = try XCTUnwrap(findNode(in: updated, text: "Cell 400000"))
      let b = try XCTUnwrap(findNode(in: updated, text: "Cell 400001"))
      let c = try XCTUnwrap(findNode(in: updated, text: "Cell 400002"))
      XCTAssertLessThan(rows.probe.reads, 160)
      XCTAssertEqual(vertical ? b.frame.minX - a.frame.minX : b.frame.minY - a.frame.minY,
        vertical ? 84 : 44, accuracy: 0.1)
      XCTAssertEqual(vertical ? c.frame.minY - a.frame.minY : c.frame.minX - a.frame.minX,
        step, accuracy: 0.1)
    }
  }

  @MainActor
  func testGridScrollReaderTargetsAnInteriorCellInTheFinalPartialLine() async throws {
    var proxy: ScrollViewProxy?
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollViewReader { reader in
      proxy = reader
      return ScrollView {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(80)), count: 3), spacing: 4) {
          ForEach(0..<1_001) { index in Text("Cell \(index)").frame(height: 40) }
        }
      }
    }), size: Size(width: 320, height: 360))
    defer { renderer.unmount() }
    renderer.mount()
    try XCTUnwrap(proxy).scrollTo(1_000, anchor: .bottom)
    renderer.renderIfNeeded()
    let cell = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Cell 1000"))
    XCTAssertGreaterThan(cell.frame.maxY, 0)
    XCTAssertLessThanOrEqual(cell.frame.maxY, 360.1)
  }

  private final class Events {
    var appearances = 0
    var disappearances = 0
  }

  private struct StatefulCell: View {
    let id: Int
    let events: Events
    @State private var taps = 0

    var body: some View {
      Button("Cell \(id) taps \(taps)") { taps += 1 }
        .onAppear { if id == 1 { events.appearances += 1 } }
        .onDisappear { if id == 1 { events.disappearances += 1 } }
    }
  }

  private struct MutableGrid: View {
    let events: Events
    @State private var prepend = false
    var body: some View {
      VStack {
        Button("Prepend") { prepend.toggle() }
        ScrollView {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
            ForEach((prepend ? -1 : 0)..<201) { id in
              VStack { StatefulCell(id: id, events: events) }
                .frame(height: 40)
            }
          }
        }
      }
    }
  }

  @MainActor
  func testResizingAndMovingACellAcrossLinesPreservesItsStateAndLifetime() async throws {
    let events = Events()
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(MutableGrid(events: events)),
      size: Size(width: 400, height: 360))
    defer { renderer.unmount() }
    renderer.mount()
    func node(_ text: String) throws -> Element {
      try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: text))
    }
    renderer.performTap(try node("Cell 1 taps 0").id)
    let old = try node("Cell 1 taps 1")
    renderer.resize(to: Size(width: 600, height: 360))
    renderer.renderIfNeeded()
    XCTAssertGreaterThan(try node("Cell 1 taps 1").frame.minX, old.frame.minX)
    renderer.performTap(try node("Prepend").id)
    let moved = try node("Cell 1 taps 1")
    XCTAssertLessThan(moved.frame.minX, old.frame.minX)
    XCTAssertGreaterThan(moved.frame.minY, old.frame.minY)
    renderer.performTap(try node("Prepend").id)
    XCTAssertEqual(try node("Cell 1 taps 1").frame.minY, old.frame.minY, accuracy: 0.1)
    XCTAssertEqual(events.appearances, 1)
    XCTAssertEqual(events.disappearances, 0)
  }

  @MainActor
  func testConditionalAndMultiCellBuildersKeepFlattenedGridPositions() async throws {
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
      LazyVGrid(columns: [GridItem(.fixed(90)), GridItem(.fixed(90))], spacing: 4) {
        ForEach(0..<200) { index in
          if !index.isMultiple(of: 2) {
            Text("Left \(index)")
            Text("Right \(index)")
          }
        }
      }
    }), size: Size(width: 320, height: 360))
    defer { renderer.unmount() }
    renderer.mount()
    let tree = try XCTUnwrap(renderer.tree)
    let left = try XCTUnwrap(findNode(in: tree, text: "Left 1"))
    let right = try XCTUnwrap(findNode(in: tree, text: "Right 1"))
    let next = try XCTUnwrap(findNode(in: tree, text: "Left 3"))
    XCTAssertNil(findNode(in: tree, text: "Left 0"))
    XCTAssertEqual(left.frame.minY, right.frame.minY, accuracy: 0.1)
    XCTAssertGreaterThan(right.frame.minX, left.frame.minX)
    XCTAssertGreaterThan(next.frame.minY, left.frame.minY)
    XCTAssertEqual(next.frame.minX, left.frame.minX, accuracy: 0.1)
  }

  func testDiscardedStacksDoNotKeepPathsAliveInAMountedWindow() {
    let cache = LazyHeightCache()
    let root = ViewPath()
    let live = root.appending(id: -1)
    cache.record(stack: live, item: 0, height: 48)
    for page in 0..<1024 {
      weak var old: ViewPath?
      do {
        let path = root.appending(id: page)
        old = path
        XCTAssertFalse(cache.hasSamples(stack: path))
        cache.record(stack: path, item: 0, height: 42)
      }
      XCTAssertNil(old)
    }
    withExtendedLifetime(live) {
      XCTAssertEqual(cache.measuredHeight(stack: root.appending(id: -1), item: 0), 48)
    }
  }

  func testMeasuredIDsRemapOnPrependAndDisappearAfterARebuild() {
    let cache = LazyHeightCache()
    let key = ViewPath()
    let count = 1_000_000
    let id: (Int) -> AnyHashable = { AnyHashable($0) }
    XCTAssertTrue(cache.prepareExtentIndex(
      stack: key, count: count, spacing: 2, firstID: 0, midID: 500_000, lastID: 999_999, itemIDAt: id))
    for index in [5, 999_990] {
      XCTAssertTrue(cache.bindExtentIndex(stack: key, itemID: index, at: index))
      cache.record(stack: key, item: index, height: index == 5 ? 10 : 50)
    }
    XCTAssertTrue(cache.bindExtentIndex(stack: key, itemID: 5, at: 5))
    XCTAssertFalse(cache.bindExtentIndex(stack: key, itemID: 5, at: 4))
    XCTAssertFalse(cache.bindExtentIndex(stack: key, itemID: 4, at: 5))
    cache.record(stack: key, item: 5, height: 20)
    XCTAssertTrue(cache.bindExtentIndex(stack: key, itemID: 5, at: 5))
    XCTAssertEqual(cache.indexedRangeExtent(stack: key, range: 5..<6, spacing: 2), 20)
    cache.record(stack: key, item: 5, height: 10)
    var reads = 0
    XCTAssertTrue(cache.prepareExtentIndex(
      stack: key, count: count + 1, spacing: 2, firstID: -1, midID: 499_999, lastID: 999_999,
      itemIDAt: { reads += 1; return AnyHashable($0 - 1) }))
    XCTAssertLessThanOrEqual(reads, 4)
    XCTAssertEqual(cache.indexedRangeExtent(stack: key, range: 6..<7, spacing: 2), 10)
    XCTAssertEqual(cache.indexedRangeExtent(stack: key, range: 999_991..<999_992, spacing: 2), 50)
    cache.resetExtentIndex(stack: key, count: 100, spacing: 2, firstID: 0, midID: 50, lastID: 99)
    cache.bindExtentIndex(stack: key, itemID: 5, at: 5)
    cache.finishExtentRebuild(stack: key)
    XCTAssertNil(cache.measuredHeight(stack: key, item: 999_990))
    XCTAssertEqual(cache.averageHeight(stack: key), 10)
  }

  func testSparseExtentUpdatesAndInclusiveEdges() {
    for spacing in [0.0, 3.0] {
      var index = MeasuredExtentIndex(
        count: 1_000_000, spacing: spacing, firstID: 0, midID: 500_000, lastID: 999_999)
      index.recordMeasured(at: 0, height: 11)
      index.recordMeasured(at: 999_999, height: 54)
      index.recordMeasured(at: 999_999, height: 45)
      for average in [30.0, 52.0] {
        let lastStart = 11 + 999_998 * average + 999_999 * spacing
        XCTAssertEqual(index.prefixAdvance(upTo: 999_999, average: average), lastStart)
        XCTAssertEqual(index.rangeExtent(999_999..<1_000_000, average: average), 45)
        XCTAssertEqual(index.firstIndex(endingAtOrAfter: 11, average: average), 0)
        XCTAssertEqual(index.firstIndex(endingAtOrAfter: 11.5, average: average), 1)
        XCTAssertEqual(index.firstIndex(endingAtOrAfter: lastStart + 45, average: average), 999_999)
        XCTAssertEqual(index.firstIndex(endingAtOrAfter: lastStart + 46, average: average), 1_000_000)
        XCTAssertEqual(index.upperBoundIndex(startingAtOrBefore: lastStart, average: average), 1_000_000)
      }
    }
  }
}
