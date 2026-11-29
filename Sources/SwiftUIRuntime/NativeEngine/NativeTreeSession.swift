import Foundation

/// Persistent retained-node tree & pull-based virtual-list slot manager.
///
/// Owns the live `NativeNodeID` arena, latest event closures, structural &
/// field-level property diffing, and recycled row slots for `.virtualList`
/// containers (`ItemsRepeater` on WinUI 3, `GtkListView` on GTK 4).
@MainActor
final class NativeTreeSession {
  final class MountedNode {
    let id: NativeNodeID
    let kind: NativeNodeKind
    var key: NativeNodeKey
    var props: NativeNodeProps
    var children: [NativeNodeID] = []
    var handlers: NativeNodeHandlers
    var virtualListSource: NativeVirtualListSource?
    var hostedAdapter: AnyObject?

    init(
      id: NativeNodeID,
      kind: NativeNodeKind,
      key: NativeNodeKey,
      props: NativeNodeProps,
      handlers: NativeNodeHandlers,
      virtualListSource: NativeVirtualListSource?,
      hostedAdapter: AnyObject? = nil
    ) {
      self.id = id
      self.kind = kind
      self.key = key
      self.props = props
      self.handlers = handlers
      self.virtualListSource = virtualListSource
      self.hostedAdapter = hostedAdapter
    }
  }

  final class VirtualRowSlot {
    let listID: NativeNodeID
    let slotID: UInt64
    let slotRootPath = ViewPath()
    var rootNodeID: NativeNodeID?
    var boundRowIndex: Int?
    var boundItemID: AnyHashable?
    let evaluationGraph = EvaluationGraph()

    init(listID: NativeNodeID, slotID: UInt64) {
      self.listID = listID
      self.slotID = slotID
    }
  }

  private var nextID: UInt32 = 1
  private var nodes: [NativeNodeID: MountedNode] = [:]
  private var virtualSlots: [NativeNodeID: [UInt64: VirtualRowSlot]] = [:]
  private(set) var rootID: NativeNodeID?

  /// Called when an `@Observable` read inside an active virtual row slot mutates.
  var onSlotInvalidated: ((NativeNodeID, UInt64) -> Void)?
  /// Called when a `.hostedView` (`NSViewRepresentable`) mounts, updates, or unmounts (`nil`).
  var onHostedViewSync: ((NativeNodeID, AnyObject?) -> Void)?
  /// Pending hosted-view updates flushed right after backend mutations commit.
  private var pendingHostedSyncs: [(NativeNodeID, AnyObject?)] = []

  func drainHostedSyncs() -> [(NativeNodeID, AnyObject?)] {
    let items = pendingHostedSyncs
    pendingHostedSyncs.removeAll(keepingCapacity: true)
    return items
  }

  /// Dispatches a key press through mounted `.onKeyPress` / `.onSubmit` handlers (innermost first).
  func dispatchKeyPress(_ press: KeyPress) -> Bool {
    guard let rootID else { return false }
    return dispatchKeyPressRecursive(nodeID: rootID, press: press)
  }

  private func dispatchKeyPressRecursive(nodeID: NativeNodeID, press: KeyPress) -> Bool {
    guard let node = nodes[nodeID], node.props.visible, node.props.enabled else { return false }
    for childID in node.children.reversed() {
      if dispatchKeyPressRecursive(nodeID: childID, press: press) { return true }
    }
    if let slots = virtualSlots[nodeID] {
      for slot in slots.values {
        if let slotRoot = slot.rootNodeID,
          dispatchKeyPressRecursive(nodeID: slotRoot, press: press)
        {
          return true
        }
      }
    }
    if let keyAction = node.handlers.keyAction, keyAction(press) == .handled {
      return true
    }
    if press.key == .return, let submit = node.handlers.submitAction {
      submit()
      return true
    }
    return false
  }

  private func allocateID() -> NativeNodeID {
    defer { nextID &+= 1 }
    return NativeNodeID(rawValue: nextID)
  }

  func node(for id: NativeNodeID) -> MountedNode? {
    nodes[id]
  }

  func firstNodeID(of kind: NativeNodeKind) -> NativeNodeID? {
    nodes.values.first(where: { $0.kind == kind })?.id
  }

  var liveNodeCount: Int { nodes.count }

  func reset() {
    for slots in virtualSlots.values {
      for slot in slots.values {
        slot.evaluationGraph.reset()
        StateRegistry.shared.removeObserver(slot.slotRootPath)
      }
    }
    virtualSlots.removeAll()
    nodes.removeAll()
    rootID = nil
  }

