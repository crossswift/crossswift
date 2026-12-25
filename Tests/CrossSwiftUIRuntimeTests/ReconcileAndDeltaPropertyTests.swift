import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

// MARK: - Hoisted Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

private struct ReconcileItem {
  let id: String
  let label: String
  let isButton: Bool
}

private final class ReconcileListModel: CrossSwiftUIRuntime.ObservableObject {
  @CrossSwiftUIRuntime.Published var items: [ReconcileItem] = []
}

private struct ReconcileListProbe: View {
  @ObservedObject var model: ReconcileListModel

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(Array(model.items.enumerated()), id: \.offset) { pair in
        if pair.element.isButton {
          Button(pair.element.label) {}
            .id(pair.element.id)
        } else {
          Text(pair.element.label)
            .id(pair.element.id)
        }
      }
    }
    .frame(width: 240, height: 320, alignment: .topLeading)
  }
}

private final class X1ZIndexModel: CrossSwiftUIRuntime.ObservableObject {
  @CrossSwiftUIRuntime.Published var swapOrder = false
  @CrossSwiftUIRuntime.Published var showSecond = true
}

private struct X1SiblingZIndexStacksProbe: View {
  @ObservedObject var model: X1ZIndexModel

  var body: some View {
    VStack(spacing: 4) {
      VStack(spacing: 2) {
        Text("A1").zIndex(model.swapOrder ? 2 : 1)
        Text("A2").zIndex(model.swapOrder ? 1 : 2)
      }
      if model.showSecond {
        VStack(spacing: 2) {
          Text("B1").zIndex(model.swapOrder ? 1 : 3)
          Text("B2").zIndex(model.swapOrder ? 3 : 1)
        }
      }
    }
    .frame(width: 200, height: 200)
  }
}

private final class X1LargeFlattenModel: CrossSwiftUIRuntime.ObservableObject {
  @CrossSwiftUIRuntime.Published var count: Int = 72
}

private struct X1LargeFlattenProbe: View {
  @ObservedObject var model: X1LargeFlattenModel

  var body: some View {
    VStack(spacing: 1) {
      VStack(spacing: 1) {
        ForEach(0..<model.count, id: \.self) { i in
          Text("N\(i)")
        }
      }
      VStack(spacing: 1) {
        Text("SiblingAfterLargeGroup")
      }
    }
    .frame(width: 200, height: 800)
  }
}

private final class X2OverlayKindModel: CrossSwiftUIRuntime.ObservableObject {
  @CrossSwiftUIRuntime.Published var presented = true
  @CrossSwiftUIRuntime.Published var useContainerRoot = false
}

private struct X2OverlayRootKindChangeProbe: View {
  @ObservedObject var model: X2OverlayKindModel

  var body: some View {
    Text("Anchor")
      .frame(width: 100, height: 30)
      .sheet(isPresented: Binding(
        get: { model.presented },
        set: { model.presented = $0 }
      )) {
        if model.useContainerRoot {
          VStack(spacing: 8) {
            Text("Container Root A")
            Text("Container Root B")
          }
          .frame(width: 200, height: 120)
        } else {
          Text("Single Leaf Root")
            .frame(width: 200, height: 120)
        }
      }
  }
}

// MARK: - Mirror Helper for NativeTreeDeltaEncoder Equivalence

private struct MirrorNodeState: Equatable {
  var snapshot: NativeBridgeNodeSnapshot
  var children: [NativeNodeID]
}

private struct DeltaMirror {
  var generation: UInt64 = 0
  var rootOrder: [NativeNodeID] = []
  var nodes: [NativeNodeID: MirrorNodeState] = [:]

  mutating func apply(_ batch: NativeTreeDeltaBatch) {
    switch batch.mode {
    case .noop:
      return
    case .full:
      generation = batch.sessionGeneration
      rootOrder = batch.rootOrder
      nodes.removeAll(keepingCapacity: true)
      for snap in batch.upserts {
        nodes[snap.id] = MirrorNodeState(snapshot: snap, children: [])
      }
      for entry in batch.childOrders {
        nodes[entry.id]?.children = entry.children
      }
    case .delta:
      if generation != batch.sessionGeneration {
        // Generation mismatch should never happen on a delta batch.
        XCTFail("Delta batch had mismatched sessionGeneration \(batch.sessionGeneration) vs \(generation)")
      }
      if batch.rootOrderChanged {
        rootOrder = batch.rootOrder
      }
      for removed in batch.removes {
        nodes.removeValue(forKey: removed)
      }
      for snap in batch.upserts {
        let existingChildren = nodes[snap.id]?.children ?? []
        nodes[snap.id] = MirrorNodeState(snapshot: snap, children: existingChildren)
      }
      for entry in batch.childOrders {
        nodes[entry.id]?.children = entry.children
      }
    }
  }
}

