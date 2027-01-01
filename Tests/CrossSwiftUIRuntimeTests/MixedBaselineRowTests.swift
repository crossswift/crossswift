@testable import CrossSwiftUIRuntime
import XCTest

final class MixedBaselineRowTests: XCTestCase {
  private final class DesktopLineBoxMeasurer: LeafMeasurer {
    func measureText(_ request: TextMeasureRequest) -> Size {
      let charWidth = max(6.0, Double((request.font ?? .body).size) * 0.55)
      let explicitLines = request.text.split(separator: "\n", omittingEmptySubsequences: false)
      if let lineHeight = request.desktopLineHeight {
        let naturalWidth = Double(request.text.count) * charWidth
        if let maxWidth = request.maxWidth, request.lineLimit != 1, maxWidth > 0, naturalWidth > maxWidth {
          return Size(width: maxWidth, height: lineHeight * 2)
        }
        return Size(width: naturalWidth, height: lineHeight)
      }
      let unit = max(12.0, Double((request.font ?? .body).size) * 1.25)
      let widest = explicitLines.map { Double($0.count) * charWidth }.max() ?? 0
      return Size(width: widest, height: unit * Double(max(1, explicitLines.count)))
    }

    func measureControl(_ request: ControlMeasureRequest) -> Size {
      Size(width: 60, height: 24)
    }

    func invalidateCaches() {}
  }

  private func makeText(
    _ text: String,
    font: Font,
    id: Int = 0,
    tracking: Double = 0,
    runs: [NativeTextRun] = []
  ) -> Element {
    var props = NodeProps()
    props.text = text
    props.font = font
    props.tracking = tracking
    props.textRuns = runs
    return Element(id: NodeID(rawValue: id), kind: .text, props: props)
  }

  private func makeBaselineHStack(
    alignment: VerticalAlignment,
    children: [Element],
    id: Int = 100
  ) -> Element {
    var props = NodeProps()
    props.verticalAlignment = alignment
    props.spacing = 8
    return Element(id: NodeID(rawValue: id), kind: .container(.horizontal), props: props, children: children)
  }

  private func flags(_ root: Element) -> [Bool] {
    let result = NativeNodeCoalescer.coalesceEngineLayoutRoot(root)
    return result.root.children.filter { $0.kind == .text }.map { $0.props.isMixedSizeBaselineText }
  }

  func testMixedSizeSingleLineBaselineRowsMarkBothTextsAndPropagateToCoalescedProps() {
    let engine = LayoutEngine(leafMeasurer: DesktopLineBoxMeasurer())
    for alignment in [VerticalAlignment.firstTextBaseline, .lastTextBaseline] {
      var root = makeBaselineHStack(
        alignment: alignment,
        children: [
          makeText("H small", font: .system(size: 11), id: 1),
          makeText("H large", font: .system(size: 24), id: 2),
        ]
      )
      engine.layout(root: &root, in: Size(width: 300, height: 60))
      XCTAssertEqual(flags(root), [true, true])
    }
  }

  func testReusedTextDoesNotCarryItsFormerRowsBaseline() {
    let cache = NativeNodeCoalescer.CoalesceCache()
    let engine = LayoutEngine(leafMeasurer: DesktopLineBoxMeasurer())
    var row = makeBaselineHStack(alignment: .firstTextBaseline, children: [
      makeText("One", font: .system(size: 12), id: 1),
      makeText("Two", font: .system(size: 20), id: 2),
    ])
    engine.layout(root: &row, in: Size(width: 300, height: 60))
    for guide in [VerticalAlignment.firstTextBaseline, .center, .lastTextBaseline] {
      row.props.verticalAlignment = guide
      let nodes = NativeNodeCoalescer.coalesceEngineLayoutRoot(row, cache: cache).root.children
      XCTAssertEqual(nodes.map { $0.props.isMixedSizeBaselineText }, [guide != .center, guide != .center])
      if guide == .center {
        XCTAssertTrue(nodes.allSatisfy { $0.coalescedToken != 0 })
      }
      for i in row.children.indices { row.children[i].reusesLayout = true }
    }
  }

  func testSameSizeAndNonBaselineRowsDoNotMarkTexts() {
    let engine = LayoutEngine(leafMeasurer: DesktopLineBoxMeasurer())

    var sameSize = makeBaselineHStack(
      alignment: .firstTextBaseline,
      children: [
        makeText("Alpha", font: .system(size: 13), id: 1),
        makeText("Beta", font: .system(size: 13), id: 2),
      ]
    )
    engine.layout(root: &sameSize, in: Size(width: 300, height: 60))
    XCTAssertEqual(flags(sameSize), [false, false])

    var centered = makeBaselineHStack(
      alignment: .center,
      children: [
        makeText("Small", font: .system(size: 11), id: 3),
        makeText("Large", font: .system(size: 24), id: 4),
      ]
    )
    engine.layout(root: &centered, in: Size(width: 300, height: 60))
    XCTAssertEqual(flags(centered), [false, false])
  }

