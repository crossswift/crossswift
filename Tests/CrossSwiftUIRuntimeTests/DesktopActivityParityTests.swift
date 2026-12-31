@testable import CrossSwiftUIRuntime
import XCTest

private final class DesktopHostBackend: RenderBackend {
  var environment: EnvironmentValues
  var needsRenderCommands: Bool { true }
  var tapHandler: ((NodeID) -> Void)?

  init(desktopWindowActive: Bool = true, colorScheme: ColorScheme = .light) {
    var env = EnvironmentValues()
    env.configureDesktopControls()
    env.colorScheme = colorScheme
    env.desktopWindowActive = desktopWindowActive
    self.environment = env
  }
}

private struct ActivityReadoutView: View {
  let prefix: String
  @Environment(\.controlActiveState) private var controlActiveState
  @Environment(\.desktopWindowActive) private var desktopWindowActive

  var body: some View {
    let stateName: String
    switch controlActiveState {
    case .key: stateName = "key"
    case .active: stateName = "active"
    case .inactive: stateName = "inactive"
    }
    let inactiveControls = EnvironmentValues.current.inactiveDesktopControls
    return Text(verbatim: "\(prefix):\(stateName):\(desktopWindowActive):\(inactiveControls)")
      .fixedSize()
  }
}

private final class EvalCounterBox: @unchecked Sendable {
  var count = 0
}

private struct EquatableActivityLeaf: View, Equatable {
  let id: Int
  let counter: EvalCounterBox

  nonisolated static func == (lhs: EquatableActivityLeaf, rhs: EquatableActivityLeaf) -> Bool {
    lhs.id == rhs.id && lhs.counter === rhs.counter
  }

  var body: some View {
    counter.count += 1
    let env = EnvironmentValues.current
    let stateName: String
    switch env.controlActiveState {
    case .key: stateName = "key"
    case .active: stateName = "active"
    case .inactive: stateName = "inactive"
    }
    return Text(verbatim: "eq:\(stateName):\(env.desktopWindowActive)")
      .fixedSize()
  }
}

private struct EquatableActivityDriver: View {
  let counter: EvalCounterBox
  @State private var activeState: ControlActiveState = .inactive
  @State private var unrelated = 0

  var body: some View {
    VStack(spacing: 4) {
      Text(verbatim: "unrelated=\(unrelated)").fixedSize()
      EquatableActivityLeaf(id: 1, counter: counter)
        .environment(\.controlActiveState, activeState)
      Button("Unrelated") { unrelated += 1 }
      Button("Key") { activeState = .key }
      Button("Active") { activeState = .active }
      Button("Inactive") { activeState = .inactive }
    }
  }
}

final class DesktopActivityParityTests: XCTestCase {
  override func setUp() {
    super.setUp()
    StateRegistry.shared.reset()
  }

  private func desktopLightEnvironment(active: Bool = true) -> EnvironmentValues {
    var env = EnvironmentValues()
    env.configureDesktopControls()
    env.colorScheme = .light
    env.desktopWindowActive = active
    return env
  }

  private func assertColorEqual(
    _ actual: Color?,
    _ expected: Color,
    _ context: String = "",
    accuracy: Double = 0.002,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    guard let actual else {
      XCTFail("\(context) expected color \(expected), got nil", file: file, line: line)
      return
    }
    let msg = "\(context) actual=\(actual) expected=\(expected)"
    XCTAssertEqual(actual.red, expected.red, accuracy: accuracy, msg, file: file, line: line)
    XCTAssertEqual(actual.green, expected.green, accuracy: accuracy, msg, file: file, line: line)
    XCTAssertEqual(actual.blue, expected.blue, accuracy: accuracy, msg, file: file, line: line)
    XCTAssertEqual(actual.opacity, expected.opacity, accuracy: accuracy, msg, file: file, line: line)
  }

  private func allTextValues(in root: Element) -> [String] {
    allNodes(root).compactMap { $0.kind == .text ? $0.props.text : nil }
  }

  private func assertContainsText(
    _ expected: String,
    in texts: [String],
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertTrue(
      texts.contains(expected),
      "Missing '\(expected)' in actual texts: \(texts)",
      file: file,
      line: line
    )
  }

  private func branch(id: String, in root: Element) -> Element? {
    if root.explicitID == AnyHashable(id) { return root }
    for child in root.children {
      if let found = branch(id: id, in: child) { return found }
    }
    return nil
  }

