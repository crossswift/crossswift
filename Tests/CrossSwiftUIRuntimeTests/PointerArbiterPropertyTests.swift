import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

// MARK: - Hoisted Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

private final class PointerSceneTracker {
  var hovered: Set<Int> = []
  var hoverTransitions: [(id: Int, entered: Bool)] = []
  var tapCounts: [Int: Int] = [:]
  var dragChanges: [(id: Int, tx: Double, ty: Double)] = []
  var dragEnds: [Int] = []
  var activeDragTarget: Int? = nil
}

private struct BoxSpec {
  let id: Int
  let width: Double
  let height: Double
  let hitTesting: Bool
  let hasDrag: Bool
  let zIndex: Double
}

private struct LayeredPointerSceneProbe: View {
  let boxes: [BoxSpec]
  let tracker: PointerSceneTracker

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(boxes, id: \.id) { box in
        if box.hasDrag {
          Text("Box \(box.id)")
            .frame(width: box.width, height: box.height)
            .onHover { isOver in
              tracker.hoverTransitions.append((box.id, isOver))
              if isOver {
                tracker.hovered.insert(box.id)
              } else {
                tracker.hovered.remove(box.id)
              }
            }
            .onTapGesture {
              tracker.tapCounts[box.id, default: 0] += 1
            }
            .gesture(
              DragGesture(minimumDistance: 3)
                .onChanged { value in
                  tracker.activeDragTarget = box.id
                  tracker.dragChanges.append((box.id, value.translation.width, value.translation.height))
                }
                .onEnded { _ in
                  tracker.activeDragTarget = nil
                  tracker.dragEnds.append(box.id)
                }
            )
            .allowsHitTesting(box.hitTesting)
            .zIndex(box.zIndex)
        } else {
          Text("Box \(box.id)")
            .frame(width: box.width, height: box.height)
            .onHover { isOver in
              tracker.hoverTransitions.append((box.id, isOver))
              if isOver {
                tracker.hovered.insert(box.id)
              } else {
                tracker.hovered.remove(box.id)
              }
            }
            .onTapGesture {
              tracker.tapCounts[box.id, default: 0] += 1
            }
            .allowsHitTesting(box.hitTesting)
            .zIndex(box.zIndex)
        }
      }
    }
    .frame(width: 240, height: 320, alignment: .topLeading)
  }
}

private final class DynamicTargetModel: CrossSwiftUIRuntime.ObservableObject {
  @CrossSwiftUIRuntime.Published var showTarget = true
  @CrossSwiftUIRuntime.Published var offsetY: Double = 0
}

private struct MidGestureDynamicProbe: View {
  @ObservedObject var model: DynamicTargetModel
  let tracker: PointerSceneTracker

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if model.offsetY > 0 {
        Color.clear.frame(width: 10, height: model.offsetY)
      }
      if model.showTarget {
        Text("Dynamic")
          .frame(width: 120, height: 50)
          .onHover { isOver in
            if isOver {
              tracker.hovered.insert(1)
            } else {
              tracker.hovered.remove(1)
            }
          }
          .gesture(
            DragGesture(minimumDistance: 2)
              .onChanged { v in
                tracker.dragChanges.append((1, v.translation.width, v.translation.height))
              }
              .onEnded { _ in
                tracker.dragEnds.append(1)
              }
          )
      }
      Text("Static")
        .frame(width: 120, height: 50)
        .onHover { isOver in
          if isOver {
            tracker.hovered.insert(2)
          } else {
            tracker.hovered.remove(2)
          }
        }
        .onTapGesture {
          tracker.tapCounts[2, default: 0] += 1
        }
    }
    .frame(width: 200, height: 240, alignment: .topLeading)
  }
}

// MARK: - Test Suite

@MainActor
final class PointerArbiterPropertyTests: XCTestCase {
  func testRandomPointerEventStreamsZeroStuckHoverAndIdleReset() async {
    await runMainActorProperty(name: "pointer-arbiter-streams", iterations: 25) { rng, _, hint in
      StateRegistry.shared.reset()
      let boxCount = rng.nextInt(in: 3...5)
      let boxes = (0..<boxCount).map { i in
        BoxSpec(
          id: i,
          width: Double(rng.nextInt(in: 80...180)),
          height: Double(rng.nextInt(in: 30...48)),
          hitTesting: rng.nextBool(probability: 0.8),
          hasDrag: rng.nextBool(probability: 0.6),
          zIndex: Double(rng.nextInt(in: 0...2))
        )
      }

      let tracker = PointerSceneTracker()
      let renderer = Renderer(
        backend: FakeBackend(),
        root: AnyView(LayeredPointerSceneProbe(boxes: boxes, tracker: tracker)),
        size: Size(width: 240, height: 320)
      )
      renderer.mount()
      defer { renderer.unmount() }

      var t = 1.0
      var isDown = false
      for _ in 0..<80 {
        let pt = Point(
          x: rng.nextDouble(in: -10...250),
          y: rng.nextDouble(in: -10...330)
        )
        t += rng.nextDouble(in: 0.01...0.15)

        let kind: PointerEventKind
        if isDown {
          kind = rng.nextChoice([.move, .move, .up, .cancel])
        } else {
          kind = rng.nextChoice([.hover, .hover, .down, .hoverExit, .secondaryDown])
        }
        renderer.dispatchPointer(PointerEvent(kind: kind, location: pt, timestamp: t))

        if kind == .down {
          isDown = true
        } else if kind == .up || kind == .cancel {
          isDown = false
          // Verify arbiter returned to idle: a subsequent move without down must NOT fire drag onChanged.
          let dragCountBefore = tracker.dragChanges.count
          t += 0.02
          renderer.dispatchPointer(
            PointerEvent(kind: .move, location: Point(x: pt.x + 25, y: pt.y + 10), timestamp: t)
          )
          XCTAssertEqual(
            tracker.dragChanges.count,
            dragCountBefore,
            "Drag continued firing after \(kind) \(hint)"
          )
        } else if kind == .hoverExit {
          XCTAssertTrue(
            tracker.hovered.isEmpty,
            "Stuck hover detected after hoverExit: \(tracker.hovered) \(hint)"
          )
        }

        // Disabled hit-testing targets must never receive taps or hover.
        for box in boxes where !box.hitTesting {
          XCTAssertFalse(tracker.hovered.contains(box.id), "Non-hit-testing box \(box.id) received hover \(hint)")
          XCTAssertEqual(tracker.tapCounts[box.id, default: 0], 0, "Non-hit-testing box \(box.id) received tap \(hint)")
        }
      }

      // Final cleanup: release if pressed and exit hover -> zero stuck hover.
      if isDown {
        t += 0.02
        renderer.dispatchPointer(PointerEvent(kind: .cancel, location: .zero, timestamp: t))
      }
      t += 0.02
      renderer.dispatchPointer(PointerEvent(kind: .hoverExit, location: Point(x: -50, y: -50), timestamp: t))
      XCTAssertTrue(tracker.hovered.isEmpty, "Stuck hover after final hoverExit: \(tracker.hovered) \(hint)")
    }
  }

