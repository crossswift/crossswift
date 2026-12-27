import CrossUIBridge
import CrossUICore
import Dispatch
import Foundation
import SwiftCompose
import XCTest

private final class IsolationLockedBox<Value>: @unchecked Sendable {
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

private final class DeinitTriggeringPayload: @unchecked Sendable {
  private let onDeinit: @Sendable () -> Void

  init(onDeinit: @escaping @Sendable () -> Void) {
    self.onDeinit = onDeinit
  }

  deinit {
    onDeinit()
  }
}

final class SwiftComposeStateIsolationTests: XCTestCase {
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
      .filter { $0.kindId == ComposeKindID.text }
      .compactMap { node in
        for prop in node.props where prop.propId == ComposePropID.text {
          if case .string(let s) = prop.value { return s }
        }
        return nil
      }
  }

  private func button(label: String, in root: NativeNode, occurrence: Int = 0) throws -> NativeNode {
    let matches = allNodes(in: root).filter { node in
      node.kindId == ComposeKindID.button
        && node.children.contains { child in
          child.kindId == ComposeKindID.text
            && child.props.contains { $0.propId == ComposePropID.text && $0.value == .string(label) }
        }
    }
    XCTAssertTrue(
      matches.indices.contains(occurrence),
      "Missing Compose button '\(label)' at occurrence \(occurrence); found \(matches.count)"
    )
    return matches[occurrence]
  }

  private func clickEvent(
    session: ComposeSession,
    buttonNode: NativeNode
  ) throws -> NativeHostEvent {
    let token = try XCTUnwrap(
      buttonNode.props.first(where: { $0.propId == ComposePropID.onClick }).flatMap { prop -> UInt64? in
        if case .handler(let tok) = prop.value { return tok }
        return nil
      }
    )
    return NativeHostEvent(
      sessionEpoch: session.sessionEpoch,
      nodeId: buttonNode.nodeId,
      propId: ComposePropID.onClick,
      handlerToken: token
    )
  }

