import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

final class MobileModifiersAndKeyboardTests: XCTestCase {
  override func setUp() {
    super.setUp()
    StateRegistry.shared.reset()
  }

  @MainActor
  override func tearDown() async throws {
    CrossSoftKeyboard.shared.reset()
    try await super.tearDown()
  }

  private func allTextStrings(in root: Element) -> [String] {
    allNodes(root).compactMap {
      switch $0.kind {
      case .text, .button:
        let value = $0.props.renderedText ?? $0.props.text
        return value.isEmpty ? nil : value
      default:
        return nil
      }
    }
  }

  private func findSemantic(_ kind: String, in root: Element) -> Element? {
    allNodes(root).first { $0.props.semanticControl?.kind == kind }
  }

  // MARK: - 1. .scrollDismissesKeyboard(_:)

  @MainActor
  func testScrollDismissesKeyboardModesPropagateToEnvironmentAndScrollElement() async throws {
    struct ModeProbe: View {
      @Environment(\.scrollDismissesKeyboardMode) var mode
      var body: some View {
        ScrollView {
          Text(verbatim: "mode:\(mode.wireName)")
        }
      }
    }

    let cases: [(ScrollDismissesKeyboardMode, String, String?)] = [
      (.automatic, "automatic", nil),
      (.immediately, "immediately", "immediately"),
      (.interactively, "interactively", "interactively"),
      (.never, "never", "never"),
    ]

    for (mode, expectedEnv, expectedProp) in cases {
      StateRegistry.shared.reset()
      let renderer = Renderer(
        backend: FakeBackend(),
        root: AnyView(ModeProbe().scrollDismissesKeyboard(mode)),
        size: Size(width: 390, height: 844)
      )
      renderer.mount()
      let tree = try XCTUnwrap(renderer.tree)
      XCTAssertTrue(allTextStrings(in: tree).contains("mode:\(expectedEnv)"))
      let scrollNode = try XCTUnwrap(allNodes(tree).first { $0.kind == .scroll })
      XCTAssertEqual(scrollNode.props.scrollDismissesKeyboard, expectedProp)
    }
  }

  // MARK: - 2. Soft Keyboard / IME Closed Loop

  @MainActor
  func testFocusStateFalseAndProgrammaticDismissTriggerHostKeyboardHide() async throws {
    struct KeyboardEditor: View {
      @State var text = ""
      @FocusState var isFocused: Bool
      var body: some View {
        VStack {
          TextField("Input", text: $text)
            .focused($isFocused)
          Button("Focus") { isFocused = true }
          Button("Blur") { isFocused = false }
        }
      }
    }

    var dismissCalls = 0
    CrossSoftKeyboard.shared.registerDismissHandler {
      dismissCalls += 1
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(KeyboardEditor()),
      size: Size(width: 390, height: 844)
    )
    renderer.mount()
    defer { renderer.unmount() }

    func button(labeled title: String) throws -> Element {
      let tree = try XCTUnwrap(renderer.tree)
      return try XCTUnwrap(
        allNodes(tree).first { el in
          el.action != nil && (el.props.text == title || allTextStrings(in: el).contains(title))
        }
      )
    }

    func editor() throws -> Element {
      let tree = try XCTUnwrap(renderer.tree)
      return try XCTUnwrap(allNodes(tree).first { $0.kind == .textField })
    }

    // Setting @FocusState = true focuses the field without dismissing.
    renderer.performTap(try button(labeled: "Focus").id)
    renderer.renderIfNeeded()
    XCTAssertEqual(try editor().boundFocus, true)
    XCTAssertEqual(dismissCalls, 0)

    // Setting @FocusState = false clears boundFocus and invokes the host IME dismiss callback.
    renderer.performTap(try button(labeled: "Blur").id)
    renderer.renderIfNeeded()
    XCTAssertEqual(try editor().boundFocus, false)
    XCTAssertEqual(dismissCalls, 1)

    // Re-focus via host focus event, then call CrossSoftKeyboard.shared.dismiss()
    // (the path used by UIResponder.resignFirstResponder).
    let editorID = try editor().id
    renderer.interact(editorID, .focus(true))
    renderer.renderIfNeeded()
    XCTAssertEqual(try editor().boundFocus, true)

    CrossSoftKeyboard.shared.dismiss()
    renderer.renderIfNeeded()
    XCTAssertEqual(try editor().boundFocus, false)
    XCTAssertGreaterThanOrEqual(dismissCalls, 2)
  }

  @MainActor
  func testKeyboardHeightTransitionsDispatchWillShowAndWillHideNotifications() async throws {
    var receivedEvents: [(String, CGRect, CGRect)] = []
    let names = [
      CrossSoftKeyboard.willShowNotification,
      CrossSoftKeyboard.didShowNotification,
      CrossSoftKeyboard.willHideNotification,
      CrossSoftKeyboard.didHideNotification,
      CrossSoftKeyboard.willChangeFrameNotification,
      CrossSoftKeyboard.didChangeFrameNotification,
    ]
    let tokens = names.map { name in
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
        let begin = (note.userInfo?[CrossSoftKeyboard.frameBeginUserInfoKey] as? CGRect) ?? .zero
        let end = (note.userInfo?[CrossSoftKeyboard.frameEndUserInfoKey] as? CGRect) ?? .zero
        receivedEvents.append((name.rawValue, begin, end))
      }
    }
    defer {
      for token in tokens {
        NotificationCenter.default.removeObserver(token)
      }
    }

