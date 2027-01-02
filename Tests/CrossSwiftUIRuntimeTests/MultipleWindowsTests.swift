@testable import CrossSwiftUIRuntime
import XCTest

private final class SharedWindowModel: CrossSwiftUIRuntime.ObservableObject {
  @CrossSwiftUIRuntime.Published var value = 0
}

private struct WindowCounter: View {
  @State private var count = 0
  @ObservedObject var model: SharedWindowModel
  let appear: () -> Void
  let disappear: () -> Void

  var body: some View {
    VStack {
      Text("Local: \(count), shared: \(model.value)")
      Button("Increment") { count += 1 }
    }
    .onAppear(perform: appear)
    .onDisappear(perform: disappear)
  }
}

final class MultipleWindowsTests: XCTestCase {
  override func setUp() { StateRegistry.shared.reset() }

  @MainActor
  func testDesktopHostUsesPhoneWindowDefaultsOnlyForMobileAppearance() async {
    let group: any _WindowScene = WindowGroup { EmptyView() }
    let named: any _WindowScene = Window("Editor", id: "editor") { EmptyView() }
    for scene in [group, named] {
      let phone = scene.desktopPresentation(for: .iOS27)
      XCTAssertEqual(phone.size, Size(width: 390, height: 844))
      XCTAssertTrue(phone.hidesTitleBar)
      XCTAssertFalse(scene.desktopPresentation(for: .macOS27).hidesTitleBar)
    }
    XCTAssertEqual(group.desktopPresentation(for: .macOS27).size, Size(width: 480, height: 320))
    XCTAssertEqual(named.desktopPresentation(for: .macOS27).size, Size(width: 520, height: 380))
    let settings = Settings { EmptyView() }.desktopPresentation(for: .iOS27)
    XCTAssertEqual(settings.size, Size(width: 560, height: 420))
    XCTAssertFalse(settings.hidesTitleBar)
  }

  @MainActor
  func testDesktopHostPreservesExplicitWindowSizesAndHiddenTitleBar() async {
    let group = WindowGroup { EmptyView() }.defaultSize(width: 480, height: 320)
    let named = Window("Editor", id: "editor") { EmptyView() }
      .defaultSize(width: 400, height: 620).windowStyle(.hiddenTitleBar)
    XCTAssertEqual(group.desktopPresentation(for: .iOS27).size, Size(width: 480, height: 320))
    for appearance in CrossSwiftUIAppearance.allCases {
      let presentation = named.desktopPresentation(for: appearance)
      XCTAssertEqual(presentation.size, Size(width: 400, height: 620))
      XCTAssertTrue(presentation.hidesTitleBar)
    }
  }

