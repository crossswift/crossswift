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
      private static var richText: AttributedString {
        var result = AttributedString("Visit ")
        var linkPart = AttributedString("Docs")
        linkPart.link = URL(string: "https://example.com/docs")
        result.append(linkPart)
        result.append(AttributedString(" today"))
        return result
      }
      var body: some View {
        VStack(alignment: .leading, spacing: 10) {
          TextField("Query", text: $text)
            .onSubmit(onSubmit)
            .frame(width: 220, height: 28)
          Text(Self.richText)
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
  func testScrollViewWithZeroAreaAuxiliaryOverlaysPreservesPrimaryVirtualListViewportAndHeterogeneousHeight() async throws {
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

  @MainActor
  func testDazzUIFragmentOffsetAndRotationPreserved() async throws {
    StateRegistry.shared.reset()

    // Reproduces DazzUI.Slider thumb (`.tokenShadow` returns a `@ViewBuilder` switch `.fragment`,
    // then `.offset(x:)` is applied) and DazzUI.Icon chevron (`@ViewBuilder` `.fragment` +
    // `.rotationEffect(.degrees(90))` + `.onTapGesture`).
    struct FragmentShadowModifier: ViewModifier {
      let enabled: Bool
      @ViewBuilder func body(content: Content) -> some View {
        if enabled {
          content.shadow(color: Color.black.opacity(0.2), radius: 2, x: 0, y: 1)
        } else {
          content
        }
      }
    }
    struct FragmentIcon: View {
      let explicitSize: CGFloat?
      @ViewBuilder var body: some View {
        if let s = explicitSize {
          Text(">").frame(width: s, height: s)
        } else {
          Text(">")
        }
      }
    }

    var twistyTaps = 0
    let root = VStack(alignment: .leading, spacing: 8) {
      ZStack(alignment: .leading) {
        Color.gray.frame(width: 320, height: 4)
        Circle()
          .fill(Color.white)
          .frame(width: 16, height: 16)
          .modifier(FragmentShadowModifier(enabled: true))
          .offset(x: 120, y: 0)
      }
      .frame(width: 320, height: 20)

      FragmentIcon(explicitSize: 12)
        .rotationEffect(.degrees(90))
        .onTapGesture { twistyTaps += 1 }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(root))
    renderer.resize(to: Size(width: 400, height: 200))
    renderer.mount()

    let thumbEntry = try XCTUnwrap(
      backend.liveNodes.first { id, node in
        node.kind == .shape
          && abs((backend.nodeFrames[id]?.width ?? 0) - 16) < 0.5
          && abs((backend.nodeFrames[id]?.height ?? 0) - 16) < 0.5
      }
    )
    let thumbAbs = try XCTUnwrap(absoluteFrame(of: thumbEntry.key, in: backend))
    XCTAssertEqual(
      thumbAbs.minX,
      120,
      accuracy: 0.5,
      "Slider thumb .offset(x: 120) applied to a single-child .fragment must survive normalize()"
    )

    let chevronEntry = try XCTUnwrap(
      backend.liveNodes.first { _, node in node.kind == .text && node.props.text == ">" }
    )
    let rotatedNode = backend.liveNodes.values.first { abs($0.props.rotationDegrees - 90) < 0.1 }
    XCTAssertNotNil(
      rotatedNode,
      ".rotationEffect(.degrees(90)) applied to a single-child .fragment must survive normalize()"
    )

    let chevronAbs = try XCTUnwrap(absoluteFrame(of: chevronEntry.key, in: backend))
    let center = Point(x: chevronAbs.minX + chevronAbs.width * 0.5, y: chevronAbs.minY + chevronAbs.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 1.05))
    XCTAssertEqual(twistyTaps, 1, ".onTapGesture applied to a single-child .fragment must survive normalize()")
  }

  @MainActor
  func testDazzUIHoverSweepExitOcclusionPruneAndTooltipZIndex() async throws {
    StateRegistry.shared.reset()

    struct HoverAndTooltipHarness: View {
      @State var hoveredA = false
      @State var hoveredB = false
      @State var showModal = false
      @State var showB = true
      var body: some View {
        ZStack(alignment: .topLeading) {
          HStack(spacing: 10) {
            Text(hoveredA ? "A-HOT" : "A")
              .frame(width: 80, height: 32)
              .background(Color.blue)
              .onHover { hoveredA = $0 }
              .overlay {
                if hoveredA {
                  Text("TIP-A")
                    .frame(width: 60, height: 20)
                    .allowsHitTesting(false)
                }
              }
              .zIndex(hoveredA ? 1 : 0)

            if showB {
              Text(hoveredB ? "B-HOT" : "B")
                .frame(width: 80, height: 32)
                .background(Color.green)
                .onHover { hoveredB = $0 }
            }
          }

          if showModal {
            Color.black.opacity(0.5)
              .frame(width: 240, height: 100)
          }
        }
        .frame(width: 240, height: 100, alignment: .topLeading)
      }
    }

    var toggleModal: (() -> Void)?
    var hideB: (() -> Void)?
    struct HarnessWrapper: View {
      @State var showModal = false
      @State var showB = true
      @State var hoveredA = false
      @State var hoveredB = false
      let wire: (@escaping () -> Void, @escaping () -> Void) -> Void
      var body: some View {
        let _ = wire({ showModal.toggle() }, { showB = false })
        ZStack(alignment: .topLeading) {
          HStack(spacing: 10) {
            Text(hoveredA ? "A-HOT" : "A")
              .frame(width: 80, height: 32)
              .background(Color.blue)
              .onHover { hoveredA = $0 }
              .overlay {
                if hoveredA {
                  Text("TIP-A")
                    .frame(width: 60, height: 20)
                    .allowsHitTesting(false)
                }
              }
              .zIndex(hoveredA ? 1 : 0)

            if showB {
              Text(hoveredB ? "B-HOT" : "B")
                .frame(width: 80, height: 32)
                .background(Color.green)
                .onHover { hoveredB = $0 }
            }
          }

          if showModal {
            Color.black.opacity(0.5)
              .frame(width: 240, height: 100)
          }
        }
        .frame(width: 240, height: 100, alignment: .topLeading)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(HarnessWrapper(wire: { toggleModal = $0; hideB = $1 }))
    )
    renderer.resize(to: Size(width: 240, height: 100))
    renderer.mount()

    // 1. Pointer `.move` enters A (no prior `.hover` event needed — desktop sends `.move`).
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 16), timestamp: 1.0))
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "A-HOT" })
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "TIP-A" })

    // Verify zIndex sorting in HStack placed A (zIndex 1) AFTER B (zIndex 0) in paint order.
    let tipID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "TIP-A" }?.key)
    let bID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "B" }?.key)
    let rootID = try XCTUnwrap(backend.rootID)
    var paintOrder: [NativeNodeID] = []
    func walk(_ id: NativeNodeID) {
      paintOrder.append(id)
      for child in backend.childrenByParent[id] ?? [] { walk(child) }
    }
    walk(rootID)
    let tipPos = try XCTUnwrap(paintOrder.firstIndex(of: tipID))
    let bPos = try XCTUnwrap(paintOrder.firstIndex(of: bID))
    XCTAssertGreaterThan(tipPos, bPos, "zIndex(1) child in HStack must paint after zIndex(0) sibling")

    // 2. Sweep `.move` directly onto B -> A leaves hover, B enters hover.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 130, y: 16), timestamp: 1.1))
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "A" })
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "B-HOT" })

    // 3. `.hoverExit` clears sticky hover cleanly regardless of coordinate.
    renderer.dispatchPointer(PointerEvent(kind: .hoverExit, location: Point(x: 130, y: 16), timestamp: 1.2))
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "B" })
    XCTAssertTrue(renderer.pointerArbiter.hoveredNativeNodeIDs.isEmpty)

    // 4. Opaque modal scrim blocks hover from leaking to A underneath.
    toggleModal?()
    renderer.renderIfNeeded()
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 16), timestamp: 1.3))
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "A" })

    // 5. Unmounting a hovered node immediately prunes it from hoveredNativeNodeIDs.
    toggleModal?()
    renderer.renderIfNeeded()
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 130, y: 16), timestamp: 1.4))
    XCTAssertFalse(renderer.pointerArbiter.hoveredNativeNodeIDs.isEmpty)
    hideB?()
    renderer.renderIfNeeded()
    XCTAssertTrue(renderer.pointerArbiter.hoveredNativeNodeIDs.isEmpty)
  }

  @MainActor
  func testDazzUILazyVGridSingleItemRowAlignsLeading() async throws {
    StateRegistry.shared.reset()
    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    let root = LazyVGrid(columns: columns, spacing: 8) {
      Text("Spotify")
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
    }
    .frame(width: 304)

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(root))
    renderer.resize(to: Size(width: 304, height: 100))
    renderer.mount()

    let tileID = try XCTUnwrap(
      backend.liveNodes.first { _, node in node.kind == .text && node.props.text == "Spotify" }?.key
    )
    let tileAbs = try XCTUnwrap(absoluteFrame(of: tileID, in: backend))
    XCTAssertEqual(
      tileAbs.minX,
      0,
      accuracy: 1.0,
      "Single-item row in 3-column LazyVGrid must sit in column 0 (leading), not centered in column 2"
    )
  }

  @MainActor
  func testDazzUIMultipleSmallVirtualListsPreserveIntrinsicHeights() async throws {
    StateRegistry.shared.reset()

    // Reproduces DazzUI Tree story page: multiple Card stages inside ScrollView { VStack },
    // each containing a small LazyVStack (8 rows = 224pt, 4 rows = 112pt) followed by prose.
    struct TreeStagePage: View {
      var body: some View {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
              VStack(alignment: .leading, spacing: 0) {
                LazyVStack(alignment: .leading, spacing: 0) {
                  ForEach(0..<8, id: \.self) { idx in
                    Text("Row-\(idx)")
                      .frame(maxWidth: .infinity, alignment: .leading)
                      .frame(height: 28)
                  }
                }
                .frame(width: 320, alignment: .leading)
                .frame(maxWidth: .infinity, minHeight: 160)
              }
              .padding(16)
              Text("ProseBelowTree")
                .frame(height: 18)
            }

            VStack(alignment: .leading, spacing: 8) {
              VStack(alignment: .leading, spacing: 0) {
                LazyVStack(alignment: .leading, spacing: 0) {
                  ForEach(0..<4, id: \.self) { idx in
                    Text("Short-\(idx)")
                      .frame(maxWidth: .infinity, alignment: .leading)
                      .frame(height: 28)
                  }
                }
                .frame(width: 320, alignment: .leading)
                .frame(maxWidth: .infinity, minHeight: 160)
              }
              .padding(16)
              Text("ProseBelowShort")
                .frame(height: 18)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.usesNativeVirtualization, true)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(TreeStagePage()))
    renderer.resize(to: Size(width: 700, height: 800))
    renderer.mount()

    let vlists = backend.liveNodes
      .filter { $0.value.kind == .virtualList }
      .compactMap { id, _ in absoluteFrame(of: id, in: backend) }
      .sorted { $0.minY < $1.minY }
    XCTAssertEqual(vlists.count, 2)
    XCTAssertEqual(vlists[0].height, 224, accuracy: 0.5, "8x28pt Tree must reserve full 224pt")
    XCTAssertEqual(vlists[1].height, 112, accuracy: 0.5, "4x28pt Tree must reserve 112pt")

    let proseID = try XCTUnwrap(
      backend.liveNodes.first { _, node in node.props.text == "ProseBelowTree" }?.key
    )
    let proseFrame = try XCTUnwrap(absoluteFrame(of: proseID, in: backend))
    XCTAssertGreaterThanOrEqual(
      proseFrame.minY,
      vlists[0].maxY + 16,
      "Prose below Tree card must never collide with the bottom of the 224pt Tree"
    )
  }

  @MainActor
  func testDazzUIMenuSheetPopoverInitialScrollGeometryShrinksToContentHeight() async throws {
    StateRegistry.shared.reset()

    struct MenuScrollEdge: Equatable {
      var contentHeight: CGFloat? = nil
    }

    struct MenuPopoverHarness: View {
      @State var open = true
      @State var scrollEdge = MenuScrollEdge()
      var body: some View {
        Text("Trigger")
          .frame(width: 80, height: 28)
          .popover(isPresented: $open, arrowEdge: .top) {
            ScrollView(.vertical, showsIndicators: false) {
              VStack(spacing: 0) {
                Text("Item 1").frame(height: 28)
                Text("Item 2").frame(height: 28)
                Text("Item 3").frame(height: 28)
              }
              .padding(4)
              .frame(minWidth: 160, alignment: .leading)
            }
            .onScrollGeometryChange(for: MenuScrollEdge.self) { geo in
              MenuScrollEdge(contentHeight: geo.contentSize.height > 0 ? geo.contentSize.height : nil)
            } action: { _, next in
              scrollEdge = next
            }
            .frame(
              minWidth: 160,
              idealHeight: scrollEdge.contentHeight.map { min($0, 320) } ?? 320,
              maxHeight: scrollEdge.contentHeight.map { min($0, 320) } ?? 320,
              alignment: .leading
            )
            .fixedSize()
            .presentationBackground(.clear)
          }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(MenuPopoverHarness()))
    renderer.resize(to: Size(width: 600, height: 500))
    renderer.mount()

    let overlayID = try XCTUnwrap(backend.overlayRootIDs.first)
    let overlayFrame = try XCTUnwrap(backend.nodeFrames[overlayID])
    // 3 rows x 28pt + 8pt vertical padding = 92pt (NOT stuck at 320pt maxHeight!).
    XCTAssertEqual(
      overlayFrame.height,
      92,
      accuracy: 2.0,
      "MenuSheet popup must shrink from 320pt maxHeight to exact 92pt content height on initial mount"
    )
  }

  @MainActor
  func testDazzUIOverlayHostDialogAndSceneStatePublishedClicks() async throws {
    StateRegistry.shared.reset()

    @MainActor final class TestOverlayStack: CrossSwiftUIRuntime.ObservableObject {
      struct Layer: Identifiable {
        let id: UUID
        let content: AnyView
      }
      @CrossSwiftUIRuntime.Published var layers: [Layer] = []
      func show(_ id: UUID, _ content: AnyView) {
        layers = [Layer(id: id, content: content)]
      }
    }
    @MainActor final class TestOverlayHolder: CrossSwiftUIRuntime.ObservableObject {
      let stack = TestOverlayStack()
    }
    @MainActor final class TestSceneState: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var selected: String = "list"
    }

    struct OverlayLayersView: View {
      @ObservedObject var stack: TestOverlayStack
      var body: some View {
        if !stack.layers.isEmpty {
          ZStack {
            ForEach(stack.layers) { $0.content }
          }
        }
      }
    }

    struct DialogAndSegmentHarness: View {
      @StateObject var holder = TestOverlayHolder()
      @StateObject var scene = TestSceneState()
      @State var dialogOpen = false
      let dialogID = UUID()

      var body: some View {
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            Button(action: { dialogOpen = true }) { EmptyView() }
              .buttonStyle(PlainLabelButtonStyle(title: "Rename..."))
              .onChange(of: dialogOpen) { shown in
                if shown {
                  holder.stack.show(dialogID, AnyView(Text("Rename project").frame(width: 200, height: 40)))
                }
              }

            HStack(spacing: 4) {
              Button(action: { scene.selected = "board" }) { EmptyView() }
                .buttonStyle(PlainLabelButtonStyle(title: scene.selected == "board" ? "Board-ON" : "Board"))
            }
          }
          .padding(16)
        }
        .overlay {
          OverlayLayersView(stack: holder.stack)
        }
      }
    }

    struct PlainLabelButtonStyle: ButtonStyle {
      let title: String
      func makeBody(configuration: Configuration) -> some View {
        Text(title).frame(width: 100, height: 32)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(DialogAndSegmentHarness()))
    renderer.resize(to: Size(width: 500, height: 400))
    renderer.mount()

    // Click "Board" -> mutates @Published scene.selected -> re-renders to "Board-ON".
    let boardID = try XCTUnwrap(
      backend.liveNodes.first { _, node in node.props.text == "Board" }?.key
    )
    let boardAbs = try XCTUnwrap(absoluteFrame(of: boardID, in: backend))
    let boardCenter = Point(x: boardAbs.minX + boardAbs.width * 0.5, y: boardAbs.minY + boardAbs.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: boardCenter, timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: boardCenter, timestamp: 1.05))
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.props.text == "Board-ON" },
      "Clicking @Published ObservableObject control inside ScrollView must re-render immediately"
    )

    // Click "Rename..." -> @State -> onChange -> @Published OverlayStack -> dialog appears.
    let renameID = try XCTUnwrap(
      backend.liveNodes.first { _, node in node.props.text == "Rename..." }?.key
    )
    let renameAbs = try XCTUnwrap(absoluteFrame(of: renameID, in: backend))
    let renameCenter = Point(x: renameAbs.minX + renameAbs.width * 0.5, y: renameAbs.minY + renameAbs.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: renameCenter, timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: renameCenter, timestamp: 2.05))
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.props.text == "Rename project" },
      "Clicking Dialog trigger -> onChange -> @Published OverlayStack must mount dialog layer"
    )
  }

  @MainActor
  func testDazzUISplitterDragZeroMinimumDistanceAllowsDoubleTapReset() async throws {
    StateRegistry.shared.reset()
    var dragEndedCount = 0
    var doubleTapCount = 0

    let root = Color.gray
      .frame(width: 12, height: 100)
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { _ in }
          .onEnded { _ in dragEndedCount += 1 }
      )
      .onTapGesture(count: 2) {
        doubleTapCount += 1
      }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(root))
    renderer.resize(to: Size(width: 100, height: 100))
    renderer.mount()

    let handleID = try XCTUnwrap(
      backend.liveNodes.first { _, node in node.props.hasDragAction && node.props.hasDoubleTapAction }?.key
    )
    let handleAbs = try XCTUnwrap(absoluteFrame(of: handleID, in: backend))
    let pt = Point(x: handleAbs.minX + handleAbs.width * 0.5, y: handleAbs.minY + handleAbs.height * 0.5)

    // Two stationary clicks within double-tap window trigger onTapGesture(count: 2).
    renderer.dispatchPointer(PointerEvent(kind: .down, location: pt, timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: pt, timestamp: 1.03))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: pt, timestamp: 1.15))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: pt, timestamp: 1.18))
    XCTAssertEqual(dragEndedCount, 2)
    XCTAssertEqual(doubleTapCount, 1, "Zero-movement double-click on DragGesture(minimumDistance: 0) must fire double-tap")

    // A real drag (> doubleTapMaxDistance) followed by a click does NOT trigger double-tap.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: pt, timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: pt.x + 25, y: pt.y), timestamp: 2.05))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: pt, timestamp: 2.08))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: pt, timestamp: 2.15))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: pt, timestamp: 2.18))
    XCTAssertEqual(doubleTapCount, 1, "Moved drag must reset double-tap tracking")
  }

  @MainActor
  func testDazzUIExactDialogSegmentTreeAndTooltipRepro() async throws {
    StateRegistry.shared.reset()

    // Exact reproduction of DazzUI's Pressable + OptionalHelpModifier + SpecimenFrame
    struct ReproOptionalHelp: ViewModifier {
      let help: String?
      func body(content: Content) -> some View {
        if let help, !help.isEmpty { content.help(help) } else { content }
      }
    }
    struct ReproSpecimen: ViewModifier {
      let collecting = false
      func body(content: Content) -> some View {
        if collecting { content.background(Color.clear) } else { content }
      }
    }
    struct ReproPressableStyle<C: View>: ButtonStyle {
      let hovered: Bool
      let content: (Bool, Bool) -> C
      @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        content(hovered, configuration.isPressed).contentShape(Rectangle())
      }
    }
    struct ReproPressable<C: View>: View {
      let action: (() -> Void)?
      @ViewBuilder let content: (Bool, Bool) -> C
      @State var hovered = false
      var body: some View {
        Button(action: { action?() }) { EmptyView() }
          .buttonStyle(ReproPressableStyle(hovered: hovered, content: content))
          .disabled(action == nil)
          .onHover { inside in
            if hovered != inside { hovered = inside }
          }
          .modifier(ReproOptionalHelp(help: nil))
      }
    }

    // Exact reproduction of SceneState + SceneView + NodeView + OverlayHost + Presenting
    @MainActor final class ReproSceneState: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var slots: [String: String] = ["seg": "list", "tree": "a"]
      func write(_ k: String, _ v: String) { slots[k] = v }
    }
    struct ReproOverlayLayers: View {
      @ObservedObject var stack: ReproOverlayStack
      var body: some View {
        if !stack.layers.isEmpty {
          ZStack { ForEach(stack.layers) { $0.content } }
        }
      }
    }
    struct ReproOverlayHost: ViewModifier {
      @StateObject var holder = ReproOverlayHolder()
      func body(content: Content) -> some View {
        content
          .environment(\.reproOverlayStack, holder.stack)
          .overlay { ReproOverlayLayers(stack: holder.stack) }
      }
    }
    struct ReproPresenting: ViewModifier {
      @Binding var isPresented: Bool
      @Environment(\.reproOverlayStack) var stack
      @State var id = UUID()
      func body(content: Content) -> some View {
        content
          .onAppear { if isPresented { stack?.show(id, AnyView(Text("DIALOG-OPEN").frame(width: 200, height: 60).transition(.opacity.animation(.easeOut(duration: 0.16))))) } }
          .onChange(of: isPresented) { shown in
            if shown {
              stack?.show(id, AnyView(Text("DIALOG-OPEN").frame(width: 200, height: 60).transition(.opacity.animation(.easeOut(duration: 0.16)))))
            }
          }
      }
    }
    struct ReproTriggerButton: View {
      let title: String
      @Environment(\.reproTriggerPress) var press
      var body: some View {
        ReproPressable(action: { press?() }) { hovered, _ in
          Text(hovered ? "\(title)-H" : title).frame(width: 100, height: 30).background(Color.gray)
        }
        .modifier(ReproSpecimen())
      }
    }
    struct ReproDialogNode: View {
      @State var open = false
      var body: some View {
        ReproTriggerButton(title: "Rename")
          .environment(\.reproTriggerPress, { open = true })
          .modifier(ReproPresenting(isPresented: $open))
          .modifier(ReproSpecimen())
      }
    }
    struct ReproSegmentNode: View {
      @EnvironmentObject var scene: ReproSceneState
      @FocusState var focused: Bool
      var body: some View {
        let cur = scene.slots["seg"] ?? "list"
        HStack(spacing: 4) {
          ForEach(["list", "board"], id: \.self) { val in
            ReproPressable(action: { scene.write("seg", val) }) { _, _ in
              Text(cur == val ? "\(val)-SEL" : val).frame(width: 80, height: 28).background(Color.gray)
            }
            .accessibilityLabel(val)
            .focused($focused)
          }
        }
        .modifier(ReproSpecimen())
      }
    }
    struct ReproTooltipLayout: Layout {
      func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: .zero)
      }
      func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
          let sz = subview.sizeThatFits(.unspecified)
          subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY - 4 - sz.height), anchor: .topLeading, proposal: ProposedViewSize(sz))
        }
      }
    }
    struct ReproTooltip: View {
      let log: (String) -> Void
      @State var hovered = false
      @State var open = false
      var body: some View {
        let _ = log("body hovered=\(hovered) open=\(open)")
        ForEach([0], id: \.self) { _ in
          ReproPressable(action: {}) { h, _ in
            Text(h ? "Top-H" : "Top").frame(width: 80, height: 28).background(Color.gray)
          }
          .modifier(ReproSpecimen())
        }
        .onHover { inside in
          log("tooltip.onHover(\(inside))")
          if hovered != inside { hovered = inside }
        }
        .overlay {
          ReproTooltipLayout {
            if open {
              Text("TOOLTIP-BUBBLE").frame(width: 100, height: 24).background(Color.white).allowsHitTesting(false)
            }
          }
        }
        .zIndex(open ? 1 : 0)
        .onChange(of: hovered) { present in
          log("tooltip.onChange(\(present))")
          if present { open = true } else { open = false }
        }
      }
    }
    struct ReproSceneView: View {
      let log: (String) -> Void
      @StateObject var state = ReproSceneState()
      var body: some View {
        VStack(alignment: .leading, spacing: 16) {
          ReproDialogNode()
          ReproSegmentNode()
          ReproTooltip(log: log)
        }
        .padding(40)
        .environmentObject(state)
      }
    }
    struct ReproApp: View {
      let log: (String) -> Void
      var body: some View {
        ScrollView {
          ReproSceneView(log: log)
        }
        .modifier(ReproOverlayHost())
      }
    }

    var trace: [String] = []
    let backend = FakeNativeBackend()
    var now: TimeInterval = 100.0
    let renderer = NativeRenderer(backend: backend, root: AnyView(ReproApp(log: { trace.append($0) })))
    renderer.clock = { now }
    renderer.resize(to: Size(width: 600, height: 500))
    renderer.mount()

    // 1. SegmentedControl "board" click
    let boardID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "board" }?.key)
    let boardRect = try XCTUnwrap(absoluteFrame(of: boardID, in: backend))
    let boardPt = Point(x: boardRect.minX + boardRect.width / 2, y: boardRect.minY + boardRect.height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .move, location: boardPt, timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: boardPt, timestamp: 1.01))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: boardPt, timestamp: 1.05))
    XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "board-SEL" }, "Segment board click must select board")

    // 2. Dialog "Rename" click (check opacity on initial frame AND after animation step!)
    let renameID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Rename" }?.key)
    let renameRect = try XCTUnwrap(absoluteFrame(of: renameID, in: backend))
    let renamePt = Point(x: renameRect.minX + renameRect.width / 2, y: renameRect.minY + renameRect.height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .move, location: renamePt, timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: renamePt, timestamp: 2.01))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: renamePt, timestamp: 2.05))
    let dialogNodeFrame0 = backend.liveNodes.values.first { $0.props.text == "DIALOG-OPEN" }
    XCTAssertNotNil(dialogNodeFrame0, "Dialog must mount on click")
    now = 100.25
    _ = renderer.stepAnimations()
    let dialogNodeSettled = backend.liveNodes.values.first { $0.props.text == "DIALOG-OPEN" }
    XCTAssertEqual(dialogNodeSettled?.props.opacity ?? -1, 1.0, accuracy: 0.05, "Dialog opacity must settle to 1.0")

    // 3. Tooltip hover on "Top" (ForEach(n.kids) + Pressable + Tooltip.onHover + onChange + TooltipLayout)
    let topID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Top" }?.key)
    let topRect = try XCTUnwrap(absoluteFrame(of: topID, in: backend))
    let topPt = Point(x: topRect.minX + topRect.width / 2, y: topRect.minY + topRect.height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .move, location: topPt, timestamp: 3.0))
    XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Top-H" }, "Tooltip button must darken on hover")
    let liveTexts = backend.liveNodes.map { "\($0.key):\($0.value.kind):'\($0.value.props.text)'@\(String(describing: renderer.frame(for: $0.key)))" }
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.props.text.replacingOccurrences(of: "\n", with: "") == "TOOLTIP-BUBBLE" },
      "Tooltip bubble must appear on hover; trace=\(trace); live=\(liveTexts)"
    )
  }

  @MainActor
  func testDazzUIExactTooltipTransitionDialogPortalAndTreeVirtualListRepro() async throws {
    StateRegistry.shared.reset()

    // 1. Exact DazzUI Pressable + ButtonStyle + OptionalHelp
    struct DazzOptionalHelp: ViewModifier {
      let help: String?
      func body(content: Content) -> some View {
        if let help, !help.isEmpty { content.help(help) } else { content }
      }
    }
    struct DazzPressableStyle<C: View>: ButtonStyle {
      let hovered: Bool
      let enabled: Bool
      let content: (Bool, Bool) -> C
      @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        content(hovered, configuration.isPressed).contentShape(Rectangle())
      }
    }
    struct DazzPressable<C: View>: View {
      let action: (() -> Void)?
      let enabled: Bool
      let content: (Bool, Bool) -> C
      @State var hovered = false
      var body: some View {
        let interactive = enabled && action != nil
        Button(action: { action?() }) { EmptyView() }
          .buttonStyle(DazzPressableStyle(hovered: hovered && interactive, enabled: enabled, content: content))
          .disabled(!interactive)
          .onHover { inside in
            let next = inside && interactive
            if hovered != next { hovered = next }
          }
          .modifier(DazzOptionalHelp(help: nil))
      }
    }

    // 2. Exact DazzUI OverlayHost + OverlayLayers + PortalLayerView + OverlayVisibility + DialogLayer + Presenting
    @MainActor final class ExactVisibility: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var visible = false
    }
    @MainActor final class ExactPortalBox: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var tick: UInt64 = 0
      var render: (() -> AnyView)?
    }
    struct ExactPortalLayerView: View {
      @ObservedObject var box: ExactPortalBox
      var body: some View {
        let _ = box.tick
        box.render?()
      }
    }
    struct ExactDialogLayer<Panel: View>: View {
      @ObservedObject var visibility: ExactVisibility
      let close: () -> Void
      let content: () -> Panel
      var body: some View {
        ZStack {
          Color.black.opacity(0.4)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { close() }
            .opacity(visibility.visible ? 1 : 0)
            .transition(.opacity.animation(.easeOut(duration: 0.16)))
            .animation(.easeOut(duration: 0.16), value: visibility.visible)
          content()
            .padding(24)
            .opacity(visibility.visible ? 1 : 0)
            .scaleEffect(visibility.visible ? 1 : 0.96)
            .transition(.opacity.combined(with: .scale(scale: 0.96)).animation(.easeOut(duration: 0.16)))
            .animation(.easeOut(duration: 0.16), value: visibility.visible)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(visibility.visible)
      }
    }
    struct ExactOverlayLayers: View {
      @ObservedObject var stack: ReproOverlayStack
      var body: some View {
        if !stack.layers.isEmpty {
          ZStack { ForEach(stack.layers) { $0.content } }
        }
      }
    }
    struct ExactOverlayHost: ViewModifier {
      @StateObject var holder = ReproOverlayHolder()
      func body(content: Content) -> some View {
        content
          .environment(\.reproOverlayStack, holder.stack)
          .overlay { ExactOverlayLayers(stack: holder.stack) }
      }
    }
    struct ExactPresenting<Layer: View>: ViewModifier {
      @Binding var isPresented: Bool
      let layer: (ExactVisibility, @escaping () -> Void) -> Layer
      @Environment(\.reproOverlayStack) var stack
      @State var id = UUID()
      @State var box = ExactPortalBox()
      @StateObject var visibility = ExactVisibility()
      func body(content: Content) -> some View {
        let binding = $isPresented
        let close = { binding.wrappedValue = false }
        box.render = { AnyView(layer(visibility, close)) }
        return content
          .onAppear { sync(isPresented) }
          .onChange(of: isPresented) { sync($0) }
          .onDisappear {
            visibility.visible = false
            stack?.layers.removeAll { $0.id == id }
          }
      }
      func sync(_ shown: Bool) {
        guard let stack else { return }
        guard shown else {
          visibility.visible = false
          stack.layers.removeAll { $0.id == id }
          return
        }
        visibility.visible = true
        let binding = $isPresented
        let close = { binding.wrappedValue = false }
        box.render = { AnyView(layer(visibility, close)) }
        stack.show(id, AnyView(ExactPortalLayerView(box: box)))
      }
    }
    struct ExactDialogNode: View {
      @State var open = false
      var body: some View {
        ExactTriggerButton(title: "Rename")
          .environment(\.reproTriggerPress, { open = true })
          .modifier(ExactPresenting(isPresented: $open) { vis, close in
            ExactDialogLayer(visibility: vis, close: close) {
              Text("MODAL-OPEN").frame(width: 200, height: 60).background(Color.white)
            }
          })
      }
    }
    struct ExactTriggerButton: View {
      let title: String
      @Environment(\.reproTriggerPress) var press
      var body: some View {
        DazzPressable(action: { press?() }, enabled: true) { hovered, _ in
          Text(hovered ? "\(title)-H" : title).frame(width: 100, height: 30).background(Color.gray)
        }
      }
    }

    // 3. Exact DazzUI Tooltip (with TooltipScheduler + Task.sleep + withAnimation + transition + Flow)
    @MainActor final class ExactTooltipScheduler {
      var task: Task<Void, Never>?
      func schedule(_ op: @escaping @MainActor () async -> Void) {
        task?.cancel()
        task = Task { @MainActor in await op() }
      }
      func cancel() { task?.cancel(); task = nil }
    }
    struct ExactTooltipLayout: Layout {
      func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: .zero)
      }
      func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
          let ideal = subview.sizeThatFits(.unspecified)
          subview.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY - 4 - ideal.height),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: ideal.width, height: ideal.height)
          )
        }
      }
    }
    struct ExactTooltip: View {
      @State var hovered = false
      @State var open = false
      @State var scheduler: ExactTooltipScheduler
      var shouldPresent: Bool { hovered }
      var body: some View {
        ForEach([0], id: \.self) { _ in
          DazzPressable(action: {}, enabled: true) { h, _ in
            Text(h ? "Top-H" : "Top").frame(width: 80, height: 28).background(Color.gray)
          }
        }
        .onHover { inside in
          if hovered != inside { hovered = inside }
        }
        .overlay {
          ExactTooltipLayout {
            if open {
              Text("On the top")
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background(Color.white)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
          }
        }
        .zIndex(open ? 1 : 0)
        .onChange(of: shouldPresent) { present in
          if present {
            scheduler.schedule {
              try? await Task.sleep(nanoseconds: 20_000_000)
              guard !Task.isCancelled, shouldPresent else { return }
              withAnimation(.easeOut(duration: 0.16)) { open = true }
            }
          } else {
            scheduler.cancel()
            open = false
          }
        }
        .onDisappear { scheduler.cancel() }
      }
    }

    // 4. Exact DazzUI Tree (LazyVStack virtualList + Pressable + Twisty.onTapGesture)
    @MainActor final class ExactSceneState: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var selected: String = "tree.tsx"
    }
    struct ExactTreeNodeView: View {
      @EnvironmentObject var scene: ExactSceneState
      @State var expanded: [String] = ["src"]
      var rows: [(id: String, isBranch: Bool)] {
        var out: [(String, Bool)] = [("src", true), ("styles", true)]
        if expanded.contains("styles") { out.append(("base.css", false)) }
        out.append(("README.md", false))
        return out
      }
      var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(rows, id: \.id) { row in
            DazzPressable(action: {
              scene.selected = row.id
              if row.isBranch {
                if let i = expanded.firstIndex(of: row.id) { expanded.remove(at: i) }
                else { expanded.append(row.id) }
              }
            }, enabled: true) { h, _ in
              HStack(spacing: 4) {
                Text(row.isBranch ? ">" : " ")
                  .frame(width: 16, height: 16)
                  .contentShape(Rectangle())
                  .onTapGesture {
                    if let i = expanded.firstIndex(of: row.id) { expanded.remove(at: i) }
                    else { expanded.append(row.id) }
                  }
                Text(scene.selected == row.id ? "\(row.id)*" : (h ? "\(row.id)-H" : row.id))
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
              .frame(height: 28)
              .background(h ? Color.gray : Color.clear)
            }
          }
        }
        .frame(width: 240)
      }
    }

    struct ExactApp: View {
      let tooltipScheduler: ExactTooltipScheduler
      @StateObject var scene = ExactSceneState()
      var body: some View {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            ExactDialogNode()
            ExactTooltip(scheduler: tooltipScheduler)
            ExactTreeNodeView()
          }
          .padding(40)
          .environmentObject(scene)
        }
        .modifier(ExactOverlayHost())
      }
    }

    let backend = FakeNativeBackend()
    var now: TimeInterval = 100.0
    let tooltipScheduler = ExactTooltipScheduler()
    let renderer = NativeRenderer(backend: backend, root: AnyView(ExactApp(tooltipScheduler: tooltipScheduler)))
    renderer.clock = { now }
    renderer.resize(to: Size(width: 600, height: 600))
    renderer.mount()

    // Bind virtual slots for Tree (just like WinUI ItemsRepeater / GTK GtkListView)
    let listID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .virtualList }?.key)
    let initialCount = backend.liveNodes[listID]?.props.virtualListCount ?? 0
    XCTAssertEqual(initialCount, 3)
    for idx in 0..<initialCount {
      _ = renderer.bindVirtualRow(listID: listID, slotID: UInt64(idx + 1), rowIndex: idx)
    }

    // A. Click Dialog "Rename"
    let renameID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Rename" }?.key)
    let renameRect = try XCTUnwrap(absoluteFrame(of: renameID, in: backend))
    let renamePt = Point(x: renameRect.minX + renameRect.width / 2, y: renameRect.minY + renameRect.height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .move, location: renamePt, timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: renamePt, timestamp: 1.01))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: renamePt, timestamp: 1.05))
    now = 100.25
    _ = renderer.stepAnimations()
    let modalNode = backend.liveNodes.values.first { $0.props.text == "MODAL-OPEN" }
    XCTAssertNotNil(modalNode, "Exact Dialog modal must mount")
    XCTAssertEqual(modalNode?.props.opacity ?? -1, 1.0, accuracy: 0.05, "Exact Dialog modal opacity must settle to 1.0")

    // Dismiss dialog by tapping top-left scrim (5, 5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 5, y: 5), timestamp: 1.5))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 5, y: 5), timestamp: 1.52))
    now = 100.6
    _ = renderer.stepAnimations()

    // B. Wait for the hover task to open the tooltip before advancing the renderer clock.
    let topID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Top" }?.key)
    let topRect = try XCTUnwrap(absoluteFrame(of: topID, in: backend))
    let topPt = Point(x: topRect.minX + topRect.width / 2, y: topRect.minY + topRect.height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .move, location: topPt, timestamp: 2.0))
    let openTask = try XCTUnwrap(tooltipScheduler.task, "Hover must schedule the tooltip")
    await openTask.value
    now = 101.0
    _ = renderer.stepAnimations()
    let tipNode = backend.liveNodes.values.first { $0.props.text.contains("On the top") }
    XCTAssertNotNil(tipNode, "Exact Tooltip bubble must mount after async delay")
    XCTAssertEqual(tipNode?.props.opacity ?? -1, 1.0, accuracy: 0.05, "Exact Tooltip opacity must settle to 1.0")

    // C. Click Tree "styles" inside VirtualList slot
    let listRect = try XCTUnwrap(absoluteFrame(of: listID, in: backend))
    // Row 1 ("styles") sits at y = 28..56 inside listRect; click right of the 16pt twisty (x + 80)
    let stylesPt = Point(x: listRect.minX + 80, y: listRect.minY + 28 + 14)
    renderer.dispatchPointer(PointerEvent(kind: .move, location: stylesPt, timestamp: 3.0))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: stylesPt, timestamp: 3.01))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: stylesPt, timestamp: 3.05))
    let afterTreeCount = backend.liveNodes[listID]?.props.virtualListCount ?? 0
    XCTAssertEqual(afterTreeCount, 4, "Clicking Tree 'styles' row must expand base.css (count 3 -> 4)")
  }

  @MainActor
  func testBatch2ExactAncestorOpacityColorsAndClipDiagnosis() async throws {
    StateRegistry.shared.reset()

    func ancestorChain(of id: NativeNodeID, in backend: FakeNativeBackend) -> [(NativeNodeID, NativeNodeKind, NativeNodeProps, Rect?)] {
      var out: [(NativeNodeID, NativeNodeKind, NativeNodeProps, Rect?)] = []
      var cur: NativeNodeID? = id
      var seen = Set<NativeNodeID>()
      while let nid = cur, seen.insert(nid).inserted, let node = backend.liveNodes[nid] {
        out.append((nid, node.kind, node.props, backend.nodeFrames[nid]))
        cur = backend.childrenByParent.first(where: { $0.value.contains(nid) })?.key
      }
      return out
    }

    func effectiveOpacity(of id: NativeNodeID, in backend: FakeNativeBackend) -> Double {
      ancestorChain(of: id, in: backend).reduce(1.0) { $0 * $1.2.opacity }
    }

    // --- 1. Exact DazzUI SegmentedControl (Segment with Pressable + background(.clear -> white) + .animation(motion, value: state.controlState)) ---
    struct ExactSegPressableStyle<C: View>: ButtonStyle {
      let hovered: Bool
      let enabled: Bool
      let content: (Bool, Bool) -> C
      @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        content(hovered, configuration.isPressed).contentShape(RoundedRectangle(cornerRadius: 4, style: .circular))
      }
    }
    struct ExactSegPressable<C: View>: View {
      let action: (() -> Void)?
      @ViewBuilder let content: (Bool, Bool) -> C
      @State var hovered = false
      var body: some View {
        Button(action: { action?() }) { EmptyView() }
          .buttonStyle(ExactSegPressableStyle(hovered: hovered, enabled: true, content: content))
          .onHover { if hovered != $0 { hovered = $0 } }
      }
    }
    @MainActor final class ExactSegSceneState: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var value: String = "list"
    }
    struct ExactSegment: View {
      let id: String
      let label: String
      let checked: Bool
      let action: () -> Void
      @FocusState var focused: Bool
      var body: some View {
        ExactSegPressable(action: action) { hovered, pressed in
          let controlState = pressed ? 2 : (hovered ? 1 : 0)
          HStack(spacing: 4) {
            Text(label)
          }
          .font(.system(size: 13, weight: checked ? .medium : .regular))
          .foregroundStyle(checked ? Color.black : (hovered ? Color.black : Color.gray))
          .padding(.horizontal, 12)
          .frame(height: 20)
          .background(checked ? Color.white : Color.clear)
          .clipShape(RoundedRectangle(cornerRadius: 4, style: .circular))
          .animation(.timingCurve(0.2, 0.0, 0.0, 1.0, duration: 0.15), value: controlState)
        }
        .accessibilityLabel(label)
        .focused($focused)
      }
    }
    struct ExactSegRoot: View {
      @StateObject var scene = ExactSegSceneState()
      var body: some View {
        HStack(spacing: 0) {
          ForEach(["list", "board", "timeline"], id: \.self) { item in
            ExactSegment(id: item, label: item.capitalized, checked: scene.value == item) {
              scene.value = item
            }
          }
        }
        .padding(3)
        .background(Color(red: 0.9, green: 0.9, blue: 0.9))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .circular))
      }
    }

    let segBackend = FakeNativeBackend()
    var segNow: TimeInterval = 100.0
    let segRenderer = NativeRenderer(backend: segBackend, root: AnyView(ExactSegRoot()))
    segRenderer.clock = { segNow }
    segRenderer.resize(to: Size(width: 400, height: 200))
    segRenderer.mount()

    let boardTextID = try XCTUnwrap(segBackend.liveNodes.first { $0.value.props.text == "Board" }?.key)
    let listTextID = try XCTUnwrap(segBackend.liveNodes.first { $0.value.props.text == "List" }?.key)
    let boardRect = try XCTUnwrap(absoluteFrame(of: boardTextID, in: segBackend))
    let boardPt = Point(x: boardRect.minX + boardRect.width / 2, y: boardRect.minY + boardRect.height / 2)

    // Hover -> wait 16ms -> Down -> wait 16ms -> Up -> step 16ms increments
    segRenderer.dispatchPointer(PointerEvent(kind: .move, location: boardPt, timestamp: 1.0))
    segNow += 0.016; _ = segRenderer.stepAnimations()
    segRenderer.dispatchPointer(PointerEvent(kind: .down, location: boardPt, timestamp: 1.02))
    segNow += 0.016; _ = segRenderer.stepAnimations()
    segRenderer.dispatchPointer(PointerEvent(kind: .up, location: boardPt, timestamp: 1.05))
    for _ in 0..<15 {
      segNow += 0.016
      if !segRenderer.stepAnimations() { break }
    }
    let boardBgs = ancestorChain(of: boardTextID, in: segBackend).compactMap { $0.2.background }
    let listBgs = ancestorChain(of: listTextID, in: segBackend).compactMap { $0.2.background }
    XCTAssertTrue(
      boardBgs.contains(where: { $0.red > 0.99 && $0.green > 0.99 && $0.blue > 0.99 && $0.opacity > 0.99 }),
      "Board must have white background after click; boardBgs=\(boardBgs) listBgs=\(listBgs)"
    )
    XCTAssertFalse(
      listBgs.contains(where: { $0.red > 0.99 && $0.green > 0.99 && $0.blue > 0.99 && $0.opacity > 0.99 }),
      "List must lose white background after Board click; listBgs=\(listBgs)"
    )

    // --- 2. Exact DazzUI Tooltip with 16ms stepping & ancestor opacity / clipped inspection ---
    struct ExactTipLayout: Layout {
      func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: .zero)
      }
      func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
          let ideal = subview.sizeThatFits(.unspecified)
          subview.place(
            at: CGPoint(x: bounds.midX - ideal.width / 2, y: bounds.minY - 4 - ideal.height),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: ideal.width, height: ideal.height)
          )
        }
      }
    }
    struct ExactTipRoot: View {
      @State var open = false
      var body: some View {
        VStack {
          HStack(spacing: 8) {
            ForEach([0, 1], id: \.self) { idx in
              ExactSegPressable(action: {
                if idx == 0 {
                  withAnimation(.timingCurve(0.2, 0.0, 0.0, 1.0, duration: 0.15)) { open = true }
                }
              }) { h, _ in
                Text(idx == 0 ? "top" : "bottom")
                  .padding(.horizontal, 12)
                  .frame(height: 26)
                  .background(h ? Color.gray : Color.white)
                  .clipShape(RoundedRectangle(cornerRadius: 6, style: .circular))
              }
              .overlay {
                ExactTipLayout {
                  if idx == 0 && open {
                    Text("On the top")
                      .padding(.vertical, 4)
                      .padding(.horizontal, 8)
                      .background(Color.white)
                      .clipShape(RoundedRectangle(cornerRadius: 4, style: .circular))
                      .allowsHitTesting(false)
                      .transition(.opacity.combined(with: .scale(scale: 0.97)))
                  }
                }
              }
              .zIndex(idx == 0 && open ? 1 : 0)
            }
          }
        }
        .padding(100)
      }
    }
    let tipBackend = FakeNativeBackend()
    var tipNow: TimeInterval = 200.0
    let tipRenderer = NativeRenderer(backend: tipBackend, root: AnyView(ExactTipRoot()))
    tipRenderer.clock = { tipNow }
    tipRenderer.resize(to: Size(width: 400, height: 300))
    tipRenderer.mount()

    let tipBtnID = try XCTUnwrap(tipBackend.liveNodes.first { $0.value.props.text == "top" }?.key)
    let tipBtnRect = try XCTUnwrap(absoluteFrame(of: tipBtnID, in: tipBackend))
    let tipBtnPt = Point(x: tipBtnRect.minX + tipBtnRect.width / 2, y: tipBtnRect.minY + tipBtnRect.height / 2)
    tipRenderer.dispatchPointer(PointerEvent(kind: .move, location: tipBtnPt, timestamp: 1.0))
    tipRenderer.dispatchPointer(PointerEvent(kind: .down, location: tipBtnPt, timestamp: 1.01))
    tipRenderer.dispatchPointer(PointerEvent(kind: .up, location: tipBtnPt, timestamp: 1.05))
    let tipTextID = try XCTUnwrap(tipBackend.liveNodes.first { $0.value.props.text == "On the top" }?.key)
    let frame0EffOpacity = effectiveOpacity(of: tipTextID, in: tipBackend)
    var animSteps = 0
    for _ in 0..<20 {
      tipNow += 0.016
      animSteps += 1
      if !tipRenderer.stepAnimations() { break }
    }
    let settledTipTextID = try XCTUnwrap(tipBackend.liveNodes.first { $0.value.props.text == "On the top" }?.key)
    let settledChain = ancestorChain(of: settledTipTextID, in: tipBackend)
    let settledEffOpacity = effectiveOpacity(of: settledTipTextID, in: tipBackend)
    let chainDesc = settledChain.map { "id=\($0.0) kind=\($0.1) op=\($0.2.opacity) clip=\($0.2.clipped) scale=\($0.2.scaleX) f=\(String(describing: $0.3))" }.joined(separator: " -> ")
    XCTAssertEqual(settledEffOpacity, 1.0, accuracy: 0.05, "Tooltip effective opacity must settle to 1.0 (frame0=\(frame0EffOpacity), steps=\(animSteps)); chain=\(chainDesc)")
    XCTAssertGreaterThanOrEqual(animSteps, 5, "150ms tooltip animation should step multiple 16ms frames, not abort in 1 tick; frame0=\(frame0EffOpacity) steps=\(animSteps) chain=\(chainDesc)")
    // Note: dropFirst(2) skips Text and its own bubble container (clipShape RoundedRectangle).
    // The bubble's parent must be the spacious ancestor (400x300), NOT a tight button-sized wrapper.
    let outerClipped = settledChain.dropFirst(2).filter { $0.2.clipped }
    XCTAssertTrue(outerClipped.isEmpty, "Tooltip must not be inside a clipped ancestor; chain=\(chainDesc)")
    let bubbleParentFrame = settledChain.dropFirst(2).first?.3
    XCTAssertGreaterThan(bubbleParentFrame?.height ?? 0, 100, "ForEach-keyed Tooltip bubble must flatten into parent container instead of a button-sized wrapper; chain=\(chainDesc)")

    // --- 3. Exact Dialog with OverlayHost + Presenting + PortalLayerBox.tick + DialogLayer + effectiveOpacity ---
    @MainActor final class ExactDiagVisibility: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var visible = false
    }
    @MainActor final class ExactDiagPortalBox: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var tick: UInt64 = 0
      var render: (() -> AnyView)?
    }
    struct ExactDiagPortalLayerView: View {
      @ObservedObject var box: ExactDiagPortalBox
      var body: some View {
        let _ = box.tick
        box.render?()
      }
    }
    struct ExactDiagLayer<Panel: View>: View {
      @ObservedObject var visibility: ExactDiagVisibility
      let close: () -> Void
      let content: () -> Panel
      var body: some View {
        let motion = Animation.timingCurve(0.4, 0.0, 0.2, 1.0, duration: 0.15)
        ZStack {
          Color.black
            .opacity(0.45)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { close() }
            .opacity(visibility.visible ? 1 : 0)
            .transition(.opacity.animation(motion))
            .animation(motion, value: visibility.visible)
          content()
            .padding(24)
            .opacity(visibility.visible ? 1 : 0)
            .scaleEffect(visibility.visible ? 1 : 0.97)
            .transition(.opacity.combined(with: .scale(scale: 0.97)).animation(motion))
            .animation(motion, value: visibility.visible)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(visibility.visible)
      }
    }
    struct ExactDiagOverlayLayers: View {
      @ObservedObject var stack: ReproOverlayStack
      var body: some View {
        if !stack.layers.isEmpty {
          ZStack { ForEach(stack.layers) { $0.content } }
        }
      }
    }
    struct ExactDiagOverlayHost: ViewModifier {
      @StateObject var holder = ReproOverlayHolder()
      func body(content: Content) -> some View {
        content
          .environment(\.reproOverlayStack, holder.stack)
          .overlay { ExactDiagOverlayLayers(stack: holder.stack) }
      }
    }
    struct ExactDiagPresenting<Layer: View>: ViewModifier {
      @Binding var isPresented: Bool
      let onBody: () -> Void
      let layer: (ExactDiagVisibility, @escaping () -> Void) -> Layer
      @Environment(\.reproOverlayStack) var stack
      @State var id = UUID()
      @State var box = ExactDiagPortalBox()
      @StateObject var visibility = ExactDiagVisibility()
      func body(content: Content) -> some View {
        let _ = onBody()
        let binding = $isPresented
        let close = { binding.wrappedValue = false }
        box.render = { AnyView(layer(visibility, close)) }
        if isPresented && visibility.visible {
          let currentBox = box
          DispatchQueue.main.async {
            currentBox.tick &+= 1
          }
        }
        return content
          .onAppear { sync(isPresented) }
          .onChange(of: isPresented) { sync($0) }
      }
      func sync(_ shown: Bool) {
        guard let stack else { return }
        guard shown else {
          visibility.visible = false
          stack.layers.removeAll { $0.id == id }
          return
        }
        visibility.visible = true
        let binding = $isPresented
        let close = { binding.wrappedValue = false }
        box.render = { AnyView(layer(visibility, close)) }
        stack.show(id, AnyView(ExactDiagPortalLayerView(box: box)))
      }
    }
    struct ExactDiagRoot: View {
      let onPresentingBody: () -> Void
      @State var open = false
      var body: some View {
        VStack {
          ExactSegPressable(action: { open = true }) { h, _ in
            Text("Rename…").frame(width: 90, height: 26).background(h ? Color.gray : Color.white)
          }
          .modifier(ExactDiagPresenting(isPresented: $open, onBody: onPresentingBody) { vis, close in
            ExactDiagLayer(visibility: vis, close: close) {
              VStack {
                Text("Rename project")
              }
              .frame(width: 320, height: 140)
              .background(Color.white)
              .clipShape(RoundedRectangle(cornerRadius: 10, style: .circular))
            }
          })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(ExactDiagOverlayHost())
      }
    }

    var presentingBodyCount = 0
    let diagBackend = FakeNativeBackend()
    var diagNow: TimeInterval = 300.0
    let diagRenderer = NativeRenderer(backend: diagBackend, root: AnyView(ExactDiagRoot { presentingBodyCount += 1 }))
    diagRenderer.clock = { diagNow }
    diagRenderer.resize(to: Size(width: 800, height: 600))
    diagRenderer.mount()

    let renID = try XCTUnwrap(diagBackend.liveNodes.first { $0.value.props.text == "Rename…" }?.key)
    let renRect = try XCTUnwrap(absoluteFrame(of: renID, in: diagBackend))
    let renPt = Point(x: renRect.minX + renRect.width / 2, y: renRect.minY + renRect.height / 2)
    let beforeBodyCount = presentingBodyCount
    diagRenderer.dispatchPointer(PointerEvent(kind: .move, location: renPt, timestamp: 1.0))
    diagRenderer.dispatchPointer(PointerEvent(kind: .down, location: renPt, timestamp: 1.01))
    diagRenderer.dispatchPointer(PointerEvent(kind: .up, location: renPt, timestamp: 1.05))
    for _ in 0..<15 {
      diagNow += 0.016
      if !diagRenderer.stepAnimations() { break }
    }
    // Drain main queue a few times to see if box.tick causes an infinite storm!
    try await Task.sleep(nanoseconds: 50_000_000)
    let titleID = try XCTUnwrap(diagBackend.liveNodes.first { $0.value.props.text == "Rename project" }?.key)
    let diagChain = ancestorChain(of: titleID, in: diagBackend)
    let diagEffOp = effectiveOpacity(of: titleID, in: diagBackend)
    let diagChainDesc = diagChain.map { "id=\($0.0) kind=\($0.1) op=\($0.2.opacity) vis=\($0.2.visible) clip=\($0.2.clipped) scale=\($0.2.scaleX) bg=\(String(describing: $0.2.background)) f=\(String(describing: $0.3))" }.joined(separator: " -> ")
    // Also check root children order: OverlayLayers must come AFTER Shell!
    let rootID = try XCTUnwrap(diagRenderer.rootNodeID)
    let rootKids = diagBackend.childrenByParent[rootID] ?? []
    let diagRootAncestor = diagChain.dropLast().last?.0
    let diagIndexInRoot = diagRootAncestor.flatMap { rootKids.firstIndex(of: $0) }
    XCTAssertEqual(diagEffOp, 1.0, accuracy: 0.05, "Dialog effective opacity must be 1.0; chain=\(diagChainDesc)")
    XCTAssertEqual(diagIndexInRoot, rootKids.count - 1, "Dialog OverlayLayers must be last (topmost) child of root; rootKids=\(rootKids)")
    XCTAssertLessThan(presentingBodyCount - beforeBodyCount, 10, "Presenting.body must NOT enter an infinite box.tick render storm; calls=\(presentingBodyCount - beforeBodyCount)")
  }

  @MainActor
  func testShadowWrapperInheritsRoundedCornerRadiusFromClippedChild() async throws {
    StateRegistry.shared.reset()
    let card = VStack(spacing: 0) {
      Text("Dialog Content")
    }
    .frame(width: 240, height: 120)
    .background(Color.white)
    .clipShape(RoundedRectangle(cornerRadius: 14))
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.gray, lineWidth: 1))
    .shadow(color: Color.black.opacity(0.2), radius: 16, x: 0, y: 8)

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(card))
    renderer.resize(to: Size(width: 400, height: 300))
    renderer.mount()

    let shadowNode = try XCTUnwrap(
      backend.liveNodes.values.first { $0.props.shadowColor != nil && $0.props.shadowRadius > 0 }
    )
    XCTAssertEqual(
      shadowNode.props.cornerRadius,
      14,
      accuracy: 0.1,
      "Shadow wrapper around a clipped rounded child must inherit its cornerRadius for native CSS/DWM box-shadow rendering"
    )
  }

  @MainActor
  func testPopoverPropagatesNonInteractiveHitTestingFromTooltipContent() async throws {
    StateRegistry.shared.reset()
    let host = Text("Anchor")
      .frame(width: 80, height: 28)
      .popover(isPresented: .constant(true)) {
        Text("Tooltip Text")
          .padding(6)
          .allowsHitTesting(false)
          .fixedSize()
          .presentationBackground(.clear)
      }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(host))
    renderer.resize(to: Size(width: 400, height: 300))
    renderer.mount()

    let popupOverlay = try XCTUnwrap(
      backend.liveNodes.values.first { $0.props.popupStyle > 0 }
    )
    XCTAssertFalse(
      popupOverlay.props.hitTesting,
      "Hoisted popover wrapping .allowsHitTesting(false) tooltip content must report hitTesting=false so hosts keep tooltips non-interactive and non-activating"
    )
  }

  @MainActor
  func testSingleLineTextFieldWithFillHeightExpandsAndSyncsNativeFocus() async throws {
    StateRegistry.shared.reset()
    struct FocusFieldHost: View {
      @State var text = ""
      @FocusState var focused: Bool
      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          TextField("API Key", text: $text)
            .textFieldStyle(.plain)
            .focused($focused)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: 32)
          Text(focused ? "FOCUSED" : "BLURRED")
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(FocusFieldHost()))
    renderer.resize(to: Size(width: 300, height: 120))
    renderer.mount()

    let tfID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .textField }?.key
    )
    let tfFrame = try XCTUnwrap(backend.nodeFrames[tfID])
    XCTAssertEqual(
      tfFrame.height,
      32,
      accuracy: 0.5,
      "Single-line TextField with .frame(maxHeight: .infinity) must fill its 32pt control height"
    )
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "BLURRED" })

    backend.onFocusChanged?(tfID, true)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "FOCUSED" })

    backend.onFocusChanged?(tfID, false)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "BLURRED" })
  }

  @MainActor
  func testVirtualListScrolledVariableHeightAndLiveSlotFrameHitTesting() async throws {
    StateRegistry.shared.reset()

    var tappedRows: [Int] = []
    let heights: [CGFloat] = [120, 90, 140, 60, 80, 50, 70, 60]
    struct VariableHeightVirtualList: View {
      let heights: [CGFloat]
      let onTap: (Int) -> Void
      var body: some View {
        ScrollView(.vertical) {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(0..<heights.count, id: \.self) { idx in
              Button(action: { onTap(idx) }) {
                Text("Row \(idx)")
                  .frame(width: 240, height: heights[idx], alignment: .leading)
              }
              .buttonStyle(.plain)
            }
          }
        }
        .frame(width: 240, height: 200)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(VariableHeightVirtualList(heights: heights) { tappedRows.append($0) })
    )
    renderer.resize(to: Size(width: 240, height: 200))
    renderer.mount()

    let listID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .virtualList }?.key)

    // Bind rows 0..3 initially (cumulative Y: 0, 120, 210, 350, 410).
    for i in 0..<4 {
      XCTAssertNotNil(backend.simulateBindRow(listID: listID, slotID: UInt64(i + 1), rowIndex: i))
    }

    // Recycle rows 0 and 1 as the user scrolls down, then bind rows 4 and 5 (Y: 410..490, 490..540).
    backend.simulateRecycleRow(listID: listID, slotID: 1)
    backend.simulateRecycleRow(listID: listID, slotID: 2)
    XCTAssertNotNil(backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 4))
    XCTAssertNotNil(backend.simulateBindRow(listID: listID, slotID: 2, rowIndex: 5))

    // Scroll to y=360 so:
    //   Row 3 (350..410) -> viewport -10..50
    //   Row 4 (410..490) -> viewport  50..130
    //   Row 5 (490..540) -> viewport 130..180
    renderer.dispatchScrollGeometry(
      listID,
      offset: Point(x: 0, y: 360),
      contentSize: Size(width: 240, height: 670),
      containerSize: Size(width: 240, height: 200)
    )

    // Even though rows 0 and 1 were recycled, persisted measured heights keep row 5 at y=130..180.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 60, y: 155), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 60, y: 155), timestamp: 1.05))
    XCTAssertEqual(tappedRows, [5], "Clicking scrolled bottom row after earlier variable-height rows recycled must hit row 5")

    // Clicking row 4 (viewport y=90) must hit row 4, not an upper row.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 60, y: 90), timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 60, y: 90), timestamp: 2.05))
    XCTAssertEqual(tappedRows, [5, 4])

    // When the host provides live viewport-relative slot frames (e.g. WinUI TransformToVisual /
    // GTK gtk_widget_compute_bounds after jumping straight to unmeasured bottom rows), hit-testing
    // must honor the live frame directly even when scrollOffset lags or earlier rows were never bound.
    backend.simulateRecycleRow(listID: listID, slotID: 3)
    backend.simulateRecycleRow(listID: listID, slotID: 4)
    XCTAssertNotNil(backend.simulateBindRow(listID: listID, slotID: 3, rowIndex: 6))
    XCTAssertNotNil(backend.simulateBindRow(listID: listID, slotID: 4, rowIndex: 7))
    backend.virtualSlotFrames[listID] = [
      1: Rect(x: 0, y: -120, width: 240, height: 80),
      2: Rect(x: 0, y: -40, width: 240, height: 50),
      3: Rect(x: 0, y: 10, width: 240, height: 70),
      4: Rect(x: 0, y: 80, width: 240, height: 60),
    ]
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 60, y: 110), timestamp: 3.0))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 60, y: 110), timestamp: 3.05))
    XCTAssertEqual(tappedRows, [5, 4, 7], "Live slot viewport frames must accurately hit row 7")
  }
}

@MainActor private final class ReproOverlayStack: CrossSwiftUIRuntime.ObservableObject {
  struct Layer: Identifiable { let id: UUID; let content: AnyView }
  @CrossSwiftUIRuntime.Published var layers: [Layer] = []
  func show(_ id: UUID, _ view: AnyView) { layers = [Layer(id: id, content: view)] }
}
@MainActor private final class ReproOverlayHolder: CrossSwiftUIRuntime.ObservableObject {
  let stack = ReproOverlayStack()
}
private struct ReproOverlayStackKey: EnvironmentKey { static let defaultValue: ReproOverlayStack? = nil }
private struct ReproTriggerPressKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
private extension EnvironmentValues {
  var reproOverlayStack: ReproOverlayStack? {
    get { self[ReproOverlayStackKey.self] }
    set { self[ReproOverlayStackKey.self] = newValue }
  }
  var reproTriggerPress: (() -> Void)? {
    get { self[ReproTriggerPressKey.self] }
    set { self[ReproTriggerPressKey.self] = newValue }
  }
}
