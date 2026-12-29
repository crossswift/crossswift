import XCTest
@testable import CrossSwiftUIRuntime

private struct StatefulStepperHost<Value: Strideable, Content: View>: View {
  @State private var value: Value
  let onValueChange: (Value) -> Void
  let content: (Binding<Value>) -> Content
  init(initial: Value, onValueChange: @escaping (Value) -> Void = { _ in }, @ViewBuilder content: @escaping (Binding<Value>) -> Content) {
    self._value = State(initialValue: initial); self.onValueChange = onValueChange; self.content = content
  }
  var body: some View { content(Binding(get: { value }, set: { value = $0; onValueChange($0) })) }
}

private struct CustomStepOffset: Strideable {
  var raw: Int
  static func == (lhs: CustomStepOffset, rhs: CustomStepOffset) -> Bool { lhs.raw == rhs.raw }
  static func < (lhs: CustomStepOffset, rhs: CustomStepOffset) -> Bool { lhs.raw < rhs.raw }
  func advanced(by n: Int) -> CustomStepOffset { CustomStepOffset(raw: raw + n) }
  func distance(to other: CustomStepOffset) -> Int {
    preconditionFailure("Stepper must not call Strideable.distance(to:)")
  }
}

private final class StepperSemanticBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?; var transactionHandler: ((() -> Void) -> Void)?
  var animationTickHandler: (() -> Bool)?; var environment = EnvironmentValues()
  var needsRenderCommands: Bool { false }; func perform(_ commands: [RenderCommand]) {}
}

