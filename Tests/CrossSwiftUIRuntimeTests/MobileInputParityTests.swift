import Foundation
import XCTest
@testable import CrossSwiftUIRuntime

/// Models a desktop Pango/GTK leaf measurer where a 17pt system font reports a
/// 24pt natural line box for native editors (matching real Linux-mobile host
/// metrics) while static text labels use calibrated line boxes.
private final class HostLineHeightLeafMeasurer: LeafMeasurer {
  private let fallback = DeterministicLeafMeasurer()

  func editorLineHeight(for font: Font?) -> Double {
    let pt = Double((font ?? .body).size)
    switch Int(pt.rounded()) {
    case 13: return 18.0
    case 15: return 21.0
    case 17: return 24.0
    case 19: return 27.0
    default: return (pt * 1.41).rounded()
    }
  }

  private func labelLineHeight(for font: Font?) -> Double {
    let request = TextMeasureRequest(text: "A", font: font)
    return request.desktopLineHeight ?? editorLineHeight(for: font)
  }

  private func charAdvance(for font: Font?) -> Double {
    max(5.0, Double((font ?? .body).size) * 0.52)
  }

  private func wrappedLineCount(
    text: String,
    font: Font?,
    maxWidth: Double?,
    lineLimit: Int?
  ) -> Int {
    let sample = text.isEmpty ? " " : text
    let paragraphs = sample.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let advance = charAdvance(for: font)
    var count = 0
    for paragraph in paragraphs {
      guard let maxWidth, maxWidth > 0, lineLimit != 1 else {
        count += 1
        continue
      }
      let paragraphWidth = Double(paragraph.count) * advance
      if paragraphWidth <= maxWidth || paragraph.isEmpty {
        count += 1
      } else {
        count += max(1, Int(ceil(paragraphWidth / maxWidth)))
      }
    }
    let clamped = max(1, count)
    if let lineLimit, lineLimit > 0 {
      return min(clamped, lineLimit)
    }
    return clamped
  }

  func measureText(_ request: TextMeasureRequest) -> Size {
    let lines = wrappedLineCount(
      text: request.text,
      font: request.font,
      maxWidth: request.maxWidth,
      lineLimit: request.lineLimit
    )
    let advance = charAdvance(for: request.font)
    let naturalWidth = Double(request.text.count) * advance
    let width = request.maxWidth.map { min($0, naturalWidth) } ?? naturalWidth
    let height =
      Double(lines) * labelLineHeight(for: request.font)
      + Double(max(0, lines - 1)) * request.lineSpacing
    return Size(width: width, height: height)
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    let lineH = editorLineHeight(for: request.font)
    let sample = !request.label.isEmpty
      ? request.label
      : (!request.placeholder.isEmpty ? request.placeholder : " ")
    let advance = charAdvance(for: request.font)
    switch request.kind {
    case .textField, .secureField:
      let width = request.maxWidth ?? max(80.0, Double(sample.count) * advance)
      let height = request.isPlain ? lineH : max(lineH + 8.0, 24.0)
      return Size(width: width, height: height)
    case .textEditor:
      let width = request.maxWidth ?? max(80.0, Double(sample.count) * advance)
      if request.isPlain {
        let lines = wrappedLineCount(
          text: sample,
          font: request.font,
          maxWidth: width,
          lineLimit: nil
        )
        return Size(width: width, height: Double(lines) * lineH)
      }
      return Size(width: width, height: max(lineH * 3 + 8, lineH))
    default:
      return fallback.measureControl(request)
    }
  }

  func invalidateCaches() {
    fallback.invalidateCaches()
  }
}

private struct MultilineFocusAndGrowthHost: View {
  enum Field: Hashable { case title, summary }

  let maxSummaryHeight: CGFloat?
  let onTitleChange: (String) -> Void
  let onSummaryChange: (String) -> Void
  let onFocusChange: (Field?) -> Void
  let onSubmitSummary: () -> Void

  @State private var title = ""
  @State private var summary = ""
  @FocusState private var focused: Field?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      TextField("Title", text: $title)
        .textFieldStyle(.roundedBorder)
        .focused($focused, equals: .title)

