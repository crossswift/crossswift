import CrossUIBridge
import CrossUICore
import Dispatch
import Foundation
import SwiftArkUI
import XCTest

private final class ArkIsolationLockedBox<Value>: @unchecked Sendable {
  private let lock = NSLock()
  private var storage: Value

  init(_ value: Value) {
    self.storage = value
  }

  func get() -> Value {
    lock.lock()
    defer { lock.unlock() }
    return storage
  }

  func set(_ value: Value) {
    lock.lock()
    storage = value
    lock.unlock()
  }

  @discardableResult
  func modify<R>(_ transform: (inout Value) -> R) -> R {
    lock.lock()
    defer { lock.unlock() }
    return transform(&storage)
  }
}

final class SwiftArkUIStateIsolationTests: XCTestCase {
  // MARK: - Helpers

  private func allNodes(in root: NativeNode) -> [NativeNode] {
    var out: [NativeNode] = [root]
    for slot in root.slots {
      for child in slot.children {
        out.append(contentsOf: allNodes(in: child))
      }
    }
    for child in root.children {
      out.append(contentsOf: allNodes(in: child))
    }
    return out
  }

  private func texts(in root: NativeNode) -> [String] {
    allNodes(in: root)
      .filter { $0.kindId == ArkUIKindID.text }
      .compactMap { node in
        for prop in node.props where prop.propId == ArkUIPropID.content {
          if case .string(let s) = prop.value { return s }
        }
        return nil
      }
  }

  private func button(label: String, in root: NativeNode, occurrence: Int = 0) throws -> NativeNode {
    let matches = allNodes(in: root).filter { node in
      node.kindId == ArkUIKindID.button
        && node.props.contains { $0.propId == ArkUIPropID.label && $0.value == .string(label) }
    }
    XCTAssertTrue(
      matches.indices.contains(occurrence),
      "Missing ArkUI button '\(label)' at occurrence \(occurrence); found \(matches.count)"
    )
    return matches[occurrence]
  }

  private func clickEvent(session: ArkUISession, buttonNode: NativeNode) throws -> NativeHostEvent {
    let token = try XCTUnwrap(
      buttonNode.props.first(where: { $0.propId == ArkUIPropID.onClick }).flatMap { prop -> UInt64? in
        if case .handler(let tok) = prop.value { return tok }
        return nil
      }
    )
    return NativeHostEvent(
      sessionEpoch: session.sessionEpoch,
      nodeId: buttonNode.nodeId,
      propId: ArkUIPropID.onClick,
      handlerToken: token
    )
  }

  @discardableResult
  private func clickButton(
    label: String,
    occurrence: Int = 0,
    session: ArkUISession,
    host: NativeHeadlessHost
  ) throws -> (handled: Bool, batch: NativeCommitBatch, root: NativeNode) {
    let current = try XCTUnwrap(host.root)
    let btn = try button(label: label, in: current, occurrence: occurrence)
    let event = try clickEvent(session: session, buttonNode: btn)
    let (handled, batch) = try session.dispatchEventJSONAndRender(NativeWireJSON.encodeEvent(event))
    XCTAssertTrue(handled)
    try host.applyBatchJSON(session.encodeBatchJSON(batch))
    let updated = try XCTUnwrap(host.root)
    XCTAssertEqual(updated, session.currentRoot)
    return (handled, batch, updated)
  }

  private func mount(session: ArkUISession, host: NativeHeadlessHost) throws -> NativeNode {
    try session.validateHandshake(hostSchema: host.hostSchema)
    let batch = session.render(forceFull: true)
    try host.applyBatchJSON(session.encodeBatchJSON(batch))
    return try XCTUnwrap(host.root)
  }

  // MARK: - Fixtures

  private struct SharedArkCounter: SwiftArkUI.View {
    let tag: String
    @SwiftArkUI.State var count: Int = 0

    var body: some SwiftArkUI.View {
      Column {
        Text("\(tag):\(count)")
        Button("inc:\(tag)") {
          count += 1
        }
      }
    }
  }

