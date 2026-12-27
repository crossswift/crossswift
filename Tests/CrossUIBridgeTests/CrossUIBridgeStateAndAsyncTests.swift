import CrossUIBridge
import CrossUICore
import Dispatch
import XCTest

private final class AtomicCounter: @unchecked Sendable {
  private let lock = CoreLock()
  private var _value = 0

  var value: Int {
    lock.withLock { _value }
  }

  func increment() {
    lock.withLock { _value += 1 }
  }

  func reset() {
    lock.withLock { _value = 0 }
  }
}

private final class AtomicBox<T>: @unchecked Sendable {
  private let lock = CoreLock()
  private var _value: T

  init(_ value: T) {
    self._value = value
  }

  var value: T {
    get { lock.withLock { _value } }
    set { lock.withLock { _value = newValue } }
  }
}

private struct CounterComponent: BridgeElement {
  @State var count: Int
  let onBind: ((Binding<Int>) -> Void)?

  init(initial: Int = 0, onBind: ((Binding<Int>) -> Void)? = nil) {
    self._count = State(wrappedValue: initial)
    self.onBind = onBind
  }

  func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withComponent(self) {
      onBind?($count)
      return [
        builder.emitNode(
          kindId: 10,
          buildProps: { nodeId, b in
            let token = b.registerHandler(nodeId: nodeId, propId: 2) { _ in
              count += 1
            }
            return [
              NativeProp(propId: 1, value: .int(count)),
              NativeProp(propId: 2, value: .handler(token)),
            ]
          }
        )
      ]
    }
  }
}

private struct MaybeEmittingComponent: BridgeElement {
  @State var value: Int = 5
  let emitCount: Int
  let onBind: (Binding<Int>) -> Void

  func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withComponent(self) {
      onBind($value)
      guard emitCount > 0 else { return [] }
      return (0..<emitCount).map { idx in
        builder.emitNode(
          kindId: 20,
          props: [NativeProp(propId: 1, value: .int(value + idx))]
        )
      }
    }
  }
}

private struct NestedParentComponent: BridgeElement {
  @State var parentValue: Int = 10
  let onBindParent: (Binding<Int>) -> Void
  let onBindChild: (Binding<Int>) -> Void

  func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withComponent(self) {
      onBindParent($parentValue)
      let child = CounterComponent(initial: 20, onBind: onBindChild)
      return [
        builder.emitNode(
          kindId: 1,
          props: [NativeProp(propId: 1, value: .int(parentValue))],
          buildChildren: {
            child.emit(into: builder)
          }
        )
      ]
    }
  }
}

final class CrossUIBridgeStateAndAsyncTests: XCTestCase {
  private let testSchema = BridgeSchema(
    toolkitId: "test-state-toolkit",
    schemaVersion: 1,
    schemaHash: "sha256:state-tests"
  )

