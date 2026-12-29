import XCTest
@testable import CrossSwiftUIRuntime

private struct SampleDesktopGroupedFormHost: View {
  @State private var name = "Workspace"
  @State private var autoSync = true
  @State private var channel = "stable"
  let hideBackground: Bool
  let outerBackground: Color?
  let onAutoSyncChange: ((Bool) -> Void)?

  init(
    hideBackground: Bool = false,
    outerBackground: Color? = nil,
    onAutoSyncChange: ((Bool) -> Void)? = nil
  ) {
    self.hideBackground = hideBackground
    self.outerBackground = outerBackground
    self.onAutoSyncChange = onAutoSyncChange
  }

  var body: some View {
    let syncBinding = Binding<Bool>(
      get: { autoSync },
      set: {
        autoSync = $0
        onAutoSyncChange?($0)
      }
    )
    let form = Form {
      Section {
        TextField("Project Name", text: $name)
        Toggle("Automatic sync", isOn: syncBinding)
        Picker("Channel", selection: $channel) {
          Text("Stable").tag("stable")
          Text("Beta").tag("beta")
        }
      } header: {
        Text("Preferences")
      } footer: {
        Text("Applies to new documents.")
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(hideBackground ? .hidden : .visible)

    if let outerBackground {
      VStack(spacing: 0) {
        form
      }
      .padding(12)
      .background(outerBackground)
    } else {
      form
    }
  }
}

private struct ToggleSchemeFormHost: View {
  @State private var isDark = false

  var body: some View {
    VStack(spacing: 0) {
      Button("Switch Theme") {
        isDark.toggle()
      }
      Form {
        Section("Account") {
          Text("Profile")
          Text("Security")
        }
      }
      .formStyle(.grouped)
    }
    .environment(\.colorScheme, isDark ? .dark : .light)
  }
}

private struct ToggleHiddenBackgroundFormHost: View {
  @State private var hidden = false
  let outerColor: Color

  var body: some View {
    VStack(spacing: 0) {
      Button("Toggle Hidden") {
        hidden.toggle()
      }
      VStack(spacing: 0) {
        Form {
          Section("Display") {
            Text("Brightness")
          }
        }
        .formStyle(.grouped)
        .scrollContentBackground(hidden ? .hidden : .visible)
      }
      .padding(12)
      .background(outerColor)
    }
  }
}

final class DesktopFormParityTests: XCTestCase {
  private let desktopViewport = Size(width: 720, height: 520)

  @MainActor
  private func mountNative(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size? = nil
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size ?? desktopViewport)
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
  private func parentID(of id: NativeNodeID, in backend: FakeNativeBackend) -> NativeNodeID? {
    backend.childrenByParent.first(where: { $0.value.contains(id) })?.key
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
  private func formBackdropColor(in backend: FakeNativeBackend) throws -> Color? {
    let scroll = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .scrollView },
      "Expected Form to mount a ScrollView"
    )
    if let direct = scroll.value.props.background {
      return direct
    }
    if let parent = parentID(of: scroll.key, in: backend) {
      return backend.liveNodes[parent]?.props.background
    }
    return nil
  }

  @MainActor
  private func groupedCardFillShape(
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps) {
    let match = try XCTUnwrap(
      backend.liveNodes.first { id, entry in
        guard entry.kind == .shape,
          abs(entry.props.cornerRadius - 10) < 0.5,
          entry.props.borderWidth == 0,
          (entry.props.background?.opacity ?? 0) > 0.01,
          let rect = try? rootFrame(id, backend)
        else { return false }
        return rect.width > 200 && rect.height > 20
      },
      "Expected desktop grouped section card fill shape with 10pt corner radius"
    )
    return (match.key, match.value.props)
  }

  @MainActor
  private func groupedCardBorderShape(
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps) {
    let match = try XCTUnwrap(
      backend.liveNodes.first { id, entry in
        guard entry.kind == .shape,
          abs(entry.props.cornerRadius - 10) < 0.5,
          abs(entry.props.borderWidth - 1) < 0.1,
          let rect = try? rootFrame(id, backend)
        else { return false }
        return rect.width > 200 && rect.height > 20
      },
      "Expected desktop grouped section card border shape with 10pt corner radius"
    )
    return (match.key, match.value.props)
  }

  private func sRGBBytes(_ color: Color) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
    func byte(_ v: Double) -> UInt8 {
      UInt8(max(0, min(255, (v * 255.0).rounded())))
    }
    return (
      r: byte(color.red),
      g: byte(color.green),
      b: byte(color.blue),
      a: byte(color.opacity)
    )
  }