final class MobileStepperParityTests: XCTestCase {
  @MainActor
  private func mountNative(
    _ view: some View, size: Size = Size(width: 152, height: 84),
    leafMeasurer: (any LeafMeasurer)? = nil, configure: (inout EnvironmentValues) -> Void
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend(); configure(&backend.environment)
    backend.leafMeasurer = leafMeasurer ?? DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size); renderer.mount(); return (renderer, backend)
  }

  @MainActor
  private func mountSemantic(_ view: some View) -> Renderer {
    let backend = StepperSemanticBackend(); backend.environment.configureAppearance(.iOS27)
    let renderer = Renderer(backend: backend, root: AnyView(view), size: Size(width: 152, height: 84))
    renderer.mount(); return renderer
  }

  private func makeIOS27TextMeasurer() -> DeterministicLeafMeasurer {
    DeterministicLeafMeasurer(singleLineTextMeasurer: { text, font in
      Size(width: Double(text.count) * Double(font.size) * (10.0 / 17.0), height: Double(font.size) * (20.0 / 17.0))
    })
  }

  @MainActor
  private func rootFrame(_ id: NativeNodeID, in backend: FakeNativeBackend) throws -> Rect {
    var result = try XCTUnwrap(backend.nodeFrames[id])
    var node = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(node) })?.key {
      if let b = backend.nodeFrames[parent] { result.origin.x += b.minX; result.origin.y += b.minY }
      node = parent
    }
    return result
  }

  @MainActor
  private func findButton(_ label: String, in backend: FakeNativeBackend) -> (NativeNodeID, NativeNodeProps)? {
    backend.liveNodes.first { $0.value.kind == .button && $0.value.props.accessibilityLabel == label }
      .map { ($0.key, $0.value.props) }
  }

  @MainActor
  private func clickButton(_ label: String, in renderer: NativeRenderer, backend: FakeNativeBackend, at t: Double = 1) throws {
    let rect = try rootFrame(try XCTUnwrap(findButton(label, in: backend)).0, in: backend)
    let pt = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: pt, timestamp: t))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: pt, timestamp: t + 0.08))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func findShape(
    in backend: FakeNativeBackend, width: Double, height: Double, cornerRadius: Double? = nil
  ) -> (NativeNodeID, NativeNodeProps, Rect)? {
    for (id, entry) in backend.liveNodes where entry.kind == .shape {
      guard let rect = try? rootFrame(id, in: backend) else { continue }
      let okR = cornerRadius.map { abs(entry.props.cornerRadius - $0) < 0.5 } ?? true
      if abs(rect.width - width) < 0.5 && abs(rect.height - height) < 0.5 && okR { return (id, entry.props, rect) }
    }
    return nil
  }

  @MainActor
  private func findGlyphPath(under buttonID: NativeNodeID, in backend: FakeNativeBackend) -> NativeNodeProps? {
    var stack = backend.childrenByParent[buttonID] ?? []
    while let id = stack.popLast() {
      guard let entry = backend.liveNodes[id] else { continue }
      if entry.kind == .path, let rect = try? rootFrame(id, in: backend),
        abs(rect.width - 14) < 0.5 && abs(rect.height - 14) < 0.5 { return entry.props }
      stack.append(contentsOf: backend.childrenByParent[id] ?? [])
    }
    return nil
  }

  @MainActor
  private func withIOS27Stepper<V: Strideable>(
    initial: V, in bounds: ClosedRange<V>, step: V.Stride = 1,
    body: @MainActor (NativeRenderer, FakeNativeBackend, () -> V) throws -> Void
  ) throws {
    var observed = initial
    let (r, b) = mountNative(
      StatefulStepperHost(initial: initial, onValueChange: { observed = $0 }) {
        Stepper("S", value: $0, in: bounds, step: step).labelsHidden().fixedSize()
      }
    ) { env in env.configureAppearance(.iOS27); env.colorScheme = .light }
    defer { r.unmount() }
    try body(r, b, { observed })
  }

  private func collectElements(_ element: Element?, matching: (Element) -> Bool) -> [Element] {
    guard let element else { return [] }
    return (matching(element) ? [element] : []) + element.children.flatMap { collectElements($0, matching: matching) }
  }

  private func assertCompositedColor(
    _ actual: Color?, overHex bgHex: UInt32, matchesHex expHex: UInt32, in env: EnvironmentValues,
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let fg = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    let a = Double(fg.opacity)
    for (shift, ch) in [(16, Double(fg.red)), (8, Double(fg.green)), (0, Double(fg.blue))] {
      let bg = Double((bgHex >> shift) & 0xFF), exp = Double((expHex >> shift) & 0xFF)
      XCTAssertEqual(bg * (1.0 - a) + ch * 255.0 * a, exp, accuracy: 1.2, file: file, line: line)
    }
  }

  private func assertColor(
    _ actual: Color?, matchesHex hex: UInt32, in env: EnvironmentValues, opacity: Double? = nil,
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let c = try XCTUnwrap(actual, file: file, line: line).resolve(in: env), e = Color(hex: hex).resolve(in: env)
    XCTAssertEqual(Double(c.red), Double(e.red), accuracy: 0.015, file: file, line: line)
    XCTAssertEqual(Double(c.green), Double(e.green), accuracy: 0.015, file: file, line: line)
    XCTAssertEqual(Double(c.blue), Double(e.blue), accuracy: 0.015, file: file, line: line)
    if let opacity { XCTAssertEqual(Double(c.opacity), opacity, accuracy: 0.015, file: file, line: line) }
  }

  @MainActor
  func testIOS27UnlabeledAndEmptyLabelStepperGeometryColorsAndSegmentsInLightAndDark() async throws {
    for scheme in [ColorScheme.light, .dark] {
      for emptyLabel in [false, true] {
        let view = ZStack {
          Color.clear
          Group {
            if emptyLabel { Stepper(value: .constant(3), in: 0...10) { EmptyView() } }
            else { Stepper("Count", value: .constant(3), in: 0...10).labelsHidden() }
          }.fixedSize()
        }.frame(width: 152, height: 84, alignment: .center)

        let (r, b) = mountNative(view) { env in
          env.configureHostAppearance(default: .macOS27, processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"])
          env.colorScheme = scheme
        }
        defer { r.unmount() }

        let pill = try XCTUnwrap(findShape(in: b, width: 93, height: 32, cornerRadius: 16))
        XCTAssertEqual(pill.2.minX + pill.2.width * 0.5, 76, accuracy: 0.5)
        XCTAssertEqual(pill.2.minY + pill.2.height * 0.5, 42, accuracy: 0.5)
        XCTAssertEqual(pill.1.borderWidth, 0, accuracy: 0.01)
        try assertCompositedColor(
          pill.1.background, overHex: scheme == .dark ? 0x000000 : 0xFFFFFF,
          matchesHex: scheme == .dark ? 0x121213 : 0xEEEEEF, in: b.environment
        )

        let dec = try XCTUnwrap(findButton("Decrement", in: b)), inc = try XCTUnwrap(findButton("Increment", in: b))
        let decF = try rootFrame(dec.0, in: b), incF = try rootFrame(inc.0, in: b)
        XCTAssertEqual(decF.width, 46, accuracy: 0.5); XCTAssertEqual(decF.height, 32, accuracy: 0.5)
        XCTAssertEqual(decF.minX, pill.2.minX, accuracy: 0.5)
        XCTAssertEqual(incF.width, 46, accuracy: 0.5); XCTAssertEqual(incF.height, 32, accuracy: 0.5)
        XCTAssertEqual(incF.minX, pill.2.minX + 47, accuracy: 0.5)
        XCTAssertTrue(dec.1.enabled && inc.1.enabled && dec.1.focusable && inc.1.focusable)

        let div = try XCTUnwrap(findShape(in: b, width: 1, height: 18))
        XCTAssertEqual(div.2.minX, pill.2.minX + 46, accuracy: 0.5)
        XCTAssertEqual(div.2.minY, pill.2.minY + 7, accuracy: 0.5)
        XCTAssertFalse(div.1.hitTesting)
        try assertColor(div.1.background, matchesHex: scheme == .dark ? 0xEBEBF5 : 0x3C3C43, in: b.environment, opacity: 0.22)

        let decG = try XCTUnwrap(findGlyphPath(under: dec.0, in: b)), incG = try XCTUnwrap(findGlyphPath(under: inc.0, in: b))
        XCTAssertFalse(decG.pathCommands.isEmpty || incG.pathCommands.isEmpty)
        let glyphHex: UInt32 = scheme == .dark ? 0xFFFFFF : 0x000000
        try assertColor(decG.background, matchesHex: glyphHex, in: b.environment, opacity: 1.0)
        try assertColor(incG.background, matchesHex: glyphHex, in: b.environment, opacity: 1.0)
      }
    }
  }

  @MainActor
  func testIOS27LabeledStepperSizingDynamicTypeAndFullWidthRow() async throws {
    let fixedView = ZStack { Color.clear; Stepper(value: .constant(3), in: 0...10) { Text("3") }.fixedSize() }
      .frame(width: 152, height: 84, alignment: .center)
    let (fixedR, fixedB) = mountNative(fixedView, leafMeasurer: makeIOS27TextMeasurer()) { $0.configureAppearance(.iOS27) }
    defer { fixedR.unmount() }

    let label = try XCTUnwrap(fixedB.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "3" })
    let pill = try XCTUnwrap(findShape(in: fixedB, width: 93, height: 32, cornerRadius: 16))
    let labelF = try rootFrame(label.key, in: fixedB)
    XCTAssertEqual(label.value.props.font?.size, 17)
    XCTAssertEqual(pill.2.minX - labelF.maxX, 8, accuracy: 0.5)
    XCTAssertEqual(pill.2.maxX - labelF.minX, 111, accuracy: 0.5)
    XCTAssertEqual(labelF.minY + labelF.height * 0.5, pill.2.minY + pill.2.height * 0.5, accuracy: 0.5)

    let (scaledR, scaledB) = mountNative(
      VStack(spacing: 8) {
        Stepper(value: .constant(3), in: 0...10) { Text("Dynamic") }
        Stepper(value: .constant(3), in: 0...10) { Text("Custom") }.font(.system(size: 13))
      }, size: Size(width: 360, height: 120)
    ) { env in env.configureAppearance(.iOS27); env.dynamicTypeSize = .xxLarge }
    defer { scaledR.unmount() }
    XCTAssertEqual(scaledB.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Dynamic" }?.value.props.font?.size, 21)
    XCTAssertEqual(scaledB.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Custom" }?.value.props.font?.size, 13)

    let (rowR, rowB) = mountNative(
      VStack(spacing: 0) { Stepper("Quantity", value: .constant(3), in: 0...10); Spacer() },
      size: Size(width: 360, height: 120), leafMeasurer: makeIOS27TextMeasurer()
    ) { $0.configureAppearance(.iOS27) }
    defer { rowR.unmount() }
    let rowLabel = try XCTUnwrap(rowB.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Quantity" })
    let rowPill = try XCTUnwrap(findShape(in: rowB, width: 93, height: 32, cornerRadius: 16))
    XCTAssertEqual(try rootFrame(rowLabel.key, in: rowB).minX, 0, accuracy: 0.5)
    XCTAssertEqual(rowPill.2.maxX, 360, accuracy: 0.5)
  }

  @MainActor
  func testIOS27StepperBoundsDimmingInteractionFractionalStepAndClosureNilHandlers() async throws {
    try withIOS27Stepper(initial: 0, in: 0...2) { r, b, value in
      let decMin = try XCTUnwrap(findButton("Decrement", in: b)), incMin = try XCTUnwrap(findButton("Increment", in: b))
      XCTAssertFalse(decMin.1.enabled || decMin.1.focusable); XCTAssertTrue(incMin.1.enabled && incMin.1.focusable)
      try assertColor(findGlyphPath(under: decMin.0, in: b)?.background, matchesHex: 0x3C3C43, in: b.environment, opacity: 0.30)
      try assertColor(findGlyphPath(under: incMin.0, in: b)?.background, matchesHex: 0x000000, in: b.environment, opacity: 1.0)

      try clickButton("Decrement", in: r, backend: b, at: 1); XCTAssertEqual(value(), 0)
      try clickButton("Increment", in: r, backend: b, at: 2); XCTAssertEqual(value(), 1)
      XCTAssertTrue(try XCTUnwrap(findButton("Decrement", in: b)).1.enabled)
      try clickButton("Increment", in: r, backend: b, at: 3); XCTAssertEqual(value(), 2)

      let incMax = try XCTUnwrap(findButton("Increment", in: b))
      XCTAssertFalse(incMax.1.enabled || incMax.1.focusable)
      try assertColor(findGlyphPath(under: incMax.0, in: b)?.background, matchesHex: 0x3C3C43, in: b.environment, opacity: 0.30)
      try clickButton("Increment", in: r, backend: b, at: 4); XCTAssertEqual(value(), 2)
      try clickButton("Decrement", in: r, backend: b, at: 5); XCTAssertEqual(value(), 1)
    }

    try withIOS27Stepper(initial: 0.9, in: 0.0...1.0, step: 0.1) { r, b, value in
      XCTAssertTrue(try XCTUnwrap(findButton("Increment", in: b)).1.enabled)
      try clickButton("Increment", in: r, backend: b, at: 1)
      XCTAssertEqual(value(), 1.0, accuracy: 0.0001)
      XCTAssertFalse(try XCTUnwrap(findButton("Increment", in: b)).1.enabled)
    }

    var ticks = 0
    let (cr, cb) = mountNative(Stepper(label: { EmptyView() }, onIncrement: { ticks += 1 }, onDecrement: nil)) {
      $0.configureAppearance(.iOS27)
    }
    defer { cr.unmount() }
    XCTAssertFalse(try XCTUnwrap(findButton("Decrement", in: cb)).1.enabled)
    try clickButton("Increment", in: cr, backend: cb); XCTAssertEqual(ticks, 1)
  }

  @MainActor
  func testIOS27WideIntegerOverflowNegativeMinStepAndGenericStrideable() async throws {
    try withIOS27Stepper(initial: Int.min, in: Int.min...Int.max, step: 1) { r, b, value in
      XCTAssertFalse(try XCTUnwrap(findButton("Decrement", in: b)).1.enabled)
      try clickButton("Increment", in: r, backend: b, at: 1); XCTAssertEqual(value(), Int.min + 1)
      XCTAssertTrue(try XCTUnwrap(findButton("Decrement", in: b)).1.enabled)
    }
    try withIOS27Stepper(initial: Int.max - 1, in: Int.min...Int.max, step: 5) { r, b, value in
      XCTAssertFalse(try XCTUnwrap(findButton("Increment", in: b)).1.enabled)
      try clickButton("Decrement", in: r, backend: b, at: 1); XCTAssertEqual(value(), Int.max - 6)
    }
    try withIOS27Stepper(initial: 0, in: Int.min...Int.max, step: Int.min) { r, b, value in
      XCTAssertFalse(try XCTUnwrap(findButton("Decrement", in: b)).1.enabled)
      try clickButton("Increment", in: r, backend: b, at: 1); XCTAssertEqual(value(), Int.min)
      XCTAssertFalse(try XCTUnwrap(findButton("Increment", in: b)).1.enabled)
      try clickButton("Decrement", in: r, backend: b, at: 2); XCTAssertEqual(value(), 0)
    }
    try withIOS27Stepper(initial: -1, in: Int.min...Int.max, step: Int.min) { r, b, value in
      XCTAssertFalse(try XCTUnwrap(findButton("Increment", in: b)).1.enabled)
      try clickButton("Decrement", in: r, backend: b, at: 1); XCTAssertEqual(value(), Int.max)
    }
    try withIOS27Stepper(initial: UInt.max, in: UInt.min...UInt.max, step: 1) { r, b, value in
      XCTAssertFalse(try XCTUnwrap(findButton("Increment", in: b)).1.enabled)
      try clickButton("Decrement", in: r, backend: b, at: 1); XCTAssertEqual(value(), UInt.max - 1)
    }
    try withIOS27Stepper(initial: CustomStepOffset(raw: 0), in: CustomStepOffset(raw: 0)...CustomStepOffset(raw: 2)) { r, b, value in
      XCTAssertFalse(try XCTUnwrap(findButton("Decrement", in: b)).1.enabled)
      try clickButton("Increment", in: r, backend: b, at: 1); XCTAssertEqual(value().raw, 1)
    }
    try withIOS27Stepper(initial: CustomStepOffset(raw: 1), in: CustomStepOffset(raw: 0)...CustomStepOffset(raw: 2), step: Int.min) { _, b, _ in
      XCTAssertFalse(try XCTUnwrap(findButton("Decrement", in: b)).1.enabled)
      XCTAssertFalse(try XCTUnwrap(findButton("Increment", in: b)).1.enabled)
    }
  }

  @MainActor
  func testIOS27DisabledStepperAndSemanticStepInput() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var observed = 3
      let (r, b) = mountNative(
        StatefulStepperHost(initial: 3, onValueChange: { observed = $0 }) {
          Stepper("Disabled", value: $0, in: 0...10).labelsHidden().disabled(true).fixedSize()
        }
      ) { env in env.configureAppearance(.iOS27); env.colorScheme = scheme }
      defer { r.unmount() }

      let pill = try XCTUnwrap(findShape(in: b, width: 93, height: 32, cornerRadius: 16))
      XCTAssertEqual(pill.1.opacity, 1.0, accuracy: 0.001)
      try assertCompositedColor(
        pill.1.background, overHex: scheme == .dark ? 0x000000 : 0xFFFFFF,
        matchesHex: scheme == .dark ? 0x121213 : 0xEEEEEF, in: b.environment
      )
      let dec = try XCTUnwrap(findButton("Decrement", in: b)), inc = try XCTUnwrap(findButton("Increment", in: b))
      XCTAssertFalse(dec.1.enabled || inc.1.enabled || dec.1.focusable || inc.1.focusable)
      XCTAssertEqual(dec.1.opacity, 1.0, accuracy: 0.001); XCTAssertEqual(inc.1.opacity, 1.0, accuracy: 0.001)
      try clickButton("Decrement", in: r, backend: b, at: 1); try clickButton("Increment", in: r, backend: b, at: 2)
      XCTAssertEqual(observed, 3)
    }

    var semVal = 1
    let semR = mountSemantic(StatefulStepperHost(initial: 1, onValueChange: { semVal = $0 }) {
      Stepper("Volume", value: $0, in: 0...2).labelsHidden()
    })
    defer { semR.unmount() }

    let node = try XCTUnwrap(collectElements(semR.tree) { $0.props.semanticControl?.kind == "stepper" }.first)
    XCTAssertEqual(node.props.semanticControl?.usesComposedContent, true)
    XCTAssertEqual(node.props.accessibilityLabel, "Volume")
    let btns = collectElements(node) { $0.kind == .styledButton }
    XCTAssertEqual(btns.map(\.props.accessibilityLabel), ["Decrement", "Increment"])
    for btn in btns { XCTAssertTrue(AccessibilityTraits(rawValue: btn.props.accessibilityTraits).contains(.isButton)) }

    semR.performStepInput(node.id, delta: 1); semR.renderIfNeeded(); XCTAssertEqual(semVal, 2)
    let maxNode = try XCTUnwrap(collectElements(semR.tree) { $0.props.semanticControl?.kind == "stepper" }.first)
    semR.performStepInput(maxNode.id, delta: 1); semR.renderIfNeeded(); XCTAssertEqual(semVal, 2)
    semR.performStepInput(maxNode.id, delta: -1); semR.renderIfNeeded(); XCTAssertEqual(semVal, 1)

    var lockedVal = 1
    let lockedR = mountSemantic(StatefulStepperHost(initial: 1, onValueChange: { lockedVal = $0 }) {
      Stepper("Locked", value: $0, in: 0...5).disabled(true)
    })
    defer { lockedR.unmount() }
    let lockedNode = try XCTUnwrap(collectElements(lockedR.tree) { $0.props.semanticControl?.kind == "stepper" }.first)
    XCTAssertFalse(lockedNode.props.enabled)
    lockedR.performStepInput(lockedNode.id, delta: 1); lockedR.renderIfNeeded(); XCTAssertEqual(lockedVal, 1)
  }

  @MainActor
  func testMacOS27DesktopUnconfiguredFallbackAndLiveAppearanceSwitchingRemainUnchanged() async throws {
    var desktopCount = 0
    let (r, b) = mountNative(
      StatefulStepperHost(initial: 0, onValueChange: { desktopCount = $0 }) { value in
        VStack(alignment: .leading, spacing: 0) { Stepper("3", value: value, in: 0...10).fixedSize(); Spacer() }
      }, size: Size(width: 180, height: 84)
    ) { env in env.configureHostAppearance(default: .macOS27, processEnvironment: [:]); env.desktopWindowActive = true }
    defer { r.unmount() }

    XCTAssertNil(findShape(in: b, width: 93, height: 32, cornerRadius: 16))
    let macPill = try XCTUnwrap(findShape(in: b, width: 20, height: 24, cornerRadius: 6))
    let macLabel = try XCTUnwrap(b.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "3" })
    XCTAssertEqual(macPill.2.minX - (try rootFrame(macLabel.key, in: b)).maxX, 8, accuracy: 0.5)

    let macInc = try XCTUnwrap(findButton("Increment", in: b)), macDec = try XCTUnwrap(findButton("Decrement", in: b))
    XCTAssertTrue(macDec.1.enabled && macInc.1.enabled)
    let incF = try rootFrame(macInc.0, in: b), decF = try rootFrame(macDec.0, in: b)
    XCTAssertEqual(incF.width, 20, accuracy: 0.5); XCTAssertEqual(incF.height, 12, accuracy: 0.5)
    XCTAssertLessThanOrEqual(incF.maxY, decF.minY + 0.5)
    try clickButton("Increment", in: r, backend: b, at: 1); XCTAssertEqual(desktopCount, 1)

    b.environment.crossSwiftUIAppearance = .iOS27; r.setNeedsRender(); r.renderIfNeeded()
    XCTAssertNotNil(findShape(in: b, width: 93, height: 32, cornerRadius: 16))
    b.environment.crossSwiftUIAppearance = .macOS27; r.setNeedsRender(); r.renderIfNeeded()
    XCTAssertNil(findShape(in: b, width: 93, height: 32, cornerRadius: 16))
    XCTAssertNotNil(findShape(in: b, width: 20, height: 24, cornerRadius: 6))

    var legacyCount = 0
    let (legacyR, legacyB) = mountNative(
      StatefulStepperHost(initial: 0, onValueChange: { legacyCount = $0 }) { binding in
        ZStack { Color.clear; Stepper("Legacy", value: binding, in: 0...10).labelsHidden().fixedSize() }
          .frame(width: 152, height: 84, alignment: .center)
      }
    ) { _ in }
    defer { legacyR.unmount() }
    XCTAssertNil(findShape(in: legacyB, width: 93, height: 32, cornerRadius: 16))
    XCTAssertNotNil(findShape(in: legacyB, width: 49, height: 24, cornerRadius: 6))
    XCTAssertTrue(try XCTUnwrap(findButton("Decrement", in: legacyB)).1.enabled)
    try clickButton("Increment", in: legacyR, backend: legacyB, at: 1); XCTAssertEqual(legacyCount, 1)
  }
}
