import CrossUICore
import SwiftArkUI
import XCTest

private final class LockedInt: @unchecked Sendable {
  private let lock = CoreLock()
  private var _value = 0
  var value: Int { lock.withLock { _value } }
  func increment() { lock.withLock { _value += 1 } }
}

// MARK: - DazzUIMobile-Toggle parity fixtures using SwiftArkUI.View/ViewBuilder/State/Binding

private struct ArkUIToggleView: SwiftArkUI.View {
  let title: String
  @SwiftArkUI.Binding var isOn: Bool

  init(_ title: String, isOn: SwiftArkUI.Binding<Bool>) {
    self.title = title
    self._isOn = isOn
  }

  var body: some SwiftArkUI.View {
    SwiftArkUI.Row(alignItems: .center, modifier: .empty.widthPercent(100)) {
      SwiftArkUI.Text(title, modifier: .empty.weight(1))
      SwiftArkUI.Toggle(isOn: isOn) { isOn = $0 }
    }
  }
}

private struct ArkUINotificationSetting: SwiftArkUI.View {
  @SwiftArkUI.Binding var isOn: Bool

  @SwiftArkUI.ViewBuilder
  var body: some SwiftArkUI.View {
    ArkUIToggleView("Notifications", isOn: $isOn)
  }
}

private struct ArkUIToggleContentView: SwiftArkUI.View {
  @SwiftArkUI.State private var enabled = false

  var body: some SwiftArkUI.View {
    ArkUINotificationSetting(isOn: $enabled)
  }
}

// MARK: - Nested, Sibling, Conditional & Keyed State Fixtures

private struct ArkUICounterCard: SwiftArkUI.View {
  let label: String
  @SwiftArkUI.State private var count: Int
  let onBind: ((SwiftArkUI.Binding<Int>) -> Void)?

  init(_ label: String, initial: Int = 0, onBind: ((SwiftArkUI.Binding<Int>) -> Void)? = nil) {
    self.label = label
    self._count = SwiftArkUI.State(wrappedValue: initial)
    self.onBind = onBind
  }

  var body: some SwiftArkUI.View {
    let _ = onBind?($count)
    SwiftArkUI.Row {
      SwiftArkUI.Text("\(label): \(count)")
      SwiftArkUI.Button("Inc") { count += 1 }
    }
  }
}

private struct ArkUIMultiRootBadView: SwiftArkUI.View {
  var body: some SwiftArkUI.View {
    SwiftArkUI.Text("First")
    SwiftArkUI.Text("Second")
  }
}

final class SwiftArkUIViewAndStateTests: XCTestCase {
  func testDazzUITogglePrototypeRoundTripAndSessionIsolation() throws {
    let sessionA = ArkUISession { ArkUIToggleContentView() }
    let sessionB = ArkUISession { ArkUIToggleContentView() }
    try sessionA.validateHandshake(hostSchema: ArkUISchema.schema)
    try sessionB.validateHandshake(hostSchema: ArkUISchema.schema)

    let hostA = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    let hostB = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    try hostA.applyBatchJSON(sessionA.encodeBatchJSON(sessionA.render()))
    try hostB.applyBatchJSON(sessionB.encodeBatchJSON(sessionB.render()))

    func toggleNode(in host: NativeHeadlessHost) throws -> NativeNode {
      let row = try XCTUnwrap(host.root)
      XCTAssertEqual(row.kindId, ArkUIKindID.row)
      XCTAssertEqual(row.children.count, 2)
      XCTAssertEqual(
        row.children[0].props.first(where: { $0.propId == ArkUIPropID.content })?.value,
        .string("Notifications")
      )
      XCTAssertEqual(row.children[1].kindId, ArkUIKindID.toggle)
      return row.children[1]
    }

    func isOn(in host: NativeHeadlessHost) throws -> Bool {
      let node = try toggleNode(in: host)
      return node.props.first(where: { $0.propId == ArkUIPropID.isOn })?.value == .bool(true)
    }

    XCTAssertFalse(try isOn(in: hostA))
    XCTAssertFalse(try isOn(in: hostB))

    // Toggle false -> true -> false -> true on sessionA while sessionB stays false.
    for target in [true, false, true] {
      let toggle = try toggleNode(in: hostA)
      guard case .handler(let tok)? = toggle.props.first(where: { $0.propId == ArkUIPropID.onChange })?.value else {
        return XCTFail("Missing onChange handler")
      }
      let ev = hostA.simulateUserEdit(
        nodeId: toggle.nodeId,
        propId: ArkUIPropID.isOn,
        handlerToken: tok,
        newValue: .bool(target)
      )
      let (handled, batch) = try sessionA.dispatchEventJSONAndRender(NativeWireJSON.encodeEvent(ev))
      XCTAssertTrue(handled)
      try hostA.applyBatchJSON(sessionA.encodeBatchJSON(batch))
      XCTAssertEqual(try isOn(in: hostA), target)
    }

    XCTAssertEqual(sessionA.render().mode, "noop")
    XCTAssertTrue(try isOn(in: hostA))
    try hostB.applyBatchJSON(sessionB.encodeBatchJSON(sessionB.render()))
    XCTAssertFalse(try isOn(in: hostB))
  }