  private func assertSRGBHex(
    _ actual: Color?,
    hex: UInt32,
    alpha: UInt8 = 255,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let color = try XCTUnwrap(actual, file: file, line: line)
    let bytes = sRGBBytes(color)
    let expectedR = UInt8((hex >> 16) & 0xFF)
    let expectedG = UInt8((hex >> 8) & 0xFF)
    let expectedB = UInt8(hex & 0xFF)
    XCTAssertEqual(bytes.r, expectedR, "Red channel mismatch", file: file, line: line)
    XCTAssertEqual(bytes.g, expectedG, "Green channel mismatch", file: file, line: line)
    XCTAssertEqual(bytes.b, expectedB, "Blue channel mismatch", file: file, line: line)
    XCTAssertEqual(bytes.a, alpha, "Alpha channel mismatch", file: file, line: line)
  }

  func testDesktopGroupedFormPaletteTokensMatchMacOS27SRGBTargets() throws {
    XCTAssertEqual(
      DesktopGroupedFormPalette.formBackground,
      DesktopSplitViewPalette.detailBackground,
      "Desktop grouped Form background should reuse DesktopSplitViewPalette.detailBackground"
    )

    try assertSRGBHex(DesktopGroupedFormPalette.formBackground.resolved(in: .light), hex: 0xFFFFFF)
    try assertSRGBHex(DesktopGroupedFormPalette.formBackground.resolved(in: .dark), hex: 0x242123)

    try assertSRGBHex(
      DesktopGroupedFormPalette.sectionCardBackground.resolved(in: .light),
      hex: 0xF7F7F7
    )
    try assertSRGBHex(
      DesktopGroupedFormPalette.sectionCardBackground.resolved(in: .dark),
      hex: 0x2B282A
    )

    let lightBorder = DesktopGroupedFormPalette.sectionCardBorder.resolved(in: .light)
    let darkBorder = DesktopGroupedFormPalette.sectionCardBorder.resolved(in: .dark)
    XCTAssertEqual(lightBorder.red, 0, accuracy: 0.001)
    XCTAssertEqual(lightBorder.opacity, 0.045, accuracy: 0.001)
    XCTAssertEqual(darkBorder.red, 1, accuracy: 0.001)
    XCTAssertEqual(darkBorder.opacity, 0.05, accuracy: 0.001)
  }

  @MainActor
  func testDesktopGroupedFormSurfacesRowPaddingAndAccessibilityInLightAndDark() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var latestSync = true
      let outerSurface = scheme == .dark ? Color(hex: 0x2C2B2D) : Color(hex: 0xF6F6F6)
      let (renderer, backend) = mountNative(
        SampleDesktopGroupedFormHost(
          hideBackground: false,
          outerBackground: outerSurface,
          onAutoSyncChange: { latestSync = $0 }
        ),
        configure: { env in
          env.configureAppearance(.macOS27)
          env.colorScheme = scheme
        }
      )
      defer { renderer.unmount() }

      let expectedFormHex: UInt32 = scheme == .dark ? 0x242123 : 0xFFFFFF
      let expectedCardHex: UInt32 = scheme == .dark ? 0x2B282A : 0xF7F7F7

      // 1. Desktop grouped Form paints its own opaque surface, preventing outer container bleed.
      let formBg = try formBackdropColor(in: backend)
      try assertSRGBHex(formBg, hex: expectedFormHex)