  @discardableResult
  private func clickButton(
    label: String,
    occurrence: Int = 0,
    session: ComposeSession,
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

  private func mount(session: ComposeSession, host: NativeHeadlessHost) throws -> NativeNode {
    try session.validateHandshake(hostSchema: host.hostSchema)
    let batch = session.render(forceFull: true)
    try host.applyBatchJSON(session.encodeBatchJSON(batch))
    return try XCTUnwrap(host.root)
  }

  // MARK: - Fixtures

  private struct SharedCounterView: SwiftCompose.View {
    let tag: String
    @SwiftCompose.State var count: Int = 0

    var body: some SwiftCompose.View {
      Column {
        Text("\(tag):\(count)")
        Button("inc:\(tag)") {
          count += 1
        }
      }
    }
  }

  private struct ProbeView: SwiftCompose.View {
    let tag: String
    let onRender: (SwiftCompose.Binding<Int>, @escaping () -> Void) -> Void
    @SwiftCompose.State var count: Int = 0

    var body: some SwiftCompose.View {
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

  func testSharedStatefulViewAcrossTwoRootsIsolatesEventsAndState() throws {
    let shared = SharedCounterView(tag: "shared")
    let sessionA = ComposeSession { shared }
    let sessionB = ComposeSession { shared }
    let hostA = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    let hostB = NativeHeadlessHost(hostSchema: ComposeSchema.schema)

    let rootA0 = try mount(session: sessionA, host: hostA)
    let rootB0 = try mount(session: sessionB, host: hostB)
    XCTAssertTrue(texts(in: rootA0).contains("shared:0"))
    XCTAssertTrue(texts(in: rootB0).contains("shared:0"))

    let (_, batchA1, rootA1) = try clickButton(label: "inc:shared", session: sessionA, host: hostA)
    XCTAssertEqual(batchA1.mode, NativeCommitMode.delta.rawValue)
    XCTAssertTrue(texts(in: rootA1).contains("shared:1"))
    XCTAssertFalse(sessionB.hasPendingRefresh)
    XCTAssertEqual(sessionB.render().mode, NativeCommitMode.noop.rawValue)
    XCTAssertTrue(texts(in: try XCTUnwrap(hostB.root)).contains("shared:0"))

    let (_, batchB1, rootB1) = try clickButton(label: "inc:shared", session: sessionB, host: hostB)
    XCTAssertEqual(batchB1.mode, NativeCommitMode.delta.rawValue)
    XCTAssertTrue(texts(in: rootB1).contains("shared:1"))
    XCTAssertFalse(sessionA.hasPendingRefresh)
    XCTAssertEqual(sessionA.render().mode, NativeCommitMode.noop.rawValue)
    XCTAssertTrue(texts(in: try XCTUnwrap(hostA.root)).contains("shared:1"))
  }

  func testSavedChildReusedThreeTimesIsolatesSiblingsAndResetsRemount() throws {
    struct ParentWithSavedChild: SwiftCompose.View {
      let savedChild = SharedCounterView(tag: "saved")
      @SwiftCompose.State var parentTick: Int = 0
      @SwiftCompose.State var showThird: Bool = true

      var body: some SwiftCompose.View {
        Column {
          Text("parent:\(parentTick)")
          Button("tick-parent") { parentTick += 1 }
          Button("toggle-third") { showThird.toggle() }
          savedChild
          savedChild
          if showThird {
            savedChild
          }
        }
      }
    }

    let parent = ParentWithSavedChild()
    let session = ComposeSession { parent }
    let host = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    _ = try mount(session: session, host: host)

    _ = try clickButton(label: "inc:saved", occurrence: 0, session: session, host: host)
    _ = try clickButton(label: "inc:saved", occurrence: 1, session: session, host: host)
    _ = try clickButton(label: "inc:saved", occurrence: 1, session: session, host: host)
    _ = try clickButton(label: "inc:saved", occurrence: 2, session: session, host: host)
    _ = try clickButton(label: "inc:saved", occurrence: 2, session: session, host: host)
    let (_, _, afterInc) = try clickButton(label: "inc:saved", occurrence: 2, session: session, host: host)
    XCTAssertEqual(
      texts(in: afterInc).filter { $0.hasPrefix("saved:") },
      ["saved:1", "saved:2", "saved:3"]
    )

    let (_, _, afterTick) = try clickButton(label: "tick-parent", session: session, host: host)
    XCTAssertTrue(texts(in: afterTick).contains("parent:1"))
    XCTAssertEqual(
      texts(in: afterTick).filter { $0.hasPrefix("saved:") },
      ["saved:1", "saved:2", "saved:3"]
    )

    let (_, _, unmounted) = try clickButton(label: "toggle-third", session: session, host: host)
    XCTAssertEqual(
      texts(in: unmounted).filter { $0.hasPrefix("saved:") },
      ["saved:1", "saved:2"]
    )

    let (_, _, remounted) = try clickButton(label: "toggle-third", session: session, host: host)
    XCTAssertEqual(
      texts(in: remounted).filter { $0.hasPrefix("saved:") },
      ["saved:1", "saved:2", "saved:0"]
    )
  }

  func testUnmountAndRemountSavedChildRejectsStaleEventsBindingsAndCallbacks() throws {
    let bindingBox = IsolationLockedBox<SwiftCompose.Binding<Int>?>(nil)
    let callbackBox = IsolationLockedBox<(() -> Void)?>(nil)

    struct RemountHost: SwiftCompose.View {
      let reuseSaved: Bool
      let saved: ProbeView
      let onRender: (SwiftCompose.Binding<Int>, @escaping () -> Void) -> Void
      @SwiftCompose.State var mounted: Bool = true

      var body: some SwiftCompose.View {
        Column {
          Button("toggle") { mounted.toggle() }
          if mounted {
            if reuseSaved {
              saved
            } else {
              ProbeView(tag: "probe", onRender: onRender)
            }
          }
        }
      }
    }

    for reuseSaved in [false, true] {
      bindingBox.set(nil)
      callbackBox.set(nil)
      let onRender: (SwiftCompose.Binding<Int>, @escaping () -> Void) -> Void = { b, cb in
        bindingBox.set(b)
        callbackBox.set(cb)
      }
      let rootView = RemountHost(
        reuseSaved: reuseSaved,
        saved: ProbeView(tag: "probe", onRender: onRender),
        onRender: onRender
      )
      let session = ComposeSession { rootView }
      let host = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
      let refreshes = IsolationLockedBox(0)
      session.setRefreshHandler { refreshes.modify { $0 += 1 } }

      _ = try mount(session: session, host: host)
      _ = try clickButton(label: "inc:probe", session: session, host: host)
      let (_, _, mount1Root) = try clickButton(label: "inc:probe", session: session, host: host)
      XCTAssertTrue(texts(in: mount1Root).contains("probe:2"))

      let oldButton = try button(label: "inc:probe", in: mount1Root)
      let oldEvent = try clickEvent(session: session, buttonNode: oldButton)
      let oldBinding = try XCTUnwrap(bindingBox.get())
      let oldCallback = try XCTUnwrap(callbackBox.get())

      // Unmount and remount at the same structural path.
      _ = try clickButton(label: "toggle", session: session, host: host)
      let (_, _, mount2Root) = try clickButton(label: "toggle", session: session, host: host)
      XCTAssertTrue(texts(in: mount2Root).contains("probe:0"))

      let (_, _, mount2Active) = try clickButton(label: "inc:probe", session: session, host: host)
      XCTAssertTrue(texts(in: mount2Active).contains("probe:1"))

      // Stale event, stale binding, and stale callback must all be inert.
      let (handled, staleBatch) = session.dispatchEventAndRender(oldEvent)
      XCTAssertFalse(handled)
      XCTAssertEqual(staleBatch.mode, NativeCommitMode.noop.rawValue)

      oldBinding.wrappedValue = 99
      oldCallback()
      XCTAssertFalse(session.hasPendingRefresh)
      XCTAssertEqual(refreshes.get(), 0)
      XCTAssertEqual(oldBinding.wrappedValue, 2)
      XCTAssertEqual(session.render().mode, NativeCommitMode.noop.rawValue)
      XCTAssertTrue(texts(in: try XCTUnwrap(host.root)).contains("probe:1"))
    }
  }

  func testCrossThreadSavedClosureAndBindingOnSingleAndSharedViews() throws {
    // 1. Single-mount view: saved closure and Binding both work across threads.
    let singleClosure = IsolationLockedBox<(() -> Void)?>(nil)
    let singleBinding = IsolationLockedBox<SwiftCompose.Binding<Int>?>(nil)

    struct SingleAsyncView: SwiftCompose.View {
      let onCapture: (SwiftCompose.Binding<Int>, @escaping () -> Void) -> Void
      @SwiftCompose.State var count: Int = 0

      var body: some SwiftCompose.View {
        let _ = onCapture($count) { count += 1 }
        Text("single:\(count)")
      }
    }

    let singleView = SingleAsyncView { b, cb in
      singleBinding.set(b)
      singleClosure.set(cb)
    }
    let singleSession = ComposeSession { singleView }
    let singleHost = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    let singleRefreshes = IsolationLockedBox(0)
    singleSession.setRefreshHandler { singleRefreshes.modify { $0 += 1 } }
    _ = try mount(session: singleSession, host: singleHost)

    let cb = try XCTUnwrap(singleClosure.get())
    let b = try XCTUnwrap(singleBinding.get())

    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      cb()
      b.wrappedValue += 4
      group.leave()
    }
    XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
    XCTAssertEqual(singleRefreshes.get(), 1)
    let batch = try XCTUnwrap(singleSession.renderIfNeeded())
    try singleHost.applyBatch(batch)
    XCTAssertEqual(texts(in: try XCTUnwrap(singleHost.root)), ["single:5"])

    // 2. Shared view across two roots: $count captured in body or inside a button handler
    // mutates only its owning root from background threads.
    let handlerCapturedA = IsolationLockedBox<SwiftCompose.Binding<Int>?>(nil)
    let handlerCapturedB = IsolationLockedBox<SwiftCompose.Binding<Int>?>(nil)

    struct AsyncSharedView: SwiftCompose.View {
      @SwiftCompose.State var count: Int = 0
      let onCaptureFromEvent: (SwiftCompose.Binding<Int>) -> Void

      var body: some SwiftCompose.View {
        Column {
          Text("val:\(count)")
          Button("capture") {
            onCaptureFromEvent($count)
          }
        }
      }
    }

    let activeSink = IsolationLockedBox<(SwiftCompose.Binding<Int>) -> Void>({ _ in })
    let shared = AsyncSharedView { binding in
      activeSink.get()(binding)
    }
    let sessionA = ComposeSession { shared }
    let sessionB = ComposeSession { shared }
    let hostA = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    let hostB = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    _ = try mount(session: sessionA, host: hostA)
    _ = try mount(session: sessionB, host: hostB)

    activeSink.set { handlerCapturedA.set($0) }
    _ = try clickButton(label: "capture", session: sessionA, host: hostA)
    activeSink.set { handlerCapturedB.set($0) }
    _ = try clickButton(label: "capture", session: sessionB, host: hostB)

    let bindingA = try XCTUnwrap(handlerCapturedA.get())
    let bindingB = try XCTUnwrap(handlerCapturedB.get())

    let bgGroup = DispatchGroup()
    bgGroup.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      bindingA.wrappedValue = 11
      bgGroup.leave()
    }
    bgGroup.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      bindingB.wrappedValue = 22
      bgGroup.leave()
    }
    XCTAssertEqual(bgGroup.wait(timeout: .now() + 5), .success)

    if let batchA = sessionA.renderIfNeeded() { try hostA.applyBatch(batchA) }
    if let batchB = sessionB.renderIfNeeded() { try hostB.applyBatch(batchB) }
    XCTAssertTrue(texts(in: try XCTUnwrap(hostA.root)).contains("val:11"))
    XCTAssertTrue(texts(in: try XCTUnwrap(hostB.root)).contains("val:22"))
  }