  private struct ArkProbeView: SwiftArkUI.View {
    let tag: String
    let onRender: (SwiftArkUI.Binding<Int>, @escaping () -> Void) -> Void
    @SwiftArkUI.State var count: Int = 0

    var body: some SwiftArkUI.View {
      let binding = $count
      let callback: () -> Void = { count += 10 }
      let _ = onRender(binding, callback)
      Column {
        Text("\(tag):\(count)")
        Button("inc:\(tag)") {
          count += 1
        }
      }
    }
  }

  // MARK: - Tests

  func testSharedStatefulViewReusedAcrossTwoArkUIRoots() throws {
    let shared = SharedArkCounter(tag: "shared")
    let sessionA = ArkUISession { shared }
    let sessionB = ArkUISession { shared }
    let hostA = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    let hostB = NativeHeadlessHost(hostSchema: ArkUISchema.schema)

    let rootA0 = try mount(session: sessionA, host: hostA)
    let rootB0 = try mount(session: sessionB, host: hostB)
    XCTAssertTrue(texts(in: rootA0).contains("shared:0"))
    XCTAssertTrue(texts(in: rootB0).contains("shared:0"))

    let (_, _, rootA1) = try clickButton(label: "inc:shared", session: sessionA, host: hostA)
    XCTAssertTrue(texts(in: rootA1).contains("shared:1"))
    XCTAssertFalse(sessionB.hasPendingRefresh)
    XCTAssertEqual(sessionB.render().mode, NativeCommitMode.noop.rawValue)
    XCTAssertTrue(texts(in: try XCTUnwrap(hostB.root)).contains("shared:0"))

    let (_, _, rootB1) = try clickButton(label: "inc:shared", session: sessionB, host: hostB)
    XCTAssertTrue(texts(in: rootB1).contains("shared:1"))
    XCTAssertFalse(sessionA.hasPendingRefresh)
    XCTAssertEqual(sessionA.render().mode, NativeCommitMode.noop.rawValue)
    XCTAssertTrue(texts(in: try XCTUnwrap(hostA.root)).contains("shared:1"))
  }

  func testSavedChildReusedAcrossSiblingsAndRemountResetsCleanly() throws {
    struct ParentRoot: SwiftArkUI.View {
      let saved = SharedArkCounter(tag: "saved")
      @SwiftArkUI.State var showSecondSaved: Bool = true

      var body: some SwiftArkUI.View {
        Column {
          Button("toggle-saved") { showSecondSaved.toggle() }
          saved
          if showSecondSaved {
            saved
          }
          SharedArkCounter(tag: "sib-a")
          SharedArkCounter(tag: "sib-b")
        }
      }
    }

    let session = ArkUISession { ParentRoot() }
    let host = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    _ = try mount(session: session, host: host)

    _ = try clickButton(label: "inc:saved", occurrence: 0, session: session, host: host)
    _ = try clickButton(label: "inc:saved", occurrence: 1, session: session, host: host)
    _ = try clickButton(label: "inc:saved", occurrence: 1, session: session, host: host)
    _ = try clickButton(label: "inc:sib-a", session: session, host: host)
    let (_, _, midRoot) = try clickButton(label: "inc:sib-b", session: session, host: host)
    XCTAssertEqual(texts(in: midRoot), ["saved:1", "saved:2", "sib-a:1", "sib-b:1"])

    _ = try clickButton(label: "toggle-saved", session: session, host: host)
    let (_, _, remountRoot) = try clickButton(label: "toggle-saved", session: session, host: host)
    XCTAssertEqual(texts(in: remountRoot), ["saved:1", "saved:0", "sib-a:1", "sib-b:1"])
  }