  /// Reconciles a newly coalesced root tree against the persistent arena,
  /// emitting only the minimal structural and property-delta mutations.
  func commitRoot(
    _ next: CoalescedNativeNode,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) {
    let oldRootID = rootID
    let newRootID = reconcileNode(
      oldID: oldRootID,
      new: next,
      parent: nil,
      index: 0,
      reuseRootByKind: false,
      into: &mutations,
      stats: &stats
    )
    if oldRootID != newRootID {
      rootID = newRootID
      mutations.append(.setRoot(id: newRootID))
    }

    // Rebind only currently visible bound virtual-list slots whose data source updated.
    rebindActiveSlotsIfNeeded(under: newRootID, into: &mutations, stats: &stats)
  }

  /// Pull-based row bind invoked by native recycling list (`ItemsRepeater` / `GtkListView`).
  ///
  /// Evaluates ONLY `rowIndex` and reconciles in-place against the slot's existing
  /// native subtree, reusing every native control when row view structure matches.
  func bindVirtualRow(
    listID: NativeNodeID,
    slotID: UInt64,
    rowIndex: Int,
    rootPath: ViewPath,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) -> NativeNodeID? {
    guard let listNode = nodes[listID],
      listNode.kind == .virtualList,
      let source = listNode.virtualListSource,
      rowIndex >= 0, rowIndex < source.count
    else {
      return nil
    }

    var listSlots = virtualSlots[listID, default: [:]]
    let slot: VirtualRowSlot
    if let existing = listSlots[slotID] {
      slot = existing
    } else {
      slot = VirtualRowSlot(listID: listID, slotID: slotID)
      slot.evaluationGraph.onObservableChange = { [weak self, listID, slotID] in
        self?.onSlotInvalidated?(listID, slotID)
      }
      StateRegistry.shared.observe(
        slot.slotRootPath,
        change: { [weak self, listID, slotID] in
          self?.onSlotInvalidated?(listID, slotID)
        },
        stateChange: { [weak self, listID, slotID] _ in
          self?.onSlotInvalidated?(listID, slotID)
        }
      )
      listSlots[slotID] = slot
      virtualSlots[listID] = listSlots
    }

    let itemID = source.itemID(at: rowIndex)
    let isReuse = slot.rootNodeID != nil
    let rowPath = slot.slotRootPath.appending(id: source.key).appending(id: itemID)

    let evalStart = Date.timeIntervalSinceReferenceDate
    let savedEnv = EnvironmentValues.current
    EnvironmentValues.current = source.capturedEnvironment
    defer { EnvironmentValues.current = savedEnv }

    slot.evaluationGraph.invalidateAll()
    StateRegistry.shared.begin(root: slot.slotRootPath)
    LifecycleRegistry.shared.begin(root: slot.slotRootPath)
    let savedActiveRoot = LifecycleRegistry.shared.activeRoot
    LifecycleRegistry.shared.activeRoot = ObjectIdentifier(slot.slotRootPath)
    var raw = slot.evaluationGraph.evaluateRoot {
      source.makeRowElement(at: rowIndex, path: rowPath)
    }
    LifecycleRegistry.shared.activeRoot = savedActiveRoot
    StateRegistry.shared.end(root: slot.slotRootPath)
    LifecycleRegistry.shared.commit(root: slot.slotRootPath)
    stats.evaluateMs += (Date.timeIntervalSinceReferenceDate - evalStart) * 1000

    let coalesceStart = Date.timeIntervalSinceReferenceDate
    raw = normalize(raw)
    resolveEnvironment(&raw)
    let coalesced = NativeNodeCoalescer.coalesce(raw, siblingIndex: 0)
    stats.coalesceMs += (Date.timeIntervalSinceReferenceDate - coalesceStart) * 1000

    let recStart = Date.timeIntervalSinceReferenceDate
    let oldSlotRoot = slot.rootNodeID
    // Key optimization: match recycled slot root by `kind` (not row `explicitID`)
    // so scrolling from row N to row M mutates existing native controls in place
    // with 0 widget creations/destructions.
    let boundRootID = reconcileNode(
      oldID: oldSlotRoot,
      new: coalesced,
      parent: nil,
      index: 0,
      reuseRootByKind: true,
      into: &mutations,
      stats: &stats
    )
    stats.reconcileMs += (Date.timeIntervalSinceReferenceDate - recStart) * 1000

    slot.rootNodeID = boundRootID
    slot.boundRowIndex = rowIndex
    slot.boundItemID = itemID
    if isReuse && boundRootID == oldSlotRoot {
      stats.reusedSlotBinds += 1
    }
    return boundRootID
  }

