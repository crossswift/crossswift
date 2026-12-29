import XCTest
@testable import CrossSwiftUIRuntime

private enum PlanTier: String, CaseIterable, Hashable {
  case standard = "Std"
  case pro = "Pro"
  case max = "Max"
}

private struct StatefulSegmentedHost<Selection: Hashable, Content: View>: View {
  @State private var selection: Selection
  let onSelectionChange: (Selection) -> Void
  let content: (Binding<Selection>) -> Content

  init(
    initial: Selection,
    onSelectionChange: @escaping (Selection) -> Void = { _ in },
    @ViewBuilder content: @escaping (Binding<Selection>) -> Content
  ) {
    self._selection = State(initialValue: initial)
    self.onSelectionChange = onSelectionChange
    self.content = content
  }

  var body: some View {
    let binding = Binding<Selection>(
      get: { selection },
      set: { next in
        selection = next
        onSelectionChange(next)
      }
    )
    content(binding)
  }
}

private final class SegmentedTestRenderBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var transactionHandler: ((() -> Void) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()
  var needsRenderCommands: Bool { false }
  func perform(_ commands: [RenderCommand]) {}
}

final class SegmentedPickerAppearanceTests: XCTestCase {
  @MainActor
  private func mountNative(
    _ view: some View,
    size: Size = Size(width: 152, height: 84),
    configure: (inout EnvironmentValues) -> Void
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func rootFrame(_ id: NativeNodeID, in backend: FakeNativeBackend) throws -> Rect {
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
  private func clickCenter(
    of id: NativeNodeID,
    in renderer: NativeRenderer,
    backend: FakeNativeBackend,
    timestamp: Double = 1
  ) throws {
    let rect = try rootFrame(id, in: backend)
    let point = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.08))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func descendants(
    of parentID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [(NativeNodeID, NativeNodeKind, NativeNodeProps)] {
    var result: [(NativeNodeID, NativeNodeKind, NativeNodeProps)] = []
    var stack = backend.childrenByParent[parentID] ?? []
    while let current = stack.popLast() {
      if let entry = backend.liveNodes[current] {
        result.append((current, entry.kind, entry.props))
        stack.append(contentsOf: backend.childrenByParent[current] ?? [])
      }
    }
    return result
  }

  @MainActor
  private func findSegmentButton(
    _ title: String,
    in backend: FakeNativeBackend
  ) -> (NativeNodeID, NativeNodeProps)? {
    backend.liveNodes.first { $0.value.kind == .button && $0.value.props.accessibilityLabel == title }
      .map { ($0.key, $0.value.props) }
  }

  @MainActor
  private func findTrackShape(
    in backend: FakeNativeBackend,
    expectedHeight: Double = 32
  ) -> (NativeNodeID, NativeNodeProps, Rect)? {
    for (id, entry) in backend.liveNodes where entry.kind == .shape {
      guard let rect = try? rootFrame(id, in: backend) else { continue }
      if abs(rect.height - expectedHeight) < 0.5
        && abs(entry.props.cornerRadius - expectedHeight * 0.5) < 0.5
        && (entry.props.background?.opacity ?? 0) > 0.1
      {
        return (id, entry.props, rect)
      }
    }
    return nil
  }

  @MainActor
  private func findThumbShape(
    under buttonID: NativeNodeID,
    in backend: FakeNativeBackend,
    expectedHeight: Double = 28
  ) -> (NativeNodeID, NativeNodeProps, Rect)? {
    for (id, kind, props) in descendants(of: buttonID, in: backend) where kind == .shape {
      guard let rect = try? rootFrame(id, in: backend) else { continue }
      if abs(rect.height - expectedHeight) < 0.5
        && abs(props.cornerRadius - expectedHeight * 0.5) < 0.5
        && (props.background?.opacity ?? 0) > 0.1
      {
        return (id, props, rect)
      }
    }
    return nil
  }

  @MainActor
  private func findDividerShapes(
    under buttonID: NativeNodeID,
    in backend: FakeNativeBackend,
    expectedHeight: Double = 14
  ) -> [(NativeNodeID, NativeNodeProps, Rect)] {
    descendants(of: buttonID, in: backend).compactMap { id, kind, props in
      guard kind == .shape, let rect = try? rootFrame(id, in: backend) else { return nil }
      guard abs(rect.width - 1) < 0.5 && abs(rect.height - expectedHeight) < 0.5 else {
        return nil
      }
      return (id, props, rect)
    }
  }

  private func findSemantic(_ kind: String, in element: Element?) -> Element? {
    guard let element else { return nil }
    if element.props.semanticControl?.kind == kind { return element }
    for child in element.children {
      if let found = findSemantic(kind, in: child) { return found }
    }
    return nil
  }

  private func collectElements(_ element: Element?, matching: (Element) -> Bool) -> [Element] {
    guard let element else { return [] }
    var out: [Element] = []
    if matching(element) { out.append(element) }
    for child in element.children {
      out.append(contentsOf: collectElements(child, matching: matching))
    }
    return out
  }

  private func assertColor(
    _ actual: Color?,
    matchesHex hex: UInt32,
    in env: EnvironmentValues,
    expectedOpacity: Double? = nil,
    accuracy: Double = 0.01,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let color = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    let expected = Color(hex: hex).resolve(in: env)
    XCTAssertEqual(Double(color.red), Double(expected.red), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.green), Double(expected.green), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.blue), Double(expected.blue), accuracy: accuracy, file: file, line: line)
    if let expectedOpacity {
      XCTAssertEqual(Double(color.opacity), expectedOpacity, accuracy: accuracy, file: file, line: line)
    }
  }

