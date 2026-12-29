import XCTest
@testable import CrossSwiftUIRuntime

final class MobileButtonTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View,
    appearance: CrossSwiftUIAppearance = .iOS27,
    colorScheme: ColorScheme = .light,
    size: Size = Size(width: 360, height: 320)
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    backend.environment.configureHostAppearance(
      default: .macOS27,
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: appearance.rawValue]
    )
    backend.environment.colorScheme = colorScheme
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func frame(_ id: NativeNodeID, _ backend: FakeNativeBackend) throws -> Rect {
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
  private func textNode(
    titled title: String,
    in backend: FakeNativeBackend
  ) throws -> (id: NativeNodeID, props: NativeNodeProps) {
    let match = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == title
    })
    return (match.key, match.value.props)
  }

  @MainActor
  private func enclosingButtonID(
    for descendentID: NativeNodeID,
    in backend: FakeNativeBackend
  ) throws -> NativeNodeID {
    var current = descendentID
    while backend.liveNodes[current]?.kind != .button {
      current = try XCTUnwrap(
        backend.childrenByParent.first(where: { $0.value.contains(current) })?.key
      )
    }
    return current
  }

  @MainActor
  private func descendantShapes(
    under root: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [NativeNodeProps] {
    var result: [NativeNodeProps] = []
    func walk(_ id: NativeNodeID) {
      if let node = backend.liveNodes[id], node.kind == .shape {
        result.append(node.props)
      }
      for child in backend.childrenByParent[id] ?? [] {
        walk(child)
      }
    }
    walk(root)
    return result
  }

  private func assertColor(
    _ actual: Color?,
    matchesHex hex: UInt32,
    opacity: Double = 1.0,
    accuracy: Double = 0.01,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    guard let actual else {
      XCTFail("Expected color \(String(hex, radix: 16)), got nil", file: file, line: line)
      return
    }
    let expected = Color(hex: hex, opacity: opacity)
    XCTAssertEqual(actual.red, expected.red, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(actual.green, expected.green, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(actual.blue, expected.blue, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(actual.opacity, expected.opacity, accuracy: accuracy, file: file, line: line)
  }

  private func assertBlended(
    _ actual: Color?,
    over backdropHex: UInt32,
    matchesHex expectedHex: UInt32,
    tolerance: Double = 1.5 / 255.0,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    guard let actual else {
      XCTFail("Expected color, got nil", file: file, line: line)
      return
    }
    let bg = Color(hex: backdropHex)
    let expected = Color(hex: expectedHex)
    let a = actual.opacity
    let r = actual.red * a + bg.red * (1 - a)
    let g = actual.green * a + bg.green * (1 - a)
    let b = actual.blue * a + bg.blue * (1 - a)
    XCTAssertEqual(r, expected.red, accuracy: tolerance, file: file, line: line)
    XCTAssertEqual(g, expected.green, accuracy: tolerance, file: file, line: line)
    XCTAssertEqual(b, expected.blue, accuracy: tolerance, file: file, line: line)
  }

  func testMobileButtonMetricsMatchMeasuredControlSizes() {
    XCTAssertEqual(
      ControlSize.allCases.map { MobileButtonMetrics($0).height },
      [20, 24, 34, 44, 52]
    )
    let expected: [(ControlSize, CGFloat, CGFloat, CGFloat, CGFloat)] = [
      (.mini, 10, 4, 28, 15),
      (.small, 10, 4, 28, 15),
      (.regular, 12, 7, 34, 17),
      (.large, 20, 15, 50, 17),
      (.extraLarge, 24, 17, 56, 17),
    ]
    for (size, horizontal, vertical, height, fontSize) in expected {
      let metrics = IOS27ButtonMetrics(size)
      XCTAssertEqual(metrics.horizontal, horizontal, "\(size)")
      XCTAssertEqual(metrics.vertical, vertical, "\(size)")
      XCTAssertEqual(metrics.height, height, "\(size)")
      XCTAssertEqual(metrics.radius, height / 2, "\(size)")
      XCTAssertEqual(metrics.font.size, fontSize, "\(size)")
    }
  }

  func testMobileButtonPaletteResolvesSystemSwatchesAndPreservesCustomRGB() {
    assertColor(MobileButtonPalette.tint(.blue).resolved(in: .light), matchesHex: 0x0088FF)
    assertColor(MobileButtonPalette.tint(.blue).resolved(in: .dark), matchesHex: 0x0091FF)
    assertColor(MobileButtonPalette.tint(.accentColor).resolved(in: .light), matchesHex: 0x0088FF)
    assertColor(MobileButtonPalette.tint(.accentColor).resolved(in: .dark), matchesHex: 0x0091FF)
    assertColor(MobileButtonPalette.tint(.green).resolved(in: .light), matchesHex: 0x34C759)
    assertColor(MobileButtonPalette.tint(.green).resolved(in: .dark), matchesHex: 0x30D158)
    assertColor(MobileButtonPalette.destructive.resolved(in: .light), matchesHex: 0xFF383C)
    assertColor(MobileButtonPalette.destructive.resolved(in: .dark), matchesHex: 0xFF4245)

    let custom = Color(red: 0.4, green: 0.2, blue: 0.8)
    XCTAssertEqual(MobileButtonPalette.tint(custom), custom)

    assertBlended(
      MobileButtonPalette.borderedFill(enabled: true, pressed: false).resolved(in: .light),
      over: 0xFFFFFF,
      matchesHex: 0xE9E9EB
    )
    assertBlended(
      MobileButtonPalette.borderedFill(enabled: true, pressed: false).resolved(in: .dark),
      over: 0x000000,
      matchesHex: 0x262629
    )
    assertBlended(
      MobileButtonPalette.borderlessDisabledForeground.resolved(in: .light),
      over: 0xFFFFFF,
      matchesHex: 0xC5C5C7
    )
    assertBlended(
      MobileButtonPalette.borderlessDisabledForeground.resolved(in: .dark),
      over: 0x000000,
      matchesHex: 0x464649
    )
    assertBlended(
      MobileButtonPalette.filledDisabledForeground.resolved(in: .light),
      over: 0xE9E9EB,
      matchesHex: 0xC2C2C5
    )
    assertBlended(
      MobileButtonPalette.filledDisabledForeground.resolved(in: .dark),
      over: 0x262629,
      matchesHex: 0x525257
    )
  }

  @MainActor
  func testIOS27AutomaticBorderlessAndPlainButtonsAvoidGrayCapsuleAndUse17ptText() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let accentHex: UInt32 = scheme == .dark ? 0x0091FF : 0x0088FF
      let destructiveHex: UInt32 = scheme == .dark ? 0xFF4245 : 0xFF383C
      let plainHex: UInt32 = scheme == .dark ? 0xFFFFFF : 0x000000
      let canvasHex: UInt32 = scheme == .dark ? 0x000000 : 0xFFFFFF
      let disabledHex: UInt32 = scheme == .dark ? 0x464649 : 0xC5C5C7

      let view = VStack(spacing: 12) {
        Button { } label: { Text("Action") }.buttonStyle(.automatic)
        Button { } label: { Text("Disabled") }.buttonStyle(.automatic).disabled(true)
        Button(role: .destructive) { } label: { Text("Remove") }.buttonStyle(.automatic)
        Button { } label: { Text("Borderless") }.buttonStyle(.borderless)
        Button { } label: { Text("Plain") }.buttonStyle(.plain)
      }

      let (renderer, backend) = mount(view, appearance: .iOS27, colorScheme: scheme)
      defer { renderer.unmount() }

      for title in ["Action", "Disabled", "Remove", "Borderless", "Plain"] {
        let text = try textNode(titled: title, in: backend)
        let buttonID = try enclosingButtonID(for: text.id, in: backend)
        XCTAssertTrue(
          descendantShapes(under: buttonID, in: backend).isEmpty,
          "\(title) in iOS27 \(scheme) must not paint a capsule fill"
        )
        XCTAssertEqual(text.props.font?.size, 17, "\(title) should use 17pt mobile body size")
        XCTAssertEqual(backend.liveNodes[buttonID]?.props.isStyledButton, true)
      }

      assertColor(try textNode(titled: "Action", in: backend).props.foreground, matchesHex: accentHex)
      assertBlended(
        try textNode(titled: "Disabled", in: backend).props.foreground,
        over: canvasHex,
        matchesHex: disabledHex
      )
      assertColor(try textNode(titled: "Remove", in: backend).props.foreground, matchesHex: destructiveHex)
      assertColor(try textNode(titled: "Borderless", in: backend).props.foreground, matchesHex: accentHex)
      assertColor(try textNode(titled: "Plain", in: backend).props.foreground, matchesHex: plainHex)
    }
  }

  @MainActor
  func testIOS27BorderedAndProminentButtonsUseCapsuleBackgroundRolesTintsAndDisabledColors() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let accentHex: UInt32 = scheme == .dark ? 0x0091FF : 0x0088FF
      let destructiveHex: UInt32 = scheme == .dark ? 0xFF4245 : 0xFF383C
      let greenHex: UInt32 = scheme == .dark ? 0x30D158 : 0x34C759
      let canvasHex: UInt32 = scheme == .dark ? 0x000000 : 0xFFFFFF
      let pillHex: UInt32 = scheme == .dark ? 0x262629 : 0xE9E9EB
      let disabledTextHex: UInt32 = scheme == .dark ? 0x525257 : 0xC2C2C5

      let view = VStack(spacing: 12) {
        Button { } label: { Text("Bordered") }.buttonStyle(.bordered)
        Button { } label: { Text("BorderedOff") }.buttonStyle(.bordered).disabled(true)
        Button(role: .destructive) { } label: { Text("Reset") }.buttonStyle(.bordered)
        Button { } label: { Text("Prominent") }.buttonStyle(.borderedProminent)
        Button { } label: { Text("ProminentOff") }.buttonStyle(.borderedProminent).disabled(true)
        Button(role: .destructive) { } label: { Text("Delete") }.buttonStyle(.borderedProminent)
        Button { } label: { Text("Accent") }.buttonStyle(.borderedProminent).tint(.green)
      }

      let (renderer, backend) = mount(view, appearance: .iOS27, colorScheme: scheme, size: Size(width: 360, height: 600))
      defer { renderer.unmount() }

      func inspect(_ title: String) throws -> (buttonID: NativeNodeID, text: NativeNodeProps, capsule: NativeNodeProps, rect: Rect) {
        let text = try textNode(titled: title, in: backend)
        let buttonID = try enclosingButtonID(for: text.id, in: backend)
        let shapes = descendantShapes(under: buttonID, in: backend)
        XCTAssertEqual(shapes.count, 1, "\(title) should have a single capsule background without border stroke")
        let capsule = try XCTUnwrap(shapes.first)
        XCTAssertEqual(capsule.shapeDrawing.box, .capsule, "\(title) must use Capsule background")
        XCTAssertEqual(capsule.borderWidth, 0, "\(title) must not paint an extra stroke border")
        let rect = try frame(buttonID, backend)
        return (buttonID, text.props, capsule, rect)
      }

      let bordered = try inspect("Bordered")
      XCTAssertEqual(bordered.rect.height, 34, accuracy: 0.01)
      XCTAssertEqual(bordered.text.font?.size, 17)
      XCTAssertEqual(bordered.text.opacity, 1.0, accuracy: 0.001)
      assertBlended(bordered.capsule.background, over: canvasHex, matchesHex: pillHex)
      assertColor(bordered.text.foreground, matchesHex: accentHex)

      let borderedOff = try inspect("BorderedOff")
      XCTAssertEqual(borderedOff.rect.height, 34, accuracy: 0.01)
      XCTAssertEqual(borderedOff.capsule.opacity, 1.0, accuracy: 0.001)
      assertBlended(borderedOff.capsule.background, over: canvasHex, matchesHex: pillHex)
      assertBlended(borderedOff.text.foreground, over: pillHex, matchesHex: disabledTextHex)

      let destructiveBordered = try inspect("Reset")
      XCTAssertEqual(destructiveBordered.rect.height, 34, accuracy: 0.01)
      assertBlended(destructiveBordered.capsule.background, over: canvasHex, matchesHex: pillHex)
      assertColor(destructiveBordered.text.foreground, matchesHex: destructiveHex)

      let prominent = try inspect("Prominent")
      XCTAssertEqual(prominent.rect.height, 34, accuracy: 0.01)
      XCTAssertEqual(prominent.text.font?.size, 17)
      XCTAssertEqual(prominent.text.font?.weight, .medium)
      assertColor(prominent.capsule.background, matchesHex: accentHex)
      assertColor(prominent.text.foreground, matchesHex: 0xFFFFFF)

      let prominentOff = try inspect("ProminentOff")
      XCTAssertEqual(prominentOff.rect.height, 34, accuracy: 0.01)
      assertBlended(prominentOff.capsule.background, over: canvasHex, matchesHex: pillHex)
      assertBlended(prominentOff.text.foreground, over: pillHex, matchesHex: disabledTextHex)

      let destructiveProminent = try inspect("Delete")
      XCTAssertEqual(destructiveProminent.rect.height, 34, accuracy: 0.01)
      assertColor(destructiveProminent.capsule.background, matchesHex: destructiveHex)
      assertColor(destructiveProminent.text.foreground, matchesHex: 0xFFFFFF)

      let tintedProminent = try inspect("Accent")
      XCTAssertEqual(tintedProminent.rect.height, 34, accuracy: 0.01)
      assertColor(tintedProminent.capsule.background, matchesHex: greenHex)
      assertColor(tintedProminent.text.foreground, matchesHex: 0xFFFFFF)
    }
  }

  @MainActor
  func testIOS27ControlSizesMatchMeasuredHeightsAndHorizontalPadding() async throws {
    struct SizeCase {
      let title: String
      let size: ControlSize
      let height: Double
      let horizontalPadding: Double
      let fontSize: CGFloat
    }
    let cases: [SizeCase] = [
      SizeCase(title: "Mini", size: .mini, height: 28, horizontalPadding: 20, fontSize: 15),
      SizeCase(title: "Small", size: .small, height: 28, horizontalPadding: 20, fontSize: 15),
      SizeCase(title: "Regular", size: .regular, height: 34, horizontalPadding: 24, fontSize: 17),
      SizeCase(title: "Large", size: .large, height: 50, horizontalPadding: 40, fontSize: 17),
      SizeCase(title: "Extra", size: .extraLarge, height: 56, horizontalPadding: 48, fontSize: 17),
    ]
    let view = VStack(spacing: 8) {
      ForEach(cases, id: \.title) { item in
        Button { } label: { Text(item.title) }
          .buttonStyle(.borderedProminent)
          .controlSize(item.size)
      }
    }
    let (renderer, backend) = mount(view, appearance: .iOS27, size: Size(width: 360, height: 420))
    defer { renderer.unmount() }

    for item in cases {
      let text = try textNode(titled: item.title, in: backend)
      let buttonID = try enclosingButtonID(for: text.id, in: backend)
      let rect = try frame(buttonID, backend)
      let expectedWidth = Double(item.title.count) * TextMetrics.default.characterWidth + item.horizontalPadding
      XCTAssertEqual(rect.height, item.height, accuracy: 0.01, item.title)
      XCTAssertEqual(rect.width, expectedWidth, accuracy: 0.01, item.title)
      XCTAssertEqual(text.props.font?.size, item.fontSize, item.title)
    }
  }

  @MainActor
  func testIOS27ButtonActionsPressFeedbackAndDisabledGating() async throws {
    var taps: [String] = []
    let view = VStack(spacing: 12) {
      Button("Enable") { taps.append("enabled") }.buttonStyle(.bordered)
      Button("Blocked") { taps.append("disabled") }.buttonStyle(.borderedProminent).disabled(true)
      Button("DefaultTap") { taps.append("default") }
    }
    let (renderer, backend) = mount(view, appearance: .iOS27)
    defer { renderer.unmount() }

    let enabledText = try textNode(titled: "Enable", in: backend)
    let enabledID = try enclosingButtonID(for: enabledText.id, in: backend)
    let enabledRect = try frame(enabledID, backend)
    let enabledCenter = Point(x: enabledRect.minX + enabledRect.width / 2, y: enabledRect.minY + enabledRect.height / 2)

    let restingFill = try XCTUnwrap(descendantShapes(under: enabledID, in: backend).first?.background)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: enabledCenter, timestamp: 1))
    renderer.renderIfNeeded()
    let pressedFill = try XCTUnwrap(descendantShapes(under: enabledID, in: backend).first?.background)
    XCTAssertNotEqual(pressedFill, restingFill)
    XCTAssertTrue(taps.isEmpty)

    renderer.dispatchPointer(PointerEvent(kind: .up, location: enabledCenter, timestamp: 1.1))
    renderer.renderIfNeeded()
    let releasedFill = try XCTUnwrap(descendantShapes(under: enabledID, in: backend).first?.background)
    XCTAssertEqual(releasedFill, restingFill)
    XCTAssertEqual(taps, ["enabled"])

    let blockedID = try enclosingButtonID(for: try textNode(titled: "Blocked", in: backend).id, in: backend)
    let blockedRect = try frame(blockedID, backend)
    let blockedCenter = Point(x: blockedRect.minX + blockedRect.width / 2, y: blockedRect.minY + blockedRect.height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: blockedCenter, timestamp: 2))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: blockedCenter, timestamp: 2.1))
    renderer.dispatchTap(blockedID)
    XCTAssertEqual(taps, ["enabled"])

    let defaultID = try enclosingButtonID(for: try textNode(titled: "DefaultTap", in: backend).id, in: backend)
    renderer.dispatchTap(defaultID)
    XCTAssertEqual(taps, ["enabled", "default"])
  }

  @MainActor
  func testMacOS27CustomStyleAndUnconfiguredNativeDefaultButtonRemainCompatible() async throws {
    struct CustomPillStyle: ButtonStyle {
      func makeBody(configuration: Configuration) -> some View {
        configuration.label
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(Color(hex: 0x123456))
          .padding(.horizontal, 16)
          .frame(height: 40)
          .background(configuration.isPressed ? Color(hex: 0x112233) : Color(hex: 0x654321), in: Capsule())
      }
    }

    var customTaps = 0
    let (iosRenderer, iosBackend) = mount(
      VStack {
        Spacer()
        Button("Custom") { customTaps += 1 }.buttonStyle(CustomPillStyle())
        Spacer()
      },
      appearance: .iOS27
    )
    defer { iosRenderer.unmount() }

    let customText = try textNode(titled: "Custom", in: iosBackend)
    let customButtonID = try enclosingButtonID(for: customText.id, in: iosBackend)
    let customButtonRect = try frame(customButtonID, iosBackend)
    XCTAssertEqual(customButtonRect.height, 40, accuracy: 0.01)
    XCTAssertEqual(customText.props.font?.size, 14)
    XCTAssertEqual(customText.props.font?.weight, .bold)
    assertColor(customText.props.foreground, matchesHex: 0x123456)

    func customShapeNode() throws -> (id: NativeNodeID, props: NativeNodeProps) {
      var found: [(NativeNodeID, NativeNodeProps)] = []
      func walk(_ id: NativeNodeID) {
        if let node = iosBackend.liveNodes[id], node.kind == .shape {
          found.append((id, node.props))
        }
        for child in iosBackend.childrenByParent[id] ?? [] {
          walk(child)
        }
      }
      walk(customButtonID)
      XCTAssertEqual(found.count, 1)
      return try XCTUnwrap(found.first)
    }

    let restingShape = try customShapeNode()
    XCTAssertEqual(restingShape.props.shapeDrawing.box, .capsule)
    XCTAssertEqual(try frame(restingShape.id, iosBackend).height, 40, accuracy: 0.01)
    assertColor(restingShape.props.background, matchesHex: 0x654321)

    let customCenter = Point(
      x: customButtonRect.minX + customButtonRect.width / 2,
      y: customButtonRect.minY + customButtonRect.height / 2
    )
    iosRenderer.dispatchPointer(PointerEvent(kind: .down, location: customCenter, timestamp: 1))
    iosRenderer.renderIfNeeded()
    assertColor(try customShapeNode().props.background, matchesHex: 0x112233)
    XCTAssertEqual(customTaps, 0)

    iosRenderer.dispatchPointer(PointerEvent(kind: .up, location: customCenter, timestamp: 1.1))
    iosRenderer.renderIfNeeded()
    assertColor(try customShapeNode().props.background, matchesHex: 0x654321)
    XCTAssertEqual(customTaps, 1)

    // macOS 27 retains desktop 24pt bordered automatic button and primary destructive ink.
    let (macRenderer, macBackend) = mount(
      VStack {
        Button("Action") {}
        Button("Delete", role: .destructive) {}.buttonStyle(.bordered)
      },
      appearance: .macOS27
    )
    defer { macRenderer.unmount() }
    let macActionID = try enclosingButtonID(for: try textNode(titled: "Action", in: macBackend).id, in: macBackend)
    XCTAssertEqual(try frame(macActionID, macBackend).height, 24, accuracy: 0.01)
    XCTAssertEqual(descendantShapes(under: macActionID, in: macBackend).count, 1)
    XCTAssertLessThan(try textNode(titled: "Delete", in: macBackend).props.foreground?.red ?? 1, 0.2)

    // Unconfigured platform environment keeps usesNativeDefaultButton == true (.button element)
    // and preserves legacy tint/destructive foreground without iOS 27 palette remapping.
    let fakeBackend = FakeBackend()
    let renderer = Renderer(
      backend: fakeBackend,
      root: AnyView(
        VStack {
          Button("Native") {}
          Button("Danger", role: .destructive) {}
          Button("Muted") {}.disabled(true)
          Button("LegacyProminent") {}.buttonStyle(.borderedProminent).tint(.red)
        }
      ),
      size: Size(width: 240, height: 200)
    )
    renderer.mount()
    defer { renderer.unmount() }

    let buttons = (renderer.tree?.children ?? []).filter { $0.kind == .button }
    XCTAssertEqual(buttons.count, 3)
    let expectedBlue = Color.blue._resolvePrimaryColor(in: fakeBackend.environment).resolved(in: .light)
    let expectedRed = Color.red._resolvePrimaryColor(in: fakeBackend.environment).resolved(in: .light)
    XCTAssertEqual(buttons[0].props.foreground, expectedBlue)
    XCTAssertEqual(buttons[1].props.foreground, expectedRed)
    XCTAssertEqual(buttons[2].props.foreground, expectedBlue)
    XCTAssertEqual(buttons[0].props.foreground?.red ?? -1, Color.blue.red, accuracy: 0.001)
    XCTAssertEqual(buttons[1].props.foreground?.green ?? -1, Color.red.green, accuracy: 0.001)
    XCTAssertFalse(buttons[2].props.enabled)

    let legacyProminent = try XCTUnwrap(
      (renderer.tree?.children ?? []).first { $0.kind == .styledButton }
    )
    let legacySem = try XCTUnwrap(legacyProminent.props.semanticControl)
    XCTAssertFalse(legacySem.usesComposedContent)
    XCTAssertEqual(legacySem.tint, Color.red)
  }

  private final class ConfigurableBackend: RenderBackend {
    var environment = EnvironmentValues()
    var tapHandler: ((NodeID) -> Void)?
    var needsRenderCommands: Bool { false }
    func perform(_ commands: [RenderCommand]) {}
  }

  private func allElements(_ node: Element) -> [Element] {
    [node] + node.children.flatMap(allElements)
  }

  @MainActor
  func testExplicitIOS27WithNativeDefaultButtonUsesComposedSwiftUIButtonsLikeLinux() async throws {
    struct CustomTagStyle: ButtonStyle {
      func makeBody(configuration: Configuration) -> some View {
        configuration.label
          .padding(.horizontal, 10)
          .background(Color(hex: 0x224466), in: Capsule())
      }
    }

    let backend = ConfigurableBackend()
    backend.environment.configureHostAppearance(
      default: .iOS27,
      processEnvironment: [:],
      disablesNativeControlOverrides: false
    )
    backend.environment.colorScheme = .dark
    XCTAssertTrue(backend.environment.usesNativeDefaultButton)
    XCTAssertTrue(backend.environment.usesConfiguredIOS27Appearance)

    let renderer = Renderer(
      backend: backend,
      root: AnyView(
        VStack {
          Button("Action") {}
          Button("Disabled") {}.disabled(true)
          Button("Delete", role: .destructive) {}
          Button("Go") {}.buttonStyle(.borderedProminent)
          Button("Eco") {}.buttonStyle(.borderedProminent).tint(.green)
          Button("Custom") {}.buttonStyle(CustomTagStyle())
        }
      ),
      size: Size(width: 240, height: 320)
    )
    renderer.mount()
    defer { renderer.unmount() }

    let children = renderer.tree?.children ?? []
    XCTAssertTrue(
      children.allSatisfy { $0.kind == .styledButton },
      "Explicit iOS27 must compose even when usesNativeDefaultButton is true (e.g. Harmony mobile)"
    )
    XCTAssertEqual(children.count, 6)

    // Automatic button uses BorderlessButtonStyle (no capsule shape) with iOS 27 dark blue.
    let actionSem = try XCTUnwrap(children[0].props.semanticControl)
    XCTAssertEqual(actionSem.styleName, "automatic")
    XCTAssertTrue(actionSem.usesComposedContent)
    assertColor(actionSem.tint, matchesHex: 0x0091FF)
    XCTAssertTrue(allElements(children[0]).filter { $0.kind == .shape }.isEmpty)
    let actionText = try XCTUnwrap(allElements(children[0]).first { $0.kind == .text })
    XCTAssertEqual(actionText.props.font?.size, 17)
    assertColor(actionText.props.foreground, matchesHex: 0x0091FF)

    // Disabled automatic button preserves iOS 27 disabled ink instead of host override.
    let disabledSem = try XCTUnwrap(children[1].props.semanticControl)
    XCTAssertTrue(disabledSem.usesComposedContent)
    let disabledText = try XCTUnwrap(allElements(children[1]).first { $0.kind == .text })
    XCTAssertFalse(disabledText.props.enabled)
    assertBlended(disabledText.props.foreground, over: 0x000000, matchesHex: 0x464649)

    // Destructive automatic button preserves iOS 27 destructive ink.
    let destructiveSem = try XCTUnwrap(children[2].props.semanticControl)
    XCTAssertTrue(destructiveSem.usesComposedContent)
    XCTAssertEqual(destructiveSem.subtitle, "destructive")
    let destructiveText = try XCTUnwrap(allElements(children[2]).first { $0.kind == .text })
    assertColor(destructiveText.props.foreground, matchesHex: 0xFF4245)

    // Built-in prominent buttons stay composed and carry resolved iOS 27 dark tints.
    let goSem = try XCTUnwrap(children[3].props.semanticControl)
    let ecoSem = try XCTUnwrap(children[4].props.semanticControl)
    XCTAssertEqual(goSem.kind, "button")
    XCTAssertEqual(goSem.styleName, "borderedProminent")
    XCTAssertTrue(goSem.usesComposedContent)
    XCTAssertTrue(ecoSem.usesComposedContent)
    assertColor(goSem.tint, matchesHex: 0x0091FF)
    assertColor(ecoSem.tint, matchesHex: 0x30D158)

    // Custom ButtonStyle remains composed without a built-in semanticControl override.
    XCTAssertNil(children[5].props.semanticControl)
  }

  @MainActor
  func testUnconfiguredDisabledNativeDefaultButtonPreservesDestructiveLabelForeground() async throws {
    let backend = FakeNativeBackend()
    let view = HStack(spacing: 8) {
      Button("Add App…") {}
      Button("Clear…", role: .destructive) {}
      Button("Compact") {}.controlSize(.small)
    }
    .environment(\.usesNativeDefaultButton, false)

    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.mount()
    defer { renderer.unmount() }

    let buttons = backend.liveNodes.values.filter { $0.kind == .button }
    XCTAssertEqual(buttons.count, 3)
    for button in buttons {
      XCTAssertTrue(button.props.isStyledButton)
      XCTAssertTrue(button.props.text.isEmpty)
    }

    let matchingClearNodes = backend.liveNodes.values.filter { $0.props.text == "Clear…" }
    XCTAssertEqual(matchingClearNodes.count, 1)
    XCTAssertEqual(matchingClearNodes.first?.kind, .text)
    XCTAssertGreaterThan(matchingClearNodes.first?.props.foreground?.red ?? 0, 0.7)
  }

  @MainActor
  func testIOS27BorderedExplicitTintFillPrioritiesCustomColorsAndPressFeedback() async throws {
    struct Case {
      let title: String
      let role: ButtonRole?
      let tint: Color?
      let disabled: Bool
      let toggle: Bool?
      let lightBg, darkBg: UInt32
      let lightFg, darkFg: UInt32?
    }
    let custom = Color(hex: 0x6633CC)
    let dynamicTint = Color { $0 == .dark ? (0.9, 0.1, 0.1, 1) : (0.1, 0.5, 0.9, 1) }
    let cases: [Case] = [
      .init(title: "NoTint", role: nil, tint: nil, disabled: false, toggle: nil, lightBg: 0xE9E9EB, darkBg: 0x39393D, lightFg: 0x0088FF, darkFg: 0x0091FF),
      .init(title: "DestrNoTint", role: .destructive, tint: nil, disabled: false, toggle: nil, lightBg: 0xE9E9EB, darkBg: 0x39393D, lightFg: 0xFF383C, darkFg: 0xFF4245),
      .init(title: "BlueTint", role: nil, tint: .blue, disabled: false, toggle: nil, lightBg: 0xD1EAFF, darkBg: 0x153956, lightFg: 0x0088FF, darkFg: 0x0091FF),
      .init(title: "RedTint", role: nil, tint: .red, disabled: false, toggle: nil, lightBg: 0xFFDBDC, darkBg: 0x492426, lightFg: 0xFF383C, darkFg: 0xFF4245),
      .init(title: "DestrRed", role: .destructive, tint: .red, disabled: false, toggle: nil, lightBg: 0xFFDBDC, darkBg: 0x492426, lightFg: 0xFF383C, darkFg: 0xFF4245),
      .init(title: "DestrBlue", role: .destructive, tint: .blue, disabled: false, toggle: nil, lightBg: 0xFFDBDC, darkBg: 0x492426, lightFg: 0xFF383C, darkFg: 0xFF4245),
      .init(title: "GreenTint", role: nil, tint: .green, disabled: false, toggle: nil, lightBg: 0xDAF5E1, darkBg: 0x21492D, lightFg: 0x34C759, darkFg: 0x30D158),
      .init(title: "PurpleTint", role: nil, tint: .purple, disabled: false, toggle: nil, lightBg: 0xF6DAF9, darkBg: 0x4C2253, lightFg: 0xCB30E0, darkFg: 0xDB34F2),
      .init(title: "OrangeTint", role: nil, tint: .orange, disabled: false, toggle: nil, lightBg: 0xFFEAD8, darkBg: 0x553A22, lightFg: 0xFF8D28, darkFg: 0xFF9230),
      .init(title: "CustomTint", role: nil, tint: custom, disabled: false, toggle: nil, lightBg: 0xE3DAF6, darkBg: 0x2F224A, lightFg: 0x6633CC, darkFg: 0x6633CC),
      .init(title: "DynamicTint", role: nil, tint: dynamicTint, disabled: false, toggle: nil, lightBg: 0xD6E8FA, darkBg: 0x4E1B1D, lightFg: 0x1A80E6, darkFg: 0xE61A1A),
      .init(title: "DisabledBlue", role: nil, tint: .blue, disabled: true, toggle: nil, lightBg: 0xE9E9EB, darkBg: 0x39393D, lightFg: nil, darkFg: nil),
      .init(title: "ToggleOff", role: nil, tint: .green, disabled: false, toggle: false, lightBg: 0xE9E9EB, darkBg: 0x39393D, lightFg: 0x34C759, darkFg: 0x30D158),
    ]
    for scheme in [ColorScheme.light, .dark] {
      let backdrop: UInt32 = scheme == .dark ? 0x1C1C1E : 0xFFFFFF
      let view = VStack(spacing: 8) {
        ForEach(cases, id: \.title) { item in
          let base = Button(role: item.role) { } label: { Text(item.title) }
            .buttonStyle(.bordered)
            .disabled(item.disabled)
            .environment(\.buttonToggleSelection, item.toggle)
          if let tint = item.tint { base.tint(tint) } else { base }
        }
        Button { } label: { Text("ToggleOn") }
          .buttonStyle(.bordered).tint(.green).environment(\.buttonToggleSelection, true)
      }
      let (renderer, backend) = mount(view, appearance: .iOS27, colorScheme: scheme, size: Size(width: 360, height: 640))
      defer { renderer.unmount() }
      for item in cases {
        let text = try textNode(titled: item.title, in: backend)
        let buttonID = try enclosingButtonID(for: text.id, in: backend)
        let fill = try XCTUnwrap(descendantShapes(under: buttonID, in: backend).first?.background)
        assertBlended(fill, over: backdrop, matchesHex: scheme == .dark ? item.darkBg : item.lightBg)
        if let fg = scheme == .dark ? item.darkFg : item.lightFg {
          assertColor(text.props.foreground, matchesHex: fg)
        }
      }
      let toggleOnID = try enclosingButtonID(for: try textNode(titled: "ToggleOn", in: backend).id, in: backend)
      assertColor(descendantShapes(under: toggleOnID, in: backend).first?.background, matchesHex: scheme == .dark ? 0x30D158 : 0x34C759, opacity: 0.16)
      let blueID = try enclosingButtonID(for: try textNode(titled: "BlueTint", in: backend).id, in: backend)
      let rect = try frame(blueID, backend)
      let center = Point(x: rect.minX + rect.width / 2, y: rect.minY + rect.height / 2)
      let resting = try XCTUnwrap(descendantShapes(under: blueID, in: backend).first?.background)
      renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 1))
      renderer.renderIfNeeded()
      let pressed = try XCTUnwrap(descendantShapes(under: blueID, in: backend).first?.background)
      XCTAssertGreaterThan(pressed.opacity, resting.opacity)
      renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 1.1))
      renderer.renderIfNeeded()
      XCTAssertEqual(descendantShapes(under: blueID, in: backend).first?.background, resting)
    }
  }
}
