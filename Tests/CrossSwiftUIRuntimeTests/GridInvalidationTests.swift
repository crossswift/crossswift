import XCTest
@testable import CrossSwiftUIRuntime

final class GridInvalidationTests: XCTestCase {
  private final class Model {
    var count = 12_000
    var lanes = 3
    var fixed = false
    var narrow = true
    var reads = 0
    var heights = true
    var jump = false
  }
  private struct Rows: RandomAccessCollection {
    let endIndex: Int
    let startIndex = 0
    let model: Model
    subscript(_ i: Int) -> Int {
      model.reads += 1
      return i
    }
  }
  private struct GridBody: View {
    let model: Model
    @State private var revision = 0
    var body: some View {
      let _ = revision
      let tracks = model.fixed
        ? Array(repeating: GridItem(.flexible()), count: model.lanes)
        : [GridItem(.adaptive(minimum: model.lanes == 3 ? 96 : 72))]
      ScrollViewReader { proxy in
        VStack(spacing: 0) {
          Button("Apply") {
            revision += 1
            if model.jump { proxy.scrollTo(600, anchor: .top) }
          }
          ScrollView {
            LazyVGrid(columns: tracks, spacing: 8) {
              ForEach(Rows(endIndex: model.count, model: model), id: \.self) { index in
                Text("Cell \(index)").frame(height: model.heights && index % 4 == 3 ? 80 : 40)
              }
            }.frame(width: model.narrow ? 320 : 528)
          }
        }
      }
    }
  }
  @MainActor
  private func setup(_ model: Model) -> Renderer {
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(GridBody(model: model)),
      size: Size(width: 640, height: 425))
    renderer.mount()
    return renderer
  }
  @MainActor
  private func content(_ renderer: Renderer) throws -> (Element, Element) {
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    return (scroll, try XCTUnwrap(allNodes(scroll).first { $0.lazyCacheKey != nil }))
  }
  @MainActor
  private func commit(_ renderer: Renderer, model: Model) throws {
    model.reads = 0
    renderer.performTap(try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Apply")).id)
    renderer.renderIfNeeded()
  }

  @MainActor
  func testMixedRowsRegroupedAtTheSameWidth() async throws {
    for fixed in [true, false] {
      let model = Model()
      let renderer = setup(model)
      defer { renderer.unmount() }
      let scroll = try content(renderer).0
      renderer.scroll(id: scroll.id, to: Point(x: 0, y: 8800))
      renderer.renderIfNeeded()
      model.fixed = fixed
      model.lanes = 4
      try commit(renderer, model: model)
      let (updated, grid) = try content(renderer)
      XCTAssertEqual(grid.frame.height, 3000 * 88 - 8, accuracy: 0.01)
      XCTAssertLessThan(model.reads, 500)
      let tall = try XCTUnwrap(findNode(in: grid, text: "Cell 403"))
      XCTAssertEqual(tall.frame.minY + tall.frame.height / 2, updated.frame.minY + 40, accuracy: 0.01)
    }
  }

  @MainActor
  func testSmallEmptyAndLargeTransitions() async throws {
    let model = Model()
    model.count = 8
    model.heights = false
    let renderer = setup(model)
    defer { renderer.unmount() }
    for count in [12_000, 0, 12_000, 8, 12_000] {
      model.count = count
      try commit(renderer, model: model)
      let (_, grid) = try content(renderer)
      XCTAssertLessThan(model.reads, 500)
      if count == 0 {
        XCTAssertTrue(grid.children.isEmpty)
      } else if count > 24 {
        XCTAssertEqual(grid.frame.height, 4000 * 48 - 8, accuracy: 0.01)
      }
    }
  }

  @MainActor
  func testWidthChangeAndScrollToInOneTransaction() async throws {
    let model = Model()
    model.heights = false
    let renderer = setup(model)
    defer { renderer.unmount() }
    model.narrow = false
    model.jump = true
    try commit(renderer, model: model)
    let (scroll, grid) = try content(renderer)
    XCTAssertEqual(scroll.props.scrollOffset.y, 120 * 48, accuracy: 0.01)
    let target = try XCTUnwrap(findNode(in: grid, text: "Cell 600"))
    XCTAssertEqual(target.frame.minY + target.frame.height / 2, scroll.frame.minY + 20, accuracy: 0.01)
  }

  @MainActor
  func testFlexibleTracksDropOldWrappedHeightsWhenResizingOffscreen() async throws {
    let title = "Long short wrapping description ABCD"
    let count = 12_000
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
        ForEach(0..<count) { _ in Text(verbatim: title) }
      }
    }), size: Size(width: 320, height: 425))
    defer { renderer.unmount() }
    renderer.mount()
    let scroll = try content(renderer).0
    renderer.scroll(id: scroll.id, to: Point(x: 0, y: 9600))
    renderer.renderIfNeeded()
    for width in [640.0, 320.0] {
      renderer.resize(to: Size(width: width, height: 425))
      renderer.renderIfNeeded()
      let (_, grid) = try content(renderer)
      let text = try XCTUnwrap(findNode(in: grid, text: title))
      XCTAssertEqual(grid.frame.height, Double(count / 2) * (text.frame.height + 8) - 8, accuracy: 0.01)
    }
  }

  @MainActor
  func testUnmountDiscardsWidthAndLineMeasurements() async throws {
    let renderer = setup(Model())
    let key = try XCTUnwrap(content(renderer).1.lazyCacheKey)
    let cache = LazyHeightCache.shared
    XCTAssertEqual(cache.gridWidth(stack: key), 320)
    XCTAssertTrue(cache.hasSamples(stack: key))
    renderer.unmount()
    XCTAssertNil(cache.gridWidth(stack: key))
    XCTAssertNil(cache.indexedTotalAdvance(stack: key))
    XCTAssertFalse(cache.hasSamples(stack: key))
  }
}
