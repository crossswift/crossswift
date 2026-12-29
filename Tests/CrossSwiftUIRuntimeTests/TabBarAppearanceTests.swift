import XCTest
@testable import CrossSwiftUIRuntime

private enum SampleTab: String, Hashable {
  case controls
  case layout
  case navigation
  case settings
}

private struct ActiveTabPreferenceKey: PreferenceKey {
  static let defaultValue: String = ""
  static func reduce(value: inout String, nextValue: () -> String) {
    let next = nextValue()
    if !next.isEmpty { value = next }
  }
}

private struct StatefulTabHost<Selection: Hashable, Content: View>: View {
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
      set: { newValue in
        selection = newValue
        onSelectionChange(newValue)
      }
    )
    content(binding)
  }
}

private struct StatefulCounterTabPage: View {
  let label: String
  @State private var count = 0

  var body: some View {
    VStack(spacing: 12) {
      Text(verbatim: "\(label): \(count)")
      Button("Increment") { count += 1 }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.clear)
    .accessibilityLabel("\(label) Container")
  }
}

private final class ConfigurableRenderBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var transactionHandler: ((() -> Void) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()
  var needsRenderCommands: Bool { false }
  func perform(_ commands: [RenderCommand]) {}
}

final class TabBarAppearanceTests: XCTestCase {
  private let mobileViewport = Size(width: 402, height: 874)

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
    renderer.resize(to: size ?? mobileViewport)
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
    accuracy: Double = 0.01,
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
  func testIOS27FloatingBottomTabBarGeometryIconsSelectedPillAndClickSelection() async throws {
    var observedTab: SampleTab = .controls
    let view = StatefulTabHost(initial: SampleTab.controls, onSelectionChange: { observedTab = $0 }) { selection in
      TabView(selection: selection) {
        Tab("Controls", systemImage: "slider.horizontal.3", value: SampleTab.controls) {
          StatefulCounterTabPage(label: "Controls Page")
        }
        Tab("Layout", systemImage: "square.grid.2x2", value: SampleTab.layout) {
          Text("Layout Page").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        Tab("Navigation", systemImage: "safari", value: SampleTab.navigation) {
          Text("Navigation Page").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        Tab("Settings", systemImage: "gear", value: SampleTab.settings) {
          Text("Settings Page").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }

    let (renderer, backend) = mountNative(view, configure: { env in
      env.configureHostAppearance(
        default: .macOS27,
        processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
      )
      env.colorScheme = .light
    })
    defer { renderer.unmount() }

    // Locate the 4 tab item buttons via their accessibility labels.
    let titles = ["Controls", "Layout", "Navigation", "Settings"]
    let tabButtons: [NativeNodeID] = try titles.map { title in
      try XCTUnwrap(
        backend.liveNodes.first {
          $0.value.kind == .button && $0.value.props.accessibilityLabel == title
        }?.key,
        "Missing tab button for \(title)"
      )
    }

    // The floating capsule bar container is the parent of the tab item buttons.
    let barID = try XCTUnwrap(
      backend.childrenByParent.first(where: { $0.value.contains(tabButtons[0]) })?.key
    )
    let barNode = try XCTUnwrap(backend.liveNodes[barID])
    let barFrame = try rootFrame(barID, backend)
    XCTAssertFalse(barNode.props.isGlassSurface, "Composed iOS 27 tab bar must not use liquid glass")
    XCTAssertEqual(barFrame.minX, 20, accuracy: 0.5)
    XCTAssertEqual(mobileViewport.width - barFrame.maxX, 20, accuracy: 0.5)
    XCTAssertEqual(barFrame.width, 362, accuracy: 0.5)
    XCTAssertEqual(barFrame.height, 62, accuracy: 0.5)
    XCTAssertEqual(mobileViewport.height - barFrame.maxY, 18, accuracy: 0.5)
    XCTAssertEqual(barNode.props.cornerRadius, 31, accuracy: 0.5)

    // Active page content sits above the bottom bar and fills the remaining height (874 - 80 - 8 = 786pt).
    let pageContainer = try XCTUnwrap(backend.liveNodes.first {
      $0.value.props.accessibilityLabel == "Controls Page Container"
    })
    let pageContainerFrame = try rootFrame(pageContainer.key, backend)
    XCTAssertEqual(pageContainerFrame.minY, 0, accuracy: 0.5)
    XCTAssertEqual(pageContainerFrame.width, mobileViewport.width, accuracy: 0.5)
    XCTAssertEqual(pageContainerFrame.height, 786, accuracy: 0.5)
    XCTAssertLessThan(pageContainerFrame.maxY, barFrame.minY)

    // Each tab button shares equal width (354 / 4 = 88.5pt), 54pt height, with SF symbol above label.
    var previousMaxX = barFrame.minX
    for (idx, buttonID) in tabButtons.enumerated() {
      let btnFrame = try rootFrame(buttonID, backend)
      XCTAssertEqual(btnFrame.width, 88.5, accuracy: 0.5, "Tab \(idx) width")
      XCTAssertEqual(btnFrame.height, 54, accuracy: 0.5, "Tab \(idx) height")
      XCTAssertGreaterThanOrEqual(btnFrame.minX, previousMaxX - 0.5)
      previousMaxX = btnFrame.maxX

      let kids = descendants(of: buttonID, in: backend)
      let icon = try XCTUnwrap(kids.first { $0.1 == .path && !$0.2.pathCommands.isEmpty }, "Tab \(idx) icon")
      let text = try XCTUnwrap(kids.first { $0.1 == .text && $0.2.text == titles[idx] }, "Tab \(idx) text")
      let pill = try XCTUnwrap(kids.first { id, kind, props in
        guard kind == .shape, let r = backend.nodeFrames[id] else { return false }
        return abs(r.height - 54) < 0.5 && abs(props.cornerRadius - 27) < 0.5
      }, "Tab \(idx) capsule pill")

      let iconFrame = try rootFrame(icon.0, backend)
      let textFrame = try rootFrame(text.0, backend)
      XCTAssertLessThan(iconFrame.maxY, textFrame.minY, "Icon sits above label")
      XCTAssertEqual(text.2.font?.size, 10)

      if idx == 0 {
        XCTAssertGreaterThan(pill.2.background?.opacity ?? 0, 0.05)
        try assertColor(text.2.foreground, matchesHex: 0x0088FF, in: backend.environment)
      } else {
        XCTAssertEqual(pill.2.background?.opacity ?? 0, 0, accuracy: 0.001)
      }
    }

    // Mutate state on tab 0, switch to tab 2 via pointer click, then switch back to verify state retention.
    let incrementButton = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.text == "Increment"
    }?.key ?? backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Increment"
    }?.key)
    try clickCenter(of: incrementButton, in: renderer, backend: backend, timestamp: 1)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Controls Page: 1" })

    try clickCenter(of: tabButtons[2], in: renderer, backend: backend, timestamp: 2)
    XCTAssertEqual(observedTab, .navigation)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Navigation Page" })

    // Capsule highlight and active tint move to tab 2.
    let tab0Pill = try XCTUnwrap(descendants(of: tabButtons[0], in: backend).first { id, kind, _ in
      kind == .shape && abs((backend.nodeFrames[id]?.height ?? 0) - 54) < 0.5
    })
    let tab2Pill = try XCTUnwrap(descendants(of: tabButtons[2], in: backend).first { id, kind, _ in
      kind == .shape && abs((backend.nodeFrames[id]?.height ?? 0) - 54) < 0.5
    })
    XCTAssertEqual(tab0Pill.2.background?.opacity ?? 0, 0, accuracy: 0.001)
    XCTAssertGreaterThan(tab2Pill.2.background?.opacity ?? 0, 0.05)

    try clickCenter(of: tabButtons[0], in: renderer, backend: backend, timestamp: 3)
    XCTAssertEqual(observedTab, .controls)
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Controls Page: 1" },
      "MobileTabPage preserves inactive tab @State across switches"
    )
  }