  private func buttonElement(labeled title: String, in root: Element) -> Element? {
    if root.kind == .styledButton, findNode(in: root, text: title) != nil {
      return root
    }
    for child in root.children {
      if let found = buttonElement(labeled: title, in: child) { return found }
    }
    return nil
  }

  private func nonClearBackgroundColors(in element: Element) -> [Color] {
    allNodes(element).compactMap { node -> Color? in
      guard let bg = node.props.background, bg.opacity > 0.001 else { return nil }
      return bg
    }
  }

  private func containsColor(_ target: Color, in colors: [Color], accuracy: Double = 0.002) -> Bool {
    colors.contains {
      abs($0.red - target.red) < accuracy
        && abs($0.green - target.green) < accuracy
        && abs($0.blue - target.blue) < accuracy
        && abs($0.opacity - target.opacity) < accuracy
    }
  }

  // MARK: - Bidirectional Environment Mapping & Equivalence

  func testBidirectionalEnvironmentMappingAndEquivalence() async {
    var env = desktopLightEnvironment(active: true)
    XCTAssertEqual(env.controlActiveState, .key)
    XCTAssertTrue(env.desktopWindowActive)
    XCTAssertFalse(env.inactiveDesktopControls)

    env.desktopWindowActive = false
    XCTAssertEqual(env.controlActiveState, .inactive)
    XCTAssertFalse(env.desktopWindowActive)
    XCTAssertTrue(env.inactiveDesktopControls)

    env.desktopWindowActive = true
    XCTAssertEqual(env.controlActiveState, .key)
    XCTAssertTrue(env.desktopWindowActive)
    XCTAssertFalse(env.inactiveDesktopControls)

    env.controlActiveState = .active
    XCTAssertEqual(env.controlActiveState, .active)
    XCTAssertTrue(env.desktopWindowActive)
    XCTAssertFalse(env.inactiveDesktopControls)

    env.desktopWindowActive = true
    XCTAssertEqual(env.controlActiveState, .active)

    env.controlActiveState = .inactive
    XCTAssertFalse(env.desktopWindowActive)
    XCTAssertTrue(env.inactiveDesktopControls)

    env.controlActiveState = .key
    XCTAssertTrue(env.desktopWindowActive)

    var keyDefault = EnvironmentValues()
    var keyExplicit = EnvironmentValues()
    keyExplicit.controlActiveState = .key
    var activeExplicit = EnvironmentValues()
    activeExplicit.controlActiveState = .active
    var inactiveFromKey = EnvironmentValues()
    inactiveFromKey.controlActiveState = .inactive
    var inactiveFromHost = EnvironmentValues()
    inactiveFromHost.desktopWindowActive = false

    XCTAssertTrue(keyDefault.isEquivalent(to: keyExplicit))
    XCTAssertFalse(keyDefault.isEquivalent(to: activeExplicit))
    XCTAssertFalse(keyExplicit.isEquivalent(to: activeExplicit))
    XCTAssertTrue(inactiveFromKey.isEquivalent(to: inactiveFromHost))
    XCTAssertFalse(keyDefault.isEquivalent(to: inactiveFromHost))
    XCTAssertFalse(activeExplicit.isEquivalent(to: inactiveFromHost))

    inactiveFromHost.desktopWindowActive = true
    XCTAssertTrue(keyDefault.isEquivalent(to: inactiveFromHost))
    keyDefault.desktopWindowActive = false
    XCTAssertTrue(keyDefault.isEquivalent(to: inactiveFromKey))
  }

  // MARK: - Host Transitions & Subtree Overrides

