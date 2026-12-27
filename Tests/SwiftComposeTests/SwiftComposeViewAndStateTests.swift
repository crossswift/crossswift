import CrossUICore
import Dispatch
import SwiftCompose
import XCTest

private final class LockedInt: @unchecked Sendable {
  private let lock = CoreLock()
  private var _value = 0
  var value: Int { lock.withLock { _value } }
  func increment() { lock.withLock { _value += 1 } }
}

// MARK: - DazzUIMobile-Toggle parity fixtures using SwiftCompose.View/ViewBuilder/State/Binding

private struct ComposeToggleView: SwiftCompose.View {
  let title: String
  @SwiftCompose.Binding var isOn: Bool

  init(_ title: String, isOn: SwiftCompose.Binding<Bool>) {
    self.title = title
    self._isOn = isOn
  }

  var body: some SwiftCompose.View {
    SwiftCompose.Row(verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
      SwiftCompose.Text(title, modifier: .empty.weight(1))
      SwiftCompose.Switch(checked: isOn) { isOn = $0 }
    }
  }
}

private struct ComposeNotificationSetting: SwiftCompose.View {
  @SwiftCompose.Binding var isOn: Bool

  @SwiftCompose.ViewBuilder
  var body: some SwiftCompose.View {
    ComposeToggleView("Notifications", isOn: $isOn)
  }
}

private struct ComposeToggleContentView: SwiftCompose.View {
  @SwiftCompose.State private var enabled = false

  var body: some SwiftCompose.View {
    ComposeNotificationSetting(isOn: $enabled)
  }
}

// MARK: - Nested, Sibling, Conditional & Keyed State Fixtures

private struct ComposeCounterCard: SwiftCompose.View {
  let label: String
  @SwiftCompose.State private var count: Int
  let onBind: ((SwiftCompose.Binding<Int>) -> Void)?

  init(_ label: String, initial: Int = 0, onBind: ((SwiftCompose.Binding<Int>) -> Void)? = nil) {
    self.label = label
    self._count = SwiftCompose.State(wrappedValue: initial)
    self.onBind = onBind
  }

  var body: some SwiftCompose.View {
    let _ = onBind?($count)
    SwiftCompose.Row {
      SwiftCompose.Text("\(label): \(count)")
      SwiftCompose.Button("Inc") { count += 1 }
    }
  }
}

private struct ComposeMultiRootBadView: SwiftCompose.View {
  var body: some SwiftCompose.View {
    SwiftCompose.Text("First")
    SwiftCompose.Text("Second")
  }
}

final class SwiftComposeViewAndStateTests: XCTestCase {
  func testDazzUITogglePrototypeRoundTripAndSessionIsolation() throws {
    let sessionA = ComposeSession { ComposeToggleContentView() }
    let sessionB = ComposeSession { ComposeToggleContentView() }
    try sessionA.validateHandshake(hostSchema: ComposeSchema.schema)
    try sessionB.validateHandshake(hostSchema: ComposeSchema.schema)

    let hostA = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    let hostB = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    try hostA.applyBatchJSON(sessionA.encodeBatchJSON(sessionA.render()))
    try hostB.applyBatchJSON(sessionB.encodeBatchJSON(sessionB.render()))

    func switchNode(in host: NativeHeadlessHost) throws -> NativeNode {
      let row = try XCTUnwrap(host.root)
      XCTAssertEqual(row.kindId, ComposeKindID.row)
      XCTAssertEqual(row.children.count, 2)
      XCTAssertEqual(
        row.children[0].props.first(where: { $0.propId == ComposePropID.text })?.value,
        .string("Notifications")
      )
      XCTAssertEqual(row.children[1].kindId, ComposeKindID.switch)
      return row.children[1]
    }

    func isChecked(in host: NativeHeadlessHost) throws -> Bool {
      let node = try switchNode(in: host)
      return node.props.first(where: { $0.propId == ComposePropID.checked })?.value == .bool(true)
    }

    XCTAssertFalse(try isChecked(in: hostA))
    XCTAssertFalse(try isChecked(in: hostB))

    // Toggle false -> true -> false -> true on sessionA while sessionB stays false.
    for target in [true, false, true] {
      let sw = try switchNode(in: hostA)
      guard case .handler(let tok)? = sw.props.first(where: { $0.propId == ComposePropID.onCheckedChange })?.value else {
        return XCTFail("Missing onCheckedChange handler")
      }
      let ev = hostA.simulateUserEdit(
        nodeId: sw.nodeId,
        propId: ComposePropID.checked,
        handlerToken: tok,
        newValue: .bool(target)
      )
      let (handled, batch) = try sessionA.dispatchEventJSONAndRender(NativeWireJSON.encodeEvent(ev))
      XCTAssertTrue(handled)
      try hostA.applyBatchJSON(sessionA.encodeBatchJSON(batch))
      XCTAssertEqual(try isChecked(in: hostA), target)
    }

    // Re-evaluating sessionA keeps true; sessionB remains isolated at false.
    XCTAssertEqual(sessionA.render().mode, "noop")
    XCTAssertTrue(try isChecked(in: hostA))
    try hostB.applyBatchJSON(sessionB.encodeBatchJSON(sessionB.render()))
    XCTAssertFalse(try isChecked(in: hostB))
  }

