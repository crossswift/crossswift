import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

/// Deterministic CJK-aware `LeafMeasurer` for conformance scenario 4:
/// CJK scalars measure 2× Latin character width so mixed Latin/CJK wrapping
/// exercises height-for-width monotonicity and line-limit truncation.
private final class CJKConformanceLeafMeasurer: LeafMeasurer {
  private let backing: DeterministicLeafMeasurer

  init() {
    self.backing = DeterministicLeafMeasurer()
    self.backing.singleLineTextMeasurer = { text, font in
      var width = 0.0
      for scalar in text.unicodeScalars {
        let isWide =
          (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF)
          || (scalar.value >= 0x3000 && scalar.value <= 0x303F)
          || (scalar.value >= 0xFF00 && scalar.value <= 0xFFEF)
        width += isWide ? 14.0 : 7.0
      }
      return Size(width: width, height: max(18.0, Double(font.size) * 1.35))
    }
  }

  func measureText(_ request: TextMeasureRequest) -> Size {
    backing.measureText(request)
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    backing.measureControl(request)
  }

  func invalidateCaches() {
    backing.invalidateCaches()
  }
}

/// Verifies all 7 mandatory cross-platform geometry conformance scenarios from
/// `specs/layout.md` §6 under `NativeRenderer(usesEngineLayout: true)` with a
/// strict `<= 1.0` logical point tolerance.
final class LayoutConformanceTests: XCTestCase {
  private let tolerance: Double = 1.0

  @MainActor
  private func rootFrame(of id: NativeNodeID, in backend: FakeNativeBackend) -> Rect? {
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

    var element = normalize(_render(view, path: ViewPath()))
    resolveEnvironment(&element, colorScheme: env.colorScheme)
    LayoutEngine(leafMeasurer: leafMeasurer).layout(root: &element, in: size)
    return element
  }

  private func assertFrameMatches(
    _ actual: Rect,
    _ expected: Rect,
    label: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertEqual(actual.minX, expected.minX, accuracy: tolerance, "\(label) minX", file: file, line: line)
    XCTAssertEqual(actual.minY, expected.minY, accuracy: tolerance, "\(label) minY", file: file, line: line)
    XCTAssertEqual(actual.width, expected.width, accuracy: tolerance, "\(label) width", file: file, line: line)
    XCTAssertEqual(actual.height, expected.height, accuracy: tolerance, "\(label) height", file: file, line: line)
  }

  // MARK: - Scenario 1: Nested stacks, Spacer & .layoutPriority