// MARK: - Test Suite

@MainActor
final class ReconcileAndDeltaPropertyTests: XCTestCase {
  func testReconcileKeyedChildrenRandomBijectionAndDuplicateKeysX1() async {
    struct TestItem: Equatable {
      let id: Int
      let key: String
      let kind: Int
    }

    runProperty(name: "reconcile-keyed-children-x1", iterations: 120) { rng, _, hint in
      // Small key universe intentionally induces duplicate sibling keys (X1)!
      let keyPool = ["A", "B", "C", "D", "X", "Y"]
      var nextID = 1

      func makeItems(count: Int) -> [TestItem] {
        (0..<count).map { _ in
          defer { nextID += 1 }
          return TestItem(
            id: nextID,
            key: rng.nextChoice(keyPool),
            kind: rng.nextInt(in: 0...2)
          )
        }
      }

      let oldCount = rng.nextInt(in: 0...14)
      let newCount = rng.nextInt(in: 0...14)
      let oldItems = makeItems(count: oldCount)
      let newSpecs = makeItems(count: newCount)

      // Simulated host list tracking exact live IDs and their order.
      var hostList: [Int] = oldItems.map(\.id)
      var removedIDs: [Int] = []
      var reusedOldIDs: Set<Int> = []

      let output = reconcileKeyedChildren(
        old: oldItems,
        new: newSpecs,
        oldKey: { $0.key },
        newKey: { $0.key },
        trackOrder: true,
        removeOld: { oldItem in
          removedIDs.append(oldItem.id)
          if let pos = hostList.firstIndex(of: oldItem.id) {
            hostList.remove(at: pos)
          } else {
            XCTFail("X1: removeOld called on non-live id \(oldItem.id) \(hint)")
          }
        },
        kindChanged: { $0.kind != $1.kind },
        moveOld: { oldItem, targetIndex in
          guard let pos = hostList.firstIndex(of: oldItem.id) else {
            XCTFail("X1: moveOld called on non-live id \(oldItem.id) \(hint)")
            return
          }
          hostList.remove(at: pos)
          hostList.insert(oldItem.id, at: min(targetIndex, hostList.count))
        },
        reconcileMatch: { oldItem, newItem, index in
          if oldItem.kind != newItem.kind {
            // Kind changed: replace old node with new node in hostList.
            removedIDs.append(oldItem.id)
            if let pos = hostList.firstIndex(of: oldItem.id) {
              hostList.remove(at: pos)
            } else {
              XCTFail("X1: kindChanged old id \(oldItem.id) missing from hostList \(hint)")
            }
            let replacementID = newItem.id
            hostList.insert(replacementID, at: min(index, hostList.count))
            return TestItem(id: replacementID, key: newItem.key, kind: newItem.kind)
          } else {
            reusedOldIDs.insert(oldItem.id)
            return TestItem(id: oldItem.id, key: newItem.key, kind: newItem.kind)
          }
        },
        createNew: { newItem, index in
          hostList.insert(newItem.id, at: min(index, hostList.count))
          return newItem
        }
      )

      // Invariant 1: Output count and keys/kinds match newSpecs exactly.
      XCTAssertEqual(output.count, newSpecs.count, "Output count mismatch \(hint)")
      for i in newSpecs.indices {
        XCTAssertEqual(output[i].key, newSpecs[i].key, "Key mismatch at \(i) \(hint)")
        XCTAssertEqual(output[i].kind, newSpecs[i].kind, "Kind mismatch at \(i) \(hint)")
      }

      // Invariant 2 (X1): Bijection — EVERY old item is either reused OR removed (zero zombie leaks!).
      let oldSet = Set(oldItems.map(\.id))
      let removedSet = Set(removedIDs)
      XCTAssertEqual(removedIDs.count, removedSet.count, "X1: Duplicate removeOld call \(hint)")
      XCTAssertTrue(reusedOldIDs.isDisjoint(with: removedSet), "X1: Old item both reused and removed \(hint)")
      XCTAssertEqual(reusedOldIDs.union(removedSet), oldSet, "X1: Zombie old item leaked without removeOld! \(hint)")

      // Invariant 3: Host order equals output IDs exactly!
      XCTAssertEqual(hostList, output.map(\.id), "X1: Host child order diverged from reconciled output \(hint)")
    }
  }