  /// Re-evaluates a single active bound slot (e.g., after an `@Observable` write
  /// affecting only that row) without touching the root tree or other rows.
  func rebindVirtualSlot(
    listID: NativeNodeID,
    slotID: UInt64,
    rootPath: ViewPath,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) -> NativeNodeID? {
    guard let slot = virtualSlots[listID]?[slotID],
      let rowIndex = slot.boundRowIndex
    else {
      return nil
    }
    return bindVirtualRow(
      listID: listID,
      slotID: slotID,
      rowIndex: rowIndex,
      rootPath: rootPath,
      into: &mutations,
      stats: &stats
    )
  }

  /// Marks a row slot as recycled in the native pool: detaches active observation
  /// tracking while keeping the native widget subtree warm for the next bind.
  func recycleVirtualRow(listID: NativeNodeID, slotID: UInt64) {
    guard let slot = virtualSlots[listID]?[slotID] else { return }
    slot.boundRowIndex = nil
    slot.boundItemID = nil
    slot.evaluationGraph.reset()
    LifecycleRegistry.shared.remove(slot.slotRootPath)
  }

  /// Destroys a recycled row slot when the native pool discards it.
  func teardownVirtualRow(
    listID: NativeNodeID,
    slotID: UInt64,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) {
    guard var listSlots = virtualSlots[listID],
      let slot = listSlots.removeValue(forKey: slotID)
    else {
      return
    }
    virtualSlots[listID] = listSlots.isEmpty ? nil : listSlots
    slot.evaluationGraph.reset()
    StateRegistry.shared.removeObserver(slot.slotRootPath)
    if let root = slot.rootNodeID {
      removeSubtree(root, emitRemove: true, into: &mutations, stats: &stats)
    }
  }

  func activeSlotCount(for listID: NativeNodeID) -> Int {
    virtualSlots[listID]?.values.filter { $0.boundRowIndex != nil }.count ?? 0
  }

  // MARK: - Reconciliation internals

  private func rebindActiveSlotsIfNeeded(
    under nodeID: NativeNodeID,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) {
    guard let node = nodes[nodeID] else { return }
    if node.kind == .virtualList, let source = node.virtualListSource,
      let slots = virtualSlots[nodeID]
    {
      for slot in slots.values {
        guard let rowIndex = slot.boundRowIndex, rowIndex < source.count else { continue }
        _ = bindVirtualRow(
          listID: nodeID,
          slotID: slot.slotID,
          rowIndex: rowIndex,
          rootPath: ViewPath(),
          into: &mutations,
          stats: &stats
        )
      }
      return
    }
    for childID in node.children {
      rebindActiveSlotsIfNeeded(under: childID, into: &mutations, stats: &stats)
    }
  }

  private func mountNewSubtree(
    _ node: CoalescedNativeNode,
    parent: NativeNodeID?,
    index: Int,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) -> NativeNodeID {
    let id = allocateID()
    let mounted = MountedNode(
      id: id,
      kind: node.kind,
      key: node.key,
      props: node.props,
      handlers: node.handlers,
      virtualListSource: node.virtualListSource,
      hostedAdapter: node.hostedAdapter
    )
    nodes[id] = mounted
    mutations.append(.create(id: id, kind: node.kind, props: node.props))
    if node.kind == .hostedView, let adapter = node.hostedAdapter {
      pendingHostedSyncs.append((id, adapter))
    }
    if let parent {
      mutations.append(.insert(id: id, parent: parent, index: index))
    }
    stats.createdCount += 1

    if !node.children.isEmpty {
      mounted.children.reserveCapacity(node.children.count)
      for (childIndex, child) in node.children.enumerated() {
        let childID = mountNewSubtree(
          child,
          parent: id,
          index: childIndex,
          into: &mutations,
          stats: &stats
        )
        mounted.children.append(childID)
      }
    }
    return id
  }

  private func removeSubtree(
    _ id: NativeNodeID,
    emitRemove: Bool,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) {
    if let slots = virtualSlots.removeValue(forKey: id) {
      for slot in slots.values {
        slot.evaluationGraph.reset()
        if let slotRoot = slot.rootNodeID {
          removeSubtree(slotRoot, emitRemove: true, into: &mutations, stats: &stats)
        }
      }
    }
    guard let mounted = nodes.removeValue(forKey: id) else { return }
    if mounted.kind == .hostedView {
      pendingHostedSyncs.append((id, nil))
    }
    for childID in mounted.children {
      removeSubtree(childID, emitRemove: false, into: &mutations, stats: &stats)
    }
    if emitRemove {
      mutations.append(.remove(id: id))
      stats.removedCount += 1
    }
  }