  @MainActor
  func testHostTransitionsAndSubtreeOverridesInRenderer() async {
    let backend = DesktopHostBackend(desktopWindowActive: false)
    let root = VStack(spacing: 4) {
      VStack(spacing: 2) {
        ActivityReadoutView(prefix: "key-override")
        ActivityReadoutView(prefix: "nested-inactive")
          .environment(\.controlActiveState, .inactive)
      }
      .environment(\.controlActiveState, .key)
      ActivityReadoutView(prefix: "active-override")
        .environment(\.controlActiveState, .active)
      ActivityReadoutView(prefix: "sibling-host")
      ActivityReadoutView(prefix: "transformed")
        .transformEnvironment(\.controlActiveState) { current in
          current = (current == .inactive) ? .active : .inactive
        }
    }

    let renderer = Renderer(backend: backend, root: AnyView(root), size: Size(width: 480, height: 240))
    renderer.mount()
    defer { renderer.unmount() }

    let initialTexts = allTextValues(in: renderer.tree!)
    assertContainsText("key-override:key:true:false", in: initialTexts)
    assertContainsText("nested-inactive:inactive:false:true", in: initialTexts)
    assertContainsText("active-override:active:true:false", in: initialTexts)
    assertContainsText("sibling-host:inactive:false:true", in: initialTexts)
    assertContainsText("transformed:active:true:false", in: initialTexts)

    backend.environment.desktopWindowActive = true
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let activeTexts = allTextValues(in: renderer.tree!)
    assertContainsText("key-override:key:true:false", in: activeTexts)
    assertContainsText("nested-inactive:inactive:false:true", in: activeTexts)
    assertContainsText("active-override:active:true:false", in: activeTexts)
    assertContainsText("sibling-host:key:true:false", in: activeTexts)
    assertContainsText("transformed:inactive:false:true", in: activeTexts)

    backend.environment.desktopWindowActive = false
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let revertedTexts = allTextValues(in: renderer.tree!)
    assertContainsText("key-override:key:true:false", in: revertedTexts)
    assertContainsText("sibling-host:inactive:false:true", in: revertedTexts)
    assertContainsText("transformed:active:true:false", in: revertedTexts)
  }

