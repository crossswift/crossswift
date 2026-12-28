import Foundation
import Observation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

@Observable
private final class WindowAppearance {
  var scheme: ColorScheme?
}

private final class DesktopFakeBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var environment: EnvironmentValues

  init() {
    var env = EnvironmentValues()
    env.configureDesktopControls()
    self.environment = env
  }

  func perform(_ commands: [RenderCommand]) {}
}

final class IOS27ModifiersAndPresentationsTests: XCTestCase {
  override func setUp() {
    super.setUp()
    StateRegistry.shared.reset()
  }

  @MainActor
  func testMobileSheetBackgroundHonorsOverridesAndFullScreen() async throws {
    func surface(
      _ color: Color? = nil, scheme: ColorScheme = .light,
      fullScreen: Bool = false, mobile: Bool = true
    ) throws -> Color {
      var panel = Element(kind: .frame)
      panel.props.presentationBackground = color
      let sheet = buildConfiguredSheetElement(
        innerPanel: panel, path: ViewPath(), scheme: scheme, isFullScreen: fullScreen,
        mobileChrome: mobile, onDismiss: {}
      )
      return try XCTUnwrap(sheet.element.props.background)
    }

    for scheme in [ColorScheme.light, .dark] {
      let alpha = try surface(scheme: scheme).opacity
      XCTAssertGreaterThan(alpha, 0)
      XCTAssertLessThan(alpha, 1)
    }
    XCTAssertEqual(try surface(.black).opacity, 1)
    XCTAssertEqual(try surface(.clear).opacity, 0)
    XCTAssertEqual(try surface(.blue.opacity(0.4)).opacity, 0.4, accuracy: 0.001)
    XCTAssertEqual(try surface(fullScreen: true).opacity, 1)
    XCTAssertEqual(try surface(mobile: false).opacity, 1)
  }

  private func allTextStrings(in root: Element) -> [String] {
    allNodes(root).compactMap { $0.kind == .text ? ($0.props.renderedText ?? $0.props.text) : nil }
  }

  private func findSemantic(_ kind: String, in root: Element) -> Element? {
    allNodes(root).first { $0.props.semanticControl?.kind == kind }
  }

  private func findButton(labeled title: String, in root: Element) -> Element? {
    allNodes(root).first { el in
      guard el.action != nil else { return false }
      if el.props.text == title || el.props.accessibilityLabel == title { return true }
      return allTextStrings(in: el).contains(title)
    }
  }

  // MARK: - 1. Dynamic horizontalSizeClass & verticalSizeClass