  func testDragTranslationMonotonicity() async {
    await runMainActorProperty(name: "pointer-drag-monotonicity", iterations: 30) { rng, _, hint in
      StateRegistry.shared.reset()
      let tracker = PointerSceneTracker()
      let boxes = [BoxSpec(id: 0, width: 180, height: 60, hitTesting: true, hasDrag: true, zIndex: 0)]
      let renderer = Renderer(
        backend: FakeBackend(),
        root: AnyView(LayeredPointerSceneProbe(boxes: boxes, tracker: tracker)),
        size: Size(width: 240, height: 200)
      )
      renderer.mount()
      defer { renderer.unmount() }

      var x = rng.nextDouble(in: 10...50)
      let y = rng.nextDouble(in: 10...40)
      var t = 1.0
      renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: x, y: y), timestamp: t))
      let steps = rng.nextInt(in: 4...12)
      for _ in 0..<steps {
        x += rng.nextDouble(in: 2...15)
        t += 0.016
        renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: x, y: y), timestamp: t))
      }
      t += 0.016
      renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: x, y: y), timestamp: t))

      XCTAssertFalse(tracker.dragChanges.isEmpty, "Expected drag callbacks \(hint)")
      for i in 1..<tracker.dragChanges.count {
        XCTAssertGreaterThanOrEqual(
          tracker.dragChanges[i].tx,
          tracker.dragChanges[i - 1].tx - 1e-6,
          "Drag translation X regressed at step \(i): \(tracker.dragChanges) \(hint)"
        )
      }
      XCTAssertEqual(tracker.dragEnds, [0], "Expected single drag completion \(hint)")
    }
  }

  func testMidGestureUnmountAndFrameMoveRecoversCleanly() async {
    await runMainActorProperty(name: "pointer-mid-gesture-unmount", iterations: 20) { rng, _, hint in
      StateRegistry.shared.reset()
      let model = DynamicTargetModel()
      let tracker = PointerSceneTracker()
      let renderer = Renderer(
        backend: FakeBackend(),
        root: AnyView(MidGestureDynamicProbe(model: model, tracker: tracker)),
        size: Size(width: 200, height: 240)
      )
      renderer.mount()
      defer { renderer.unmount() }

      var t = 1.0
      // Hover and start dragging target 1.
      renderer.dispatchPointer(PointerEvent(kind: .hover, location: Point(x: 40, y: 20), timestamp: t))
      t += 0.02
      renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: t))
      t += 0.02
      renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 55, y: 25), timestamp: t))

      // Mid-gesture: either unmount target 1 or shift its frame down.
      if rng.nextBool() {
        model.showTarget = false
      } else {
        model.offsetY = Double(rng.nextInt(in: 40...90))
      }
      renderer.renderIfNeeded()

      // Continue and terminate the in-flight gesture.
      t += 0.02
      renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 70, y: 30), timestamp: t))
      t += 0.02
      let terminator: PointerEventKind = rng.nextBool() ? .up : .cancel
      renderer.dispatchPointer(PointerEvent(kind: terminator, location: Point(x: 70, y: 30), timestamp: t))
      t += 0.02
      renderer.dispatchPointer(PointerEvent(kind: .hoverExit, location: Point(x: -20, y: -20), timestamp: t))

      XCTAssertTrue(tracker.hovered.isEmpty, "Hover stuck after mid-gesture mutation + exit: \(tracker.hovered) \(hint)")

      // Verify Static target (id 2) is still tappable cleanly afterward.
      let expectedStaticY = model.offsetY + (model.showTarget ? 50.0 : 0.0) + 25.0
      t += 0.05
      renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: expectedStaticY), timestamp: t))
      t += 0.02
      renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: expectedStaticY), timestamp: t))
      XCTAssertEqual(tracker.tapCounts[2, default: 0], 1, "Static target failed to receive tap after recovery \(hint)")
    }
  }
}