  @MainActor
  func testSceneResolutionByIdentifierAndValue() async {
    let scenes: [any _WindowScene] = [
      Settings { Text("Preferences") },
      WindowGroup("Main") { Text("Workspace") },
      Window("Inspector", id: "inspector") { Text("Details") },
      WindowGroup("Document", id: "document", for: Int.self) { value in
        Text("Document \(value.wrappedValue ?? 0)")
      },
    ]
    XCTAssertEqual(resolveWindowScene(in: scenes, id: nil, value: nil)?._windowTitle, "Main")
    XCTAssertEqual(resolveWindowScene(in: scenes, id: "inspector", value: nil)?._isSingleInstanceWindow, true)
    XCTAssertEqual(resolveWindowScene(in: scenes, id: nil, value: 42)?._windowID, "document")
    XCTAssertNil(resolveWindowScene(in: scenes, id: nil, value: "42"))
    XCTAssertNil(resolveWindowScene(in: scenes, id: "missing", value: 42))
    XCTAssertNil(resolveWindowScene(in: scenes, id: "document", value: "42"))
    let group = resolveWindowScene(in: scenes, id: "document", value: 42)
    guard let view = group?._makeRootView(for: 42) else { return XCTFail("Expected value scene") }
    let renderer = Renderer(backend: FakeBackend(), root: view, size: Size(width: 300, height: 200))
    renderer.mount()
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "Document 42"))
    renderer.unmount()
  }

  @MainActor
  func testHotReloadOnlyRestoresSelectedWindow() async {
    let model = SharedWindowModel()
    func makeRenderer(_ backend: FakeBackend) -> Renderer {
      Renderer(
        backend: backend,
        root: AnyView(WindowCounter(model: model, appear: {}, disappear: {})),
        size: Size(width: 320, height: 200)
      )
    }
    let backend = FakeBackend()
    let first = makeRenderer(backend)
    let second = makeRenderer(FakeBackend())
    first.mount()
    second.mount()
    backend.tap(findNode(in: first.tree!, kind: .button)!.id)
    let firstState = first.exportHotReloadSnapshotJSON()
    let secondState = second.exportHotReloadSnapshotJSON()
    first.unmount()
    second.unmount()
    for (state, count) in [(firstState, 1), (secondState, 0)] {
      StateRegistry.shared.reset()
      XCTAssertTrue(StateRegistry.shared.importHotReloadSnapshot(state))
      let restored = makeRenderer(FakeBackend())
      restored.mount()
      XCTAssertNotNil(findNode(in: restored.tree!, text: "Local: \(count), shared: 0"))
      restored.unmount()
    }
  }

  func testWindowsKeepIndependentStateAndLifecyclesWhileSharingModels() {
    let model = SharedWindowModel()
    var appearances = 0
    var disappearances = 0
    let makeView = {
      AnyView(WindowCounter(model: model, appear: { appearances += 1 }, disappear: { disappearances += 1 }))
    }
    let firstBackend = FakeBackend()
    let first = Renderer(backend: firstBackend, root: makeView(), size: Size(width: 320, height: 200))
    first.mount()
    firstBackend.tap(findNode(in: first.tree!, kind: .button)!.id)
    let secondBackend = FakeBackend()
    var second: Renderer? = Renderer(backend: secondBackend, root: makeView(), size: Size(width: 320, height: 200))
    second!.mount()
    secondBackend.tap(findNode(in: second!.tree!, kind: .button)!.id)
    secondBackend.tap(findNode(in: second!.tree!, kind: .button)!.id)
    model.value = 7
    XCTAssertNotNil(findNode(in: first.tree!, text: "Local: 1, shared: 7"))
    XCTAssertNotNil(findNode(in: second!.tree!, text: "Local: 2, shared: 7"))
    first.resize(to: Size(width: 420, height: 300))
    XCTAssertEqual(appearances, 2)
    XCTAssertEqual(disappearances, 0)
    weak var released: Renderer?
    released = second
    second = nil
    XCTAssertNil(released)
    model.value = 9
    firstBackend.tap(findNode(in: first.tree!, kind: .button)!.id)
    XCTAssertNotNil(findNode(in: first.tree!, text: "Local: 2, shared: 9"))
    XCTAssertEqual(appearances, 2)
  }

  @MainActor
  func testObservableEnvironmentAndBindableTrackingAcrossRenderers() async {
    let store = ModernObservableStore()
    let b1 = FakeBackend()
    let r1 = Renderer(
      backend: b1,
      root: AnyView(ObservableReaderView().environment(store)),
      size: Size(width: 320, height: 200)
    )
    r1.mount()
    XCTAssertNotNil(findNode(in: r1.tree!, text: "Query: hello (0)"))

    // Mutate via @Bindable button action inside transaction
    b1.tap(findNode(in: r1.tree!, kind: .button)!.id)
    XCTAssertNotNil(findNode(in: r1.tree!, text: "Query: hello! (1)"))

    // Mutate outside transaction and flush
    store.query = "tinycast"
    r1.renderIfNeeded()
    XCTAssertNotNil(findNode(in: r1.tree!, text: "Query: tinycast (1)"))
  }
}

@Observable
private final class ModernObservableStore {
  var query = "hello"
  var count = 0
}

private struct ObservableReaderView: View {
  @Environment(ModernObservableStore.self) private var store

  var body: some View {
    @Bindable var bindable = store
    VStack {
      Text("Query: \(store.query) (\(store.count))")
      Button("Mutate") {
        $bindable.query.wrappedValue += "!"
        store.count += 1
      }
    }
  }
}