  func testX1DuplicateKeysAndNestedZIndexZeroZombieLeaksInNativeRenderer() async {
    // Part 1: Explicit duplicate `.id("X")` shrinking from 2 to 1 to 0.
    StateRegistry.shared.reset()
    let model = ReconcileListModel()
    model.items = [
      ReconcileItem(id: "X", label: "First X", isButton: false),
      ReconcileItem(id: "X", label: "Second X", isButton: false),
      ReconcileItem(id: "Y", label: "Only Y", isButton: true),
    ]
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(ReconcileListProbe(model: model)))
    renderer.resize(to: Size(width: 240, height: 320))
    renderer.mount()
    defer { renderer.unmount() }

    XCTAssertEqual(backend.liveNodes.values.filter { $0.kind == .text || $0.kind == .button }.count, 3)

    // Delete one "X": must leave exactly 2 leaf controls (zero zombie "Second X").
    model.items = [
      ReconcileItem(id: "X", label: "Remaining X", isButton: false),
      ReconcileItem(id: "Y", label: "Only Y", isButton: true),
    ]
    renderer.renderIfNeeded()
    let afterOne = backend.liveNodes.values.filter { $0.kind == .text || $0.kind == .button }
    XCTAssertEqual(afterOne.count, 2, "X1: Zombie native view leaked when deleting duplicate key 'X'")

    // Delete all items: must leave 0 leaf controls.
    model.items = []
    renderer.renderIfNeeded()
    let afterZero = backend.liveNodes.values.filter { $0.kind == .text || $0.kind == .button }
    XCTAssertEqual(afterZero.count, 0, "X1: Zombie native views leaked after emptying list")

    // Part 2: Sibling VStacks with `.zIndex` toggling and removing.
    let zModel = X1ZIndexModel()
    let zBackend = FakeNativeBackend()
    let zRenderer = NativeRenderer(backend: zBackend, root: AnyView(X1SiblingZIndexStacksProbe(model: zModel)))
    zRenderer.resize(to: Size(width: 200, height: 200))
    zRenderer.mount()
    defer { zRenderer.unmount() }

    XCTAssertEqual(zBackend.liveNodes.values.filter { $0.kind == .text }.count, 4)
    zModel.swapOrder = true
    zRenderer.renderIfNeeded()
    XCTAssertEqual(zBackend.liveNodes.values.filter { $0.kind == .text }.count, 4)
    zModel.showSecond = false
    zRenderer.renderIfNeeded()
    XCTAssertEqual(zBackend.liveNodes.values.filter { $0.kind == .text }.count, 2, "X1: Nested zIndex sibling leaked")

    // Part 3: Flattening > 64 sibling nodes in slot 0 followed by slot 1 (tests 10_000 + slot*64 + i collision fix).
    let largeModel = X1LargeFlattenModel()
    let largeBackend = FakeNativeBackend()
    let largeRenderer = NativeRenderer(backend: largeBackend, root: AnyView(X1LargeFlattenProbe(model: largeModel)))
    largeRenderer.resize(to: Size(width: 200, height: 800))
    largeRenderer.mount()
    defer { largeRenderer.unmount() }