  @MainActor
  func testNativeRendererRespectsHostWindowActivationTransitions() async {
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    backend.environment.desktopWindowActive = false

    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        VStack(spacing: 4) {
          ActivityReadoutView(prefix: "native-override")
            .environment(\.controlActiveState, .key)
          ActivityReadoutView(prefix: "native-host")
        }
      )
    )
    renderer.resize(to: Size(width: 640, height: 120))
    renderer.mount()
    defer { renderer.unmount() }

    func liveTexts() -> [String] {
      backend.liveNodes.values.filter { $0.kind == .text }.map(\.props.text).sorted()
    }

    let initial = liveTexts()
    assertContainsText("native-override:key:true:false", in: initial)
    assertContainsText("native-host:inactive:false:true", in: initial)

    backend.environment.desktopWindowActive = true
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    let active = liveTexts()
    assertContainsText("native-override:key:true:false", in: active)
    assertContainsText("native-host:key:true:false", in: active)

    backend.environment.desktopWindowActive = false
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    let reverted = liveTexts()
    assertContainsText("native-override:key:true:false", in: reverted)
    assertContainsText("native-host:inactive:false:true", in: reverted)
  }

  @MainActor
  func testEquatableViewRedrawsOnlyWhenControlActiveStateChanges() async {
    let counter = EvalCounterBox()
    let backend = DesktopHostBackend(desktopWindowActive: true)
    let renderer = Renderer(
      backend: backend,
      root: AnyView(EquatableActivityDriver(counter: counter)),
      size: Size(width: 360, height: 220)
    )
    renderer.mount()
    defer { renderer.unmount() }

    XCTAssertEqual(counter.count, 1)
    assertContainsText("eq:inactive:false", in: allTextValues(in: renderer.tree!))

    guard let unrelatedBtn = buttonElement(labeled: "Unrelated", in: renderer.tree!) else {
      return XCTFail("Expected Unrelated button")
    }
    renderer.performTap(unrelatedBtn.id)
    assertContainsText("unrelated=1", in: allTextValues(in: renderer.tree!))
    XCTAssertEqual(counter.count, 1, "Unchanged controlActiveState should not re-evaluate Equatable leaf")

    for (title, expectedCount, expectedText) in [
      ("Key", 2, "eq:key:true"),
      ("Active", 3, "eq:active:true"),
      ("Inactive", 4, "eq:inactive:false"),
    ] {
      guard let btn = buttonElement(labeled: title, in: renderer.tree!) else {
        return XCTFail("Expected \(title) button")
      }
      renderer.performTap(btn.id)
      XCTAssertEqual(counter.count, expectedCount, "Expected redraw after tapping \(title)")
      assertContainsText(expectedText, in: allTextValues(in: renderer.tree!))
    }
  }

  // MARK: - Button & Selection Style Changes

  @MainActor
  func testProminentButtonStyleFollowsControlActiveStateAndHostChanges() async {
    let desktopEnv = desktopLightEnvironment(active: true)
    let activeBlueFill = Color(hex: 0x007AFF)
    let activeLabelInk = Color.white
    let inactiveFill = Color(
      DesktopButtonMetrics.background(enabled: true, pressed: false).resolve(in: desktopEnv)
    )
    let inactiveLabelInk = Color(Color.primary.resolve(in: desktopEnv))

    func assertButtonVisual(
      title: String,
      in tree: Element,
      expectActive: Bool,
      file: StaticString = #filePath,
      line: UInt = #line
    ) {
      guard let btn = buttonElement(labeled: title, in: tree),
        let label = findNode(in: btn, text: title)
      else {
        return XCTFail("Missing button '\(title)' in texts=\(allTextValues(in: tree))", file: file, line: line)
      }
      let fills = nonClearBackgroundColors(in: btn)
      assertColorEqual(
        label.props.foreground,
        expectActive ? activeLabelInk : inactiveLabelInk,
        "button '\(title)' label",
        file: file,
        line: line
      )
      let expectedFill = expectActive ? activeBlueFill : inactiveFill
      let oppositeFill = expectActive ? inactiveFill : activeBlueFill
      XCTAssertTrue(
        containsColor(expectedFill, in: fills),
        "button '\(title)' expected \(expectActive ? "active" : "inactive") fill \(expectedFill), actual fills=\(fills)",
        file: file,
        line: line
      )
      XCTAssertFalse(
        containsColor(oppositeFill, in: fills),
        "button '\(title)' unexpectedly contained opposite fill \(oppositeFill), actual fills=\(fills)",
        file: file,
        line: line
      )
    }

    let backend = DesktopHostBackend(desktopWindowActive: false, colorScheme: .light)
    let renderer = Renderer(
      backend: backend,
      root: AnyView(
        HStack(spacing: 12) {
          Button("OverrideKey") {}
            .buttonStyle(.borderedProminent)
            .environment(\.controlActiveState, .key)
          Button("OverrideActive") {}
            .buttonStyle(.borderedProminent)
            .environment(\.controlActiveState, .active)
          Button("SiblingHost") {}
            .buttonStyle(.borderedProminent)
        }
      ),
      size: Size(width: 480, height: 100)
    )
    renderer.mount()
    defer { renderer.unmount() }

    assertButtonVisual(title: "OverrideKey", in: renderer.tree!, expectActive: true)
    assertButtonVisual(title: "OverrideActive", in: renderer.tree!, expectActive: true)
    assertButtonVisual(title: "SiblingHost", in: renderer.tree!, expectActive: false)

    backend.environment.desktopWindowActive = true
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    assertButtonVisual(title: "OverrideKey", in: renderer.tree!, expectActive: true)
    assertButtonVisual(title: "OverrideActive", in: renderer.tree!, expectActive: true)
    assertButtonVisual(title: "SiblingHost", in: renderer.tree!, expectActive: true)

    let activeHostBackend = DesktopHostBackend(desktopWindowActive: true, colorScheme: .light)
    let forcedInactiveRenderer = Renderer(
      backend: activeHostBackend,
      root: AnyView(
        HStack(spacing: 12) {
          Button("ForcedInactive") {}
            .buttonStyle(.borderedProminent)
            .environment(\.controlActiveState, .inactive)
          Button("ActiveSibling") {}
            .buttonStyle(.borderedProminent)
        }
      ),
      size: Size(width: 360, height: 100)
    )
    forcedInactiveRenderer.mount()
    defer { forcedInactiveRenderer.unmount() }

    assertButtonVisual(title: "ForcedInactive", in: forcedInactiveRenderer.tree!, expectActive: false)
    assertButtonVisual(title: "ActiveSibling", in: forcedInactiveRenderer.tree!, expectActive: true)
  }

  @MainActor
  func testSidebarListSelectionAndSplitSurfaceFollowControlActiveStateAndHostChanges() async {
    let activeSelectionFill = Color(hex: 0xD8D6D8)
    let inactiveSelectionFill = Color(hex: 0xE8E7E8)
    let activeSidebarInk = Color(red: 0, green: 0, blue: 0, opacity: 1.0)
    let inactiveSidebarInk = Color(red: 0, green: 0, blue: 0, opacity: 0.42)

    func makeSidebarList() -> some View {
      List(selection: Binding<String?>.constant("README.md")) {
        ForEach(["README.md", "Package.swift"], id: \.self) { item in
          Text(verbatim: item).tag(item)
        }
      }
      .listStyle(.sidebar)
      .frame(width: 180, height: 120)
    }

    func assertSidebarListVisual(
      id: String,
      in tree: Element,
      expectActive: Bool,
      file: StaticString = #filePath,
      line: UInt = #line
    ) {
      guard let listRoot = branch(id: id, in: tree),
        let selectedRowText = findNode(in: listRoot, text: "README.md")
      else {
        return XCTFail("Missing sidebar list branch '\(id)'", file: file, line: line)
      }
      let fills = nonClearBackgroundColors(in: listRoot)
      let expectedFill = expectActive ? activeSelectionFill : inactiveSelectionFill
      let oppositeFill = expectActive ? inactiveSelectionFill : activeSelectionFill
      XCTAssertTrue(
        containsColor(expectedFill, in: fills),
        "sidebar list '\(id)' expected \(expectActive ? "active" : "inactive") selection fill \(expectedFill), actual fills=\(fills)",
        file: file,
        line: line
      )
      XCTAssertFalse(
        containsColor(oppositeFill, in: fills),
        "sidebar list '\(id)' unexpectedly contained opposite selection fill \(oppositeFill), actual fills=\(fills)",
        file: file,
        line: line
      )
      assertColorEqual(
        selectedRowText.props.foreground,
        expectActive ? activeSidebarInk : inactiveSidebarInk,
        "sidebar list '\(id)' selected row ink",
        file: file,
        line: line
      )
    }

    let hostBackend = DesktopHostBackend(desktopWindowActive: false, colorScheme: .light)
    let renderer = Renderer(
      backend: hostBackend,
      root: AnyView(
        HStack(spacing: 8) {
          makeSidebarList()
            .id("override-key")
            .environment(\.controlActiveState, .key)
          makeSidebarList()
            .id("override-active")
            .environment(\.controlActiveState, .active)
          makeSidebarList()
            .id("sibling-host")
        }
      ),
      size: Size(width: 600, height: 160)
    )
    renderer.mount()
    defer { renderer.unmount() }

    assertSidebarListVisual(id: "override-key", in: renderer.tree!, expectActive: true)
    assertSidebarListVisual(id: "override-active", in: renderer.tree!, expectActive: true)
    assertSidebarListVisual(id: "sibling-host", in: renderer.tree!, expectActive: false)

    hostBackend.environment.desktopWindowActive = true
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    assertSidebarListVisual(id: "override-key", in: renderer.tree!, expectActive: true)
    assertSidebarListVisual(id: "override-active", in: renderer.tree!, expectActive: true)
    assertSidebarListVisual(id: "sibling-host", in: renderer.tree!, expectActive: true)

    hostBackend.environment.desktopWindowActive = false
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    assertSidebarListVisual(id: "override-key", in: renderer.tree!, expectActive: true)
    assertSidebarListVisual(id: "sibling-host", in: renderer.tree!, expectActive: false)

    // Active host with explicit .inactive override dims the overridden list only.
    let activeHostBackend = DesktopHostBackend(desktopWindowActive: true, colorScheme: .light)
    let forcedRenderer = Renderer(
      backend: activeHostBackend,
      root: AnyView(
        HStack(spacing: 8) {
          makeSidebarList()
            .id("forced-inactive")
            .environment(\.controlActiveState, .inactive)
          makeSidebarList()
            .id("active-sibling")
        }
      ),
      size: Size(width: 420, height: 160)
    )
    forcedRenderer.mount()
    defer { forcedRenderer.unmount() }
    assertSidebarListVisual(id: "forced-inactive", in: forcedRenderer.tree!, expectActive: false)
    assertSidebarListVisual(id: "active-sibling", in: forcedRenderer.tree!, expectActive: true)

    // NavigationSplitView sidebar surface also tracks host activation and \.controlActiveState.
    let desktopEnv = desktopLightEnvironment(active: true)
    let activeSurface = Color(DesktopSplitViewPalette.activeSidebarBackground.resolve(in: desktopEnv))
    let inactiveSurface = Color(DesktopSplitViewPalette.inactiveSidebarBackground.resolve(in: desktopEnv))
    let splitBackend = DesktopHostBackend(desktopWindowActive: false, colorScheme: .light)
    let split = NavigationSplitView { Text("Sidebar") } detail: { Text("Detail") }

    let splitRenderer = Renderer(backend: splitBackend, root: AnyView(split), size: Size(width: 640, height: 320))
    splitRenderer.mount()
    defer { splitRenderer.unmount() }
    let inactiveSplitBgs = nonClearBackgroundColors(in: splitRenderer.tree!)
    XCTAssertTrue(containsColor(inactiveSurface, in: inactiveSplitBgs), "actual=\(inactiveSplitBgs)")
    XCTAssertFalse(containsColor(activeSurface, in: inactiveSplitBgs), "actual=\(inactiveSplitBgs)")

    splitBackend.environment.desktopWindowActive = true
    splitRenderer.setNeedsRender()
    splitRenderer.renderIfNeeded()
    let activeSplitBgs = nonClearBackgroundColors(in: splitRenderer.tree!)
    XCTAssertTrue(containsColor(activeSurface, in: activeSplitBgs), "actual=\(activeSplitBgs)")
    XCTAssertFalse(containsColor(inactiveSurface, in: activeSplitBgs), "actual=\(activeSplitBgs)")

    let overriddenSplitRenderer = Renderer(
      backend: DesktopHostBackend(desktopWindowActive: false, colorScheme: .light),
      root: AnyView(split.environment(\.controlActiveState, .key)),
      size: Size(width: 640, height: 320)
    )
    overriddenSplitRenderer.mount()
    defer { overriddenSplitRenderer.unmount() }
    let overriddenSplitBgs = nonClearBackgroundColors(in: overriddenSplitRenderer.tree!)
    XCTAssertTrue(containsColor(activeSurface, in: overriddenSplitBgs), "actual=\(overriddenSplitBgs)")
    XCTAssertFalse(containsColor(inactiveSurface, in: overriddenSplitBgs), "actual=\(overriddenSplitBgs)")
  }

  @MainActor
  func testSegmentedPickerSelectionStyleFollowsControlActiveStateAndHostChanges() async {
    let desktopEnv = desktopLightEnvironment(active: true)
    let activeSegmentFill = Color(desktopEnv.desktopSelectionTint.resolve(in: desktopEnv))
    let inactiveSegmentFill = Color.black.opacity(0.123)
    let activeSegmentInk = Color.white
    let inactiveSegmentInk = Color(Color.primary.resolve(in: desktopEnv))

    func makeSegmentedPicker() -> some View {
      Picker("View", selection: Binding<String>.constant("Icon")) {
        Text(verbatim: "Icon").tag("Icon")
        Text(verbatim: "List").tag("List")
      }
      .pickerStyle(.segmented)
      .labelsHidden()
    }

    func assertPickerVisual(
      id: String,
      in tree: Element,
      expectActive: Bool,
      file: StaticString = #filePath,
      line: UInt = #line
    ) {
      guard let pickerRoot = branch(id: id, in: tree),
        let selectedLabel = findNode(in: pickerRoot, text: "Icon")
      else {
        return XCTFail("Missing picker branch '\(id)'", file: file, line: line)
      }
      let fills = nonClearBackgroundColors(in: pickerRoot)
      let expectedFill = expectActive ? activeSegmentFill : inactiveSegmentFill
      let oppositeFill = expectActive ? inactiveSegmentFill : activeSegmentFill
      XCTAssertTrue(
        containsColor(expectedFill, in: fills),
        "segmented picker '\(id)' expected \(expectActive ? "active" : "inactive") fill \(expectedFill), actual fills=\(fills)",
        file: file,
        line: line
      )
      XCTAssertFalse(
        containsColor(oppositeFill, in: fills),
        "segmented picker '\(id)' unexpectedly contained opposite fill \(oppositeFill), actual fills=\(fills)",
        file: file,
        line: line
      )
      assertColorEqual(
        selectedLabel.props.foreground,
        expectActive ? activeSegmentInk : inactiveSegmentInk,
        "segmented picker '\(id)' selected label ink",
        file: file,
        line: line
      )
    }

    let backend = DesktopHostBackend(desktopWindowActive: false, colorScheme: .light)
    let renderer = Renderer(
      backend: backend,
      root: AnyView(
        HStack(spacing: 16) {
          makeSegmentedPicker()
            .id("picker-override")
            .environment(\.controlActiveState, .key)
          makeSegmentedPicker()
            .id("picker-host")
        }
      ),
      size: Size(width: 480, height: 100)
    )
    renderer.mount()
    defer { renderer.unmount() }

    assertPickerVisual(id: "picker-override", in: renderer.tree!, expectActive: true)
    assertPickerVisual(id: "picker-host", in: renderer.tree!, expectActive: false)

    backend.environment.desktopWindowActive = true
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    assertPickerVisual(id: "picker-override", in: renderer.tree!, expectActive: true)
    assertPickerVisual(id: "picker-host", in: renderer.tree!, expectActive: true)

    let activeBackend = DesktopHostBackend(desktopWindowActive: true, colorScheme: .light)
    let forcedInactiveRenderer = Renderer(
      backend: activeBackend,
      root: AnyView(
        HStack(spacing: 16) {
          makeSegmentedPicker()
            .id("picker-forced-inactive")
            .environment(\.controlActiveState, .inactive)
          makeSegmentedPicker()
            .id("picker-active-sibling")
        }
      ),
      size: Size(width: 480, height: 100)
    )
    forcedInactiveRenderer.mount()
    defer { forcedInactiveRenderer.unmount() }
    assertPickerVisual(id: "picker-forced-inactive", in: forcedInactiveRenderer.tree!, expectActive: false)
    assertPickerVisual(id: "picker-active-sibling", in: forcedInactiveRenderer.tree!, expectActive: true)
  }

  @MainActor
  func testNativeRendererOnEnvironmentChangedUpdatesControlStylingThroughFocusCycle() async {
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    backend.environment.colorScheme = .light
    backend.environment.desktopWindowActive = false

    let desktopEnv = desktopLightEnvironment(active: true)
    let activeBlueFill = Color(hex: 0x007AFF)
    let activeLabelInk = Color.white
    let inactiveFill = Color(
      DesktopButtonMetrics.background(enabled: true, pressed: false).resolve(in: desktopEnv)
    )
    let inactiveLabelInk = Color(Color.primary.resolve(in: desktopEnv))

    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        VStack(spacing: 8) {
          ActivityReadoutView(prefix: "cycle")
          Button("Confirm") {}
            .buttonStyle(.borderedProminent)
        }
      )
    )
    XCTAssertNotNil(
      backend.onEnvironmentChanged,
      "NativeRenderer.init must wire backend.onEnvironmentChanged automatically"
    )
    renderer.resize(to: Size(width: 360, height: 140))
    renderer.mount()

    func liveTexts() -> [String] {
      backend.liveNodes.values.filter { $0.kind == .text }.map(\.props.text)
    }

    func labelForeground(named title: String) -> Color? {
      backend.liveNodes.values.first { $0.kind == .text && $0.props.text == title }?.props.foreground
    }

    func liveBackgroundColors() -> [Color] {
      backend.liveNodes.values.compactMap { entry -> Color? in
        guard let bg = entry.props.background, bg.opacity > 0.001 else { return nil }
        return bg
      }
    }

    // Phase 1: initial inactive window state.
    assertContainsText("cycle:inactive:false:true", in: liveTexts())
    assertColorEqual(labelForeground(named: "Confirm"), inactiveLabelInk, "initial inactive label")
    XCTAssertTrue(containsColor(inactiveFill, in: liveBackgroundColors()))
    XCTAssertFalse(containsColor(activeBlueFill, in: liveBackgroundColors()))

    // Phase 2: window activates -> backend notifies onEnvironmentChanged (no manual setNeedsRender).
    backend.environment.desktopWindowActive = true
    backend.onEnvironmentChanged?()
    renderer.renderIfNeeded()

    assertContainsText("cycle:key:true:false", in: liveTexts())
    assertColorEqual(labelForeground(named: "Confirm"), activeLabelInk, "active label")
    XCTAssertTrue(containsColor(activeBlueFill, in: liveBackgroundColors()))
    XCTAssertFalse(containsColor(inactiveFill, in: liveBackgroundColors()))

    // Phase 3: window deactivates -> backend notifies onEnvironmentChanged back to inactive styling.
    backend.environment.desktopWindowActive = false
    backend.onEnvironmentChanged?()
    renderer.renderIfNeeded()

    assertContainsText("cycle:inactive:false:true", in: liveTexts())
    assertColorEqual(labelForeground(named: "Confirm"), inactiveLabelInk, "returned inactive label")
    XCTAssertTrue(containsColor(inactiveFill, in: liveBackgroundColors()))
    XCTAssertFalse(containsColor(activeBlueFill, in: liveBackgroundColors()))

    renderer.unmount()
    XCTAssertNil(
      backend.onEnvironmentChanged,
      "NativeRenderer.unmount must clear backend.onEnvironmentChanged"
    )
  }
}
