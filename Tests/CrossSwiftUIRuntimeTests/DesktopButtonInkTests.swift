import XCTest
@testable import CrossSwiftUIRuntime

private struct ToggleableDisabledButtonHost: View {
  @Binding var disabled: Bool
  let onTap: () -> Void

  var body: some View {
    VStack(spacing: 8) {
      Button("Action", action: onTap)
        .buttonStyle(.bordered)
        .disabled(disabled)
      Button("Secondary", action: onTap)
        .buttonStyle(.borderless)
        .disabled(disabled)
    }
  }
}

final class DesktopButtonInkTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size = Size(width: 360, height: 320)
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
  private func clickCenter(
    of id: NativeNodeID,
    in renderer: NativeRenderer,
    backend: FakeNativeBackend,
    timestamp: Double = 1
  ) throws {
    let rect = try rootFrame(id, backend)
    let point = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.1))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func subtreeIDs(
    from rootID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [NativeNodeID] {
    var result: [NativeNodeID] = []
    var stack = [rootID]
    while let current = stack.popLast() {
      result.append(current)
      stack.append(contentsOf: backend.childrenByParent[current] ?? [])
    }
    return result
  }

  @MainActor
  private func effectiveOpacity(
    of id: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> Double {
    var opacity = backend.liveNodes[id]?.props.opacity ?? 1.0
    var current = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key {
      opacity *= backend.liveNodes[parent]?.props.opacity ?? 1.0
      current = parent
    }
    return opacity
  }

  @MainActor
  private func textNode(
    titled title: String,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps) {
    let match = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == title },
      "Missing text node '\(title)'"
    )
    return (match.key, match.value.props)
  }

  @MainActor
  private func buttonNode(
    labeled title: String,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps) {
    let match = try XCTUnwrap(
      backend.liveNodes.first {
        $0.value.kind == .button
          && ($0.value.props.accessibilityLabel == title || $0.value.props.text == title)
      },
      "Missing button node '\(title)'"
    )
    return (match.key, match.value.props)
  }

  private func assertResolvedRGBA(
    _ actual: Color?,
    red: Double,
    green: Double,
    blue: Double,
    opacity: Double,
    in env: EnvironmentValues,
    accuracy: Double = 0.01,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let resolved = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    XCTAssertEqual(Double(resolved.red), red, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(resolved.green), green, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(resolved.blue), blue, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(resolved.opacity), opacity, accuracy: accuracy, file: file, line: line)
  }

  @MainActor
  func testMacOS27DisabledButtonsFollowWindowActivityWithoutLayerOpacity() async throws {
    for scheme in [ColorScheme.light, .dark] {
      for activeWindow in [false, true] {
        let view = VStack(spacing: 8) {
          Button("Default") {}.disabled(true)
          Button("Bordered") {}.buttonStyle(.bordered).disabled(true)
          Button("Delete", role: .destructive) {}.buttonStyle(.bordered).disabled(true)
          Button("Prominent") {}.buttonStyle(.borderedProminent).disabled(true)
          Button("Enabled") {}.buttonStyle(.bordered)
        }

        let (renderer, backend) = mount(view, configure: { env in
          env.configureAppearance(.macOS27)
          env.colorScheme = scheme
          env.desktopWindowActive = activeWindow
        })
        defer { renderer.unmount() }

        let expectedChannel = scheme == .dark ? 1.0 : 0.0
        let expectedAlpha = scheme == .dark ? 0.34 : 0.36
        let expectedBgAlpha = scheme == .dark ? 0.045 : 0.04

        let enabledText = try textNode(titled: "Enabled", in: backend)
        let enabledResolved = try XCTUnwrap(enabledText.1.foreground).resolve(in: backend.environment)
        XCTAssertEqual(Double(enabledResolved.opacity), 216.0 / 255.0, accuracy: 0.01)

        for title in ["Default", "Bordered", "Delete", "Prominent"] {
          let (btnID, btnProps) = try buttonNode(labeled: title, in: backend)
          XCTAssertFalse(btnProps.enabled, "\(title) should be disabled")

          // No node inside a disabled macOS 27 button may rely on layer opacity dimming.
          for nodeID in subtreeIDs(from: btnID, in: backend) {
            let props = try XCTUnwrap(backend.liveNodes[nodeID]?.props)
            XCTAssertEqual(
              props.opacity,
              1.0,
              accuracy: 0.001,
              "\(title) node \(nodeID) must not use layer opacity for disabled ink"
            )
          }

          let tinted = activeWindow && title == "Prominent"
          let inkChannel = tinted ? 1.0 : expectedChannel
          let (_, labelProps) = try textNode(titled: title, in: backend)
          try assertResolvedRGBA(
            labelProps.foreground,
            red: inkChannel,
            green: inkChannel,
            blue: inkChannel,
            opacity: tinted ? 0.51 : expectedAlpha,
            in: backend.environment
          )
          let disabledResolved = try XCTUnwrap(labelProps.foreground).resolve(in: backend.environment)
          XCTAssertLessThan(
            Double(disabledResolved.opacity),
            Double(enabledResolved.opacity) * (tinted ? 0.65 : 0.5),
            "\(title) disabled ink must be clearly weaker than enabled ink"
          )

          let shapeProps = try XCTUnwrap(
            subtreeIDs(from: btnID, in: backend)
              .compactMap { backend.liveNodes[$0] }
              .first { $0.kind == .shape }?.props,
            "\(title) should preserve its disabled surface shape"
          )
          if tinted {
            let blue = scheme == .dark ? (7.0, 84.0, 176.0) : (100.0, 164.0, 255.0)
            try assertResolvedRGBA(
              shapeProps.background, red: blue.0 / 255, green: blue.1 / 255, blue: blue.2 / 255,
              opacity: 1, in: backend.environment
            )
            continue
          }
          try assertResolvedRGBA(
            shapeProps.background,
            red: expectedChannel,
            green: expectedChannel,
            blue: expectedChannel,
            opacity: expectedBgAlpha,
            in: backend.environment
          )
        }
      }
    }
  }

  @MainActor
  func testMacOS27DisabledBorderlessLinkAndPlainButtonsUseSemanticForeground() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let view = VStack(spacing: 8) {
        Button("BorderlessEnabled") {}
          .buttonStyle(.borderless)
        Button("BorderlessDisabled") {}
          .buttonStyle(.borderless)
          .disabled(true)
        Button("BorderlessSecondaryEnabled") {}
          .buttonStyle(.borderless)
          .foregroundColor(.secondary)
        Button("BorderlessSecondaryDisabled") {}
          .buttonStyle(.borderless)
          .foregroundColor(.secondary)
          .disabled(true)
        Button("LinkEnabled") {}
          .buttonStyle(.link)
        Button("LinkDisabled") {}
          .buttonStyle(.link)
          .disabled(true)
        Button("PlainEnabled") {}
          .buttonStyle(.plain)
        Button("PlainDisabled") {}
          .buttonStyle(.plain)
          .disabled(true)
      }

      let (renderer, backend) = mount(view, configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = scheme
        env.desktopWindowActive = false
      })
      defer { renderer.unmount() }

      let expectedChannel = scheme == .dark ? 1.0 : 0.0
      let expectedDisabledAlpha = scheme == .dark ? 0.34 : 0.36

      // Enabled borderless and plain keep desktop primary ink; secondary keeps Color.secondary.
      let (_, borderlessEnabled) = try textNode(titled: "BorderlessEnabled", in: backend)
      try assertResolvedRGBA(
        borderlessEnabled.foreground,
        red: expectedChannel,
        green: expectedChannel,
        blue: expectedChannel,
        opacity: 216.0 / 255.0,
        in: backend.environment
      )

      let (_, secondaryEnabled) = try textNode(titled: "BorderlessSecondaryEnabled", in: backend)
      let expectedSecondary = Color.secondary.resolve(in: backend.environment)
      try assertResolvedRGBA(
        secondaryEnabled.foreground,
        red: Double(expectedSecondary.red),
        green: Double(expectedSecondary.green),
        blue: Double(expectedSecondary.blue),
        opacity: Double(expectedSecondary.opacity),
        in: backend.environment
      )

      let (_, linkEnabled) = try textNode(titled: "LinkEnabled", in: backend)
      let expectedAccent = Color.accentColor.resolve(in: backend.environment)
      try assertResolvedRGBA(
        linkEnabled.foreground,
        red: Double(expectedAccent.red),
        green: Double(expectedAccent.green),
        blue: Double(expectedAccent.blue),
        opacity: Double(expectedAccent.opacity),
        in: backend.environment
      )

      let (_, plainEnabled) = try textNode(titled: "PlainEnabled", in: backend)
      try assertResolvedRGBA(
        plainEnabled.foreground,
        red: expectedChannel,
        green: expectedChannel,
        blue: expectedChannel,
        opacity: 216.0 / 255.0,
        in: backend.environment
      )

      // Disabled borderless, link, and plain all dim via foreground color with opacity == 1.0.
      for title in [
        "BorderlessDisabled",
        "BorderlessSecondaryDisabled",
        "LinkDisabled",
        "PlainDisabled",
      ] {
        let (_, props) = try textNode(titled: title, in: backend)
        XCTAssertEqual(props.opacity, 1.0, accuracy: 0.001, "\(title) must not use opacity dimming")
        try assertResolvedRGBA(
          props.foreground,
          red: expectedChannel,
          green: expectedChannel,
          blue: expectedChannel,
          opacity: expectedDisabledAlpha,
          in: backend.environment
        )
      }

      // Disabled borderless secondary must be visibly weaker than enabled borderless secondary.
      let (_, secondaryDisabled) = try textNode(titled: "BorderlessSecondaryDisabled", in: backend)
      let disabledSecResolved = try XCTUnwrap(secondaryDisabled.foreground).resolve(in: backend.environment)
      XCTAssertLessThan(Double(disabledSecResolved.opacity), Double(expectedSecondary.opacity))
    }
  }

  @MainActor
  func testMacOS27DisabledMixedAndCustomLabelsDimExplicitColorsAndRichRuns() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let view = VStack(spacing: 10) {
        Button {} label: {
          HStack(spacing: 6) {
            Text("PrimaryPart")
            Text("SecondaryPart").foregroundColor(.secondary)
            Text("RedPart").foregroundColor(.red)
          }
        }
        .buttonStyle(.bordered)
        .disabled(true)

        Button {} label: {
          HStack(spacing: 6) {
            Text("EnabledRed").foregroundColor(.red)
            Text("EnabledSecondary").foregroundColor(.secondary)
          }
        }
        .buttonStyle(.bordered)

        Button {} label: {
          (Text("Lead ") + Text("AccentRun").foregroundColor(.blue))
        }
        .buttonStyle(.borderless)
        .disabled(true)

        Button {} label: {
          HStack(spacing: 4) {
            Text("BorderlessInnerSecondary").foregroundColor(.secondary)
          }
        }
        .buttonStyle(.borderless)
        .disabled(true)

        Button {} label: {
          HStack(spacing: 4) {
            Text("ProminentBase")
            Text("ProminentOrange").foregroundColor(.orange)
          }
        }
        .buttonStyle(.borderedProminent)
        .disabled(true)
      }

      let (renderer, backend) = mount(view, configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = scheme
      })
      defer { renderer.unmount() }

      let expectedChannel = scheme == .dark ? 1.0 : 0.0
      let expectedDisabledAlpha = scheme == .dark ? 0.34 : 0.36

      // Default text in mixed disabled label uses semantic disabled ink.
      let (_, primaryPart) = try textNode(titled: "PrimaryPart", in: backend)
      XCTAssertEqual(primaryPart.opacity, 1.0, accuracy: 0.001)
      try assertResolvedRGBA(
        primaryPart.foreground,
        red: expectedChannel,
        green: expectedChannel,
        blue: expectedChannel,
        opacity: expectedDisabledAlpha,
        in: backend.environment
      )

      // Explicit .secondary inside mixed label scales down below disabled primary.
      let expectedSecondary = Color.secondary.resolve(in: backend.environment)
      let (_, secondaryPart) = try textNode(titled: "SecondaryPart", in: backend)
      XCTAssertEqual(secondaryPart.opacity, 1.0, accuracy: 0.001)
      try assertResolvedRGBA(
        secondaryPart.foreground,
        red: Double(expectedSecondary.red),
        green: Double(expectedSecondary.green),
        blue: Double(expectedSecondary.blue),
        opacity: Double(expectedSecondary.opacity) * DesktopButtonMetrics.disabledExplicitColorScale,
        in: backend.environment
      )

      // Explicit .red preserves its red hue while dimming via foreground alpha.
      let expectedRed = Color.red.resolve(in: backend.environment)
      let (_, redPart) = try textNode(titled: "RedPart", in: backend)
      XCTAssertEqual(redPart.opacity, 1.0, accuracy: 0.001)
      try assertResolvedRGBA(
        redPart.foreground,
        red: Double(expectedRed.red),
        green: Double(expectedRed.green),
        blue: Double(expectedRed.blue),
        opacity: DesktopButtonMetrics.disabledExplicitColorScale,
        in: backend.environment
      )

      // Enabled custom label keeps full custom colors untouched.
      let (_, enabledRed) = try textNode(titled: "EnabledRed", in: backend)
      try assertResolvedRGBA(
        enabledRed.foreground,
        red: Double(expectedRed.red),
        green: Double(expectedRed.green),
        blue: Double(expectedRed.blue),
        opacity: 1.0,
        in: backend.environment
      )
      let (_, enabledSecondary) = try textNode(titled: "EnabledSecondary", in: backend)
      try assertResolvedRGBA(
        enabledSecondary.foreground,
        red: Double(expectedSecondary.red),
        green: Double(expectedSecondary.green),
        blue: Double(expectedSecondary.blue),
        opacity: Double(expectedSecondary.opacity),
        in: backend.environment
      )

      // Borderless inner secondary label dims without layer opacity.
      let (_, innerSecondary) = try textNode(titled: "BorderlessInnerSecondary", in: backend)
      XCTAssertEqual(innerSecondary.opacity, 1.0, accuracy: 0.001)
      try assertResolvedRGBA(
        innerSecondary.foreground,
        red: Double(expectedSecondary.red),
        green: Double(expectedSecondary.green),
        blue: Double(expectedSecondary.blue),
        opacity: Double(expectedSecondary.opacity) * DesktopButtonMetrics.disabledExplicitColorScale,
        in: backend.environment
      )

      // Disabled borderedProminent custom label dims both default and custom-colored children.
      let (_, prominentBase) = try textNode(titled: "ProminentBase", in: backend)
      try assertResolvedRGBA(
        prominentBase.foreground,
        red: 1.0,
        green: 1.0,
        blue: 1.0,
        opacity: 0.51,
        in: backend.environment
      )
      let expectedOrange = Color.orange.resolve(in: backend.environment)
      let (_, prominentOrange) = try textNode(titled: "ProminentOrange", in: backend)
      try assertResolvedRGBA(
        prominentOrange.foreground,
        red: Double(expectedOrange.red),
        green: Double(expectedOrange.green),
        blue: Double(expectedOrange.blue),
        opacity: DesktopButtonMetrics.disabledExplicitColorScale,
        in: backend.environment
      )

      // Concatenated Text runs inherit disabled foreground on default runs and dim explicit run colors.
      let richNode = try XCTUnwrap(
        backend.liveNodes.values.first { $0.kind == .text && $0.props.textRuns.count == 2 }
      )
      XCTAssertEqual(richNode.props.opacity, 1.0, accuracy: 0.001)
      try assertResolvedRGBA(
        richNode.props.foreground,
        red: expectedChannel,
        green: expectedChannel,
        blue: expectedChannel,
        opacity: expectedDisabledAlpha,
        in: backend.environment
      )
      XCTAssertNil(richNode.props.textRuns[0].foreground)
      let expectedBlue = Color.blue.resolve(in: backend.environment)
      try assertResolvedRGBA(
        richNode.props.textRuns[1].foreground,
        red: Double(expectedBlue.red),
        green: Double(expectedBlue.green),
        blue: Double(expectedBlue.blue),
        opacity: DesktopButtonMetrics.disabledExplicitColorScale,
        in: backend.environment
      )
    }
  }

  @MainActor
  func testMacOS27LiveDisabledToggleInheritedStyleAndActionSemantics() async throws {
    var disabled = true
    var taps = 0
    let binding = Binding(get: { disabled }, set: { disabled = $0 })

    let (renderer, backend) = mount(
      ToggleableDisabledButtonHost(disabled: binding, onTap: { taps += 1 }),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
      }
    )
    defer { renderer.unmount() }

    let (actionBtnID, _) = try buttonNode(labeled: "Action", in: backend)
    let (secondaryBtnID, _) = try buttonNode(labeled: "Secondary", in: backend)

    // Disabled buttons ignore pointer taps and show disabled foreground ink.
    try clickCenter(of: actionBtnID, in: renderer, backend: backend, timestamp: 1)
    try clickCenter(of: secondaryBtnID, in: renderer, backend: backend, timestamp: 2)
    XCTAssertEqual(taps, 0)
    try assertResolvedRGBA(
      try textNode(titled: "Action", in: backend).1.foreground,
      red: 0, green: 0, blue: 0, opacity: 0.36,
      in: backend.environment
    )
    try assertResolvedRGBA(
      try textNode(titled: "Secondary", in: backend).1.foreground,
      red: 0, green: 0, blue: 0, opacity: 0.36,
      in: backend.environment
    )

    // Re-enabling restores full primary ink and pointer activation.
    disabled = false
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let (enabledActionID, _) = try buttonNode(labeled: "Action", in: backend)
    let (enabledSecondaryID, _) = try buttonNode(labeled: "Secondary", in: backend)
    try assertResolvedRGBA(
      try textNode(titled: "Action", in: backend).1.foreground,
      red: 0, green: 0, blue: 0, opacity: 216.0 / 255.0,
      in: backend.environment
    )
    try assertResolvedRGBA(
      try textNode(titled: "Secondary", in: backend).1.foreground,
      red: 0, green: 0, blue: 0, opacity: 216.0 / 255.0,
      in: backend.environment
    )
    try clickCenter(of: enabledActionID, in: renderer, backend: backend, timestamp: 3)
    try clickCenter(of: enabledSecondaryID, in: renderer, backend: backend, timestamp: 4)
    XCTAssertEqual(taps, 2)

    // Inherited .buttonStyle on a parent container uses the same disabled ink semantics.
    let (inheritedRenderer, inheritedBackend) = mount(
      VStack {
        Button("Inherited") {}
      }
      .buttonStyle(.bordered)
      .disabled(true),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { inheritedRenderer.unmount() }

    let (_, inheritedLabel) = try textNode(titled: "Inherited", in: inheritedBackend)
    XCTAssertEqual(inheritedLabel.opacity, 1.0, accuracy: 0.001)
    try assertResolvedRGBA(
      inheritedLabel.foreground,
      red: 1, green: 1, blue: 1, opacity: 0.34,
      in: inheritedBackend.environment
    )
  }

  @MainActor
  func testNonMacOS27AppearancesPreserveExistingDisabledBehavior() async throws {
    // iOS 27 keeps MobileButtonPalette disabled colors and PlainButtonStyle opacity.
    let (iosRenderer, iosBackend) = mount(
      VStack(spacing: 8) {
        Button("IOSBordered") {}.buttonStyle(.bordered).disabled(true)
        Button("IOSBorderless") {}.buttonStyle(.borderless).disabled(true)
        Button("IOSPlain") {}.buttonStyle(.plain).disabled(true)
      },
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .light
      }
    )
    defer { iosRenderer.unmount() }

    let expectedFilled = MobileButtonPalette.filledDisabledForeground.resolve(in: iosBackend.environment)
    let expectedBorderless = MobileButtonPalette.borderlessDisabledForeground.resolve(in: iosBackend.environment)
    try assertResolvedRGBA(
      try textNode(titled: "IOSBordered", in: iosBackend).1.foreground,
      red: Double(expectedFilled.red),
      green: Double(expectedFilled.green),
      blue: Double(expectedFilled.blue),
      opacity: Double(expectedFilled.opacity),
      in: iosBackend.environment
    )
    try assertResolvedRGBA(
      try textNode(titled: "IOSBorderless", in: iosBackend).1.foreground,
      red: Double(expectedBorderless.red),
      green: Double(expectedBorderless.green),
      blue: Double(expectedBorderless.blue),
      opacity: Double(expectedBorderless.opacity),
      in: iosBackend.environment
    )
    XCTAssertEqual(
      effectiveOpacity(of: try textNode(titled: "IOSPlain", in: iosBackend).0, in: iosBackend),
      0.40,
      accuracy: 0.001
    )

    // Unconfigured legacy appearance preserves legacy opacity and prominent disabled alpha.
    let (legacyRenderer, legacyBackend) = mount(
      VStack(spacing: 8) {
        Button("LegacyBordered") {}.buttonStyle(.bordered).disabled(true)
        Button("LegacyProminent") {}.buttonStyle(.borderedProminent).disabled(true)
        Button("LegacyBorderless") {}.buttonStyle(.borderless).disabled(true)
      },
      configure: { env in
        env.colorScheme = .dark
      }
    )
    defer { legacyRenderer.unmount() }

    let (legacyBorderedTextID, _) = try textNode(titled: "LegacyBordered", in: legacyBackend)
    XCTAssertEqual(
      effectiveOpacity(of: legacyBorderedTextID, in: legacyBackend),
      0.42,
      accuracy: 0.01,
      "Legacy disabled bordered button should preserve 0.42 opacity"
    )
    try assertResolvedRGBA(
      try textNode(titled: "LegacyProminent", in: legacyBackend).1.foreground,
      red: 1, green: 1, blue: 1, opacity: 0.42,
      in: legacyBackend.environment
    )
    let (legacyBorderlessTextID, _) = try textNode(titled: "LegacyBorderless", in: legacyBackend)
    XCTAssertEqual(
      effectiveOpacity(of: legacyBorderlessTextID, in: legacyBackend),
      0.40,
      accuracy: 0.01,
      "Legacy disabled borderless button should preserve 0.40 opacity"
    )
  }
}