      // 2. Grouped section card fill matches #F7F7F7 (light) / #2B282A (dark) with subtle border.
      let (cardID, cardProps) = try groupedCardFillShape(in: backend)
      try assertSRGBHex(cardProps.background, hex: expectedCardHex)

      let (borderID, borderProps) = try groupedCardBorderShape(in: backend)
      XCTAssertFalse(borderProps.hitTesting)
      let cardFrame = try rootFrame(cardID, backend)
      let borderFrame = try rootFrame(borderID, backend)
      XCTAssertEqual(borderFrame.width, cardFrame.width, accuracy: 0.5)
      XCTAssertEqual(borderFrame.height, cardFrame.height, accuracy: 0.5)

      // 3. Header, footer, row content, and row dividers share the 10pt desktop inset.
      let headerNode = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Preferences"
      })
      let footerNode = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Applies to new documents."
      })
      let toggleLabelNode = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Automatic sync"
      })

      let headerFrame = try rootFrame(headerNode.key, backend)
      let footerFrame = try rootFrame(footerNode.key, backend)
      let toggleLabelFrame = try rootFrame(toggleLabelNode.key, backend)
      XCTAssertEqual(headerFrame.minX, cardFrame.minX + 10, accuracy: 0.5)
      XCTAssertEqual(footerFrame.minX, cardFrame.minX + 10, accuracy: 0.5)
      XCTAssertEqual(toggleLabelFrame.minX, cardFrame.minX + 10, accuracy: 0.5)

      let dividers = backend.liveNodes.compactMap { id, entry -> Rect? in
        guard entry.kind == .shape,
          let rect = try? rootFrame(id, backend),
          abs(rect.height - 1) < 0.2,
          rect.width > 200,
          rect.minY > cardFrame.minY,
          rect.maxY < cardFrame.maxY
        else { return nil }
        return rect
      }
      XCTAssertEqual(dividers.count, 2, "3-row grouped section should emit 2 dividers")
      for dividerRect in dividers {
        XCTAssertEqual(dividerRect.minX, cardFrame.minX + 10, accuracy: 0.5)
        XCTAssertEqual(cardFrame.maxX - dividerRect.maxX, 10, accuracy: 0.5)
      }

      // 4. Accessibility label and interaction on grouped Toggle remain intact.
      let switchButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Automatic sync"
      })
      XCTAssertTrue(switchButton.value.props.enabled)
      try clickCenter(of: switchButton.key, in: renderer, backend: backend, timestamp: 1)
      XCTAssertFalse(latestSync)
    }
  }

  @MainActor
  func testDesktopGroupedFormColorSchemeSwitchingUpdatesSurfaces() async throws {
    // 1. Host colorScheme switching: light -> dark -> light.
    let (renderer, backend) = mountNative(
      SampleDesktopGroupedFormHost(),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
      }
    )
    defer { renderer.unmount() }

    try assertSRGBHex(try formBackdropColor(in: backend), hex: 0xFFFFFF)
    try assertSRGBHex(try groupedCardFillShape(in: backend).1.background, hex: 0xF7F7F7)

    backend.environment.colorScheme = .dark
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    try assertSRGBHex(try formBackdropColor(in: backend), hex: 0x242123)
    try assertSRGBHex(try groupedCardFillShape(in: backend).1.background, hex: 0x2B282A)

    backend.environment.colorScheme = .light
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    try assertSRGBHex(try formBackdropColor(in: backend), hex: 0xFFFFFF)
    try assertSRGBHex(try groupedCardFillShape(in: backend).1.background, hex: 0xF7F7F7)

    // 2. Subtree .environment(\.colorScheme, ...) switching via state.
    let (stateRenderer, stateBackend) = mountNative(
      ToggleSchemeFormHost(),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
      }
    )
    defer { stateRenderer.unmount() }

    try assertSRGBHex(try formBackdropColor(in: stateBackend), hex: 0xFFFFFF)
    let (accountCardID, accountCardProps) = try groupedCardFillShape(in: stateBackend)
    try assertSRGBHex(accountCardProps.background, hex: 0xF7F7F7)

    // Verify 10pt vertical and horizontal row padding around plain text rows and divider.
    let accountCardFrame = try rootFrame(accountCardID, stateBackend)
    let profileNode = try XCTUnwrap(stateBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Profile"
    })
    let securityNode = try XCTUnwrap(stateBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Security"
    })
    let profileFrame = try rootFrame(profileNode.key, stateBackend)
    let securityFrame = try rootFrame(securityNode.key, stateBackend)
    XCTAssertEqual(profileFrame.minX - accountCardFrame.minX, 10, accuracy: 0.5)
    XCTAssertEqual(profileFrame.minY - accountCardFrame.minY, 10, accuracy: 0.5)
    XCTAssertEqual(accountCardFrame.maxY - securityFrame.maxY, 10, accuracy: 0.5)
    XCTAssertEqual(securityFrame.minY - profileFrame.maxY, 21, accuracy: 0.5)

    let switchBtn = try XCTUnwrap(stateBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Switch Theme"
    }?.key)
    try clickCenter(of: switchBtn, in: stateRenderer, backend: stateBackend, timestamp: 1)

    try assertSRGBHex(try formBackdropColor(in: stateBackend), hex: 0x242123)
    try assertSRGBHex(try groupedCardFillShape(in: stateBackend).1.background, hex: 0x2B282A)
  }

  @MainActor
  func testDesktopGroupedFormPreservesHiddenScrollContentBackground() async throws {
    let customOuter = Color(hex: 0x1A3355)

    for scheme in [ColorScheme.light, .dark] {
      let (renderer, backend) = mountNative(
        SampleDesktopGroupedFormHost(hideBackground: true, outerBackground: customOuter),
        configure: { env in
          env.configureAppearance(.macOS27)
          env.colorScheme = scheme
        }
      )
      defer { renderer.unmount() }

      let formBg = try formBackdropColor(in: backend)
      XCTAssertEqual(
        formBg?.opacity ?? 0,
        0,
        accuracy: 0.001,
        ".scrollContentBackground(.hidden) must suppress opaque desktop Form background"
      )

      let hasOuterSurface = backend.liveNodes.values.contains { node in
        guard let bg = node.props.background, bg.opacity > 0.9 else { return false }
        let bytes = sRGBBytes(bg)
        return bytes.r == 0x1A && bytes.g == 0x33 && bytes.b == 0x55
      }
      XCTAssertTrue(hasOuterSurface, "Outer container background should remain intact behind hidden Form")

      let (_, cardProps) = try groupedCardFillShape(in: backend)
      try assertSRGBHex(cardProps.background, hex: scheme == .dark ? 0x2B282A : 0xF7F7F7)
    }

    // Dynamic toggling between visible and hidden scrollContentBackground updates cleanly.
    let (toggleRenderer, toggleBackend) = mountNative(
      ToggleHiddenBackgroundFormHost(outerColor: customOuter),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { toggleRenderer.unmount() }

    try assertSRGBHex(try formBackdropColor(in: toggleBackend), hex: 0x242123)

    let toggleBtn = try XCTUnwrap(toggleBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Toggle Hidden"
    }?.key)
    try clickCenter(of: toggleBtn, in: toggleRenderer, backend: toggleBackend, timestamp: 1)

    let hiddenBg = try formBackdropColor(in: toggleBackend)
    XCTAssertEqual(hiddenBg?.opacity ?? 0, 0, accuracy: 0.001)
  }

  @MainActor
  func testProtectsColumnsFormIOS27UnconfiguredDefaultsAndSidebarList() async throws {
    // 1. .formStyle(.columns) under .macOS27 stays ungrouped with no grouped Form backdrop or 10pt card.
    let columnsForm = Form {
      Section("Columns") {
        Text("Row A")
        Text("Row B")
      }
    }
    .formStyle(.columns)

    let (columnsRenderer, columnsBackend) = mountNative(
      columnsForm,
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { columnsRenderer.unmount() }

    XCTAssertNil(try formBackdropColor(in: columnsBackend))
    let hasDesktopCardInColumns = columnsBackend.liveNodes.values.contains { entry in
      entry.kind == .shape && abs(entry.props.cornerRadius - 10) < 0.5 && entry.props.borderWidth == 0
    }
    XCTAssertFalse(hasDesktopCardInColumns)

    // 2. Explicit .iOS27 preserves 26pt cards and iOS grouped palette instead of macOS 27 surfaces.
    let groupedForm = Form {
      Section("General") {
        Text("Item One")
        Text("Item Two")
      }
    }
    .formStyle(.grouped)

    let (iosRenderer, iosBackend) = mountNative(
      groupedForm,
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .dark
      },
      size: Size(width: 402, height: 874)
    )
    defer { iosRenderer.unmount() }

    XCTAssertTrue(iosBackend.liveNodes.values.contains { entry in
      entry.kind == .container && entry.props.clipped && abs(entry.props.cornerRadius - 26) < 0.5
    })
    let hasMacOS27CardInIOS = iosBackend.liveNodes.values.contains { entry in
      guard entry.kind == .shape, let bg = entry.props.background, bg.opacity > 0.9 else {
        return false
      }
      let bytes = sRGBBytes(bg)
      return bytes.r == 0x2B && bytes.g == 0x28 && bytes.b == 0x2A
    }
    XCTAssertFalse(hasMacOS27CardInIOS)

    // 3. Unconfigured default environment (drawsDesktopControls == false) preserves legacy Form styling.
    let (defaultRenderer, defaultBackend) = mountNative(
      groupedForm,
      configure: { env in
        env.colorScheme = .dark
      }
    )
    defer { defaultRenderer.unmount() }

    XCTAssertNil(try formBackdropColor(in: defaultBackend))
    let (_, defaultCardProps) = try groupedCardFillShape(in: defaultBackend)
    XCTAssertEqual(defaultCardProps.background?.opacity ?? 0, 0.055, accuracy: 0.005)

    // 4. Live appearance switch (.macOS27 -> .iOS27 -> .macOS27) toggles grouped Form surfaces cleanly.
    let (switchRenderer, switchBackend) = mountNative(
      groupedForm,
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { switchRenderer.unmount() }

    try assertSRGBHex(try formBackdropColor(in: switchBackend), hex: 0x242123)
    try assertSRGBHex(try groupedCardFillShape(in: switchBackend).1.background, hex: 0x2B282A)

    switchBackend.environment.crossSwiftUIAppearance = .iOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    XCTAssertTrue(switchBackend.liveNodes.values.contains { entry in
      entry.kind == .container && entry.props.clipped && abs(entry.props.cornerRadius - 26) < 0.5
    })

    switchBackend.environment.crossSwiftUIAppearance = .macOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    try assertSRGBHex(try formBackdropColor(in: switchBackend), hex: 0x242123)
    try assertSRGBHex(try groupedCardFillShape(in: switchBackend).1.background, hex: 0x2B282A)

    // 5. Desktop .listStyle(.sidebar) does not pick up desktop grouped Form card surfaces.
    let sidebarList = List(selection: Binding<Int?>.constant(1)) {
      Section("Navigation") {
        Text("Home").tag(1)
        Text("Settings").tag(2)
      }
    }
    .listStyle(.sidebar)

    let (sidebarRenderer, sidebarBackend) = mountNative(
      sidebarList,
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { sidebarRenderer.unmount() }

    let hasGroupedFormCardInSidebar = sidebarBackend.liveNodes.values.contains { entry in
      guard entry.kind == .shape, let bg = entry.props.background, bg.opacity > 0.9 else {
        return false
      }
      let bytes = sRGBBytes(bg)
      return bytes.r == 0x2B && bytes.g == 0x28 && bytes.b == 0x2A
    }
    XCTAssertFalse(hasGroupedFormCardInSidebar)
  }
}
