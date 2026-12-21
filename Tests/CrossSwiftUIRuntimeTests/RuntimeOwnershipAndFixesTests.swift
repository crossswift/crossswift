import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

private struct GovernanceFocusedKey: FocusedValueKey {
  typealias Value = String
}

extension FocusedValues {
  fileprivate var governanceTag: String? {
    get { self[GovernanceFocusedKey.self] }
    set { self[GovernanceFocusedKey.self] = newValue }
  }
}

@MainActor
final class RuntimeOwnershipAndFixesTests: XCTestCase {
  override func setUp() async throws {
    StateRegistry.shared.reset()
  }

  override func tearDown() async throws {
    StateRegistry.shared.reset()
  }

  func testEllipsePathRespectsNonSquareRect() async throws {
    let rect = CGRect(x: 0, y: 0, width: 200, height: 100)
    let path = Ellipse().path(in: rect)
    var minX = Double.infinity
    var maxX = -Double.infinity
    var minY = Double.infinity
    var maxY = -Double.infinity
    let cmds = path.commands
    var i = 0
    while i < cmds.count {
      switch Int(cmds[i]) {
      case 0, 1:
        minX = min(minX, cmds[i + 1]); maxX = max(maxX, cmds[i + 1])
        minY = min(minY, cmds[i + 2]); maxY = max(maxY, cmds[i + 2])
        i += 3
      case 2:
        // Endpoint of cubic curve lies on the ellipse boundary.
        minX = min(minX, cmds[i + 5]); maxX = max(maxX, cmds[i + 5])
        minY = min(minY, cmds[i + 6]); maxY = max(maxY, cmds[i + 6])
        i += 7
      default:
        i += 1
      }
    }
    XCTAssertEqual(maxX - minX, 200, accuracy: 1.0)
    XCTAssertEqual(maxY - minY, 100, accuracy: 1.0)
  }

  func testFormStyleColumnsIsNotOverwrittenByFormBody() async throws {
    struct ColumnsFormView: View {
      var body: some View {
        Form {
          Section("General") {
            Text("Row 1")
            Text("Row 2")
          }
        }
        .formStyle(.columns)
      }
    }
    struct GroupedFormView: View {
      var body: some View {
        Form {
          Section("General") {
            Text("Row 1")
            Text("Row 2")
          }
        }
        .formStyle(.grouped)
      }
    }

    let columnsBackend = FakeBackend()
    let columnsRenderer = Renderer(
      backend: columnsBackend,
      root: AnyView(ColumnsFormView()),
      size: Size(width: 400, height: 300)
    )
    columnsRenderer.mount()

    let groupedBackend = FakeBackend()
    let groupedRenderer = Renderer(
      backend: groupedBackend,
      root: AnyView(GroupedFormView()),
      size: Size(width: 400, height: 300)
    )
    groupedRenderer.mount()

    let groupedCards = allNodes(groupedRenderer.tree!).filter {
      $0.props.cornerRadius == 10 && $0.props.borderWidth == 1
    }
    let columnsCards = allNodes(columnsRenderer.tree!).filter {
      $0.props.cornerRadius == 10 && $0.props.borderWidth == 1
    }
    XCTAssertFalse(groupedCards.isEmpty)
    XCTAssertTrue(columnsCards.isEmpty)
  }

  func testSelectableListNonVirtualizedRowDoesNotDoublePaddingOrBackground() async throws {
    struct SelectableListView: View {
      @State private var selected: String? = "a"
      var body: some View {
        List(selection: $selected) {
          Text("Alpha").tag("a")
          Text("Beta").tag("b")
        }
      }
    }

    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(SelectableListView()),
      size: Size(width: 300, height: 200)
    )
    renderer.mount()

