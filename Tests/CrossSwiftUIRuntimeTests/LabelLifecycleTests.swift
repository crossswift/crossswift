import Observation
import XCTest

@testable import CrossSwiftUIRuntime

final class LabelLifecycleTests: XCTestCase {
  @Observable
  final class Model {
    var first = "same"
    var second = "same"
    var appearances = 0
    var changes: [Int] = []
    var removed: [Int] = []
  }

  private struct Page: View {
    let model: Model
    @State private var selectSecond = false
    @State private var revision = 0
    @State private var visible = true
    @State private var styled = false

    var body: some View {
      let capture = revision
      VStack {
        Button("Choose") { selectSecond.toggle() }
        Button("Advance") { revision += 1 }
        Button("Style") { styled.toggle() }
        Button("Remove") { visible.toggle() }
        if visible {
          VStack {
            ForEach(0..<3) { row in
              Text("Value \(row) \(selectSecond ? model.second : model.first)")
                .frame(height: 24)
                .onAppear { if row == 0 { model.appearances += 1 } }
                .onChange(of: capture) { _, value in
                  if row == 0 { model.changes.append(value) }
                }
                .onDisappear { if row == 0 { model.removed.append(capture) } }
            }
          }
          .foregroundColor(styled ? .red : .blue)
          .disabled(styled)
          .opacity(styled ? 0.5 : 1)
        }
      }
    }
  }

  @MainActor
  func testEqualOutputsStillRenewObservationLifecycleAndInheritedValues() async throws {
    let model = Model()
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(Page(model: model)),
      size: Size(width: 360, height: 480))
    defer { renderer.unmount() }
    renderer.mount()
    func node(_ title: String) throws -> Element {
      try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: title))
    }
    func tap(_ title: String) throws { renderer.performTap(try node(title).id) }
    let first = try node("Value 0 same")
    try tap("Choose")
    try tap("Advance")
    try tap("Advance")
    XCTAssertEqual(model.appearances, 1)
    XCTAssertEqual(model.changes, [1, 2])
    try tap("Style")
    let updated = try node("Value 0 same")
    XCTAssertEqual(updated.id, first.id)
    XCTAssertNotEqual(updated.props.foreground, first.props.foreground)
    XCTAssertFalse(updated.props.enabled)
    XCTAssertEqual(updated.props.opacity, 0.5)
    model.second = "selected"
    renderer.renderIfNeeded()
    XCTAssertEqual(try node("Value 0 selected").id, first.id)
    model.first = "ignored"
    renderer.renderIfNeeded()
    XCTAssertEqual(try node("Value 0 selected").id, first.id)
    try tap("Advance")
    try tap("Remove")
    XCTAssertEqual(model.appearances, 1)
    XCTAssertEqual(model.changes, [1, 2, 3])
    XCTAssertEqual(model.removed, [3])
  }
}