  @MainActor
  func testDynamicSizeClassesRespondToViewportResizeAndKeepDesktopRegular() async throws {
    struct SizeClassProbe: View {
      @Environment(\.horizontalSizeClass) var hClass
      @Environment(\.verticalSizeClass) var vClass

      var body: some View {
        let h = hClass == .compact ? "C" : (hClass == .regular ? "R" : "N")
        let v = vClass == .compact ? "C" : (vClass == .regular ? "R" : "N")
        Text(verbatim: "SC:\(h)/\(v)")
      }
    }

    // Mobile/dynamic renderer starts in iPhone portrait (390x844) -> compact / regular.
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(SizeClassProbe()),
      size: Size(width: 390, height: 844)
    )
    renderer.mount()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("SC:C/R"))

    // Rotate to standard iPhone landscape (844x390) -> compact / compact.
    renderer.resize(to: Size(width: 844, height: 390))
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("SC:C/C"))

    // Large iPhone Pro Max landscape (932x430) -> regular / compact.
    renderer.resize(to: Size(width: 932, height: 430))
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("SC:R/C"))

    // iPad portrait (768x1024) -> regular / regular.
    renderer.resize(to: Size(width: 768, height: 1024))
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("SC:R/R"))

    // Desktop backend (macOS 27) keeps regular / regular even at compact window width.
    let desktopRenderer = Renderer(
      backend: DesktopFakeBackend(),
      root: AnyView(
        VStack {
          SizeClassProbe()
          SizeClassProbe().environment(\.horizontalSizeClass, .compact)
        }
      ),
      size: Size(width: 390, height: 844)
    )
    desktopRenderer.mount()
    let desktopTexts = allTextStrings(in: try XCTUnwrap(desktopRenderer.tree))
    XCTAssertTrue(desktopTexts.contains("SC:R/R"))
    XCTAssertTrue(desktopTexts.contains("SC:C/R"))
  }

  @MainActor
  func testWindowGroupReevaluatesThemeAndRestoresSystemAppearance() async throws {
    struct Probe: View {
      @Environment(\.colorScheme) var scheme
      var body: some View { Text(verbatim: scheme == .dark ? "Dark" : "Light") }
    }
    let appearance = WindowAppearance()
    let group = WindowGroup { Probe().preferredColorScheme(appearance.scheme) }
    let renderer = Renderer(backend: FakeBackend(), root: group._makeRootView(),
      size: Size(width: 390, height: 844))
    renderer.mount()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("Light"))
    appearance.scheme = .dark
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("Dark"))
    appearance.scheme = nil
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("Light"))
  }

  func testMobileAndDesktopTypeScalesAndChrome() throws {
    let styles: [Font.TextStyle] = [.largeTitle, .title, .title2, .title3, .headline,
      .body, .callout, .subheadline, .footnote, .caption, .caption2]
    XCTAssertEqual(styles.map { $0.metrics(mobile: true).size },
      [34, 28, 22, 20, 17, 17, 16, 15, 13, 12, 11])
    XCTAssertEqual(styles.map { $0.metrics(mobile: false).size },
      [26, 22, 17, 15, 13, 13, 12, 11, 10, 10, 10])
    XCTAssertEqual(Font.body, Font.system(.body))
    XCTAssertEqual(ControlSize.allCases.map { MobileButtonMetrics($0).height }, [20, 24, 34, 44, 52])
    for name in ["slider.horizontal.below.square.and.square.filled",
                 "point.topleft.down.curvedto.point.bottomright.up"] {
      XCTAssertFalse(try XCTUnwrap(lookupBuiltinSFSymbol(name)).paths.isEmpty)
    }
  }

  @MainActor
  func testSwitchResolvesExplicitStyleBeforeInheritedTint() async throws {
    let view = VStack {
      Toggle("Default", isOn: .constant(true))
      Toggle("Blue", isOn: .constant(true)).tint(.blue)
      Toggle("Inherited", isOn: .constant(true)).tint(.orange)
      Toggle("Override", isOn: .constant(true))
        .toggleStyle(SwitchToggleStyle(tint: .red))
        .tint(.orange)
    }
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(view),
      size: Size(width: 390, height: 844))
    renderer.mount()
    let switches = allNodes(try XCTUnwrap(renderer.tree))
      .compactMap { $0.props.semanticControl }
      .filter { $0.kind == "switch" }
    XCTAssertEqual(switches.map { $0.tint }, [nil, .blue, .orange, .red])
  }

  @MainActor
  func testFormSubmitAdvancesFocusAndIgnoresLateBlur() async throws {
    struct Editor: View {
      @FocusState var selected: Int?
      @State var name = ""
      @State var email = ""
      var body: some View {
        Form {
          Section {
            TextField("Project", text: $name)
              .padding(2)
              .focused($selected, equals: 1)
              .submitLabel(.next)
              .onSubmit { selected = 2 }
            TextField("Email", text: $email)
              .focused($selected, equals: 2)
              .onSubmit { selected = nil }
          }
        }
        .submitLabel(.done)
      }
    }
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(Editor()),
      size: Size(width: 390, height: 844))
    renderer.mount()
    func fields() throws -> [Element] {
      renderer.renderIfNeeded()
      return allNodes(try XCTUnwrap(renderer.tree)).filter { $0.kind == .textField }
    }
    let initial = try fields()
    XCTAssertEqual(initial.map(\.props.submitLabel), ["next", "done"])
    XCTAssertTrue(initial.allSatisfy { $0.props.plainTextField })
    XCTAssertFalse(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("Project"))
    let first = try XCTUnwrap(initial.first).id
    let second = try XCTUnwrap(initial.last).id
    renderer.interact(first, .focus(true))
    XCTAssertEqual(try fields().map(\.boundFocus), [true, false])
    renderer.input(id: first, event: 6, value: 13)
    renderer.interact(first, .focus(false))
    XCTAssertEqual(try fields().map(\.boundFocus), [false, true])
    renderer.input(id: second, event: 6, value: 13)
    XCTAssertEqual(try fields().map(\.boundFocus), [false, false])
  }

  @MainActor
  func testHostDismissesVisiblePopoverInsideInactiveSheetModifier() async throws {
    struct Probe: View {
      @State var open = true
      var body: some View {
        Text("Anchor").popover(isPresented: $open) {
          Text("Info").presentationCompactAdaptation(.popover)
        }
        .sheet(isPresented: .constant(false)) { Text("Inactive") }
      }
    }
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(Probe()),
      size: Size(width: 390, height: 844))
    renderer.mount()
    XCTAssertEqual(renderer.tree?.popupPresentations.count, 1)
    renderer.dismissActivePresentation()
    renderer.renderIfNeeded()
    XCTAssertEqual(renderer.tree?.popupPresentations.count, 0)
  }

  @MainActor
  func testSheetFollowsAvailableSpaceAndRestoresDetentAfterRotation() async throws {
    struct Panel: View {
      @State var open = true
      var body: some View {
        Text("Root").sheet(isPresented: $open) {
          Text("Sheet").presentationDetents([.medium, .large])
        }
      }
    }
    let backend = DesktopFakeBackend()
    backend.environment = EnvironmentValues()
    backend.environment.safeAreaInsets = EdgeInsets(top: 54, leading: 0, bottom: 34, trailing: 0)
    let renderer = Renderer(backend: backend, root: AnyView(Panel()),
      size: Size(width: 390, height: 844))
    renderer.mount()
    func panel() throws -> Element {
      renderer.renderIfNeeded()
      return try XCTUnwrap(findSemantic("sheet", in: try XCTUnwrap(renderer.tree)))
    }
    XCTAssertEqual(try panel().frame.height, (844 - 54 - 34) / 2, accuracy: 1)
    backend.environment.safeAreaInsets = EdgeInsets(top: 24, leading: 48, bottom: 20, trailing: 0)
    renderer.resize(to: Size(width: 844, height: 390))
    let landscape = try panel()
    XCTAssertEqual(landscape.props.semanticControl?.styleName, "fullScreenCover")
    XCTAssertEqual(landscape.frame.minX, 48, accuracy: 1)
    XCTAssertEqual(landscape.frame.minY, 24, accuracy: 1)
    XCTAssertEqual(landscape.frame.width, 844 - 48, accuracy: 1)
    XCTAssertEqual(landscape.frame.maxY, 390 - 20, accuracy: 1)
    XCTAssertFalse(landscape.props.semanticControl?.boolValue == true)
    backend.environment.safeAreaInsets = .zero
    renderer.resize(to: Size(width: 390, height: 844))
    XCTAssertEqual(try panel().frame.height, 422, accuracy: 1)
    XCTAssertEqual(try panel().props.semanticControl?.styleName, "sheet")
  }

  // MARK: - 2. UIKeyboardType / keyboardType & textInputAutocapitalization

  @MainActor
  func testKeyboardTypeAndAutocapitalizationPropagateToTextFieldsAndSearch() async throws {
    #if !canImport(UIKit)
    struct InputForm: View {
      @State var email = ""
      @State var pin = ""
      @State var notes = ""
      @State var query = ""

      var body: some View {
        VStack {
          TextField("Email", text: $email)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
          TextField("PIN", text: $pin)
            .keyboardType(.numberPad)
            .textInputAutocapitalization(.characters)
          TextEditor(text: $notes)
            .keyboardType(.URL)
            .textInputAutocapitalization(.words)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find")
        .keyboardType(.webSearch)
        .textInputAutocapitalization(.sentences)
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(InputForm()),
      size: Size(width: 390, height: 700)
    )
    renderer.mount()
    let tree = try XCTUnwrap(renderer.tree)
    let textFields = allNodes(tree).filter { $0.kind == .textField }

    let emailField = try XCTUnwrap(textFields.first { $0.props.placeholder == "Email" })
    XCTAssertEqual(emailField.props.keyboardType, "emailAddress")
    XCTAssertEqual(emailField.props.autocapitalization, "never")

    let pinField = try XCTUnwrap(textFields.first { $0.props.placeholder == "PIN" })
    XCTAssertEqual(pinField.props.keyboardType, "numberPad")
    XCTAssertEqual(pinField.props.autocapitalization, "characters")

    let editorField = try XCTUnwrap(textFields.first { $0.props.multiline })
    XCTAssertEqual(editorField.props.keyboardType, "url")
    XCTAssertEqual(editorField.props.autocapitalization, "words")

    let searchNode = try XCTUnwrap(findSemantic("searchField", in: tree))
    XCTAssertEqual(searchNode.props.keyboardType, "webSearch")
    XCTAssertEqual(searchNode.props.autocapitalization, "sentences")
    #endif
  }

  // MARK: - 3. listSectionSpacing

  @MainActor
  func testListSectionSpacingAdjustsMeasuredSectionGapsInListAndForm() async throws {
    struct SpacedListView: View {
      let spacing: ListSectionSpacing
      var body: some View {
        List {
          Section("First") {
            Text("Row A")
          }
          Section("Second") {
            Text("Row B")
          }
        }
        .listSectionSpacing(spacing)
      }
    }

    func measureSectionGap(_ spacing: ListSectionSpacing) throws -> Double {
      StateRegistry.shared.reset()
      let renderer = Renderer(
        backend: FakeBackend(),
        root: AnyView(SpacedListView(spacing: spacing)),
        size: Size(width: 390, height: 600)
      )
      renderer.mount()
      let sections = allNodes(try XCTUnwrap(renderer.tree)).filter { $0.props.isListSection }
      XCTAssertEqual(sections.count, 2)
      return try XCTUnwrap(sections.last).frame.minY - XCTUnwrap(sections.first).frame.maxY
    }

    let compactGap = try measureSectionGap(.compact)
    let customGap = try measureSectionGap(.custom(32))
    let zeroGap = try measureSectionGap(.custom(0))
    XCTAssertEqual(compactGap, 8, accuracy: 0.5)
    XCTAssertEqual(customGap, 32, accuracy: 0.5)
    XCTAssertEqual(zeroGap, 0, accuracy: 0.5)

    // CGFloat overload on Form also controls inter-section gap.
    StateRegistry.shared.reset()
    let formRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        Form {
          Section("One") { Text("Alpha") }
          Section("Two") { Text("Beta") }
        }
        .listSectionSpacing(28)
      ),
      size: Size(width: 390, height: 600)
    )
    formRenderer.mount()
    let formSections = allNodes(try XCTUnwrap(formRenderer.tree)).filter { $0.props.isListSection }
    XCTAssertEqual(formSections.count, 2)
    XCTAssertEqual(try XCTUnwrap(formSections.last).frame.minY - XCTUnwrap(formSections.first).frame.maxY, 28, accuracy: 0.5)
  }

  // MARK: - 4. PickerStyle.wheel

  @MainActor
  func testWheelPickerEmitsWheelSemanticAndUpdatesSelection() async throws {
    struct WheelHost: View {
      @State var choice = "Banana"
      var body: some View {
        VStack {
          Text(verbatim: "Selected:\(choice)")
          Picker("Fruit", selection: $choice) {
            Text("Apple").tag("Apple")
            Text("Banana").tag("Banana")
            Text("Cherry").tag("Cherry")
            Text("Date").tag("Date")
          }
          .pickerStyle(.wheel)
        }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(WheelHost()),
      size: Size(width: 360, height: 320)
    )
    renderer.mount()
    let tree1 = try XCTUnwrap(renderer.tree)
    let wheel = try XCTUnwrap(findSemantic("wheelPicker", in: tree1))
    XCTAssertEqual(wheel.props.semanticControl?.items, ["Apple", "Banana", "Cherry", "Date"])
    XCTAssertEqual(wheel.props.semanticControl?.intValue, 1)
    XCTAssertEqual(wheel.frame.height, 180, accuracy: 1.0)
    XCTAssertTrue(allTextStrings(in: tree1).contains("Selected:Banana"))

    // Native host wheel selection (Android/Harmony performIntInput) updates Swift binding.
    renderer.performIntInput(wheel.id, value: 3)
    renderer.renderIfNeeded()
    let tree2 = try XCTUnwrap(renderer.tree)
    XCTAssertTrue(allTextStrings(in: tree2).contains("Selected:Date"))
    XCTAssertEqual(findSemantic("wheelPicker", in: tree2)?.props.semanticControl?.intValue, 3)

    // Tapping a visible row in the composed wheel drum also updates selection.
    let cherryBtn = try XCTUnwrap(findButton(labeled: "Cherry", in: tree2))
    renderer.performTap(cherryBtn.id)
    renderer.renderIfNeeded()
    let tree3 = try XCTUnwrap(renderer.tree)
    XCTAssertTrue(allTextStrings(in: tree3).contains("Selected:Cherry"))
  }

  // MARK: - 5. navigationBarTitleDisplayMode & ToolbarTitleDisplayMode

  func testMobileNavigationBarResolvesPageAndSizeClass() {
    func mode(
      _ preference: NavigationBarItem.TitleDisplayMode = .automatic,
      depth: Int = 0, title: String = "Gallery",
      principal: Bool = false, search: Bool = false, compact: Bool = false
    ) -> String {
      MobileNavigationBar.displayMode(
        preference, depth: depth, title: title, hasPrincipal: principal,
        pinnedSearch: search, compactHeight: compact)
    }
    XCTAssertEqual(mode(), "large")
    XCTAssertEqual(mode(depth: 1), "inline")
    XCTAssertEqual(mode(.large, depth: 2), "large")
    XCTAssertEqual(mode(.inline), "inline")
    XCTAssertEqual(mode(search: true), "inline")
    XCTAssertEqual(mode(.large, compact: true), "inline")
    XCTAssertEqual(mode(.large, principal: true), "inline")
    XCTAssertEqual(mode(title: ""), "inline")
  }

  func testMobileNavigationTitleOnlyTracksPrimaryVerticalScroll() throws {
    let scroll = Element(kind: .scroll, children: [Element(kind: .text)])
    var page = Element(kind: .frame, children: [Element(kind: .layer, children: [scroll])])
    XCTAssertTrue(MobileNavigationBar.attachScroll("Motion", to: &page))
    let title = try XCTUnwrap(findSemantic("scroll", in: page)?.props.semanticControl)
    XCTAssertEqual(title.title, "Motion")
    XCTAssertEqual(title.styleName, "navigationTitle")
    XCTAssertEqual(title.intValue, Int(MobileNavigationBar.titleHeight))
    XCTAssertEqual(title.doubleValue, MobileNavigationBar.inlineHeight)
    var detail = scroll
    XCTAssertTrue(MobileNavigationBar.attachScroll(nil, to: &detail))
    let inline = try XCTUnwrap(detail.props.semanticControl)
    XCTAssertEqual(inline.styleName, "navigationContent")
    XCTAssertEqual(inline.doubleValue, MobileNavigationBar.inlineHeight)
    XCTAssertEqual(inline.intValue, 0)
    XCTAssertTrue(inline.title.isEmpty)
    XCTAssertEqual(page.children[0].children[0].children.count, 1)
    XCTAssertNil(scroll.props.semanticControl)

    var carousel = scroll
    carousel.props.scrollAxes = .horizontal
    var row = Element(kind: .container(.vertical), children: [Element(kind: .text), scroll])
    var nested = Element(kind: .frame, children: [scroll])
    nested.props.semanticControl = SemanticControl(kind: "navStack")
    XCTAssertFalse(MobileNavigationBar.attachScroll("Ignored", to: &carousel))
    XCTAssertFalse(MobileNavigationBar.attachScroll("Ignored", to: &row))
    XCTAssertFalse(MobileNavigationBar.attachScroll("Ignored", to: &nested))
    XCTAssertNil(findSemantic("scroll", in: nested))
  }

  func testPinnedSearchDrawerLeavesTheTitleOnTheList() throws {
    var field = Element(kind: .frame)
    field.props.semanticControl = SemanticControl(kind: "searchField", styleName: "navigationBarDrawer.always")
    let drawer = Element(kind: .padding, children: [field])
    let list = Element(kind: .scroll, children: [Element(kind: .text)])
    var page = Element(kind: .container(.vertical), children: [drawer, list])
    XCTAssertFalse(MobileNavigationBar.attachScroll("Catalog", to: &page))
    XCTAssertTrue(MobileNavigationBar.attachScroll("Catalog", to: &page, pinnedDrawer: true))
    XCTAssertEqual(page.children[1].props.semanticControl?.title, "Catalog")
    XCTAssertEqual(findSemantic("searchField", in: page)?.props.semanticControl, field.props.semanticControl)
    var other = Element(kind: .container(.vertical), children: [Element(kind: .text), list])
    XCTAssertFalse(MobileNavigationBar.attachScroll("Catalog", to: &other, pinnedDrawer: true))
  }

  @MainActor
  func testNavigationBackButtonSharesToolbarHeightAndKeepsLeadingActions() async throws {
    var pops = 0
    var edits = 0
    let slot = _ToolbarSlotsRowView(
      items: [AnyView(Button("Edit") { edits += 1 }.buttonStyle(NavigationBarButtonStyle()))],
      slotKind: "navBarLeading", backAction: { pops += 1 })
    let renderer = Renderer(
      backend: FakeBackend(), root: AnyView(slot), size: Size(width: 200, height: 56))
    renderer.mount()
    let row = try XCTUnwrap(findSemantic("navBarLeading", in: try XCTUnwrap(renderer.tree)))
    let back = try XCTUnwrap(findButton(labeled: "Back", in: row))
    let edit = try XCTUnwrap(findButton(labeled: "Edit", in: row))
    XCTAssertEqual(back.frame.width, 44, accuracy: 0.5)
    XCTAssertEqual(back.frame.height, 44, accuracy: 0.5)
    XCTAssertEqual(edit.frame.height, back.frame.height, accuracy: 0.5)
    XCTAssertGreaterThan(edit.frame.minX, back.frame.maxX)
    renderer.performTap(back.id)
    XCTAssertEqual(pops, 1)
    XCTAssertEqual(edits, 0)
    renderer.performTap(edit.id)
    XCTAssertEqual(edits, 1)
    XCTAssertEqual(pops, 1)
  }

  @MainActor
  func testNavigationBarButtonKeepsItsActionAndTouchTarget() async throws {
    var tapped = false
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(Button("Reset") { tapped = true }.buttonStyle(NavigationBarButtonStyle())),
      size: Size(width: 390, height: 56))
    renderer.mount()
    let button = try XCTUnwrap(findButton(labeled: "Reset", in: try XCTUnwrap(renderer.tree)))
    XCTAssertGreaterThanOrEqual(button.frame.height, 44)
    XCTAssertGreaterThanOrEqual(button.frame.width, 44)
    renderer.performTap(button.id)
    XCTAssertTrue(tapped)
  }

  @MainActor
  func testNavigationBarTitleDisplayModeControlsStyleAndHeight() async throws {
    XCTAssertNotEqual(ToolbarTitleDisplayMode.automatic, ToolbarTitleDisplayMode.inline)
    XCTAssertNotEqual(ToolbarTitleDisplayMode.inline, ToolbarTitleDisplayMode.large)

    func renderNavBar(mode: NavigationBarItem.TitleDisplayMode) throws -> Element {
      StateRegistry.shared.reset()
      let renderer = Renderer(
        backend: FakeBackend(),
        root: AnyView(
          NavigationStack {
            Text("Body")
              .navigationTitle("Settings")
              .navigationBarTitleDisplayMode(mode)
          }
        ),
        size: Size(width: 390, height: 844)
      )
      renderer.mount()
      return try XCTUnwrap(findSemantic("navBar", in: try XCTUnwrap(renderer.tree)))
    }

    let largeBar = try renderNavBar(mode: .large)
    let inlineBar = try renderNavBar(mode: .inline)
    XCTAssertEqual(largeBar.props.semanticControl?.styleName, "large")
    XCTAssertEqual(inlineBar.props.semanticControl?.styleName, "inline")
    XCTAssertGreaterThan(largeBar.frame.height, inlineBar.frame.height + 20)

    // toolbarTitleDisplayMode(.large) wires through the same pipeline.
    StateRegistry.shared.reset()
    let toolbarModeRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        NavigationStack {
          Text("Body")
            .navigationTitle("Explore")
            .toolbarTitleDisplayMode(.large)
        }
      ),
      size: Size(width: 390, height: 844)
    )
    toolbarModeRenderer.mount()
    let bar = try XCTUnwrap(findSemantic("navBar", in: try XCTUnwrap(toolbarModeRenderer.tree)))
    XCTAssertEqual(bar.props.semanticControl?.styleName, "large")
  }

  // MARK: - 6. ToolbarItemPlacement

  @MainActor
  func testToolbarItemPlacementsDistinguishAndRouteToDistinctRegions() async throws {
    XCTAssertNotEqual(ToolbarItemPlacement.topBarLeading, ToolbarItemPlacement.topBarTrailing)
    XCTAssertNotEqual(ToolbarItemPlacement.navigationBarLeading, ToolbarItemPlacement.navigationBarTrailing)
    XCTAssertNotEqual(ToolbarItemPlacement.principal, ToolbarItemPlacement.automatic)
    XCTAssertNotEqual(ToolbarItemPlacement.bottomBar, ToolbarItemPlacement.status)
    XCTAssertNotEqual(ToolbarItemPlacement.primaryAction, ToolbarItemPlacement.secondaryAction)
    XCTAssertNotEqual(ToolbarItemPlacement.keyboard, ToolbarItemPlacement.bottomBar)

    struct ToolbarDemo: View {
      @State var log: String = ""
      var body: some View {
        NavigationStack {
          VStack {
            Text(verbatim: "Log:\(log)")
            TextField("Edit", text: $log)
          }
          .navigationTitle("Editor")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .topBarLeading) {
              Button("Cancel") { log = "cancelled" }
            }
            ToolbarItem(placement: .principal) {
              Text("CustomCenter")
            }
            ToolbarItem(placement: .topBarTrailing) {
              Button("Save") { log = "saved" }.buttonStyle(.bordered)
            }
            ToolbarItem(placement: .bottomBar) {
              Button("Share") { log = "shared" }
            }
            ToolbarItem(placement: .status) {
              Text("3 items")
            }
            ToolbarItem(placement: .keyboard) {
              Button("DoneKB") { log = "kbDone" }
            }
          }
        }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(ToolbarDemo()),
      size: Size(width: 390, height: 844)
    )
    renderer.mount()
    let idle = try XCTUnwrap(renderer.tree)
    XCTAssertNil(findSemantic("keyboardToolbar", in: idle))
    let field = try XCTUnwrap(allNodes(idle).first { $0.kind == .textField })
    renderer.interact(field.id, .focus(true))
    renderer.renderIfNeeded()
    let tree = try XCTUnwrap(renderer.tree)

    let leadingSlot = try XCTUnwrap(findSemantic("navBarLeading", in: tree))
    let principalSlot = try XCTUnwrap(findSemantic("navBarPrincipal", in: tree))
    let trailingSlot = try XCTUnwrap(findSemantic("navBarTrailing", in: tree))
    let bottomBar = try XCTUnwrap(findSemantic("bottomBar", in: tree))
    let kbBar = try XCTUnwrap(findSemantic("keyboardToolbar", in: tree))

    XCTAssertNotNil(findButton(labeled: "Cancel", in: leadingSlot))
    XCTAssertTrue(allTextStrings(in: principalSlot).contains("CustomCenter"))
    XCTAssertNotNil(findButton(labeled: "Save", in: trailingSlot))
    XCTAssertNotNil(findButton(labeled: "Share", in: bottomBar))
    XCTAssertTrue(allTextStrings(in: bottomBar).contains("3 items"))
    XCTAssertNotNil(findButton(labeled: "DoneKB", in: kbBar))

    // Verify real geometric placement: leading < principal < trailing horizontally,
    // and bottomBar sits below the top navBar.
    XCTAssertLessThan(leadingSlot.frame.minX, principalSlot.frame.minX)
    XCTAssertLessThan(principalSlot.frame.minX, trailingSlot.frame.minX)
    let navBar = try XCTUnwrap(findSemantic("navBar", in: tree))
    XCTAssertGreaterThan(bottomBar.frame.minY, navBar.frame.maxY)

    // Verify actions fire live and mutate @State.
    let saveID = try XCTUnwrap(findButton(labeled: "Save", in: tree)).id
    XCTAssertNotNil(findButton(labeled: "Save", in: tree)?.pressedAction)
    // Hosts send press and release before delivering the click.
    for pressed in [true, false] {
      renderer.interact(saveID, .pressed(pressed))
      renderer.renderIfNeeded()
      let current = try XCTUnwrap(renderer.tree)
      XCTAssertEqual(findButton(labeled: "Save", in: current)?.id, saveID)
      XCTAssertNotNil(findSemantic("keyboardToolbar", in: current))
    }
    renderer.performTap(saveID)
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("Log:saved"))

    renderer.performTap(try XCTUnwrap(findButton(labeled: "Share", in: try XCTUnwrap(renderer.tree))).id)
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("Log:shared"))

    renderer.performTap(try XCTUnwrap(findButton(labeled: "DoneKB", in: try XCTUnwrap(renderer.tree))).id)
    renderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(renderer.tree)).contains("Log:kbDone"))
    renderer.interact(field.id, .focus(false))
    renderer.renderIfNeeded()
    XCTAssertNil(findSemantic("keyboardToolbar", in: try XCTUnwrap(renderer.tree)))
  }

  // MARK: - 7. SearchFieldPlacement & searchable

  @MainActor
  func testSearchFieldPlacementsAndIsPresentedBehavior() async throws {
    XCTAssertEqual(
      SearchFieldPlacement.navigationBarDrawer,
      SearchFieldPlacement.navigationBarDrawer(displayMode: .automatic)
    )
    XCTAssertNotEqual(
      SearchFieldPlacement.navigationBarDrawer(displayMode: .always),
      SearchFieldPlacement.navigationBarDrawer(displayMode: .automatic)
    )
    XCTAssertNotEqual(SearchFieldPlacement.toolbar, SearchFieldPlacement.sidebar)

    // 1. Toolbar placement inside NavigationStack mounts searchField inside navBar.
    struct ToolbarSearchView: View {
      @State var query = ""
      var body: some View {
        NavigationStack {
          Text(verbatim: "Q:\(query)")
            .navigationTitle("Inbox")
            .searchable(text: $query, placement: .toolbar, prompt: "Filter")
        }
      }
    }
    let tbRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(ToolbarSearchView()),
      size: Size(width: 420, height: 600)
    )
    tbRenderer.mount()
    let tbTree = try XCTUnwrap(tbRenderer.tree)
    let navBar = try XCTUnwrap(findSemantic("navBar", in: tbTree))
    let tbSearch = try XCTUnwrap(findSemantic("searchField", in: navBar))
    XCTAssertEqual(tbSearch.props.semanticControl?.styleName, "toolbar")
    _ = tbRenderer.input(id: tbSearch.id, event: 7, text: "swift")
    tbRenderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(tbRenderer.tree)).contains("Q:swift"))

    // 2. navigationBarDrawer(.always) stays visible when isPresented == false,
    //    while navigationBarDrawer(.automatic) collapses until isPresented == true.
    struct DrawerSearchView: View {
      let mode: SearchFieldPlacement.NavigationBarDrawerDisplayMode
      @State var query = ""
      @State var searching = false
      var body: some View {
        VStack {
          Button("OpenSearch") { searching = true }
          Text(verbatim: "Active:\(searching)")
        }
        .searchable(
          text: $query,
          isPresented: $searching,
          placement: .navigationBarDrawer(displayMode: mode),
          prompt: "Search items"
        )
      }
    }

    StateRegistry.shared.reset()
    let alwaysRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(DrawerSearchView(mode: .always)),
      size: Size(width: 390, height: 600)
    )
    alwaysRenderer.mount()
    let alwaysSearch = try XCTUnwrap(findSemantic("searchField", in: try XCTUnwrap(alwaysRenderer.tree)))
    XCTAssertEqual(alwaysSearch.props.semanticControl?.styleName, "navigationBarDrawer.always")

    StateRegistry.shared.reset()
    let autoRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(DrawerSearchView(mode: .automatic)),
      size: Size(width: 390, height: 600)
    )
    autoRenderer.mount()
    XCTAssertNil(findSemantic("searchField", in: try XCTUnwrap(autoRenderer.tree)))
    let openBtn = try XCTUnwrap(findButton(labeled: "OpenSearch", in: try XCTUnwrap(autoRenderer.tree)))
    autoRenderer.performTap(openBtn.id)
    autoRenderer.renderIfNeeded()
    let autoSearch = try XCTUnwrap(findSemantic("searchField", in: try XCTUnwrap(autoRenderer.tree)))
    XCTAssertEqual(autoSearch.props.semanticControl?.styleName, "navigationBarDrawer.automatic")
    // Cancel via semantic bool input clears query and sets isPresented = false.
    autoRenderer.performBoolInput(autoSearch.id, value: false)
    autoRenderer.renderIfNeeded()
    XCTAssertTrue(allTextStrings(in: try XCTUnwrap(autoRenderer.tree)).contains("Active:false"))
  }

  // MARK: - 8. MagnifyGesture Callbacks & Multi-Touch Input

  @MainActor
  func testMagnifyGestureMultiTouchPinchAndDirectMagnifyCallbacks() async throws {
    final class Recorder {
      var changedValues: [MagnifyGesture.Value] = []
      var endedValues: [MagnifyGesture.Value] = []
      var gestureStates: [CGFloat] = []
    }

    struct PinchCanvas: View {
      let recorder: Recorder
      @GestureState private var liveScale: CGFloat = 1.0

      var body: some View {
        Rectangle()
          .fill(Color.blue)
          .frame(width: 200, height: 200)
          .gesture(
            MagnifyGesture(minimumScaleDelta: 0.05)
              .updating($liveScale) { value, state, _ in
                state = value.magnification
              }
              .onChanged { value in
                recorder.changedValues.append(value)
                recorder.gestureStates.append(liveScale)
              }
              .onEnded { value in
                recorder.endedValues.append(value)
              }
          )
      }
    }

    let recorder = Recorder()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(PinchCanvas(recorder: recorder)),
      size: Size(width: 200, height: 200)
    )
    renderer.mount()

    // Two-finger pinch: fingers start at (80, 100) and (120, 100) -> distance 40, midpoint (100, 100).
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 80, y: 100), timestamp: 1.0, pointerID: 0))
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 120, y: 100), timestamp: 1.01, pointerID: 1))

    // Tiny movement below minimumScaleDelta (41 / 40 = 1.025, delta = 0.025 < 0.05) -> ignored.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 121, y: 100), timestamp: 1.05, pointerID: 1))
    XCTAssertTrue(recorder.changedValues.isEmpty)

    // Spread to distance 80 (scale = 2.0) -> activates and fires onChanged.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 60, y: 100), timestamp: 1.10, pointerID: 0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 140, y: 100), timestamp: 1.20, pointerID: 1))
    XCTAssertEqual(recorder.changedValues.count, 2)
    let peak = try XCTUnwrap(recorder.changedValues.last)
    XCTAssertEqual(Double(peak.magnification), 2.0, accuracy: 0.01)
    XCTAssertGreaterThan(Double(peak.velocity), 0.0)
    XCTAssertEqual(Double(peak.startAnchor.x), 0.5, accuracy: 0.01)
    XCTAssertEqual(Double(peak.startAnchor.y), 0.5, accuracy: 0.01)
    XCTAssertEqual(Double(peak.startLocation.x), 100.0, accuracy: 0.5)
    XCTAssertEqual(Double(peak.startLocation.y), 100.0, accuracy: 0.5)
    XCTAssertEqual(Double(recorder.gestureStates.last ?? 0), 2.0, accuracy: 0.01)

    // Lifting one finger fires onEnded.
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 140, y: 100), timestamp: 1.25, pointerID: 1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 60, y: 100), timestamp: 1.26, pointerID: 0))
    XCTAssertEqual(recorder.endedValues.count, 1)
    XCTAssertEqual(Double(try XCTUnwrap(recorder.endedValues.first).magnification), 2.0, accuracy: 0.01)

    // Direct native bridge event (Android nativeMagnify / Harmony event 21) also drives callbacks.
    let handledBegan = renderer.performMagnify(
      phase: .began, magnification: 1.0, velocity: 0, center: CGPoint(x: 100, y: 100), timestamp: 2.0)
    let handledChanged = renderer.performMagnify(
      phase: .changed, magnification: 1.5, velocity: 2.5, center: CGPoint(x: 100, y: 100), timestamp: 2.2)
    let handledEnded = renderer.performMagnify(
      phase: .ended, magnification: 1.5, velocity: 0, center: CGPoint(x: 100, y: 100), timestamp: 2.3)
    XCTAssertTrue(handledBegan && handledChanged && handledEnded)
    XCTAssertEqual(recorder.endedValues.count, 2)
    XCTAssertEqual(Double(try XCTUnwrap(recorder.endedValues.last).magnification), 1.5, accuracy: 0.01)

    // A cancelled pinch must not run its completion handler.
    let center = CGPoint(x: 100, y: 100)
    XCTAssertTrue(renderer.performMagnify(phase: .began, magnification: 1, center: center))
    XCTAssertTrue(renderer.performMagnify(phase: .changed, magnification: 1.8, center: center))
    XCTAssertTrue(renderer.performMagnify(phase: .cancelled, magnification: 1.8, center: center))
    XCTAssertEqual(recorder.endedValues.count, 2)
  }

  @MainActor
  func testNativePinchCancelsSingleFingerDragWithoutCommittingIt() async throws {
    var drags = 0
    var commits = 0
    let canvas = Rectangle().frame(width: 200, height: 200)
      .gesture(DragGesture(minimumDistance: 5)
        .onChanged { _ in drags += 1 }
        .onEnded { _ in commits += 1 })
      .simultaneousGesture(MagnifyGesture().onChanged { _ in })
    let renderer = Renderer(
      backend: FakeBackend(), root: AnyView(canvas), size: Size(width: 200, height: 200))
    renderer.mount()
    let point = CGPoint(x: 100, y: 100)
    renderer.input(event: 2, point: point)
    renderer.input(event: 1, point: CGPoint(x: 110, y: 100))
    XCTAssertEqual(drags, 1)
    XCTAssertTrue(renderer.performMagnify(phase: .began, magnification: 1, center: point))
    renderer.performMagnify(phase: .changed, magnification: 1.4, center: point)
    renderer.performMagnify(phase: .ended, magnification: 1.4, center: point)
    renderer.input(event: 3, point: point)
    XCTAssertEqual(commits, 0)

    renderer.input(event: 2, point: point)
    renderer.input(event: 1, point: CGPoint(x: 120, y: 100))
    renderer.input(event: 3, point: point)
    XCTAssertEqual(commits, 1)
  }

  // MARK: - 9. presentationDetents, presentationDragIndicator & presentationCompactAdaptation

  @MainActor
  func testPresentationDetentsBothOverloadsAndDragIndicator() async throws {
    // 1. Two-argument overload with explicit selection binding + drag indicator.
    struct DetentedSheetHost: View {
      @State var presented = true
      @State var detent: PresentationDetent = .height(260)

      var body: some View {
        VStack {
          Text(verbatim: "Detent:\(detent.wireSpec)")
          Button("Expand") { detent = .large }
        }
        .sheet(isPresented: $presented) {
          VStack {
            Text("SheetBody")
          }
          .presentationDetents([.height(260), .medium, .large], selection: $detent)
          .presentationDragIndicator(.visible)
        }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(DetentedSheetHost()),
      size: Size(width: 390, height: 800)
    )
    renderer.mount()
    let tree1 = try XCTUnwrap(renderer.tree)
    let sheet1 = try XCTUnwrap(findSemantic("sheet", in: tree1))
    XCTAssertEqual(sheet1.props.semanticControl?.items, ["height:260.0", "medium", "large"])
    XCTAssertEqual(sheet1.props.semanticControl?.intValue, 0)
    XCTAssertEqual(sheet1.props.semanticControl?.boolValue, true)
    XCTAssertEqual(sheet1.frame.height, 260, accuracy: 1.0)
    XCTAssertTrue(allNodes(sheet1).contains { $0.props.accessibilityIdentifier == "SwiftUI.SheetDragIndicator" })

    func preview(_ offset: Double, ended: Bool = false) throws -> Element {
      renderer.performDoubleInput(sheet1.id, value: offset, ended: ended)
      renderer.renderIfNeeded()
      return try XCTUnwrap(findSemantic("sheet", in: try XCTUnwrap(renderer.tree)))
    }
    let partial = try preview(-60)
    XCTAssertEqual(partial.presentationConfig?.dragOffset, -60)
    XCTAssertEqual(partial.frame.height, 320, accuracy: 1)
    XCTAssertEqual(partial.frame.maxY, sheet1.frame.maxY, accuracy: 1)
    XCTAssertEqual(partial.props.semanticControl?.intValue, 0)
    XCTAssertEqual(try preview(-600).frame.height, 400, accuracy: 1)
    let cancelled = try preview(0, ended: true)
    XCTAssertEqual(cancelled.presentationConfig?.dragOffset, 0)
    XCTAssertEqual(cancelled.frame.height, 260, accuracy: 1)
    _ = try preview(-50)

    // Host detent snap (index 2 -> .large) updates Swift selection binding and resizes sheet!
    renderer.performIntInput(sheet1.id, value: 2)
    renderer.renderIfNeeded()
    let tree2 = try XCTUnwrap(renderer.tree)
    let sheet2 = try XCTUnwrap(findSemantic("sheet", in: tree2))
    XCTAssertTrue(allTextStrings(in: tree2).contains("Detent:large"))
    XCTAssertEqual(sheet2.presentationConfig?.dragOffset, 0)
    XCTAssertEqual(sheet2.props.semanticControl?.intValue, 2)
    XCTAssertEqual(sheet2.frame.height, 800 * 0.92, accuracy: 1.0)

    // Host detent snap (index 1 -> .medium) resizes sheet to 50% of viewport height (400pt).
    renderer.performIntInput(sheet2.id, value: 1)
    renderer.renderIfNeeded()
    let tree3 = try XCTUnwrap(renderer.tree)
    let sheet3 = try XCTUnwrap(findSemantic("sheet", in: tree3))
    XCTAssertTrue(allTextStrings(in: tree3).contains("Detent:medium"))
    XCTAssertEqual(sheet3.frame.height, 400, accuracy: 1.0)

    // A shorter viewport puts medium below the fixed-height detent.
    renderer.resize(to: Size(width: 390, height: 510))
    renderer.renderIfNeeded()
    let resized = try XCTUnwrap(findSemantic("sheet", in: XCTUnwrap(renderer.tree)))
    XCTAssertEqual(resized.props.semanticControl?.items, ["medium", "height:260.0", "large"])
    XCTAssertEqual(resized.props.semanticControl?.intValue, 0)
    XCTAssertEqual(resized.frame.height, 255, accuracy: 1)

    // 2. One-argument overload tracks internal selection and obeys presentationDragIndicator(.hidden).
    StateRegistry.shared.reset()
    struct InternalDetentsHost: View {
      @State var open = true
      var body: some View {
        Text("Base")
          .sheet(isPresented: $open) {
            Text("InternalSheet")
              .presentationDetents([.fraction(0.4), .large])
              .presentationDragIndicator(.hidden)
          }
      }
    }

    let r2 = Renderer(
      backend: FakeBackend(),
      root: AnyView(InternalDetentsHost()),
      size: Size(width: 390, height: 800)
    )
    r2.mount()
    let s1 = try XCTUnwrap(findSemantic("sheet", in: try XCTUnwrap(r2.tree)))
    XCTAssertEqual(s1.props.semanticControl?.boolValue, false)
    XCTAssertFalse(allNodes(s1).contains { $0.props.accessibilityIdentifier == "SwiftUI.SheetDragIndicator" })
    XCTAssertEqual(s1.frame.height, 320, accuracy: 1.0)

    r2.performIntInput(s1.id, value: 1)
    r2.renderIfNeeded()
    let s2 = try XCTUnwrap(findSemantic("sheet", in: try XCTUnwrap(r2.tree)))
    XCTAssertEqual(s2.props.semanticControl?.intValue, 1)
    XCTAssertEqual(s2.frame.height, 800 * 0.92, accuracy: 1.0)
  }

  @MainActor
  func testAccessoryGaugeArcLeavesAnOpeningBelowTheValue() async throws {
    let commands = AccessoryGaugeArc(fraction: 1).path(
      in: CGRect(x: 0, y: 0, width: 50, height: 50)).commands
    XCTAssertGreaterThan(commands.count, 3)
    let end = try XCTUnwrap(commands.dropLast().last)
    XCTAssertLessThan(commands[1], 25)
    XCTAssertGreaterThan(end, 25)
    XCTAssertEqual(commands[1] + end, 50, accuracy: 0.01)
    XCTAssertGreaterThan(commands[2], 25)
    XCTAssertEqual(commands[2], try XCTUnwrap(commands.last), accuracy: 0.01)
  }

  @MainActor
  func testMobilePopoverUsesViewportWithoutOverridingExplicitSizeOrEdge() async throws {
    for width: CGFloat? in [nil, 184] {
      let view = Button("Open") {}
        .frame(width: 64, height: 32)
        .popover(isPresented: .constant(true), arrowEdge: .top) {
          Text("Details")
            .frame(maxWidth: .infinity)
            .frame(width: width, height: 48)
            .presentationCompactAdaptation(.none)
        }
      let renderer = Renderer(
        backend: FakeBackend(), root: AnyView(view), size: Size(width: 390, height: 844))
      renderer.mount()
      let popup = try XCTUnwrap(renderer.tree?.popupPresentations.first)
      XCTAssertEqual(popup.preferredEdge, .top)
      if let width {
        XCTAssertEqual(popup.contentSize.width, Double(width), accuracy: 1)
      } else {
        XCTAssertGreaterThan(popup.contentSize.width, 240)
        XCTAssertLessThanOrEqual(popup.contentSize.width, 390)
      }
    }
  }

  @MainActor
  func testPresentationCompactAdaptationSingleAndDirectionalOverloads() async throws {
    // 1. Popover with .presentationCompactAdaptation(.sheet) adapts in compact width,
    //    stays popover in regular tablet width.
    struct AdaptingPopover: View {
      let horizontal: PresentationAdaptation
      let vertical: PresentationAdaptation
      @State var open = true
      var body: some View {
        Button("Open") { open = true }
          .frame(width: 80, height: 32)
          .popover(isPresented: $open) {
            Text("PopoverBody")
              .frame(width: 240, height: 140)
              .presentationCompactAdaptation(horizontal: horizontal, vertical: vertical)
          }
      }
    }

    // Compact portrait (390x844 -> H:compact, V:regular): horizontal=.sheet adapts popover into sheet.
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(AdaptingPopover(horizontal: .sheet, vertical: .none)),
      size: Size(width: 390, height: 844)
    )
    renderer.mount()
    let compactTree = try XCTUnwrap(renderer.tree)
    XCTAssertTrue(compactTree.popupPresentations.isEmpty)
    XCTAssertEqual(findSemantic("sheet", in: compactTree)?.props.semanticControl?.styleName, "sheet")

    // Resize to regular tablet (900x900 -> H:regular, V:regular): reverts to popover!
    renderer.resize(to: Size(width: 900, height: 900))
    renderer.renderIfNeeded()
    let regularTree = try XCTUnwrap(renderer.tree)
    XCTAssertEqual(regularTree.popupPresentations.count, 1)
    XCTAssertEqual(try XCTUnwrap(regularTree.popupPresentations.first).style, .popover)

    // Directional: horizontal=.none, vertical=.fullScreenCover
    StateRegistry.shared.reset()
    let dirRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(AdaptingPopover(horizontal: .none, vertical: .fullScreenCover)),
      size: Size(width: 390, height: 844)
    )
    dirRenderer.mount()
    // Portrait (H:compact, V:regular) -> uses horizontal (.none) -> stays popover!
    XCTAssertEqual(try XCTUnwrap(dirRenderer.tree).popupPresentations.count, 1)

    // Large landscape (932x430 -> H:regular, V:compact) -> uses vertical (.fullScreenCover)!
    dirRenderer.resize(to: Size(width: 932, height: 430))
    dirRenderer.renderIfNeeded()
    let coverTree = try XCTUnwrap(dirRenderer.tree)
    XCTAssertTrue(coverTree.popupPresentations.isEmpty)
    let coverSheet = try XCTUnwrap(findSemantic("sheet", in: coverTree))
    XCTAssertEqual(coverSheet.props.semanticControl?.styleName, "fullScreenCover")
    XCTAssertEqual(coverSheet.frame.width, 932, accuracy: 1.0)
    XCTAssertEqual(coverSheet.frame.height, 430, accuracy: 1.0)
  }

  // MARK: - 10. Tab inside TabView

  @MainActor
  func testMobileTabsKeepSeparateStateWhenSwitchingBetweenIdenticalPages() async throws {
    struct Page: View {
      @State var count = 0
      var body: some View {
        Button("Count \(count)") { count += 1 }
      }
    }
    struct Tabs: View {
      @State var index = 0
      var body: some View {
        MobileTabLayout(
          activeIndex: index, showsBar: true,
          page: MobileTabPage(activeIndex: index, tags: ["first", "second"], page: Page())
        ) {
          Button("Switch") { index = 1 - index }
        }
      }
    }
    let renderer = Renderer(
      backend: FakeBackend(), root: AnyView(Tabs()), size: Size(width: 390, height: 700))
    renderer.mount()
    func tap(_ title: String) throws {
      let button = try XCTUnwrap(findButton(labeled: title, in: try XCTUnwrap(renderer.tree)), title)
      renderer.performTap(button.id)
      renderer.renderIfNeeded()
    }
    try tap("Count 0")
    try tap("Switch")
    try tap("Count 0")
    try tap("Count 1")
    try tap("Switch")
    try tap("Count 1")
  }

  @MainActor
  func testMobileTabViewportReservesTheBarOnlyWhenVisible() async throws {
    for showsBar in [true, false] {
      let layout = MobileTabLayout(
        activeIndex: 2, showsBar: showsBar,
        page: ScrollView { Text("Last row").frame(height: 1200) }
      ) {
        SemanticControlWrapper(semantic: SemanticControl(kind: "tabBar"), content: Color.clear)
      }
      let renderer = Renderer(
        backend: FakeBackend(), root: AnyView(layout), size: Size(width: 390, height: 700))
      renderer.mount()
      let tree = try XCTUnwrap(renderer.tree)
      let page = try XCTUnwrap(findSemantic("tabContent", in: tree))
      XCTAssertEqual(page.props.semanticControl?.intValue, 2)
      XCTAssertEqual(page.props.semanticControl?.doubleValue, showsBar ? 80 : 0)
      if showsBar {
        let bar = try XCTUnwrap(findSemantic("tabBar", in: tree))
        XCTAssertEqual(bar.frame.maxY, 700, accuracy: 0.5)
        XCTAssertEqual(bar.frame.height, 72, accuracy: 0.5)
        XCTAssertEqual(bar.frame.minY - page.frame.maxY, 8, accuracy: 0.5)
      } else {
        XCTAssertNil(findSemantic("tabBar", in: tree))
        XCTAssertEqual(page.frame.height, 700, accuracy: 0.5)
      }
    }
  }

  @MainActor
  func testTabStructWorksInsideTabView() async throws {
    struct TabbedHost: View {
      @State var tab = 0
      var body: some View {
        TabView(selection: $tab) {
          Tab("Home", systemImage: "house", value: 0) {
            Text("HomePage")
          }
          Tab("Settings", systemImage: "gear", value: 1) {
            Text("SettingsPage")
          }
        }
      }
    }

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(TabbedHost()),
      size: Size(width: 390, height: 844)
    )
    renderer.mount()
    let tree1 = try XCTUnwrap(renderer.tree)
    let tabBar = try XCTUnwrap(findSemantic("tabBar", in: tree1))
    XCTAssertEqual(tabBar.props.semanticControl?.items, ["Home", "Settings"])
    XCTAssertEqual(tabBar.props.semanticControl?.itemIcons, ["house", "gear"])
    XCTAssertTrue(allTextStrings(in: tree1).contains("HomePage"))

    renderer.performIntInput(tabBar.id, value: 1)
    renderer.renderIfNeeded()
    let tree2 = try XCTUnwrap(renderer.tree)
    XCTAssertTrue(allTextStrings(in: tree2).contains("SettingsPage"))
  }
}