      if let maxSummaryHeight {
        TextField("Summary", text: $summary, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .frame(maxHeight: maxSummaryHeight)
          .focused($focused, equals: .summary)
          .onSubmit(onSubmitSummary)
      } else {
        TextField("Summary", text: $summary, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .focused($focused, equals: .summary)
          .onSubmit(onSubmitSummary)
      }

      Spacer(minLength: 0)
    }
    .padding(.horizontal, 10)
    .onChange(of: title) { next in
      onTitleChange(next)
    }
    .onChange(of: summary) { next in
      onSummaryChange(next)
    }
    .onChange(of: focused) { next in
      onFocusChange(next)
    }
  }
}

private final class NonCoalescingParityBackend: RenderBackend {
  var environment: EnvironmentValues
  var tapHandler: ((NodeID) -> Void)?
  var needsRenderCommands: Bool { true }

  init(configure: (inout EnvironmentValues) -> Void) {
    var env = EnvironmentValues()
    configure(&env)
    self.environment = env
  }

  func perform(_ commands: [RenderCommand]) {}
}

final class MobileInputParityTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View,
    measurer: any LeafMeasurer,
    configure: (inout EnvironmentValues) -> Void,
    size: Size = Size(width: 152, height: 84)
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = measurer
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func rootFrame(_ id: NativeNodeID, _ backend: FakeNativeBackend) throws -> Rect {
    var result = try XCTUnwrap(backend.nodeFrames[id])
    var node = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(node) })?.key {
      if let bounds = backend.nodeFrames[parent] {
        result.origin.x += bounds.minX
        result.origin.y += bounds.minY
      }
      node = parent
    }
    return result
  }

  @MainActor
  private func parentID(of childID: NativeNodeID, in backend: FakeNativeBackend) -> NativeNodeID? {
    backend.childrenByParent.first(where: { $0.value.contains(childID) })?.key
  }

  @MainActor
  private func chromeContainerID(
    for textFieldID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> NativeNodeID? {
    guard let containerID = parentID(of: textFieldID, in: backend),
      let container = backend.liveNodes[containerID],
      container.kind == .container,
      container.props.background != nil,
      container.props.cornerRadius > 0,
      let children = backend.childrenByParent[containerID]
    else {
      return nil
    }
    if children == [textFieldID] {
      return containerID
    }
    if children.count == 2,
      children[0] == textFieldID,
      let overlay = backend.liveNodes[children[1]],
      overlay.kind == .text,
      !overlay.props.hitTesting
    {
      return containerID
    }
    return nil
  }

  @MainActor
  private func borderRing(
    for textFieldID: NativeNodeID,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps)? {
    guard let containerID = chromeContainerID(for: textFieldID, in: backend),
      let containerProps = backend.liveNodes[containerID]?.props,
      let parentOfContainer = parentID(of: containerID, in: backend),
      let siblings = backend.childrenByParent[parentOfContainer],
      let containerIdx = siblings.firstIndex(of: containerID),
      containerIdx + 1 < siblings.count
    else {
      return nil
    }
    let ringID = siblings[containerIdx + 1]
    guard let ringNode = backend.liveNodes[ringID],
      ringNode.kind == .shape,
      ringNode.props.shapeDrawing.box == .rounded(.continuous),
      ringNode.props.shapeDrawing.stroke == .inside,
      ringNode.props.borderWidth > 0,
      abs(ringNode.props.cornerRadius - containerProps.cornerRadius) < 0.01
    else {
      return nil
    }
    let containerFrame = try rootFrame(containerID, backend)
    let ringFrame = try rootFrame(ringID, backend)
    guard abs(ringFrame.minX - containerFrame.minX) < 0.01,
      abs(ringFrame.minY - containerFrame.minY) < 0.01,
      abs(ringFrame.width - containerFrame.width) < 0.01,
      abs(ringFrame.height - containerFrame.height) < 0.01
    else {
      return nil
    }
    return (ringID, ringNode.props)
  }

  @MainActor
  func testIOS27RoundedSingleLineFieldsMeasure132x34WithoutClippingOnHostLineHeights() async throws {
    let measurer = HostLineHeightLeafMeasurer()
    for scheme in [ColorScheme.light, .dark] {
      for isSecure in [false, true] {
        for initialText in ["", "Filled value"] {
          for isDisabled in [false, true] {
            let view = ZStack {
              if isSecure {
                SecureField("Signing key", text: .constant(initialText))
                  .textFieldStyle(.roundedBorder)
                  .disabled(isDisabled)
                  .frame(width: 132)
              } else {
                TextField("Title", text: .constant(initialText))
                  .textFieldStyle(.roundedBorder)
                  .disabled(isDisabled)
                  .frame(width: 132)
              }
            }
            .frame(width: 152, height: 84)

            let (renderer, backend) = mount(
              view,
              measurer: measurer,
              configure: { env in
                env.configureAppearance(.iOS27)
                env.colorScheme = scheme
              },
              size: Size(width: 152, height: 84)
            )
            defer { renderer.unmount() }

            let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
            let containerID = try XCTUnwrap(chromeContainerID(for: tfID, in: backend))
            let (ringID, ringProps) = try XCTUnwrap(try borderRing(for: tfID, in: backend))

            let containerFrame = try rootFrame(containerID, backend)
            let ringFrame = try rootFrame(ringID, backend)
            let editorFrame = try rootFrame(tfID, backend)

            XCTAssertEqual(containerFrame.width, 132.0, accuracy: 0.01)
            XCTAssertEqual(containerFrame.height, 34.0, accuracy: 0.01)
            XCTAssertEqual(ringFrame, containerFrame)
            XCTAssertEqual(ringProps.borderWidth, 0.5, accuracy: 0.01)

            // Native 17pt editor retains its full 24pt natural line height inside the 34pt box.
            XCTAssertGreaterThanOrEqual(editorFrame.height, 24.0 - 0.01)
            XCTAssertGreaterThanOrEqual(editorFrame.minY, containerFrame.minY + 4.0 - 0.01)
            XCTAssertLessThanOrEqual(editorFrame.maxY, containerFrame.maxY - 4.0 + 0.01)
          }
        }
      }
    }
  }

  @MainActor
  func testIOS27SingleLineLargeFontAndControlSizeScaleWithoutClipping() async throws {
    let measurer = HostLineHeightLeafMeasurer()

    // Explicit large font expands beyond 34pt rather than clipping text.
    let (largeRenderer, largeBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Headline", text: .constant("Large text"))
          .font(.system(size: 28))
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      },
      measurer: measurer,
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 240, height: 140)
    )
    defer { largeRenderer.unmount() }

    let largeTF = try XCTUnwrap(largeRenderer.firstNodeID(of: .textField))
    let largeContainer = try XCTUnwrap(chromeContainerID(for: largeTF, in: largeBackend))
    let largeContainerFrame = try rootFrame(largeContainer, largeBackend)
    let largeEditorFrame = try rootFrame(largeTF, largeBackend)
    let expected28LineH = measurer.editorLineHeight(for: .system(size: 28))
    XCTAssertGreaterThanOrEqual(largeEditorFrame.height, expected28LineH - 0.01)
    XCTAssertGreaterThan(largeContainerFrame.height, 34.0)
    XCTAssertLessThan(largeContainerFrame.height, 80.0)

    // ControlSize targets remain exact and strictly monotonic under host Pango line heights.
    let expectedHeights: [(ControlSize, Double)] = [
      (.mini, 24.0),
      (.small, 28.0),
      (.regular, 34.0),
      (.large, 40.0),
      (.extraLarge, 46.0),
    ]
    var observed: [Double] = []
    for (controlSize, expectedHeight) in expectedHeights {
      let (renderer, backend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField("Field", text: .constant("Sample"))
            .textFieldStyle(.roundedBorder)
            .controlSize(controlSize)
          Spacer(minLength: 0)
        },
        measurer: measurer,
        configure: { env in
          env.configureAppearance(.iOS27)
        },
        size: Size(width: 240, height: 140)
      )
      defer { renderer.unmount() }

      let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
      let containerID = try XCTUnwrap(chromeContainerID(for: tfID, in: backend))
      let containerFrame = try rootFrame(containerID, backend)
      let editorFrame = try rootFrame(tfID, backend)
      let font = backend.liveNodes[tfID]?.props.font
      XCTAssertEqual(containerFrame.height, expectedHeight, accuracy: 0.01)
      XCTAssertGreaterThanOrEqual(editorFrame.height, measurer.editorLineHeight(for: font) - 0.01)
      observed.append(containerFrame.height)
    }
    for i in 1..<observed.count {
      XCTAssertLessThan(observed[i - 1], observed[i])
    }
  }

  @MainActor
  func testIOS27VerticalMultilineFirstLineMeasures37Point33InsteadOf58UnderMaxHeight() async throws {
    let measurer = HostLineHeightLeafMeasurer()
    for scheme in [ColorScheme.light, .dark] {
      for initialText in ["", "Short"] {
        // Matches a fixed-slot cell hosting a vertical roundedBorder field capped by maxHeight: 58.
        let view = ZStack {
          TextField("Summary", text: .constant(initialText), axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .frame(width: 132)
            .frame(maxHeight: 58)
        }
        .frame(width: 152, height: 84)

        let (renderer, backend) = mount(
          view,
          measurer: measurer,
          configure: { env in
            env.configureAppearance(.iOS27)
            env.colorScheme = scheme
          },
          size: Size(width: 152, height: 84)
        )
        defer { renderer.unmount() }

        let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
        let containerID = try XCTUnwrap(chromeContainerID(for: tfID, in: backend))
        let (ringID, ringProps) = try XCTUnwrap(try borderRing(for: tfID, in: backend))
        let containerFrame = try rootFrame(containerID, backend)
        let ringFrame = try rootFrame(ringID, backend)
        let editorFrame = try rootFrame(tfID, backend)

        XCTAssertEqual(containerFrame.width, 132.0, accuracy: 0.01)
        XCTAssertEqual(containerFrame.height, 37.333333333333336, accuracy: 0.1)
        XCTAssertLessThan(containerFrame.height, 40.0, "First-line vertical field must not stretch to 58pt")
        XCTAssertEqual(ringFrame, containerFrame)
        XCTAssertEqual(ringProps.borderWidth, 0.5, accuracy: 0.01)

        // Editor retains full unclipped 24pt line height inside symmetric vertical padding.
        XCTAssertEqual(editorFrame.height, 24.0, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(editorFrame.minY, containerFrame.minY + 6.0)
        XCTAssertLessThanOrEqual(editorFrame.maxY, containerFrame.maxY - 6.0)
      }
    }

    // Standalone automatic vertical TextField also respects natural height instead of stretching to 58pt.
    let (autoRenderer, autoBackend) = mount(
      ZStack {
        TextField("Notes", text: .constant("Brief"), axis: .vertical)
          .frame(width: 132)
          .frame(maxHeight: 58)
      }
      .frame(width: 152, height: 84),
      measurer: measurer,
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 152, height: 84)
    )
    defer { autoRenderer.unmount() }

    let autoTF = try XCTUnwrap(autoRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(try rootFrame(autoTF, autoBackend).height, 24.0, accuracy: 0.01)
  }

  @MainActor
  func testIOS27VerticalMultilineAutoGrowsWithRealContentClampsAtMaxHeightAndShrinksBack() async throws {
    let measurer = HostLineHeightLeafMeasurer()

    // 1. Unconstrained vertical field grows line by line for explicit newlines and wrapped prose.
    var summaryUnconstrained = ""
    let (growRenderer, growBackend) = mount(
      MultilineFocusAndGrowthHost(
        maxSummaryHeight: nil,
        onTitleChange: { _ in },
        onSummaryChange: { summaryUnconstrained = $0 },
        onFocusChange: { _ in },
        onSubmitSummary: {}
      ),
      measurer: measurer,
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 152, height: 260)
    )
    defer { growRenderer.unmount() }

    let fields = growBackend.liveNodes.filter { $0.value.kind == .textField }
    let summaryTF = try XCTUnwrap(fields.first { $0.value.props.multiline }?.key)
    let summaryContainer = try XCTUnwrap(chromeContainerID(for: summaryTF, in: growBackend))

    let h1Empty = try rootFrame(summaryContainer, growBackend).height
    XCTAssertEqual(h1Empty, 37.333333333333336, accuracy: 0.1)

    growBackend.simulateText(summaryTF, "One")
    XCTAssertEqual(summaryUnconstrained, "One")
    let h1Filled = try rootFrame(summaryContainer, growBackend).height
    XCTAssertEqual(h1Filled, 37.333333333333336, accuracy: 0.1)

    growBackend.simulateText(summaryTF, "Line one\nLine two")
    let h2 = try rootFrame(summaryContainer, growBackend).height
    let editorH2 = try rootFrame(summaryTF, growBackend).height
    XCTAssertEqual(editorH2, 48.0, accuracy: 0.01)
    XCTAssertEqual(h2, 61.333333333333336, accuracy: 0.1)
    XCTAssertGreaterThan(h2, h1Filled + 20.0)

    growBackend.simulateText(summaryTF, "Line one\nLine two\nLine three")
    let h3 = try rootFrame(summaryContainer, growBackend).height
    let editorH3 = try rootFrame(summaryTF, growBackend).height
    XCTAssertEqual(editorH3, 72.0, accuracy: 0.01)
    XCTAssertEqual(h3, 85.333333333333336, accuracy: 0.1)
    XCTAssertGreaterThan(h3, h2 + 20.0)

    // Soft wrapping at 132pt width also grows beyond one line.
    growBackend.simulateText(summaryTF, "Long wrapped summary text spanning multiple lines automatically")
    let hWrapped = try rootFrame(summaryContainer, growBackend).height
    XCTAssertGreaterThan(hWrapped, h1Filled + 20.0)

    // Shrinking back to one line restores the first-line height while retaining editor identity.
    growBackend.simulateText(summaryTF, "Short")
    let hShrunk = try rootFrame(summaryContainer, growBackend).height
    XCTAssertEqual(hShrunk, 37.333333333333336, accuracy: 0.1)
    XCTAssertNotNil(growBackend.liveNodes[summaryTF])

    // 2. With .frame(maxHeight: 58), 1 line stays 37.33pt while multi-line content clamps cleanly at 58pt.
    let (cappedRenderer, cappedBackend) = mount(
      MultilineFocusAndGrowthHost(
        maxSummaryHeight: 58,
        onTitleChange: { _ in },
        onSummaryChange: { _ in },
        onFocusChange: { _ in },
        onSubmitSummary: {}
      ),
      measurer: measurer,
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 152, height: 220)
    )
    defer { cappedRenderer.unmount() }

    let cappedSummaryTF = try XCTUnwrap(
      cappedBackend.liveNodes.first { $0.value.kind == .textField && $0.value.props.multiline }?.key
    )
    let cappedContainer = try XCTUnwrap(chromeContainerID(for: cappedSummaryTF, in: cappedBackend))
    let (cappedRingID, _) = try XCTUnwrap(try borderRing(for: cappedSummaryTF, in: cappedBackend))

    XCTAssertEqual(try rootFrame(cappedContainer, cappedBackend).height, 37.333333333333336, accuracy: 0.1)

    cappedBackend.simulateText(cappedSummaryTF, "Line one\nLine two\nLine three")
    let cappedContainerFrame = try rootFrame(cappedContainer, cappedBackend)
    let cappedRingFrame = try rootFrame(cappedRingID, cappedBackend)
    XCTAssertEqual(cappedContainerFrame.height, 58.0, accuracy: 0.1)
    XCTAssertEqual(cappedRingFrame, cappedContainerFrame)
  }

  @MainActor
  func testIOS27SingleLineAndMultilineFocusRingFocusStateSubmitAndHitTesting() async throws {
    let measurer = HostLineHeightLeafMeasurer()
    var focusedField: MultilineFocusAndGrowthHost.Field? = nil
    var submitCount = 0

    let (renderer, backend) = mount(
      MultilineFocusAndGrowthHost(
        maxSummaryHeight: 58,
        onTitleChange: { _ in },
        onSummaryChange: { _ in },
        onFocusChange: { focusedField = $0 },
        onSubmitSummary: { submitCount += 1 }
      ),
      measurer: measurer,
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 152, height: 220)
    )
    defer { renderer.unmount() }

    let titleTF = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .textField && !$0.value.props.multiline }?.key
    )
    let summaryTF = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .textField && $0.value.props.multiline }?.key
    )

    let titleContainer = try XCTUnwrap(chromeContainerID(for: titleTF, in: backend))
    let summaryContainer = try XCTUnwrap(chromeContainerID(for: summaryTF, in: backend))
    let initialTitleFrame = try rootFrame(titleContainer, backend)
    let initialSummaryFrame = try rootFrame(summaryContainer, backend)
    XCTAssertEqual(initialTitleFrame.height, 34.0, accuracy: 0.01)
    XCTAssertEqual(initialSummaryFrame.height, 37.333333333333336, accuracy: 0.1)

    // Focusing single-line field updates @FocusState and ring stroke (0.5 -> 1.0) without moving frames.
    renderer.dispatchFocusChanged(titleTF, focused: true)
    XCTAssertEqual(focusedField, .title)
    XCTAssertEqual(backend.liveNodes[titleTF]?.props.focusRequested, true)
    XCTAssertEqual(try XCTUnwrap(try borderRing(for: titleTF, in: backend)).1.borderWidth, 1.0, accuracy: 0.01)
    XCTAssertEqual(try XCTUnwrap(try borderRing(for: summaryTF, in: backend)).1.borderWidth, 0.5, accuracy: 0.01)
    XCTAssertEqual(try rootFrame(titleContainer, backend), initialTitleFrame)

    // Moving focus to multiline field routes through .customLayout cleanly and activates its ring + submit.
    renderer.dispatchFocusChanged(titleTF, focused: false)
    renderer.dispatchFocusChanged(summaryTF, focused: true)
    XCTAssertEqual(focusedField, .summary)
    XCTAssertEqual(backend.liveNodes[titleTF]?.props.focusRequested, false)
    XCTAssertEqual(backend.liveNodes[summaryTF]?.props.focusRequested, true)
    XCTAssertEqual(try XCTUnwrap(try borderRing(for: titleTF, in: backend)).1.borderWidth, 0.5, accuracy: 0.01)
    XCTAssertEqual(try XCTUnwrap(try borderRing(for: summaryTF, in: backend)).1.borderWidth, 1.0, accuracy: 0.01)
    XCTAssertEqual(try rootFrame(summaryContainer, backend), initialSummaryFrame)

    backend.simulateSubmit(summaryTF)
    XCTAssertEqual(submitCount, 1)

    renderer.dispatchFocusChanged(summaryTF, focused: false)
    XCTAssertNil(focusedField)
    XCTAssertEqual(try XCTUnwrap(try borderRing(for: summaryTF, in: backend)).1.borderWidth, 0.5, accuracy: 0.01)

    // Non-coalescing Element tree hit testing passes through placeholder onto the multiline editor.
    let rawBackend = NonCoalescingParityBackend { env in
      env.configureAppearance(.iOS27)
    }
    let rawRenderer = Renderer(
      backend: rawBackend,
      root: AnyView(
        ZStack {
          TextField("Summary", text: .constant(""), axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .frame(width: 132)
            .frame(maxHeight: 58)
        }
        .frame(width: 152, height: 84)
      ),
      size: Size(width: 152, height: 84),
      layoutEngine: LayoutEngine(leafMeasurer: measurer)
    )
    rawRenderer.mount()
    defer { rawRenderer.unmount() }

    func firstElement(in node: Element, matching predicate: (Element) -> Bool) -> Element? {
      if predicate(node) { return node }
      for child in node.children {
        if let found = firstElement(in: child, matching: predicate) { return found }
      }
      return nil
    }

    let rootTree = try XCTUnwrap(rawRenderer.tree)
    let editorEl = try XCTUnwrap(firstElement(in: rootTree) { $0.kind == .textField })
    let hitPoint = Point(x: editorEl.frame.minX + 10, y: editorEl.frame.minY + 10)
    let hits = PointerGestureArbiter().hitTest(rootTree, at: hitPoint)
    XCTAssertEqual(hits.first?.id, editorEl.id)
  }

  @MainActor
  func testOtherPlatformsAndTextEditorBehaviorRemainUnchanged() async throws {
    let measurer = HostLineHeightLeafMeasurer()

    // 1. TextEditor under explicit .iOS27 continues filling its explicit 56pt height.
    let (editorRenderer, editorBackend) = mount(
      ZStack {
        TextEditor(text: .constant(""))
          .frame(width: 132, height: 56)
      }
      .frame(width: 152, height: 84),
      measurer: measurer,
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 152, height: 84)
    )
    defer { editorRenderer.unmount() }

    let editorTF = try XCTUnwrap(editorRenderer.firstNodeID(of: .textField))
    let editorFrame = try rootFrame(editorTF, editorBackend)
    // 56pt total minus 6pt top/bottom editorContentInsets = 44pt editor height.
    XCTAssertEqual(editorFrame.height, 44.0, accuracy: 0.5)

    // 2. macOS 27 desktop keeps 13pt font, 6pt radius, direct parent 1pt border, no overlay ring, and native placeholder.
    let (macRenderer, macBackend) = mount(
      VStack(alignment: .leading, spacing: 8) {
        TextField("Username", text: .constant(""))
          .textFieldStyle(.roundedBorder)
        TextField("Notes", text: .constant("Draft"), axis: .vertical)
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      }
      .frame(width: 132),
      measurer: measurer,
      configure: { env in
        env.configureAppearance(.macOS27)
      },
      size: Size(width: 152, height: 140)
    )
    defer { macRenderer.unmount() }

    let macFields = macBackend.liveNodes.filter { $0.value.kind == .textField }
    let macSingle = try XCTUnwrap(macFields.first { !$0.value.props.multiline })
    XCTAssertEqual(macSingle.value.props.font?.size, 13)
    XCTAssertEqual(macSingle.value.props.placeholder, "Username")
    let macContainer = try XCTUnwrap(chromeContainerID(for: macSingle.key, in: macBackend))
    let macContainerProps = try XCTUnwrap(macBackend.liveNodes[macContainer]?.props)
    XCTAssertEqual(macContainerProps.cornerRadius, 6.0, accuracy: 0.01)
    XCTAssertEqual(macContainerProps.borderWidth, 1.0, accuracy: 0.01)
    XCTAssertNil(try borderRing(for: macSingle.key, in: macBackend))

    // 3. Unconfigured environment and native mobile takeover preserve legacy native behavior.
    for nativeTakeover in [false, true] {
      let (legacyRenderer, legacyBackend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField("Legacy", text: .constant("Value"))
            .textFieldStyle(.roundedBorder)
          Spacer(minLength: 0)
        },
        measurer: measurer,
        configure: { env in
          if nativeTakeover {
            env.configureHostAppearance(
              default: .iOS27,
              processEnvironment: [:],
              disablesNativeControlOverrides: false
            )
          }
        },
        size: Size(width: 152, height: 84)
      )
      defer { legacyRenderer.unmount() }

      let legacyTF = try XCTUnwrap(legacyRenderer.firstNodeID(of: .textField))
      let legacyProps = try XCTUnwrap(legacyBackend.liveNodes[legacyTF]?.props)
      XCTAssertFalse(legacyProps.plainTextField)
      XCTAssertNil(legacyProps.font)
      XCTAssertNil(try borderRing(for: legacyTF, in: legacyBackend))
    }
  }
}
