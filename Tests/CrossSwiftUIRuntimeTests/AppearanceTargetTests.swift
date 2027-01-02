import XCTest
@testable import CrossSwiftUIRuntime

final class AppearanceTargetTests: XCTestCase {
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

  func testParseAppearanceTargetHandlesCanonicalCaseWhitespaceAndInvalidInputs() {
    XCTAssertEqual(CrossSwiftUIAppearance.environmentVariable, "CROSS_SWIFTUI_APPEARANCE")
    XCTAssertEqual(CrossSwiftUIAppearance.parse("macOS27"), .macOS27)
    XCTAssertEqual(CrossSwiftUIAppearance.parse("iOS27"), .iOS27)
    XCTAssertEqual(CrossSwiftUIAppearance.parse("macos27"), .macOS27)
    XCTAssertEqual(CrossSwiftUIAppearance.parse("MACOS27"), .macOS27)
    XCTAssertEqual(CrossSwiftUIAppearance.parse("  macOS27 \n"), .macOS27)
    XCTAssertEqual(CrossSwiftUIAppearance.parse("ios27"), .iOS27)
    XCTAssertEqual(CrossSwiftUIAppearance.parse("IOS27"), .iOS27)
    XCTAssertEqual(CrossSwiftUIAppearance.parse("\t iOS27  "), .iOS27)

    for invalid in [nil, "", "   ", "macOS", "iOS", "macOS26", "iOS26", "desktop", "mobile", "unknown"] {
      XCTAssertNil(CrossSwiftUIAppearance.parse(invalid), "Expected nil for \(String(describing: invalid))")
    }

    XCTAssertTrue(CrossSwiftUIAppearance.macOS27.drawsDesktopControls)
    XCTAssertFalse(CrossSwiftUIAppearance.iOS27.drawsDesktopControls)
  }

  func testResolveHonorsProcessEnvironmentWithHostDefaults() {
    XCTAssertEqual(
      CrossSwiftUIAppearance.resolve(default: .macOS27, environment: [:]),
      .macOS27
    )
    XCTAssertEqual(
      CrossSwiftUIAppearance.resolve(
        default: .macOS27,
        environment: [CrossSwiftUIAppearance.environmentVariable: "invalid"]
      ),
      .macOS27
    )
    XCTAssertEqual(
      CrossSwiftUIAppearance.resolve(
        default: .macOS27,
        environment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
      ),
      .iOS27
    )
    XCTAssertEqual(
      CrossSwiftUIAppearance.resolve(default: .iOS27, environment: [:]),
      .iOS27
    )
    XCTAssertEqual(
      CrossSwiftUIAppearance.resolve(
        default: .iOS27,
        environment: [CrossSwiftUIAppearance.environmentVariable: ""]
      ),
      .iOS27
    )
    XCTAssertEqual(
      CrossSwiftUIAppearance.resolve(
        default: .iOS27,
        environment: [CrossSwiftUIAppearance.environmentVariable: "macOS27"]
      ),
      .macOS27
    )
  }

