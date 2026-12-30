import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class ShapeDrawingTests: XCTestCase {
  private let frame = CGRect(x: 0, y: 0, width: 56, height: 40)

  func testCircleUsesShortAxisEvenAfterTypeErasure() {
    let drawing = ShapeDrawing(box: .init(AnyShape(AnyShape(Circle()))))
    XCTAssertEqual(drawing.box, .circle)
    for rect in [frame, CGRect(x: 3, y: 5, width: 40, height: 56)] {
      let square = CGRect(x: rect.midX - 20, y: rect.midY - 20, width: 40, height: 40)
      let path = drawing.outline(in: rect, radius: .infinity, lineWidth: 0)
      XCTAssertEqual(path, Circle().path(in: square))
      XCTAssertNotEqual(path, ShapeDrawing(box: .capsule).outline(in: rect, radius: .infinity, lineWidth: 0))
    }
  }

  func testContinuousCornersExtendTangentsAndClampAtShortSide() {
    func path(_ radius: CGFloat, _ style: RoundedCornerStyle = .continuous) -> Path {
      RoundedRectangle(cornerRadius: radius, style: style).path(in: frame)
    }
    XCTAssertEqual(path(0), Path(frame))
    XCTAssertEqual(path(-1), path(0, .circular))
    XCTAssertNotEqual(path(10), path(10, .circular))
    XCTAssertEqual(path(20), path(28))
    XCTAssertEqual(path(20, .circular), path(28, .circular))
    // SwiftUI starts on the right edge and runs to the lower-right shoulder.
    let commands = path(10).commands
    XCTAssertEqual(Array(commands.prefix(5)), [0, 56, 20, 1, 56])
    XCTAssertEqual(commands[5], 24.71335, accuracy: 0.0001)
    XCTAssertEqual(commands[8], 29.1151, accuracy: 0.0001)
    XCTAssertEqual(path(18).commands[5], 20, accuracy: 0.0001)
  }

  func testStrokeContoursAndBackingSizeAreIndependentOfLayout() {
    let center = ShapeDrawing(box: .rectangle, stroke: .center)
    let inside = ShapeDrawing(box: .rectangle, stroke: .inside)
    for width in [0.5, 1.0, 2.0] {
      let half = width / 2
      var expected = Path(frame.insetBy(dx: -half, dy: -half))
      expected.addRect(frame.insetBy(dx: half, dy: half))
      XCTAssertEqual(center.outline(in: frame, radius: 0, lineWidth: width), expected)
      var border = Path(frame)
      border.addRect(frame.insetBy(dx: width, dy: width))
      XCTAssertEqual(inside.outline(in: frame, radius: 0, lineWidth: width), border)
      for scale in [1.0, 1.5, 2.0, 3.0] {
        let outset = center.paintOutset(lineWidth: width, allocationScale: scale)
        XCTAssertEqual(outset * scale, ceil(half * scale), accuracy: 0.00001)
        XCTAssertEqual(inside.paintOutset(lineWidth: width, allocationScale: scale), 0)
      }
    }
    XCTAssertEqual(inside.outline(in: frame, radius: 0, lineWidth: 24), Path(frame))
  }

  func testAliasedAxisAlignedPathsUsePixelCentersOnly() {
    let aliased = ShapeDrawing(antialiased: false)
    for scale in [1.0, 1.5, 2.0, 3.0] {
      let offset = 0.5 / scale
      let commands = Path(frame.offsetBy(dx: offset, dy: offset)).commands
      XCTAssertEqual(ShapeDrawing().fillCommands(commands, scale: scale), commands)
      XCTAssertEqual(aliased.fillCommands(commands, scale: scale), Path(frame).commands)
      let curve = Circle().path(in: frame).commands
      XCTAssertEqual(aliased.fillCommands(curve, scale: scale), curve)
      let diagonal = [0.0, offset, offset, 1, 8, 16, 3]
      XCTAssertEqual(aliased.fillCommands(diagonal, scale: scale), diagonal)
    }
  }

  func testHalfBlackPreservesTheRoundedWhiteContribution() {
    let paint = Color.black.opacity(0.5)
    let alpha = paint.desktopFill(over: .white).opacity
    XCTAssertEqual(255 - (255 * alpha).rounded(), 128)
    XCTAssertEqual(paint.desktopFill(over: .clear), paint)
    XCTAssertEqual(paint.desktopFill(over: .blue), paint)
    XCTAssertEqual(Color.black.opacity(0.3).desktopFill(over: .white).opacity, 76.0 / 255)
  }

  func testNativeStrokeStyleSurvivesCoalescingAndInvalidatesPath() {
    MainActor.assumeIsolated {
      let style = StrokeStyle(
        lineWidth: 2, lineCap: .round, lineJoin: .bevel, miterLimit: 4, dash: [6, 3], dashPhase: 1)
      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(
        backend: backend, root: AnyView(Rectangle().stroke(.black, style: style).frame(width: 56, height: 40)))
      renderer.resize(to: Size(width: 100, height: 80))
      renderer.mount()
      guard let node = backend.liveNodes.values.first(where: { $0.kind == .shape }) else {
        return XCTFail("Missing rectangle")
      }
      XCTAssertEqual(node.props.shapeDrawing.strokeStyle, style)
      var changed = node.props
      changed.shapeDrawing.strokeStyle?.dashPhase = 2
      XCTAssertTrue(changed.changedFields(from: node.props).contains(.path))
    }
  }

  func testNativeShapesRetainPaintOptionsAndInvalidatePaths() {
    MainActor.assumeIsolated {
      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(VStack {
        AnyShape(Circle()).stroke(.black, lineWidth: 1).frame(width: 56, height: 40)
        RoundedRectangle(cornerRadius: 10, style: .circular)
          .strokeBorder(.black, lineWidth: 1, antialiased: false).frame(width: 56, height: 40)
      }))
      renderer.resize(to: Size(width: 100, height: 120))
      renderer.mount()
      let nodes = backend.liveNodes.filter { $0.value.kind == .shape }
      XCTAssertEqual(nodes.count, 2)
      let drawings = nodes.values.map { $0.props.shapeDrawing }
      XCTAssertTrue(drawings.contains(ShapeDrawing(box: .circle, stroke: .center)))
      let border = ShapeDrawing(box: .rounded(.circular), stroke: .inside, antialiased: false)
      XCTAssertTrue(drawings.contains(border))
      for id in nodes.keys {
        XCTAssertEqual(backend.nodeFrames[id]?.width, 56)
        XCTAssertEqual(backend.nodeFrames[id]?.height, 40)
      }
      var original = NativeNodeProps()
      original.shapeDrawing = border
      for newValue in [
        ShapeDrawing(box: .rounded(.continuous), stroke: .inside, antialiased: false),
        ShapeDrawing(box: .rounded(.circular), stroke: .center, antialiased: false),
        ShapeDrawing(box: .rounded(.circular), stroke: .inside),
      ] {
        var changed = original
        changed.shapeDrawing = newValue
        XCTAssertTrue(changed.changedFields(from: original).contains(.path))
      }
    }
  }
}