  func testSharedParentPassingClosureToChildAcrossTwoRoots() throws {
    struct ChildView: SwiftCompose.View {
      let onParentBump: () -> Void
      @SwiftCompose.State var local: Int = 0

      var body: some SwiftCompose.View {
        Column {
          Text("local:\(local)")
          Button("bump-both") {
            local += 1
            onParentBump()
          }
        }
      }
    }

    struct SharedParent: SwiftCompose.View {
      @SwiftCompose.State var total: Int = 0

      var body: some SwiftCompose.View {
        Column {
          Text("total:\(total)")
          ChildView { total += 1 }
        }
      }
    }

    let sharedParent = SharedParent()
    let sessionA = ComposeSession { sharedParent }
    let sessionB = ComposeSession { sharedParent }
    let hostA = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    let hostB = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    _ = try mount(session: sessionA, host: hostA)
    _ = try mount(session: sessionB, host: hostB)

    let (_, _, rootA1) = try clickButton(label: "bump-both", session: sessionA, host: hostA)
    XCTAssertTrue(texts(in: rootA1).contains("total:1"))
    XCTAssertTrue(texts(in: rootA1).contains("local:1"))
    XCTAssertFalse(sessionB.hasPendingRefresh)
    XCTAssertTrue(texts(in: try XCTUnwrap(hostB.root)).contains("total:0"))
    XCTAssertTrue(texts(in: try XCTUnwrap(hostB.root)).contains("local:0"))

    let (_, _, rootB1) = try clickButton(label: "bump-both", session: sessionB, host: hostB)
    XCTAssertTrue(texts(in: rootB1).contains("total:1"))
    XCTAssertTrue(texts(in: rootB1).contains("local:1"))
    XCTAssertTrue(texts(in: try XCTUnwrap(hostA.root)).contains("total:1"))
  }