  private func reconcileNode(
    oldID: NativeNodeID?,
    new: CoalescedNativeNode,
    parent: NativeNodeID?,
    index: Int,
    reuseRootByKind: Bool,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) -> NativeNodeID {
    guard let oldID, let old = nodes[oldID] else {
      return mountNewSubtree(new, parent: parent, index: index, into: &mutations, stats: &stats)
    }

    let canReuse =
      old.kind == new.kind
      && (reuseRootByKind || old.key == new.key)
    guard canReuse else {
      removeSubtree(oldID, emitRemove: true, into: &mutations, stats: &stats)
      return mountNewSubtree(new, parent: parent, index: index, into: &mutations, stats: &stats)
    }

    old.key = new.key
    old.handlers = new.handlers
    old.virtualListSource = new.virtualListSource
    if new.kind == .hostedView {
      old.hostedAdapter = new.hostedAdapter
      pendingHostedSyncs.append((oldID, new.hostedAdapter))
    }

    let changed = new.props.changedFields(from: old.props)
    if !changed.isEmpty {
      old.props = new.props
      mutations.append(.updateProps(id: oldID, changed: changed, props: new.props))
      stats.updatedCount += 1
    }

    reconcileChildren(
      parentID: oldID,
      oldChildIDs: old.children,
      newChildren: new.children,
      reuseByPosition: reuseRootByKind,
      into: &mutations,
      stats: &stats
    )
    return oldID
  }

  private func reconcileChildren(
    parentID: NativeNodeID,
    oldChildIDs: [NativeNodeID],
    newChildren: [CoalescedNativeNode],
    reuseByPosition: Bool,
    into mutations: inout [NativeMutation],
    stats: inout NativeRenderStats
  ) {
    guard let parent = nodes[parentID] else { return }

    // Fast path: identical sibling count and matching keys (or kinds in recycled row).
    if oldChildIDs.count == newChildren.count {
      var fastMatch = true
      for i in 0..<oldChildIDs.count {
        guard let oldChild = nodes[oldChildIDs[i]] else {
          fastMatch = false
          break
        }
        let matches =
          oldChild.kind == newChildren[i].kind
          && (reuseByPosition || oldChild.key == newChildren[i].key)
        if !matches {
          fastMatch = false
          break
        }
      }
      if fastMatch {
        for i in 0..<newChildren.count {
          _ = reconcileNode(
            oldID: oldChildIDs[i],
            new: newChildren[i],
            parent: parentID,
            index: i,
            reuseRootByKind: reuseByPosition,
            into: &mutations,
            stats: &stats
          )
        }
        return
      }
    }

    // General keyed diff path.
    var oldByKey: [NativeNodeKey: NativeNodeID] = [:]
    oldByKey.reserveCapacity(oldChildIDs.count)
    for id in oldChildIDs {
      if let child = nodes[id], oldByKey[child.key] == nil {
        oldByKey[child.key] = id
      }
    }

    let newKeySet = Set(newChildren.map(\.key))
    for id in oldChildIDs.reversed() {
      if let child = nodes[id], !newKeySet.contains(child.key) {
        removeSubtree(id, emitRemove: true, into: &mutations, stats: &stats)
      }
    }

    var liveKeys = oldChildIDs.compactMap { id -> NativeNodeKey? in
      guard let child = nodes[id], newKeySet.contains(child.key) else { return nil }
      return child.key
    }

    var nextChildIDs: [NativeNodeID] = []
    nextChildIDs.reserveCapacity(newChildren.count)

    for (index, newChild) in newChildren.enumerated() {
      if let matchedID = oldByKey[newChild.key], let oldChild = nodes[matchedID] {
        let currentPosition = liveKeys.firstIndex(of: newChild.key) ?? index
        let kindChanged = oldChild.kind != newChild.kind
        if !kindChanged && currentPosition != index {
          mutations.append(.move(id: matchedID, parent: parentID, index: index))
          liveKeys.remove(at: currentPosition)
          liveKeys.insert(newChild.key, at: index)
        }
        let resultingID = reconcileNode(
          oldID: matchedID,
          new: newChild,
          parent: parentID,
          index: index,
          reuseRootByKind: false,
          into: &mutations,
          stats: &stats
        )
        if kindChanged {
          if let pos = liveKeys.firstIndex(of: newChild.key) {
            liveKeys.remove(at: pos)
          }
          liveKeys.insert(newChild.key, at: min(index, liveKeys.count))
        }
        nextChildIDs.append(resultingID)
      } else {
        let createdID = mountNewSubtree(
          newChild,
          parent: parentID,
          index: index,
          into: &mutations,
          stats: &stats
        )
        liveKeys.insert(newChild.key, at: min(index, liveKeys.count))
        nextChildIDs.append(createdID)
      }
    }

    parent.children = nextChildIDs
  }
}
