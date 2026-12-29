import XCTest
@testable import CrossSwiftUIRuntime

private struct SampleDesktopSplitHost: View {
  var body: some View {
    NavigationSplitView {
      Text("SidebarItem")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } detail: {
      Text("DetailItem")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}

private struct ToggleSchemeSplitHost: View {
  @State private var isDark = true

  var body: some View {
    NavigationSplitView {
      Button("ToggleScheme") {
        isDark.toggle()
      }
    } detail: {
      Text("ToggleDetail")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .environment(\.colorScheme, isDark ? .dark : .light)
  }
}

private struct CustomStyledSplitHost: View {
  let explicitColor: Color

  var body: some View {
    NavigationSplitView {
      Text("SidebarCustom")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } detail: {
      VStack(alignment: .leading, spacing: 12) {
        Text("CardContent")
          .padding(12)
          .background(Color.gray.opacity(0.08))
        Text("ExplicitSurface")
          .padding(12)
          .background(explicitColor)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}

final class DesktopSplitViewAppearanceTests: XCTestCase {
  private let desktopViewport = Size(width: 1080, height: 740)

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
  private func nearestBackgroundColor(
    from id: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> Color? {
    var current: NativeNodeID? = id
    while let nodeID = current {
      if let bg = backend.liveNodes[nodeID]?.props.background {
        return bg
      }
      current = parentID(of: nodeID, in: backend)
    }
    return nil
  }

  @MainActor
  private func splitPaneBackground(
    containingText text: String,
    expectedMinX: Double,
    in backend: FakeNativeBackend
  ) throws -> Color {
    let leaf = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == text
    })
    var current: NativeNodeID? = leaf.key
    var matched: Color? = nil
    while let nodeID = current {
      if let entry = backend.liveNodes[nodeID],
        let bg = entry.props.background,
        let rect = try? rootFrame(nodeID, backend),
        abs(rect.height - desktopViewport.height) < 0.5,
        abs(rect.minX - expectedMinX) < 1.0
      {
        matched = bg
      }
      current = parentID(of: nodeID, in: backend)
    }
    return try XCTUnwrap(matched, "Expected split pane background at minX \(expectedMinX) for \(text)")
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

  func testMacOS27SplitViewPaletteUsesExactSRGBChannelsAndGating() throws {
    var defaultEnv = EnvironmentValues()
    XCTAssertFalse(defaultEnv.usesConfiguredMacOS27SplitView)

    defaultEnv.configureAppearance(.iOS27)
    XCTAssertFalse(defaultEnv.usesConfiguredMacOS27SplitView)

    defaultEnv.configureAppearance(.macOS27)
    XCTAssertTrue(defaultEnv.usesConfiguredMacOS27SplitView)

    try assertSRGBHex(DesktopSplitViewPalette.detailBackground.resolved(in: .dark), hex: 0x242123)
    try assertSRGBHex(DesktopSplitViewPalette.detailBackground.resolved(in: .light), hex: 0xFFFFFF)

    try assertSRGBHex(DesktopSplitViewPalette.activeSidebarBackground.resolved(in: .dark), hex: 0x2A262A)
    try assertSRGBHex(DesktopSplitViewPalette.inactiveSidebarBackground.resolved(in: .dark), hex: 0x2A262A)
    try assertSRGBHex(DesktopSplitViewPalette.activeSidebarBackground.resolved(in: .light), hex: 0xEEECEE)
    try assertSRGBHex(DesktopSplitViewPalette.inactiveSidebarBackground.resolved(in: .light), hex: 0xF3F2F3)

    XCTAssertEqual(
      DesktopSplitViewPalette.fallbackDetailBackground.resolved(in: .dark),
      Color(red: 0.105, green: 0.105, blue: 0.12, opacity: 1.0)
    )
    XCTAssertEqual(
      DesktopSplitViewPalette.fallbackDetailBackground.resolved(in: .light),
      Color(red: 0.965, green: 0.965, blue: 0.973, opacity: 1.0)
    )
    XCTAssertEqual(
      DesktopSplitViewPalette.fallbackSidebarBackground.resolved(in: .dark),
      Color(red: 0.13, green: 0.13, blue: 0.145, opacity: 1.0)
    )
    XCTAssertEqual(
      DesktopSplitViewPalette.fallbackSidebarBackground.resolved(in: .light),
      Color(red: 0.945, green: 0.945, blue: 0.96, opacity: 1.0)
    )
  }

  @MainActor
  func testMacOS27SplitViewInitialDarkAndLightSurfaces() async throws {
    // 1. Initial dark mode under explicit macOS 27 desktop appearance.
    let (darkRenderer, darkBackend) = mountNative(
      SampleDesktopSplitHost(),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { darkRenderer.unmount() }

    let darkDetail = try splitPaneBackground(
      containingText: "DetailItem",
      expectedMinX: 290,
      in: darkBackend
    )
    let darkSidebar = try splitPaneBackground(
      containingText: "SidebarItem",
      expectedMinX: 0,
      in: darkBackend
    )
    try assertSRGBHex(darkDetail, hex: 0x242123)
    try assertSRGBHex(darkSidebar, hex: 0x2A262A)

    // 2. Initial light mode preserves existing active/inactive sidebar and white detail.
    for isActive in [true, false] {
      let (lightRenderer, lightBackend) = mountNative(
        SampleDesktopSplitHost(),
        configure: { env in
          env.configureHostAppearance(
            default: .macOS27,
            processEnvironment: [:]
          )
          env.colorScheme = .light
          env.desktopWindowActive = isActive
        }
      )
      defer { lightRenderer.unmount() }

      let lightDetail = try splitPaneBackground(
        containingText: "DetailItem",
        expectedMinX: 290,
        in: lightBackend
      )
      let lightSidebar = try splitPaneBackground(
        containingText: "SidebarItem",
        expectedMinX: 0,
        in: lightBackend
      )
      try assertSRGBHex(lightDetail, hex: 0xFFFFFF)
      try assertSRGBHex(lightSidebar, hex: isActive ? 0xEEECEE : 0xF3F2F3)
    }
  }

  @MainActor
  func testMacOS27SplitViewColorSchemeSwitchingUpdatesSurfaces() async throws {
    // 1. Host environment colorScheme switching: light -> dark -> light.
    let (renderer, backend) = mountNative(
      SampleDesktopSplitHost(),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
      }
    )
    defer { renderer.unmount() }

    try assertSRGBHex(
      try splitPaneBackground(containingText: "DetailItem", expectedMinX: 290, in: backend),
      hex: 0xFFFFFF
    )
    try assertSRGBHex(
      try splitPaneBackground(containingText: "SidebarItem", expectedMinX: 0, in: backend),
      hex: 0xEEECEE
    )

    backend.environment.colorScheme = .dark
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    try assertSRGBHex(
      try splitPaneBackground(containingText: "DetailItem", expectedMinX: 290, in: backend),
      hex: 0x242123
    )
    try assertSRGBHex(
      try splitPaneBackground(containingText: "SidebarItem", expectedMinX: 0, in: backend),
      hex: 0x2A262A
    )

    backend.environment.colorScheme = .light
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    try assertSRGBHex(
      try splitPaneBackground(containingText: "DetailItem", expectedMinX: 290, in: backend),
      hex: 0xFFFFFF
    )
    try assertSRGBHex(
      try splitPaneBackground(containingText: "SidebarItem", expectedMinX: 0, in: backend),
      hex: 0xEEECEE
    )

    // 2. Subtree .environment(\.colorScheme, ...) toggling via state: dark -> light -> dark.
    let (stateRenderer, stateBackend) = mountNative(
      ToggleSchemeSplitHost(),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
      }
    )
    defer { stateRenderer.unmount() }

    try assertSRGBHex(
      try splitPaneBackground(containingText: "ToggleDetail", expectedMinX: 290, in: stateBackend),
      hex: 0x242123
    )

    let toggleBtn = try XCTUnwrap(stateBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.text == "ToggleScheme"
    }?.key)
    stateRenderer.dispatchTap(toggleBtn)
    stateRenderer.renderIfNeeded()

    try assertSRGBHex(
      try splitPaneBackground(containingText: "ToggleDetail", expectedMinX: 290, in: stateBackend),
      hex: 0xFFFFFF
    )

    let toggleBtnAgain = try XCTUnwrap(stateBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.text == "ToggleScheme"
    }?.key)
    stateRenderer.dispatchTap(toggleBtnAgain)
    stateRenderer.renderIfNeeded()

    try assertSRGBHex(
      try splitPaneBackground(containingText: "ToggleDetail", expectedMinX: 290, in: stateBackend),
      hex: 0x242123
    )
  }

  @MainActor
  func testProtectsIOS27UnconfiguredDefaultsAppearanceSwitchAndCustomColors() async throws {
    // 1. Explicit iOS 27 and unconfigured environments keep non-desktop split surfaces.
    for configure in [
      { (env: inout EnvironmentValues) in
        env.configureAppearance(.iOS27)
        env.colorScheme = .dark
      },
      { (env: inout EnvironmentValues) in
        env.configureHostAppearance(
          default: .macOS27,
          processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
        )
        env.colorScheme = .dark
      },
      { (env: inout EnvironmentValues) in
        env.colorScheme = .dark
      },
    ] {
      let (renderer, backend) = mountNative(SampleDesktopSplitHost(), configure: configure)
      defer { renderer.unmount() }

      let detail = try splitPaneBackground(
        containingText: "DetailItem",
        expectedMinX: 233,
        in: backend
      )
      let sidebar = try splitPaneBackground(
        containingText: "SidebarItem",
        expectedMinX: 0,
        in: backend
      )
      XCTAssertEqual(detail, Color(red: 0.105, green: 0.105, blue: 0.12, opacity: 1.0))
      XCTAssertEqual(sidebar, Color(red: 0.13, green: 0.13, blue: 0.145, opacity: 1.0))
    }

    // 2. Live appearance switch (.macOS27 -> .iOS27 -> .macOS27) in dark mode.
    let (switchRenderer, switchBackend) = mountNative(
      SampleDesktopSplitHost(),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { switchRenderer.unmount() }

    try assertSRGBHex(
      try splitPaneBackground(containingText: "DetailItem", expectedMinX: 290, in: switchBackend),
      hex: 0x242123
    )

    switchBackend.environment.crossSwiftUIAppearance = .iOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    let iosDetail = try splitPaneBackground(
      containingText: "DetailItem",
      expectedMinX: 233,
      in: switchBackend
    )
    XCTAssertEqual(iosDetail, Color(red: 0.105, green: 0.105, blue: 0.12, opacity: 1.0))

    switchBackend.environment.crossSwiftUIAppearance = .macOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    try assertSRGBHex(
      try splitPaneBackground(containingText: "DetailItem", expectedMinX: 290, in: switchBackend),
      hex: 0x242123
    )

    // 3. Explicit app colors and Color.gray.opacity(0.08) cards remain untouched.
    let explicitColor = Color(red: 0.2, green: 0.4, blue: 0.6, opacity: 1.0)
    let (customRenderer, customBackend) = mountNative(
      CustomStyledSplitHost(explicitColor: explicitColor),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { customRenderer.unmount() }

    let cardText = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "CardContent"
    })
    let cardBg = try XCTUnwrap(nearestBackgroundColor(from: cardText.key, in: customBackend))
    let expectedCardBg = Color.gray.opacity(0.08).resolve(in: customBackend.environment)
    XCTAssertEqual(cardBg.red, Double(expectedCardBg.red), accuracy: 0.001)
    XCTAssertEqual(cardBg.green, Double(expectedCardBg.green), accuracy: 0.001)
    XCTAssertEqual(cardBg.blue, Double(expectedCardBg.blue), accuracy: 0.001)
    XCTAssertEqual(cardBg.opacity, 0.08, accuracy: 0.0001)

    let explicitText = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "ExplicitSurface"
    })
    let explicitBg = try XCTUnwrap(nearestBackgroundColor(from: explicitText.key, in: customBackend))
    XCTAssertEqual(explicitBg, explicitColor)

    try assertSRGBHex(
      try splitPaneBackground(containingText: "CardContent", expectedMinX: 290, in: customBackend),
      hex: 0x242123
    )
  }
}
