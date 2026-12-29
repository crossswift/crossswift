import XCTest
@testable import CrossSwiftUIRuntime

private enum ReleaseChannel: String, CaseIterable, Hashable {
  case alpha = "Alpha"
  case beta = "Beta"
  case stable = "Stable"
}

private struct StatefulPickerHost<Selection: Hashable, Content: View>: View {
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

private final class InlinePickerTestRenderBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var transactionHandler: ((() -> Void) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()
  var needsRenderCommands: Bool { false }
  func perform(_ commands: [RenderCommand]) {}
}

final class InlinePickerAppearanceTests: XCTestCase {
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
  private func click(
    at point: Point,
    in renderer: NativeRenderer,
    timestamp: Double = 1
  ) {
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.08))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func drag(
    from start: Point,
    to end: Point,
    in renderer: NativeRenderer,
    timestamp: Double = 1
  ) {
    let mid = Point(x: (start.x + end.x) * 0.5, y: (start.y + end.y) * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: start, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: mid, timestamp: timestamp + 0.05))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: end, timestamp: timestamp + 0.10))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: end, timestamp: timestamp + 0.15))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func findTextNode(
    _ text: String,
    in backend: FakeNativeBackend
  ) -> (NativeNodeID, NativeNodeProps)? {
    backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == text }
      .map { ($0.key, $0.value.props) }
  }

  @MainActor
  private func findSelectionPill(
    in backend: FakeNativeBackend,
    expectedHeight: Double = 33
  ) -> (NativeNodeID, NativeNodeProps, Rect)? {
    for (id, entry) in backend.liveNodes where entry.kind == .shape {
      guard let rect = try? rootFrame(id, in: backend) else { continue }
      if abs(rect.height - expectedHeight) < 0.5
        && abs(entry.props.cornerRadius - 8) < 0.5
        && (entry.props.background?.opacity ?? 0) > 0.05
      {
        return (id, entry.props, rect)
      }
    }
    return nil
  }

  @MainActor
  private func hasRadioCircle(in backend: FakeNativeBackend, diameter: Double) -> Bool {
    backend.liveNodes.contains { id, entry in
      guard (entry.kind == .shape || entry.kind == .path), let rect = backend.nodeFrames[id] else {
        return false
      }
      return abs(rect.width - diameter) < 0.5 && abs(rect.height - diameter) < 0.5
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

  @MainActor
  func testIOS27InlinePickerNormalContainerGeometryAndAllThreeSelectionStates() async throws {
    let options = ["Alpha", "Beta", "Stable"]

    for scheme in [ColorScheme.light, .dark] {
      for selectedIdx in options.indices {
        let selectedTitle = options[selectedIdx]
        let view = ZStack {
          Color.clear
          Picker("Channel", selection: .constant(selectedTitle)) {
            ForEach(options, id: \.self) { option in
              Text(verbatim: option).tag(option)
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
          .frame(maxWidth: 140, maxHeight: 80)
          .clipped()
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

        // Must render as centered wheel, never a column of radio circles.
        XCTAssertFalse(hasRadioCircle(in: backend, diameter: 14))
        XCTAssertFalse(hasRadioCircle(in: backend, diameter: 16))

        // Selection highlight bar: 122 x 33 pt rounded pill centered in 152 x 84 canvas.
        let pill = try XCTUnwrap(findSelectionPill(in: backend), "Missing selection pill for \(selectedTitle)")
        XCTAssertEqual(pill.2.width, 122, accuracy: 0.5)
        XCTAssertEqual(pill.2.height, 33, accuracy: 0.5)
        XCTAssertEqual(pill.2.minX + pill.2.width * 0.5, 76, accuracy: 0.5)
        XCTAssertEqual(pill.2.minY + pill.2.height * 0.5, 42, accuracy: 0.5)
        XCTAssertEqual(pill.1.cornerRadius, 8, accuracy: 0.01)
        XCTAssertFalse(pill.1.hitTesting)
        let expectedPillAlpha = scheme == .dark ? 0.24 : 0.12
        XCTAssertEqual(pill.1.background?.opacity ?? 0, expectedPillAlpha, accuracy: 0.02)

        // Selected option text: ~22pt regular, full opacity, primary ink, centered inside pill.
        let selectedText = try XCTUnwrap(findTextNode(selectedTitle, in: backend))
        let selectedFrame = try rootFrame(selectedText.0, in: backend)
        XCTAssertEqual(selectedText.1.font?.size, 22)
        XCTAssertEqual(selectedText.1.font?.weight, .regular)
        XCTAssertEqual(selectedText.1.opacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(selectedFrame.minX + selectedFrame.width * 0.5, 76, accuracy: 0.5)
        XCTAssertEqual(selectedFrame.minY + selectedFrame.height * 0.5, 42, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(selectedFrame.minX, 6 - 0.5)
        XCTAssertLessThanOrEqual(selectedFrame.maxX, 146 + 0.5)
        XCTAssertGreaterThanOrEqual(selectedFrame.minY, 2 - 0.5)
        XCTAssertLessThanOrEqual(selectedFrame.maxY, 82 + 0.5)

        let resolvedInk = try XCTUnwrap(selectedText.1.foreground).resolve(in: backend.environment)
        if scheme == .light {
          XCTAssertLessThan(Double(resolvedInk.red), 0.05)
          XCTAssertLessThan(Double(resolvedInk.green), 0.05)
          XCTAssertLessThan(Double(resolvedInk.blue), 0.05)
        } else {
          XCTAssertGreaterThan(Double(resolvedInk.red), 0.95)
          XCTAssertGreaterThan(Double(resolvedInk.green), 0.95)
          XCTAssertGreaterThan(Double(resolvedInk.blue), 0.95)
        }

        // Immediate upper neighbor sits above selection pill with attenuated opacity and 20pt regular text.
        if selectedIdx > 0 {
          let prevTitle = options[selectedIdx - 1]
          let prevText = try XCTUnwrap(findTextNode(prevTitle, in: backend))
          let prevFrame = try rootFrame(prevText.0, in: backend)
          XCTAssertEqual(prevText.1.font?.size, 20)
          XCTAssertEqual(prevText.1.font?.weight, .regular)
          XCTAssertEqual(prevText.1.opacity, 0.42, accuracy: 0.01)
          XCTAssertLessThan(prevFrame.minY + prevFrame.height * 0.5, pill.2.minY)
          XCTAssertEqual(prevFrame.minX + prevFrame.width * 0.5, 76, accuracy: 0.5)
        }

        // Immediate lower neighbor sits below selection pill with attenuated opacity and 20pt regular text.
        if selectedIdx + 1 < options.count {
          let nextTitle = options[selectedIdx + 1]
          let nextText = try XCTUnwrap(findTextNode(nextTitle, in: backend))
          let nextFrame = try rootFrame(nextText.0, in: backend)
          XCTAssertEqual(nextText.1.font?.size, 20)
          XCTAssertEqual(nextText.1.font?.weight, .regular)
          XCTAssertEqual(nextText.1.opacity, 0.42, accuracy: 0.01)
          XCTAssertGreaterThan(nextFrame.minY + nextFrame.height * 0.5, pill.2.maxY)
          XCTAssertEqual(nextFrame.minX + nextFrame.width * 0.5, 76, accuracy: 0.5)
        }
      }
    }
  }

  @MainActor
  func testIOS27InlinePickerTapNeighborDragAndCustomEnumTagsUpdateSelection() async throws {
    var observed: ReleaseChannel = .alpha
    let view = StatefulPickerHost(initial: ReleaseChannel.alpha, onSelectionChange: { observed = $0 }) { selection in
      ZStack {
        Color.clear
        Picker("Channel", selection: selection) {
          ForEach(ReleaseChannel.allCases, id: \.self) { channel in
            Text(verbatim: channel.rawValue).tag(channel)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .frame(maxWidth: 140, maxHeight: 80)
        .clipped()
      }
      .frame(width: 152, height: 84, alignment: .center)
    }

    let (renderer, backend) = mountNative(view, size: Size(width: 152, height: 84)) { env in
      env.configureAppearance(.iOS27)
    }
    defer { renderer.unmount() }

    // 1. Tap lower visible neighbor "Beta" (inside clipped [2, 82] bounds below pill [25.5, 58.5]).
    click(at: Point(x: 76, y: 70), in: renderer, timestamp: 1)
    XCTAssertEqual(observed, .beta)
    let betaText = try XCTUnwrap(findTextNode("Beta", in: backend))
    let betaFrame = try rootFrame(betaText.0, in: backend)
    XCTAssertEqual(betaFrame.minY + betaFrame.height * 0.5, 42, accuracy: 0.5)
    XCTAssertEqual(betaText.1.font?.size, 22)

    // 2. Vertical upward drag advances from Beta -> Stable.
    drag(from: Point(x: 76, y: 64), to: Point(x: 76, y: 28), in: renderer, timestamp: 2)
    XCTAssertEqual(observed, .stable)
    let stableText = try XCTUnwrap(findTextNode("Stable", in: backend))
    let stableFrame = try rootFrame(stableText.0, in: backend)
    XCTAssertEqual(stableFrame.minY + stableFrame.height * 0.5, 42, accuracy: 0.5)

    // 3. Additional upward drag clamps cleanly at the last option.
    drag(from: Point(x: 76, y: 64), to: Point(x: 76, y: 24), in: renderer, timestamp: 3)
    XCTAssertEqual(observed, .stable)

    // 4. Pure horizontal drag does not spin the vertical wheel.
    drag(from: Point(x: 40, y: 42), to: Point(x: 110, y: 42), in: renderer, timestamp: 4)
    XCTAssertEqual(observed, .stable)

    // 5. Vertical downward drag steps back from Stable -> Beta.
    drag(from: Point(x: 76, y: 20), to: Point(x: 76, y: 56), in: renderer, timestamp: 5)
    XCTAssertEqual(observed, .beta)

    // 6. Tap upper visible neighbor "Alpha" returns selection to Alpha.
    click(at: Point(x: 76, y: 14), in: renderer, timestamp: 6)
    XCTAssertEqual(observed, .alpha)

    // 7. Semantic intAction on the wheel container updates selection directly.
    let wheelContainer = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .container && $0.value.props.hasIntAction && $0.value.props.clipped
    })
    backend.simulateInt(wheelContainer.key, 2)
    renderer.renderIfNeeded()
    XCTAssertEqual(observed, .stable)
  }

  @MainActor
  func testIOS27InlinePickerDisabledBlocksTapDragAndSemanticIntAction() async throws {
    var observed = "Beta"
    let view = StatefulPickerHost(initial: "Beta", onSelectionChange: { observed = $0 }) { selection in
      ZStack {
        Color.clear
        Picker("Channel", selection: selection) {
          ForEach(["Alpha", "Beta", "Stable"], id: \.self) { option in
            Text(verbatim: option).tag(option)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .frame(maxWidth: 140, maxHeight: 80)
        .clipped()
        .disabled(true)
      }
      .frame(width: 152, height: 84, alignment: .center)
    }

    let (renderer, backend) = mountNative(view, size: Size(width: 152, height: 84)) { env in
      env.configureAppearance(.iOS27)
    }
    defer { renderer.unmount() }

    let betaText = try XCTUnwrap(findTextNode("Beta", in: backend))
    XCTAssertFalse(betaText.1.enabled)
    XCTAssertLessThan(betaText.1.opacity, 0.5)

    // Tapping upper/lower neighbors and dragging must not mutate selection.
    click(at: Point(x: 76, y: 14), in: renderer, timestamp: 1)
    click(at: Point(x: 76, y: 70), in: renderer, timestamp: 2)
    drag(from: Point(x: 76, y: 64), to: Point(x: 76, y: 24), in: renderer, timestamp: 3)
    drag(from: Point(x: 76, y: 20), to: Point(x: 76, y: 60), in: renderer, timestamp: 4)
    XCTAssertEqual(observed, "Beta")

    // Semantic intAction is also blocked while disabled.
    if let wheelContainer = backend.liveNodes.first(where: {
      $0.value.kind == .container && $0.value.props.hasIntAction && $0.value.props.clipped
    }) {
      XCTAssertFalse(wheelContainer.value.props.enabled)
      backend.simulateInt(wheelContainer.key, 0)
      renderer.renderIfNeeded()
    }
    XCTAssertEqual(observed, "Beta")
  }

  @MainActor
  func testHarmonyPhoneCompatibilityForcesComposedWheelAndPreservesAccessibilitySemantics() async throws {
    var observed = "Alpha"
    let view = StatefulPickerHost(initial: "Alpha", onSelectionChange: { observed = $0 }) { selection in
      ZStack {
        Color.clear
        Picker("Channel", selection: selection) {
          ForEach(["Alpha", "Beta", "Stable"], id: \.self) { option in
            Text(verbatim: option).tag(option)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .frame(maxWidth: 140, maxHeight: 80)
        .clipped()
      }
      .frame(width: 152, height: 84, alignment: .center)
    }

    // Simulate Harmony phone host configuration (default: .iOS27, disablesNativeControlOverrides: false).
    let backend = InlinePickerTestRenderBackend()
    backend.environment.configureHostAppearance(
      default: .iOS27,
      processEnvironment: [:],
      disablesNativeControlOverrides: false
    )
    let renderer = Renderer(backend: backend, root: AnyView(view), size: Size(width: 152, height: 84))
    defer { renderer.unmount() }
    renderer.mount()

    // Must NOT emit "wheelPicker" (which HarmonyBackend natively intercepts and drops children for).
    XCTAssertNil(findSemantic("wheelPicker", in: renderer.tree))

    let inlineWheel = try XCTUnwrap(findSemantic("inlineWheelPicker", in: renderer.tree))
    XCTAssertEqual(inlineWheel.props.semanticControl?.usesComposedContent, true)
    XCTAssertEqual(inlineWheel.props.semanticControl?.items, ["Alpha", "Beta", "Stable"])
    XCTAssertEqual(inlineWheel.props.semanticControl?.intValue, 0)
    XCTAssertEqual(inlineWheel.props.semanticControl?.title, "Alpha")
    XCTAssertEqual(inlineWheel.props.semanticControl?.styleName, "inline")
    XCTAssertEqual(inlineWheel.props.accessibilityLabel, "Channel")
    XCTAssertEqual(inlineWheel.props.accessibilityValue, "Alpha")
    XCTAssertTrue(inlineWheel.props.clipped)
    XCTAssertNotNil(inlineWheel.dragAction)

    // Composed row buttons keep accessibility labels and selected trait on the active option.
    let rowButtons = collectElements(inlineWheel, matching: { $0.kind == .styledButton })
    XCTAssertEqual(rowButtons.map(\.props.accessibilityLabel), ["Alpha", "Beta", "Stable"])
    XCTAssertTrue(AccessibilityTraits(rawValue: rowButtons[0].props.accessibilityTraits).contains(.isSelected))
    XCTAssertFalse(AccessibilityTraits(rawValue: rowButtons[1].props.accessibilityTraits).contains(.isSelected))

    // Semantic intAction still switches selection and updates accessibilityValue & traits.
    renderer.performIntInput(inlineWheel.id, value: 1)
    renderer.renderIfNeeded()
    XCTAssertEqual(observed, "Beta")

    let updatedWheel = try XCTUnwrap(findSemantic("inlineWheelPicker", in: renderer.tree))
    XCTAssertEqual(updatedWheel.props.semanticControl?.intValue, 1)
    XCTAssertEqual(updatedWheel.props.accessibilityValue, "Beta")
    let updatedButtons = collectElements(updatedWheel, matching: { $0.kind == .styledButton })
    XCTAssertFalse(AccessibilityTraits(rawValue: updatedButtons[0].props.accessibilityTraits).contains(.isSelected))
    XCTAssertTrue(AccessibilityTraits(rawValue: updatedButtons[1].props.accessibilityTraits).contains(.isSelected))
  }

  @MainActor
  func testProtectsRadioGroupMacOS27UnconfiguredFormListExplicitWheelAndLiveSwitching() async throws {
    let options = ["Compact", "Medium", "Comfortable"]

    // 1. Explicit .radioGroup under .iOS27 stays radio buttons (NOT wheel).
    let (radioRenderer, radioBackend) = mountNative(
      Picker("Density", selection: .constant("Medium")) {
        ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
      }
      .pickerStyle(.radioGroup)
      .labelsHidden(),
      size: Size(width: 200, height: 120)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { radioRenderer.unmount() }
    XCTAssertTrue(hasRadioCircle(in: radioBackend, diameter: 14))
    XCTAssertNil(findSelectionPill(in: radioBackend))

    // 2. .macOS27 .inline stays desktop radio buttons (16pt circles).
    let (macRenderer, macBackend) = mountNative(
      Picker("Density", selection: .constant("Medium")) {
        ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
      }
      .pickerStyle(.inline)
      .labelsHidden(),
      size: Size(width: 200, height: 120)
    ) { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    }
    defer { macRenderer.unmount() }
    XCTAssertTrue(hasRadioCircle(in: macBackend, diameter: 16))
    XCTAssertNil(findSelectionPill(in: macBackend))

    // Live switch .macOS27 -> .iOS27 -> .macOS27 switches inline picker between radios and wheel.
    macBackend.environment.crossSwiftUIAppearance = .iOS27
    macRenderer.setNeedsRender()
    macRenderer.renderIfNeeded()
    XCTAssertFalse(hasRadioCircle(in: macBackend, diameter: 16))
    XCTAssertNotNil(findSelectionPill(in: macBackend))

    macBackend.environment.crossSwiftUIAppearance = .macOS27
    macRenderer.setNeedsRender()
    macRenderer.renderIfNeeded()
    XCTAssertTrue(hasRadioCircle(in: macBackend, diameter: 16))
    XCTAssertNil(findSelectionPill(in: macBackend))

    // 3. Unconfigured default EnvironmentValues preserves legacy 14pt radio list.
    let (unconfiguredRenderer, unconfiguredBackend) = mountNative(
      Picker("Density", selection: .constant("Medium")) {
        ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
      }
      .pickerStyle(.inline)
      .labelsHidden(),
      size: Size(width: 200, height: 120)
    ) { _ in }
    defer { unconfiguredRenderer.unmount() }
    XCTAssertTrue(hasRadioCircle(in: unconfiguredBackend, diameter: 14))
    XCTAssertNil(findSelectionPill(in: unconfiguredBackend))

    // 4. Form (grouped and columns) and List preserve existing non-wheel behavior under .iOS27.
    let (formRenderer, formBackend) = mountNative(
      Form {
        Section("Display") {
          Picker("Density", selection: .constant("Medium")) {
            ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
          }
          .pickerStyle(.inline)
        }
      },
      size: Size(width: 320, height: 240)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { formRenderer.unmount() }
    XCTAssertTrue(hasRadioCircle(in: formBackend, diameter: 14))
    XCTAssertNil(findSelectionPill(in: formBackend))

    let (columnsFormRenderer, columnsFormBackend) = mountNative(
      Form {
        Picker("Density", selection: .constant("Medium")) {
          ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
        }
        .pickerStyle(.inline)
      }
      .formStyle(.columns),
      size: Size(width: 320, height: 240)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { columnsFormRenderer.unmount() }
    XCTAssertTrue(hasRadioCircle(in: columnsFormBackend, diameter: 14))
    XCTAssertNil(findSelectionPill(in: columnsFormBackend))

    let (listRenderer, listBackend) = mountNative(
      List {
        Picker("Density", selection: .constant("Medium")) {
          ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
        }
        .pickerStyle(.inline)
      },
      size: Size(width: 320, height: 240)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { listRenderer.unmount() }
    XCTAssertTrue(hasRadioCircle(in: listBackend, diameter: 14))
    XCTAssertNotNil(findTextNode("Compact", in: listBackend))
    XCTAssertNotNil(findTextNode("Medium", in: listBackend))
    XCTAssertNotNil(findTextNode("Comfortable", in: listBackend))
    XCTAssertNil(findSelectionPill(in: listBackend))

    let (sectionListRenderer, sectionListBackend) = mountNative(
      List {
        Section("Display") {
          Picker("Density", selection: .constant("Medium")) {
            ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
          }
          .pickerStyle(.inline)
        }
      },
      size: Size(width: 320, height: 240)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { sectionListRenderer.unmount() }
    XCTAssertTrue(hasRadioCircle(in: sectionListBackend, diameter: 14))
    XCTAssertNotNil(findTextNode("Medium", in: sectionListBackend))
    XCTAssertNil(findSelectionPill(in: sectionListBackend))

    // 5. Explicit .pickerStyle(.wheel) retains "wheelPicker" semantic kind and 36pt x 5 = 180pt standard metrics.
    let wheelBackend = InlinePickerTestRenderBackend()
    wheelBackend.environment.configureAppearance(.iOS27)
    let wheelRenderer = Renderer(
      backend: wheelBackend,
      root: AnyView(
        VStack(spacing: 0) {
          Picker("Density", selection: .constant("Medium")) {
            ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
          }
          .pickerStyle(.wheel)
        }
      ),
      size: Size(width: 240, height: 220)
    )
    defer { wheelRenderer.unmount() }
    wheelRenderer.mount()

    XCTAssertEqual(
      wheelRenderer.sizeThatFits(ProposedViewSize(width: 240, height: 220)).height,
      180,
      accuracy: 0.5
    )
    let explicitWheel = try XCTUnwrap(findSemantic("wheelPicker", in: wheelRenderer.tree))
    XCTAssertEqual(explicitWheel.frame.height, 180, accuracy: 0.5)
    XCTAssertEqual(explicitWheel.props.semanticControl?.items, options)
    XCTAssertEqual(explicitWheel.props.semanticControl?.intValue, 1)
    let wheelRows = collectElements(explicitWheel, matching: { $0.kind == .styledButton })
    XCTAssertEqual(wheelRows.map(\.props.accessibilityLabel), options)
    for (idx, row) in wheelRows.enumerated() {
      XCTAssertEqual(row.frame.height, 36, accuracy: 0.5)
      XCTAssertEqual(
        row.frame.minY - explicitWheel.frame.minY,
        Double(idx + 1) * 36,
        accuracy: 0.5
      )
    }
  }

  @MainActor
  func testIOS27InlinePickerAdaptsToArbitraryContainerSizesAndEdgeOptionCounts() async throws {
    // Wide taller container (no fixed 152x84 special-casing): expands up to full 5-row wheel height (165pt).
    let fiveOptions = ["One", "Two", "Three", "Four", "Five"]
    let (wideRenderer, wideBackend) = mountNative(
      Picker("Count", selection: .constant("Three")) {
        ForEach(fiveOptions, id: \.self) { Text(verbatim: $0).tag($0) }
      }
      .pickerStyle(.inline),
      size: Size(width: 280, height: 220)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { wideRenderer.unmount() }

    let widePill = try XCTUnwrap(findSelectionPill(in: wideBackend))
    XCTAssertEqual(widePill.2.width, 262, accuracy: 0.5) // 280 - 2 * 9
    XCTAssertEqual(widePill.2.height, 33, accuracy: 0.5)
    // All 5 slots visible when container has >= 165pt height.
    XCTAssertNotNil(findTextNode("One", in: wideBackend))
    XCTAssertNotNil(findTextNode("Five", in: wideBackend))
    XCTAssertEqual(findTextNode("One", in: wideBackend)?.1.opacity ?? 0, 0.22, accuracy: 0.01)
    XCTAssertEqual(findTextNode("Two", in: wideBackend)?.1.opacity ?? 0, 0.42, accuracy: 0.01)
    XCTAssertEqual(findTextNode("Three", in: wideBackend)?.1.opacity ?? 0, 1.0, accuracy: 0.001)

    // Compact container with single option and empty options never crashes or emits non-finite frames.
    let (edgeRenderer, edgeBackend) = mountNative(
      VStack(spacing: 8) {
        Picker("Single", selection: .constant("Only")) {
          Text("Only").tag("Only")
        }
        .pickerStyle(.inline)
        .frame(width: 110, height: 64)

        Picker("Empty", selection: .constant("")) {
          EmptyView()
        }
        .pickerStyle(.inline)
        .frame(width: 110, height: 64)
      },
      size: Size(width: 140, height: 160)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { edgeRenderer.unmount() }

    XCTAssertNotNil(findTextNode("Only", in: edgeBackend))
    for (_, rect) in edgeBackend.nodeFrames {
      XCTAssertTrue(rect.minX.isFinite && rect.minY.isFinite)
      XCTAssertTrue(rect.width.isFinite && rect.width >= 0)
      XCTAssertTrue(rect.height.isFinite && rect.height >= 0)
    }
  }
}