  func testDeinitReentrancyDuringStatePruningDoesNotDeadlock() throws {
    let siblingBinding = IsolationLockedBox<SwiftCompose.Binding<Int>?>(nil)

    struct ChildWithDeinitState: SwiftCompose.View {
      @SwiftCompose.State var payload: DeinitTriggeringPayload

      init(onDeinit: @escaping @Sendable () -> Void) {
        self._payload = SwiftCompose.State(wrappedValue: DeinitTriggeringPayload(onDeinit: onDeinit))
      }

      var body: some SwiftCompose.View {
        let _ = payload
        Text("payload-alive")
      }
    }

    struct DeinitHost: SwiftCompose.View {
      @SwiftCompose.State var showChild: Bool = true
      @SwiftCompose.State var observedDeinitCount: Int = 0
      let onBindCount: (SwiftCompose.Binding<Int>) -> Void
      let onChildDeinit: @Sendable () -> Void

      var body: some SwiftCompose.View {
        let _ = onBindCount($observedDeinitCount)
        Column {
          Text("deinits:\(observedDeinitCount)")
          Button("hide") { showChild = false }
          if showChild {
            ChildWithDeinitState(onDeinit: onChildDeinit)
          }
        }
      }
    }

    let session = ComposeSession {
      DeinitHost(
        onBindCount: { siblingBinding.set($0) },
        onChildDeinit: { siblingBinding.get()?.wrappedValue += 1 }
      )
    }
    let host = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    _ = try mount(session: session, host: host)

    // Unmounting ChildWithDeinitState prunes its slot in commitPass() and triggers
    // DeinitTriggeringPayload.deinit, which synchronously writes to `observedDeinitCount`
    // in the same NativeStateStore without deadlocking.
    _ = try clickButton(label: "hide", session: session, host: host)
    if let followUp = session.renderIfNeeded() {
      try host.applyBatch(followUp)
    }
    XCTAssertTrue(texts(in: try XCTUnwrap(host.root)).contains("deinits:1"))
  }

