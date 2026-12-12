import XCTest
@testable import CrossSwiftUIRuntime

final class LayoutIdentityTests: XCTestCase {
  func testRestoredPlacementKeepsInputAndClampedScrollOffsetDistinct() {
    let engine = LayoutEngine()
    let viewport = Size(width: 100, height: 60)
    func page(_ offset: Double, height: Double) -> Element {
      var label = Element(kind: .text)
      label.props.text = "Hello"
      label.evaluationID = 3
      var frame = Element(kind: .frame, children: [label])
      frame.props.frameHeight = height
      frame.evaluationID = 2
      var scroll = Element(kind: .scroll, children: [frame])
      scroll.props.scrollOffset = Point(x: 0, y: offset)
      scroll.evaluationID = 1
      engine.layout(root: &scroll, in: viewport)
      return scroll
    }

    let initial = page(200, height: 160)
    let unchanged = page(200, height: 160)
    XCTAssertEqual(initial.props.scrollOffset.y, 100)
    XCTAssertEqual(unchanged.layoutID, initial.layoutID)
    XCTAssertEqual(unchanged.props.scrollOffset.y, 100)
    XCTAssertEqual(unchanged.children.first?.frame.minY, -100)
    XCTAssertEqual(unchanged.children.first?.children.first?.props.renderedText, "Hello")

    let moved = page(20, height: 160)
    XCTAssertNotEqual(moved.layoutID, unchanged.layoutID)
    XCTAssertEqual(moved.props.scrollOffset.y, 20)
    XCTAssertEqual(moved.children.first?.frame.minY, -20)
    let resized = page(20, height: 70)
    XCTAssertNotEqual(resized.layoutID, moved.layoutID)
    XCTAssertEqual(resized.props.scrollOffset.y, 10)
    XCTAssertEqual(resized.children.first?.frame.minY, -10)
    XCTAssertEqual(initial.props.scrollOffset.y, 100)
  }
}
