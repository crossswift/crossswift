import XCTest
@testable import CrossSwiftUIRuntime

private struct TripleTextInputHost: View {
  @State private var username = "Ada"
  @State private var email = ""
  @State private var plainQuery = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField("Enter username", text: $username).textFieldStyle(.roundedBorder)
      TextField("name@example.com", text: $email).textFieldStyle(.roundedBorder)
      TextField("Search filter…", text: $plainQuery).textFieldStyle(.plain)
      Text(verbatim: "\(username)|\(email)|\(plainQuery)")
      Spacer(minLength: 0)
    }
  }
}

final class TextFieldCopyTests: XCTestCase {
  @MainActor
  private func mount(_ view: some View) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    backend.environment.configureAppearance(.macOS27)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: Size(width: 360, height: 240))
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func hasDesktopBorder(for id: NativeNodeID, in backend: FakeNativeBackend) -> Bool {
    guard let parentID = backend.childrenByParent.first(where: { $0.value.contains(id) })?.key,
      let parent = backend.liveNodes[parentID]
    else { return false }
    return parent.kind == .container && parent.props.borderWidth > 0 && parent.props.cornerRadius > 0
  }

  @MainActor
  func testThreeOrderedTextFieldsWithPlainUnicodeStyleAndStateUpdates() async throws {
    let (renderer, backend) = mount(TripleTextInputHost())
    defer { renderer.unmount() }

    let fields = backend.liveNodes.filter { $0.value.kind == .textField }
    XCTAssertEqual(fields.count, 3)
    let user = try XCTUnwrap(fields.first { $0.value.props.accessibilityLabel == "Enter username" })
    let mail = try XCTUnwrap(fields.first { $0.value.props.accessibilityLabel == "name@example.com" })
    let plain = try XCTUnwrap(fields.first { $0.value.props.accessibilityLabel == "Search filter…" })

    XCTAssertTrue(hasDesktopBorder(for: user.key, in: backend))
    XCTAssertTrue(hasDesktopBorder(for: mail.key, in: backend))
    XCTAssertFalse(hasDesktopBorder(for: plain.key, in: backend))
    XCTAssertTrue(plain.value.props.plainTextField)
    XCTAssertEqual(plain.value.props.placeholder, "Search filter…")

    backend.simulateText(plain.key, "筛选…")
    backend.simulateText(mail.key, "ada@example.com")
    backend.simulateText(user.key, "Grace")
    XCTAssertEqual(backend.liveNodes[plain.key]?.props.text, "筛选…")
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Grace|ada@example.com|筛选…" }
    )
  }

  @MainActor
  func testCopiedPromptedTextFieldSurvivesTempDestructionAndRerenders() async throws {
    var stored = "init"
    let binding = Binding(get: { stored }, set: { stored = $0 })
    let (copied, plainView): (TextField, AnyView) = {
      var title = "搜索"
      title.append("过滤…")
      var hint = "输入"
      hint.append("关键词…")
      let original = TextField(
        LocalizedStringKey(title),
        text: binding,
        prompt: Text(verbatim: hint).foregroundColor(.orange)
      )
      let copy = original
      return (copy, AnyView(copy.textFieldStyle(.plain)))
    }()

    let (firstRenderer, firstBackend) = mount(plainView)
    let firstID = try XCTUnwrap(firstRenderer.firstNodeID(of: .textField))
    XCTAssertFalse(hasDesktopBorder(for: firstID, in: firstBackend))
    XCTAssertEqual(firstBackend.liveNodes[firstID]?.props.accessibilityLabel, "搜索过滤…")
    XCTAssertEqual(firstBackend.liveNodes[firstID]?.props.placeholder, "输入关键词…")
    XCTAssertEqual(firstBackend.liveNodes[firstID]?.props.text, "init")
    firstBackend.simulateText(firstID, "已修改…")
    XCTAssertEqual(stored, "已修改…")
    firstRenderer.unmount()

    stored = "销毁后更新"
    let (secondRenderer, secondBackend) = mount(copied.textFieldStyle(.roundedBorder))
    defer { secondRenderer.unmount() }
    let secondID = try XCTUnwrap(secondRenderer.firstNodeID(of: .textField))
    XCTAssertTrue(hasDesktopBorder(for: secondID, in: secondBackend))
    XCTAssertEqual(secondBackend.liveNodes[secondID]?.props.accessibilityLabel, "搜索过滤…")
    XCTAssertEqual(secondBackend.liveNodes[secondID]?.props.placeholder, "输入关键词…")
    XCTAssertEqual(secondBackend.liveNodes[secondID]?.props.text, "销毁后更新")
    secondBackend.simulateText(secondID, "再次编辑…")
    secondRenderer.setNeedsRender()
    secondRenderer.renderIfNeeded()
    XCTAssertEqual(stored, "再次编辑…")
    XCTAssertEqual(secondBackend.liveNodes[secondID]?.props.text, "再次编辑…")
  }
}