  func testTwoLineExplicitGuidesAndNonSystemFontsAreExcluded() {
    let engine = LayoutEngine(leafMeasurer: DesktopLineBoxMeasurer())

    var explicitNewline = makeBaselineHStack(
      alignment: .firstTextBaseline,
      children: [
        makeText("Line 1\nLine 2", font: .system(size: 11), id: 1),
        makeText("Large", font: .system(size: 24), id: 2),
      ]
    )
    engine.layout(root: &explicitNewline, in: Size(width: 300, height: 80))
    XCTAssertEqual(flags(explicitNewline), [false, false])

    var frameProps = NodeProps()
    frameProps.frameWidth = 40
    let wrappedChild = Element(
      id: NodeID(rawValue: 10),
      kind: .frame,
      props: frameProps,
      children: [makeText("Wraps onto two lines", font: .system(size: 11), id: 11)]
    )
    var wrappedRow = makeBaselineHStack(
      alignment: .firstTextBaseline,
      children: [wrappedChild, makeText("Large", font: .system(size: 24), id: 12)]
    )
    engine.layout(root: &wrappedRow, in: Size(width: 300, height: 80))
    XCTAssertEqual(flags(wrappedRow), [false, false])

    var guidedSmall = makeText("Small", font: .system(size: 11), id: 20)
    guidedSmall.verticalGuides[.firstTextBaseline] = { d in d[.firstTextBaseline] - 2 }
    var guidedRow = makeBaselineHStack(
      alignment: .firstTextBaseline,
      children: [guidedSmall, makeText("Large", font: .system(size: 24), id: 21)]
    )
    engine.layout(root: &guidedRow, in: Size(width: 300, height: 60))
    XCTAssertEqual(flags(guidedRow), [false, false])

    var customFontRow = makeBaselineHStack(
      alignment: .firstTextBaseline,
      children: [
        makeText("Small", font: .custom("Georgia", size: 11), id: 30),
        makeText("Large", font: .system(size: 24), id: 31),
      ]
    )
    engine.layout(root: &customFontRow, in: Size(width: 300, height: 60))
    XCTAssertEqual(flags(customFontRow), [false, false])
  }

  func testChangedFieldsReportsTextWhenMixedBaselineFlagChanges() {
    var before = NativeNodeProps()
    before.text = "H"
    before.font = .system(size: 11)
    var after = before
    after.isMixedSizeBaselineText = true
    XCTAssertTrue(after.changedFields(from: before).contains(.text))
  }

  func testChangedFieldsReportsTextWhenComposedTextRoleChanges() {
    var before = NativeNodeProps()
    before.text = "Code"
    before.font = .system(size: 12)
    var after = before
    after.composedTextRole = .labeledContentLabel
    XCTAssertTrue(after.changedFields(from: before).contains(.text))
  }

  func testHierarchicalTextVStackMarksSmallerDescriptionsOnly() {
    let engine = LayoutEngine()
    var vstack = Element(
      kind: .container(.vertical),
      props: {
        var p = NodeProps()
        p.spacing = 4
        return p
      }(),
      children: [
        makeText("Heading", font: .system(size: 15, weight: .semibold), id: 101),
        makeText("Description", font: .system(size: 12), id: 102),
      ]
    )
    engine.layout(root: &vstack, in: Size(width: 240, height: 60))
    let coalesced = NativeNodeCoalescer.coalesceEngineLayoutRoot(
      vstack,
      viewportSize: Size(width: 240, height: 60),
      colorScheme: .light
    )
    let roles = coalesced.root.children.filter { $0.kind == .text }.map { $0.props.composedTextRole }
    XCTAssertEqual(roles, [.none, .hierarchicalDescription])

    // Same-size VStack texts remain unmarked.
    var sameSizeStack = Element(
      kind: .container(.vertical),
      children: [
        makeText("Line 1", font: .system(size: 12), id: 103),
        makeText("Line 2", font: .system(size: 12), id: 104),
      ]
    )
    engine.layout(root: &sameSizeStack, in: Size(width: 240, height: 60))
    let sameCoalesced = NativeNodeCoalescer.coalesceEngineLayoutRoot(
      sameSizeStack,
      viewportSize: Size(width: 240, height: 60),
      colorScheme: .light
    )
    XCTAssertEqual(
      sameCoalesced.root.children.filter { $0.kind == .text }.map { $0.props.composedTextRole },
      [.none, .none]
    )
  }

  @MainActor
  func testLabeledContentMarksOnlySelectableRegularSingleLinePairs() async throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    let view = VStack(alignment: .leading, spacing: 8) {
      LabeledContent("Key") {
        Text(verbatim: "gypq").textSelection(.enabled).lineLimit(1)
      }
      LabeledContent("Token") {
        Text(verbatim: "ab-90").textSelection(.enabled)
      }
      LabeledContent("Target", value: "macOS")
      LabeledContent("Status") {
        Text(verbatim: "Ready").fontWeight(.semibold).textSelection(.enabled)
      }
    }
    .font(.system(size: 12))

    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: Size(width: 240, height: 120))
    renderer.mount()
    defer { renderer.unmount() }

    func role(for text: String) throws -> ComposedTextRole {
      let node = try XCTUnwrap(backend.liveNodes.values.first {
        $0.kind == .text && $0.props.text == text
      })
      return node.props.composedTextRole
    }

    XCTAssertEqual(try role(for: "Key"), .labeledContentLabel)
    XCTAssertEqual(try role(for: "gypq"), .labeledContentValue)
    XCTAssertEqual(try role(for: "Token"), .labeledContentLabel)
    XCTAssertEqual(try role(for: "ab-90"), .labeledContentValue)
    XCTAssertEqual(try role(for: "Target"), .none)
    XCTAssertEqual(try role(for: "macOS"), .none)
    XCTAssertEqual(try role(for: "Status"), .none)
    XCTAssertEqual(try role(for: "Ready"), .none)
  }
}