  @MainActor
  func testIOS27TabBarDarkModeCustomTintAndBottomSafeArea() async throws {
    let view = TabView {
      Tab("Home", systemImage: "house") {
        Text("Home").frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      Tab("Profile", systemImage: "person") {
        Text("Profile").frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .tint(.purple)

    let (renderer, backend) = mountNative(view, configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .dark
      env.safeAreaInsets = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
    })
    defer { renderer.unmount() }

    let homeButton = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Home"
    }?.key)
    let barID = try XCTUnwrap(
      backend.childrenByParent.first(where: { $0.value.contains(homeButton) })?.key
    )
    let barFrame = try rootFrame(barID, backend)

    // Bottom safe area of 34pt keeps the bar strictly above y = 874 - 34 = 840 without double-padding.
    XCTAssertEqual(barFrame.minX, 20, accuracy: 0.5)
    XCTAssertEqual(barFrame.width, 362, accuracy: 0.5)
    XCTAssertEqual(barFrame.height, 62, accuracy: 0.5)
    XCTAssertEqual(barFrame.maxY, mobileViewport.height - 34, accuracy: 0.5)

    // Dark surface fill and iOS 27 dark purple tint (#DB34F2).
    let barBg = try XCTUnwrap(descendants(of: barID, in: backend).first { id, kind, props in
      guard kind == .shape, let r = backend.nodeFrames[id] else { return false }
      return abs(r.width - 362) < 0.5 && abs(r.height - 62) < 0.5 && (props.background?.opacity ?? 0) > 0.5
    })
    let bgResolved = try XCTUnwrap(barBg.2.background).resolve(in: backend.environment)
    XCTAssertLessThan(Double(bgResolved.red), 0.25)
    XCTAssertLessThan(Double(bgResolved.green), 0.25)
    XCTAssertLessThan(Double(bgResolved.blue), 0.25)

    let activeText = try XCTUnwrap(descendants(of: homeButton, in: backend).first { $0.1 == .text })
    try assertColor(activeText.2.foreground, matchesHex: 0xDB34F2, in: backend.environment)

    // Partial bottom safe area (10pt) still maintains an 18pt visual distance from the physical bottom edge.
    backend.environment.safeAreaInsets = EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0)
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let updatedBarFrame = try rootFrame(barID, backend)
    XCTAssertEqual(mobileViewport.height - updatedBarFrame.maxY, 18, accuracy: 0.5)
    XCTAssertLessThanOrEqual(updatedBarFrame.maxY, mobileViewport.height - 10 + 0.5)
  }

  @MainActor
  func testIOS27TabBarDisabledFocusKeyboardAndFocusedEditorHiding() async throws {
    // 1. Disabled TabView blocks pointer clicks and keyboard navigation.
    var disabledSelection = 0
    let disabledView = StatefulTabHost(initial: 0, onSelectionChange: { disabledSelection = $0 }) { selection in
      TabView(selection: selection) {
        Text("First").tabItem { Label("First", systemImage: "1.circle") }.tag(0)
        Text("Second").tabItem { Label("Second", systemImage: "2.circle") }.tag(1)
      }
      .disabled(true)
    }

    let (disabledRenderer, disabledBackend) = mountNative(disabledView, configure: { env in
      env.configureAppearance(.iOS27)
    })
    defer { disabledRenderer.unmount() }

    let disabledSecond = try XCTUnwrap(disabledBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Second"
    })
    XCTAssertFalse(disabledSecond.value.props.enabled)
    XCTAssertFalse(disabledSecond.value.props.focusable)
    try clickCenter(of: disabledSecond.key, in: disabledRenderer, backend: disabledBackend, timestamp: 1)
    XCTAssertEqual(disabledSelection, 0)
    XCTAssertFalse(disabledRenderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
    XCTAssertEqual(disabledSelection, 0)

    // 2. Enabled TabView supports focus-gated keyboard navigation and hides bar when editor is focused.
    var activeTab = 0
    let enabledView = StatefulTabHost(initial: 0, onSelectionChange: { activeTab = $0 }) { selection in
      TabView(selection: selection) {
        StatefulCounterTabPage(label: "One").tabItem { Label("One", systemImage: "house") }.tag(0)
        Text("Two").frame(maxWidth: .infinity, maxHeight: .infinity)
          .tabItem { Label("Two", systemImage: "magnifyingglass") }.tag(1)
        Text("Three").frame(maxWidth: .infinity, maxHeight: .infinity)
          .tabItem { Label("Three", systemImage: "gear") }.tag(2)
      }
    }

    let (renderer, backend) = mountNative(enabledView, configure: { env in
      env.configureAppearance(.iOS27)
    })
    defer { renderer.unmount() }

    let firstBtn = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "One"
    })
    XCTAssertTrue(firstBtn.value.props.focusable)

    // Unfocused tab bar ignores arrow keys so active tab content keeps keyboard input.
    XCTAssertFalse(renderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
    XCTAssertEqual(activeTab, 0)

    // Focusing a tab button enables arrow / Home / End navigation.
    renderer.dispatchFocusChanged(firstBtn.key, focused: true)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
    XCTAssertEqual(activeTab, 1)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .end)))
    XCTAssertEqual(activeTab, 2)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .leftArrow)))
    XCTAssertEqual(activeTab, 1)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .home)))
    XCTAssertEqual(activeTab, 0)

    renderer.dispatchFocusChanged(firstBtn.key, focused: false)
    XCTAssertFalse(renderer.dispatchKeyPress(KeyPress(key: .rightArrow)))
    XCTAssertEqual(activeTab, 0)

    // Focused editor hides the floating bar and expands content to full 874pt viewport height.
    let initialPage = try XCTUnwrap(backend.liveNodes.first {
      $0.value.props.accessibilityLabel == "One Container"
    })
    XCTAssertEqual(try rootFrame(initialPage.key, backend).height, 786, accuracy: 0.5)

    backend.environment.hasFocusedEditor = true
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    XCTAssertNil(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "One"
    })
    let expandedPage = try XCTUnwrap(backend.liveNodes.first {
      $0.value.props.accessibilityLabel == "One Container"
    })
    XCTAssertEqual(try rootFrame(expandedPage.key, backend).height, mobileViewport.height, accuracy: 0.5)

    backend.environment.hasFocusedEditor = false
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let restoredBtn = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "One"
    }?.key)
    let restoredBar = try XCTUnwrap(
      backend.childrenByParent.first(where: { $0.value.contains(restoredBtn) })?.key
    )
    XCTAssertEqual(try rootFrame(restoredBar, backend).height, 62, accuracy: 0.5)
    let restoredPage = try XCTUnwrap(backend.liveNodes.first {
      $0.value.props.accessibilityLabel == "One Container"
    })
    XCTAssertEqual(try rootFrame(restoredPage.key, backend).height, 786, accuracy: 0.5)
  }

  @MainActor
  func testIOS27SemanticsAccessibilityPreferencesAndHarmonyNativeTakeover() async throws {
    // 1. Explicit composed .iOS27 preserves usesComposedContent, accessibility traits, intAction, and preferences.
    var reportedPreference = ""
    var tabSelection = 0
    let prefView = StatefulTabHost(initial: 0, onSelectionChange: { tabSelection = $0 }) { selection in
      TabView(selection: selection) {
        Text("Home Body")
          .preference(key: ActiveTabPreferenceKey.self, value: "pref-home")
          .tabItem { Label("Home", systemImage: "house") }
          .tag(0)
        Text("Explore Body")
          .preference(key: ActiveTabPreferenceKey.self, value: "pref-explore")
          .tabItem { Label("Explore", systemImage: "safari") }
          .tag(1)
      }
      .onPreferenceChange(ActiveTabPreferenceKey.self) { reportedPreference = $0 }
    }

    let composedBackend = ConfigurableRenderBackend()
    composedBackend.environment.configureAppearance(.iOS27)
    let composedRenderer = Renderer(backend: composedBackend, root: AnyView(prefView), size: mobileViewport)
    defer { composedRenderer.unmount() }
    composedRenderer.mount()

    let tabContent = try XCTUnwrap(findSemantic("tabContent", in: composedRenderer.tree))
    let tabBar = try XCTUnwrap(findSemantic("tabBar", in: composedRenderer.tree))
    XCTAssertEqual(tabContent.props.semanticControl?.usesComposedContent, true)
    XCTAssertEqual(tabContent.props.semanticControl?.doubleValue ?? 0, 88, accuracy: 0.5)
    XCTAssertEqual(tabBar.props.semanticControl?.usesComposedContent, true)
    XCTAssertEqual(tabBar.props.semanticControl?.items, ["Home", "Explore"])
    XCTAssertEqual(tabBar.props.semanticControl?.itemIcons, ["house", "safari"])
    XCTAssertEqual(tabBar.props.semanticControl?.intValue, 0)
    XCTAssertEqual(tabBar.frame.minX, 20, accuracy: 0.5)
    XCTAssertEqual(tabBar.frame.width, 362, accuracy: 0.5)
    XCTAssertEqual(tabBar.frame.height, 62, accuracy: 0.5)
    XCTAssertEqual(mobileViewport.height - tabBar.frame.maxY, 18, accuracy: 0.5)
    XCTAssertEqual(reportedPreference, "pref-home")

    let buttons = collectElements(tabBar, matching: { $0.kind == .styledButton })
    XCTAssertEqual(buttons.count, 2)
    XCTAssertTrue(AccessibilityTraits(rawValue: buttons[0].props.accessibilityTraits).contains(.isSelected))
    XCTAssertTrue(AccessibilityTraits(rawValue: buttons[0].props.accessibilityTraits).contains(.isButton))
    XCTAssertFalse(AccessibilityTraits(rawValue: buttons[1].props.accessibilityTraits).contains(.isSelected))

    // Semantic intAction switches selection, accessibility traits, and propagated preference.
    composedRenderer.performIntInput(tabBar.id, value: 1)
    composedRenderer.renderIfNeeded()
    XCTAssertEqual(tabSelection, 1)
    XCTAssertEqual(reportedPreference, "pref-explore")
    let updatedBar = try XCTUnwrap(findSemantic("tabBar", in: composedRenderer.tree))
    let updatedButtons = collectElements(updatedBar, matching: { $0.kind == .styledButton })
    XCTAssertFalse(AccessibilityTraits(rawValue: updatedButtons[0].props.accessibilityTraits).contains(.isSelected))
    XCTAssertTrue(AccessibilityTraits(rawValue: updatedButtons[1].props.accessibilityTraits).contains(.isSelected))

    // 2. Harmony phone native mobile takeover (disablesNativeControlOverrides: false) keeps native semantics.
    var harmonyTab = 0
    let harmonyView = StatefulTabHost(initial: 0, onSelectionChange: { harmonyTab = $0 }) { selection in
      TabView(selection: selection) {
        Text("Feed").tabItem { Label("Feed", systemImage: "house") }.tag(0)
        Text("Inbox").tabItem { Label("Inbox", systemImage: "tray") }.tag(1)
      }
    }
    let harmonyBackend = ConfigurableRenderBackend()
    harmonyBackend.environment.configureHostAppearance(
      default: .iOS27,
      processEnvironment: [:],
      disablesNativeControlOverrides: false
    )
    let harmonyRenderer = Renderer(backend: harmonyBackend, root: AnyView(harmonyView), size: mobileViewport)
    defer { harmonyRenderer.unmount() }
    harmonyRenderer.mount()

    let nativeContent = try XCTUnwrap(findSemantic("tabContent", in: harmonyRenderer.tree))
    let nativeBar = try XCTUnwrap(findSemantic("tabBar", in: harmonyRenderer.tree))
    XCTAssertEqual(nativeContent.props.semanticControl?.usesComposedContent, false)
    XCTAssertEqual(nativeContent.props.semanticControl?.doubleValue ?? 0, 80, accuracy: 0.5)
    XCTAssertEqual(nativeBar.props.semanticControl?.usesComposedContent, false)
    XCTAssertEqual(nativeBar.frame.minX, 0, accuracy: 0.5)
    XCTAssertEqual(nativeBar.frame.width, mobileViewport.width, accuracy: 0.5)
    XCTAssertEqual(nativeBar.frame.height, 72, accuracy: 0.5)
    XCTAssertEqual(nativeBar.frame.maxY, mobileViewport.height, accuracy: 0.5)

    harmonyRenderer.performIntInput(nativeBar.id, value: 1)
    harmonyRenderer.renderIfNeeded()
    XCTAssertEqual(harmonyTab, 1)
    let updatedNativeBar = try XCTUnwrap(findSemantic("tabBar", in: harmonyRenderer.tree))
    XCTAssertEqual(updatedNativeBar.props.semanticControl?.intValue, 1)
  }

  @MainActor
  func testDesktopMacOS27UnconfiguredAndLiveAppearanceSwitchingRemainIntact() async throws {
    var selected = 0
    let view = StatefulTabHost(initial: 0, onSelectionChange: { selected = $0 }) { selection in
      TabView(selection: selection) {
        Text("Alpha Content").tabItem { Label("Alpha", systemImage: "a.circle") }.tag(0)
        Text("Beta Content").tabItem { Label("Beta", systemImage: "b.circle") }.tag(1)
      }
    }

    // 1. Desktop .macOS27 uses top segmented tab bar.
    let (renderer, backend) = mountNative(view, configure: { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    })
    defer { renderer.unmount() }

    let macBeta = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Beta"
    }?.key)
    let macBetaFrame = try rootFrame(macBeta, backend)
    XCTAssertLessThan(macBetaFrame.minY, 40, "macOS 27 TabView renders segmented tabs at the top")

    try clickCenter(of: macBeta, in: renderer, backend: backend, timestamp: 1)
    XCTAssertEqual(selected, 1)

    // 2. Live switch to .iOS27 moves tab bar to bottom floating capsule; switching back restores top bar.
    backend.environment.crossSwiftUIAppearance = .iOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let iosBetaButton = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Beta"
    }?.key)
    let iosBar = try XCTUnwrap(
      backend.childrenByParent.first(where: { $0.value.contains(iosBetaButton) })?.key
    )
    let iosBarFrame = try rootFrame(iosBar, backend)
    XCTAssertGreaterThan(iosBarFrame.minY, mobileViewport.height - 100)
    XCTAssertEqual(iosBarFrame.minX, 20, accuracy: 0.5)
    XCTAssertEqual(mobileViewport.height - iosBarFrame.maxY, 18, accuracy: 0.5)

    backend.environment.crossSwiftUIAppearance = .macOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let restoredMacBeta = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Beta"
    }?.key)
    XCTAssertLessThan(try rootFrame(restoredMacBeta, backend).minY, 40)

    // 3. Unconfigured environment preserves legacy desktop top segmented layout on non-mobile hosts.
    let unconfiguredBackend = ConfigurableRenderBackend()
    let unconfiguredRenderer = Renderer(
      backend: unconfiguredBackend,
      root: AnyView(view),
      size: mobileViewport
    )
    defer { unconfiguredRenderer.unmount() }
    unconfiguredRenderer.mount()

    let unconfiguredBar = try XCTUnwrap(findSemantic("tabBar", in: unconfiguredRenderer.tree))
    XCTAssertLessThan(unconfiguredBar.frame.minY, 40)
    XCTAssertNil(findSemantic("tabContent", in: unconfiguredRenderer.tree))
  }
}