  func testUnmountRemountSavedChildRejectsStaleEventBindingAndCallback() throws {
    let bindingBox = ArkIsolationLockedBox<SwiftArkUI.Binding<Int>?>(nil)
    let callbackBox = ArkIsolationLockedBox<(() -> Void)?>(nil)

    struct RemountRoot: SwiftArkUI.View {
      let saved: ArkProbeView
      @SwiftArkUI.State var mounted: Bool = true

      var body: some SwiftArkUI.View {
        Column {
          Button("toggle") { mounted.toggle() }
          if mounted {
            saved
          }
        }
      }
    }

    let saved = ArkProbeView(tag: "probe") { b, cb in
      bindingBox.set(b)
      callbackBox.set(cb)
    }
    let session = ArkUISession { RemountRoot(saved: saved) }
    let host = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    let refreshes = ArkIsolationLockedBox(0)
    session.setRefreshHandler { refreshes.modify { $0 += 1 } }

    _ = try mount(session: session, host: host)
    let (_, _, mount1) = try clickButton(label: "inc:probe", session: session, host: host)
    XCTAssertEqual(texts(in: mount1), ["probe:1"])

    let oldButton = try button(label: "inc:probe", in: mount1)
    let oldEvent = try clickEvent(session: session, buttonNode: oldButton)
    let oldBinding = try XCTUnwrap(bindingBox.get())
    let oldCallback = try XCTUnwrap(callbackBox.get())

    _ = try clickButton(label: "toggle", session: session, host: host)
    let (_, _, mount2) = try clickButton(label: "toggle", session: session, host: host)
    XCTAssertEqual(texts(in: mount2), ["probe:0"])

    let (_, _, mount2Active) = try clickButton(label: "inc:probe", session: session, host: host)
    XCTAssertEqual(texts(in: mount2Active), ["probe:1"])

    let (handled, staleBatch) = session.dispatchEventAndRender(oldEvent)
    XCTAssertFalse(handled)
    XCTAssertEqual(staleBatch.mode, NativeCommitMode.noop.rawValue)

    oldBinding.wrappedValue = 42
    oldCallback()
    XCTAssertFalse(session.hasPendingRefresh)
    XCTAssertEqual(refreshes.get(), 0)
    XCTAssertEqual(oldBinding.wrappedValue, 1)
    XCTAssertEqual(session.render().mode, NativeCommitMode.noop.rawValue)
    XCTAssertEqual(texts(in: try XCTUnwrap(host.root)), ["probe:1"])
  }

  func testCrossThreadBindingFromSharedArkUIRoots() throws {
    let bindingA = ArkIsolationLockedBox<SwiftArkUI.Binding<Int>?>(nil)
    let bindingB = ArkIsolationLockedBox<SwiftArkUI.Binding<Int>?>(nil)
    let sink = ArkIsolationLockedBox<(SwiftArkUI.Binding<Int>) -> Void>({ _ in })

    struct SharedBindable: SwiftArkUI.View {
      @SwiftArkUI.State var value: Int = 0
      let report: (SwiftArkUI.Binding<Int>) -> Void

      var body: some SwiftArkUI.View {
        let _ = report($value)
        Text("ark:\(value)")
      }
    }

    let shared = SharedBindable { sink.get()($0) }
    let sessionA = ArkUISession { shared }
    let sessionB = ArkUISession { shared }
    let hostA = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    let hostB = NativeHeadlessHost(hostSchema: ArkUISchema.schema)

    sink.set { bindingA.set($0) }
    _ = try mount(session: sessionA, host: hostA)
    sink.set { bindingB.set($0) }
    _ = try mount(session: sessionB, host: hostB)
    sink.set { _ in }

    let bA = try XCTUnwrap(bindingA.get())
    let bB = try XCTUnwrap(bindingB.get())

    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      bA.wrappedValue = 33
      group.leave()
    }
    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      bB.wrappedValue = 44
      group.leave()
    }
    XCTAssertEqual(group.wait(timeout: .now() + 5), .success)

    if let batchA = sessionA.renderIfNeeded() { try hostA.applyBatch(batchA) }
    if let batchB = sessionB.renderIfNeeded() { try hostB.applyBatch(batchB) }
    XCTAssertEqual(texts(in: try XCTUnwrap(hostA.root)), ["ark:33"])
    XCTAssertEqual(texts(in: try XCTUnwrap(hostB.root)), ["ark:44"])
  }
}
