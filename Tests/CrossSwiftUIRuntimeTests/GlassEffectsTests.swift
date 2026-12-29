import XCTest
@testable import CrossSwiftUIRuntime

@MainActor
final class GlassEffectsTests: XCTestCase {
  private func surfaces<V: View>(_ content: V) throws -> [GlassSurfaceInfo] {
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(content), size: Size(width: 400, height: 260))
    renderer.mount()
    return allNodes(try XCTUnwrap(renderer.tree)).compactMap { $0.props.glassInfo }
  }

  func testMaterialAndButtonStyles() async throws {
    let regular = try XCTUnwrap(surfaces(Text("Glass")
      .glassEffect(.clear.tint(.red).interactive())).first)
    XCTAssertEqual(regular.effect, Glass.clear.tint(.red).interactive())
    XCTAssertTrue(try surfaces(Text("Plain").glassEffect(.identity)).isEmpty)
    XCTAssertTrue(try surfaces(Text("Off").glassEffect(.regular, isEnabled: false)).isEmpty)
    let buttons = try surfaces(HStack {
      Button("Edit") {}.buttonStyle(.glass)
      Button("Add") {}.buttonStyle(.glassProminent)
    })
    XCTAssertEqual(buttons.map(\.prominent), [false, true])
    XCTAssertTrue(buttons.allSatisfy { $0.effect.isInteractive })
  }

  func testSearchSurfacesShareOneHostControl() async throws {
    for placement: SearchFieldPlacement in [
      .sidebar, .toolbar, .navigationBarDrawer, .navigationBarDrawer(displayMode: .always)
    ] {
      let view = Text("List").searchable(text: .constant("query"), placement: placement)
      let renderer = Renderer(backend: FakeBackend(), root: AnyView(view), size: Size(width: 400, height: 300))
      renderer.mount()
      let controls = allNodes(try XCTUnwrap(renderer.tree)).compactMap { $0.props.semanticControl }
      let fields = controls.filter { $0.kind == "searchField" }
      XCTAssertEqual(fields.map { $0.styleName }, [placement.wireStyleName])
    }
  }

  func testContainerScopeAndIdentity() async throws {
    struct Probe: View {
      @Namespace var namespace
      var body: some View {
        GlassEffectContainer(spacing: 18) {
          HStack {
            Text("One").glassEffect().glassEffectID("first", in: namespace)
              .glassEffectUnion(id: "pair", namespace: namespace)
            Text("Two").glassEffect().glassEffectID("second", in: namespace)
              .glassEffectUnion(id: "pair", namespace: namespace)
              .glassEffectTransition(.materialize)
            GlassEffectContainer(spacing: 4) {
              Text("Nested").glassEffect().glassEffectTransition(.identity)
            }
          }
        }
      }
    }
    let items = try surfaces(Probe())
    XCTAssertEqual(items.map(\.spacing), [18, 18, 4])
    XCTAssertEqual(items.map(\.transition), [.matchedGeometry, .materialize, .identity])
    guard items.count == 3 else { return }
    XCTAssertNotNil(items[0].container)
    XCTAssertEqual(items[0].container, items[1].container)
    XCTAssertNotEqual(items[0].container, items[2].container)
    XCTAssertNotNil(items[0].union)
    XCTAssertEqual(items[0].union, items[1].union)
    XCTAssertNotEqual(items[0].identity, items[1].identity)
  }
}