  func testNestedSiblingsConditionalKeyedReorderAndAsyncRefreshInArkUIView() throws {
    var showLeft = true
    var order = ["alpha", "beta"]
    var leftBinding: SwiftArkUI.Binding<Int>?
    var keyedBindings: [String: SwiftArkUI.Binding<Int>] = [:]
    let refreshCount = LockedInt()

    let session = ArkUISession {
      SwiftArkUI.Column {
        if showLeft {
          ArkUICounterCard("Left", initial: 1) { leftBinding = $0 }
        }
        ArkUICounterCard("Right", initial: 10)
        for item in order {
          ArkUICounterCard(item, initial: 0) { keyedBindings[item] = $0 }.key(item)
        }
      }
    }
    session.onRefreshRequested { refreshCount.increment() }

    let initialRoot = try XCTUnwrap(session.render().root)
    XCTAssertEqual(initialRoot.children.count, 4)

    let rightRow = initialRoot.children[1]
    let rightButton = rightRow.children[1]
    guard case .handler(let btnTok)? = rightButton.props.first(where: { $0.propId == ArkUIPropID.onClick })?.value else {
      return XCTFail("Expected Button onClick handler")
    }
    let (handled, _) = session.dispatchEventAndRender(
      NativeHostEvent(sessionEpoch: 1, nodeId: rightButton.nodeId, propId: ArkUIPropID.onClick, handlerToken: btnTok)
    )
    XCTAssertTrue(handled)
    XCTAssertEqual(refreshCount.value, 0)

    let oldLeft = try XCTUnwrap(leftBinding)
    oldLeft.wrappedValue = 5
    keyedBindings["alpha"]?.wrappedValue = 11
    keyedBindings["beta"]?.wrappedValue = 22
    XCTAssertEqual(refreshCount.value, 1)

    _ = session.renderIfNeeded()
    XCTAssertEqual(
      session.currentRoot?.children[0].children[0].props.first(where: { $0.propId == ArkUIPropID.content })?.value,
      .string("Left: 5")
    )
    XCTAssertEqual(
      session.currentRoot?.children[1].children[0].props.first(where: { $0.propId == ArkUIPropID.content })?.value,
      .string("Right: 11")
    )

    showLeft = false
    order = ["beta", "alpha"]
    _ = session.render()
    let afterReorder = try XCTUnwrap(session.currentRoot)
    XCTAssertEqual(afterReorder.children.count, 3)
    XCTAssertEqual(
      afterReorder.children[0].children[0].props.first(where: { $0.propId == ArkUIPropID.content })?.value,
      .string("Right: 11")
    )
    XCTAssertEqual(
      afterReorder.children[1].children[0].props.first(where: { $0.propId == ArkUIPropID.content })?.value,
      .string("beta: 22")
    )
    XCTAssertEqual(
      afterReorder.children[2].children[0].props.first(where: { $0.propId == ArkUIPropID.content })?.value,
      .string("alpha: 11")
    )

    showLeft = true
    _ = session.render()
    oldLeft.wrappedValue = 999
    _ = session.render()
    XCTAssertEqual(
      session.currentRoot?.children[0].children[0].props.first(where: { $0.propId == ArkUIPropID.content })?.value,
      .string("Left: 1")
    )
  }

  func testArkUISessionDiagnosesMultipleRootNodes() {
    let session = ArkUISession { ArkUIMultiRootBadView() }
    let batch = session.render()
    XCTAssertEqual(batch.mode, "noop")
    XCTAssertNil(batch.root)
    XCTAssertTrue(session.terminated)
    XCTAssertEqual(session.terminationError, .multipleRootNodes(count: 2))
    XCTAssertEqual(session.lastRenderDiagnostics, [.multipleRootNodes(count: 2)])
  }
}