  func testNestedSiblingsConditionalKeyedReorderAndAsyncRefreshInComposeView() throws {
    var showLeft = true
    var order = ["alpha", "beta"]
    var leftBinding: SwiftCompose.Binding<Int>?
    var keyedBindings: [String: SwiftCompose.Binding<Int>] = [:]
    let refreshCount = LockedInt()

    let session = ComposeSession {
      SwiftCompose.Column {
        if showLeft {
          ComposeCounterCard("Left", initial: 1) { leftBinding = $0 }
        }
        ComposeCounterCard("Right", initial: 10)
        for item in order {
          ComposeCounterCard(item, initial: 0) { keyedBindings[item] = $0 }.key(item)
        }
      }
    }
    session.onRefreshRequested { refreshCount.increment() }

    let initialRoot = try XCTUnwrap(session.render().root)
    XCTAssertEqual(initialRoot.children.count, 4)

    // Tap Right counter button via wire event.
    let rightRow = initialRoot.children[1]
    let rightButton = rightRow.children[1]
    guard case .handler(let btnTok)? = rightButton.props.first(where: { $0.propId == ComposePropID.onClick })?.value else {
      return XCTFail("Expected Button onClick handler")
    }
    let (handled, _) = session.dispatchEventAndRender(
      NativeHostEvent(sessionEpoch: 1, nodeId: rightButton.nodeId, propId: ComposePropID.onClick, handlerToken: btnTok)
    )
    XCTAssertTrue(handled)
    XCTAssertEqual(refreshCount.value, 0)

    // Mutate Left & keyed rows via bindings (coalesced into 1 async refresh).
    let oldLeft = try XCTUnwrap(leftBinding)
    oldLeft.wrappedValue = 5
    keyedBindings["alpha"]?.wrappedValue = 11
    keyedBindings["beta"]?.wrappedValue = 22
    XCTAssertEqual(refreshCount.value, 1)

    _ = session.renderIfNeeded()
    XCTAssertEqual(
      session.currentRoot?.children[0].children[0].props.first(where: { $0.propId == ComposePropID.text })?.value,
      .string("Left: 5")
    )
    XCTAssertEqual(
      session.currentRoot?.children[1].children[0].props.first(where: { $0.propId == ComposePropID.text })?.value,
      .string("Right: 11")
    )

    // Hide Left, reorder keyed rows -> Right keeps 11, alpha/beta keep 11/22.
    showLeft = false
    order = ["beta", "alpha"]
    _ = session.render()
    let afterReorder = try XCTUnwrap(session.currentRoot)
    XCTAssertEqual(afterReorder.children.count, 3)
    XCTAssertEqual(
      afterReorder.children[0].children[0].props.first(where: { $0.propId == ComposePropID.text })?.value,
      .string("Right: 11")
    )
    XCTAssertEqual(
      afterReorder.children[1].children[0].props.first(where: { $0.propId == ComposePropID.text })?.value,
      .string("beta: 22")
    )
    XCTAssertEqual(
      afterReorder.children[2].children[0].props.first(where: { $0.propId == ComposePropID.text })?.value,
      .string("alpha: 11")
    )

    // Remount Left -> fresh initial 1; stale oldLeft binding cannot overwrite it!
    showLeft = true
    _ = session.render()
    oldLeft.wrappedValue = 999
    _ = session.render()
    XCTAssertEqual(
      session.currentRoot?.children[0].children[0].props.first(where: { $0.propId == ComposePropID.text })?.value,
      .string("Left: 1")
    )
  }

  func testComposeSessionDiagnosesMultipleRootNodes() {
    let session = ComposeSession { ComposeMultiRootBadView() }
    let batch = session.render()
    XCTAssertEqual(batch.mode, "noop")
    XCTAssertNil(batch.root)
    XCTAssertTrue(session.terminated)
    XCTAssertEqual(session.terminationError, .multipleRootNodes(count: 2))
    XCTAssertEqual(session.lastRenderDiagnostics, [.multipleRootNodes(count: 2)])
  }
}