  @MainActor
  func testIOS27SegmentedPickerGeometryColorsDividersAndShadowInLightAndDark() async throws {
    let options = ["Std", "Pro", "Max"]

    for scheme in [ColorScheme.light, .dark] {
      for selectedIdx in options.indices {
        let selectedTitle = options[selectedIdx]
        let view = ZStack {
          Color.clear
          Picker("Mode", selection: .constant(selectedTitle)) {
            ForEach(options, id: \.self) { option in
              Text(verbatim: option).tag(option)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .padding(.horizontal, 8)
        }
        .frame(width: 152, height: 84, alignment: .center)

        let (renderer, backend) = mountNative(view, size: Size(width: 152, height: 84)) { env in
          env.configureHostAppearance(
            default: .macOS27,
            processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
          )
          env.colorScheme = scheme
        }
        defer { renderer.unmount() }

        // Capsule track: 136 x 32 pt centered in 152 x 84 cell, radius 16, zero border stroke.
        let track = try XCTUnwrap(findTrackShape(in: backend), "Missing track for \(selectedTitle) (\(scheme))")
        XCTAssertEqual(track.2.width, 136, accuracy: 0.5)
        XCTAssertEqual(track.2.height, 32, accuracy: 0.5)
        XCTAssertEqual(track.2.minX + track.2.width * 0.5, 76, accuracy: 0.5)
        XCTAssertEqual(track.2.minY + track.2.height * 0.5, 42, accuracy: 0.5)
        XCTAssertEqual(track.1.cornerRadius, 16, accuracy: 0.5)
        XCTAssertEqual(track.1.borderWidth, 0, accuracy: 0.01)
        try assertColor(
          track.1.background,
          matchesHex: scheme == .dark ? 0x252528 : 0xEFEFF0,
          in: backend.environment,
          expectedOpacity: 1.0
        )

        // Verify all 3 segments share equal width (132 / 3 = 44pt), 13pt labels, thumb capsule, and hairline divider rules.
        var previousMaxX = track.2.minX
        for (idx, option) in options.enumerated() {
          let button = try XCTUnwrap(findSegmentButton(option, in: backend))
          let btnFrame = try rootFrame(button.0, in: backend)
          XCTAssertEqual(btnFrame.width, 44, accuracy: 0.5)
          XCTAssertEqual(btnFrame.height, 28, accuracy: 0.5)
          XCTAssertEqual(btnFrame.minY - track.2.minY, 2, accuracy: 0.5)
          XCTAssertGreaterThanOrEqual(btnFrame.minX, previousMaxX - 0.5)
          previousMaxX = btnFrame.maxX

          let textNode = try XCTUnwrap(descendants(of: button.0, in: backend).first {
            $0.1 == .text && $0.2.text == option
          })
          XCTAssertEqual(textNode.2.font?.size, 13)
          XCTAssertEqual(textNode.2.font?.weight, idx == selectedIdx ? .semibold : .medium)
          try assertColor(
            textNode.2.foreground,
            matchesHex: scheme == .dark ? 0xFFFFFF : 0x000000,
            in: backend.environment,
            expectedOpacity: 1.0
          )

          let thumb = findThumbShape(under: button.0, in: backend)
          if idx == selectedIdx {
            let selectedThumb = try XCTUnwrap(thumb, "Selected segment \(option) missing thumb pill")
            XCTAssertEqual(selectedThumb.2.width, 44, accuracy: 0.5)
            XCTAssertEqual(selectedThumb.2.height, 28, accuracy: 0.5)
            XCTAssertEqual(selectedThumb.1.cornerRadius, 14, accuracy: 0.5)
            XCTAssertFalse(selectedThumb.1.hitTesting)
            try assertColor(
              selectedThumb.1.background,
              matchesHex: scheme == .dark ? 0x636366 : 0xFFFFFF,
              in: backend.environment,
              expectedOpacity: 1.0
            )
            XCTAssertGreaterThan(selectedThumb.1.shadowRadius, 0.5)
            let resolvedShadow = try XCTUnwrap(selectedThumb.1.shadowColor).resolve(in: backend.environment)
            XCTAssertGreaterThan(Double(resolvedShadow.opacity), 0.05)
          } else {
            XCTAssertNil(thumb, "Unselected segment \(option) must not draw thumb pill")
          }

          let dividers = findDividerShapes(under: button.0, in: backend)
          let expectsDivider = idx + 1 < options.count && idx != selectedIdx && idx + 1 != selectedIdx
          XCTAssertEqual(dividers.count, expectsDivider ? 1 : 0, "Divider mismatch at idx=\(idx), selected=\(selectedIdx)")
          if let divider = dividers.first {
            XCTAssertFalse(divider.1.hitTesting)
            let resolvedDivider = try XCTUnwrap(divider.1.background).resolve(in: backend.environment)
            XCTAssertGreaterThan(Double(resolvedDivider.opacity), 0.15)
          }
        }
      }
    }

    // Two-option tinted segmented picker keeps neutral iOS capsule styling and shows zero middle dividers.
    let (twoRenderer, twoBackend) = mountNative(
      ZStack {
        Color.clear
        Picker("Theme", selection: .constant("Dark")) {
          Text("Light").tag("Light")
          Text("Dark").tag("Dark")
        }
        .pickerStyle(.segmented)
        .tint(.blue)
        .labelsHidden()
        .padding(.horizontal, 8)
      }
      .frame(width: 152, height: 84, alignment: .center),
      size: Size(width: 152, height: 84)
    ) { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .light
    }
    defer { twoRenderer.unmount() }

    let lightBtn = try XCTUnwrap(findSegmentButton("Light", in: twoBackend))
    let darkBtn = try XCTUnwrap(findSegmentButton("Dark", in: twoBackend))
    XCTAssertEqual(try rootFrame(lightBtn.0, in: twoBackend).width, 66, accuracy: 0.5)
    XCTAssertEqual(try rootFrame(darkBtn.0, in: twoBackend).width, 66, accuracy: 0.5)
    XCTAssertTrue(findDividerShapes(under: lightBtn.0, in: twoBackend).isEmpty)
    XCTAssertTrue(findDividerShapes(under: darkBtn.0, in: twoBackend).isEmpty)
    let darkThumb = try XCTUnwrap(findThumbShape(under: darkBtn.0, in: twoBackend))
    try assertColor(darkThumb.1.background, matchesHex: 0xFFFFFF, in: twoBackend.environment, expectedOpacity: 1.0)
  }

  @MainActor
  func testIOS27SegmentedPickerDisabledOnlyAttenuatesInkAndFillsAndBlocksAllInput() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var observed: PlanTier = .pro
      let view = StatefulSegmentedHost(initial: PlanTier.pro, onSelectionChange: { observed = $0 }) { selection in
        ZStack {
          Color.clear
          Picker("Mode", selection: selection) {
            ForEach(PlanTier.allCases, id: \.self) { tier in
              Text(verbatim: tier.rawValue).tag(tier)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .padding(.horizontal, 8)
          .disabled(true)
        }
        .frame(width: 152, height: 84, alignment: .center)
      }

      let (renderer, backend) = mountNative(view, size: Size(width: 152, height: 84)) { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = scheme
      }
      defer { renderer.unmount() }

      let track = try XCTUnwrap(findTrackShape(in: backend))
      let stdBtn = try XCTUnwrap(findSegmentButton("Std", in: backend))
      let proBtn = try XCTUnwrap(findSegmentButton("Pro", in: backend))
      let maxBtn = try XCTUnwrap(findSegmentButton("Max", in: backend))
      let proThumb = try XCTUnwrap(findThumbShape(under: proBtn.0, in: backend))
      let proText = try XCTUnwrap(descendants(of: proBtn.0, in: backend).first {
        $0.1 == .text && $0.2.text == "Pro"
      })

      // Disabled must NOT blanket-dim buttons via PlainButtonStyle or wrapper opacity;
      // only track fill, thumb fill, shadow, and text ink are attenuated.
      XCTAssertFalse(stdBtn.1.enabled)
      XCTAssertFalse(proBtn.1.enabled)
      XCTAssertFalse(stdBtn.1.focusable)
      XCTAssertEqual(proBtn.1.opacity, 1.0, accuracy: 0.001)
      XCTAssertEqual(track.1.opacity, 1.0, accuracy: 0.001)
      XCTAssertEqual(proThumb.1.opacity, 1.0, accuracy: 0.001)

      try assertColor(
        track.1.background,
        matchesHex: scheme == .dark ? 0x252528 : 0xEFEFF0,
        in: backend.environment,
        expectedOpacity: 0.65
      )
      try assertColor(
        proThumb.1.background,
        matchesHex: scheme == .dark ? 0x636366 : 0xFFFFFF,
        in: backend.environment,
        expectedOpacity: scheme == .dark ? 0.55 : 0.78
      )
      try assertColor(
        proText.2.foreground,
        matchesHex: scheme == .dark ? 0xEBEBF5 : 0x3C3C43,
        in: backend.environment,
        expectedOpacity: 0.36
      )

      // Pointer clicks, keyboard navigation, and semantic intAction are all blocked while disabled.
      try clickCenter(of: stdBtn.0, in: renderer, backend: backend, timestamp: 1)
      try clickCenter(of: maxBtn.0, in: renderer, backend: backend, timestamp: 2)
      XCTAssertFalse(renderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
      XCTAssertFalse(renderer.dispatchKeyPress(KeyPress(key: .leftArrow)))
      if let container = backend.liveNodes.first(where: { $0.value.kind == .container && $0.value.props.hasIntAction }) {
        XCTAssertFalse(container.value.props.enabled)
        backend.simulateInt(container.key, 0)
        renderer.renderIfNeeded()
      }
      XCTAssertEqual(observed, .pro)
    }
  }

  @MainActor
  func testIOS27SegmentedPickerClicksKeyboardRTLFocusAndSemanticIntAction() async throws {
    var observed: PlanTier = .standard
    let view = StatefulSegmentedHost(initial: PlanTier.standard, onSelectionChange: { observed = $0 }) { selection in
      VStack(spacing: 0) {
        Picker("Mode", selection: selection) {
          ForEach(PlanTier.allCases, id: \.self) { tier in
            Text(verbatim: tier.rawValue).tag(tier)
          }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 8)
        Spacer()
      }
    }

    let (renderer, backend) = mountNative(view, size: Size(width: 152, height: 84)) { env in
      env.configureAppearance(.iOS27)
    }
    defer { renderer.unmount() }

    let stdBtn = try XCTUnwrap(findSegmentButton("Std", in: backend))
    let proBtn = try XCTUnwrap(findSegmentButton("Pro", in: backend))
    let maxBtn = try XCTUnwrap(findSegmentButton("Max", in: backend))
    XCTAssertTrue(stdBtn.1.focusable)

    // 1. Clicking on the trailing divider position of unselected "Pro" passes through to the button.
    let proDivider = try XCTUnwrap(findDividerShapes(under: proBtn.0, in: backend).first)
    XCTAssertFalse(proDivider.1.hitTesting)
    let dividerPoint = Point(
      x: proDivider.2.minX + proDivider.2.width * 0.5,
      y: proDivider.2.minY + proDivider.2.height * 0.5
    )
    renderer.dispatchPointer(PointerEvent(kind: .down, location: dividerPoint, timestamp: 1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: dividerPoint, timestamp: 1.08))
    renderer.renderIfNeeded()
    XCTAssertEqual(observed, .pro)
    XCTAssertNil(findThumbShape(under: stdBtn.0, in: backend))
    XCTAssertNotNil(findThumbShape(under: proBtn.0, in: backend))
    XCTAssertTrue(findDividerShapes(under: stdBtn.0, in: backend).isEmpty)
    XCTAssertTrue(findDividerShapes(under: proBtn.0, in: backend).isEmpty)

    try clickCenter(of: maxBtn.0, in: renderer, backend: backend, timestamp: 2)
    XCTAssertEqual(observed, .max)
    XCTAssertNotNil(findThumbShape(under: maxBtn.0, in: backend))
    XCTAssertEqual(findDividerShapes(under: stdBtn.0, in: backend).count, 1)

    // 2. Unfocused segmented picker ignores arrow keys.
    XCTAssertFalse(renderer.dispatchKeyPress(KeyPress(key: .leftArrow)))
    XCTAssertEqual(observed, .max)

    // 3. Focused segmented picker handles Left / Right / Home / End.
    renderer.dispatchFocusChanged(maxBtn.0, focused: true)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .leftArrow)))
    XCTAssertEqual(observed, .pro)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .home)))
    XCTAssertEqual(observed, .standard)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .end)))
    XCTAssertEqual(observed, .max)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
    XCTAssertEqual(observed, .max)

    // 4. Right-to-left layout direction reverses arrow navigation.
    backend.environment.layoutDirection = .rightToLeft
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
    XCTAssertEqual(observed, .pro)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .leftArrow)))
    XCTAssertEqual(observed, .max)

    renderer.dispatchFocusChanged(maxBtn.0, focused: false)
    XCTAssertFalse(renderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
    XCTAssertEqual(observed, .max)

    // 5. Semantic control metadata, accessibility traits, and semantic intAction on Renderer tree.
    var semanticSelection: PlanTier = .standard
    let semanticBackend = SegmentedTestRenderBackend()
    semanticBackend.environment.configureAppearance(.iOS27)
    let semanticRenderer = Renderer(
      backend: semanticBackend,
      root: AnyView(
        StatefulSegmentedHost(initial: PlanTier.standard, onSelectionChange: { semanticSelection = $0 }) { sel in
          Picker("Mode", selection: sel) {
            ForEach(PlanTier.allCases, id: \.self) { tier in
              Text(verbatim: tier.rawValue).tag(tier)
            }
          }
          .pickerStyle(.segmented)
        }
      ),
      size: Size(width: 152, height: 84)
    )
    defer { semanticRenderer.unmount() }
    semanticRenderer.mount()

    let segNode = try XCTUnwrap(findSemantic("segmented", in: semanticRenderer.tree))
    XCTAssertEqual(segNode.props.semanticControl?.usesComposedContent, true)
    XCTAssertEqual(segNode.props.semanticControl?.items, ["Std", "Pro", "Max"])
    XCTAssertEqual(segNode.props.semanticControl?.intValue, 0)
    XCTAssertEqual(segNode.props.accessibilityLabel, "Mode")
    XCTAssertEqual(segNode.props.accessibilityValue, "Std")

    let buttons = collectElements(segNode, matching: { $0.kind == .styledButton })
    XCTAssertEqual(buttons.map(\.props.accessibilityLabel), ["Std", "Pro", "Max"])
    XCTAssertTrue(AccessibilityTraits(rawValue: buttons[0].props.accessibilityTraits).contains(.isSelected))
    XCTAssertFalse(AccessibilityTraits(rawValue: buttons[1].props.accessibilityTraits).contains(.isSelected))

    semanticRenderer.performIntInput(segNode.id, value: 2)
    semanticRenderer.renderIfNeeded()
    XCTAssertEqual(semanticSelection, .max)

    let updatedNode = try XCTUnwrap(findSemantic("segmented", in: semanticRenderer.tree))
    XCTAssertEqual(updatedNode.props.semanticControl?.intValue, 2)
    XCTAssertEqual(updatedNode.props.accessibilityValue, "Max")
    let updatedButtons = collectElements(updatedNode, matching: { $0.kind == .styledButton })
    XCTAssertFalse(AccessibilityTraits(rawValue: updatedButtons[0].props.accessibilityTraits).contains(.isSelected))
    XCTAssertTrue(AccessibilityTraits(rawValue: updatedButtons[2].props.accessibilityTraits).contains(.isSelected))
  }

  @MainActor
  func testIOS27SegmentedPickerExplicitSizingFixedSizeControlSizesAndEdgeCounts() async throws {
    // 1. Explicit .frame(width: 240) inside a non-root VStack+Spacer stretches track to 240 x 32 and divides segments evenly (236 / 3).
    let (explicitRenderer, explicitBackend) = mountNative(
      VStack(spacing: 0) {
        Picker("Mode", selection: .constant("Pro")) {
          Text("Std").tag("Std")
          Text("Pro").tag("Pro")
          Text("Max").tag("Max")
        }
        .pickerStyle(.segmented)
        .frame(width: 240)
        Spacer()
      },
      size: Size(width: 320, height: 100)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { explicitRenderer.unmount() }

    let explicitTrack = try XCTUnwrap(findTrackShape(in: explicitBackend))
    XCTAssertEqual(explicitTrack.2.width, 240, accuracy: 0.5)
    XCTAssertEqual(explicitTrack.2.height, 32, accuracy: 0.5)
    let explicitPro = try XCTUnwrap(findSegmentButton("Pro", in: explicitBackend))
    XCTAssertEqual(try rootFrame(explicitPro.0, in: explicitBackend).width, 236.0 / 3.0, accuracy: 0.5)

    // 2. .fixedSize() inside VStack+Spacer settles at natural ~131.5 x 32 pt (not stretched to 320 x 100).
    let (fixedRenderer, fixedBackend) = mountNative(
      VStack(spacing: 0) {
        Picker("Mode", selection: .constant("Std")) {
          Text("Std").tag("Std")
          Text("Pro").tag("Pro")
          Text("Max").tag("Max")
        }
        .pickerStyle(.segmented)
        .fixedSize()
        Spacer()
      },
      size: Size(width: 320, height: 100)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { fixedRenderer.unmount() }

    let fixedTrack = try XCTUnwrap(findTrackShape(in: fixedBackend))
    XCTAssertEqual(fixedTrack.2.width, 131.5, accuracy: 1.5)
    XCTAssertEqual(fixedTrack.2.height, 32, accuracy: 0.5)
    XCTAssertEqual(fixedTrack.1.cornerRadius, 16, accuracy: 0.5)

    // 3. ControlSize variants inside VStack+Spacer produce exact track height, capsule radius, thumb height, and label font size.
    let sizeCases: [(ControlSize, Double, Double, CGFloat)] = [
      (.mini, 22, 18, 11),
      (.small, 28, 24, 12),
      (.regular, 32, 28, 13),
      (.large, 38, 32, 15),
      (.extraLarge, 44, 38, 17),
    ]
    for (controlSize, expectedTrackH, expectedThumbH, expectedFontSize) in sizeCases {
      let (sizedRenderer, sizedBackend) = mountNative(
        VStack(spacing: 0) {
          Picker("Mode", selection: .constant("Std")) {
            Text("Std").tag("Std")
            Text("Pro").tag("Pro")
          }
          .pickerStyle(.segmented)
          .controlSize(controlSize)
          .frame(width: 160)
          Spacer()
        },
        size: Size(width: 220, height: 100)
      ) { env in
        env.configureAppearance(.iOS27)
      }
      defer { sizedRenderer.unmount() }

      let track = try XCTUnwrap(
        findTrackShape(in: sizedBackend, expectedHeight: expectedTrackH),
        "Missing \(expectedTrackH)pt track for \(controlSize)"
      )
      XCTAssertEqual(track.2.width, 160, accuracy: 0.5, "\(controlSize)")
      XCTAssertEqual(track.2.height, expectedTrackH, accuracy: 0.5, "\(controlSize)")
      XCTAssertEqual(track.1.cornerRadius, expectedTrackH * 0.5, accuracy: 0.5, "\(controlSize)")

      let stdBtn = try XCTUnwrap(findSegmentButton("Std", in: sizedBackend))
      let thumb = try XCTUnwrap(
        findThumbShape(under: stdBtn.0, in: sizedBackend, expectedHeight: expectedThumbH),
        "Missing \(expectedThumbH)pt thumb for \(controlSize)"
      )
      XCTAssertEqual(thumb.2.height, expectedThumbH, accuracy: 0.5, "\(controlSize)")
      let stdText = try XCTUnwrap(descendants(of: stdBtn.0, in: sizedBackend).first {
        $0.1 == .text && $0.2.text == "Std"
      })
      XCTAssertEqual(stdText.2.font?.size, expectedFontSize, "\(controlSize)")
    }

    // 4. Single option and empty options never crash or emit non-finite frames.
    let (edgeRenderer, edgeBackend) = mountNative(
      VStack(spacing: 12) {
        Picker("Single", selection: .constant("Only")) {
          Text("Only").tag("Only")
        }
        .pickerStyle(.segmented)
        .frame(width: 120)

        Picker("Empty", selection: .constant("")) {
          EmptyView()
        }
        .pickerStyle(.segmented)
        .frame(width: 120)

        Spacer()
      },
      size: Size(width: 180, height: 140)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { edgeRenderer.unmount() }

    XCTAssertNotNil(findSegmentButton("Only", in: edgeBackend))
    XCTAssertNotNil(findTrackShape(in: edgeBackend, expectedHeight: 32))
    for (_, rect) in edgeBackend.nodeFrames {
      XCTAssertTrue(rect.minX.isFinite && rect.minY.isFinite)
      XCTAssertTrue(rect.width.isFinite && rect.width >= 0)
      XCTAssertTrue(rect.height.isFinite && rect.height >= 0)
    }
  }

  @MainActor
  func testDynamicAppearanceSwitchingProtectsMacOS27AndAutomaticDefault() async throws {
    let view = VStack(spacing: 0) {
      Picker("View", selection: .constant("List")) {
        Text("Icon").tag("Icon")
        Text("List").tag("List")
        Text("Grid").tag("Grid")
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .padding(.horizontal, 8)
      Spacer()
    }

    // 1. Native .macOS27 renders 24pt desktop segmented control with 6pt rounded corners (not 32pt iOS capsule).
    let (renderer, backend) = mountNative(view, size: Size(width: 180, height: 84)) { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
      env.desktopWindowActive = true
    }
    defer { renderer.unmount() }

    XCTAssertNil(findTrackShape(in: backend, expectedHeight: 32))
    let macTrack = try XCTUnwrap(backend.liveNodes.first { id, entry in
      guard entry.kind == .shape, let r = backend.nodeFrames[id] else { return false }
      return abs(r.height - 24) < 0.5 && abs(entry.props.cornerRadius - 6) < 0.5
    })
    XCTAssertEqual(macTrack.value.props.cornerRadius, 6, accuracy: 0.5)

    // 2. Live switch .macOS27 -> .iOS27 -> .macOS27 switches cleanly between 24pt desktop segments and 164 x 32 iOS capsule.
    backend.environment.crossSwiftUIAppearance = .iOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let iosTrack = try XCTUnwrap(findTrackShape(in: backend, expectedHeight: 32))
    XCTAssertEqual(iosTrack.2.width, 164, accuracy: 0.5)
    XCTAssertEqual(iosTrack.2.height, 32, accuracy: 0.5)
    XCTAssertEqual(iosTrack.1.cornerRadius, 16, accuracy: 0.5)
    try assertColor(iosTrack.1.background, matchesHex: 0xEFEFF0, in: backend.environment, expectedOpacity: 1.0)

    backend.environment.crossSwiftUIAppearance = .macOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    XCTAssertNil(findTrackShape(in: backend, expectedHeight: 32))
    XCTAssertTrue(backend.liveNodes.contains { id, entry in
      guard entry.kind == .shape, let r = backend.nodeFrames[id] else { return false }
      return abs(r.height - 24) < 0.5 && abs(entry.props.cornerRadius - 6) < 0.5
    })

    // 3. Unconfigured automatic EnvironmentValues keeps legacy fallback (does not activate iOS 27 capsule).
    let (autoRenderer, autoBackend) = mountNative(view, size: Size(width: 180, height: 84)) { _ in }
    defer { autoRenderer.unmount() }
    XCTAssertNil(findTrackShape(in: autoBackend, expectedHeight: 32))
    XCTAssertTrue(autoBackend.liveNodes.contains { _, entry in
      entry.kind == .shape
        && (abs(entry.props.cornerRadius - 6.5) < 0.2 || abs(entry.props.cornerRadius - 5.0) < 0.2)
    })
  }

  @MainActor
  func testIOS27InlineWheelLightSelectionFillMatchesF4F4F5AndTighterNeighborSpan() async throws {
    let options = ["Alpha", "Beta", "Stable"]
    let view = ZStack {
      Color.clear
      Picker("Channel", selection: .constant("Beta")) {
        ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
      }
      .pickerStyle(.inline)
      .labelsHidden()
      .frame(maxWidth: 140, maxHeight: 80)
      .clipped()
    }
    .frame(width: 152, height: 84, alignment: .center)

    let (renderer, backend) = mountNative(view, size: Size(width: 152, height: 84)) { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .light
    }
    defer { renderer.unmount() }

    // Selection pill composites over white (#FFFFFF) to #F4F4F5 instead of #EEEEEF.
    let pillEntry = try XCTUnwrap(backend.liveNodes.first { id, entry in
      guard entry.kind == .shape, let rect = backend.nodeFrames[id] else { return false }
      return abs(rect.height - 33) < 0.5 && abs(entry.props.cornerRadius - 8) < 0.5
    })
    let resolved = try XCTUnwrap(pillEntry.value.props.background).resolve(in: backend.environment)
    let alpha = Double(resolved.opacity)
    let compR = 255.0 * (1.0 - alpha) + Double(resolved.red) * 255.0 * alpha
    let compG = 255.0 * (1.0 - alpha) + Double(resolved.green) * 255.0 * alpha
    let compB = 255.0 * (1.0 - alpha) + Double(resolved.blue) * 255.0 * alpha
    XCTAssertEqual(compR, 244.0, accuracy: 0.6)
    XCTAssertEqual(compG, 244.0, accuracy: 0.6)
    XCTAssertEqual(compB, 245.0, accuracy: 0.6)

    // Neighbor labels sit fully inside the clipped [2, 82] viewport with tighter 26pt pitch.
    let alphaNode = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Alpha" })
    let stableNode = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Stable" })
    let alphaFrame = try rootFrame(alphaNode.key, in: backend)
    let stableFrame = try rootFrame(stableNode.key, in: backend)
    XCTAssertGreaterThanOrEqual(alphaFrame.minY, 2.0)
    XCTAssertLessThanOrEqual(stableFrame.maxY, 82.0)
    XCTAssertLessThan(stableFrame.maxY - alphaFrame.minY, 74.0)
  }
}