  func testHostEnvironmentDefaultsAndSwitchingPreserveCapabilitiesAndValueSemantics() {
    var desktopDefault = EnvironmentValues()
    desktopDefault.usesNativeVirtualization = true
    desktopDefault.supportsNativeVirtualGrid = false
    desktopDefault.usesNativeScroll = true
    desktopDefault.desktopWindowActive = true
    let resolvedDefault = desktopDefault.configureHostAppearance(
      default: .macOS27,
      processEnvironment: [:]
    )
    XCTAssertEqual(resolvedDefault, .macOS27)
    XCTAssertEqual(desktopDefault.crossSwiftUIAppearance, .macOS27)
    XCTAssertTrue(desktopDefault.drawsDesktopControls)
    XCTAssertFalse(desktopDefault.usesNativeDefaultButton)
    XCTAssertFalse(desktopDefault.usesNativeMenuPicker)
    XCTAssertTrue(desktopDefault.usesNativeVirtualization)
    XCTAssertFalse(desktopDefault.supportsNativeVirtualGrid)
    XCTAssertTrue(desktopDefault.usesNativeScroll)
    XCTAssertTrue(desktopDefault.desktopWindowActive)

    var desktopSwitchedToIOS = desktopDefault
    let resolvedIOS = desktopSwitchedToIOS.configureHostAppearance(
      default: .macOS27,
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
    )
    XCTAssertEqual(resolvedIOS, .iOS27)
    XCTAssertEqual(desktopSwitchedToIOS.crossSwiftUIAppearance, .iOS27)
    XCTAssertFalse(desktopSwitchedToIOS.drawsDesktopControls)
    XCTAssertFalse(desktopSwitchedToIOS.usesNativeDefaultButton)
    XCTAssertFalse(desktopSwitchedToIOS.usesNativeMenuPicker)
    XCTAssertTrue(desktopSwitchedToIOS.usesNativeVirtualization)
    XCTAssertFalse(desktopSwitchedToIOS.supportsNativeVirtualGrid)
    XCTAssertTrue(desktopSwitchedToIOS.usesNativeScroll)
    XCTAssertTrue(desktopSwitchedToIOS.desktopWindowActive)

    // Value copy isolation: mutating the switched copy never mutates the original or default.
    XCTAssertEqual(desktopDefault.crossSwiftUIAppearance, .macOS27)
    XCTAssertTrue(desktopDefault.drawsDesktopControls)
    XCTAssertFalse(EnvironmentValues.default.drawsDesktopControls)
    XCTAssertFalse(desktopDefault.isEquivalent(to: desktopSwitchedToIOS))

    // Harmony phone default keeps iOS27 and preserves native defaults until switched to macOS27.
    let baseline = EnvironmentValues()
    var harmonyPhone = EnvironmentValues()
    let phoneDefault = harmonyPhone.configureHostAppearance(
      default: .iOS27,
      processEnvironment: [:],
      disablesNativeControlOverrides: false
    )
    XCTAssertEqual(phoneDefault, .iOS27)
    XCTAssertFalse(harmonyPhone.drawsDesktopControls)
    XCTAssertEqual(harmonyPhone.usesNativeDefaultButton, baseline.usesNativeDefaultButton)
    XCTAssertEqual(harmonyPhone.usesNativeMenuPicker, baseline.usesNativeMenuPicker)

    let phoneSwitched = harmonyPhone.configureHostAppearance(
      default: .iOS27,
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "macOS27"],
      disablesNativeControlOverrides: false
    )
    XCTAssertEqual(phoneSwitched, .macOS27)
    XCTAssertTrue(harmonyPhone.drawsDesktopControls)
    XCTAssertFalse(harmonyPhone.usesNativeDefaultButton)
    XCTAssertFalse(harmonyPhone.usesNativeMenuPicker)

    // Palette and viewport size classes respond to the target appearance.
    XCTAssertEqual(
      Color.blue.resolve(in: desktopDefault),
      Color(hex: 0x0088FF).resolve(in: desktopDefault)
    )
    XCTAssertEqual(
      Color.blue.resolve(in: desktopSwitchedToIOS),
      Color(red: 0.039, green: 0.518, blue: 1.0).resolve(in: desktopSwitchedToIOS)
    )

    var macViewport = desktopDefault
    macViewport.applyViewportSize(Size(width: 390, height: 844))
    XCTAssertEqual(macViewport.horizontalSizeClass, .regular)
    XCTAssertEqual(macViewport.verticalSizeClass, .regular)

