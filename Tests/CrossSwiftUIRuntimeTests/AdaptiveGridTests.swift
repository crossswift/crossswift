import XCTest

@testable import CrossSwiftUIRuntime

final class AdaptiveGridTests: XCTestCase {
  @MainActor
  func testAdaptiveGridUsesPaddedWidthAtMountAndScrolledResize() async throws {
    let count = 10_001
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
        ForEach(0..<count) { index in Text("Cell \(index)").frame(width: 80, height: 40) }
      }.padding(.horizontal, 16)
    }), size: Size(width: 352, height: 360))
    defer { renderer.unmount() }
    renderer.mount()
    func check(_ width: Double, _ lanes: Int, row: Int) throws {
      let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
      let stack = try XCTUnwrap(allNodes(scroll).first { $0.lazyCacheKey != nil })
      let firstID = row * lanes
      let first = try XCTUnwrap(findNode(in: scroll, text: "Cell \(firstID)"))
      let second = try XCTUnwrap(findNode(in: scroll, text: "Cell \(firstID + 1)"))
      let next = try XCTUnwrap(findNode(in: scroll, text: "Cell \(firstID + lanes)"))
      XCTAssertEqual(stack.frame.width, width, accuracy: 0.01)
      XCTAssertEqual(stack.frame.height, Double(((count - 1) / lanes + 1) * 48 - 8), accuracy: 0.01)
      XCTAssertEqual(first.frame.minY + first.frame.height * 0.5, scroll.frame.minY + 20, accuracy: 0.01)
      XCTAssertEqual(second.frame.minX - first.frame.minX, (width + 8) / Double(lanes), accuracy: 0.01)
      XCTAssertEqual(next.frame.minY - first.frame.minY, 48, accuracy: 0.01)
      XCTAssertLessThan(stack.children.count, 80)
    }
    try check(320, 3, row: 0)
    let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
    renderer.scroll(id: scroll.id, to: Point(x: 0, y: 960))
    renderer.renderIfNeeded()
    try check(320, 3, row: 20)
    renderer.resize(to: Size(width: 560, height: 360))
    renderer.renderIfNeeded()
    try check(528, 5, row: 20)
    renderer.resize(to: Size(width: 352, height: 360))
    renderer.renderIfNeeded()
    try check(320, 3, row: 20)
  }

  @MainActor
  func testAdaptiveItemSpacingAndAlignmentMatchEagerGridInFixedFrame() async throws {
    for (width, gap) in [(380, 12), (398, 2), (404, 8), (360, 4)] {
      func grid(_ count: Int) -> Renderer {
        Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
          LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 80, maximum: 100), spacing: CGFloat(gap))],
            alignment: .trailing, spacing: 8
          ) {
            ForEach(0..<count) { index in
              Text("Cell \(index)").frame(width: 60, height: index.isMultiple(of: 2) ? 36 : 52)
            }
          }.frame(width: width == 360 ? nil : CGFloat(width))
            .frame(maxWidth: width == 360 ? CGFloat(width) : nil)
        }), size: Size(width: 640, height: 420))
      }
      let eager = grid(20), lazy = grid(1_000)
      defer { eager.unmount(); lazy.unmount() }
      eager.mount()
      lazy.mount()
      let stack = try XCTUnwrap(allNodes(XCTUnwrap(lazy.tree)).first { $0.lazyCacheKey != nil })
      XCTAssertEqual(stack.frame.width, Double(width), accuracy: 0.01)
      XCTAssertEqual(stack.frame.minY, 0, accuracy: 0.01)
      for i in 0..<20 {
        let a = try XCTUnwrap(findNode(in: XCTUnwrap(eager.tree), text: "Cell \(i)"))
        let b = try XCTUnwrap(findNode(in: XCTUnwrap(lazy.tree), text: "Cell \(i)"))
        XCTAssertEqual(a.frame.minX, b.frame.minX, accuracy: 0.01, "width=\(width) cell=\(i)")
        XCTAssertEqual(a.frame.minY, b.frame.minY, accuracy: 0.01, "width=\(width) cell=\(i)")
      }
    }
  }

  private final class Events {
    var appearances = 0
    var disappearances = 0
  }

  private struct Cell: View {
    let index: Int
    let events: Events
    @State private var taps = 0

    var body: some View {
      Button("Cell \(index) taps \(taps)") { taps += 1 }
        .onAppear { if index == 4 { events.appearances += 1 } }
        .onDisappear { if index == 4 { events.disappearances += 1 } }
    }
  }

  @MainActor
  func testLaneChangesPreserveCellStateAndLifetime() async throws {
    let events = Events()
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
        ForEach(0..<100) { index in
          VStack { Cell(index: index, events: events) }.frame(height: 40)
        }
      }
    }), size: Size(width: 320, height: 360))
    defer { renderer.unmount() }
    renderer.mount()
    func cell(_ taps: Int) throws -> Element {
      try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Cell 4 taps \(taps)"))
    }
    renderer.performTap(try cell(0).id)
    let old = try cell(1).frame
    renderer.resize(to: Size(width: 528, height: 360))
    renderer.renderIfNeeded()
    let moved = try cell(1).frame
    XCTAssertGreaterThan(moved.minX, old.minX)
    XCTAssertLessThan(moved.minY, old.minY)
    renderer.resize(to: Size(width: 320, height: 360))
    renderer.renderIfNeeded()
    XCTAssertEqual(try cell(1).frame, old)
    XCTAssertEqual(events.appearances, 1)
    XCTAssertEqual(events.disappearances, 0)
  }

  @MainActor
  func testConditionalAdaptiveGridAndHorizontalGridKeepTheirOriginalPaths() async throws {
    let vertical = Renderer(backend: FakeBackend(), root: AnyView(ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
        ForEach(0..<100) { index in
          if index.isMultiple(of: 2) {
            Text("A \(index)")
            Text("B \(index)")
          }
        }
      }
    }), size: Size(width: 240, height: 360))
    let horizontal = Renderer(backend: FakeBackend(), root: AnyView(ScrollView(.horizontal) {
      LazyHGrid(rows: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
        ForEach(0..<100) { index in Text("H \(index)").frame(width: 60, height: 40) }
      }
    }), size: Size(width: 440, height: 240))
    defer { vertical.unmount(); horizontal.unmount() }
    vertical.mount()
    horizontal.mount()
    for renderer in [vertical, horizontal] {
      let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
      XCTAssertEqual(scroll.children.first?.kind, .customLayout)
    }
    let tree = try XCTUnwrap(vertical.tree)
    XCTAssertNil(findNode(in: tree, text: "A 1"))
    let a = try XCTUnwrap(findNode(in: tree, text: "A 0"))
    let b = try XCTUnwrap(findNode(in: tree, text: "B 0"))
    let c = try XCTUnwrap(findNode(in: tree, text: "A 2"))
    XCTAssertEqual(a.frame.minY, b.frame.minY, accuracy: 0.01)
    XCTAssertGreaterThan(c.frame.minY, a.frame.minY)
  }
  @MainActor
  func testAdaptiveReaderSelectsTheFinalCellAfterResize() async throws {
    var proxy: ScrollViewProxy?
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(ScrollViewReader { reader in
      proxy = reader
      return ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
          ForEach(0..<1_002) { index in Text("Cell \(index)").frame(height: 40) }
        }
      }
    }), size: Size(width: 320, height: 360))
    defer { renderer.unmount() }
    renderer.mount()
    renderer.resize(to: Size(width: 528, height: 360))
    renderer.renderIfNeeded()
    try XCTUnwrap(proxy).scrollTo(1_001, anchor: .bottom)
    renderer.renderIfNeeded()
    let last = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Cell 1001"))
    XCTAssertGreaterThan(last.frame.minY, 0)
    XCTAssertLessThanOrEqual(last.frame.maxY, 360)
  }
}
