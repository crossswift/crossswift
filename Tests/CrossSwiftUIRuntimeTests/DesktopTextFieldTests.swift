import XCTest

@testable import CrossSwiftUIRuntime

final class DesktopTextFieldTests: XCTestCase {
  @MainActor
  func testNativeEditorKeepsFocusIdentityAndBindings() async throws {
    struct Fields: View {
      @State private var query = ""
      @State private var secret = ""
      @FocusState var focused: Bool
      @FocusState var selected: Int?
      let submit: (String) -> Void
      var body: some View {
        VStack {
          TextField("Query", text: $query)
            .textFieldStyle(.roundedBorder)
            .frame(width: 210)
            .focused($focused)
            .onSubmit { submit(query) }
          SecureField("Password", text: $secret)
            .focused($selected, equals: 1)
            .onSubmit { submit(secret) }
          TextField("Plain", text: .constant("")).textFieldStyle(.plain)
        }
      }
    }
    var values: [String] = []
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    let renderer = NativeRenderer(
      backend: backend, root: AnyView(Fields { values.append($0) }))
    renderer.resize(to: Size(width: 320, height: 180))
    renderer.mount()
    defer { renderer.unmount() }
    let editors = backend.liveNodes.filter { $0.value.kind == .textField }
    XCTAssertEqual(editors.count, 3)
    XCTAssertTrue(editors.values.allSatisfy { $0.props.plainTextField })
    for editor in editors.values {
      XCTAssertEqual(editor.props.hasDesktopFieldChrome, editor.props.placeholder != "Plain")
    }
    XCTAssertEqual(backend.liveNodes.values.filter { $0.props.borderWidth > 0 }.count, 2)
    for (placeholder, input) in [("Query", "東京"), ("Password", "1234")] {
      let id = try XCTUnwrap(editors.first { $0.value.props.placeholder == placeholder }?.key)
      XCTAssertEqual(editors[id]?.props.secure, placeholder == "Password")
      let border = try XCTUnwrap(backend.childrenByParent.first { $0.value.contains(id) }?.key)
      XCTAssertGreaterThan(backend.liveNodes[border]?.props.cornerRadius ?? 0, 0)
      let original = try XCTUnwrap(backend.nodeFrames[id])
      renderer.dispatchFocusChanged(id, focused: true)
      XCTAssertEqual(backend.liveNodes[id]?.props.focusRequested, true)
      XCTAssertEqual(backend.liveNodes[border]?.props.borderWidth, 2)
      renderer.dispatchTextChanged(id, text: input)
      XCTAssertEqual(backend.liveNodes[id]?.props.text, input)
      renderer.dispatchSubmit(id)
      renderer.dispatchFocusChanged(id, focused: false)
      XCTAssertEqual(backend.liveNodes[id]?.props.focusRequested, false)
      XCTAssertEqual(backend.liveNodes[border]?.props.borderWidth, 1)
      XCTAssertEqual(backend.nodeFrames[id], original)
    }
    XCTAssertEqual(values, ["東京", "1234"])
  }
}