    // Show keyboard with height 312pt in a 390x844 viewport.
    CrossSoftKeyboard.shared.updateKeyboardHeight(312, viewportWidth: 390, viewportHeight: 844)
    XCTAssertTrue(CrossSoftKeyboard.shared.isVisible)
    XCTAssertEqual(CrossSoftKeyboard.shared.currentFrame, CGRect(x: 0, y: 532, width: 390, height: 312))
    XCTAssertTrue(receivedEvents.contains { $0.0 == "UIKeyboardWillShowNotification" && $0.2.height == 312 })
    XCTAssertTrue(receivedEvents.contains { $0.0 == "UIKeyboardDidShowNotification" && $0.2.minY == 532 })

    // Duplicate height is ignored without posting extra notifications.
    let countAfterShow = receivedEvents.count
    CrossSoftKeyboard.shared.updateKeyboardHeight(312, viewportWidth: 390, viewportHeight: 844)
    XCTAssertEqual(receivedEvents.count, countAfterShow)

    // Hide keyboard (height 0).
    receivedEvents.removeAll()
    CrossSoftKeyboard.shared.updateKeyboardHeight(0, viewportWidth: 390, viewportHeight: 844)
    XCTAssertFalse(CrossSoftKeyboard.shared.isVisible)
    XCTAssertEqual(CrossSoftKeyboard.shared.currentFrame, CGRect(x: 0, y: 844, width: 390, height: 0))
    XCTAssertTrue(
      receivedEvents.contains {
        $0.0 == "UIKeyboardWillHideNotification" && $0.1.height == 312 && $0.2.height == 0
      }
    )
    XCTAssertTrue(receivedEvents.contains { $0.0 == "UIKeyboardDidHideNotification" && $0.2.height == 0 })
  }

  // MARK: - 3. P0 Structural Toolbar & ButtonRole APIs

  @MainActor
  func testToolbarVisibilityHidesTabBarAndNavigationBar() async throws {
    struct HiddenBarsHost: View {
      @State var hideTabBar = true
      @State var hideNavBar = false
      var body: some View {
        TabView {
          NavigationStack {
            Text("Detail Content")
              .navigationTitle("Settings")
              .toolbar(hideTabBar ? .hidden : .visible, for: .tabBar)
              .toolbarVisibility(hideNavBar ? .hidden : .automatic, for: .navigationBar)
          }
          .tabItem { Label("Home", systemImage: "house") }
          .tag(0)

          Text("Second")
            .tabItem { Label("History", systemImage: "clock") }
            .tag(1)
        }
      }
    }

    final class ConfigurableBackend: RenderBackend {
      var tapHandler: ((NodeID) -> Void)?
      var environment: EnvironmentValues
      init(appearance: CrossSwiftUIAppearance? = nil) {
        var env = EnvironmentValues()
        if let appearance {
          env.configureAppearance(appearance)
        }
        self.environment = env
      }
      func perform(_ commands: [RenderCommand]) {}
    }

    // Verify both default (desktop) and explicit iOS27 (mobile) TabView honor .toolbar(.hidden, for: .tabBar).
    for appearance in [nil, CrossSwiftUIAppearance.iOS27] {
      StateRegistry.shared.reset()
      let backend = ConfigurableBackend(appearance: appearance)
      let renderer = Renderer(
        backend: backend,
        root: AnyView(HiddenBarsHost()),
        size: Size(width: 390, height: 844)
      )
      renderer.mount()
      let tree = try XCTUnwrap(renderer.tree)
      XCTAssertNil(findSemantic("tabBar", in: tree))
      XCTAssertNotNil(findSemantic("navBar", in: tree))
    }

    // Multi-bar variadic overload hides both navBar and bottomBar.
    let multiHidden = NavigationStack {
      Text("Bare")
        .navigationTitle("Hidden")
        .toolbar {
          ToolbarItem(placement: .bottomBar) { Button("Bottom") {} }
        }
        .toolbar(.hidden, for: .navigationBar, .bottomBar)
    }
    let multiRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(multiHidden),
      size: Size(width: 390, height: 844)
    )
    multiRenderer.mount()
    let multiTree = try XCTUnwrap(multiRenderer.tree)
    XCTAssertNil(findSemantic("navBar", in: multiTree))
    XCTAssertNil(findSemantic("bottomBar", in: multiTree))
  }

  @MainActor
  func testToolbarTitleDisplayModeInlineLargeCompilesAndRendersLargeTitle() async throws {
    let view = NavigationStack {
      Text("Body")
        .navigationTitle("Translate")
        .toolbarTitleDisplayMode(.inlineLarge)
    }
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(view),
      size: Size(width: 390, height: 844)
    )
    renderer.mount()
    let tree = try XCTUnwrap(renderer.tree)
    let navBar = try XCTUnwrap(findSemantic("navBar", in: tree))
    XCTAssertEqual(navBar.props.semanticControl?.title, "Translate")
    XCTAssertEqual(navBar.props.semanticControl?.styleName, "large")
  }

  @MainActor
  func testButtonRoleCloseAndConfirmInitializersAndShortcuts() async throws {
    var closed = false
    var confirmed = false
    let view = HStack {
      Button(role: .close) { closed = true }
      Button(role: .confirm) { confirmed = true }
      Button("Dismiss", role: .close) { closed = true }
      Button("Save", role: .confirm) { confirmed = true }
    }
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(view),
      size: Size(width: 390, height: 100)
    )
    renderer.mount()
    let tree = try XCTUnwrap(renderer.tree)
    let actionNodes = allNodes(tree).filter { $0.action != nil }
    XCTAssertEqual(actionNodes.count, 4)
    XCTAssertEqual(actionNodes[0].props.keyboardShortcut, .cancelAction)
    XCTAssertEqual(actionNodes[1].props.keyboardShortcut, .defaultAction)

    renderer.performTap(actionNodes[0].id)
    renderer.performTap(actionNodes[1].id)
    XCTAssertTrue(closed)
    XCTAssertTrue(confirmed)
  }

  // MARK: - 4. P1 Style, ToolbarSpacer, sharedBackgroundVisibility, List & TabBar APIs

  @MainActor
  func testConcentricRectangleScrollEdgeEffectToolbarSpacerAndTabBarMinimizeBehavior() async throws {
    let rect = ConcentricRectangle(
      corners: .concentric(minimum: .fixed(20)),
      isUniform: true
    )
    XCTAssertEqual(rect.cornerRadius, 20)
    XCTAssertEqual(rect.inset(by: 4).cornerRadius, 16)
    XCTAssertFalse(rect.path(in: CGRect(x: 0, y: 0, width: 200, height: 100)).commands.isEmpty)

    let defaultConcentric = ConcentricRectangle()
    XCTAssertGreaterThan(defaultConcentric.cornerRadius, 0)

    struct InnerEnvProbe: View {
      @Environment(\.tabBarMinimizeBehavior) var minimizeBehavior
      @Environment(\.scrollEdgeEffectConfiguration) var edgeEffect
      @Environment(\.defaultMinListHeaderHeight) var minHeaderHeight
      var body: some View {
        VStack {
          Text(verbatim: "min:\(minimizeBehavior == .onScrollDown)")
          Text(verbatim: "edge:\(edgeEffect.styles[.top] == .soft)")
          Text(verbatim: "hdr:\(Int(minHeaderHeight ?? -1))")
        }
      }
    }

    struct StyleProbe: View {
      var body: some View {
        NavigationStack {
          List {
            Section {
              InnerEnvProbe()
            } header: {
              Text("Section Title")
            }
          }
          .clipShape(
            ConcentricRectangle(
              corners: .concentric(minimum: .fixed(18)),
              isUniform: true
            )
          )
          .scrollEdgeEffectStyle(.soft, for: .all)
          .tabBarMinimizeBehavior(.onScrollDown)
          .environment(\.defaultMinListHeaderHeight, 28)
          .toolbar {
            ToolbarItem(placement: .primaryAction) {
              Button("Filter") {}
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarSpacer(.fixed, placement: .primaryAction)

            ToolbarItem(placement: .primaryAction) {
              Button("Settings") {}
            }
          }
        }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(StyleProbe()),
      size: Size(width: 390, height: 844)
    )
    renderer.mount()
    let tree = try XCTUnwrap(renderer.tree)
    let texts = allTextStrings(in: tree)
    XCTAssertTrue(texts.contains("min:true"))
    XCTAssertTrue(texts.contains("edge:true"))
    XCTAssertTrue(texts.contains("hdr:28"))

    // Verify the Section header respects defaultMinListHeaderHeight >= 28.
    let headerText = try XCTUnwrap(
      allNodes(tree).first { $0.kind == .text && ($0.props.renderedText ?? $0.props.text) == "Section Title" }
    )
    let headerWrapper = try XCTUnwrap(
      allNodes(tree).first { el in
        el.props.minHeight == 28 && allNodes(el).contains(where: { $0.id == headerText.id })
      }
    )
    XCTAssertGreaterThanOrEqual(headerWrapper.frame.height, 28 - 0.5)

    // Verify ToolbarItem + ToolbarSpacer extracted into trailing navigation bar slot.
    let trailing = try XCTUnwrap(findSemantic("navBarTrailing", in: tree))
    XCTAssertTrue(allTextStrings(in: trailing).contains("Filter"))
    XCTAssertTrue(allTextStrings(in: trailing).contains("Settings"))
  }
}