    var iosViewport = desktopSwitchedToIOS
    iosViewport.applyViewportSize(Size(width: 390, height: 844))
    XCTAssertEqual(iosViewport.horizontalSizeClass, .compact)
    XCTAssertEqual(iosViewport.verticalSizeClass, .regular)
  }

  @MainActor
  func testFakeNativeBackendMountedButtonsDifferBetweenMacOS27AndIOS27WithoutNativeFallback() async throws {
    let view = VStack(spacing: 12) {
      Button("Save") {}
      Button("Delete", role: .destructive) {}
      Button("Confirm") {}.buttonStyle(.borderedProminent)
      Picker("Choice", selection: Binding.constant(1)) {
        Text("One").tag(1)
        Text("Two").tag(2)
      }
      .pickerStyle(.menu)
    }

    let (macRenderer, macBackend) = mount(view, configure: { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    })
    defer { macRenderer.unmount() }

    let (iosRenderer, iosBackend) = mount(view, configure: { env in
      env.configureHostAppearance(
        default: .macOS27,
        processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
      )
    })
    defer { iosRenderer.unmount() }

    // Switching a desktop host to iOS27 must not fall back to desktop native controls.
    XCTAssertNil(macRenderer.firstNodeID(of: .picker))
    XCTAssertNil(iosRenderer.firstNodeID(of: .picker))

    for title in ["Save", "Delete", "Confirm"] {
      let macText = try textNode(titled: title, in: macBackend)
      let iosText = try textNode(titled: title, in: iosBackend)
      let macButtonID = try enclosingButtonID(for: macText.id, in: macBackend)
      let iosButtonID = try enclosingButtonID(for: iosText.id, in: iosBackend)

      XCTAssertEqual(macBackend.liveNodes[macButtonID]?.props.isStyledButton, true, title)
      XCTAssertEqual(iosBackend.liveNodes[iosButtonID]?.props.isStyledButton, true, title)
      XCTAssertFalse((macBackend.childrenByParent[macButtonID] ?? []).isEmpty, title)
      XCTAssertFalse((iosBackend.childrenByParent[iosButtonID] ?? []).isEmpty, title)
    }

    let macSaveText = try textNode(titled: "Save", in: macBackend)
    let iosSaveText = try textNode(titled: "Save", in: iosBackend)
    let macSaveFrame = try frame(try enclosingButtonID(for: macSaveText.id, in: macBackend), macBackend)
    let iosSaveFrame = try frame(try enclosingButtonID(for: iosSaveText.id, in: iosBackend), iosBackend)
    XCTAssertEqual(macSaveFrame.width, 56, accuracy: 0.01)
    XCTAssertEqual(macSaveFrame.height, 24, accuracy: 0.01)
    XCTAssertNotEqual(macSaveFrame.width, iosSaveFrame.width)

    // macOS 27 bordered destructive buttons keep primary ink; iOS 27 uses destructive red ink.
    let macDeleteText = try textNode(titled: "Delete", in: macBackend)
    let iosDeleteText = try textNode(titled: "Delete", in: iosBackend)
    XCTAssertLessThan(macDeleteText.props.foreground?.red ?? 0, 0.2)
    XCTAssertGreaterThan(iosDeleteText.props.foreground?.red ?? 0, 0.7)

    // Prominent button metrics/weight also follow the active appearance target.
    let macConfirmText = try textNode(titled: "Confirm", in: macBackend)
    let iosConfirmText = try textNode(titled: "Confirm", in: iosBackend)
    XCTAssertEqual(macConfirmText.props.font?.weight, .regular)
    XCTAssertNotEqual(iosConfirmText.props.font?.weight, .regular)
  }

  @MainActor
  func testExplicitSwiftAPISwitchesAppearanceInSubtreeAndLiveBackend() async throws {
    struct AppearanceProbe: View {
      @Environment(\.crossSwiftUIAppearance) private var appearance
      let title: String
      let action: () -> Void
      var body: some View {
        VStack(spacing: 4) {
          Text("\(title):\(appearance.rawValue)")
          Button(title, role: .destructive, action: action)
        }
      }
    }

    var taps: [String] = []
    let (renderer, backend) = mount(
      VStack(spacing: 12) {
        AppearanceProbe(title: "Delete A") { taps.append("A") }
        AppearanceProbe(title: "Delete B") { taps.append("B") }
          .crossSwiftUIAppearance(.iOS27)
      },
      configure: { $0.configureAppearance(.macOS27) }
    )
    defer { renderer.unmount() }

    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Delete A:macOS27" })
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Delete B:iOS27" })

    let textA = try textNode(titled: "Delete A", in: backend)
    let textB = try textNode(titled: "Delete B", in: backend)
    let buttonA = try enclosingButtonID(for: textA.id, in: backend)
    let buttonB = try enclosingButtonID(for: textB.id, in: backend)

    XCTAssertEqual(backend.liveNodes[buttonA]?.props.isStyledButton, true)
    XCTAssertEqual(backend.liveNodes[buttonB]?.props.isStyledButton, true)
    XCTAssertFalse((backend.childrenByParent[buttonA] ?? []).isEmpty)
    XCTAssertFalse((backend.childrenByParent[buttonB] ?? []).isEmpty)
    XCTAssertLessThan(textA.props.foreground?.red ?? 0, 0.2)
    XCTAssertGreaterThan(textB.props.foreground?.red ?? 0, 0.7)
    XCTAssertEqual(try frame(buttonA, backend).width, 88, accuracy: 0.01)
    XCTAssertNotEqual(try frame(buttonA, backend).width, try frame(buttonB, backend).width)

    renderer.dispatchTap(buttonA)
    renderer.dispatchTap(buttonB)
    XCTAssertEqual(taps, ["A", "B"])

    // Live root switch on the same mounted FakeNativeBackend updates the first button in place.
    backend.environment.crossSwiftUIAppearance = .iOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let switchedTextA = try textNode(titled: "Delete A", in: backend)
    let switchedButtonA = try enclosingButtonID(for: switchedTextA.id, in: backend)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Delete A:iOS27" })
    XCTAssertEqual(backend.liveNodes[switchedButtonA]?.props.isStyledButton, true)
    XCTAssertGreaterThan(switchedTextA.props.foreground?.red ?? 0, 0.7)
    XCTAssertNotEqual(try frame(switchedButtonA, backend).width, 88)

    backend.environment.crossSwiftUIAppearance = .macOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let restoredTextA = try textNode(titled: "Delete A", in: backend)
    let restoredButtonA = try enclosingButtonID(for: restoredTextA.id, in: backend)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Delete A:macOS27" })
    XCTAssertLessThan(restoredTextA.props.foreground?.red ?? 0, 0.2)
    XCTAssertEqual(try frame(restoredButtonA, backend).width, 88, accuracy: 0.01)
  }

  @MainActor
  func testIOS27AppearanceResolvesMobileTypographyAndRootLargeTitle() async throws {
    let view = NavigationStack {
      VStack(alignment: .leading, spacing: 8) {
        Text("Default Body")
        Text("Semantic Headline").font(.headline)
        Text("Semantic Caption").font(.caption)
        Text("Explicit Size").font(.system(size: 14, weight: .medium))
      }
      .navigationTitle("Theme")
    }

    let iosBackend = FakeNativeBackend()
    iosBackend.environment.configureHostAppearance(default: .iOS27, processEnvironment: [:])
    iosBackend.leafMeasurer = DeterministicLeafMeasurer()
    let iosRenderer = NativeRenderer(backend: iosBackend, root: AnyView(view))
    iosRenderer.resize(to: Size(width: 390, height: 844))
    iosRenderer.mount()
    defer { iosRenderer.unmount() }

    XCTAssertEqual(try textNode(titled: "Default Body", in: iosBackend).props.font?.size, 17)
    XCTAssertEqual(try textNode(titled: "Semantic Headline", in: iosBackend).props.font?.size, 17)
    XCTAssertEqual(try textNode(titled: "Semantic Caption", in: iosBackend).props.font?.size, 12)
    XCTAssertEqual(try textNode(titled: "Explicit Size", in: iosBackend).props.font?.size, 14)
    XCTAssertEqual(try textNode(titled: "Theme", in: iosBackend).props.font?.size, 34)

    let macBackend = FakeNativeBackend()
    macBackend.environment.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    macBackend.leafMeasurer = DeterministicLeafMeasurer()
    let macRenderer = NativeRenderer(backend: macBackend, root: AnyView(view))
    macRenderer.resize(to: Size(width: 800, height: 600))
    macRenderer.mount()
    defer { macRenderer.unmount() }

    XCTAssertEqual(try textNode(titled: "Semantic Headline", in: macBackend).props.font?.size, 13)
    XCTAssertEqual(try textNode(titled: "Semantic Caption", in: macBackend).props.font?.size, 10)
    XCTAssertEqual(try textNode(titled: "Explicit Size", in: macBackend).props.font?.size, 14)
  }
}