    XCTAssertEqual(largeBackend.liveNodes.values.filter { $0.kind == .text }.count, 73)
    largeModel.count = 10
    largeRenderer.renderIfNeeded()
    XCTAssertEqual(largeBackend.liveNodes.values.filter { $0.kind == .text }.count, 11, "X1: >64 flattened sibling collision leaked nodes")
  }

  func testX2OverlayRootKindChangeEmitsInsertParentNilAndNeverLeaks() async {
    StateRegistry.shared.reset()
    let model = X2OverlayKindModel()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(X2OverlayRootKindChangeProbe(model: model)))
    renderer.resize(to: Size(width: 320, height: 240))
    renderer.mount()
    defer { renderer.unmount() }

    XCTAssertFalse(backend.overlayRootIDs.isEmpty, "Expected initial sheet overlay root")
    let initialTexts = backend.liveNodes.values.filter { $0.kind == .text }.map(\.props.text)
    XCTAssertTrue(initialTexts.contains("Single Leaf Root"))

    // Switch overlay root inside sheet and dismiss cleanly (verifying zero detached leaks).
    model.useContainerRoot = true
    renderer.renderIfNeeded()
    XCTAssertFalse(backend.overlayRootIDs.isEmpty, "X2: Overlay disappeared after sheet content switch")
    let updatedTexts = backend.liveNodes.values.filter { $0.kind == .text }.map(\.props.text)
    XCTAssertTrue(updatedTexts.contains("Container Root A"))
    XCTAssertTrue(updatedTexts.contains("Container Root B"))
    XCTAssertFalse(updatedTexts.contains("Single Leaf Root"), "X2: Old overlay leaf leaked")

    model.useContainerRoot = false
    renderer.renderIfNeeded()
    XCTAssertFalse(backend.overlayRootIDs.isEmpty, "X2: Overlay vanished switching container -> leaf")

    model.presented = false
    renderer.renderIfNeeded()
    XCTAssertTrue(backend.overlayRootIDs.isEmpty, "X2: Overlay roots remained after dismiss")
    let remainingTexts = backend.liveNodes.values.filter { $0.kind == .text }.map(\.props.text)
    XCTAssertEqual(remainingTexts, ["Anchor"], "X2: Detached overlay views leaked after dismiss")

    // Direct NativeTreeSession X2 test: overlay root itself changes NativeNodeKind (.text -> .container)
    // while preserving the exact same overlayKey — must emit `.insert(parent: nil)`!
    let session = NativeTreeSession()
    let rootNode = CoalescedNativeNode(
      kind: .container,
      key: .structural(.container, 0),
      explicitID: nil,
      props: NativeNodeProps(),
      children: [],
      handlers: NativeNodeHandlers(),
      virtualListSource: nil,
      frame: Rect(x: 0, y: 0, width: 320, height: 240)
    )
    let sharedOverlayKey = NativeNodeKey.explicit(AnyHashable("x2-overlay-key"))
    var textProps = NativeNodeProps()
    textProps.text = "OverlayLeaf"
    let leafOverlay = CoalescedNativeNode(
      kind: .text,
      key: sharedOverlayKey,
      explicitID: AnyHashable("x2-overlay-key"),
      props: textProps,
      children: [],
      handlers: NativeNodeHandlers(),
      virtualListSource: nil,
      frame: Rect(x: 10, y: 10, width: 120, height: 40)
    )
    var initMuts: [NativeMutation] = []
    var initFrames: [(NativeNodeID, Rect)] = []
    var initScrolls: [(NativeNodeID, Size)] = []
    var initSlots: [(NativeNodeID, UInt64, Double)] = []
    var initStats = NativeRenderStats()
    session.commitRoot(
      rootNode,
      overlays: [leafOverlay],
      into: &initMuts,
      frameUpdates: &initFrames,
      scrollContentSizes: &initScrolls,
      slotExtentUpdates: &initSlots,
      engineLayout: LayoutEngine(),
      stats: &initStats
    )
    XCTAssertEqual(session.overlayIDs.count, 1)
    let oldOverlayID = session.overlayIDs[0]

    let containerOverlay = CoalescedNativeNode(
      kind: .container,
      key: sharedOverlayKey,
      explicitID: AnyHashable("x2-overlay-key"),
      props: NativeNodeProps(),
      children: [
        CoalescedNativeNode(
          kind: .text,
          key: .structural(.text, 0),
          explicitID: nil,
          props: textProps,
          children: [],
          handlers: NativeNodeHandlers(),
          virtualListSource: nil,
          frame: Rect(x: 0, y: 0, width: 120, height: 40)
        )
      ],
      handlers: NativeNodeHandlers(),
      virtualListSource: nil,
      frame: Rect(x: 10, y: 10, width: 120, height: 40)
    )
    var swapMuts: [NativeMutation] = []
    var swapFrames: [(NativeNodeID, Rect)] = []
    var swapScrolls: [(NativeNodeID, Size)] = []
    var swapSlots: [(NativeNodeID, UInt64, Double)] = []
    var swapStats = NativeRenderStats()
    session.commitRoot(
      rootNode,
      overlays: [containerOverlay],
      into: &swapMuts,
      frameUpdates: &swapFrames,
      scrollContentSizes: &swapScrolls,
      slotExtentUpdates: &swapSlots,
      engineLayout: LayoutEngine(),
      stats: &swapStats
    )
    XCTAssertEqual(session.overlayIDs.count, 1, "X2: Overlay disappeared from overlayIDs on root kind change")
    let newOverlayID = session.overlayIDs[0]
    XCTAssertNotEqual(newOverlayID, oldOverlayID, "Expected fresh NativeNodeID on overlay root kind change")
    let emittedRootInsert = swapMuts.contains { mut in
      if case .insert(let id, let parent, let index) = mut {
        return id == newOverlayID && parent == nil && index == 0
      }
      return false
    }
    XCTAssertTrue(
      emittedRootInsert,
      "X2: Overlay root kind change must emit .insert(id: newOverlayID, parent: nil, index: 0), got \(swapMuts)"
    )
    let emittedOldRemove = swapMuts.contains { mut in
      if case .remove(let id) = mut { return id == oldOverlayID }
      return false
    }
    XCTAssertTrue(emittedOldRemove, "X2: Old overlay root must be removed on kind change")
  }

  func testNativeTreeDeltaEncoderRandomMirrorEquivalence() async {
    await runMainActorProperty(name: "delta-encoder-mirror-equivalence", iterations: 15) { rng, _, hint in
      StateRegistry.shared.reset()
      let model = ReconcileListModel()
      let keys = ["k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7"]
      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(ReconcileListProbe(model: model)))
      renderer.resize(to: Size(width: 240, height: 320))
      renderer.mount()
      defer { renderer.unmount() }

      var mirror = DeltaMirror()

      for step in 0..<20 {
        let count = rng.nextInt(in: 0...8)
        let chosen = Array(rng.nextShuffled(keys).prefix(count))
        model.items = chosen.map { key in
          ReconcileItem(
            id: key,
            label: "\(key)-\(rng.nextInt(in: 0...5))",
            isButton: rng.nextBool(probability: 0.35)
          )
        }
        renderer.renderIfNeeded()

        if step > 0 && rng.nextBool(probability: 0.15) {
          renderer.deltaEncoder.bumpSessionGeneration()
        }

        let batch = renderer.encodeTreeDelta()
        mirror.apply(batch)

        // Compare mirror against authoritative FakeNativeBackend live tree!
        let liveIDs = Set(backend.liveNodes.keys)
        let mirrorIDs = Set(mirror.nodes.keys)
        XCTAssertEqual(mirrorIDs, liveIDs, "Mirror node set diverged at step \(step) \(hint)")

        for (id, node) in backend.liveNodes {
          guard let mirrored = mirror.nodes[id] else {
            XCTFail("Missing node \(id) in mirror at step \(step) \(hint)")
            continue
          }
          XCTAssertEqual(mirrored.snapshot.kind, node.kind, "Kind mismatch for \(id) at step \(step) \(hint)")
          XCTAssertEqual(mirrored.snapshot.props.text, node.props.text, "Text mismatch for \(id) at step \(step) \(hint)")
          let expectedChildren = backend.childrenByParent[id] ?? []
          XCTAssertEqual(mirrored.children, expectedChildren, "Child order mismatch for \(id) at step \(step) \(hint)")
        }
      }
    }
  }

  func testX8CSSStyleDeduplicatorBoundedCapacity() async {
    let dedup = CSSStyleDeduplicator(classPrefix: "cs-", maxRuleCount: 32)
    var firstSeen: [String: String] = [:]

    for i in 0..<128 {
      let decl = "transform:rotate(\(i)deg);opacity:\(Double(i) / 128.0);"
      let cls = dedup.tryClassName(for: decl)
      if i < 32 {
        XCTAssertNotNil(cls, "Expected class name under capacity at \(i)")
        firstSeen[decl] = cls
      } else {
        XCTAssertNil(cls, "X8: Expected nil once maxRuleCount (32) reached at \(i)")
      }
      XCTAssertLessThanOrEqual(dedup.ruleCount, 32, "X8: CSSStyleDeduplicator exceeded maxRuleCount!")
    }

    XCTAssertTrue(dedup.isAtCapacity)
    XCTAssertTrue(dedup.didOverflow)
    XCTAssertEqual(dedup.ruleCount, 32)

    // Cached entries remain hit-accessible even at capacity.
    for (decl, expectedClass) in firstSeen {
      XCTAssertEqual(dedup.tryClassName(for: decl), expectedClass)
      XCTAssertEqual(dedup.className(for: decl), expectedClass)
    }

    // className(for:) returns "" for overflowed new rules without leaking.
    XCTAssertEqual(dedup.className(for: "filter:blur(99px);"), "")
    XCTAssertEqual(dedup.ruleCount, 32)

    // Reset clears capacity and advances generation.
    let genBefore = dedup.generation
    dedup.reset()
    XCTAssertEqual(dedup.ruleCount, 0)
    XCTAssertFalse(dedup.isAtCapacity)
    XCTAssertGreaterThan(dedup.generation, genBefore)
    XCTAssertNotNil(dedup.tryClassName(for: "color:red;"))
  }
}
