import XCTest
@testable import CrossSwiftUIRuntime

final class DesktopSliderTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View, desktop: Bool = true, scheme: ColorScheme = .light,
    active: Bool = true, size: Size = Size(width: 240, height: 80)
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    if desktop { backend.environment.configureDesktopControls() }
    backend.environment.colorScheme = scheme
    backend.environment.desktopWindowActive = active
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func shapes(
    _ backend: FakeNativeBackend, h: Double, w: Double? = nil
  ) -> [(id: NativeNodeID, frame: Rect, props: NativeNodeProps)] {
    backend.liveNodes.compactMap { id, node in
      guard node.kind == .shape, let r = backend.nodeFrames[id], abs(r.height - h) < 0.01,
        w.map({ abs(r.width - $0) < 0.01 }) ?? true else { return nil }
      return (id, r, node.props)
    }
  }

  @MainActor
  func testDarkSubtreeOverLightHostResolvesGeometryAndColors() async throws {
    let (zr, zb) = mount(Slider(value: .constant(0.0)).frame(width: 124).environment(\.colorScheme, .dark))
    defer { zr.unmount() }
    let tracks = shapes(zb, h: 6)
    XCTAssertEqual(tracks.count, 1)
    XCTAssertEqual(tracks[0].frame.width, 124, accuracy: 0.01)
    XCTAssertEqual(tracks[0].props.background, Color(white: 1, opacity: 25.0 / 255.0))
    let thumb = try XCTUnwrap(shapes(zb, h: 16, w: 20).first { ($0.props.background?.opacity ?? 0) > 0 })
    XCTAssertEqual(thumb.props.background, .white)

    let (sr, sb) = mount(
      Slider(value: .constant(0.5), in: 0...1, step: 0.25).frame(width: 124).environment(\.colorScheme, .dark))
    defer { sr.unmount() }
    XCTAssertEqual(
      shapes(sb, h: 6, w: 62).first?.props.background, Color(red: 0.067, green: 0.49, blue: 1, opacity: 1))
    let ticks = shapes(sb, h: 2, w: 2)
    XCTAssertEqual(ticks.count, 5)
    XCTAssertTrue(ticks.allSatisfy { $0.props.background == Color(white: 1, opacity: 0.25) })
  }

  @MainActor
  func testDynamicTintInactiveAndDisabledStates() async throws {
    let (r, b) = mount(Slider(value: .constant(0.5)).tint(.orange).frame(width: 124), scheme: .dark)
    defer { r.unmount() }
    XCTAssertEqual(shapes(b, h: 6, w: 62).first?.props.background, Color(hex: 0xFF9230))
    b.environment.desktopWindowActive = false
    r.setNeedsRender(); r.renderIfNeeded()
    XCTAssertEqual(shapes(b, h: 6, w: 62).first?.props.background, Color(white: 1, opacity: 33.0 / 230.0))
    b.environment.colorScheme = .light
    r.setNeedsRender(); r.renderIfNeeded()
    XCTAssertEqual(shapes(b, h: 6, w: 124).first?.props.background, Color(white: 0, opacity: 25.0 / 255.0))
    XCTAssertEqual(shapes(b, h: 6, w: 62).first?.props.background, Color(white: 0, opacity: 33.0 / 230.0))
    b.environment.desktopWindowActive = true
    r.setNeedsRender(); r.renderIfNeeded()
    XCTAssertEqual(shapes(b, h: 6, w: 62).first?.props.background, Color(hex: 0xFF8D28))

    let (dr, db) = mount(
      Slider(value: .constant(0.5)).tint(.orange).disabled(true).frame(width: 124), scheme: .dark)
    defer { dr.unmount() }
    XCTAssertTrue(db.liveNodes.values.allSatisfy { $0.props.opacity > 0.99 })
    XCTAssertEqual(shapes(db, h: 6, w: 124).first?.props.background, Color(white: 1, opacity: 25.0 / 255.0))
    XCTAssertEqual(shapes(db, h: 6, w: 62).first?.props.background, Color(white: 1, opacity: 11.5 / 230.0))
    let dt = try XCTUnwrap(shapes(db, h: 16, w: 20).first { ($0.props.background?.opacity ?? 0) > 0 })
    XCTAssertEqual(dt.props.background, Color.white.opacity(0.45))
    db.environment.desktopWindowActive = false
    dr.setNeedsRender(); dr.renderIfNeeded()
    XCTAssertEqual(shapes(db, h: 6, w: 62).first?.props.background, Color(white: 1, opacity: 16.0 / 230.0))
  }

  @MainActor
  func testDragSemanticsAndUnspecifiedAppearancePreserved() async throws {
    var value = 0.0
    var editing: [Bool] = []
    let (r, b) = mount(
      Slider(
        value: Binding(get: { value }, set: { value = $0 }), in: 0...10, step: 2,
        onEditingChanged: { editing.append($0) }
      ).frame(width: 200))
    defer { r.unmount() }
    let dragID = try XCTUnwrap(b.liveNodes.first { $0.value.props.hasDragAction }?.key)
    var rect = try XCTUnwrap(b.nodeFrames[dragID])
    var cur = dragID
    while let parent = b.childrenByParent.first(where: { $0.value.contains(cur) })?.key {
      if let p = b.nodeFrames[parent] { rect.origin.x += p.minX; rect.origin.y += p.minY }
      cur = parent
    }
    let p0 = Point(x: rect.minX + 20, y: rect.minY + rect.height / 2)
    let p1 = Point(x: rect.minX + rect.width * 0.81, y: rect.minY + rect.height / 2)
    r.dispatchPointer(PointerEvent(kind: .down, location: p0, timestamp: 1))
    r.dispatchPointer(PointerEvent(kind: .move, location: p1, timestamp: 1.1))
    r.dispatchPointer(PointerEvent(kind: .up, location: p1, timestamp: 1.2))
    XCTAssertEqual(value, 8)
    XCTAssertEqual(editing.first, true)
    XCTAssertEqual(editing.last, false)

    let (nr, _) = mount(Slider(value: .constant(0.5)).frame(width: 124), desktop: false)
    defer { nr.unmount() }
    XCTAssertNotNil(nr.firstNodeID(of: .slider))
  }
}
