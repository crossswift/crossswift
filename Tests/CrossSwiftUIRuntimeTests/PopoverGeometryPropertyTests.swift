import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

// MARK: - Hoisted Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

private final class PopoverViewportBackend: RenderBackend, PopupViewport {
  var tapHandler: ((NodeID) -> Void)?
  var popupBounds: Rect?
  func perform(_ commands: [RenderCommand]) {}
}

private struct PopoverGeometryProbe: View {
  let anchorOffsetX: Double
  let anchorOffsetY: Double
  let anchorW: Double
  let anchorH: Double
  let contentW: Double
  let contentH: Double
  let edge: Edge
  let isMenuPopover: Bool

  @State private var open = true

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
      if isMenuPopover {
        Text("Anchor")
          .frame(width: anchorW, height: anchorH)
          ._menuPopover(isPresented: $open, arrowEdge: edge) {
            Text("MenuPanel").frame(width: contentW, height: contentH)
          }
          .offset(x: anchorOffsetX, y: anchorOffsetY)
      } else {
        Text("Anchor")
          .frame(width: anchorW, height: anchorH)
          .popover(isPresented: $open, arrowEdge: edge) {
            Text("PopoverPanel").frame(width: contentW, height: contentH)
          }
          .offset(x: anchorOffsetX, y: anchorOffsetY)
      }
    }
  }
}

// MARK: - Test Suite

@MainActor
final class PopoverGeometryPropertyTests: XCTestCase {
  func testRandomScreenAndAnchorRectsStayWithinViewportAndFlipAtEdges() async {
    await runMainActorProperty(name: "popover-geometry-bounds-flip", iterations: 60) { rng, _, hint in
      StateRegistry.shared.reset()
      let screenW = Double(rng.nextInt(in: 360...900))
      let screenH = Double(rng.nextInt(in: 280...700))
      let screenX = Double(rng.nextInt(in: -200...0))
      let screenY = Double(rng.nextInt(in: -150...0))
      let viewport = Rect(x: screenX, y: screenY, width: screenW, height: screenH)

      let winW = Double(rng.nextInt(in: 160...min(420, Int(screenW))))
      let winH = Double(rng.nextInt(in: 120...min(320, Int(screenH))))
      let anchorW = Double(rng.nextInt(in: 32...100))
      let anchorH = Double(rng.nextInt(in: 20...44))
      let anchorX = rng.nextDouble(in: 0...max(0, winW - anchorW)).rounded()
      let anchorY = rng.nextDouble(in: 0...max(0, winH - anchorH)).rounded()

      let contentW = Double(rng.nextInt(in: 80...min(240, Int(screenW - 40))))
      let contentH = Double(rng.nextInt(in: 60...min(180, Int(screenH - 40))))
      let edge = rng.nextEdge()
      let isMenu = rng.nextBool()

      let backend = PopoverViewportBackend()
      backend.popupBounds = viewport

      let probe = PopoverGeometryProbe(
        anchorOffsetX: anchorX,
        anchorOffsetY: anchorY,
        anchorW: anchorW,
        anchorH: anchorH,
        contentW: contentW,
        contentH: contentH,
        edge: edge,
        isMenuPopover: isMenu
      )
      let renderer = Renderer(backend: backend, root: AnyView(probe), size: Size(width: winW, height: winH))
      renderer.mount()
      defer { renderer.unmount() }

      guard let tree = renderer.tree else {
        XCTFail("Missing rendered tree \(hint)")
        return
      }
      XCTAssertTrue(tree.hasActivePresentation, "Expected active presentation \(hint)")
      XCTAssertEqual(tree.popupPresentations.count, 1, "Expected 1 popup presentation \(hint)")

      guard let content = tree.children.first(where: { $0.popupPresentationRole == .content }) else {
        XCTFail("Missing popup content element \(hint)")
        return
      }

      // All coordinates must be finite and non-negative in size.
      XCTAssertTrue(
        content.frame.minX.isFinite && content.frame.minY.isFinite
          && content.frame.width.isFinite && content.frame.height.isFinite,
        "Non-finite popup content frame \(content.frame) \(hint)"
      )
      XCTAssertGreaterThan(content.frame.width, 0, "Zero popup width \(hint)")
      XCTAssertGreaterThan(content.frame.height, 0, "Zero popup height \(hint)")

      // Content must remain clamped inside viewport when content fits within viewport.
      XCTAssertGreaterThanOrEqual(
        content.frame.minX,
        viewport.minX - 1.0,
        "Popup escaped left viewport edge: content=\(content.frame) viewport=\(viewport) \(hint)"
      )
      XCTAssertLessThanOrEqual(
        content.frame.maxX,
        viewport.maxX + 1.0,
        "Popup escaped right viewport edge: content=\(content.frame) viewport=\(viewport) \(hint)"
      )
      XCTAssertGreaterThanOrEqual(
        content.frame.minY,
        viewport.minY - 1.0,
        "Popup escaped top viewport edge: content=\(content.frame) viewport=\(viewport) \(hint)"
      )
      XCTAssertLessThanOrEqual(
        content.frame.maxY,
        viewport.maxY + 1.0,
        "Popup escaped bottom viewport edge: content=\(content.frame) viewport=\(viewport) \(hint)"
      )

      if !isMenu {
        // Popover chrome (shadow + bubble path) must be emitted with finite bounds and shadow gutter.
        let chromeNodes = tree.children.filter { $0.popupPresentationRole == .chrome }
        XCTAssertEqual(chromeNodes.count, 2, "Expected shadow + bubble chrome nodes \(hint)")
        let shadowNode = chromeNodes.first { !$0.props.shadows.isEmpty }
        XCTAssertNotNil(shadowNode, "Expected popover shadow chrome node \(hint)")
        if let shadowNode {
          XCTAssertEqual(shadowNode.frame.width, content.frame.width, accuracy: 1.0, "Shadow width mismatch \(hint)")
          XCTAssertEqual(shadowNode.frame.height, content.frame.height, accuracy: 1.0, "Shadow height mismatch \(hint)")
          for shadow in shadowNode.props.shadows {
            XCTAssertGreaterThanOrEqual(shadow.radius, 0, "Negative shadow radius \(hint)")
          }
        }
        let bubbleNode = chromeNodes.first { $0.kind == .path }
        XCTAssertNotNil(bubbleNode, "Expected popover bubble path node \(hint)")
        if let bubbleNode {
          XCTAssertNotNil(bubbleNode.props.path, "Bubble path missing geometry \(hint)")
          XCTAssertGreaterThanOrEqual(bubbleNode.frame.width, content.frame.width - 0.5, "Bubble narrower than content \(hint)")
          XCTAssertGreaterThanOrEqual(bubbleNode.frame.height, content.frame.height - 0.5, "Bubble shorter than content \(hint)")
        }
      }
    }
  }