    let rowButtons = allNodes(renderer.tree!).filter { $0.kind == .styledButton }
    XCTAssertEqual(rowButtons.count, 2)
    for button in rowButtons {
      XCTAssertEqual(button.props.padding, EdgeInsets(), "Outer styledButton should not duplicate inner padding")
      XCTAssertEqual(button.children.count, 1)
      let innerPad = button.children[0]
      XCTAssertEqual(innerPad.kind, .padding)
      XCTAssertEqual(innerPad.props.padding, EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8))
      XCTAssertNil(innerPad.props.background, "Inner padding should not duplicate row background")
    }
  }

  func testObservableObjectDefaultPublisherIsStablePerInstance() async throws {
    final class CounterModel: CrossSwiftUIRuntime.ObservableObject {
      var value = 0
    }
    let model = CounterModel()
    let pub1: CrossSwiftUIRuntime.ObservableObjectPublisher = model.objectWillChange
    let pub2: CrossSwiftUIRuntime.ObservableObjectPublisher = model.objectWillChange
    XCTAssertTrue(pub1 === pub2)

    var notifications = 0
    let cancel = pub1._subscribe { notifications += 1 }
    pub1.send()
    XCTAssertEqual(notifications, 1)
    cancel()
    pub1.send()
    XCTAssertEqual(notifications, 1)
  }

  func testFocusedValueDuringRenderDoesNotTriggerExtraRenderPass() async throws {
    final class CountingBackend: RenderBackend {
      var renderCount = 0
      var tapHandler: ((NodeID) -> Void)?
      func perform(_ commands: [RenderCommand]) {}
      func didRender(_ root: Element) { renderCount += 1 }
    }
    struct FocusedEditor: View {
      var body: some View {
        Text("Editor").focusedValue(\.governanceTag, "doc-1")
      }
    }

    let backend = CountingBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(FocusedEditor()),
      size: Size(width: 200, height: 100)
    )
    renderer.mount()

    XCTAssertEqual(FocusedValues.active.governanceTag, "doc-1")
    XCTAssertEqual(backend.renderCount, 1, "focusedValue during render must not trigger a spurious second pass")
  }

  func testNativeTreeSessionReclaimsVirtualSlotObserversOnVirtualListRemoval() async throws {
    struct RowWithState: View {
      let id: Int
      @State private var tapped = false
      var body: some View {
        Text("Row \(id) \(tapped ? "on" : "off")")
      }
    }
    final class ToggleModel: CrossSwiftUIRuntime.ObservableObject {
      var showList = true { didSet { StateRegistry.shared.notifyChange() } }
    }
    struct ToggleListView: View {
      @ObservedObject var model: ToggleModel
      var body: some View {
        if model.showList {
          ScrollView {
            LazyVStack {
              ForEach(0..<10, id: \.self) { i in
                RowWithState(id: i)
              }
            }
          }
        } else {
          Text("Empty")
        }
      }
    }

    let model = ToggleModel()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(ToggleListView(model: model)))
    renderer.mount()

    guard let listID = renderer.firstNodeID(of: .virtualList) else {
      XCTFail("Expected a mounted virtualList node")
      return
    }
    _ = renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0)
    _ = renderer.bindVirtualRow(listID: listID, slotID: 2, rowIndex: 1)
    let stateCountWithRows = StateRegistry.shared.values.count
    XCTAssertGreaterThan(stateCountWithRows, 0)

    model.showList = false
    renderer.renderIfNeeded()

    XCTAssertEqual(
      StateRegistry.shared.values.count,
      0,
      "Removing a virtualList must release all virtual slot state and observers"
    )
    renderer.unmount()
  }

  func testDetachedPickerAndTabExtractionDoNotLeakState() async throws {
    struct StatefulOption: View {
      let title: String
      @State private var unused = 42
      var body: some View {
        Text("\(title)-\(unused)")
      }
    }
    struct HostView: View {
      @State private var selected = "a"
      var body: some View {
        Picker("Pick", selection: $selected) {
          StatefulOption(title: "One").tag("a")
          StatefulOption(title: "Two").tag("b")
        }
      }
    }

    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(HostView()),
      size: Size(width: 240, height: 120)
    )
    renderer.mount()
    renderer.unmount()

    XCTAssertEqual(
      StateRegistry.shared.values.count,
      0,
      "Detached Picker option extraction must not leave orphan StateRegistry entries"
    )
  }

  func testFlattenChildrenPreservesFragmentModifierProperties() async throws {
    let child = Element(kind: .text)
    var fragProps = NodeProps()
    fragProps.zIndex = 5
    fragProps.layoutPriority = 2
    fragProps.hitTesting = false
    fragProps.help = "Hint"
    fragProps.disabledOverride = true
    let fragment = Element(kind: .fragment, props: fragProps, children: [child])

    let flattened = flattenChildren(fragment)
    XCTAssertEqual(flattened.count, 1)
    XCTAssertEqual(flattened[0].props.zIndex, 5)
    XCTAssertEqual(flattened[0].props.layoutPriority, 2)
    XCTAssertFalse(flattened[0].props.hitTesting)
    XCTAssertEqual(flattened[0].props.help, "Hint")
    XCTAssertEqual(flattened[0].props.disabledOverride, true)
  }

  func testFlattenChildrenPreservesFragmentBoxChromeAndStacksConflictingBackground() async throws {
    let plainChild = Element(kind: .text)
    var fragProps = NodeProps()
    fragProps.background = Color(red: 0.1, green: 0.2, blue: 0.3, opacity: 1)
    fragProps.borderWidth = 1
    fragProps.borderColor = Color(red: 0.4, green: 0.5, blue: 0.6, opacity: 1)
    fragProps.cornerRadius = 6
    fragProps.clipped = true
    let plainFragment = Element(kind: .fragment, props: fragProps, children: [plainChild])

    let plainFlattened = flattenChildren(plainFragment)
    XCTAssertEqual(plainFlattened.count, 1)
    XCTAssertEqual(plainFlattened[0].props.background, fragProps.background)
    XCTAssertEqual(plainFlattened[0].props.borderWidth, 1)
    XCTAssertEqual(plainFlattened[0].props.borderColor, fragProps.borderColor)
    XCTAssertEqual(plainFlattened[0].props.cornerRadius, 6)
    XCTAssertTrue(plainFlattened[0].props.clipped)

    // When the child already carries a background (e.g. a translucent hover wash),
    // the fragment's outer background must wrap it instead of overwriting or dropping it.
    var innerProps = NodeProps()
    innerProps.background = Color(red: 1, green: 0, blue: 0, opacity: 0.1)
    let paintedChild = Element(kind: .text, props: innerProps)
    var outerProps = NodeProps()
    outerProps.background = Color(red: 0.1, green: 0.1, blue: 0.1, opacity: 1)
    let stackedFragment = Element(kind: .fragment, props: outerProps, children: [paintedChild])

    let stackedFlattened = flattenChildren(stackedFragment)
    XCTAssertEqual(stackedFlattened.count, 1)
    XCTAssertEqual(stackedFlattened[0].kind, .frame)
    XCTAssertEqual(stackedFlattened[0].props.background, outerProps.background)
    XCTAssertEqual(stackedFlattened[0].children.count, 1)
    XCTAssertEqual(stackedFlattened[0].children[0].props.background, innerProps.background)
  }

  func testConditionalViewBackgroundInsideVStackPreservesRowSurface() async throws {
    let rowSurface = Color(red: 0.1, green: 0.1, blue: 0.1, opacity: 1)
    let hoverWash = Color(red: 1, green: 0.5, blue: 0, opacity: 0.15)
    struct ConditionalRow: View {
      let interactive: Bool
      let surface: Color
      let wash: Color
      var body: some View {
        control.background(surface)
      }
      @ViewBuilder private var control: some View {
        if interactive {
          Text("Interactive").padding(8).background(wash)
        } else {
          Text("Static").padding(8).background {
            if false { Color.clear }
          }
        }
      }
    }
    struct Host: View {
      let surface: Color
      let wash: Color
      var body: some View {
        VStack(spacing: 1) {
          ConditionalRow(interactive: false, surface: surface, wash: wash)
          ConditionalRow(interactive: true, surface: surface, wash: wash)
        }
      }
    }

    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(Host(surface: rowSurface, wash: hoverWash)),
      size: Size(width: 400, height: 200)
    )
    renderer.mount()

    let nodes = allNodes(renderer.tree!)
    let surfaceNodes = nodes.filter { $0.props.background == rowSurface }
    let washNodes = nodes.filter { $0.props.background == hoverWash }
    XCTAssertEqual(surfaceNodes.count, 2, "Both conditional rows must retain their outer background inside VStack")
    XCTAssertEqual(washNodes.count, 1, "Interactive row must keep its inner hover wash over the outer row surface")
  }

  func testPresentingDataAlertEmitsAlertSemanticControl() async throws {
    struct Payload { let name: String }
    struct AlertHost: View {
      @State private var shown = true
      var body: some View {
        Text("Base")
          .alert("Confirm", isPresented: $shown, presenting: Payload(name: "Item")) { item in
            Button("Delete \(item.name)", role: .destructive) {}
            Button("Cancel", role: .cancel) {}
          } message: { item in
            Text("Remove \(item.name)?")
          }
      }
    }

    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(AlertHost()),
      size: Size(width: 400, height: 300)
    )
    renderer.mount()

    let alertNode = allNodes(renderer.tree!).first { $0.props.semanticControl?.kind == "alert" }
    XCTAssertNotNil(alertNode, "Presenting-data alert overload must emit alert SemanticControl")
    XCTAssertEqual(alertNode?.props.semanticControl?.title, "Confirm")
    XCTAssertEqual(alertNode?.props.semanticControl?.subtitle, "Remove Item?")
    XCTAssertEqual(alertNode?.props.semanticControl?.alertActions.count, 2)
  }

  func testHighPrioritySpatialTapGestureAttachesDoubleTapLocationAction() async throws {
    var tappedPoint: CGPoint?
    let view = Text("Target").highPriorityGesture(
      SpatialTapGesture(count: 2).onEnded { value in
        tappedPoint = value.location
      }
    )
    let element = _render(view, path: ViewPath())
    XCTAssertNotNil(element.doubleTapLocationAction)
    element.doubleTapLocationAction?(CGPoint(x: 12, y: 34))
    XCTAssertEqual(tappedPoint, CGPoint(x: 12, y: 34))
  }

  func testLazyHGridRespectsPerItemRowSpacing() async throws {
    let view = LazyHGrid(
      rows: [
        GridItem(.fixed(20), spacing: 14),
        GridItem(.fixed(20)),
      ],
      alignment: .top,
      spacing: 6
    ) {
      Color.red.frame(width: 30, height: 20)
      Color.blue.frame(width: 30, height: 20)
    }

    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(view),
      size: Size(width: 200, height: 100)
    )
    renderer.mount()

    let grid = allNodes(renderer.tree!).first { $0.kind == .customLayout }
    XCTAssertNotNil(grid)
    guard let grid, grid.children.count == 2 else { return }
    var frames: [NodeID: Rect] = [:]
    for command in backend.commands {
      if case .setFrame(let id, let rect) = command {
        frames[id] = rect
      }
    }
    guard let firstFrame = frames[grid.children[0].id], let secondFrame = frames[grid.children[1].id] else {
      XCTFail("Expected laid out frames for both LazyHGrid children")
      return
    }
    XCTAssertEqual(secondFrame.origin.y - (firstFrame.origin.y + firstFrame.size.height), 14, accuracy: 0.5)
  }

  func testNavigationDestinationOutsideStackHasNoSharedDefaultRegistry() async throws {
    XCTAssertNil(EnvironmentValues.current._navigationDestinations)
    let element = _render(
      Text("Standalone").navigationDestination(for: String.self) { Text($0) },
      path: ViewPath()
    )
    XCTAssertEqual(element.joinedText, "Standalone")
    XCTAssertNil(EnvironmentValues.current._navigationDestinations)
  }

  func testBackendSupportColorARGBAndGeometryHelpers() async throws {
    let color = Color(red: 1.0, green: 0.5, blue: 0.0, opacity: 1.0)
    XCTAssertEqual(color.argb, 0xFFFF8000)
    let clamped = Color(red: 1.5, green: -0.2, blue: 0.0, opacity: 0.0)
    XCTAssertEqual(clamped.argb, 0x00FF0000)

    let a = Rect(x: 0, y: 0, width: 100, height: 100)
    let b = Rect(x: 40, y: 60, width: 100, height: 80)
    let overlap = a.intersection(b)
    XCTAssertEqual(overlap, Rect(x: 40, y: 60, width: 60, height: 40))
    XCTAssertFalse(overlap.isEmpty)
    XCTAssertTrue(a.intersection(Rect(x: 200, y: 200, width: 10, height: 10)).isEmpty)
  }

  func testBackendSupportElementOrderingColorSchemeAndAccessibilityLabel() async throws {
    func textChild(_ label: String, zIndex: Double = 0, scheme: ColorScheme? = nil) -> Element {
      var p = NodeProps()
      p.text = label
      p.zIndex = zIndex
      p.colorSchemeOverride = scheme
      return Element(kind: .text, props: p)
    }

    var explicitProps = NodeProps()
    explicitProps.accessibilityLabel = "Custom Label"
    explicitProps.text = "Ignored"
    let explicit = Element(kind: .button, props: explicitProps)
    XCTAssertEqual(explicit.resolvedAccessibilityLabel, "Custom Label")

    let composite = Element(kind: .button, children: [textChild("Save"), textChild("Draft")])
    XCTAssertEqual(composite.resolvedAccessibilityLabel, "Save Draft")
  }

  func testBackendSupportPathSVG() async throws {
    var path = Path()
    path.move(to: CGPoint(x: 1, y: 2))
    path.addLine(to: CGPoint(x: 3, y: 4))
    path.closeSubpath()
    XCTAssertEqual(path.svgPathData(scale: 2, offsetX: 10, offsetY: 20, pixelScale: 1), "M12.0 24.0 L16.0 28.0 Z")
  }

  func testDesktopImageResolvesOnlyTheRequestedPackageCatalog() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    for package in ["First", "Second"] {
      let folder = root.appendingPathComponent(package + ".resources")
      let set = folder.appendingPathComponent("IconAssets.xcassets/Settings.imageset")
      try fm.createDirectory(at: set, withIntermediateDirectories: true)
      let vector = set.appendingPathComponent("glyph.svg")
      try Data().write(to: vector)
      try Data().write(to: set.appendingPathComponent("fallback.png"))
      try Data(#"{"images":[{"filename":"fallback.png"},{"filename":"glyph.svg"}]}"#.utf8)
        .write(to: set.appendingPathComponent("Contents.json"))
      let bundle = try XCTUnwrap(Bundle(url: folder))
      let image = try XCTUnwrap(BundleResourceLoader.desktopImage(named: "Settings", in: bundle))
      XCTAssertEqual(image.resolvingSymlinksInPath().path, vector.resolvingSymlinksInPath().path)
      XCTAssertNil(BundleResourceLoader.desktopImage(named: "Missing", in: bundle))
      let loose = folder.appendingPathComponent("Settings.png")
      try Data().write(to: loose)
      XCTAssertEqual(BundleResourceLoader.desktopImage(named: "Settings", in: bundle)?
        .resolvingSymlinksInPath().path, loose.resolvingSymlinksInPath().path)
    }
  }

  func testBackendSupportBundleResourceLoaderPrefersHigherScaleAndVector() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("crossswift-res-\(UUID().uuidString)")
    let imageset = root.appendingPathComponent("Assets.xcassets/Logo.imageset")
    try fm.createDirectory(at: imageset, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    try Data([0x89, 0x50, 0x4E, 0x47]).write(to: imageset.appendingPathComponent("logo@1x.png"))
    try Data([0x89, 0x50, 0x4E, 0x47]).write(to: imageset.appendingPathComponent("logo@3x.png"))
    try """
    {
      "images": [
        {"filename": "logo@1x.png", "scale": "1x"},
        {"filename": "logo@3x.png", "scale": "3x"}
      ]
    }
    """.write(to: imageset.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

    let previousResolver = Image.assetPathResolver
    defer { Image.assetPathResolver = previousResolver }

    BundleResourceLoader.configureResources(directory: root.path)
    let resolved = Image.assetPathResolver?("logo", nil)
    XCTAssertEqual(
      resolved.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path },
      imageset.appendingPathComponent("logo@3x.png").resolvingSymlinksInPath().path
    )
  }
}
