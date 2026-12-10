import Foundation
import Observation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

@Observable
private final class ExpandableRowModel {
  var expanded = false
}

private final class DummyHostedAdapter {
  let tag: String
  init(_ tag: String) { self.tag = tag }
}

private struct HostedLeaf: View, _PrimitiveView {
  typealias Body = Never
  let adapter: DummyHostedAdapter
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    var el = Element(kind: .hostedView, props: NodeProps())
    el.hostedViewAdapter = adapter
    return el
  }
}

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

    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: viewport)
    renderer.mount()

    // No native flow layout containers or layout props should be emitted.
    let forbiddenKinds: Set<NativeNodeKind> = [.vStack, .hStack, .zStack, .grid, .spacer]
    for (_, entry) in backend.liveNodes {
      XCTAssertFalse(
        forbiddenKinds.contains(entry.kind),
        "Engine layout must not emit native flow container \(entry.kind)"
      )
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
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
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
    // Background & overlay shapes match the primary frame.
    let shapes = backend.liveNodes.filter { $0.value.kind == .shape }
    XCTAssertEqual(shapes.count, 2)
    for (shapeID, _) in shapes {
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
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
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
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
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
    let hRenderer = NativeRenderer(backend: hBackend, root: AnyView(hView))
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
      backend: backend, root: AnyView(PaintOnlyView()))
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
      backend: backend, root: AnyView(TranslatingSubtreeView()))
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

  @MainActor
  func testAnchoredPopupMetadataAndDismissCallback() async throws {
    StateRegistry.shared.reset()

    struct PopoverFixture: View {
      @State private var open = false
      var body: some View {
        VStack(alignment: .leading, spacing: 8) {
          Button("Open") { open = true }
            .popover(isPresented: $open, arrowEdge: .trailing) {
              Text("Anchored Body")
                .frame(width: 180, height: 90)
            }
        }
        .padding(16)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(PopoverFixture()))
    renderer.resize(to: Size(width: 400, height: 300))
    renderer.mount()

    let openBtn = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button })?.key
    )
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)

    backend.simulateTap(openBtn)
    XCTAssertEqual(backend.overlayRootIDs.count, 1)
    let overlayID = try XCTUnwrap(backend.overlayRootIDs.first)
    let overlayProps = try XCTUnwrap(backend.liveNodes[overlayID]?.props)
    XCTAssertEqual(overlayProps.popupAnchorID, openBtn)
    XCTAssertEqual(overlayProps.popupStyle, 1)
    XCTAssertEqual(overlayProps.popupEdge, 3)

    // Light-dismiss callback from host window clears the popover state and removes the overlay.
    backend.simulatePopupDismiss(overlayID)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
    XCTAssertFalse(backend.liveNodes.values.contains { $0.props.text == "Anchored Body" })
  }

  @MainActor
  func testHostedViewSyncLifecycleOnMountUpdateAndRemoval() async throws {
    StateRegistry.shared.reset()

    struct HostedHostView: View {
      let adapterA: DummyHostedAdapter
      let adapterB: DummyHostedAdapter
      @State private var phase = 0
      var body: some View {
        VStack(spacing: 8) {
          Button("Next") { phase += 1 }
          if phase == 0 {
            HostedLeaf(adapter: adapterA).frame(width: 120, height: 40)
          } else if phase == 1 {
            HostedLeaf(adapter: adapterB).frame(width: 120, height: 40)
          }
        }
      }
    }

    let adapterA = DummyHostedAdapter("A")
    let adapterB = DummyHostedAdapter("B")
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(HostedHostView(adapterA: adapterA, adapterB: adapterB))
    )
    renderer.resize(to: Size(width: 240, height: 160))
    renderer.mount()

    let hostedID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .hostedView })?.key
    )
    XCTAssertTrue((backend.hostedSyncs[hostedID] as? DummyHostedAdapter) === adapterA)

    let nextBtn = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button })?.key
    )
    backend.simulateTap(nextBtn)
    XCTAssertTrue((backend.hostedSyncs[hostedID] as? DummyHostedAdapter) === adapterB)

    backend.simulateTap(nextBtn)
    XCTAssertNil(backend.hostedSyncs[hostedID])
    XCTAssertTrue(backend.hostedSyncHistory.last?.0 == hostedID && backend.hostedSyncHistory.last?.1 == nil)
  }

  @MainActor
  func testLayoutAnimatorDrivesSmoothFrameUpdatesOnNativeRenderer() async throws {
    StateRegistry.shared.reset()

    struct AnimatedBarView: View {
      @State private var expanded = false
      var body: some View {
        VStack(alignment: .leading, spacing: 8) {
          Button("Expand") {
            withAnimation(.linear(duration: 0.4)) {
              expanded.toggle()
            }
          }
          Color.blue
            .frame(width: expanded ? 200 : 100, height: 24)
            .id("bar")
        }
      }
    }

    var now: TimeInterval = 10.0
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(AnimatedBarView()))
    renderer.clock = { now }
    renderer.resize(to: Size(width: 300, height: 120))
    renderer.mount()

    let barID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .shape })?.key
    )
    XCTAssertEqual(backend.nodeFrames[barID]?.width ?? 0, 100, accuracy: 0.5)
    XCTAssertFalse(renderer.hasActiveAnimations)

    let expandBtn = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .button })?.key
    )
    backend.simulateTap(expandBtn)
    XCTAssertTrue(renderer.hasActiveAnimations, "withAnimation must start active layout animation")

    now = 10.2
    let stillActive = renderer.stepAnimations()
    XCTAssertTrue(stillActive)
    let midWidth = try XCTUnwrap(backend.nodeFrames[barID]?.width)
    XCTAssertGreaterThan(midWidth, 120)
    XCTAssertLessThan(midWidth, 180)

    now = 10.5
    let afterEnd = renderer.stepAnimations()
    XCTAssertFalse(afterEnd)
    XCTAssertEqual(backend.nodeFrames[barID]?.width ?? 0, 200, accuracy: 0.5)
  }

  @MainActor
  func testTextFieldSubmitAndRichTextLinkTapDispatch() async throws {
    StateRegistry.shared.reset()

    var submitted = 0
    var openedURLs: [URL] = []

    struct FormAndLinksView: View {
      @State private var text = ""
      let onSubmit: () -> Void
      var body: some View {
        VStack(alignment: .leading, spacing: 10) {
          TextField("Query", text: $text)
            .onSubmit(onSubmit)
            .frame(width: 220, height: 28)
          Text((try? AttributedString(markdown: "Visit [Docs](https://example.com/docs) today")) ?? AttributedString(""))
            .frame(width: 240, height: 24)
        }
        .padding(10)
      }
    }

    let backend = FakeNativeBackend()
    var customEnv = backend.environment
    customEnv.openURL = OpenURLAction { url in
      openedURLs.append(url)
      return .handled
    }

    final class OpenURLBackend: NativeNodeBackend {
      let inner: FakeNativeBackend
      let env: EnvironmentValues
      init(inner: FakeNativeBackend, env: EnvironmentValues) {
        self.inner = inner
        self.env = env
      }
      var environment: EnvironmentValues { env }
      var onTap: ((NativeNodeID) -> Void)? { get { inner.onTap } set { inner.onTap = newValue } }
      var onLinkTap: ((NativeNodeID, Int) -> Void)? { get { inner.onLinkTap } set { inner.onLinkTap = newValue } }
      var onHover: ((NativeNodeID, Bool) -> Void)? { get { inner.onHover } set { inner.onHover = newValue } }
      var onRawPointer: ((PointerEvent) -> Void)? { get { inner.onRawPointer } set { inner.onRawPointer = newValue } }
      var onTextChanged: ((NativeNodeID, String) -> Void)? { get { inner.onTextChanged } set { inner.onTextChanged = newValue } }
      var onSubmit: ((NativeNodeID) -> Void)? { get { inner.onSubmit } set { inner.onSubmit = newValue } }
      var onBoolChanged: ((NativeNodeID, Bool) -> Void)? { get { inner.onBoolChanged } set { inner.onBoolChanged = newValue } }
      var onDoubleChanged: ((NativeNodeID, Double) -> Void)? { get { inner.onDoubleChanged } set { inner.onDoubleChanged = newValue } }
      var onIntChanged: ((NativeNodeID, Int) -> Void)? { get { inner.onIntChanged } set { inner.onIntChanged = newValue } }
      var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)? {
        get { inner.onScrollGeometryChanged } set { inner.onScrollGeometryChanged = newValue }
      }
      var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)? {
        get { inner.onBindVirtualRow } set { inner.onBindVirtualRow = newValue }
      }
      var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)? {
        get { inner.onRecycleVirtualRow } set { inner.onRecycleVirtualRow = newValue }
      }
      var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)? {
        get { inner.onTeardownVirtualRow } set { inner.onTeardownVirtualRow = newValue }
      }
      func apply(_ mutations: [NativeMutation]) { inner.apply(mutations) }
      func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) { inner.batchSetFrames(updates) }
      func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) { inner.setScrollContentSize(scrollID, size: size) }
    }

    let wrapper = OpenURLBackend(inner: backend, env: customEnv)
    let renderer = NativeRenderer(
      backend: wrapper,
      root: AnyView(FormAndLinksView { submitted += 1 })
    )
    renderer.resize(to: Size(width: 300, height: 140))
    renderer.mount()

    let tfID = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.kind == .textField })?.key)
    backend.simulateSubmit(tfID)
    XCTAssertEqual(submitted, 1)

    let linkTextID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .text && !$0.value.props.textRuns.isEmpty })?.key
    )
    let linkFrame = try XCTUnwrap(absoluteFrame(of: linkTextID, in: backend))
    // "Visit " (6 chars) + "Docs" (4 chars) + " today" (6 chars) = 16 chars; "Docs" sits around 50% across.
    let linkTapPt = Point(x: linkFrame.minX + linkFrame.width * 0.5, y: linkFrame.minY + linkFrame.height * 0.5)
    backend.simulatePointer(PointerEvent(kind: .down, location: linkTapPt, timestamp: 1.0))
    backend.simulatePointer(PointerEvent(kind: .up, location: linkTapPt, timestamp: 1.05))
    XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://example.com/docs"])

    // Tapping non-link prefix ("Visit ") must not fire the link action.
    let plainTapPt = Point(x: linkFrame.minX + linkFrame.width * 0.08, y: linkFrame.minY + linkFrame.height * 0.5)
    backend.simulatePointer(PointerEvent(kind: .down, location: plainTapPt, timestamp: 2.0))
    backend.simulatePointer(PointerEvent(kind: .up, location: plainTapPt, timestamp: 2.05))
    XCTAssertEqual(openedURLs.count, 1)
  }

  @MainActor
  func testVirtualListDynamicSlotExtentUpdatesWhenRowHeightChanges() async throws {
    StateRegistry.shared.reset()

    struct DynamicRowView: View {
      let model: ExpandableRowModel
      var body: some View {
        VStack(alignment: .leading, spacing: 4) {
          Text("Row Title")
          if model.expanded {
            Color.gray.frame(height: 60)
          }
        }
        .padding(8)
      }
    }

    struct DynamicVirtualListView: View {
      let models: [ExpandableRowModel]
      var body: some View {
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(models.indices, id: \.self) { idx in
              DynamicRowView(model: models[idx])
            }
          }
        }
      }
    }

    let models = [ExpandableRowModel(), ExpandableRowModel()]
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(DynamicVirtualListView(models: models))
    )
    renderer.resize(to: Size(width: 320, height: 300))
    renderer.mount()

    let listID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key
    )
    let slotRoot = try XCTUnwrap(backend.simulateBindRow(listID: listID, slotID: 7, rowIndex: 0))
    let initialHeight = try XCTUnwrap(backend.nodeFrames[slotRoot]?.height)
    XCTAssertTrue(backend.virtualSlotExtentUpdates.isEmpty)

    models[0].expanded = true
    await Task.yield()
    renderer.renderIfNeeded()

    let updatedHeight = try XCTUnwrap(backend.nodeFrames[slotRoot]?.height)
    XCTAssertGreaterThan(updatedHeight, initialHeight + 50)
    XCTAssertEqual(backend.virtualSlotExtentUpdates.count, 1)
    XCTAssertEqual(backend.virtualSlotExtentUpdates[0].0, listID)
    XCTAssertEqual(backend.virtualSlotExtentUpdates[0].1, 7)
    XCTAssertEqual(backend.virtualSlotExtentUpdates[0].2, updatedHeight, accuracy: 0.5)
  }

  @MainActor
  func testUnboundedVirtualListGridAndHorizontalLazyStackHaveNonZeroHeight() async throws {
    StateRegistry.shared.reset()

    struct GalleryCardFixture: View {
      var body: some View {
        ScrollView(.vertical) {
          VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(
              columns: [GridItem(.adaptive(minimum: 120), spacing: 10)],
              spacing: 10
            ) {
              ForEach(0..<8, id: \.self) { idx in
                Text("Tile \(idx)")
                  .frame(maxWidth: .infinity)
                  .padding(.vertical, 16)
              }
            }
            .padding(16)

            ScrollView(.horizontal) {
              LazyHStack(spacing: 12) {
                ForEach(1...10, id: \.self) { idx in
                  VStack(alignment: .leading, spacing: 4) {
                    Text("Card \(idx)")
                    Text("Horizontal item")
                  }
                  .padding(14)
                  .frame(width: 130, alignment: .leading)
                }
              }
              .padding(16)
            }

            ScrollView(.vertical) {
              LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(1...30, id: \.self) { row in
                  Text("Row #\(row)").padding(.vertical, 8)
                }
              }
              .padding(16)
            }
            .frame(height: 220)
          }
        }
      }
    }

    // 1. Default backend (supportsNativeVirtualGrid == true): virtualized LazyVGrid,
    //    horizontal LazyHStack, and bounded vertical LazyVStack all have proper non-zero bounds.
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(GalleryCardFixture()))
    renderer.resize(to: Size(width: 800, height: 700))
    renderer.mount()

    let vLists = backend.liveNodes.filter { $0.value.kind == .virtualList }
    XCTAssertEqual(vLists.count, 3)

    // LazyVGrid virtualList (count == 8) must NOT collapse to height 0 inside outer ScrollView.
    let gridVL = try XCTUnwrap(vLists.first { $0.value.props.virtualListCount == 8 })
    let gridFrame = try XCTUnwrap(backend.nodeFrames[gridVL.key])
    XCTAssertGreaterThan(gridFrame.height, 80, "Adaptive LazyVGrid must measure non-zero multi-row height")

    // Horizontal ScrollView + LazyHStack (count == 10) must NOT collapse to 32pt padding-only height.
    let hScroll = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .scrollView && $0.value.props.scrollAxes == .horizontal }
    )
    let hScrollFrame = try XCTUnwrap(backend.nodeFrames[hScroll.key])
    XCTAssertGreaterThan(hScrollFrame.height, 80, "Horizontal ScrollView + LazyHStack must measure card height + padding")
    let hVL = try XCTUnwrap(vLists.first { $0.value.props.virtualListCount == 10 })
    let hVLFrame = try XCTUnwrap(backend.nodeFrames[hVL.key])
    XCTAssertEqual(hVLFrame.minX, 16, accuracy: 0.5)
    XCTAssertEqual(hVLFrame.minY, 16, accuracy: 0.5)
    XCTAssertEqual(hVLFrame.width, hScrollFrame.width - 32, accuracy: 1.0)
    XCTAssertGreaterThan(hVLFrame.height, 48)

    // Bounded vertical ScrollView(.frame(height: 220)) + LazyVStack(30) must clamp VirtualList
    // strictly inside the 220pt viewport with 16pt padding insets (never expanding past 220pt).
    let boundedVL = try XCTUnwrap(vLists.first { $0.value.props.virtualListCount == 30 })
    let boundedFrame = try XCTUnwrap(backend.nodeFrames[boundedVL.key])
    XCTAssertEqual(boundedFrame.minX, 16, accuracy: 0.5)
    XCTAssertEqual(boundedFrame.minY, 16, accuracy: 0.5)
    XCTAssertEqual(boundedFrame.height, 188, accuracy: 1.0)

    // 2. Host with 1D-only VirtualList (`supportsNativeVirtualGrid == false`):
    //    LazyVGrid lowers directly via LayoutEngine's 2D GridLayout into multi-column tiles.
    let oneDBackend = FakeNativeBackend()
    let oneDRenderer = NativeRenderer(
      backend: oneDBackend,
      root: AnyView(GalleryCardFixture().environment(\.supportsNativeVirtualGrid, false))
    )
    oneDRenderer.resize(to: Size(width: 800, height: 700))
    oneDRenderer.mount()

    let tile0 = try XCTUnwrap(oneDBackend.liveNodes.first { $0.value.props.text == "Tile 0" }?.key)
    let tile1 = try XCTUnwrap(oneDBackend.liveNodes.first { $0.value.props.text == "Tile 1" }?.key)
    let tile0Frame = try XCTUnwrap(absoluteFrame(of: tile0, in: oneDBackend))
    let tile1Frame = try XCTUnwrap(absoluteFrame(of: tile1, in: oneDBackend))
    XCTAssertEqual(tile0Frame.minY, tile1Frame.minY, accuracy: 0.5, "Tile 0 and Tile 1 must share row 0 in 2D LazyVGrid")
    XCTAssertGreaterThan(tile1Frame.minX, tile0Frame.maxX, "Tile 1 must sit to the right of Tile 0")
  }

  @MainActor
  func testSelectableListRowsIncludePaddingInEngineLayoutFrames() async throws {
    StateRegistry.shared.reset()

    struct SidebarFixture: View {
      @State var selection: String? = "buttons"
      var body: some View {
        List(selection: $selection) {
          Section("Controls") {
            HStack(spacing: 8) {
              Color.blue.frame(width: 24, height: 24)
              Text("Button")
            }
            .tag("buttons")
            HStack(spacing: 8) {
              Color.green.frame(width: 24, height: 24)
              Text("Toggle")
            }
            .tag("toggles")
          }
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(SidebarFixture()))
    renderer.resize(to: Size(width: 232, height: 400))
    renderer.mount()

    let rowButtons = backend.liveNodes
      .filter { $0.value.kind == .button }
      .compactMap { id, _ -> (NativeNodeID, Rect)? in
        guard let f = absoluteFrame(of: id, in: backend) else { return nil }
        return (id, f)
      }
      .sorted { $0.1.minY < $1.1.minY }

    XCTAssertEqual(rowButtons.count, 2)
    // 24pt icon + 5pt top + 5pt bottom padding = 34pt row height (not 24pt unpadded).
    XCTAssertEqual(rowButtons[0].1.height, 34, accuracy: 0.5)
    XCTAssertEqual(rowButtons[1].1.height, 34, accuracy: 0.5)
    // Pitch = 34pt height + 2pt list spacing = 36pt.
    XCTAssertEqual(rowButtons[1].1.minY - rowButtons[0].1.minY, 36, accuracy: 0.5)

    // Leading icon inside row 0 is inset by 8pt leading and 5pt top padding.
    let row0Kids = backend.childrenByParent[rowButtons[0].0] ?? []
    let blueBadgeID = try XCTUnwrap(
      row0Kids.first { backend.liveNodes[$0]?.props.background == Color.blue }
    )
    let badgeLocal = try XCTUnwrap(backend.nodeFrames[blueBadgeID])
    XCTAssertEqual(badgeLocal.minX, 8, accuracy: 0.5)
    XCTAssertEqual(badgeLocal.minY, 5, accuracy: 0.5)
  }

  @MainActor
  func testRawPointerHitTestingRespectsScrollOffsetAndVirtualListSlots() async throws {
    StateRegistry.shared.reset()

    var tappedScrolledItems: [Int] = []
    struct ScrolledButtonsView: View {
      let onTap: (Int) -> Void
      var body: some View {
        ScrollView(.vertical) {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<10, id: \.self) { idx in
              Button(action: { onTap(idx) }) {
                Text("Item \(idx)")
                  .frame(width: 200, height: 40, alignment: .leading)
              }
              .buttonStyle(.plain)
            }
          }
        }
        .frame(width: 200, height: 120)
      }
    }

    let scrollBackend = FakeNativeBackend()
    let scrollRenderer = NativeRenderer(
      backend: scrollBackend,
      root: AnyView(ScrolledButtonsView { tappedScrolledItems.append($0) })
    )
    scrollRenderer.resize(to: Size(width: 200, height: 120))
    scrollRenderer.mount()

    let scrollID = try XCTUnwrap(scrollBackend.liveNodes.first { $0.value.kind == .scrollView }?.key)
    // Before scrolling, y=20 hits Item 0.
    scrollRenderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 1.0))
    scrollRenderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 50, y: 20), timestamp: 1.05))
    XCTAssertEqual(tappedScrolledItems, [0])

    // Scroll down by 120pt -> Item 3 now occupies y=0..40 in viewport coordinates.
    scrollRenderer.dispatchScrollGeometry(
      scrollID,
      offset: Point(x: 0, y: 120),
      contentSize: Size(width: 200, height: 400),
      containerSize: Size(width: 200, height: 120)
    )
    scrollRenderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 2.0))
    scrollRenderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 50, y: 20), timestamp: 2.05))
    XCTAssertEqual(tappedScrolledItems, [0, 3])

    // VirtualList raw pointer hit-testing across bound slots.
    var tappedVirtualRows: [Int] = []
    struct VirtualTapListView: View {
      let onTap: (Int) -> Void
      var body: some View {
        ScrollView(.vertical) {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(0..<10, id: \.self) { idx in
              Button(action: { onTap(idx) }) {
                Text("Virtual \(idx)")
                  .frame(width: 200, height: 36, alignment: .leading)
              }
              .buttonStyle(.plain)
            }
          }
        }
        .frame(width: 200, height: 160)
      }
    }

    let vlBackend = FakeNativeBackend()
    let vlRenderer = NativeRenderer(
      backend: vlBackend,
      root: AnyView(VirtualTapListView { tappedVirtualRows.append($0) })
    )
    vlRenderer.resize(to: Size(width: 200, height: 160))
    vlRenderer.mount()

    let listID = try XCTUnwrap(vlBackend.liveNodes.first { $0.value.kind == .virtualList }?.key)
    XCTAssertNotNil(vlBackend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 0))
    XCTAssertNotNil(vlBackend.simulateBindRow(listID: listID, slotID: 2, rowIndex: 1))
    XCTAssertNotNil(vlBackend.simulateBindRow(listID: listID, slotID: 3, rowIndex: 2))

    // Row 0 is y=0..36, spacing=4, Row 1 is y=40..76, Row 2 is y=80..116.
    vlRenderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 55), timestamp: 3.0))
    vlRenderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 55), timestamp: 3.05))
    XCTAssertEqual(tappedVirtualRows, [1])

    // Scroll VirtualList by 40pt -> Row 2 now sits at y=40..76.
    vlRenderer.dispatchScrollGeometry(
      listID,
      offset: Point(x: 0, y: 40),
      contentSize: Size(width: 200, height: 396),
      containerSize: Size(width: 200, height: 160)
    )
    vlRenderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 55), timestamp: 4.0))
    vlRenderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 55), timestamp: 4.05))
    XCTAssertEqual(tappedVirtualRows, [1, 2])
  }

  @MainActor
  func testEmbeddedNavigationStackTitleStaysInsideStackWithoutPushingSplitDetailHeader() async throws {
    StateRegistry.shared.reset()

    struct SplitWithEmbeddedStack: View {
      @State var selection: String? = "nav"
      var body: some View {
        NavigationSplitView {
          List(selection: $selection) {
            Text("Nav").tag("nav")
          }
        } detail: {
          VStack(alignment: .leading, spacing: 0) {
            Text("Gallery Header")
              .padding(.vertical, 12)
            Divider()
            NavigationStack {
              Text("Stack Body")
                .navigationTitle("Root")
            }
            .frame(height: 170)
            Spacer()
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(SplitWithEmbeddedStack()))
    renderer.resize(to: Size(width: 900, height: 500))
    renderer.mount()

    let headerID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Gallery Header" }?.key
    )
    let rootTitleID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Root" }?.key
    )
    let headerFrame = try XCTUnwrap(absoluteFrame(of: headerID, in: backend))
    let rootTitleFrame = try XCTUnwrap(absoluteFrame(of: rootTitleID, in: backend))

    // Gallery Header must remain at top of detail column (not pushed down 44pt by an extra SplitView bar).
    XCTAssertLessThan(headerFrame.minY, 20, "Embedded NavigationStack title must not hoist above detail header")
    // "Root" renders inside the embedded NavigationStack card below Gallery Header.
    XCTAssertGreaterThan(rootTitleFrame.minY, headerFrame.maxY)
  }

  @MainActor
  func testSwitchToggleFixedSizeGapAndBoundedMaxWidthTextFieldInHStackAndForm() async throws {
    StateRegistry.shared.reset()

    struct ControlsSpacingFixture: View {
      @State var darkMode = false
      @State var username = "Ada"
      @State var password = "secret-passphrase"
      @State var reveal = false
      @State var appName = "DesktopUIGallery"

      var body: some View {
        VStack(alignment: .leading, spacing: 16) {
          HStack(spacing: 14) {
            Text("Title")
            Spacer()
            Toggle("Dark", isOn: $darkMode)
              .toggleStyle(.switch)
              .fixedSize()
          }
          .padding(.horizontal, 16)

          HStack(spacing: 12) {
            Text("Username")
              .frame(width: 84, alignment: .trailing)
            TextField("Enter username", text: $username)
              .textFieldStyle(.roundedBorder)
              .frame(maxWidth: 320)
          }

          HStack(spacing: 12) {
            SecureField("Password", text: $password)
              .textFieldStyle(.roundedBorder)
              .frame(maxWidth: 280)
            Toggle("Reveal", isOn: $reveal)
              .toggleStyle(.checkbox)
          }

          Form {
            Section("General") {
              TextField("Application Name", text: $appName)
            }
          }
          .formStyle(.grouped)
          .frame(height: 120)
        }
        .padding(16)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(ControlsSpacingFixture()))
    renderer.resize(to: Size(width: 800, height: 500))
    renderer.mount()

    // 1. Fixed-size SwitchToggleStyle gap is 8pt (not 36pt from spacing + Spacer + spacing).
    let darkLabelID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Dark" }?.key
    )
    let switchID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .toggle }?.key)
    let darkFrame = try XCTUnwrap(absoluteFrame(of: darkLabelID, in: backend))
    let switchFrame = try XCTUnwrap(absoluteFrame(of: switchID, in: backend))
    XCTAssertEqual(switchFrame.minX - darkFrame.maxX, 8, accuracy: 1.0)

    // 2. TextField.frame(maxWidth: 320) inside HStack expands to 320pt.
    let usernameFieldID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .textField && $0.value.props.placeholder == "Enter username" }?.key
    )
    let usernameFieldFrame = try XCTUnwrap(absoluteFrame(of: usernameFieldID, in: backend))
    XCTAssertEqual(usernameFieldFrame.width, 320, accuracy: 1.0)

    // 3. SecureField.frame(maxWidth: 280) expands to 280pt and preserves 12pt spacing before Reveal checkbox.
    let secureFieldID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .textField && $0.value.props.secure }?.key
    )
    let checkboxID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .checkbox }?.key)
    let secureFrame = try XCTUnwrap(absoluteFrame(of: secureFieldID, in: backend))
    let checkboxFrame = try XCTUnwrap(absoluteFrame(of: checkboxID, in: backend))
    XCTAssertEqual(secureFrame.width, 280, accuracy: 1.0)
    XCTAssertEqual(checkboxFrame.minX - secureFrame.maxX, 12, accuracy: 1.0)

    // 4. Grouped Form TextField expands to 240pt and stays strictly inside the 800pt viewport - padding.
    let appNameFieldID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .textField && $0.value.props.placeholder == "Application Name" }?.key
    )
    let appNameFrame = try XCTUnwrap(absoluteFrame(of: appNameFieldID, in: backend))
    XCTAssertEqual(appNameFrame.width, 240, accuracy: 1.0)
    XCTAssertLessThanOrEqual(appNameFrame.maxX, 800 - 16, "Form TextField must stay within padded card bounds")
  }

  @MainActor
  func testSemanticControlsQueryLeafMeasurerIntrinsicSizesAndAvoidPickerOverlap() async throws {
    StateRegistry.shared.reset()

    final class HostControlMeasurer: LeafMeasurer {
      let base = DeterministicLeafMeasurer()
      var measuredRequests: [ControlMeasureRequest] = []
      func measureText(_ request: TextMeasureRequest) -> Size { base.measureText(request) }
      func measureControl(_ request: ControlMeasureRequest) -> Size {
        measuredRequests.append(request)
        switch request.kind {
        case .picker:
          // Simulate GTK3 GtkComboBoxText sizing to widest item + dropdown button chrome.
          return Size(width: max(131, Double(request.label.count) * 8 + 36), height: 34)
        case .toggle:
          return Size(width: 50, height: 26)
        case .checkbox:
          return Size(width: 28, height: 22)
        case .slider:
          return Size(width: request.maxWidth ?? 140, height: 24)
        case .progressIndicator:
          return Size(width: request.maxWidth ?? 140, height: 20)
        default:
          return base.measureControl(request)
        }
      }
      func invalidateCaches() { base.invalidateCaches() }
    }

    struct SemanticControlsFixture: View {
      @State var choice = "System"
      @State var on = false
      var body: some View {
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 16) {
            Picker("Appearance", selection: $choice) {
              Text("System").tag("System")
              Text("Light").tag("Light")
              Text("High Contrast").tag("High Contrast")
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 260)

            Text("Active: \(choice)")
          }
          Toggle("Dark", isOn: $on)
            .toggleStyle(.switch)
            .fixedSize()
          Toggle("Check", isOn: $on)
            .toggleStyle(.checkbox)
        }
        .padding(16)
      }
    }

    let measurer = HostControlMeasurer()
    let backend = FakeNativeBackend()
    backend.leafMeasurer = measurer
    let renderer = NativeRenderer(backend: backend, root: AnyView(SemanticControlsFixture()))
    renderer.resize(to: Size(width: 600, height: 300))
    renderer.mount()

    // Picker must query LeafMeasurer with the widest item ("High Contrast") and never overlap sibling text.
    let pickerReqs = measurer.measuredRequests.filter { $0.kind == .picker }
    XCTAssertFalse(pickerReqs.isEmpty)
    XCTAssertTrue(pickerReqs.contains { $0.label == "High Contrast" })

    let pickerID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .picker }?.key)
    let activeID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Active: System" }?.key)
    let pickerFrame = try XCTUnwrap(absoluteFrame(of: pickerID, in: backend))
    let activeFrame = try XCTUnwrap(absoluteFrame(of: activeID, in: backend))
    XCTAssertGreaterThanOrEqual(pickerFrame.width, 131 - 0.5)
    XCTAssertEqual(pickerFrame.height, 34, accuracy: 0.5)
    XCTAssertGreaterThanOrEqual(
      activeFrame.minX,
      pickerFrame.maxX + 15.5,
      "Active: System label must sit strictly to the right of native Picker without overlap"
    )

    // Toggle switch & checkbox must receive host-measured sizes (50x26 and 28x22).
    let toggleID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .toggle }?.key)
    let checkboxID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .checkbox }?.key)
    let toggleFrame = try XCTUnwrap(absoluteFrame(of: toggleID, in: backend))
    let checkboxFrame = try XCTUnwrap(absoluteFrame(of: checkboxID, in: backend))
    XCTAssertEqual(toggleFrame.width, 50, accuracy: 0.5)
    XCTAssertEqual(toggleFrame.height, 26, accuracy: 0.5)
    XCTAssertEqual(checkboxFrame.width, 28, accuracy: 0.5)
    XCTAssertEqual(checkboxFrame.height, 22, accuracy: 0.5)
  }

  @MainActor
  func testTextEditorFillsExplicitFrameHeightAndPreservesIdealAndMultilineNaturalSizing() async throws {
    StateRegistry.shared.reset()

    // 1. TextEditor().frame(height: 110) inside ScrollView fills the full 110pt (no 62pt shrink or 180pt overflow).
    struct FramedTextEditorInScroll: View {
      @State var notes = "Line 1\nLine 2"
      var body: some View {
        ScrollView {
          VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $notes)
              .font(.system(size: 13))
              .frame(height: 110)
              .overlay {
                RoundedRectangle(cornerRadius: 6)
                  .strokeBorder(Color.gray.opacity(0.35), lineWidth: 1)
              }
            Text("Footer")
          }
          .padding(16)
        }
      }
    }

    let backend1 = FakeNativeBackend()
    let renderer1 = NativeRenderer(backend: backend1, root: AnyView(FramedTextEditorInScroll()))
    renderer1.resize(to: Size(width: 500, height: 400))
    renderer1.mount()

    let editor1ID = try XCTUnwrap(
      backend1.liveNodes.first { $0.value.kind == .textField && $0.value.props.multiline }?.key
    )
    let border1ID = try XCTUnwrap(backend1.liveNodes.first { $0.value.kind == .shape }?.key)
    let editor1Frame = try XCTUnwrap(absoluteFrame(of: editor1ID, in: backend1))
    let border1Frame = try XCTUnwrap(absoluteFrame(of: border1ID, in: backend1))
    XCTAssertEqual(editor1Frame.height, 110, accuracy: 0.5)
    XCTAssertEqual(editor1Frame.minY, border1Frame.minY, accuracy: 0.5)
    XCTAssertEqual(editor1Frame.maxY, border1Frame.maxY, accuracy: 0.5)
    XCTAssertEqual(editor1Frame.width, 468, accuracy: 0.5)

    // 2. Unconstrained TextEditor inside vertical ScrollView falls back to idealHeight (180pt).
    struct UnconstrainedTextEditorInScroll: View {
      @State var notes = "Notes"
      var body: some View {
        ScrollView {
          TextEditor(text: $notes)
        }
      }
    }
    let backend2 = FakeNativeBackend()
    let renderer2 = NativeRenderer(backend: backend2, root: AnyView(UnconstrainedTextEditorInScroll()))
    renderer2.resize(to: Size(width: 400, height: 500))
    renderer2.mount()
    let editor2ID = try XCTUnwrap(
      backend2.liveNodes.first { $0.value.kind == .textField && $0.value.props.multiline }?.key
    )
    let editor2Frame = try XCTUnwrap(absoluteFrame(of: editor2ID, in: backend2))
    XCTAssertEqual(editor2Frame.height, 180, accuracy: 0.5)

    // 3. TextEditor inside fixed-height VStack expands to fill remaining vertical space.
    struct FlexibleTextEditorInVStack: View {
      @State var notes = "Note body"
      var body: some View {
        VStack(spacing: 0) {
          Text("Header").frame(height: 40)
          TextEditor(text: $notes)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    let backend3 = FakeNativeBackend()
    let renderer3 = NativeRenderer(backend: backend3, root: AnyView(FlexibleTextEditorInVStack()))
    renderer3.resize(to: Size(width: 400, height: 500))
    renderer3.mount()
    let editor3ID = try XCTUnwrap(
      backend3.liveNodes.first { $0.value.kind == .textField && $0.value.props.multiline }?.key
    )
    let editor3Frame = try XCTUnwrap(absoluteFrame(of: editor3ID, in: backend3))
    XCTAssertEqual(editor3Frame.height, 460, accuracy: 0.5)

    // 4. Bare TextField(..., axis: .vertical) inside VStack keeps natural 3-line height (does not stretch to 460pt).
    struct BareMultilineFieldInVStack: View {
      @State var bio = "Short bio"
      var body: some View {
        VStack(spacing: 0) {
          TextField("Bio", text: $bio, axis: .vertical)
          Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    let backend4 = FakeNativeBackend()
    let renderer4 = NativeRenderer(backend: backend4, root: AnyView(BareMultilineFieldInVStack()))
    renderer4.resize(to: Size(width: 400, height: 500))
    renderer4.mount()
    let field4ID = try XCTUnwrap(
      backend4.liveNodes.first { $0.value.kind == .textField && $0.value.props.multiline }?.key
    )
    let field4Frame = try XCTUnwrap(absoluteFrame(of: field4ID, in: backend4))
    XCTAssertGreaterThanOrEqual(field4Frame.height, 55)
    XCTAssertLessThan(field4Frame.height, 100)
  }

  @MainActor
  func testModalSheetStaysCenteredInsideViewportWhenAnchorIsNearBottom() async throws {
    StateRegistry.shared.reset()

    struct SheetNearBottomFixture: View {
      @State var showSheet = true
      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          Color.clear.frame(height: 420)
          VStack(alignment: .leading, spacing: 8) {
            Button("Present Sheet") { showSheet = true }
          }
          .padding(16)
          .sheet(isPresented: $showSheet) {
            VStack(alignment: .leading, spacing: 14) {
              Text("Modal Sheet")
                .font(.system(size: 18, weight: .bold))
              Text("Sheets present focused secondary workflows over the active window.")
              Button("Close Sheet") { showSheet = false }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(width: 360)
          }
        }
        .padding(.leading, 260)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(SheetNearBottomFixture()))
    renderer.resize(to: Size(width: 1080, height: 740))
    renderer.mount()

    let titleID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Modal Sheet" }?.key
    )
    let closeID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Close Sheet" }?.key
    )
    let titleFrame = try XCTUnwrap(absoluteFrame(of: titleID, in: backend))
    let closeFrame = try XCTUnwrap(absoluteFrame(of: closeID, in: backend))

    // Both title and Close Sheet button must sit centered within the 1080x740 viewport (not shifted +420pt off bottom).
    XCTAssertGreaterThan(titleFrame.minX, 340)
    XCTAssertLessThan(titleFrame.maxX, 740)
    XCTAssertGreaterThan(titleFrame.minY, 200)
    XCTAssertLessThan(closeFrame.maxY, 540, "Close Sheet button must remain well inside the 740pt viewport")
  }

  @MainActor
  func testNavigationSplitViewPushPopPreservesDetailTabViewState() async throws {
    StateRegistry.shared.reset()

    struct DetailWithTabAndStack: View {
      @State var selectedTab = 0
      var body: some View {
        VStack(alignment: .leading, spacing: 16) {
          TabView(selection: $selectedTab) {
            Text("Overview Body").tabItem { Text("Overview") }.tag(0)
            Text("Search Body").tabItem { Text("Search") }.tag(1)
          }
          .frame(height: 160)

          NavigationStack {
            NavigationLink("Open Inspector Detail →") {
              Text("Pushed Destination")
                .navigationTitle("Inspector Detail")
            }
          }
          .frame(height: 120)
        }
        .padding(16)
      }
    }

    struct SplitHostFixture: View {
      @State var sel: String? = "nav"
      @State var darkMode = false
      var body: some View {
        NavigationSplitView {
          List(selection: $sel) {
            Text("Nav").tag("nav")
            Text("Other").tag("other")
          }
        } detail: {
          VStack(alignment: .leading, spacing: 0) {
            HStack {
              Text("Header")
              Spacer()
              Toggle("Dark", isOn: $darkMode).toggleStyle(.switch).fixedSize()
            }
            Divider()
            ScrollView(.vertical) {
              if sel == "nav" {
                DetailWithTabAndStack()
              } else {
                Text("Other Page")
              }
            }
          }
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(SplitHostFixture()))
    renderer.resize(to: Size(width: 900, height: 600))
    renderer.mount()

    func findButtonContaining(_ label: String) -> NativeNodeID? {
      func contains(_ id: NativeNodeID) -> Bool {
        if backend.liveNodes[id]?.props.text == label { return true }
        return (backend.childrenByParent[id] ?? []).contains { contains($0) }
      }
      return backend.liveNodes.first { $0.value.kind == .button && contains($0.key) }?.key
    }

    // Switch TabView to "Search" (tab 1).
    let searchTabBtn = try XCTUnwrap(findButtonContaining("Search"))
    backend.simulateTap(searchTabBtn)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Search Body" })

    // Push NavigationLink destination, then pop Back.
    let pushBtn = try XCTUnwrap(findButtonContaining("Open Inspector Detail →"))
    backend.simulateTap(pushBtn)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Pushed Destination" })

    let backBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back" }?.key
    )
    // Hover Back button first to trigger a partial memoized re-render pass while pushed
    // (this previously dropped TabView's @State because retainSubtree didn't register with EvaluationGraph).
    let backFrame = try XCTUnwrap(absoluteFrame(of: backBtn, in: backend))
    renderer.dispatchPointer(
      PointerEvent(
        kind: .move,
        location: Point(x: backFrame.minX + backFrame.width * 0.5, y: backFrame.minY + backFrame.height * 0.5),
        timestamp: 2.0
      )
    )
    backend.simulateTap(backBtn)

    // TabView must still be on "Search Body" (tab 1), NOT reset to "Overview Body" (tab 0).
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.props.text == "Search Body" },
      "Popping back from pushed NavigationSplitView detail must preserve TabView @State selection"
    )
    XCTAssertFalse(backend.liveNodes.values.contains { $0.props.text == "Overview Body" })
  }

  @MainActor
  func testCheckboxLabelTapTogglesBindingAndResizableSFSymbolScalesToFrame() async throws {
    StateRegistry.shared.reset()

    struct CheckboxAndSymbolFixture: View {
      @State var password = "secret-passphrase"
      @State var reveal = false
      var body: some View {
        ScrollView(.vertical) {
          VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
              HStack(spacing: 12) {
                if reveal {
                  TextField("Password", text: $password)
                    .frame(maxWidth: 280)
                } else {
                  SecureField("Password", text: $password)
                    .frame(maxWidth: 280)
                }
                Toggle("Reveal", isOn: $reveal)
                  .toggleStyle(.checkbox)
                Text("\(password.count) chars")
              }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
              RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.gray.opacity(0.22), lineWidth: 1)
            }

            Text(reveal ? "REVEALED" : "HIDDEN")
            Image(systemName: "macwindow")
              .resizable()
              .aspectRatio(contentMode: .fit)
              .frame(width: 48, height: 48)
          }
          .padding(24)
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(CheckboxAndSymbolFixture()))
    renderer.resize(to: Size(width: 740, height: 500))
    renderer.mount()

    XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "HIDDEN" })

    // Clicking the sibling "Reveal" label via raw pointer must toggle the checkbox state.
    let revealLabelID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Reveal" }?.key
    )
    let revealFrame = try XCTUnwrap(absoluteFrame(of: revealLabelID, in: backend))
    let tapPt = Point(
      x: revealFrame.minX + revealFrame.width * 0.5,
      y: revealFrame.minY + revealFrame.height * 0.5
    )
    renderer.dispatchPointer(PointerEvent(kind: .down, location: tapPt, timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: tapPt, timestamp: 1.05))
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.props.text == "REVEALED" },
      "Tapping the checkbox sibling label must toggle the checkbox binding"
    )

    // Resizable SF Symbol inside 48x48 frame must scale its vector path to 48x48.
    let symbolID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .path }?.key)
    let symbolFrame = try XCTUnwrap(absoluteFrame(of: symbolID, in: backend))
    XCTAssertEqual(symbolFrame.width, 48, accuracy: 0.5)
    XCTAssertEqual(symbolFrame.height, 48, accuracy: 0.5)
  }

  @MainActor
  func testScrollViewWithZeroAreaAuxiliaryOverlaysPreservesPrimaryVirtualListViewportAndHeterogeneousHeight()
    async throws
  {
    StateRegistry.shared.reset()

    // 1. Large virtualList (> 24 items, e.g. LauncherList / EmojiGridView) wrapped with zero-area
    // background/overlay helpers (hideNativeScrollers + scrollOriginAnchor) must fill ScrollView viewport.
    struct LargeListWithZeroHelpers: View {
      let adapter: DummyHostedAdapter
      var body: some View {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(0..<60, id: \.self) { idx in
                Text("Item \(idx)")
                  .frame(height: 40)
              }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .background(HostedLeaf(adapter: adapter).frame(width: 0, height: 0))
            .overlay(alignment: .top) {
              Color.clear.frame(height: 0).id("scroll-origin-anchor")
            }
          }
          .overlay(alignment: .bottomTrailing) {
            Button("Top") {
              proxy.scrollTo("scroll-origin-anchor", anchor: .top)
            }
          }
        }
        .environment(\.usesNativeVirtualization, true)
      }
    }

    let backend1 = FakeNativeBackend()
    let renderer1 = NativeRenderer(
      backend: backend1,
      root: AnyView(LargeListWithZeroHelpers(adapter: DummyHostedAdapter("hider")))
    )
    renderer1.resize(to: Size(width: 400, height: 500))
    renderer1.mount()

    let largeListID = try XCTUnwrap(
      backend1.liveNodes.first { $0.value.kind == .virtualList }?.key
    )
    let largeListFrame = try XCTUnwrap(absoluteFrame(of: largeListID, in: backend1))
    XCTAssertEqual(largeListFrame.minX, 12, accuracy: 0.5)
    XCTAssertEqual(largeListFrame.minY, 4, accuracy: 0.5)
    XCTAssertEqual(largeListFrame.width, 376, accuracy: 0.5)
    XCTAssertEqual(
      largeListFrame.height,
      484,
      accuracy: 0.5,
      "Large virtualList inside ScrollView with zero-area auxiliary overlays must fill viewport instead of collapsing to 0"
    )

    // 2. Small heterogeneous virtualList (24pt header + 44pt item, e.g. ClipboardView) both fills
    // ScrollView viewport when primary AND measures exact summed height (68pt, not 2*24=48pt) when unbounded.
    struct HeterogeneousUnboundedList: View {
      var body: some View {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            Text("Banner").frame(height: 30)
            LazyVStack(spacing: 0) {
              ForEach(0..<2, id: \.self) { idx in
                Text(idx == 0 ? "Header" : "Clipboard Entry")
                  .frame(height: idx == 0 ? 24 : 44)
              }
            }
          }
        }
        .environment(\.usesNativeVirtualization, true)
      }
    }

    let backend2 = FakeNativeBackend()
    let renderer2 = NativeRenderer(backend: backend2, root: AnyView(HeterogeneousUnboundedList()))
    renderer2.resize(to: Size(width: 320, height: 500))
    renderer2.mount()

    let smallListID = try XCTUnwrap(
      backend2.liveNodes.first { $0.value.kind == .virtualList }?.key
    )
    let smallListFrame = try XCTUnwrap(absoluteFrame(of: smallListID, in: backend2))
    XCTAssertEqual(
      smallListFrame.height,
      68,
      accuracy: 0.5,
      "Heterogeneous <=24 virtualList must sum actual item heights (24+44=68) instead of multiplying row 0 (2*24=48)"
    )
  }
}