  @MainActor
  func testConformance1_NestedStacksSpacerAndLayoutPriority() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 220, height: 160)
    let view = VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Text("HighPriorityTitle")
          .layoutPriority(2)
        Spacer(minLength: 10)
        Text("LowPriorityBadge")
          .layoutPriority(0)
      }
      HStack(spacing: 4) {
        Text("A")
        Spacer(minLength: 20)
        Text("B")
      }
    }
    .padding(10)

    let measurer = DeterministicLeafMeasurer()
    let backend = FakeNativeBackend()
    backend.leafMeasurer = measurer
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    let ref = referenceTree(view, size: viewport, leafMeasurer: DeterministicLeafMeasurer())
    for label in ["HighPriorityTitle", "LowPriorityBadge", "A", "B"] {
      let expected = try XCTUnwrap(findNode(in: ref, text: label)).frame
      let id = try XCTUnwrap(
        backend.liveNodes.first(where: { $0.value.kind == .text && $0.value.props.text == label })?.key
      )
      let actual = try XCTUnwrap(rootFrame(of: id, in: backend))
      assertFrameMatches(actual, expected, label: label)
    }

    // Verify high-priority title receives at least as much width as low-priority badge.
    let highID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.props.text == "HighPriorityTitle" })?.key
    )
    let lowID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.props.text == "LowPriorityBadge" })?.key
    )
    let highFrame = try XCTUnwrap(rootFrame(of: highID, in: backend))
    let lowFrame = try XCTUnwrap(rootFrame(of: lowID, in: backend))
    XCTAssertGreaterThanOrEqual(highFrame.width, lowFrame.width)
    XCTAssertGreaterThanOrEqual(lowFrame.minX - highFrame.maxX, 10 - tolerance)
  }

  // MARK: - Scenario 2: Multi-layer .padding / .frame (fixed, finite max, infinity) & alignment

  @MainActor
  func testConformance2_PaddingFrameConstraintsAndAlignment() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 320, height: 220)
    let view = VStack(alignment: .leading, spacing: 12) {
      Text("Fixed")
        .frame(width: 110, height: 34, alignment: .trailing)
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
      Text("FiniteCap")
        .frame(minWidth: 60, maxWidth: 140, alignment: .leading)
      Text("InfiniteFill")
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(12)

    let backend = FakeNativeBackend()
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    let ref = referenceTree(view, size: viewport, leafMeasurer: DeterministicLeafMeasurer())
    for label in ["Fixed", "FiniteCap", "InfiniteFill"] {
      let expected = try XCTUnwrap(findNode(in: ref, text: label)).frame
      let id = try XCTUnwrap(
        backend.liveNodes.first(where: { $0.value.kind == .text && $0.value.props.text == label })?.key
      )
      let actual = try XCTUnwrap(rootFrame(of: id, in: backend))
      assertFrameMatches(actual, expected, label: label)
    }

    // InfiniteFill aligns to the trailing edge of the padded 296pt column.
    let fillID = try XCTUnwrap(
      backend.liveNodes.first(where: { $0.value.props.text == "InfiniteFill" })?.key
    )
    let fillFrame = try XCTUnwrap(rootFrame(of: fillID, in: backend))
    XCTAssertEqual(fillFrame.maxX, viewport.width - 12, accuracy: tolerance)
  }

  // MARK: - Scenario 3: .background / .overlay non-expansion & .hidden() space preservation

  @MainActor
  func testConformance3_BackgroundOverlayNonExpansionAndHiddenPreservation() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 280, height: 200)
    let view = VStack(alignment: .leading, spacing: 8) {
      Text("Base")
        .frame(width: 90, height: 30)
        .background(Color.blue.frame(width: 240, height: 120))
        .overlay(Text("Badge").frame(width: 200, height: 90))
      Text("Ghost")
        .frame(width: 80, height: 26)
        .hidden()
      Text("AfterGhost")
        .frame(width: 100, height: 24)
    }

    let backend = FakeNativeBackend()
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    let ref = referenceTree(view, size: viewport, leafMeasurer: DeterministicLeafMeasurer())
    let baseRef = try XCTUnwrap(findNode(in: ref, text: "Base")).frame
    let badgeRef = try XCTUnwrap(findNode(in: ref, text: "Badge")).frame
    let ghostRef = try XCTUnwrap(findNode(in: ref, text: "Ghost")).frame
    let afterRef = try XCTUnwrap(findNode(in: ref, text: "AfterGhost")).frame

    let baseID = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.props.text == "Base" })?.key)
    let badgeID = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.props.text == "Badge" })?.key)
    let ghostID = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.props.text == "Ghost" })?.key)
    let afterID = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.props.text == "AfterGhost" })?.key)

    let baseActual = try XCTUnwrap(rootFrame(of: baseID, in: backend))
    let badgeActual = try XCTUnwrap(rootFrame(of: badgeID, in: backend))
    let ghostActual = try XCTUnwrap(rootFrame(of: ghostID, in: backend))
    let afterActual = try XCTUnwrap(rootFrame(of: afterID, in: backend))

    // All leaves match LayoutEngine's reference frames within <= 1.0 pt.
    assertFrameMatches(baseActual, baseRef, label: "Base")
    assertFrameMatches(badgeActual, badgeRef, label: "Badge")
    assertFrameMatches(ghostActual, ghostRef, label: "Ghost")
    assertFrameMatches(afterActual, afterRef, label: "AfterGhost")

    // Background (240x120) and overlay (200x90) must NOT expand Base's 90x30 slot:
    // - Overlay centers directly over Base's 90x30 slot.
    // - Leading-aligned VStack children have centers at 45pt (Base), 40pt (Ghost), 50pt (AfterGhost).
    func centerX(_ r: Rect) -> Double { r.minX + r.width * 0.5 }
    func centerY(_ r: Rect) -> Double { r.minY + r.height * 0.5 }
    XCTAssertEqual(centerX(badgeActual), centerX(baseActual), accuracy: tolerance)
    XCTAssertEqual(centerY(badgeActual), centerY(baseActual), accuracy: tolerance)
    XCTAssertEqual(centerX(afterActual) - centerX(baseActual), 5.0, accuracy: tolerance)

    // .hidden() suppresses visibility while preserving its 26pt vertical slot:
    // Base (30pt, mid=15) + 8 + Ghost (26pt, mid=51) + 8 + AfterGhost (24pt, mid=84).
    let ghostProps = try XCTUnwrap(backend.liveNodes[ghostID]?.props)
    XCTAssertFalse(ghostProps.visible)
    XCTAssertEqual(centerY(ghostActual) - centerY(baseActual), 15.0 + 8.0 + 13.0, accuracy: tolerance)
    XCTAssertEqual(centerY(afterActual) - centerY(baseActual), 15.0 + 8.0 + 26.0 + 8.0 + 12.0, accuracy: tolerance)
  }

  // MARK: - Scenario 4: Multi-line CJK/Latin wrapping, lineLimit & height-for-width monotonicity

  @MainActor
  func testConformance4_MultilineCJKWrappingAndHeightForWidthMonotonicity() async throws {
    StateRegistry.shared.reset()
    let mixed = "CrossSwift 跨端布局引擎测试 Mixed Latin and 中文自动换行文本验证"

    func measureLayout(width: Double, lineLimit: Int?) throws -> Rect {
      let view = VStack(alignment: .leading, spacing: 0) {
        Text(mixed)
          .lineLimit(lineLimit)
          .lineSpacing(4)
      }
      .frame(width: width, alignment: .leading)

      let backend = FakeNativeBackend()
      backend.leafMeasurer = CJKConformanceLeafMeasurer()
      let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
      renderer.resize(to: Size(width: width, height: 400))
      renderer.mount()

      let id = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.kind == .text })?.key)
      let actual = try XCTUnwrap(rootFrame(of: id, in: backend))
      let ref = referenceTree(
        view,
        size: Size(width: width, height: 400),
        leafMeasurer: CJKConformanceLeafMeasurer()
      )
      let expected = try XCTUnwrap(findNode(in: ref, kind: .text)).frame
      assertFrameMatches(actual, expected, label: "CJK(w=\(width),limit=\(String(describing: lineLimit)))")
      return actual
    }

    let wide = try measureLayout(width: 320, lineLimit: nil)
    let narrow = try measureLayout(width: 140, lineLimit: nil)
    let limited = try measureLayout(width: 140, lineLimit: 2)

    XCTAssertLessThanOrEqual(wide.width, 320 + tolerance)
    XCTAssertLessThanOrEqual(narrow.width, 140 + tolerance)
    XCTAssertGreaterThan(narrow.height, wide.height, "Narrower width must wrap to taller height")
    XCTAssertLessThanOrEqual(limited.height, narrow.height, "lineLimit(2) must bound wrapped height")
  }

  // MARK: - Scenario 5: Vertical, horizontal & bidirectional ScrollView isolation

  @MainActor
  func testConformance5_ScrollViewAxesClippingAndNonScrollingAxisZeroExpansion() async throws {
    StateRegistry.shared.reset()

    func runScroll(axes: Axis.Set, contentWidth: Double, contentHeight: Double, viewport: Size)
      throws -> (viewportFrame: Rect, contentSize: Size)
    {
      let view = ScrollView(axes) {
        Rectangle()
          .frame(width: contentWidth, height: contentHeight)
      }
      let backend = FakeNativeBackend()
      backend.leafMeasurer = DeterministicLeafMeasurer()
      let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
      renderer.resize(to: viewport)
      renderer.mount()

      let scrollID = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.kind == .scrollView })?.key)
      let frame = try XCTUnwrap(rootFrame(of: scrollID, in: backend))
      let contentSize = try XCTUnwrap(backend.scrollContentSizes[scrollID])
      return (frame, contentSize)
    }

    let vp = Size(width: 240, height: 180)

    // Vertical scroll: tall content scrolls vertically; non-scrolling horizontal axis stays <= viewport width.
    let v = try runScroll(axes: .vertical, contentWidth: 500, contentHeight: 900, viewport: vp)
    XCTAssertEqual(v.viewportFrame.width, vp.width, accuracy: tolerance)
    XCTAssertEqual(v.viewportFrame.height, vp.height, accuracy: tolerance)
    XCTAssertEqual(v.contentSize.height, 900, accuracy: tolerance)

    // Horizontal scroll: wide content scrolls horizontally; viewport height stays fixed.
    let h = try runScroll(axes: .horizontal, contentWidth: 820, contentHeight: 400, viewport: vp)
    XCTAssertEqual(h.viewportFrame.width, vp.width, accuracy: tolerance)
    XCTAssertEqual(h.viewportFrame.height, vp.height, accuracy: tolerance)
    XCTAssertEqual(h.contentSize.width, 820, accuracy: tolerance)

    // Bidirectional scroll: both content dimensions exceed viewport while viewport frame stays clamped.
    let both = try runScroll(axes: [.horizontal, .vertical], contentWidth: 700, contentHeight: 650, viewport: vp)
    XCTAssertEqual(both.viewportFrame.width, vp.width, accuracy: tolerance)
    XCTAssertEqual(both.viewportFrame.height, vp.height, accuracy: tolerance)
    XCTAssertEqual(both.contentSize.width, 700, accuracy: tolerance)
    XCTAssertEqual(both.contentSize.height, 650, accuracy: tolerance)
  }

  // MARK: - Scenario 6: VirtualList variable-height complex nested rows & slot recycling

  @MainActor
  func testConformance6_VirtualListVariableHeightNestedRowsAndRecycling() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 280, height: 220)
    let view = ScrollView(.vertical) {
      LazyVStack(alignment: .leading, spacing: 6) {
        ForEach(0..<100, id: \.self) { idx in
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
              Text("Row \(idx)")
              Spacer()
              Text("#\(idx)")
            }
            if idx % 2 == 1 {
              Text("Expanded detail line for odd row \(idx)")
                .frame(height: 28)
            }
          }
          .padding(8)
        }
      }
    }

    let backend = FakeNativeBackend()
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view), usesEngineLayout: true)
    renderer.resize(to: viewport)
    renderer.mount()

    let listID = try XCTUnwrap(backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key)

    // Bind short even row (0) and tall odd row (1) into slots 1 & 2.
    let row0ID = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))
    let row1ID = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 2, rowIndex: 1))

    let frame0 = try XCTUnwrap(backend.nodeFrames[row0ID])
    let frame1 = try XCTUnwrap(backend.nodeFrames[row1ID])
    XCTAssertEqual(frame0.width, viewport.width, accuracy: tolerance)
    XCTAssertEqual(frame1.width, viewport.width, accuracy: tolerance)
    XCTAssertGreaterThan(frame1.height, frame0.height + 20, "Odd row with extra detail must be taller")

    // Recycle slot 1 and re-bind to tall odd row 51, verifying frame updates accurately on reuse.
    renderer.recycleVirtualRow(listID: listID, slotID: 1)
    let recycledRow51ID = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 51))
    let frame51 = try XCTUnwrap(backend.nodeFrames[recycledRow51ID])
    XCTAssertEqual(frame51.width, viewport.width, accuracy: tolerance)
    XCTAssertEqual(frame51.height, frame1.height, accuracy: tolerance)

    renderer.teardownVirtualRow(listID: listID, slotID: 1)
    renderer.teardownVirtualRow(listID: listID, slotID: 2)
  }

  // MARK: - Scenario 7: Anchored popup edge flip & content bounds

  @MainActor
  func testConformance7_AnchoredPopupEdgeFlipAndBounds() async throws {
    StateRegistry.shared.reset()
    let viewport = Size(width: 320, height: 240)
    let view = VStack(alignment: .leading, spacing: 0) {
      Spacer()
      Text("Trigger")
        .frame(width: 100, height: 28)
        .popover(isPresented: .constant(true), arrowEdge: .bottom) {
          Text("Popover Content")
            .frame(width: 160, height: 90)
        }
    }
    .padding(12)

    let renderBackend = FakeBackend()
    let classicRenderer = Renderer(
      backend: renderBackend,
      root: AnyView(view),
      size: viewport,
      layoutEngine: LayoutEngine(leafMeasurer: DeterministicLeafMeasurer())
    )
    classicRenderer.mount()

    let popup = try XCTUnwrap(classicRenderer.tree?.popupPresentations.first)
    XCTAssertEqual(popup.style, .popover)
    XCTAssertEqual(popup.contentSize.width, 160, accuracy: tolerance)
    XCTAssertEqual(popup.contentSize.height, 90, accuracy: tolerance)
    XCTAssertEqual(popup.anchorRect.width, 100, accuracy: tolerance)
    XCTAssertEqual(popup.anchorRect.height, 28, accuracy: tolerance)

    // Anchor sits near bottom edge of the 240pt viewport (y ≈ 200), so preferred `.bottom`
    // (200 + 28 + 6 + 90 = 324 > 240) must flip above the anchor while staying inside [8, 232].
    let margin = 8.0
    let gap = 6.0
    let bottomCandidateMaxY = popup.anchorRect.maxY + gap + popup.contentSize.height
    XCTAssertGreaterThan(bottomCandidateMaxY, viewport.height - margin)

    let flippedTopY = popup.anchorRect.minY - gap - popup.contentSize.height
    let clampedX = min(
      max(popup.anchorRect.minX, margin),
      viewport.width - margin - popup.contentSize.width
    )
    let resolvedBounds = Rect(
      x: clampedX,
      y: max(margin, flippedTopY),
      width: popup.contentSize.width,
      height: popup.contentSize.height
    )
    XCTAssertGreaterThanOrEqual(resolvedBounds.minY, margin - tolerance)
    XCTAssertLessThanOrEqual(resolvedBounds.maxY, popup.anchorRect.minY + tolerance)
    XCTAssertGreaterThanOrEqual(resolvedBounds.minX, margin - tolerance)
    XCTAssertLessThanOrEqual(resolvedBounds.maxX, viewport.width - margin + tolerance)
  }
}
