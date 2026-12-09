import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

private final class EngineSpyLeafMeasurer: LeafMeasurer {
  let backing = DeterministicLeafMeasurer()
  var textMeasureCount = 0
  var controlMeasureCount = 0
  var invalidateCount = 0

  func measureText(_ request: TextMeasureRequest) -> Size {
    textMeasureCount += 1
    return backing.measureText(request)
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    controlMeasureCount += 1
    return backing.measureControl(request)
  }

  func invalidateCaches() {
    invalidateCount += 1
    backing.invalidateCaches()
  }
}

final class EngineLayoutNativeRendererTests: XCTestCase {
  @MainActor
  private func absoluteFrame(
    of id: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> Rect? {
    guard var rect = backend.nodeFrames[id] else { return nil }
    var current = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key {
      if let parentRect = backend.nodeFrames[parent] {
        rect.origin.x += parentRect.minX
        rect.origin.y += parentRect.minY
      }
      current = parent
    }
    return rect
  }

  @MainActor
  private func referenceTree<V: View>(
    _ view: V,
    size: Size,
    leafMeasurer: (any LeafMeasurer)? = nil
  ) -> Element {
    let saved = EnvironmentValues.current
    var env = EnvironmentValues()
    env.usesNativeVirtualization = true
    env.usesNativeScroll = true
    EnvironmentValues.current = env
    defer { EnvironmentValues.current = saved }

    var el = normalize(_render(view, path: ViewPath()))
    resolveEnvironment(&el, colorScheme: env.colorScheme)
    LayoutEngine(leafMeasurer: leafMeasurer).layout(root: &el, in: size)
    return el
  }

  @MainActor
  func testNestedStacksSpacerLayoutPriorityPaddingAndFrameMatchLayoutEngine() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 300, height: 200)
    let view = VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text("Left")
          .layoutPriority(1)
        Spacer(minLength: 12)
        Text("Right")
      }
      .padding(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))

      Text("FixedBox")
        .frame(width: 120, height: 32)
    }

    let measurer = EngineSpyLeafMeasurer()
    let backend = FakeNativeBackend()
    backend.leafMeasurer = measurer

    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    // No native flow layout containers or layout props should be emitted.
    let forbiddenKinds: Set<NativeNodeKind> = [.vStack, .hStack, .zStack, .grid, .spacer]
    for (_, entry) in backend.liveNodes {
      XCTAssertFalse(
        forbiddenKinds.contains(entry.kind),
        "Engine layout must not emit native flow container \(entry.kind)"
      )
      XCTAssertFalse(entry.props.fillWidth)
      XCTAssertFalse(entry.props.fillHeight)
      XCTAssertFalse(entry.props.nonSizingLayer)
      XCTAssertEqual(entry.props.padding, .zero)
      XCTAssertEqual(entry.props.spacing, 0)
      XCTAssertNil(entry.props.width)
      XCTAssertNil(entry.props.height)
    }

    let ref = referenceTree(view, size: viewport, leafMeasurer: DeterministicLeafMeasurer())
    for label in ["Left", "Right", "FixedBox"] {
      let refNode = try XCTUnwrap(findNode(in: ref, text: label))
      let nativeID = try XCTUnwrap(
        backend.liveNodes.first(where: { $0.value.kind == .text && $0.value.props.text == label })?.key
      )
      let actual = try XCTUnwrap(absoluteFrame(of: nativeID, in: backend))
      XCTAssertEqual(actual.minX, refNode.frame.minX, accuracy: 1e-3, "\(label) minX")
      XCTAssertEqual(actual.minY, refNode.frame.minY, accuracy: 1e-3, "\(label) minY")
      XCTAssertEqual(actual.width, refNode.frame.width, accuracy: 1e-3, "\(label) width")
      XCTAssertEqual(actual.height, refNode.frame.height, accuracy: 1e-3, "\(label) height")
    }
  }

  @MainActor
  func testBackgroundOverlayNonSizingAndHiddenPreservesSpace() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 240, height: 180)
    let view = VStack(alignment: .leading, spacing: 6) {
      Text("Primary")
        .background { Color.blue }
        .overlay { Color.red.opacity(0.25) }
      Text("Ghost")
        .hidden()
      Text("AfterGhost")
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    let ref = referenceTree(view, size: viewport)
    let refPrimary = try XCTUnwrap(findNode(in: ref, text: "Primary"))
    let refGhost = try XCTUnwrap(findNode(in: ref, text: "Ghost"))
    let refAfter = try XCTUnwrap(findNode(in: ref, text: "AfterGhost"))

    let primaryID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.props.text == "Primary" })?.key)
    let ghostID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.props.text == "Ghost" })?.key)
    let afterID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.props.text == "AfterGhost" })?.key)

    let primaryFrame = try XCTUnwrap(absoluteFrame(of: primaryID, in: backend))
    let ghostFrame = try XCTUnwrap(absoluteFrame(of: ghostID, in: backend))
    let afterFrame = try XCTUnwrap(absoluteFrame(of: afterID, in: backend))

    // Background & overlay must not expand the primary view beyond its measured text size.
    XCTAssertEqual(primaryFrame, refPrimary.frame)
    // Background & overlay shapes match the primary frame without using `nonSizingLayer`.
    let shapes = backend.liveNodes.filter { $0.value.kind == .shape }
    XCTAssertEqual(shapes.count, 2)
    for (shapeID, shapeNode) in shapes {
      XCTAssertFalse(shapeNode.props.nonSizingLayer)
      let sf = try XCTUnwrap(absoluteFrame(of: shapeID, in: backend))
      XCTAssertEqual(sf, refPrimary.frame)
    }

    // Hidden child keeps its space and sets `visible == false`.
    XCTAssertEqual(backend.liveNodes[ghostID]?.props.visible, false)
    XCTAssertEqual(ghostFrame, refGhost.frame)
    XCTAssertEqual(afterFrame, refAfter.frame)
    XCTAssertGreaterThan(afterFrame.minY, ghostFrame.maxY)
  }

  @MainActor
  func testScrollViewEmitsExplicitContentSizeAndViewportBounds() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 220, height: 120)
    let view = ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(0..<10, id: \.self) { i in
          Text("Item \(i)")
            .frame(height: 30)
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    let scrollID = try XCTUnwrap(renderer.firstNodeID(of: .scrollView))
    let scrollFrame = try XCTUnwrap(backend.nodeFrames[scrollID])
    XCTAssertEqual(scrollFrame.width, 220, accuracy: 1e-3)
    XCTAssertEqual(scrollFrame.height, 120, accuracy: 1e-3)

    // 10 items * 30 + 9 spacings * 10 = 390pt content height; non-scroll width stays 220pt.
    let contentSize = try XCTUnwrap(backend.scrollContentSizes[scrollID])
    XCTAssertEqual(contentSize.width, 220, accuracy: 1e-3)
    XCTAssertEqual(contentSize.height, 390, accuracy: 1e-3)

    // Canvas container child inside scrollView has the exact content size.
    let canvasID = try XCTUnwrap(backend.childrenByParent[scrollID]?.first)
    XCTAssertEqual(backend.liveNodes[canvasID]?.kind, .container)
    let canvasFrame = try XCTUnwrap(backend.nodeFrames[canvasID])
    XCTAssertEqual(canvasFrame.size.width, 220, accuracy: 1e-3)
    XCTAssertEqual(canvasFrame.size.height, 390, accuracy: 1e-3)
  }

  @MainActor
  func testVirtualListVariableHeightRowLayoutAndSlotRecycling() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 320, height: 400)
    let view = ScrollView(.vertical) {
      LazyVStack(spacing: 4) {
        ForEach(0..<500, id: \.self) { row in
          HStack(spacing: 0) {
            Text("Row \(row)")
            Spacer()
            Text(row % 2 == 0 ? "Short" : "Tall")
          }
          .frame(height: row % 2 == 0 ? 44 : 72)
        }
      }
    }

    let backend = FakeNativeBackend()
    backend.leafMeasurer = EngineSpyLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    let listFrame = try XCTUnwrap(backend.nodeFrames[listID])
    XCTAssertEqual(listFrame.width, 320, accuracy: 1e-3)

    // Bind slot #1 to even row (height 44).
    backend.resetHistory()
    let slotRoot0 = try XCTUnwrap(backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(backend.liveNodes[slotRoot0]?.kind, .container)
    let slotFrame0 = try XCTUnwrap(backend.nodeFrames[slotRoot0])
    XCTAssertEqual(slotFrame0, Rect(x: 0, y: 0, width: 320, height: 44))

    let children0 = backend.childrenByParent[slotRoot0] ?? []
    XCTAssertEqual(children0.count, 2, "HStack + Spacer flatten to just the 2 Text leaves")
    let leftFrame0 = try XCTUnwrap(backend.nodeFrames[children0[0]])
    let rightFrame0 = try XCTUnwrap(backend.nodeFrames[children0[1]])
    XCTAssertEqual(leftFrame0.minX, 0, accuracy: 1e-3)
    XCTAssertEqual(rightFrame0.maxX, 320, accuracy: 1e-3)
    XCTAssertEqual(leftFrame0.minY, 12, accuracy: 1e-3) // (44 - 20) / 2

    // Recycle slot #1 and rebind to odd row (height 72): reuses slot root and updates frames.
    backend.simulateRecycleRow(listID: listID, slotID: 1)
    backend.resetHistory()
    let slotRoot1 = try XCTUnwrap(backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 1))
    XCTAssertEqual(slotRoot1, slotRoot0)
    XCTAssertEqual(renderer.lastStats.createdCount, 0)
    XCTAssertEqual(renderer.lastStats.removedCount, 0)
    XCTAssertEqual(renderer.lastStats.reusedSlotBinds, 1)

    let slotFrame1 = try XCTUnwrap(backend.nodeFrames[slotRoot1])
    XCTAssertEqual(slotFrame1, Rect(x: 0, y: 0, width: 320, height: 72))
    let leftFrame1 = try XCTUnwrap(backend.nodeFrames[children0[0]])
    let rightFrame1 = try XCTUnwrap(backend.nodeFrames[children0[1]])
    XCTAssertEqual(leftFrame1.minX, 0, accuracy: 1e-3)
    XCTAssertEqual(rightFrame1.maxX, 320, accuracy: 1e-3)
    XCTAssertEqual(leftFrame1.minY, 26, accuracy: 1e-3) // (72 - 20) / 2

    // Also verify horizontal LazyHStack virtual list constrains row height to viewport height.
    let hView = ScrollView(.horizontal) {
      LazyHStack(spacing: 8) {
        ForEach(0..<100, id: \.self) { col in
          VStack(spacing: 0) {
            Text("Col \(col)")
            Spacer()
            Text("Bottom")
          }
          .frame(width: col % 2 == 0 ? 60 : 110)
        }
      }
    }
    let hBackend = FakeNativeBackend()
    let hRenderer = NativeRenderer(backend: hBackend, root: AnyView(hView), usesEngineLayout: true)
    hRenderer.resize(to: Size(width: 400, height: 150))
    hRenderer.mount()

    let hListID = try XCTUnwrap(hRenderer.firstNodeID(of: .virtualList))
    let hSlot0 = try XCTUnwrap(hBackend.simulateBindRow(listID: hListID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(hBackend.nodeFrames[hSlot0], Rect(x: 0, y: 0, width: 60, height: 150))
    hBackend.simulateRecycleRow(listID: hListID, slotID: 1)
    let hSlot1 = try XCTUnwrap(hBackend.simulateBindRow(listID: hListID, slotID: 1, rowIndex: 1))
    XCTAssertEqual(hSlot1, hSlot0)
    XCTAssertEqual(hBackend.nodeFrames[hSlot1], Rect(x: 0, y: 0, width: 110, height: 150))
  }

  @MainActor
  func testPaintOnlyUpdatesTriggerZeroLeafMeasuresAndZeroFrameUpdates() async throws {
    StateRegistry.shared.reset()

    struct PaintOnlyView: View {
      @State private var active = false
      var body: some View {
        VStack(alignment: .leading, spacing: 8) {
          Button("Toggle") { active.toggle() }
          Text("Constant Geometry Label")
            .foregroundStyle(active ? Color.red : Color.blue)
            .opacity(active ? 0.5 : 1.0)
          VStack(alignment: .leading) {
            Text("Card Title")
              .foregroundStyle(active ? Color.white : Color.black)
          }
          .background(active ? Color.green : Color.gray)
        }
      }
    }

    let measurer = EngineSpyLeafMeasurer()
    let backend = FakeNativeBackend()
    backend.leafMeasurer = measurer
    let renderer = NativeRenderer(
      backend: backend, root: AnyView(PaintOnlyView()), usesEngineLayout: true)
    renderer.resize(to: Size(width: 260, height: 200))
    renderer.mount()

    let textAfterMount = measurer.textMeasureCount
    let controlAfterMount = measurer.controlMeasureCount
    XCTAssertGreaterThan(textAfterMount, 0)
    XCTAssertGreaterThan(controlAfterMount, 0)

    let toggleID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button })?.key)

    backend.resetHistory()
    for _ in 0..<10 {
      backend.simulateTap(toggleID)
    }

    XCTAssertEqual(
      measurer.textMeasureCount - textAfterMount, 0,
      "Paint-only updates must trigger 0 text re-measurements"
    )
    XCTAssertEqual(
      measurer.controlMeasureCount - controlAfterMount, 0,
      "Paint-only updates must trigger 0 control re-measurements"
    )
    XCTAssertTrue(
      backend.frameBatches.isEmpty,
      "Paint-only updates must emit 0 batchSetFrames updates, got \(backend.frameBatches)"
    )
  }

  @MainActor
  func testPureSubtreeTranslationEmitsOnlyMovedContainerFrame() async throws {
    StateRegistry.shared.reset()

    struct TranslatingSubtreeView: View {
      @State private var expanded = false
      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          Button("Expand") { expanded.toggle() }
            .frame(width: 100, height: expanded ? 60 : 20)
          VStack(alignment: .leading, spacing: 4) {
            Text("Card Header")
            Text("Card Line 1")
            Text("Card Line 2")
          }
          .background(Color.blue)
          .id("card")
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend, root: AnyView(TranslatingSubtreeView()), usesEngineLayout: true)
    renderer.resize(to: Size(width: 240, height: 260))
    renderer.mount()

    let expandID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button })?.key)
    let cardID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .container && $0.key != backend.rootID })?.key
    )
    let cardChildIDs = Set(backend.childrenByParent[cardID] ?? [])
    XCTAssertEqual(cardChildIDs.count, 3)

    let initialCardFrame = try XCTUnwrap(backend.nodeFrames[cardID])
    XCTAssertEqual(initialCardFrame.minY, 20, accuracy: 1e-3)

    backend.resetHistory()
    backend.simulateTap(expandID)

    let movedCardFrame = try XCTUnwrap(backend.nodeFrames[cardID])
    XCTAssertEqual(movedCardFrame.minY, 60, accuracy: 1e-3)
    XCTAssertEqual(movedCardFrame.size, initialCardFrame.size)

    // Verify ONLY the changed frames (header + card container) were emitted, and ZERO
    // unchanged descendants inside the translated card container appeared in batchSetFrames.
    let updatedIDs = Set(backend.frameBatches.flatMap { $0.map(\.0) })
    XCTAssertTrue(updatedIDs.contains(cardID))
    XCTAssertTrue(
      updatedIDs.isDisjoint(with: cardChildIDs),
      "Translated container's unchanged children must not emit redundant frame updates"
    )
  }
}
