import XCTest
@testable import CrossSwiftUIRuntime

private struct CustomBadgeToggleStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    Button {
      configuration.isOn.toggle()
    } label: {
      HStack(spacing: 6) {
        Text(configuration.isOn ? "ON" : "OFF")
        configuration.label
      }
    }
    .buttonStyle(.plain)
  }
}

final class ToggleAppearanceTests: XCTestCase {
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
  private func clickCenter(
    of id: NativeNodeID,
    in renderer: NativeRenderer,
    backend: FakeNativeBackend,
    timestamp: Double = 1
  ) throws {
    let rect = try frame(id, backend)
    let point = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.1))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func descendantShapes(
    of parentID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [(NativeNodeID, NativeNodeProps)] {
    var result: [(NativeNodeID, NativeNodeProps)] = []
    var stack = backend.childrenByParent[parentID] ?? []
    while let current = stack.popLast() {
      if let entry = backend.liveNodes[current] {
        if entry.kind == .shape {
          result.append((current, entry.props))
        }
        stack.append(contentsOf: backend.childrenByParent[current] ?? [])
      }
    }
    return result
  }

  private func assertColor(
    _ actual: Color?,
    matchesHex hex: UInt32,
    in env: EnvironmentValues,
    accuracy: Double = 0.005,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let color = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    let expected = Color(hex: hex).resolve(in: env)
    XCTAssertEqual(Double(color.red), Double(expected.red), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.green), Double(expected.green), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.blue), Double(expected.blue), accuracy: accuracy, file: file, line: line)
  }

  @MainActor
  func testMacOS27DefaultAndAutomaticToggleRenderLeftCheckboxWithInteractionAndAccessibility() async throws {
    for explicitAutomatic in [false, true] {
      var value = false
      let binding = Binding(get: { value }, set: { value = $0 })
      let view = VStack(alignment: .leading, spacing: 12) {
        Group {
          if explicitAutomatic {
            Toggle("Option", isOn: binding).toggleStyle(.automatic)
          } else {
            Toggle("Option", isOn: binding)
          }
        }
        Toggle("Hidden", isOn: .constant(true)).labelsHidden()
        Toggle("Disabled", isOn: binding).disabled(true)
      }

      let (renderer, backend) = mount(view, configure: { env in
        env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
      })
      defer { renderer.unmount() }

      XCTAssertNil(renderer.firstNodeID(of: .toggle))
      XCTAssertNil(renderer.firstNodeID(of: .checkbox))

      let labelNode = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Option"
      })
      XCTAssertEqual(labelNode.value.props.font?.size, 13)

      let optionButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Option"
      })
      let indicatorShape = try XCTUnwrap(descendantShapes(of: optionButton.key, in: backend).first { id, props in
        guard let rect = backend.nodeFrames[id] else { return false }
        return abs(rect.width - 16) < 0.01 && abs(rect.height - 16) < 0.01
          && abs(props.cornerRadius - 4.5) < 0.01
      })

      let indicatorFrame = try frame(indicatorShape.0, backend)
      let labelFrame = try frame(labelNode.key, backend)
      XCTAssertLessThan(indicatorFrame.maxX, labelFrame.minX, "macOS 27 default toggle places checkbox on the left of its label")
      XCTAssertEqual(indicatorFrame.width, 16, accuracy: 0.01)
      XCTAssertEqual(indicatorFrame.height, 16, accuracy: 0.01)

      // Hidden label default toggle keeps exact 16x16 box and accessibility label.
      let hiddenButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Hidden"
      })
      let hiddenFrame = try frame(hiddenButton.key, backend)
      XCTAssertEqual(hiddenFrame.width, 16, accuracy: 0.01)
      XCTAssertEqual(hiddenFrame.height, 16, accuracy: 0.01)

      // Clicking the checkbox row toggles the binding.
      try clickCenter(of: optionButton.key, in: renderer, backend: backend, timestamp: 1)
      XCTAssertTrue(value)

      // Disabled default toggle does not mutate the binding.
      let disabledButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Disabled"
      })
      XCTAssertFalse(disabledButton.value.props.enabled)
      try clickCenter(of: disabledButton.key, in: renderer, backend: backend, timestamp: 2)
      XCTAssertTrue(value)
    }
  }

  @MainActor
  func testMacOS27GroupedFormDefaultToggleUsesCompactTrailingSwitch() async throws {
    var enabled = true
    let binding = Binding(get: { enabled }, set: { enabled = $0 })
    let view = Form {
      Section("General") {
        Toggle("Launch at login", isOn: binding)
      }
    }
    .formStyle(.grouped)

    let (renderer, backend) = mount(view, configure: { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    })
    defer { renderer.unmount() }

    let label = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Launch at login"
    })
    let switchButton = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Launch at login"
    })
    let labelFrame = try frame(label.key, backend)
    let trackFrame = try frame(switchButton.key, backend)
    XCTAssertEqual(trackFrame.width, 36, accuracy: 0.01)
    XCTAssertEqual(trackFrame.height, 16, accuracy: 0.01)
    XCTAssertGreaterThan(trackFrame.minX, labelFrame.maxX)
    XCTAssertEqual(label.value.props.font?.size, 13)

    try clickCenter(of: switchButton.key, in: renderer, backend: backend, timestamp: 1)
    XCTAssertFalse(enabled)
  }

  @MainActor
  func testDisabledSelectedSwitchRetainsActiveTintAndOpaqueThumb() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let view = Toggle("Switch", isOn: .constant(true)).toggleStyle(.switch).disabled(true)
      let (renderer, backend) = mount(view, configure: { env in
        env.configureAppearance(.macOS27)
        env.desktopWindowActive = true
        env.colorScheme = scheme
      })
      defer { renderer.unmount() }
      let button = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .button })
      XCTAssertFalse(button.value.props.enabled)
      XCTAssertEqual(button.value.props.opacity, 1)
      let shapes = descendantShapes(of: button.key, in: backend)
      let track = try XCTUnwrap(shapes.first { backend.nodeFrames[$0.0]?.width == 54 })
      let thumb = try XCTUnwrap(shapes.first { backend.nodeFrames[$0.0]?.width == 32 })
      try assertColor(track.1.background, matchesHex: scheme == .dark ? 0x145AB3 : 0x5F9DF7, in: backend.environment)
      try assertColor(thumb.1.background, matchesHex: 0xFFFFFF, in: backend.environment)
      backend.environment.desktopWindowActive = false
      backend.onEnvironmentChanged?()
      renderer.renderIfNeeded()
      XCTAssertEqual(backend.liveNodes[button.key]?.props.opacity, 1)
      let inactive = try XCTUnwrap(backend.liveNodes[track.0]?.props.background)
      try assertColor(inactive, matchesHex: scheme == .dark ? 0x131313 : 0xEAEAEA, in: backend.environment)
    }
  }

  @MainActor
  func testMacOS27SwitchSizesEdgeInsetsAndActiveVsInactiveTint() async throws {
    let cases: [(ControlSize, Double, Double, Double, Double, CGFloat)] = [
      (.mini, 36, 16, 22, 12, 9),
      (.small, 44, 20, 26, 16, 11),
      (.regular, 54, 24, 32, 20, 13),
    ]

    for (controlSize, trackW, trackH, thumbW, thumbH, fontSize) in cases {
      for isOn in [false, true] {
        var value = isOn
        let binding = Binding(get: { value }, set: { value = $0 })
        let view = Toggle("Switch", isOn: binding)
          .toggleStyle(.switch)
          .controlSize(controlSize)
          .fixedSize()

        let (renderer, backend) = mount(view, configure: { env in
          env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
          env.desktopWindowActive = true
          env.colorScheme = .light
        })
        defer { renderer.unmount() }

        let button = try XCTUnwrap(backend.liveNodes.first {
          $0.value.kind == .button && $0.value.props.accessibilityLabel == "Switch"
        })
        let label = try XCTUnwrap(backend.liveNodes.first {
          $0.value.kind == .text && $0.value.props.text == "Switch"
        })
        let trackFrame = try frame(button.key, backend)
        let labelFrame = try frame(label.key, backend)
        XCTAssertEqual(trackFrame.width, trackW, accuracy: 0.01, "\(controlSize)")
        XCTAssertEqual(trackFrame.height, trackH, accuracy: 0.01, "\(controlSize)")
        XCTAssertEqual(trackFrame.minX - labelFrame.maxX, 8, accuracy: 0.01, "\(controlSize)")
        XCTAssertEqual(label.value.props.font?.size, fontSize, "\(controlSize)")

        let shapes = descendantShapes(of: button.key, in: backend)
        let thumbEntry = try XCTUnwrap(shapes.first { id, _ in
          guard let r = backend.nodeFrames[id] else { return false }
          return abs(r.width - thumbW) < 0.01 && abs(r.height - thumbH) < 0.01
        }, "\(controlSize)")
        let thumbFrame = try frame(thumbEntry.0, backend)
        XCTAssertEqual(thumbFrame.minY - trackFrame.minY, 2, accuracy: 0.01, "\(controlSize)")
        XCTAssertEqual(
          thumbFrame.minX - trackFrame.minX,
          isOn ? (trackW - thumbW - 2) : 2,
          accuracy: 0.01,
          "\(controlSize)"
        )
        try assertColor(thumbEntry.1.background, matchesHex: 0xFFFFFF, in: backend.environment)

        if isOn {
          // Active window ON switch must use blue selection tint, never inactive gray.
          let trackShape = try XCTUnwrap(shapes.first { id, _ in
            guard let r = backend.nodeFrames[id] else { return false }
            return abs(r.width - trackW) < 0.01 && abs(r.height - trackH) < 0.01
          })
          try assertColor(trackShape.1.background, matchesHex: 0x0277F8, in: backend.environment)
          XCTAssertNotEqual(
            trackShape.1.background?.resolve(in: backend.environment),
            backend.environment.inactiveSelection.resolve(in: backend.environment)
          )

          // Inactive window switches to inactiveSelection.
          backend.environment.desktopWindowActive = false
          renderer.setNeedsRender()
          renderer.renderIfNeeded()
          let inactiveTrack = try XCTUnwrap(descendantShapes(of: button.key, in: backend).first { id, _ in
            guard let r = backend.nodeFrames[id] else { return false }
            return abs(r.width - trackW) < 0.01 && abs(r.height - trackH) < 0.01
          })
          XCTAssertEqual(
            inactiveTrack.1.background?.resolve(in: backend.environment),
            backend.environment.inactiveSelection.resolve(in: backend.environment)
          )
        }

        // Pointer click toggles binding.
        backend.environment.desktopWindowActive = true
        renderer.setNeedsRender()
        renderer.renderIfNeeded()
        try clickCenter(of: button.key, in: renderer, backend: backend, timestamp: 1)
        XCTAssertEqual(value, !isOn)
      }
    }
  }

  @MainActor
  func testIOS27DefaultAndSwitchToggleGeometryColorsDisabledTrackAndControlSizeInvariance() async throws {
    for scheme in [ColorScheme.light, .dark] {
      for controlSize in ControlSize.allCases {
        for isOn in [false, true] {
          var value = isOn
          let binding = Binding(get: { value }, set: { value = $0 })
          // Match ProbeApp GalleryRenderer single-specimen stage: centered .fixedSize() toggle inside 152x84 canvas.
          let view = ZStack {
            Color.clear
            Toggle("Alerts", isOn: binding)
              .toggleStyle(.automatic)
              .controlSize(controlSize)
              .fixedSize()
          }
          .frame(width: 152, height: 84, alignment: .center)

          let (renderer, backend) = mount(view, configure: { env in
            env.configureHostAppearance(
              default: .macOS27,
              processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
            )
            env.colorScheme = scheme
          })
          defer { renderer.unmount() }

          // iOS 27 on composed hosts must render composed switch chrome, not native GTK/WinUI .toggle.
          XCTAssertNil(renderer.firstNodeID(of: .toggle))

          let button = try XCTUnwrap(backend.liveNodes.first {
            $0.value.kind == .button && $0.value.props.accessibilityLabel == "Alerts"
          })
          let label = try XCTUnwrap(backend.liveNodes.first {
            $0.value.kind == .text && $0.value.props.text == "Alerts"
          })
          let trackFrame = try frame(button.key, backend)
          let labelFrame = try frame(label.key, backend)

          // Switch stays on trailing side of 17pt label with 8pt spacing, invariant at 63x28 across all controlSizes.
          XCTAssertEqual(label.value.props.font?.size, 17, "\(controlSize)")
          XCTAssertEqual(trackFrame.width, 63, accuracy: 0.01, "\(controlSize)")
          XCTAssertEqual(trackFrame.height, 28, accuracy: 0.01, "\(controlSize)")
          XCTAssertEqual(trackFrame.minX - labelFrame.maxX, 8, accuracy: 0.01, "\(controlSize)")
          XCTAssertEqual(
            (labelFrame.minX + trackFrame.maxX) * 0.5,
            76,
            accuracy: 0.01,
            "Centered fixedSize iOS 27 toggle stays centered in 152pt cell"
          )

          let shapes = descendantShapes(of: button.key, in: backend)
          let trackShape = try XCTUnwrap(shapes.first { id, _ in
            guard let r = backend.nodeFrames[id] else { return false }
            return abs(r.width - 63) < 0.01 && abs(r.height - 28) < 0.01
          })
          let thumbShape = try XCTUnwrap(shapes.first { id, _ in
            guard let r = backend.nodeFrames[id] else { return false }
            return abs(r.width - 37) < 0.01 && abs(r.height - 24) < 0.01
          })

          let thumbFrame = try frame(thumbShape.0, backend)
          XCTAssertEqual(thumbFrame.minY - trackFrame.minY, 2, accuracy: 0.01)
          XCTAssertEqual(thumbFrame.minX - trackFrame.minX, isOn ? 24 : 2, accuracy: 0.01)
          try assertColor(thumbShape.1.background, matchesHex: 0xFFFFFF, in: backend.environment)
          XCTAssertEqual(trackShape.1.opacity, 1.0, accuracy: 0.001)
          XCTAssertEqual(thumbShape.1.opacity, 1.0, accuracy: 0.001)

          let expectedTrackHex: UInt32 = isOn
            ? (scheme == .dark ? 0x30D158 : 0x34C759)
            : (scheme == .dark ? 0x464649 : 0xC5C5C7)
          try assertColor(trackShape.1.background, matchesHex: expectedTrackHex, in: backend.environment)

          // Pointer click toggles binding.
          try clickCenter(of: button.key, in: renderer, backend: backend, timestamp: 1)
          XCTAssertEqual(value, !isOn)
        }
      }
    }

    // In a full-width container without .fixedSize(), native iOS 27 Toggle expands to opposite edges.
    let (wideRenderer, wideBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        Toggle("Alerts", isOn: .constant(true))
      },
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 360, height: 120)
    )
    defer { wideRenderer.unmount() }

    let wideLabel = try XCTUnwrap(wideBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Alerts"
    })
    let wideButton = try XCTUnwrap(wideBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Alerts"
    })
    let wideLabelFrame = try frame(wideLabel.key, wideBackend)
    let wideTrackFrame = try frame(wideButton.key, wideBackend)
    XCTAssertEqual(wideLabelFrame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(wideTrackFrame.width, 63, accuracy: 0.01)
    XCTAssertEqual(wideTrackFrame.height, 28, accuracy: 0.01)
    XCTAssertEqual(wideTrackFrame.maxX, 360, accuracy: 0.01)
    XCTAssertEqual(
      wideTrackFrame.minX - wideLabelFrame.maxX,
      360 - wideLabelFrame.width - 63,
      accuracy: 0.01
    )
  }

  @MainActor
  func testIOS27SwitchExplicitTintHiddenLabelAndDisabledTrackOnlyDimming() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var disabledValue = true
      let disabledBinding = Binding(get: { disabledValue }, set: { disabledValue = $0 })
      let view = VStack(spacing: 12) {
        Toggle("Sync", isOn: .constant(true))
          .toggleStyle(.switch)
          .tint(.blue)
          .fixedSize()
        Toggle("Hidden", isOn: disabledBinding)
          .toggleStyle(.switch)
          .labelsHidden()
          .disabled(true)
      }

      let (renderer, backend) = mount(view, configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = scheme
      })
      defer { renderer.unmount() }

      let syncButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Sync"
      })
      let hiddenButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Hidden"
      })

      let hiddenFrame = try frame(hiddenButton.key, backend)
      XCTAssertEqual(hiddenFrame.width, 63, accuracy: 0.01)
      XCTAssertEqual(hiddenFrame.height, 28, accuracy: 0.01)
      XCTAssertFalse(hiddenButton.value.props.enabled)

      // Explicit blue tint uses iOS 27 blue (#0088FF light / #0091FF dark).
      let syncShapes = descendantShapes(of: syncButton.key, in: backend)
      let syncTrack = try XCTUnwrap(syncShapes.first {
        abs((backend.nodeFrames[$0.0]?.width ?? 0) - 63) < 0.01
      })
      try assertColor(
        syncTrack.1.background,
        matchesHex: scheme == .dark ? 0x0091FF : 0x0088FF,
        in: backend.environment
      )

      // Disabled iOS 27 switch dims ONLY the track to 0.5 while the white thumb stays at 1.0.
      XCTAssertEqual(hiddenButton.value.props.opacity, 1.0, accuracy: 0.001)
      let hiddenShapes = descendantShapes(of: hiddenButton.key, in: backend)
      let disabledTrack = try XCTUnwrap(hiddenShapes.first {
        abs((backend.nodeFrames[$0.0]?.width ?? 0) - 63) < 0.01
      })
      let disabledThumb = try XCTUnwrap(hiddenShapes.first {
        abs((backend.nodeFrames[$0.0]?.width ?? 0) - 37) < 0.01
      })
      XCTAssertEqual(disabledTrack.1.opacity, 0.5, accuracy: 0.001)
      XCTAssertEqual(disabledThumb.1.opacity, 1.0, accuracy: 0.001)
      try assertColor(disabledThumb.1.background, matchesHex: 0xFFFFFF, in: backend.environment)

      // Disabled switch ignores pointer activation.
      try clickCenter(of: hiddenButton.key, in: renderer, backend: backend, timestamp: 1)
      XCTAssertTrue(disabledValue)
    }
  }

  @MainActor
  func testButtonToggleStyleAndCustomToggleStyleAcrossAppearances() async throws {
    // macOS 27 bordered button toggle: 24pt height, 6pt radius, blue active selection fill.
    var macPin = true
    let (macRenderer, macBackend) = mount(
      VStack(spacing: 12) {
        Toggle("Pin", isOn: Binding(get: { macPin }, set: { macPin = $0 }))
          .toggleStyle(.button)
          .buttonStyle(.bordered)
        Toggle("Badge", isOn: .constant(true))
          .toggleStyle(CustomBadgeToggleStyle())
      },
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
        env.desktopWindowActive = true
      }
    )
    defer { macRenderer.unmount() }

    let macPinButton = try XCTUnwrap(macBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Pin"
    })
    let macPinFrame = try frame(macPinButton.key, macBackend)
    XCTAssertEqual(macPinFrame.height, 24, accuracy: 0.01)
    let macPinBg = descendantShapes(of: macPinButton.key, in: macBackend).first?.1.background
      ?? macPinButton.value.props.background
    try assertColor(macPinBg, matchesHex: 0x0277F8, in: macBackend.environment)
    XCTAssertTrue(macBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "ON" })

    try clickCenter(of: macPinButton.key, in: macRenderer, backend: macBackend, timestamp: 1)
    XCTAssertFalse(macPin)

    // iOS 27 bordered & borderedProminent button toggles + explicit checkbox:
    var iosPin = false
    var iosActive = true
    var iosChecked = false
    let (iosRenderer, iosBackend) = mount(
      VStack(spacing: 12) {
        Toggle("Pin", isOn: Binding(get: { iosPin }, set: { iosPin = $0 }))
          .toggleStyle(.button)
          .buttonStyle(.bordered)
        Toggle("Active", isOn: Binding(get: { iosActive }, set: { iosActive = $0 }))
          .toggleStyle(.button)
          .buttonStyle(.borderedProminent)
        Toggle("Check", isOn: Binding(get: { iosChecked }, set: { iosChecked = $0 }))
          .toggleStyle(.checkbox)
        Toggle("Badge", isOn: .constant(false))
          .toggleStyle(CustomBadgeToggleStyle())
      },
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .light
      }
    )
    defer { iosRenderer.unmount() }

    let iosPinButton = try XCTUnwrap(iosBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Pin"
    })
    let iosActiveButton = try XCTUnwrap(iosBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Active"
    })
    let iosCheckButton = try XCTUnwrap(iosBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Check"
    })
    XCTAssertEqual(try frame(iosPinButton.key, iosBackend).height, 34, accuracy: 0.01)
    XCTAssertEqual(try frame(iosActiveButton.key, iosBackend).height, 34, accuracy: 0.01)
    XCTAssertTrue(iosBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "OFF" })

    let iosBorderedOffBg = descendantShapes(of: iosPinButton.key, in: iosBackend).first?.1.background
      ?? iosPinButton.value.props.background
    try assertColor(iosBorderedOffBg, matchesHex: 0xE9E9EB, in: iosBackend.environment)
    let iosProminentOnBg = descendantShapes(of: iosActiveButton.key, in: iosBackend).first?.1.background
      ?? iosActiveButton.value.props.background
    try assertColor(iosProminentOnBg, matchesHex: 0x0088FF, in: iosBackend.environment)

    try clickCenter(of: iosPinButton.key, in: iosRenderer, backend: iosBackend, timestamp: 1)
    XCTAssertTrue(iosPin)
    try clickCenter(of: iosActiveButton.key, in: iosRenderer, backend: iosBackend, timestamp: 2)
    XCTAssertFalse(iosActive)
    try clickCenter(of: iosCheckButton.key, in: iosRenderer, backend: iosBackend, timestamp: 3)
    XCTAssertTrue(iosChecked)
  }

  @MainActor
  func testLiveAppearanceSwitchAndLegacyNativeToggleDefaultRemainIntact() async throws {
    // 1. Live appearance switching flips default Toggle between left-checkbox and right-switch.
    let (renderer, backend) = mount(
      Toggle("Mode", isOn: .constant(true)).fixedSize(),
      configure: { $0.configureAppearance(.macOS27) }
    )
    defer { renderer.unmount() }

    let macLabel = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Mode" })
    let macIndicator = try XCTUnwrap(backend.liveNodes.first { id, node in
      guard node.kind == .shape, let r = backend.nodeFrames[id] else { return false }
      return abs(r.width - 16) < 0.01 && abs(r.height - 16) < 0.01
    })
    XCTAssertLessThan(try frame(macIndicator.key, backend).maxX, try frame(macLabel.key, backend).minX)

    backend.environment.crossSwiftUIAppearance = .iOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let iosLabel = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Mode" })
    let iosTrack = try XCTUnwrap(backend.liveNodes.first { id, node in
      guard node.kind == .shape, let r = backend.nodeFrames[id] else { return false }
      return abs(r.width - 63) < 0.01 && abs(r.height - 28) < 0.01
    })
    XCTAssertGreaterThan(try frame(iosTrack.key, backend).minX, try frame(iosLabel.key, backend).maxX)

    // 2. Unconfigured native backend (usesNativeDefaultButton == true, e.g. Android / Harmony mobile)
    // continues emitting native .toggle semantic nodes.
    let nativeBackend = FakeNativeBackend()
    let nativeRenderer = NativeRenderer(
      backend: nativeBackend,
      root: AnyView(Toggle("Native", isOn: .constant(false)))
    )
    defer { nativeRenderer.unmount() }
    nativeRenderer.mount()
    XCTAssertNotNil(nativeRenderer.firstNodeID(of: .toggle))
  }
}