  func testComponentPathConcurrentDeinitAndRemountStress() throws {
    let bindingBox = IsolationLockedBox<SwiftCompose.Binding<Int>?>(nil)

    struct TransientCounter: SwiftCompose.View {
      let onBind: (SwiftCompose.Binding<Int>) -> Void
      @SwiftCompose.State var count: Int = 0

      var body: some SwiftCompose.View {
        let _ = onBind($count)
        Column {
          Text("c:\(count)")
          Button("inc") { count += 1 }
        }
      }
    }

    struct ToggleRoot: SwiftCompose.View {
      let onBind: (SwiftCompose.Binding<Int>) -> Void
      @SwiftCompose.State var visible: Bool = true

      var body: some SwiftCompose.View {
        Column {
          Button("flip") { visible.toggle() }
          if visible {
            TransientCounter(onBind: onBind)
          }
        }
      }
    }

    let session = ComposeSession { ToggleRoot { bindingBox.set($0) } }
    let host = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    _ = try mount(session: session, host: host)

    let releaseGroup = DispatchGroup()
    let bgQueue = DispatchQueue.global(qos: .userInitiated)

    for _ in 0..<80 {
      // Capture binding (retaining the current ComponentPath), increment it, then unmount
      // and release the old binding concurrently from a background thread while remounting.
      let oldBinding = try XCTUnwrap(bindingBox.get())
      _ = try clickButton(label: "inc", session: session, host: host)
      _ = try clickButton(label: "flip", session: session, host: host)

      releaseGroup.enter()
      bgQueue.async {
        _ = oldBinding.wrappedValue
        releaseGroup.leave()
      }

      let (_, _, remountedRoot) = try clickButton(label: "flip", session: session, host: host)
      XCTAssertTrue(texts(in: remountedRoot).contains("c:0"))
      let (_, _, bumpedRoot) = try clickButton(label: "inc", session: session, host: host)
      XCTAssertTrue(texts(in: bumpedRoot).contains("c:1"))
    }

    XCTAssertEqual(releaseGroup.wait(timeout: .now() + 10), .success)
    // Verify the final live slot still retains its state across a fresh render pass.
    XCTAssertEqual(session.render().mode, NativeCommitMode.noop.rawValue)
    XCTAssertTrue(texts(in: try XCTUnwrap(host.root)).contains("c:1"))
  }
}