  func testNestedChildAndSameTypeSiblingsKeepIndependentState() throws {
    let parentBinding = AtomicBox<Binding<Int>?>(nil)
    let childBinding = AtomicBox<Binding<Int>?>(nil)
    let siblingA = AtomicBox<Binding<Int>?>(nil)
    let siblingB = AtomicBox<Binding<Int>?>(nil)

    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 99, buildChildren: {
        NestedParentComponent(
          onBindParent: { parentBinding.value = $0 },
          onBindChild: { childBinding.value = $0 }
        ).emit(into: builder)
          + CounterComponent(initial: 1, onBind: { siblingA.value = $0 }).emit(into: builder)
          + CounterComponent(initial: 2, onBind: { siblingB.value = $0 }).emit(into: builder)
      })
    }

    let initial = try XCTUnwrap(session.render().root)
    XCTAssertEqual(initial.children.count, 3)
    XCTAssertEqual(initial.children[0].props[0].value, .int(10))
    XCTAssertEqual(initial.children[0].children[0].props[0].value, .int(20))
    XCTAssertEqual(initial.children[1].props[0].value, .int(1))
    XCTAssertEqual(initial.children[2].props[0].value, .int(2))

    parentBinding.value?.wrappedValue = 11
    childBinding.value?.wrappedValue = 22
    siblingA.value?.wrappedValue = 100
    siblingB.value?.wrappedValue = 200

    _ = session.render()
    let updated = try XCTUnwrap(session.currentRoot)
    XCTAssertEqual(updated.children[0].props[0].value, .int(11))
    XCTAssertEqual(updated.children[0].children[0].props[0].value, .int(22))
    XCTAssertEqual(updated.children[1].props[0].value, .int(100))
    XCTAssertEqual(updated.children[2].props[0].value, .int(200))
  }

  func testZeroAndMultiNodeCompositeViewsPreserveStateIndependentlyOfNodeIds() throws {
    var emitCount = 0
    let maybeBinding = AtomicBox<Binding<Int>?>(nil)
    let trailingBinding = AtomicBox<Binding<Int>?>(nil)

    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 99, buildChildren: {
        MaybeEmittingComponent(emitCount: emitCount, onBind: { maybeBinding.value = $0 })
          .emit(into: builder)
          + CounterComponent(initial: 42, onBind: { trailingBinding.value = $0 })
            .emit(into: builder)
      })
    }

    // Pass 1: MaybeEmittingComponent emits 0 wire nodes, yet still mounts its @State.
    _ = session.render()
    XCTAssertEqual(session.currentRoot?.children.count, 1)
    XCTAssertEqual(maybeBinding.value?.wrappedValue, 5)
    XCTAssertEqual(trailingBinding.value?.wrappedValue, 42)

    maybeBinding.value?.wrappedValue = 77
    trailingBinding.value?.wrappedValue = 88

    // Pass 2: MaybeEmittingComponent now emits 2 wire nodes; both components keep their state!
    emitCount = 2
    _ = session.render()
    let root = try XCTUnwrap(session.currentRoot)
    XCTAssertEqual(root.children.count, 3)
    XCTAssertEqual(root.children[0].props[0].value, .int(77))
    XCTAssertEqual(root.children[1].props[0].value, .int(78))
    XCTAssertEqual(root.children[2].props[0].value, .int(88))
  }

  func testConditionalBranchesNamedSlotsKeyedReorderAndDuplicateKeyDiagnostic() throws {
    var showOptional = true
    var useFirstBranch = true
    var keys = ["a", "b", "c"]
    var includeDuplicateKey = false

    let optionalBinding = AtomicBox<Binding<Int>?>(nil)
    let trailingBinding = AtomicBox<Binding<Int>?>(nil)
    let branchBinding = AtomicBox<Binding<Int>?>(nil)
    let slot1Binding = AtomicBox<Binding<Int>?>(nil)
    let slot2Binding = AtomicBox<Binding<Int>?>(nil)
    var keyedBindings: [String: Binding<Int>] = [:]
    let dupFirstBinding = AtomicBox<Binding<Int>?>(nil)
    let dupSecondBinding = AtomicBox<Binding<Int>?>(nil)

    let diagnostics = AtomicBox<[BridgeDiagnostic]>([])

    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(
        kindId: 1,
        buildSlots: {
          [
            builder.withSlot(1) {
              CounterComponent(initial: 10, onBind: { slot1Binding.value = $0 }).emit(into: builder)
            },
            builder.withSlot(2) {
              CounterComponent(initial: 20, onBind: { slot2Binding.value = $0 }).emit(into: builder)
            },
          ]
        },
        buildChildren: {
          var out: [NativeNode] = []
          out += Branch(
            0,
            showOptional ? CounterComponent(initial: 1, onBind: { optionalBinding.value = $0 }) : nil
          ).emit(into: builder)
          out += CounterComponent(initial: 99, onBind: { trailingBinding.value = $0 })
            .emit(into: builder)
          out += Branch(
            useFirstBranch ? 0 : 1,
            CounterComponent(initial: useFirstBranch ? 100 : 200, onBind: { branchBinding.value = $0 })
          ).emit(into: builder)
          for key in keys {
            out += KeyedElement(
              key: key,
              content: CounterComponent(initial: 0, onBind: { keyedBindings[key] = $0 })
            ).emit(into: builder)
          }
          if includeDuplicateKey {
            out += KeyedElement(
              key: "dup",
              content: CounterComponent(initial: 300, onBind: { dupFirstBinding.value = $0 })
            ).emit(into: builder)
            out += KeyedElement(
              key: "dup",
              content: CounterComponent(initial: 400, onBind: { dupSecondBinding.value = $0 })
            ).emit(into: builder)
          }
          return out
        }
      )
    }
    session.onDiagnostic { diag in
      var list = diagnostics.value
      list.append(diag)
      diagnostics.value = list
    }

    _ = session.render()
    XCTAssertTrue(session.lastRenderDiagnostics.isEmpty)

    optionalBinding.value?.wrappedValue = 11
    trailingBinding.value?.wrappedValue = 999
    branchBinding.value?.wrappedValue = 111
    slot1Binding.value?.wrappedValue = 101
    slot2Binding.value?.wrappedValue = 202
    keyedBindings["a"]?.wrappedValue = 1
    keyedBindings["b"]?.wrappedValue = 2
    keyedBindings["c"]?.wrappedValue = 3

    // Hide optional branch, switch if/else to branch 1, and reorder keyed items.
    showOptional = false
    useFirstBranch = false
    keys = ["c", "a", "b"]
    _ = session.render()

    // Trailing sibling, named slots, and reordered keyed items keep their exact state!
    XCTAssertEqual(trailingBinding.value?.wrappedValue, 999)
    XCTAssertEqual(slot1Binding.value?.wrappedValue, 101)
    XCTAssertEqual(slot2Binding.value?.wrappedValue, 202)
    XCTAssertEqual(keyedBindings["a"]?.wrappedValue, 1)
    XCTAssertEqual(keyedBindings["b"]?.wrappedValue, 2)
    XCTAssertEqual(keyedBindings["c"]?.wrappedValue, 3)
    // Branch switched from 0 -> 1 so it mounted fresh at initial value 200.
    XCTAssertEqual(branchBinding.value?.wrappedValue, 200)

    // Duplicate key under the same parent is diagnosed and disambiguated.
    includeDuplicateKey = true
    _ = session.render()
    XCTAssertEqual(session.lastRenderDiagnostics, [.duplicateKey(key: "dup", occurrence: 2)])
    XCTAssertEqual(diagnostics.value, [.duplicateKey(key: "dup", occurrence: 2)])
    dupFirstBinding.value?.wrappedValue = 333
    dupSecondBinding.value?.wrappedValue = 444
    _ = session.render()
    XCTAssertEqual(dupFirstBinding.value?.wrappedValue, 333)
    XCTAssertEqual(dupSecondBinding.value?.wrappedValue, 444)
  }

  func testUnmountPrunesSlotAndStaleBindingCannotMutateOrReadRemountedComponent() throws {
    var mounted = true
    let captured = AtomicBox<Binding<Int>?>(nil)
    let refreshCount = AtomicCounter()

    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 1, buildChildren: {
        Branch(
          0,
          mounted ? CounterComponent(initial: 7, onBind: { captured.value = $0 }) : nil
        ).emit(into: builder)
      })
    }
    session.onRefreshRequested { refreshCount.increment() }

    _ = session.render()
    XCTAssertEqual(session.stateStore.activeSlotCount, 1)
    let oldBinding = try XCTUnwrap(captured.value)
    oldBinding.wrappedValue = 42
    _ = session.render()
    XCTAssertEqual(oldBinding.wrappedValue, 42)
    refreshCount.reset()

    // Unmount component -> slot is pruned after render commits.
    mounted = false
    _ = session.render()
    XCTAssertEqual(session.stateStore.activeSlotCount, 0)

    // Writing to the unmounted binding is a no-op and must not request refresh or resurrect slot.
    oldBinding.wrappedValue = 999
    XCTAssertEqual(session.stateStore.activeSlotCount, 0)
    XCTAssertEqual(refreshCount.value, 0)
    XCTAssertEqual(oldBinding.wrappedValue, 42)

    // Remount a fresh component at the EXACT SAME path -> new mount generation, initial value 7.
    mounted = true
    _ = session.render()
    XCTAssertEqual(session.stateStore.activeSlotCount, 1)
    let newBinding = try XCTUnwrap(captured.value)
    XCTAssertEqual(newBinding.wrappedValue, 7)

    // Old binding from generation 1 CANNOT write to or read from generation 2!
    oldBinding.wrappedValue = 1234
    XCTAssertEqual(refreshCount.value, 0)
    XCTAssertEqual(newBinding.wrappedValue, 7)
    XCTAssertEqual(oldBinding.wrappedValue, 42)

    // New binding works normally.
    newBinding.wrappedValue = 88
    XCTAssertEqual(refreshCount.value, 1)
    _ = session.render()
    XCTAssertEqual(newBinding.wrappedValue, 88)
    XCTAssertEqual(oldBinding.wrappedValue, 42)
  }

  func testCrossRootIsolationHostReconnectPreservesStateAndCloseClearsState() throws {
    let b1 = AtomicBox<Binding<Int>?>(nil)
    let b2 = AtomicBox<Binding<Int>?>(nil)

    let session1 = BridgeSession(schema: testSchema) { builder in
      CounterComponent(initial: 1, onBind: { b1.value = $0 }).emit(into: builder).first!
    }
    let session2 = BridgeSession(schema: testSchema) { builder in
      CounterComponent(initial: 1, onBind: { b2.value = $0 }).emit(into: builder).first!
    }

    _ = session1.render()
    _ = session2.render()
    b1.value?.wrappedValue = 50
    _ = session1.render()
    _ = session2.render()

    XCTAssertEqual(session1.currentRoot?.props[0].value, .int(50))
    XCTAssertEqual(session2.currentRoot?.props[0].value, .int(1))

    // Host reconnect (`beginNewSessionEpoch`) preserves mounted state across full resync.
    session1.beginNewSessionEpoch()
    let resync = session1.render()
    XCTAssertEqual(resync.mode, "full")
    XCTAssertEqual(resync.sessionEpoch, 2)
    XCTAssertEqual(resync.root?.props[0].value, .int(50))
    XCTAssertEqual(session1.stateStore.activeSlotCount, 1)

    // `close()` permanently destroys state and ignores late binding writes.
    let refreshCount = AtomicCounter()
    session1.onRefreshRequested { refreshCount.increment() }
    session1.close()
    XCTAssertEqual(session1.stateStore.activeSlotCount, 0)
    b1.value?.wrappedValue = 999
    XCTAssertEqual(refreshCount.value, 0)
    XCTAssertEqual(session1.stateStore.activeSlotCount, 0)
  }

  func testMultipleRootNodesAreDiagnosedAndAbortSessionInsteadOfSilentlyDropping() {
    let seenDiagnostics = AtomicBox<[BridgeDiagnostic]>([])
    let seenError = AtomicBox<BridgeError?>(nil)

    let session = BridgeSession(
      schema: testSchema,
      rootElementsBuilder: { builder in
        [
          builder.emitNode(kindId: 1, props: [NativeProp(propId: 1, value: .string("First"))]),
          builder.emitNode(kindId: 1, props: [NativeProp(propId: 1, value: .string("Second"))]),
        ]
      }
    )
    session.onDiagnostic { diag in
      var list = seenDiagnostics.value
      list.append(diag)
      seenDiagnostics.value = list
    }
    session.onTerminate { err in
      seenError.value = err
    }

    let batch = session.render()
    XCTAssertEqual(batch.mode, "noop")
    XCTAssertNil(batch.root)
    XCTAssertTrue(session.terminated)
    XCTAssertEqual(session.terminationError, .multipleRootNodes(count: 2))
    XCTAssertEqual(seenError.value, .multipleRootNodes(count: 2))
    XCTAssertEqual(session.lastRenderDiagnostics, [.multipleRootNodes(count: 2)])
    XCTAssertEqual(seenDiagnostics.value, [.multipleRootNodes(count: 2)])
  }

  func testAsyncRefreshCoalescingEventSuppressionAndThreadSafety() throws {
    let bindingBox = AtomicBox<Binding<Int>?>(nil)
    let refreshRequests = AtomicCounter()

    let session = BridgeSession(schema: testSchema) { builder in
      CounterComponent(initial: 0, onBind: { bindingBox.value = $0 }).emit(into: builder).first!
    }
    session.onRefreshRequested { refreshRequests.increment() }

    let initialRoot = try XCTUnwrap(session.render().root)
    XCTAssertEqual(refreshRequests.value, 0)
    XCTAssertNil(session.renderIfNeeded())

    // Synchronous host event via `dispatchEventAndRender` must NOT trigger redundant async refresh.
    guard case .handler(let token) = initialRoot.props[1].value else {
      return XCTFail("Expected handler token")
    }
    let (handled, eventBatch) = session.dispatchEventAndRender(
      NativeHostEvent(sessionEpoch: 1, nodeId: initialRoot.nodeId, propId: 2, handlerToken: token)
    )
    XCTAssertTrue(handled)
    XCTAssertEqual(eventBatch.mode, "delta")
    XCTAssertEqual(session.currentRoot?.props[0].value, .int(1))
    XCTAssertEqual(refreshRequests.value, 0)
    XCTAssertNil(session.renderIfNeeded())

    // 50 rapid external writes coalesce into a single refresh callback!
    let binding = try XCTUnwrap(bindingBox.value)
    for i in 2...51 {
      binding.wrappedValue = i
    }
    XCTAssertEqual(refreshRequests.value, 1)
    XCTAssertTrue(session.hasPendingRefresh)

    let coalescedBatch = try XCTUnwrap(session.renderIfNeeded())
    XCTAssertEqual(coalescedBatch.mode, "delta")
    XCTAssertEqual(session.currentRoot?.props[0].value, .int(51))
    XCTAssertFalse(session.hasPendingRefresh)
    XCTAssertNil(session.renderIfNeeded())

    // Concurrent multi-thread stress test: background writers + host renders.
    let group = DispatchGroup()
    let expectedFinal = 10_000
    for worker in 0..<4 {
      group.enter()
      DispatchQueue.global(qos: .userInitiated).async {
        for step in 1...250 {
          binding.wrappedValue = worker * 1000 + step
          if step % 25 == 0 {
            _ = session.renderIfNeeded()
          }
        }
        group.leave()
      }
    }
    group.wait()

    binding.wrappedValue = expectedFinal
    while session.hasPendingRefresh {
      _ = session.renderIfNeeded()
    }
    XCTAssertEqual(session.currentRoot?.props[0].value, .int(expectedFinal))
    XCTAssertGreaterThanOrEqual(refreshRequests.value, 1)
  }
}
