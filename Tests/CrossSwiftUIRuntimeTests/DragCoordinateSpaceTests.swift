import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

private final class DragCoordinateRecorder {
  var changed: [DragGesture.Value] = []
  var ended: DragGesture.Value?
}

private struct NestedDragProbe: View {
  let coordinateSpace: CoordinateSpace
  let simultaneousCoordinateSpace: CoordinateSpace?
  let recorder: DragCoordinateRecorder
  let simultaneousRecorder: DragCoordinateRecorder?

  init(
    coordinateSpace: CoordinateSpace,
    simultaneousCoordinateSpace: CoordinateSpace? = nil,
    recorder: DragCoordinateRecorder,
    simultaneousRecorder: DragCoordinateRecorder? = nil
  ) {
    self.coordinateSpace = coordinateSpace
    self.simultaneousCoordinateSpace = simultaneousCoordinateSpace
    self.recorder = recorder
    self.simultaneousRecorder = simultaneousRecorder
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear.frame(width: 300, height: 300)
      Text("DragTarget")
        .frame(width: 100, height: 60)
        .offset(x: 40, y: 30)
        .gesture(
          DragGesture(minimumDistance: 2, coordinateSpace: coordinateSpace)
            .onChanged { recorder.changed.append($0) }
            .onEnded { recorder.ended = $0 }
        )
        .simultaneousGesture(
          DragGesture(
            minimumDistance: 2,
            coordinateSpace: simultaneousCoordinateSpace ?? .local
          )
          .onChanged { simultaneousRecorder?.changed.append($0) }
          .onEnded { simultaneousRecorder?.ended = $0 },
          isEnabled: simultaneousRecorder != nil
        )
    }
  }
}

private struct HighPriorityDragProbe: View {
  let coordinateSpace: CoordinateSpace
  let recorder: DragCoordinateRecorder

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear.frame(width: 300, height: 300)
      Text("HighPriorityDragTarget")
        .frame(width: 100, height: 60)
        .offset(x: 40, y: 30)
        .gesture(
          DragGesture(minimumDistance: 2, coordinateSpace: .local)
            .onChanged { _ in }
        )
        .highPriorityGesture(
          DragGesture(minimumDistance: 2, coordinateSpace: coordinateSpace)
            .onChanged { recorder.changed.append($0) }
            .onEnded { recorder.ended = $0 }
        )
    }
  }
}

private struct NamedSpaceDragProbe: View {
  let name: String
  let recorder: DragCoordinateRecorder
  let simultaneousRecorder: DragCoordinateRecorder?

  init(
    name: String,
    recorder: DragCoordinateRecorder,
    simultaneousRecorder: DragCoordinateRecorder? = nil
  ) {
    self.name = name
    self.recorder = recorder
    self.simultaneousRecorder = simultaneousRecorder
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear.frame(width: 300, height: 300)
      Text("DragTarget")
        .frame(width: 100, height: 60)
        .offset(x: 20, y: 10)
        .gesture(
          DragGesture(minimumDistance: 2, coordinateSpace: .named(name))
            .onChanged { recorder.changed.append($0) }
            .onEnded { recorder.ended = $0 }
        )
        .simultaneousGesture(
          DragGesture(minimumDistance: 2, coordinateSpace: .local)
            .onChanged { simultaneousRecorder?.changed.append($0) }
            .onEnded { simultaneousRecorder?.ended = $0 },
          isEnabled: simultaneousRecorder != nil
        )
    }
    .offset(x: 25, y: 15)
    .coordinateSpace(name: name)
  }
}

private func firstDragNode(in element: Element) -> Element? {
  if element.dragAction != nil || !element.simultaneousDragActions.isEmpty { return element }
  for child in element.children {
    if let found = firstDragNode(in: child) { return found }
  }
  return nil
}

private func assertPoint(
  _ actual: CGPoint, _ expected: CGPoint, accuracy: CGFloat = 1e-6,
  file: StaticString = #filePath, line: UInt = #line
) {
  XCTAssertEqual(actual.x, expected.x, accuracy: accuracy, file: file, line: line)
  XCTAssertEqual(actual.y, expected.y, accuracy: accuracy, file: file, line: line)
}

private func assertDragRecords(
  _ recorder: DragCoordinateRecorder,
  start: CGPoint,
  end: CGPoint,
  expectedStartLocation: CGPoint,
  expectedEndLocation: CGPoint,
  file: StaticString = #filePath,
  line: UInt = #line
) throws {
  let ended = try XCTUnwrap(recorder.ended, file: file, line: line)
  XCTAssertFalse(recorder.changed.isEmpty, file: file, line: line)
  for value in recorder.changed + [ended] {
    assertPoint(value.startLocation, expectedStartLocation, file: file, line: line)
  }
  let lastChanged = try XCTUnwrap(recorder.changed.last, file: file, line: line)
  assertPoint(lastChanged.location, expectedEndLocation, file: file, line: line)
  assertPoint(ended.location, expectedEndLocation, file: file, line: line)
  XCTAssertEqual(lastChanged.translation.width, end.x - start.x, accuracy: 1e-6, file: file, line: line)
  XCTAssertEqual(lastChanged.translation.height, end.y - start.y, accuracy: 1e-6, file: file, line: line)
}

