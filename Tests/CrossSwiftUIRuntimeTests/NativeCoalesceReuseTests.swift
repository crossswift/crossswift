import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class NativeCoalesceReuseTests: XCTestCase {
  @MainActor
  func testReusedLeafPanelKeepsPresentationChangesOutOfTheCache() async throws {
    let viewport = Size(width: 640, height: 480)
    let cache = NativeNodeCoalescer.CoalesceCache()
    let session = NativeTreeSession()
    let frame = Rect(x: 10, y: 20, width: 40, height: 30)
    let anchor = Element(id: NodeID(rawValue: 2), kind: .text, frame: frame)
    var panel = Element(id: NodeID(rawValue: 3), kind: .text, frame: frame)
    var dismissed = 0
    for x in [18, 42] {
      var popup = Element(
        id: NodeID(rawValue: 1), kind: .presentation, children: [anchor, panel])
      popup.presentationStyle = .popover
      popup.presentationPoint = CGPoint(x: CGFloat(x), y: 25)
      popup.dismissPresentation = { dismissed = x }
      popup.hasPresentation = true
      let tree = NativeNodeCoalescer.coalesceEngineLayoutRoot(
        popup, viewportSize: viewport, cache: cache)
      var mutations: [NativeMutation] = []
      var frames: [(NativeNodeID, Rect)] = []
      var sizes: [(NativeNodeID, Size)] = []
      var slots: [(NativeNodeID, UInt64, Double)] = []
      var stats = NativeRenderStats()
      session.commitRoot(
        tree.root, overlays: tree.overlays, into: &mutations, frameUpdates: &frames,
        scrollContentSizes: &sizes, slotExtentUpdates: &slots, engineLayout: LayoutEngine(),
        stats: &stats)
      let overlay = try XCTUnwrap(session.overlayIDs.first)
      let node = try XCTUnwrap(session.node(for: overlay))
      XCTAssertEqual(node.props.popupPointX, Double(x))
      node.handlers.dismissAction?()
      XCTAssertEqual(dismissed, x)
      panel.reusesLayout = true
    }

    // Reusing the same content outside the popup must recover its original payload.
    let plain = NativeNodeCoalescer.coalesceEngineLayoutRoot(
      panel, viewportSize: viewport, cache: cache)
    XCTAssertNotEqual(plain.root.coalescedToken, 0)
    XCTAssertFalse(plain.root.props.hasPopupPoint)
    XCTAssertNil(plain.root.handlers.dismissAction)
  }
}
