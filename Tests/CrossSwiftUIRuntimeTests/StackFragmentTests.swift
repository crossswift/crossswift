import XCTest
@testable import CrossSwiftUIRuntime

final class StackFragmentTests: XCTestCase {
  private struct Counter: View {
    @State var value = 0
    let name: String
    let record: (Int) -> Void
    var body: some View {
      let captured = value
      Button("\(name) \(value)") {
        record(captured)
        value += 1
      }
    }
  }

  private struct Rows: View {
    @State var items = [1, 2, 3]
    @State var tinted = false
    let record: (Int) -> Void

    var body: some View {
      VStack {
        Counter(name: "A", record: record)
        ForEach(items, id: \.self) { i in Text("Row \(i)") }
        Counter(name: "B", record: record)
        ForEach(4..<7, id: \.self) { i in Text("Tail \(i)") }
        Button("Reverse") { items.reverse() }
        Button("Tint") { tinted.toggle() }
        Button("Resize") { items = items.count == 1 ? [1, 2, 3] : [2] }
      }
      .foregroundColor(tinted ? .red : .blue)
    }
  }

  @MainActor
  func testJoinedStacksPreserveSnapshotsCapturesAndKeyedChildren() async throws {
    var captures: [Int] = []
    let renderer = Renderer(
      backend: FakeBackend(), root: AnyView(Rows { captures.append($0) }),
      size: Size(width: 400, height: 700))
    renderer.mount()
    defer { renderer.unmount() }
    func node(_ label: String) throws -> Element {
      try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: label))
    }
    func tap(_ label: String) throws { renderer.performTap(try node(label).id) }
    let middle = try node("Row 2")
    let tail = try node("Tail 6")
    let first = try XCTUnwrap(renderer.tree)
    for i in 0..<5 {
      try tap("A \(i)")
      try tap("B \(i)")
    }
    XCTAssertEqual(captures, [0, 0, 1, 1, 2, 2, 3, 3, 4, 4])
    XCTAssertNotNil(findNode(in: first, text: "A 0"))
    XCTAssertNil(findNode(in: first, text: "A 5"))
    try tap("Reverse")
    XCTAssertGreaterThan(try node("Row 1").frame.minY, try node("Row 3").frame.minY)
    try tap("Tint")
    XCTAssertNotEqual(try node("Row 2").props.foreground, middle.props.foreground)
    for i in 5..<9 { try tap("A \(i)") }
    try tap("Resize")
    XCTAssertNil(findNode(in: try XCTUnwrap(renderer.tree), text: "Row 1"))
    try tap("Resize")
    XCTAssertEqual(try node("Row 2").id, middle.id)
    XCTAssertEqual(try node("Tail 6").id, tail.id)
    XCTAssertEqual(try node("Row 2").props.foreground, try node("Tail 6").props.foreground)
    XCTAssertNotNil(try node("A 9"))
  }

  @MainActor
  func testNativeHorizontalStackObservesChangesInsideJoinedFragment() async throws {
    var captures: [Int] = []
    let record: (Int) -> Void = { captures.append($0) }
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(HStack {
      Counter(name: "Lead", record: record)
      ForEach(0..<3, id: \.self) { i in Counter(name: "Row-\(i)", record: record) }
      Counter(name: "End", record: record)
    }))
    renderer.resize(to: Size(width: 700, height: 100))
    renderer.mount()
    defer { renderer.unmount() }
    func node(_ text: String) throws -> NativeNodeID {
      try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == text }?.key)
    }
    let lead = try node("Lead 0")
    let row = try node("Row-1 0")
    let end = try node("End 0")
    for _ in 0..<5 { renderer.dispatchTap(lead) }
    renderer.dispatchTap(row)
    for _ in 0..<5 { renderer.dispatchTap(end) }
    renderer.dispatchTap(row)
    XCTAssertEqual(try node("Row-1 2"), row)
    XCTAssertEqual(try node("Lead 5"), lead)
    XCTAssertEqual(try node("End 5"), end)
    XCTAssertEqual(captures, [0, 1, 2, 3, 4, 0, 0, 1, 2, 3, 4, 1])
  }

  func testSpareStorageReleasesReplacedActions() {
    final class Token { var calls = 0 }
    let graph = EvaluationGraph()
    let root = ViewPath()
    let leaf = root.appending(index: 0)
    let type = ObjectIdentifier(Self.self)
    let key = StateKey(path: leaf, owner: type, property: 0)
    let rows = Element(kind: .fragment, children: [Element(kind: .text), Element(kind: .text)])
    @discardableResult
    func render(_ token: Token) -> [Element] {
      graph.invalidate(key)
      return graph.evaluateRoot {
        graph.evaluate(type: type, path: root) {
          let button = graph.evaluate(type: type, path: leaf) {
            graph.read(key)
            return Element(kind: .button, action: { token.calls += 1 })
          }
          let input = Element(kind: .fragment, children: [button, rows])
          return Element(kind: .container(.vertical),
            children: graph.joinStackChildren(input) ?? flattenChildren(input))
        }
      }.children
    }
    render(Token())
    weak var previous: Token?
    for _ in 0..<4 {
      let next = Token()
      graph.beginJoins()
      render(next)
      graph.finishJoins()
      XCTAssertNil(previous)
      previous = next
    }
    XCTAssertNotNil(previous)

    // Several rebuilds can precede a transaction's cleanup. An observer
    // holding an earlier array must keep exactly its original callback.
    graph.beginJoins()
    weak var borrowedToken: Token?
    var borrowed: [Element]?
    do {
      let token = Token()
      borrowedToken = token
      borrowed = render(token)
    }
    for _ in 0..<4 { render(Token()) }
    graph.finishJoins()
    XCTAssertNil(previous)
    borrowed?.first?.action?()
    XCTAssertEqual(borrowedToken?.calls, 1)
    borrowed = nil
    XCTAssertNil(borrowedToken)
    graph.reset()
  }
}