@MainActor
final class DragCoordinateSpaceTests: XCTestCase {
  private let down = CGPoint(x: 60, y: 50)
  private let moved = CGPoint(x: 90, y: 62)

  // MARK: - Renderer.input path (Android, HarmonyOS, Web hosts)

  func testInputDragReportsLocalCoordinatesByDefault() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(NestedDragProbe(coordinateSpace: .local, recorder: recorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let tree = try XCTUnwrap(renderer.tree)
    let node = try XCTUnwrap(firstDragNode(in: tree))
    XCTAssertGreaterThan(node.frame.minX, 0)
    XCTAssertGreaterThan(node.frame.minY, 0)
    let origin = CGPoint(x: node.frame.minX, y: node.frame.minY)
    XCTAssertGreaterThan(down.x - origin.x, 0)
    XCTAssertGreaterThan(moved.x - origin.x, 0)

    renderer.input(event: 2, point: down)
    renderer.input(event: 1, point: CGPoint(x: down.x + 4, y: down.y))
    renderer.input(event: 1, point: moved)
    renderer.input(event: 3, point: moved)

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - origin.x, y: down.y - origin.y),
      expectedEndLocation: CGPoint(x: moved.x - origin.x, y: moved.y - origin.y))
  }

  func testInputDragReportsRootCoordinatesForGlobalSpace() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(NestedDragProbe(coordinateSpace: .global, recorder: recorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let tree = try XCTUnwrap(renderer.tree)
    let node = try XCTUnwrap(firstDragNode(in: tree))
    XCTAssertGreaterThan(node.frame.minX, 0)
    XCTAssertGreaterThan(node.frame.minY, 0)

    renderer.input(event: 2, point: down)
    renderer.input(event: 1, point: CGPoint(x: down.x + 4, y: down.y))
    renderer.input(event: 1, point: moved)
    renderer.input(event: 3, point: moved)

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  func testInputSimultaneousDragsKeepIndependentCoordinateSpaces() async throws {
    StateRegistry.shared.reset()
    let localRecorder = DragCoordinateRecorder()
    let globalRecorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        NestedDragProbe(
          coordinateSpace: .local,
          simultaneousCoordinateSpace: .global,
          recorder: localRecorder,
          simultaneousRecorder: globalRecorder
        )
      ),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let tree = try XCTUnwrap(renderer.tree)
    let node = try XCTUnwrap(firstDragNode(in: tree))
    let origin = CGPoint(x: node.frame.minX, y: node.frame.minY)

    renderer.input(event: 2, point: down)
    renderer.input(event: 1, point: CGPoint(x: down.x + 4, y: down.y))
    renderer.input(event: 1, point: moved)
    renderer.input(event: 3, point: moved)

    try assertDragRecords(
      localRecorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - origin.x, y: down.y - origin.y),
      expectedEndLocation: CGPoint(x: moved.x - origin.x, y: moved.y - origin.y))
    try assertDragRecords(
      globalRecorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  // MARK: - PointerGestureArbiter path (raw pointer hosts)

  func testRawPointerDragReportsRootCoordinatesForGlobalSpace() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(NestedDragProbe(coordinateSpace: .global, recorder: recorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let tree = try XCTUnwrap(renderer.tree)
    let node = try XCTUnwrap(firstDragNode(in: tree))
    XCTAssertGreaterThan(node.frame.minX, 0)
    XCTAssertGreaterThan(node.frame.minY, 0)

    renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: down.x, y: down.y), timestamp: 1))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: down.x + 4, y: down.y), timestamp: 1.01))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: moved.x, y: moved.y), timestamp: 1.02))
    renderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: moved.x, y: moved.y), timestamp: 1.03))

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  func testRawPointerSimultaneousDragsKeepIndependentCoordinateSpaces() async throws {
    StateRegistry.shared.reset()
    let localRecorder = DragCoordinateRecorder()
    let globalRecorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        NestedDragProbe(
          coordinateSpace: .local,
          simultaneousCoordinateSpace: .global,
          recorder: localRecorder,
          simultaneousRecorder: globalRecorder
        )
      ),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let tree = try XCTUnwrap(renderer.tree)
    let node = try XCTUnwrap(firstDragNode(in: tree))
    let origin = CGPoint(x: node.frame.minX, y: node.frame.minY)

    renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: down.x, y: down.y), timestamp: 1))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: down.x + 4, y: down.y), timestamp: 1.01))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: moved.x, y: moved.y), timestamp: 1.02))
    renderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: moved.x, y: moved.y), timestamp: 1.03))

    try assertDragRecords(
      localRecorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - origin.x, y: down.y - origin.y),
      expectedEndLocation: CGPoint(x: moved.x - origin.x, y: moved.y - origin.y))
    try assertDragRecords(
      globalRecorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  // MARK: - High-priority drags

  func testInputHighPriorityDragUsesGlobalCoordinates() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(HighPriorityDragProbe(coordinateSpace: .global, recorder: recorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    renderer.input(event: 2, point: down)
    renderer.input(event: 1, point: CGPoint(x: down.x + 4, y: down.y))
    renderer.input(event: 1, point: moved)
    renderer.input(event: 3, point: moved)

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  func testRawPointerHighPriorityDragUsesGlobalCoordinates() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(HighPriorityDragProbe(coordinateSpace: .global, recorder: recorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: down.x, y: down.y), timestamp: 1))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: down.x + 4, y: down.y), timestamp: 1.01))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: moved.x, y: moved.y), timestamp: 1.02))
    renderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: moved.x, y: moved.y), timestamp: 1.03))

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  func testNativeRendererHighPriorityDragUsesGlobalCoordinates() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(HighPriorityDragProbe(coordinateSpace: .global, recorder: recorder)))
    renderer.resize(to: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: down.x, y: down.y), timestamp: 1))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: moved.x, y: moved.y), timestamp: 1.02))
    renderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: moved.x, y: moved.y), timestamp: 1.03))

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  // MARK: - NativeRenderer path (retained native nodes)

  func testNativeRendererDragPreservesGlobalCoordinateSpace() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(NestedDragProbe(coordinateSpace: .global, recorder: recorder)))
    renderer.resize(to: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: down.x, y: down.y), timestamp: 1))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: moved.x, y: moved.y), timestamp: 1.02))
    XCTAssertNotNil(renderer.pointerArbiter.activeDragNativeNodeID)
    renderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: moved.x, y: moved.y), timestamp: 1.03))

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: down, expectedEndLocation: moved)
  }

  // MARK: - Named coordinate spaces

  func testInputDragReportsNamedCoordinateSpaceOrigin() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(NamedSpaceDragProbe(name: "canvas", recorder: recorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let tree = try XCTUnwrap(renderer.tree)
    let node = try XCTUnwrap(firstDragNode(in: tree))
    let namedOrigin = CGPoint(x: 25, y: 15)
    XCTAssertNotEqual(
      CGPoint(x: node.frame.minX, y: node.frame.minY), namedOrigin,
      "the named space origin must differ from the target node origin")

    renderer.input(event: 2, point: down)
    renderer.input(event: 1, point: CGPoint(x: down.x + 4, y: down.y))
    renderer.input(event: 1, point: moved)
    renderer.input(event: 3, point: moved)

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - 25, y: down.y - 15),
      expectedEndLocation: CGPoint(x: moved.x - 25, y: moved.y - 15))
  }

  func testRawPointerDragReportsNamedCoordinateSpaceOrigin() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(NamedSpaceDragProbe(name: "canvas", recorder: recorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: down.x, y: down.y), timestamp: 1))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: down.x + 4, y: down.y), timestamp: 1.01))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: moved.x, y: moved.y), timestamp: 1.02))
    renderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: moved.x, y: moved.y), timestamp: 1.03))

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - 25, y: down.y - 15),
      expectedEndLocation: CGPoint(x: moved.x - 25, y: moved.y - 15))
  }

  func testNativeRendererDragPreservesNamedCoordinateSpace() async throws {
    StateRegistry.shared.reset()
    let recorder = DragCoordinateRecorder()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(NamedSpaceDragProbe(name: "canvas", recorder: recorder)))
    renderer.resize(to: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: down.x, y: down.y), timestamp: 1))
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: moved.x, y: moved.y), timestamp: 1.02))
    renderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: moved.x, y: moved.y), timestamp: 1.03))

    try assertDragRecords(
      recorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - 25, y: down.y - 15),
      expectedEndLocation: CGPoint(x: moved.x - 25, y: moved.y - 15))
  }

  func testSimultaneousNamedAndLocalDragsKeepIndependentOrigins() async throws {
    StateRegistry.shared.reset()
    let namedRecorder = DragCoordinateRecorder()
    let localRecorder = DragCoordinateRecorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        NamedSpaceDragProbe(
          name: "canvas", recorder: namedRecorder, simultaneousRecorder: localRecorder)),
      size: Size(width: 300, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let tree = try XCTUnwrap(renderer.tree)
    let node = try XCTUnwrap(firstDragNode(in: tree))
    let localOrigin = CGPoint(x: node.frame.minX, y: node.frame.minY)

    renderer.input(event: 2, point: down)
    renderer.input(event: 1, point: CGPoint(x: down.x + 4, y: down.y))
    renderer.input(event: 1, point: moved)
    renderer.input(event: 3, point: moved)

    try assertDragRecords(
      namedRecorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - 25, y: down.y - 15),
      expectedEndLocation: CGPoint(x: moved.x - 25, y: moved.y - 15))
    try assertDragRecords(
      localRecorder, start: down, end: moved,
      expectedStartLocation: CGPoint(x: down.x - localOrigin.x, y: down.y - localOrigin.y),
      expectedEndLocation: CGPoint(x: moved.x - localOrigin.x, y: moved.y - localOrigin.y))
  }
}
