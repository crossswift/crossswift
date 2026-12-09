import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

final class NativeControlPlaneAndBridgeDeltaTests: XCTestCase {
  @MainActor
  func testRawPointerTapDoubleTapHoverAndSecondaryTap() async {
    StateRegistry.shared.reset()
    var singleTaps = 0
    var doubleTaps = 0
    var hoverStates: [Bool] = []
    var secondaryCount = 0

    let view = VStack(alignment: .leading, spacing: 0) {
      Text("Interactive")
        .frame(width: 120, height: 48)
        .onTapGesture { singleTaps += 1 }
        .onTapGesture(count: 2) { doubleTaps += 1 }
        .onHover { hoverStates.append($0) }
        .contextMenu {
          Button("Copy") {}
        }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.pointerArbiter.configuration = PointerGestureArbiter.Configuration(
      doubleTapTimeout: 0.30,
      doubleTapMaxDistance: 10.0
    )
    renderer.resize(to: Size(width: 240, height: 180))
    renderer.mount()

    // Drive hover enter & exit via backend.onRawPointer hook.
    backend.simulatePointer(PointerEvent(kind: .hover, location: Point(x: 40, y: 20), timestamp: 0.1))
    XCTAssertEqual(hoverStates, [true])
    XCTAssertFalse(renderer.pointerArbiter.hoveredNativeNodeIDs.isEmpty)

    backend.simulatePointer(PointerEvent(kind: .hover, location: Point(x: 200, y: 150), timestamp: 0.2))
    XCTAssertEqual(hoverStates, [true, false])
    XCTAssertTrue(renderer.pointerArbiter.hoveredNativeNodeIDs.isEmpty)

    // Two quick taps -> 1 single tap + 1 double tap.
    backend.simulatePointer(PointerEvent(kind: .down, location: Point(x: 50, y: 24), timestamp: 1.0))
    backend.simulatePointer(PointerEvent(kind: .up, location: Point(x: 50, y: 24), timestamp: 1.05))
    backend.simulatePointer(PointerEvent(kind: .down, location: Point(x: 52, y: 24), timestamp: 1.18))
    backend.simulatePointer(PointerEvent(kind: .up, location: Point(x: 52, y: 24), timestamp: 1.22))
    XCTAssertEqual(singleTaps, 1)
    XCTAssertEqual(doubleTaps, 1)

    // Secondary click invokes contextMenu secondaryAction and hoists overlay.
    let handledSecondary = renderer.dispatchPointer(
      PointerEvent(kind: .secondaryDown, location: Point(x: 50, y: 24), timestamp: 2.0)
    )
    if handledSecondary { secondaryCount += 1 }
    XCTAssertEqual(secondaryCount, 1)
  }

  @MainActor
  func testRawPointerLongPressDurationAndMoveCancel() async {
    StateRegistry.shared.reset()
    var pressing: [Bool] = []
    var longPresses = 0
    var taps = 0

    let view = VStack(alignment: .leading, spacing: 0) {
      Text("HoldTarget")
        .frame(width: 120, height: 48)
        .onTapGesture { taps += 1 }
        .gesture(
          LongPressGesture(minimumDuration: 0.4, maximumDistance: 8)
            .onChanged { pressing.append($0) }
            .onEnded { _ in longPresses += 1 }
        )
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: Size(width: 240, height: 180))
    renderer.mount()

    // Excessive move cancels long press.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 1.0))
    XCTAssertTrue(renderer.pointerArbiter.isLongPressPending)
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 55, y: 20), timestamp: 1.1))
    XCTAssertFalse(renderer.pointerArbiter.isLongPressPending)
    XCTAssertFalse(renderer.checkPointerLongPressTimeout(at: 2.0))
    XCTAssertEqual(longPresses, 0)
    XCTAssertEqual(pressing, [true, false])
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 55, y: 20), timestamp: 2.05))

    // Hold within movement tolerance fires at timeout and suppresses tap.
    pressing.removeAll()
    taps = 0
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 3.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 44, y: 22), timestamp: 3.2))
    XCTAssertTrue(renderer.checkPointerLongPressTimeout(at: 3.45))
    XCTAssertEqual(longPresses, 1)
    XCTAssertEqual(pressing, [true, false])
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 44, y: 22), timestamp: 3.5))
    XCTAssertEqual(taps, 0)
  }

  @MainActor
  func testRawPointerMovingNodeDragWithoutJitter() async throws {
    StateRegistry.shared.reset()

    final class DragRecorder {
      var translations: [CGSize] = []
      var ended: CGSize?
      var taps = 0
    }

    struct MovingDraggableView: View {
      let recorder: DragRecorder
      @State private var offset: CGSize = .zero

      var body: some View {
        ZStack(alignment: .topLeading) {
          Color.clear.frame(width: 400, height: 400)
          Text("DragMe")
            .frame(width: 80, height: 80)
            .offset(x: offset.width, y: offset.height)
            .onTapGesture { recorder.taps += 1 }
            .gesture(
              DragGesture(minimumDistance: 10)
                .onChanged { value in
                  recorder.translations.append(value.translation)
                  offset = value.translation
                }
                .onEnded { value in
                  recorder.ended = value.translation
                }
            )
        }
      }
    }

    let recorder = DragRecorder()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(MovingDraggableView(recorder: recorder)),
      usesEngineLayout: true
    )
    renderer.resize(to: Size(width: 400, height: 400))
    renderer.mount()

    let boxID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .text && $0.value.props.text == "DragMe" })?.key
    )
    let dragContainerID = try XCTUnwrap(
      backend.childrenByParent.first(where: { $0.value.contains(boxID) })?.key
    )
    let initialContainerOrigin = try XCTUnwrap(backend.nodeFrames[dragContainerID]).origin
    let initialLocalTextOrigin = try XCTUnwrap(backend.nodeFrames[boxID]).origin

    // Down at root (40, 40); small move (< 10pt) does not activate drag.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 40), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 46, y: 40), timestamp: 1.01))
    XCTAssertNil(renderer.pointerArbiter.activeDragNativeNodeID)
    XCTAssertTrue(recorder.translations.isEmpty)

    // Cross threshold: drag activates, container shifts by (+12, 0) while inner text stays local.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 52, y: 40), timestamp: 1.02))
    XCTAssertEqual(renderer.pointerArbiter.activeDragNativeNodeID, dragContainerID)
    XCTAssertEqual(recorder.translations.last, CGSize(width: 12, height: 0))
    XCTAssertEqual(
      backend.nodeFrames[dragContainerID]?.minX ?? -1, initialContainerOrigin.x + 12, accuracy: 1e-3)
    XCTAssertEqual(backend.nodeFrames[boxID]?.origin, initialLocalTextOrigin)

    // Subsequent moves while target widget moves every frame remain exact with zero jitter.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 80, y: 65), timestamp: 1.03))
    XCTAssertEqual(recorder.translations.last, CGSize(width: 40, height: 25))
    XCTAssertEqual(
      backend.nodeFrames[dragContainerID]?.minX ?? -1, initialContainerOrigin.x + 40, accuracy: 1e-3)
    XCTAssertEqual(
      backend.nodeFrames[dragContainerID]?.minY ?? -1, initialContainerOrigin.y + 25, accuracy: 1e-3)

    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 115, y: 95), timestamp: 1.04))
    XCTAssertEqual(recorder.translations.last, CGSize(width: 75, height: 55))
    XCTAssertEqual(
      backend.nodeFrames[dragContainerID]?.minX ?? -1, initialContainerOrigin.x + 75, accuracy: 1e-3)
    XCTAssertEqual(
      backend.nodeFrames[dragContainerID]?.minY ?? -1, initialContainerOrigin.y + 55, accuracy: 1e-3)

    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 115, y: 95), timestamp: 1.05))
    XCTAssertNil(renderer.pointerArbiter.activeDragNativeNodeID)
    XCTAssertEqual(recorder.ended, CGSize(width: 75, height: 55))
    XCTAssertEqual(recorder.taps, 0)
  }

  @MainActor
  func testRawPointerOverlayHitTestPassThroughAndTopmostOverlayPriority() async {
    StateRegistry.shared.reset()

    // 1. Opaque overlay with `.allowsHitTesting(false)` passes clicks through.
    var underTaps = 0
    let passThrough = ZStack(alignment: .topLeading) {
      Button("Under") { underTaps += 1 }
        .frame(width: 120, height: 44)
      Rectangle()
        .fill(Color.black.opacity(0.4))
        .frame(width: 120, height: 44)
        .allowsHitTesting(false)
    }

    let backend1 = FakeNativeBackend()
    let renderer1 = NativeRenderer(
      backend: backend1, root: AnyView(passThrough), usesEngineLayout: true)
    renderer1.resize(to: Size(width: 240, height: 180))
    renderer1.mount()

    renderer1.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 1.0))
    renderer1.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 50, y: 20), timestamp: 1.05))
    XCTAssertEqual(underTaps, 1)

    // 2. Active hoisted `.popover` overlay takes priority over underlying root content.
    var rootButtonTaps = 0
    var popoverButtonTaps = 0

    struct PopoverPriorityView: View {
      @State var presented = true
      let onRoot: () -> Void
      let onPopover: () -> Void

      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          Button("Anchor") {}
            .frame(width: 120, height: 30)
            .popover(isPresented: $presented) {
              Button("OverlayAction") { onPopover() }
                .frame(width: 140, height: 40)
            }
          // Directly below Anchor at y = 30..70, overlapped by the popover panel.
          Button("BehindPopover") { onRoot() }
            .frame(width: 140, height: 40)
        }
      }
    }

    let backend2 = FakeNativeBackend()
    let renderer2 = NativeRenderer(
      backend: backend2,
      root: AnyView(
        PopoverPriorityView(
          onRoot: { rootButtonTaps += 1 },
          onPopover: { popoverButtonTaps += 1 }
        )
      ),
      usesEngineLayout: true
    )
    renderer2.resize(to: Size(width: 240, height: 200))
    renderer2.mount()

    // Click at (50, 45) which overlaps both the hoisted popover button and "BehindPopover".
    renderer2.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 45), timestamp: 1.0))
    renderer2.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 50, y: 45), timestamp: 1.05))
    XCTAssertEqual(popoverButtonTaps, 1, "Topmost overlay must receive the click")
    XCTAssertEqual(rootButtonTaps, 0, "Underlying root node must not receive clicks occluded by overlay")
  }

  @MainActor
  func testRawPointerCustomStyledButtonPressedStateTransitions() async throws {
    StateRegistry.shared.reset()

    struct PressLabelStyle: ButtonStyle {
      func makeBody(configuration: Configuration) -> some View {
        Text(configuration.isPressed ? "PRESSED" : "IDLE")
          .frame(width: 100, height: 40)
      }
    }

    var clicks = 0
    var transitions: [(NativeNodeID, Bool)] = []
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        VStack(alignment: .leading, spacing: 0) {
          Button("Act") { clicks += 1 }
            .buttonStyle(PressLabelStyle())
        }
      ),
      usesEngineLayout: true
    )
    renderer.pointerArbiter.onPressedNativeChange = { id, pressed in
      transitions.append((id, pressed))
    }
    renderer.resize(to: Size(width: 200, height: 200))
    renderer.mount()

    let styledID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button && $0.value.props.isStyledButton })?.key
    )
    XCTAssertTrue(backend.liveNodes.values.contains(where: { $0.props.text == "IDLE" }))

    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 1.0))
    XCTAssertEqual(renderer.pointerArbiter.pressedNativeNodeID, styledID)
    XCTAssertTrue(backend.liveNodes.values.contains(where: { $0.props.text == "PRESSED" }))

    // Move outside clears pressed state; move back inside restores it.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 160, y: 160), timestamp: 1.02))
    XCTAssertNil(renderer.pointerArbiter.pressedNativeNodeID)
    XCTAssertTrue(backend.liveNodes.values.contains(where: { $0.props.text == "IDLE" }))

    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 20), timestamp: 1.04))
    XCTAssertEqual(renderer.pointerArbiter.pressedNativeNodeID, styledID)
    XCTAssertTrue(backend.liveNodes.values.contains(where: { $0.props.text == "PRESSED" }))

    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 20), timestamp: 1.06))
    XCTAssertNil(renderer.pointerArbiter.pressedNativeNodeID)
    XCTAssertTrue(backend.liveNodes.values.contains(where: { $0.props.text == "IDLE" }))
    XCTAssertEqual(clicks, 1)
    XCTAssertEqual(transitions.map(\.1), [true, false, true, false])
  }

  @MainActor
  func testTriStateBridgeDeltaNoopDeltaHighChurnFullAndGenerationResync() async throws {
    StateRegistry.shared.reset()

    struct BridgeTestView: View {
      @State private var singleTick = 0
      @State private var bulkVersion = 0

      var body: some View {
        VStack(alignment: .leading, spacing: 4) {
          Button("SingleTick") { singleTick += 1 }
            .frame(width: 100, height: 24)
          Button("BulkChurn") { bulkVersion += 1 }
            .frame(width: 100, height: 24)
          ForEach(0..<12, id: \.self) { i in
            Text("Row \(i)-v\(bulkVersion)")
              .frame(height: 20)
          }
          Text("Dynamic \(singleTick)")
            .offset(x: singleTick == 0 ? 0 : 14, y: 0)
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend, root: AnyView(BridgeTestView()), usesEngineLayout: true)
    renderer.resize(to: Size(width: 300, height: 420))
    renderer.mount()

    // 1. Initial snapshot is `.full` carrying all mounted nodes, frames, and child order.
    let initial = renderer.encodeTreeDelta()
    XCTAssertEqual(initial.mode, .full)
    XCTAssertEqual(initial.sessionGeneration, 1)
    XCTAssertEqual(initial.rootOrder, [try XCTUnwrap(renderer.rootNodeID)])
    XCTAssertTrue(initial.removes.isEmpty)
    XCTAssertGreaterThanOrEqual(initial.upserts.count, 16)
    XCTAssertFalse(initial.childOrders.isEmpty)

    // 2. Unchanged frame emits `.noop`.
    let noop = renderer.encodeTreeDelta(acknowledgedGeneration: initial.sessionGeneration)
    XCTAssertEqual(noop.mode, .noop)
    XCTAssertTrue(noop.upserts.isEmpty)
    XCTAssertTrue(noop.childOrders.isEmpty)
    XCTAssertTrue(noop.removes.isEmpty)
    XCTAssertFalse(noop.rootOrderChanged)

    // 3. Local change (1 node's text + x-offset out of 16 nodes) -> `.delta` with exact updated frame.
    let singleBtnID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button && $0.value.props.text == "SingleTick" })?.key
    )
    backend.simulateTap(singleBtnID)
    let delta = renderer.encodeTreeDelta(acknowledgedGeneration: 1)
    XCTAssertEqual(delta.mode, .delta)
    XCTAssertEqual(delta.upserts.count, 1)
    XCTAssertEqual(delta.upserts[0].props.text, "Dynamic 1")
    XCTAssertEqual(delta.upserts[0].frame.minX, 14, accuracy: 1e-3)
    XCTAssertTrue(delta.removes.isEmpty)

    // 4. Bulk churn (12 of 16 nodes = 75% >= 70% with >= 8 nodes) triggers `.full` fallback.
    let bulkBtnID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button && $0.value.props.text == "BulkChurn" })?.key
    )
    backend.simulateTap(bulkBtnID)
    let highChurn = renderer.encodeTreeDelta(acknowledgedGeneration: 1)
    XCTAssertEqual(highChurn.mode, .full)
    XCTAssertTrue(highChurn.removes.isEmpty)
    XCTAssertTrue(highChurn.upserts.contains(where: { $0.props.text == "Row 11-v1" }))

    // 5. Session generation bump forces `.full` with new generation.
    let nextGen = renderer.bumpBridgeSessionGeneration()
    XCTAssertEqual(nextGen, 2)
    let resynced = renderer.encodeTreeDelta()
    XCTAssertEqual(resynced.mode, .full)
    XCTAssertEqual(resynced.sessionGeneration, 2)

    // Subsequent unchanged poll with matching generation is `.noop`.
    XCTAssertEqual(renderer.encodeTreeDelta(acknowledgedGeneration: 2).mode, .noop)

    // 6. Stale `acknowledgedGeneration` (1 != 2) forces `.full` resync.
    let staleResync = renderer.encodeTreeDelta(acknowledgedGeneration: 1)
    XCTAssertEqual(staleResync.mode, .full)
    XCTAssertEqual(staleResync.sessionGeneration, 2)
  }
}
