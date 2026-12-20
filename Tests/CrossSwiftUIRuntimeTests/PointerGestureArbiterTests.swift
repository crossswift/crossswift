import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

final class PointerGestureArbiterTests: XCTestCase {
  @MainActor
  func testDragStateResetsOnCompletionAndCancellation() async {
    StateRegistry.shared.reset()
    final class Recorder {
      var changes: [Int] = []
      var completions = 0
    }
    struct Draggable: View {
      let recorder: Recorder
      @GestureState private var count = 0

      var body: some View {
        Text("Drag")
          .frame(width: 100, height: 40)
          .gesture(
            DragGesture(minimumDistance: 2)
              .updating($count) { _, state, _ in state += 1 }
              .onChanged { _ in recorder.changes.append(count) }
              .onEnded { _ in recorder.completions += 1 }
          )
          .allowsWindowActivationEvents()
      }
    }
    let recorder = Recorder()
    let renderer = Renderer(
      backend: FakeBackend(), root: AnyView(Draggable(recorder: recorder)),
      size: Size(width: 100, height: 40))
    renderer.mount()
    defer { renderer.unmount() }
    for end in [PointerEventKind.up, .cancel, .up] {
      renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 10, y: 20), timestamp: 1))
      renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 15, y: 20), timestamp: 2))
      renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 20, y: 20), timestamp: 3))
      renderer.dispatchPointer(PointerEvent(kind: end, location: Point(x: 20, y: 20), timestamp: 4))
    }
    XCTAssertEqual(recorder.changes, [1, 2, 1, 2, 1, 2])
    XCTAssertEqual(recorder.completions, 2)
  }

  @MainActor
  func testSingleTapInsideOutsideAndCancel() async {
    StateRegistry.shared.reset()
    var tapCount = 0
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        VStack(alignment: .leading, spacing: 0) {
          Text("TapMe")
            .frame(width: 100, height: 40)
            .onTapGesture { tapCount += 1 }
        }
      ),
      size: Size(width: 200, height: 200)
    )
    renderer.mount()

    // Tap inside fires once.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 52, y: 22), timestamp: 1.05))
    XCTAssertEqual(tapCount, 1)

    // Pointer down inside, released outside does not fire.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 150, y: 150), timestamp: 2.02))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 150, y: 150), timestamp: 2.05))
    XCTAssertEqual(tapCount, 1)

    // Pointer cancel aborts pending tap.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 3.0))
    renderer.dispatchPointer(PointerEvent(kind: .cancel, location: Point(x: 50, y: 20), timestamp: 3.02))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 50, y: 20), timestamp: 3.05))
    XCTAssertEqual(tapCount, 1)
  }

  @MainActor
  func testDoubleTapTimedWindowAndDistance() async {
    StateRegistry.shared.reset()
    var singleTaps = 0
    var doubleTaps = 0
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        VStack(alignment: .leading, spacing: 0) {
          Text("Target")
            .frame(width: 120, height: 50)
            .onTapGesture { singleTaps += 1 }
            .onTapGesture(count: 2) { doubleTaps += 1 }
        }
      ),
      size: Size(width: 200, height: 200)
    )
    renderer.mount()
    renderer.pointerArbiter.configuration = PointerGestureArbiter.Configuration(
      doubleTapTimeout: 0.30,
      doubleTapMaxDistance: 10.0
    )

    // Two taps within 0.20s and 3pt -> 1 single tap (on first click) + 1 double tap (on second).
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 25), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 25), timestamp: 1.05))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 43, y: 25), timestamp: 1.20))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 43, y: 25), timestamp: 1.25))
    XCTAssertEqual(singleTaps, 1)
    XCTAssertEqual(doubleTaps, 1)

    // Immediate 3rd tap starts a fresh sequence, not a second double-tap.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 43, y: 25), timestamp: 1.30))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 43, y: 25), timestamp: 1.35))
    XCTAssertEqual(singleTaps, 2)
    XCTAssertEqual(doubleTaps, 1)

    // Tap after timeout expires (0.50s > 0.30s) -> single tap, no double tap.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 43, y: 25), timestamp: 1.85))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 43, y: 25), timestamp: 1.90))
    XCTAssertEqual(singleTaps, 3)
    XCTAssertEqual(doubleTaps, 1)

    // Tap within timeout but too far away (25pt > 10pt) -> single tap, no double tap.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 68, y: 25), timestamp: 2.00))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 68, y: 25), timestamp: 2.05))
    XCTAssertEqual(singleTaps, 4)
    XCTAssertEqual(doubleTaps, 1)
  }

  @MainActor
  func testLongPressDurationAndCancellationOnMove() async {
    StateRegistry.shared.reset()
    var pressingHistory: [Bool] = []
    var longPressFired = 0
    var tapFired = 0

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        VStack(alignment: .leading, spacing: 0) {
          Text("Hold")
            .frame(width: 120, height: 50)
            .onTapGesture { tapFired += 1 }
            .gesture(
              LongPressGesture(minimumDuration: 0.5, maximumDistance: 8)
                .onChanged { pressingHistory.append($0) }
                .onEnded { _ in longPressFired += 1 }
            )
        }
      ),
      size: Size(width: 200, height: 200)
    )
    renderer.mount()

    // Case 1: Move beyond maximumDistance cancels long press.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 25), timestamp: 1.0))
    XCTAssertTrue(renderer.pointerArbiter.isLongPressPending)
    XCTAssertEqual(pressingHistory, [true])

    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 55, y: 25), timestamp: 1.2))
    XCTAssertFalse(renderer.pointerArbiter.isLongPressPending)
    XCTAssertEqual(pressingHistory, [true, false])
    XCTAssertFalse(renderer.checkPointerLongPressTimeout(at: 2.0))
    XCTAssertEqual(longPressFired, 0)
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 55, y: 25), timestamp: 2.05))

    // Case 2: Small movement within maximumDistance fires on timeout and suppresses tap.
    pressingHistory.removeAll()
    tapFired = 0
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 25), timestamp: 3.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 44, y: 28), timestamp: 3.3))
    XCTAssertTrue(renderer.pointerArbiter.isLongPressPending)
    XCTAssertEqual(longPressFired, 0)

    XCTAssertTrue(renderer.checkPointerLongPressTimeout(at: 3.55))
    XCTAssertEqual(longPressFired, 1)
    XCTAssertFalse(renderer.pointerArbiter.isLongPressPending)
    XCTAssertEqual(pressingHistory, [true, false])

    // Releasing after long-press fired must not fire tap.
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 44, y: 28), timestamp: 3.60))
    XCTAssertEqual(tapFired, 0)
  }

  @MainActor
  func testDragThresholdAndMovingTargetStabilityZeroJitter() async throws {
    StateRegistry.shared.reset()

    final class Recorder {
      var changedTranslations: [CGSize] = []
      var endedTranslation: CGSize?
      var tapCount = 0
    }

    struct DraggableBox: View {
      let recorder: Recorder
      @State private var offset: CGSize = .zero

      var body: some View {
        ZStack(alignment: .topLeading) {
          Color.clear.frame(width: 400, height: 400)
          Text("DragBox")
            .frame(width: 80, height: 80)
            .offset(x: offset.width, y: offset.height)
            .onTapGesture { recorder.tapCount += 1 }
            .gesture(
              DragGesture(minimumDistance: 10)
                .onChanged { value in
                  recorder.changedTranslations.append(value.translation)
                  offset = value.translation
                }
                .onEnded { value in
                  recorder.endedTranslation = value.translation
                }
            )
        }
      }
    }

    let recorder = Recorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(DraggableBox(recorder: recorder)),
      size: Size(width: 400, height: 400)
    )
    renderer.mount()

    let initialBox = try XCTUnwrap(findNode(in: renderer.tree!, text: "DragBox"))
    let initialOrigin = initialBox.frame.origin

    // Pointer down inside box at root (40, 40).
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 40), timestamp: 1.0))
    XCTAssertNil(renderer.pointerArbiter.activeDragNodeID)

    // Move 6pt (< minimumDistance 10): drag does not activate yet.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 46, y: 40), timestamp: 1.01))
    XCTAssertNil(renderer.pointerArbiter.activeDragNodeID)
    XCTAssertTrue(recorder.changedTranslations.isEmpty)

    // Move to (52, 40) (12pt >= 10): drag activates and shifts the widget's frame by (+12, 0).
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 52, y: 40), timestamp: 1.02))
    XCTAssertNotNil(renderer.pointerArbiter.activeDragNodeID)
    XCTAssertEqual(recorder.changedTranslations.last, CGSize(width: 12, height: 0))

    let movedBox1 = try XCTUnwrap(findNode(in: renderer.tree!, text: "DragBox"))
    XCTAssertEqual(movedBox1.frame.minX, initialOrigin.x + 12, accuracy: 1e-6)
    XCTAssertEqual(movedBox1.frame.minY, initialOrigin.y, accuracy: 1e-6)

    // Continue dragging while target widget keeps moving every frame:
    // Root-coordinate deltas must remain monotonically exact with zero oscillation/jitter.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 75, y: 55), timestamp: 1.03))
    XCTAssertEqual(recorder.changedTranslations.last, CGSize(width: 35, height: 15))
    let movedBox2 = try XCTUnwrap(findNode(in: renderer.tree!, text: "DragBox"))
    XCTAssertEqual(movedBox2.frame.minX, initialOrigin.x + 35, accuracy: 1e-6)
    XCTAssertEqual(movedBox2.frame.minY, initialOrigin.y + 15, accuracy: 1e-6)

    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 110, y: 90), timestamp: 1.04))
    XCTAssertEqual(recorder.changedTranslations.last, CGSize(width: 70, height: 50))
    let movedBox3 = try XCTUnwrap(findNode(in: renderer.tree!, text: "DragBox"))
    XCTAssertEqual(movedBox3.frame.minX, initialOrigin.x + 70, accuracy: 1e-6)
    XCTAssertEqual(movedBox3.frame.minY, initialOrigin.y + 50, accuracy: 1e-6)

    // Release completes drag cleanly and suppresses tap.
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 110, y: 90), timestamp: 1.05))
    XCTAssertNil(renderer.pointerArbiter.activeDragNodeID)
    XCTAssertEqual(recorder.endedTranslation, CGSize(width: 70, height: 50))
    XCTAssertEqual(recorder.tapCount, 0)
  }

  @MainActor
  func testOverlayHitTestPassThrough() async {
    StateRegistry.shared.reset()
    var underneathTaps = 0

    let passThroughView = ZStack(alignment: .topLeading) {
      Button("Underneath") { underneathTaps += 1 }
        .frame(width: 120, height: 44)
      Rectangle()
        .fill(Color.black.opacity(0.4))
        .frame(width: 120, height: 44)
        .allowsHitTesting(false)
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(passThroughView),
      size: Size(width: 200, height: 200)
    )
    renderer.mount()

    let hit = renderer.pointerArbiter.hitTest(renderer.tree!, at: Point(x: 60, y: 22))
    XCTAssertTrue(hit.contains(where: { $0.props.text == "Underneath" }))

    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 60, y: 22), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 60, y: 22), timestamp: 1.05))
    XCTAssertEqual(underneathTaps, 1)

    // Without allowsHitTesting(false), an opaque overlay intercepts pointer events.
    var blockedTaps = 0
    let blockingView = ZStack(alignment: .topLeading) {
      Button("Underneath") { blockedTaps += 1 }
        .frame(width: 120, height: 44)
      Rectangle()
        .fill(Color.black.opacity(0.4))
        .frame(width: 120, height: 44)
    }
    let blockingRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(blockingView),
      size: Size(width: 200, height: 200)
    )
    blockingRenderer.mount()

    blockingRenderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: 60, y: 22), timestamp: 1.0))
    blockingRenderer.dispatchPointer(
      PointerEvent(kind: .up, location: Point(x: 60, y: 22), timestamp: 1.05))
    XCTAssertEqual(blockedTaps, 0)
  }

  @MainActor
  func testPressedStateTransitionsForCustomStyledButton() async throws {
    StateRegistry.shared.reset()

    struct InspectableStyle: ButtonStyle {
      func makeBody(configuration: Configuration) -> some View {
        Text(configuration.isPressed ? "PRESSED" : "IDLE")
          .frame(width: 100, height: 40)
      }
    }

    var actionCount = 0
    var transitions: [(NodeID, Bool)] = []
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        VStack(alignment: .leading, spacing: 0) {
          Button("Go") { actionCount += 1 }
            .buttonStyle(InspectableStyle())
        }
      ),
      size: Size(width: 200, height: 200)
    )
    renderer.pointerArbiter.onPressedChange = { id, pressed in
      transitions.append((id, pressed))
    }
    renderer.mount()

    let styledButton = try XCTUnwrap(findNode(in: renderer.tree!, kind: .styledButton))
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "IDLE"))

    // Down enters pressed state.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 1.0))
    XCTAssertEqual(renderer.pointerArbiter.pressedNodeID, styledButton.id)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "PRESSED"))

    // Moving outside button frame clears pressed visual state while pointer is still down.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 160, y: 160), timestamp: 1.02))
    XCTAssertNil(renderer.pointerArbiter.pressedNodeID)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "IDLE"))

    // Moving back inside restores pressed visual state.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 50, y: 20), timestamp: 1.04))
    XCTAssertEqual(renderer.pointerArbiter.pressedNodeID, styledButton.id)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "PRESSED"))

    // Up releases pressed state and fires action once.
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 50, y: 20), timestamp: 1.06))
    XCTAssertNil(renderer.pointerArbiter.pressedNodeID)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "IDLE"))
    XCTAssertEqual(actionCount, 1)
    XCTAssertEqual(transitions.map(\.1), [true, false, true, false])

    // Down then cancel releases pressed state without firing action.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 2.0))
    XCTAssertEqual(renderer.pointerArbiter.pressedNodeID, styledButton.id)
    renderer.dispatchPointer(PointerEvent(kind: .cancel, location: Point(x: 50, y: 20), timestamp: 2.02))
    XCTAssertNil(renderer.pointerArbiter.pressedNodeID)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "IDLE"))
    XCTAssertEqual(actionCount, 1)
  }

  @MainActor
  func testHoverAndSecondaryClickRouting() async {
    StateRegistry.shared.reset()
    var hoverStates: [Bool] = []
    var secondaryPoint: CGPoint?

    let root = VStack(alignment: .leading, spacing: 0) {
      Text("Hoverable")
        .frame(width: 100, height: 40)
        .onHover { hoverStates.append($0) }
    }
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(root),
      size: Size(width: 200, height: 200)
    )
    renderer.mount()

    // Attach a secondaryAction directly to verify right-click routing.
    var treeCopy = renderer.tree!
    treeCopy.children[0].secondaryAction = { pt in secondaryPoint = pt }

    let arbiter = PointerGestureArbiter()
    arbiter.handle(PointerEvent(kind: .hover, location: Point(x: 30, y: 20), timestamp: 1.0), in: treeCopy)
    XCTAssertEqual(hoverStates, [true])
    XCTAssertFalse(arbiter.hoveredNodeIDs.isEmpty)

    arbiter.handle(PointerEvent(kind: .hover, location: Point(x: 180, y: 180), timestamp: 1.1), in: treeCopy)
    XCTAssertEqual(hoverStates, [true, false])
    XCTAssertTrue(arbiter.hoveredNodeIDs.isEmpty)

    let handledSecondary = arbiter.handle(
      PointerEvent(kind: .secondaryDown, location: Point(x: 25, y: 15), timestamp: 1.2),
      in: treeCopy
    )
    XCTAssertTrue(handledSecondary)
    XCTAssertEqual(secondaryPoint, CGPoint(x: 25, y: 15))
  }
}
