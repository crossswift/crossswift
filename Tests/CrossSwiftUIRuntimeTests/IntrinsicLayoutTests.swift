import XCTest
@testable import CrossSwiftUIRuntime

final class IntrinsicLayoutTests: XCTestCase {
  @MainActor
  func testScrollViewFitsContentOnUnspecifiedAxisAndHonorsViewport() async {
    let engine = LayoutEngine()
    let block = Color.blue.frame(width: 240, height: 140)
    let vertical = normalize(_render(ScrollView { block }, path: ViewPath()))
    let horizontal = normalize(_render(ScrollView(.horizontal) { block }, path: ViewPath()))
    XCTAssertEqual(engine.measure(vertical, .init(width: 240, height: nil)).height, 140)
    XCTAssertEqual(engine.measure(horizontal, .init(width: nil, height: 140)).width, 240)
    XCTAssertEqual(engine.measure(vertical, .init(width: 240, height: 75)).height, 75)
    XCTAssertEqual(engine.measure(horizontal, .init(width: 80, height: 140)).width, 80)
  }

  @MainActor
  func testVerticalFieldGrowsWithWrappedLinesAndRespectsExplicitHeight() async {
    let engine = LayoutEngine(leafMeasurer: DeterministicLeafMeasurer())
    let field = normalize(_render(
      TextField("", text: .constant("one two three four five six"), axis: .vertical)
        .textFieldStyle(.plain), path: ViewPath()))
    let wide = engine.measure(field, .init(width: 500, height: nil))
    let narrow = engine.measure(field, .init(width: 65, height: nil))
    XCTAssertGreaterThan(narrow.height, wide.height)
    XCTAssertEqual(engine.measure(field, .init(width: 65, height: 44)).height, 44)
  }

  @MainActor
  func testStrokeBorderOnCollapsedFrameHasEmptyPath() async throws {
    let shape = normalize(_render(
      RoundedRectangle(cornerRadius: 4).strokeBorder(Color.blue, lineWidth: 1),
      path: ViewPath()))
    let path = try XCTUnwrap(shape.pathBuilder)
    XCTAssertEqual(path(CGRect(x: 0, y: 0, width: 0, height: 22)), Path())
    XCTAssertNotEqual(path(CGRect(x: 0, y: 0, width: 64, height: 22)), Path())
  }
}

extension IntrinsicLayoutTests {
  @MainActor
  func testAttributedRunsWrapWithoutOverlappingAtNarrowWidths() async throws {
    let paragraph = normalize(_render(
      Text("Read ") + Text("the guide").bold() + Text(" today"),
      path: ViewPath()))
    let engine = LayoutEngine(leafMeasurer: DeterministicLeafMeasurer())
    let layout = try XCTUnwrap(paragraph.layout)
    // Check wrapping inside a run, between runs, and next to a shorter bold run.
    for (width, rows) in [(50, 3), (90, 3), (120, 2), (300, 1)] {
      let proposal = ProposedViewSize(width: CGFloat(width), height: nil)
      let size = layout.measure(proposal, children: paragraph.children, engine: engine)
      let frames = layout.placements(
        CGRect(origin: .zero, size: size), children: paragraph.children, engine: engine)
      XCTAssertEqual(frames.count, 3)
      XCTAssertEqual(Set(frames.map(\.minY)).count, rows, "width \(width)")
      XCTAssertLessThanOrEqual(size.width, CGFloat(width))
      XCTAssertEqual(frames.map(\.maxY).max(), size.height)
      for (index, frame) in frames.enumerated() {
        XCTAssertFalse(frame.isEmpty)
        for other in frames.dropFirst(index + 1) {
          // Foundation on Linux and Windows counts shared edges as intersections.
          XCTAssertTrue(frame.intersection(other).isEmpty, "\(frame) overlaps \(other)")
        }
      }
    }
  }
}

extension IntrinsicLayoutTests {
  @MainActor
  func testCanvasGradientKeepsItsOutlineOnNativeHosts() async throws {
    let size = CGSize(width: 64, height: 64)
    var context = GraphicsContext(size: size)
    let mark = Path(roundedRect: CGRect(x: 12, y: 8, width: 32, height: 48), cornerRadius: 4)
    context.fill(mark, with: .linearGradient(
      Gradient(colors: [.blue, .red]), startPoint: .zero, endPoint: CGPoint(x: 64, y: 64)))
    var element = try XCTUnwrap(context.elements.first)
    element.frame = Rect(x: 0, y: 0, width: 64, height: 64)
    let tree = NativeNodeCoalescer.coalesceEngineLayoutRoot(element)
    let path = try XCTUnwrap(([tree.root] + tree.root.children).first { $0.kind == .path })
    XCTAssertEqual(path.props.pathCommands, mark.commands)
    XCTAssertEqual(path.props.gradient?.colors.count, 2)
  }
}
