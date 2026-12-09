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
}