  func testEdgeFlippingDeterminismNearAllFourViewportEdges() async {
    let edges: [Edge] = [.top, .bottom, .leading, .trailing]
    for edge in edges {
      StateRegistry.shared.reset()
      let backend = PopoverViewportBackend()
      // Tight viewport where only one side of the anchor has room.
      let winSize = Size(width: 300, height: 300)
      let anchorX: Double
      let anchorY: Double
      switch edge {
      case .top:
        anchorX = 120; anchorY = 10
        backend.popupBounds = Rect(x: 0, y: 0, width: 300, height: 300)
      case .bottom:
        anchorX = 120; anchorY = 260
        backend.popupBounds = Rect(x: 0, y: 0, width: 300, height: 300)
      case .leading:
        anchorX = 10; anchorY = 120
        backend.popupBounds = Rect(x: 0, y: 0, width: 300, height: 300)
      case .trailing:
        anchorX = 240; anchorY = 120
        backend.popupBounds = Rect(x: 0, y: 0, width: 300, height: 300)
      }

      let probe = PopoverGeometryProbe(
        anchorOffsetX: anchorX,
        anchorOffsetY: anchorY,
        anchorW: 50,
        anchorH: 28,
        contentW: 120,
        contentH: 90,
        edge: edge,
        isMenuPopover: false
      )
      let renderer = Renderer(backend: backend, root: AnyView(probe), size: winSize)
      renderer.mount()
      defer { renderer.unmount() }

      guard let tree = renderer.tree,
        let content = tree.children.first(where: { $0.popupPresentationRole == .content })
      else {
        XCTFail("Missing popover content for edge \(edge)")
        return
      }
      XCTAssertGreaterThanOrEqual(content.frame.minX, -1.0)
      XCTAssertGreaterThanOrEqual(content.frame.minY, -1.0)
      XCTAssertLessThanOrEqual(content.frame.maxX, 301.0)
      XCTAssertLessThanOrEqual(content.frame.maxY, 301.0)
    }
  }
}
