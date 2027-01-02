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
    var snapshot: NativeBridgeNodeSnapshot {
      NativeBridgeNodeSnapshot(
        id: id, kind: kind, frame: frame, scrollContentSize: scrollContentSize,
        props: NativeBridgePropsSummary(props: props))
    }
    var handlers: NativeNodeHandlers
    var virtualListSource: NativeVirtualListSource?
    var hostedAdapter: AnyObject?
    var geometryKey: AnyHashable?
    var coalescedToken: UInt64
    var containsVirtualList: Bool
    var sourceElementID: NodeID
    var isVectorImagePath: Bool
    var parentID: NativeNodeID? = nil
    var frame: Rect = .zero
    var hasCommittedFrame: Bool = false
    var scrollContentSize: Size? = nil
    var scrollOffset: Point = .zero
    var scrollTargetBox: ScrollTargetBox? = nil

    init(
      id: NativeNodeID,
      kind: NativeNodeKind,
      key: NativeNodeKey,
      props: NativeNodeProps,
      handlers: NativeNodeHandlers,
      virtualListSource: NativeVirtualListSource?,
      hostedAdapter: AnyObject? = nil,
      geometryKey: AnyHashable? = nil,
      coalescedToken: UInt64 = 0,
      containsVirtualList: Bool = false,
      sourceElementID: NodeID = NodeID(rawValue: 0),
      isVectorImagePath: Bool = false
    ) {
      self.id = id
      self.kind = kind
      self.key = key
      self.props = props
      self.handlers = handlers
      self.virtualListSource = virtualListSource
      self.hostedAdapter = hostedAdapter
      self.geometryKey = geometryKey
      self.coalescedToken = coalescedToken
      self.containsVirtualList = containsVirtualList
      self.sourceElementID = sourceElementID
      self.isVectorImagePath = isVectorImagePath
    }
  }

  final class VirtualRowSlot {
    let listID: NativeNodeID
    let slotID: UInt64
    let slotRootPath = ViewPath()
    var rootNodeID: NativeNodeID?
    var boundRowIndex: Int?
    var boundItemID: AnyHashable?
    var lastExtent: Double?
    var lastBoundSourceRevision: UInt64 = 0
    var lastBoundListSize: Size = .zero
    var lastBoundSlotSize: Size = .zero
    var lastBoundSlotConstraint: Double?
    var lastBoundUsesNativeMenuPicker: Bool = true
    var previousNormalized: Element?
    var previousLaidOut: Element?
    var previousResolvedScheme: ColorScheme?
    var elementIDAllocator = NodeIDAllocator()
    var layoutEngine: LayoutEngine?
    var coalesceCache: NativeNodeCoalescer.CoalesceCache?
    let evaluationGraph = EvaluationGraph()

    init(listID: NativeNodeID, slotID: UInt64) {
      self.listID = listID
      self.slotID = slotID
    }

    func resetRenderState() {
      lastBoundSlotSize = .zero
      lastBoundSlotConstraint = nil
      lastBoundUsesNativeMenuPicker = true
      previousNormalized = nil
      previousLaidOut = nil
      previousResolvedScheme = nil
      elementIDAllocator = NodeIDAllocator()
      layoutEngine = nil
      coalesceCache?.invalidateSubtrees()
    }
  }

  private var nextID: UInt32 = 1
  // Installed only for consumers of the retained bridge. A structural edit
  // invalidates the entire journal, so it never holds more IDs than live nodes.
  final class BridgeChanges {
    var dirty = Set<NativeNodeID>()
    let positions: [NativeNodeID: Int]
    init(_ items: [SnapshotTreeItem<NativeNodeID, NativeBridgeNodeSnapshot>]) {
      positions = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.key, $0) })
    }
  }
  var bridgeChanges: BridgeChanges?
  private var observedScrollViews = Set<NativeNodeID>()
  private var nodes: [NativeNodeID: MountedNode] = [:]
  private var nativeIDByElementID: [NodeID: NativeNodeID] = [:]
  private var virtualSlots: [NativeNodeID: [UInt64: VirtualRowSlot]] = [:]
  /// Per-list `O(log N)` Fenwick extent index (replaces `O(rowIndex)` linear scan
  /// and full dictionary copy on every pointer/hit-test query).
  private var measuredExtentIndices: [NativeNodeID: MeasuredExtentIndex] = [:]
  /// Cached `itemID -> rowIndex` lookup table per `(listID, source.revision)` for
  /// `O(1)` `ScrollViewReader.scrollTo(id)` lookups.
  private var virtualListIDIndices: [NativeNodeID: (revision: UInt64, map: [AnyHashable: Int])] = [:]
  private var sortedBoundSlotsCache: [NativeNodeID: [VirtualRowSlot]] = [:]
  private var slotOwnerByRootID: [NativeNodeID: (listID: NativeNodeID, slotID: UInt64)] = [:]
  /// Optional host callback returning a bound slot's live viewport-relative frame.
  var virtualSlotFrameProvider: ((NativeNodeID, UInt64) -> Rect?)?
  private(set) var rootID: NativeNodeID?
  private(set) var overlayIDs: [NativeNodeID] = []
  private var anchorNodeIDs: [AnyHashable: NativeNodeID] = [:]
  private var pendingScrollTargets: [(scrollNodeID: NativeNodeID, target: ScrollTarget, complete: (() -> Void)?)] = []
  private var scrollTargetBoxes: [NativeNodeID: ScrollTargetBox] = [:]
  private struct LayoutScrollGeometrySignature: Equatable {
    let contentSize: Size
    let containerSize: Size
    let insets: EdgeInsets
  }
  private var lastLayoutScrollGeometry: [NativeNodeID: LayoutScrollGeometrySignature] = [:]

  /// Called when an `@Observable` read inside an active virtual row slot mutates.
  var onSlotInvalidated: ((NativeNodeID, UInt64) -> Void)?
  /// Called when a `ScrollViewProxy.scrollTo(...)` writes into a mounted `ScrollTargetBox`.
  var onScrollTargetRequested: (() -> Void)?
  /// Shared coalesce / scaled-vector cache wired by `NativeRenderer`.
  weak var coalesceCache: NativeNodeCoalescer.CoalesceCache?
  /// Pending hosted-view updates flushed right after backend mutations commit.
  private var pendingHostedSyncs: [(NativeNodeID, AnyObject?)] = []

  /// Returns mounted `.scrollView` nodes with `.onScrollGeometryChange` handlers
  /// whose layout-computed `(contentSize, containerSize, insets)` changed since
  /// the last layout pass (including initial mount, before any native scroll).
  /// Preserves external native scroll updates when layout metrics are unchanged.
  func collectChangedScrollGeometries()
    -> [(id: NativeNodeID, offset: Point, contentSize: Size, containerSize: Size)]
  {
    var results: [(id: NativeNodeID, offset: Point, contentSize: Size, containerSize: Size)] = []
    for id in observedScrollViews {
      guard let node = nodes[id] else { continue }
      guard let contentSize = node.scrollContentSize,
        contentSize.width > 0 || contentSize.height > 0,
        node.frame.width > 0 || node.frame.height > 0
      else {
        continue
      }
      let containerSize = node.frame.size
      let sig = LayoutScrollGeometrySignature(
        contentSize: contentSize,
        containerSize: containerSize,
        insets: node.props.scrollContentInsets
      )
      if let prev = lastLayoutScrollGeometry[id],
        abs(prev.contentSize.width - sig.contentSize.width) <= 0.5,
        abs(prev.contentSize.height - sig.contentSize.height) <= 0.5,
        abs(prev.containerSize.width - sig.containerSize.width) <= 0.5,
        abs(prev.containerSize.height - sig.containerSize.height) <= 0.5,
        prev.insets == sig.insets
      {
        continue
      }
      lastLayoutScrollGeometry[id] = sig
      results.append((id: id, offset: node.scrollOffset, contentSize: contentSize, containerSize: containerSize))
    }
    return results
  }

  func drainHostedSyncs() -> [(NativeNodeID, AnyObject?)] {
    let items = pendingHostedSyncs
    pendingHostedSyncs.removeAll(keepingCapacity: true)
    return items
  }

  /// Dispatches a key press through mounted overlays (topmost first) and root
  /// `.onKeyPress` / `.onSubmit` / `.keyboardShortcut` handlers (innermost first).
  func dispatchKeyPress(_ press: KeyPress) -> Bool {
    for overlayID in overlayIDs.reversed() {
      if dispatchKeyPressRecursive(nodeID: overlayID, press: press) { return true }
    }
    guard let rootID else { return false }
    return dispatchKeyPressRecursive(nodeID: rootID, press: press)
  }

  private static func matchesShortcut(_ shortcut: KeyboardShortcut, press: KeyPress) -> Bool {
    guard shortcut.key.character.lowercased() == press.key.character.lowercased() else {
      return false
    }
    let want = shortcut.modifiers
    if want.isEmpty {
      return press.modifiers.isEmpty
    }
    let wantCmd = want.contains(.command)
    let hasCmdOrCtrl = press.modifiers.contains(.command) || press.modifiers.contains(.control)
    if wantCmd && !hasCmdOrCtrl { return false }
    if want.contains(.shift) != press.modifiers.contains(.shift) { return false }
    if want.contains(.option) != press.modifiers.contains(.option) { return false }
    if !wantCmd && want.contains(.control) != press.modifiers.contains(.control) { return false }
    return true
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
    if let shortcut = node.props.keyboardShortcut,
      Self.matchesShortcut(shortcut, press: press),
      let action = node.handlers.action
    {
      action()
      return true
    }
    if press.key == .return, let submit = node.handlers.submitAction {
      submit()
      return true
    }
    if press.key == .escape, let dismiss = node.handlers.dismissAction {
      dismiss()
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

  func overlayNodeID(forExplicitKey key: AnyHashable) -> NativeNodeID? {
    let target = NativeNodeKey.explicit(key)
    for id in overlayIDs {
      if nodes[id]?.key == target { return id }
    }
    return nil
  }

  @discardableResult
  func updateOverlayFrame(_ id: NativeNodeID, frame: Rect) -> Bool {
    guard let node = nodes[id], overlayIDs.contains(id) else { return false }
    guard !node.hasCommittedFrame || Self.framesDiffer(node.frame, frame) else { return false }
    node.frame = frame
    node.hasCommittedFrame = true
    bridgeChanges?.dirty.insert(id)
    return true
  }

  func firstNodeID(of kind: NativeNodeKind) -> NativeNodeID? {
    nodes.values.first(where: { $0.kind == kind })?.id
  }

  var liveNodeCount: Int { nodes.count }

  func reset() {
    for slots in virtualSlots.values {
      for slot in slots.values {
        slot.resetRenderState()
        slot.evaluationGraph.reset()
        StateRegistry.shared.removeObserver(slot.slotRootPath)
      }
    }
    virtualSlots.removeAll()
    measuredExtentIndices.removeAll()
    virtualListIDIndices.removeAll()
    sortedBoundSlotsCache.removeAll()
    slotOwnerByRootID.removeAll()
    bridgeChanges = nil
    observedScrollViews.removeAll()
    lastLayoutScrollGeometry.removeAll()
    nodes.removeAll()
    nativeIDByElementID.removeAll()
    rootID = nil
    overlayIDs.removeAll()
    anchorNodeIDs.removeAll()
    pendingScrollTargets.removeAll()
    for box in scrollTargetBoxes.values {
      box.onRequest = nil
    }
    scrollTargetBoxes.removeAll()
  }

  private func registerScrollTargetBox(_ box: ScrollTargetBox?, for scrollNodeID: NativeNodeID) {
    let prev = scrollTargetBoxes[scrollNodeID]
    if prev === box {
      if let box, box.onRequest == nil {
        box.onRequest = { [weak self] in
          self?.onScrollTargetRequested?()
        }
      }
      return
    }
    if let prev {
      scrollTargetBoxes.removeValue(forKey: scrollNodeID)
      if !scrollTargetBoxes.values.contains(where: { $0 === prev }) {
        prev.onRequest = nil
      }
    }
    if let box {
      scrollTargetBoxes[scrollNodeID] = box
      box.onRequest = { [weak self] in
        self?.onScrollTargetRequested?()
      }
    }
  }

  private func unregisterScrollTargetBox(for scrollNodeID: NativeNodeID) {
    if let removed = scrollTargetBoxes.removeValue(forKey: scrollNodeID) {
      if !scrollTargetBoxes.values.contains(where: { $0 === removed }) {
        removed.onRequest = nil
      }
    }
  }

  func drainPendingScrollTargets(into mutations: inout [NativeMutation]) {
    let scrollTargets = pendingScrollTargets
    pendingScrollTargets.removeAll(keepingCapacity: true)
    for req in scrollTargets {
      if let (listID, rowIdx) = findVirtualListItem(under: req.scrollNodeID, targetID: req.target.id) {
        mutations.append(.scrollToItem(listID: listID, index: rowIdx))
      }
      req.complete?()
    }
    guard !scrollTargetBoxes.isEmpty else { return }
    var unmatchedBoxes: [ObjectIdentifier: ScrollTargetBox] = [:]
    for (scrollNodeID, box) in scrollTargetBoxes {
      guard let target = box.pending else { continue }
      let boxID = ObjectIdentifier(box)
      if let (listID, rowIdx) = findVirtualListItem(under: scrollNodeID, targetID: target.id) {
        mutations.append(.scrollToItem(listID: listID, index: rowIdx))
        _ = box.takePending()
        unmatchedBoxes.removeValue(forKey: boxID)
      } else {
        unmatchedBoxes[boxID] = box
      }
    }
    for box in unmatchedBoxes.values {
      _ = box.takePending()
    }
  }

  private static func framesDiffer(_ a: Rect, _ b: Rect) -> Bool {
    abs(a.origin.x - b.origin.x) > 1e-3
      || abs(a.origin.y - b.origin.y) > 1e-3
      || abs(a.size.width - b.size.width) > 1e-3
      || abs(a.size.height - b.size.height) > 1e-3
  }

  private static func sizesDiffer(_ a: Size, _ b: Size) -> Bool {
    abs(a.width - b.width) > 1e-3 || abs(a.height - b.height) > 1e-3
  }

  /// Reconciles a newly coalesced root tree and hoisted overlays against the
  /// persistent arena, emitting only minimal structural and property-delta mutations.
  func commitRoot(
    _ next: CoalescedNativeNode,
    overlays: [CoalescedNativeNode] = [],
    into mutations: inout [NativeMutation],
    frameUpdates: inout [(NativeNodeID, Rect)],
    scrollContentSizes: inout [(NativeNodeID, Size)],
    slotExtentUpdates: inout [(NativeNodeID, UInt64, Double)],
    engineLayout: LayoutEngine,
    stats: inout NativeRenderStats
  ) {
    anchorNodeIDs.removeAll(keepingCapacity: true)
    pendingScrollTargets.removeAll(keepingCapacity: true)

    let oldRootID = rootID
    let newRootID = reconcileNode(
      oldID: oldRootID,
      new: next,
      parent: nil,
      index: 0,
      reuseRootByKind: false,
      into: &mutations,
      frameUpdates: &frameUpdates,
      scrollContentSizes: &scrollContentSizes,
      stats: &stats
    )
    if oldRootID != newRootID {
      rootID = newRootID
      mutations.append(.setRoot(id: newRootID))
    }

    // Reconcile root-level hoisted overlays (Popover, Menu, ContextMenu, Alert, Sheet, Dialog).
    if !overlayIDs.isEmpty || !overlays.isEmpty {
      bridgeChanges = nil
      let resolvedOverlays = overlays.map { resolvePopupAnchors($0) }
      overlayIDs = reconcileKeyedChildren(
        old: overlayIDs,
        new: resolvedOverlays,
        oldKey: { nodes[$0]?.key },
        newKey: { $0.key },
        trackOrder: true,
        removeOld: { id in
          removeSubtree(id, emitRemove: true, into: &mutations, stats: &stats)
        },
        kindChanged: { oldID, newChild in
          guard let old = nodes[oldID] else { return true }
          return !isStructurallyCompatible(old: old, new: newChild)
        },
        moveOld: { oldID, index in
          mutations.append(.move(id: oldID, parent: nil, index: index))
        },
        reconcileMatch: { oldID, newChild, index in
          let mountedID = reconcileNode(
            oldID: oldID,
            new: newChild,
            parent: nil,
            index: index,
            reuseRootByKind: false,
            into: &mutations,
            frameUpdates: &frameUpdates,
            scrollContentSizes: &scrollContentSizes,
            stats: &stats
          )
          if mountedID != oldID {
            mutations.append(.insert(id: mountedID, parent: nil, index: index))
          }
          return mountedID
        },
        createNew: { newChild, index in
          let mountedID = mountNewSubtree(
            newChild,
            parent: nil,
            index: index,
            into: &mutations,
            frameUpdates: &frameUpdates,
            scrollContentSizes: &scrollContentSizes,
            stats: &stats
          )
          mutations.append(.insert(id: mountedID, parent: nil, index: index))
          return mountedID
        }
      )
    }

    // Rebind only currently visible bound virtual-list slots whose data source updated.
    if !virtualSlots.isEmpty {
      rebindActiveSlotsIfNeeded(
        under: newRootID,
        into: &mutations,
        frameUpdates: &frameUpdates,
        scrollContentSizes: &scrollContentSizes,
        slotExtentUpdates: &slotExtentUpdates,
        engineLayout: engineLayout,
        stats: &stats
      )
    }

    // Process programmatic `ScrollViewReader.scrollTo(...)` requests.
    drainPendingScrollTargets(into: &mutations)
  }

  private func resolvePopupAnchors(_ node: CoalescedNativeNode) -> CoalescedNativeNode {
    var copy = node
    if let token = copy.popupAnchorToken, let anchorID = anchorNodeIDs[token] {
      copy.props.popupAnchorID = anchorID
    }
    if !copy.children.isEmpty {
      copy.children = copy.children.map { resolvePopupAnchors($0) }
    }
    return copy
  }

  private func findVirtualListItem(
    under nodeID: NativeNodeID,
    targetID: AnyHashable
  ) -> (NativeNodeID, Int)? {
    guard let node = nodes[nodeID] else { return nil }
    if node.kind == .virtualList, let source = node.virtualListSource {
      if let boundIdx = measuredExtentIndices[nodeID]?.index(for: targetID),
        boundIdx >= 0, boundIdx < source.count,
        source.itemID(at: boundIdx) == targetID
      {
        return (nodeID, boundIdx)
      }
      if let cached = virtualListIDIndices[nodeID], cached.revision == source.revision {
        if let idx = cached.map[targetID] {
          return (nodeID, idx)
        }
        return nil
      }
      var idMap: [AnyHashable: Int] = [:]
      idMap.reserveCapacity(source.count)
      for idx in 0..<source.count {
        let itemID = source.itemID(at: idx)
        if idMap[itemID] == nil {
          idMap[itemID] = idx
        }
      }
      virtualListIDIndices[nodeID] = (revision: source.revision, map: idMap)
      if let idx = idMap[targetID] {
        return (nodeID, idx)
      }
      return nil
    }
    for childID in node.children {
      if let found = findVirtualListItem(under: childID, targetID: targetID) {
        return found
      }
    }
    if node.kind == .scrollView {
      let hasTopAnchor = node.children.contains { childID in
        guard let child = nodes[childID] else { return false }
        return child.key == .explicit(targetID) && child.frame.minY <= 1.0
      }
      if hasTopAnchor,
        let listID = node.children.first(where: {
          nodes[$0]?.kind == .virtualList && (nodes[$0]?.virtualListSource?.count ?? 0) > 0
        })
      {
        return (listID, 0)
      }
    }
    return nil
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
    frameUpdates: inout [(NativeNodeID, Rect)],
    scrollContentSizes: inout [(NativeNodeID, Size)],
    slotExtentUpdates: inout [(NativeNodeID, UInt64, Double)],
    engineLayout: LayoutEngine,
    stats: inout NativeRenderStats,
    invalidateEvaluationGraph: Bool = true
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
        change: { [weak self, listID, slotID, weak slot] in
          slot?.evaluationGraph.invalidateAll()
          self?.onSlotInvalidated?(listID, slotID)
        },
        stateChange: { [weak self, listID, slotID, weak slot] key in
          if StateRegistry.shared.isPublishedKey(key),
            let slot, !slot.evaluationGraph.hasReaders(for: key)
          {
            return
          }
          slot?.evaluationGraph.invalidate(key)
          self?.onSlotInvalidated?(listID, slotID)
        }
      )
      listSlots[slotID] = slot
      virtualSlots[listID] = listSlots
    }

    let itemID = source.itemID(at: rowIndex)
    let isReuse = slot.rootNodeID != nil
    let sameItem = isReuse && slot.boundItemID == itemID
    let rowPath = slot.slotRootPath.appending(id: source.key).appending(id: itemID)

    let viewportW = listNode.frame.width
    let viewportH = listNode.frame.height
    let slotConstraint: Double?
    if source.axis == .vertical {
      if source.gridLanes > 1 && viewportW > 0 {
        slotConstraint = max(
          0,
          (viewportW - Double(source.gridLanes - 1) * source.spacing) / Double(source.gridLanes)
        )
      } else if viewportW > 0 {
        slotConstraint = viewportW
      } else {
        slotConstraint = nil
      }
    } else {
      if source.gridLanes > 1 && viewportH > 0 {
        slotConstraint = max(
          0,
          (viewportH - Double(source.gridLanes - 1) * source.spacing) / Double(source.gridLanes)
        )
      } else if viewportH > 0 {
        slotConstraint = viewportH
      } else {
        slotConstraint = nil
      }
    }
    let constraintUnchanged: Bool = {
      switch (slot.lastBoundSlotConstraint, slotConstraint) {
      case (nil, nil): return true
      case (let a?, let b?): return abs(a - b) <= 1e-3
      default: return false
      }
    }()
    let rowScheme = source.capturedEnvironment.colorScheme
    let usesNativeMenuPicker = source.capturedEnvironment.usesNativeMenuPicker

    // Skip redundant host rebinds (e.g. WinUI VirtualList re-invoking bind for an
    // already-bound slot) when item, source revision, cross-axis constraint, and
    // environment inputs are all unchanged.
    if sameItem, invalidateEvaluationGraph,
      slot.lastBoundSourceRevision == source.revision,
      constraintUnchanged,
      slot.previousResolvedScheme == rowScheme,
      slot.lastBoundUsesNativeMenuPicker == usesNativeMenuPicker,
      let existingRootID = slot.rootNodeID,
      nodes[existingRootID] != nil
    {
      let rowIndexChanged = slot.boundRowIndex != rowIndex
      slot.boundRowIndex = rowIndex
      slot.lastBoundListSize = listNode.frame.size
      if rowIndexChanged {
        sortedBoundSlotsCache.removeValue(forKey: listID)
      }
      stats.reusedSlotBinds += 1
      return existingRootID
    }

    let evalStart = Date.timeIntervalSinceReferenceDate
    let savedEnv = EnvironmentValues.current
    EnvironmentValues.current = source.capturedEnvironment
    defer { EnvironmentValues.current = savedEnv }

    if !sameItem {
      slot.resetRenderState()
      slot.evaluationGraph.reset()
    } else if invalidateEvaluationGraph {
      slot.evaluationGraph.markRootDirty()
    }
    StateRegistry.shared.begin(root: slot.slotRootPath)
    LifecycleRegistry.shared.begin(root: slot.slotRootPath)
    let savedActiveRoot = LifecycleRegistry.shared.activeRoot
    LifecycleRegistry.shared.activeRoot = ObjectIdentifier(slot.slotRootPath)
    // GeometryReader builds descendants during placement. Keep the row's live
    // set open through layout and preference resolution, just like a window root.
    defer {
      LifecycleRegistry.shared.activeRoot = savedActiveRoot
      StateRegistry.shared.withCommittedLiveSet(root: slot.slotRootPath) {
        LifecycleRegistry.shared.commit(root: slot.slotRootPath)
      }
      StateRegistry.shared.end(root: slot.slotRootPath)
    }
    var raw = slot.evaluationGraph.evaluateRoot {
      source.makeRowElement(at: rowIndex, path: rowPath)
    }
    stats.evaluateMs += (Date.timeIntervalSinceReferenceDate - evalStart) * 1000

    let coalesceStart = Date.timeIntervalSinceReferenceDate
    raw = normalize(raw, previous: sameItem ? slot.previousNormalized : nil)
    slot.previousNormalized = raw
    let resolvePrev = (sameItem && slot.previousResolvedScheme == rowScheme) ? slot.previousLaidOut : nil
    resolveEnvironment(&raw, colorScheme: rowScheme, previous: resolvePrev)
    var slotEngine: LayoutEngine
    if let existing = slot.layoutEngine,
      (existing.leafMeasurer as AnyObject?) === (engineLayout.leafMeasurer as AnyObject?)
    {
      slotEngine = existing
    } else {
      slotEngine = engineLayout.makeChildEngineSharingLeafCaches()
    }
    let slotSize: Size
    if source.axis == .vertical {
      if raw.reusesLayout, sameItem, constraintUnchanged, let prevLaidOut = resolvePrev {
        slotSize = Size(width: slotConstraint ?? prevLaidOut.frame.width, height: prevLaidOut.frame.height)
      } else {
        let proposal = ProposedViewSize(width: slotConstraint.map { CGFloat($0) }, height: nil)
        let measured = slotEngine.measure(raw, proposal)
        slotSize = Size(width: slotConstraint ?? measured.width, height: measured.height)
      }
    } else {
      if raw.reusesLayout, sameItem, constraintUnchanged, let prevLaidOut = resolvePrev {
        slotSize = Size(width: prevLaidOut.frame.width, height: slotConstraint ?? prevLaidOut.frame.height)
      } else {
        let proposal = ProposedViewSize(width: nil, height: slotConstraint.map { CGFloat($0) })
        let measured = slotEngine.measure(raw, proposal)
        slotSize = Size(width: measured.width, height: slotConstraint ?? measured.height)
      }
    }
    if raw.reusesLayout, sameItem, constraintUnchanged,
      resolvePrev?.hasDynamicLayout != true,
      let existingRootID = slot.rootNodeID,
      let existingRoot = nodes[existingRootID],
      !Self.sizesDiffer(slot.lastBoundSlotSize, slotSize),
      slot.lastBoundUsesNativeMenuPicker == usesNativeMenuPicker,
      !existingRoot.containsVirtualList,
      existingRoot.kind != .hostedView
    {
      let rowIndexChanged = slot.boundRowIndex != rowIndex
      slot.boundRowIndex = rowIndex
      slot.lastBoundSlotConstraint = slotConstraint
      slot.lastBoundSourceRevision = source.revision
      slot.lastBoundListSize = listNode.frame.size
      if rowIndexChanged {
        sortedBoundSlotsCache.removeValue(forKey: listID)
      }
      stats.coalesceMs += (Date.timeIntervalSinceReferenceDate - coalesceStart) * 1000
      if isReuse {
        stats.reusedSlotBinds += 1
      }
      return existingRootID
    }
    // Native frames stay slot-local. Global geometry also includes the
    // list's ancestors and the live (possibly scrolled) slot position.
    let listOrigin = rootOrigin(of: listNode)
    let offset = virtualSlotOrigin(listNode: listNode, slot: slot, row: rowIndex)
    let savedOrigins = GeometryContext.current
    GeometryContext.current[GeometryContext.Root.window] = CGPoint(
      x: -listOrigin.x - offset.x, y: -listOrigin.y - offset.y)
    _ = slotEngine.layout(
      root: &raw,
      in: slotSize,
      animator: nil,
      evaluations: slot.evaluationGraph,
      previous: resolvePrev,
      renderPass: 0,
      now: 0
    )
    GeometryContext.current = savedOrigins
    markHasPreferences(&raw)
    _ = resolvePreferences(raw)
    assignKeys(&raw)
    var noCommands: [RenderCommand]? = nil
    if let prev = resolvePrev {
      reconcile(
        old: prev,
        new: &raw,
        parent: nil,
        index: 0,
        commands: &noCommands,
        allocator: &slot.elementIDAllocator
      )
    } else {
      mountSubtree(
        &raw,
        parent: nil,
        index: 0,
        commands: &noCommands,
        allocator: &slot.elementIDAllocator
      )
    }
    slot.layoutEngine = slotEngine
    slot.previousLaidOut = raw
    slot.previousResolvedScheme = rowScheme
    slot.lastBoundSlotConstraint = slotConstraint
    slot.lastBoundSlotSize = slotSize
    slot.lastBoundUsesNativeMenuPicker = usesNativeMenuPicker
    let slotCoalesceCache: NativeNodeCoalescer.CoalesceCache
    if let existingCache = slot.coalesceCache {
      slotCoalesceCache = existingCache
    } else {
      let created = coalesceCache.map { NativeNodeCoalescer.CoalesceCache(sharingVectorCacheFrom: $0) }
        ?? NativeNodeCoalescer.CoalesceCache()
      slot.coalesceCache = created
      slotCoalesceCache = created
    }
    let coalesced = NativeNodeCoalescer.coalesceEngineLayoutVirtualRow(
      raw,
      slotSize: slotSize,
      colorScheme: rowScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      cache: slotCoalesceCache
    )
    stats.coalesceMs += (Date.timeIntervalSinceReferenceDate - coalesceStart) * 1000

    let recStart = Date.timeIntervalSinceReferenceDate
    let oldSlotRoot = slot.rootNodeID
    // Key optimization: when recycling across different items (`!sameItem`), match
    // by `kind` so native controls mutate in place with 0 creations/destructions;
    // when rebinding the same item, keep keyed reconciliation so unchanged
    // `Equatable` children hit the O(1) `coalescedToken` skip.
    let boundRootID = reconcileNode(
      oldID: oldSlotRoot,
      new: coalesced,
      parent: nil,
      index: 0,
      reuseRootByKind: !sameItem,
      into: &mutations,
      frameUpdates: &frameUpdates,
      scrollContentSizes: &scrollContentSizes,
      stats: &stats
    )
    stats.reconcileMs += (Date.timeIntervalSinceReferenceDate - recStart) * 1000

    let extent = source.axis == .vertical ? slotSize.height : slotSize.width
    if extent > 0 {
      recordMeasuredRowExtent(
        listID: listID,
        source: source,
        rowIndex: rowIndex,
        itemID: itemID,
        extent: extent
      )
    }
    if let prevExtent = slot.lastExtent {
      if abs(prevExtent - extent) > 1e-3 && extent > 0 {
        slotExtentUpdates.append((listID, slotID, extent))
      }
    }
    slot.lastExtent = extent

    if let oldSlotRoot, oldSlotRoot != boundRootID {
      slotOwnerByRootID.removeValue(forKey: oldSlotRoot)
    }
    slotOwnerByRootID[boundRootID] = (listID: listID, slotID: slotID)
    slot.rootNodeID = boundRootID
    slot.boundRowIndex = rowIndex
    slot.boundItemID = itemID
    slot.lastBoundSourceRevision = source.revision
    slot.lastBoundListSize = listNode.frame.size
    sortedBoundSlotsCache.removeValue(forKey: listID)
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
    frameUpdates: inout [(NativeNodeID, Rect)],
    scrollContentSizes: inout [(NativeNodeID, Size)],
    slotExtentUpdates: inout [(NativeNodeID, UInt64, Double)],
    engineLayout: LayoutEngine,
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
      frameUpdates: &frameUpdates,
      scrollContentSizes: &scrollContentSizes,
      slotExtentUpdates: &slotExtentUpdates,
      engineLayout: engineLayout,
      stats: &stats,
      invalidateEvaluationGraph: false
    )
  }

  /// Marks a row slot as recycled in the native pool: detaches active observation
  /// tracking while keeping the native widget subtree warm for the next bind.
  func recycleVirtualRow(listID: NativeNodeID, slotID: UInt64) {
    guard let slot = virtualSlots[listID]?[slotID] else { return }
    slot.boundRowIndex = nil
    slot.boundItemID = nil
    slot.lastExtent = nil
    slot.lastBoundSourceRevision = 0
    slot.lastBoundListSize = .zero
    sortedBoundSlotsCache.removeValue(forKey: listID)
    slot.resetRenderState()
    slot.evaluationGraph.reset()
    StateRegistry.shared.begin(root: slot.slotRootPath)
    StateRegistry.shared.withCommittedLiveSet(root: slot.slotRootPath) {
      LifecycleRegistry.shared.remove(slot.slotRootPath, fireDisappear: true)
    }
    StateRegistry.shared.end(root: slot.slotRootPath)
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
    sortedBoundSlotsCache.removeValue(forKey: listID)
    let wasBound = slot.boundRowIndex != nil
    slot.boundRowIndex = nil
    slot.boundItemID = nil
    slot.lastExtent = nil
    slot.resetRenderState()
    slot.evaluationGraph.reset()
    if wasBound {
      StateRegistry.shared.begin(root: slot.slotRootPath)
      StateRegistry.shared.withCommittedLiveSet(root: slot.slotRootPath) {
        LifecycleRegistry.shared.remove(slot.slotRootPath, fireDisappear: true)
      }
      StateRegistry.shared.end(root: slot.slotRootPath)
    }
    StateRegistry.shared.removeObserver(slot.slotRootPath)
    if let root = slot.rootNodeID {
      slotOwnerByRootID.removeValue(forKey: root)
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
    frameUpdates: inout [(NativeNodeID, Rect)],
    scrollContentSizes: inout [(NativeNodeID, Size)],
    slotExtentUpdates: inout [(NativeNodeID, UInt64, Double)],
    engineLayout: LayoutEngine,
    stats: inout NativeRenderStats
  ) {
    guard let node = nodes[nodeID], node.containsVirtualList else { return }
    if node.kind == .virtualList, let source = node.virtualListSource,
      let slots = virtualSlots[nodeID]
    {
      for slot in slots.values {
        guard let rowIndex = slot.boundRowIndex, rowIndex < source.count else { continue }
        let revisionChanged = slot.lastBoundSourceRevision != source.revision
        let crossAxisChanged =
          source.axis == .vertical
          ? abs(slot.lastBoundListSize.width - node.frame.width) > 1e-3
          : abs(slot.lastBoundListSize.height - node.frame.height) > 1e-3
        if !revisionChanged && !crossAxisChanged {
          slot.lastBoundListSize = node.frame.size
          continue
        }
        _ = bindVirtualRow(
          listID: nodeID,
          slotID: slot.slotID,
          rowIndex: rowIndex,
          rootPath: ViewPath(),
          into: &mutations,
          frameUpdates: &frameUpdates,
          scrollContentSizes: &scrollContentSizes,
          slotExtentUpdates: &slotExtentUpdates,
          engineLayout: engineLayout,
          stats: &stats,
          invalidateEvaluationGraph: revisionChanged
        )
      }
      return
    }
    for childID in node.children {
      rebindActiveSlotsIfNeeded(
        under: childID,
        into: &mutations,
        frameUpdates: &frameUpdates,
        scrollContentSizes: &scrollContentSizes,
        slotExtentUpdates: &slotExtentUpdates,
        engineLayout: engineLayout,
        stats: &stats
      )
    }
  }

  /// Fast path for color-only `LayoutAnimator.advanceColors` frames: updates
  /// `background`, `foreground`, and `borderColor` directly on mounted nodes in O(k)
  /// without re-evaluating, re-laying out, or re-coalescing the tree.
  /// Returns `false` if any changed element requires full reconciliation.
  func applyColorAnimationChanges(
    _ changes: [(id: NodeID, props: NodeProps)],
    colorScheme: ColorScheme,
    into mutations: inout [NativeMutation]
  ) -> Bool {
    guard !changes.isEmpty else { return true }
    var planned: [(node: MountedNode, nextProps: NativeNodeProps, changed: NativePropFields)] = []
    planned.reserveCapacity(changes.count)
    for (elemID, ep) in changes {
      guard elemID.rawValue != 0 else { return false }
      guard let nid = nativeIDByElementID[elemID], let node = nodes[nid] else {
        // A pure flattened container (e.g. HStack with `.foregroundStyle`) has no
        // materialized node of its own because its foreground was already propagated
        // to its materialized descendants. Fall back only if it gained a background/border.
        if ep.background != nil || ep.borderWidth > 0 {
          return false
        }
        continue
      }
      if node.kind == .hostedView || node.kind == .gradient {
        return false
      }
      var next = node.props
      if node.isVectorImagePath {
        let tint = (ep.foreground ?? .primary).resolved(in: colorScheme)
        if next.borderWidth > 0 {
          next.borderColor = tint
        } else {
          next.background = tint
        }
      } else {
        next.foreground = ep.foreground
        next.background = ep.background
        if node.kind == .shape && next.background == nil && ep.gradient == nil && ep.borderWidth == 0 {
          next.background = (ep.foreground ?? .primary).resolved(in: colorScheme)
        }
        if ep.borderWidth > 0 {
          next.borderColor = ep.borderColor
          next.borderWidth = ep.borderWidth
        } else {
          next.borderColor = nil
          next.borderWidth = 0
        }
      }
      let changed = next.changedFields(from: node.props)
      if !changed.isEmpty {
        planned.append((node, next, changed))
      }
    }
    for (node, nextProps, changed) in planned {
      bridgeChanges?.dirty.insert(node.id)
      node.props = nextProps
      node.coalescedToken = 0
      // Clear coalescedToken on ancestors so the next full render does not skip
      // past a color-fast-path update.
      var cursor = node.parentID
      while let pid = cursor, let parentNode = nodes[pid] {
        if parentNode.coalescedToken == 0 { break }
        parentNode.coalescedToken = 0
        cursor = parentNode.parentID
      }
      mutations.append(.updateProps(id: node.id, changed: changed, props: nextProps))
    }
    return true
  }

  private func mountNewSubtree(
    _ node: CoalescedNativeNode,
    parent: NativeNodeID?,
    index: Int,
    into mutations: inout [NativeMutation],
    frameUpdates: inout [(NativeNodeID, Rect)],
    scrollContentSizes: inout [(NativeNodeID, Size)],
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
      hostedAdapter: node.hostedAdapter,
      geometryKey: node.geometryKey,
      coalescedToken: node.coalescedToken,
      containsVirtualList: node.subtreeFlags.contains(.hasVirtualList),
      sourceElementID: node.sourceElementID,
      isVectorImagePath: node.isVectorImagePath
    )
    mounted.parentID = parent
    if let frame = node.frame {
      mounted.frame = frame
      mounted.hasCommittedFrame = true
      frameUpdates.append((id, frame))
    }
    if let contentSize = node.scrollContentSize {
      mounted.scrollContentSize = contentSize
      scrollContentSizes.append((id, contentSize))
    }
    bridgeChanges = nil
    if node.kind == .scrollView && !node.handlers.scrollGeometryHandlers.isEmpty {
      observedScrollViews.insert(id)
    }
    nodes[id] = mounted
    if node.sourceElementID.rawValue != 0 {
      nativeIDByElementID[node.sourceElementID] = id
    }
    if let token = node.anchorToken {
      anchorNodeIDs[token] = id
    }
    if let target = node.scrollTarget {
      pendingScrollTargets.append((id, target, node.completeScrollTarget))
    }
    mounted.scrollTargetBox = node.scrollTargetBox
    if let box = node.scrollTargetBox {
      registerScrollTargetBox(box, for: id)
    }
    mutations.append(.create(id: id, kind: node.kind, props: node.props))
    if node.kind == .hostedView, let adapter = node.hostedAdapter {
      pendingHostedSyncs.append((id, adapter))
    }
    stats.createdCount += 1

    // Assemble the new subtree while detached, then attach its root into the
    // live parent once at the end to avoid N live-tree enter/layout passes.
    if !node.children.isEmpty {
      mounted.children.reserveCapacity(node.children.count)
      for (childIndex, child) in node.children.enumerated() {
        let childID = mountNewSubtree(
          child,
          parent: id,
          index: childIndex,
          into: &mutations,
          frameUpdates: &frameUpdates,
          scrollContentSizes: &scrollContentSizes,
          stats: &stats
        )
        mounted.children.append(childID)
      }
    }
    if let parent {
      mutations.append(.insert(id: id, parent: parent, index: index))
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
      measuredExtentIndices.removeValue(forKey: id)
      virtualListIDIndices.removeValue(forKey: id)
      sortedBoundSlotsCache.removeValue(forKey: id)
      for slot in slots.values {
        slot.evaluationGraph.reset()
        StateRegistry.shared.removeObserver(slot.slotRootPath)
        if let slotRoot = slot.rootNodeID {
          slotOwnerByRootID.removeValue(forKey: slotRoot)
          removeSubtree(slotRoot, emitRemove: true, into: &mutations, stats: &stats)
        }
      }
    }
    bridgeChanges = nil
    observedScrollViews.remove(id)
    lastLayoutScrollGeometry.removeValue(forKey: id)
    unregisterScrollTargetBox(for: id)
    guard let mounted = nodes.removeValue(forKey: id) else { return }
    if mounted.sourceElementID.rawValue != 0, nativeIDByElementID[mounted.sourceElementID] == id {
      nativeIDByElementID.removeValue(forKey: mounted.sourceElementID)
    }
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

  @inline(__always)
  private func isStructurallyCompatible(old: MountedNode, new: CoalescedNativeNode) -> Bool {
    guard old.kind == new.kind else { return false }
    if old.kind == .scrollView && old.props.scrollAxes != new.props.scrollAxes {
      return false
    }
    return true
  }

  private func reconcileNode(
    oldID: NativeNodeID?,
    new: CoalescedNativeNode,
    parent: NativeNodeID?,
    index: Int,
    reuseRootByKind: Bool,
    into mutations: inout [NativeMutation],
    frameUpdates: inout [(NativeNodeID, Rect)],
    scrollContentSizes: inout [(NativeNodeID, Size)],
    stats: inout NativeRenderStats
  ) -> NativeNodeID {
    stats.visitedCount += 1
    guard let oldID, let old = nodes[oldID] else {
      return mountNewSubtree(
        new,
        parent: parent,
        index: index,
        into: &mutations,
        frameUpdates: &frameUpdates,
        scrollContentSizes: &scrollContentSizes,
        stats: &stats
      )
    }

    let canReuse =
      isStructurallyCompatible(old: old, new: new)
      && (reuseRootByKind || old.key == new.key)
    guard canReuse else {
      removeSubtree(oldID, emitRemove: true, into: &mutations, stats: &stats)
      return mountNewSubtree(
        new,
        parent: parent,
        index: index,
        into: &mutations,
        frameUpdates: &frameUpdates,
        scrollContentSizes: &scrollContentSizes,
        stats: &stats
      )
    }

    // O(1) clean-subtree skip: identical coalesce cache token guarantees that
    // props, closures, keys, frames, and descendants are bit-for-bit unchanged.
    if !reuseRootByKind,
      old.coalescedToken != 0,
      old.coalescedToken == new.coalescedToken,
      (new.frame == nil || (old.hasCommittedFrame && !Self.framesDiffer(old.frame, new.frame!))),
      new.subtreeFlags.isDisjoint(with: [.hasAnchorToken, .hasScrollTarget, .hasHostedView, .hasVirtualList])
    {
      return oldID
    }

    old.key = new.key
    old.parentID = parent
    if old.kind == .scrollView
      && old.handlers.scrollGeometryHandlers.isEmpty != new.handlers.scrollGeometryHandlers.isEmpty {
      if new.handlers.scrollGeometryHandlers.isEmpty {
        observedScrollViews.remove(oldID)
        lastLayoutScrollGeometry.removeValue(forKey: oldID)
      } else {
        observedScrollViews.insert(oldID)
      }
    }
    old.handlers = new.handlers
    old.virtualListSource = new.virtualListSource
    old.geometryKey = new.geometryKey
    old.coalescedToken = new.coalescedToken
    old.containsVirtualList = new.subtreeFlags.contains(.hasVirtualList)
    if old.sourceElementID != new.sourceElementID {
      if old.sourceElementID.rawValue != 0, nativeIDByElementID[old.sourceElementID] == oldID {
        nativeIDByElementID.removeValue(forKey: old.sourceElementID)
      }
      old.sourceElementID = new.sourceElementID
      if new.sourceElementID.rawValue != 0 {
        nativeIDByElementID[new.sourceElementID] = oldID
      }
    } else if new.sourceElementID.rawValue != 0 {
      nativeIDByElementID[new.sourceElementID] = oldID
    }
    old.isVectorImagePath = new.isVectorImagePath
    if let token = new.anchorToken {
      anchorNodeIDs[token] = oldID
    }
    if let target = new.scrollTarget {
      pendingScrollTargets.append((oldID, target, new.completeScrollTarget))
    }
    old.scrollTargetBox = new.scrollTargetBox
    registerScrollTargetBox(new.scrollTargetBox, for: oldID)
    if new.kind == .hostedView {
      old.hostedAdapter = new.hostedAdapter
      pendingHostedSyncs.append((oldID, new.hostedAdapter))
    }

    let changed = new.props.changedFields(from: old.props)
    if !changed.isEmpty {
      if old.kind == .virtualList, changed.contains(.virtualList) {
        virtualListIDIndices.removeValue(forKey: oldID)
        if new.props.virtualListAxis != old.props.virtualListAxis
          || new.props.virtualListCount <= 0
        {
          measuredExtentIndices.removeValue(forKey: oldID)
        } else if let source = new.virtualListSource, var existing = measuredExtentIndices[oldID] {
          let sig = Self.extentSignature(for: source)
          if !existing.matchesSignature(
            count: sig.count,
            spacing: sig.spacing,
            firstID: sig.firstID,
            midID: sig.midID,
            lastID: sig.lastID
          ) {
            existing.resize(
              count: sig.count,
              spacing: sig.spacing,
              firstID: sig.firstID,
              midID: sig.midID,
              lastID: sig.lastID
            )
            measuredExtentIndices[oldID] = existing
          }
        }
      }
      bridgeChanges?.dirty.insert(oldID)
      old.props = new.props
      mutations.append(.updateProps(id: oldID, changed: changed, props: new.props))
      stats.updatedCount += 1
    }

    if let frame = new.frame {
      if !old.hasCommittedFrame || Self.framesDiffer(old.frame, frame) {
        bridgeChanges?.dirty.insert(oldID)
        old.frame = frame
        old.hasCommittedFrame = true
        frameUpdates.append((oldID, frame))
      }
    }

    if let contentSize = new.scrollContentSize {
      if let prev = old.scrollContentSize {
        if Self.sizesDiffer(prev, contentSize) {
          bridgeChanges?.dirty.insert(oldID)
          old.scrollContentSize = contentSize
          scrollContentSizes.append((oldID, contentSize))
        }
      } else {
        bridgeChanges?.dirty.insert(oldID)
        old.scrollContentSize = contentSize
        scrollContentSizes.append((oldID, contentSize))
      }
    }

    reconcileChildren(
      parentID: oldID,
      oldChildIDs: old.children,
      newChildren: new.children,
      reuseByPosition: reuseRootByKind,
      into: &mutations,
      frameUpdates: &frameUpdates,
      scrollContentSizes: &scrollContentSizes,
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
    frameUpdates: inout [(NativeNodeID, Rect)],
    scrollContentSizes: inout [(NativeNodeID, Size)],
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
          isStructurallyCompatible(old: oldChild, new: newChildren[i])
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
            frameUpdates: &frameUpdates,
            scrollContentSizes: &scrollContentSizes,
            stats: &stats
          )
        }
        return
      }
    }

    // General keyed diff path.
    bridgeChanges = nil
    parent.children = reconcileKeyedChildren(
      old: oldChildIDs,
      new: newChildren,
      oldKey: { nodes[$0]?.key },
      newKey: { $0.key },
      trackOrder: true,
      removeOld: { id in
        removeSubtree(id, emitRemove: true, into: &mutations, stats: &stats)
      },
      kindChanged: { oldID, newChild in
        guard let old = nodes[oldID] else { return true }
        return !isStructurallyCompatible(old: old, new: newChild)
      },
      moveOld: { oldID, index in
        mutations.append(.move(id: oldID, parent: parentID, index: index))
      },
      reconcileMatch: { oldID, newChild, index in
        reconcileNode(
          oldID: oldID,
          new: newChild,
          parent: parentID,
          index: index,
          reuseRootByKind: false,
          into: &mutations,
          frameUpdates: &frameUpdates,
          scrollContentSizes: &scrollContentSizes,
          stats: &stats
        )
      },
      createNew: { newChild, index in
        mountNewSubtree(
          newChild,
          parent: parentID,
          index: index,
          into: &mutations,
          frameUpdates: &frameUpdates,
          scrollContentSizes: &scrollContentSizes,
          stats: &stats
        )
      }
    )
  }

  // MARK: - Unified Bridge Snapshot Export

  func collectSnapshotTree() -> (
    rootOrder: [NativeNodeID],
    items: [SnapshotTreeItem<NativeNodeID, NativeBridgeNodeSnapshot>]
  ) {
    var rootOrder: [NativeNodeID] = []
    if let rootID {
      rootOrder.append(rootID)
    }
    rootOrder.append(contentsOf: overlayIDs)

    var items: [SnapshotTreeItem<NativeNodeID, NativeBridgeNodeSnapshot>] = []
    items.reserveCapacity(nodes.count)

    func visit(_ id: NativeNodeID) {
      guard let node = nodes[id] else { return }
      let payload = node.snapshot
      items.append(SnapshotTreeItem(key: node.id, payload: payload, childKeys: node.children))
      for childID in node.children {
        visit(childID)
      }
    }

    for topID in rootOrder {
      visit(topID)
    }
    return (rootOrder, items)
  }

  // MARK: - Pointer Hit Testing (`PointerTargetScene`)

  func setScrollOffset(_ id: NativeNodeID, offset: Point) {
    nodes[id]?.scrollOffset = offset
  }

  private func virtualSlotOrigin(
    listNode: MountedNode, slot: VirtualRowSlot, row: Int? = nil
  ) -> Point {
    if let liveFrame = virtualSlotFrameProvider?(listNode.id, slot.slotID),
      liveFrame.width > 0 || liveFrame.height > 0
    {
      return liveFrame.origin
    }
    guard let rowIndex = row ?? slot.boundRowIndex, let source = listNode.virtualListSource else {
      return .zero
    }
    let spacing = source.spacing
    let fallbackExtent: Double = {
      if let last = slot.lastExtent, last > 0 { return last }
      if let rid = slot.rootNodeID, let rn = nodes[rid] {
        let ext = source.axis == .vertical ? rn.frame.height : rn.frame.width
        if ext > 0 { return ext }
      }
      return 44.0
    }()

    if source.gridLanes > 1 {
      let lanes = source.gridLanes
      let lane = rowIndex % lanes
      let line = rowIndex / lanes
      if source.axis == .vertical {
        let cellW: Double = {
          if let rid = slot.rootNodeID, let rn = nodes[rid], rn.frame.width > 0 {
            return rn.frame.width
          }
          return max(0, (listNode.frame.width - Double(lanes - 1) * spacing) / Double(lanes))
        }()
        return Point(
          x: Double(lane) * (cellW + spacing) - listNode.scrollOffset.x,
          y: Double(line) * (fallbackExtent + spacing) - listNode.scrollOffset.y
        )
      } else {
        let cellH: Double = {
          if let rid = slot.rootNodeID, let rn = nodes[rid], rn.frame.height > 0 {
            return rn.frame.height
          }
          return max(0, (listNode.frame.height - Double(lanes - 1) * spacing) / Double(lanes))
        }()
        return Point(
          x: Double(line) * (fallbackExtent + spacing) - listNode.scrollOffset.x,
          y: Double(lane) * (cellH + spacing) - listNode.scrollOffset.y
        )
      }
    }

    let offset: Double
    if rowIndex > 0 {
      if let extentIndex = measuredExtentIndices[listNode.id], extentIndex.count >= rowIndex {
        offset = extentIndex.prefixAdvance(upTo: rowIndex, average: fallbackExtent)
      } else {
        offset = Double(rowIndex) * (fallbackExtent + spacing)
      }
    } else {
      offset = 0.0
    }
    if source.axis == .vertical {
      return Point(x: -listNode.scrollOffset.x, y: offset - listNode.scrollOffset.y)
    } else {
      return Point(x: offset - listNode.scrollOffset.x, y: -listNode.scrollOffset.y)
    }
  }

  private static func extentSignature(
    for source: NativeVirtualListSource
  ) -> (count: Int, spacing: Double, firstID: AnyHashable, midID: AnyHashable, lastID: AnyHashable) {
    let count = source.count
    guard count > 0 else {
      let empty = AnyHashable(-1)
      return (0, source.spacing, empty, empty, empty)
    }
    let firstID = source.itemID(at: 0)
    let midID = source.itemID(at: count / 2)
    let lastID = source.itemID(at: count - 1)
    return (count, source.spacing, firstID, midID, lastID)
  }

  private func recordMeasuredRowExtent(
    listID: NativeNodeID,
    source: NativeVirtualListSource,
    rowIndex: Int,
    itemID: AnyHashable,
    extent: Double
  ) {
    guard extent.isFinite, extent > 0, rowIndex >= 0, rowIndex < source.count else { return }
    let sig = Self.extentSignature(for: source)
    var index = measuredExtentIndices[listID] ?? MeasuredExtentIndex(
      count: sig.count,
      spacing: sig.spacing,
      firstID: sig.firstID,
      midID: sig.midID,
      lastID: sig.lastID
    )
    if !index.matchesSignature(
      count: sig.count,
      spacing: sig.spacing,
      firstID: sig.firstID,
      midID: sig.midID,
      lastID: sig.lastID
    ) {
      index.resize(
        count: sig.count,
        spacing: sig.spacing,
        firstID: sig.firstID,
        midID: sig.midID,
        lastID: sig.lastID
      )
      if let slots = virtualSlots[listID] {
        for other in slots.values {
          guard let idx = other.boundRowIndex, idx >= 0, idx < sig.count else { continue }
          if let ext = other.lastExtent, ext.isFinite, ext > 0 {
            index.recordMeasured(at: idx, height: ext)
          }
        }
      }
    }
    if !index.bind(itemID: itemID, at: rowIndex, measuredHeight: extent) {
      index.recordMeasured(at: rowIndex, height: extent)
    }
    measuredExtentIndices[listID] = index
  }

  private func rootOrigin(of node: MountedNode) -> Point {
    var origin = node.frame.origin
    var currentID = node.id
    var currentParent = node.parentID
    var guardDepth = 0
    while guardDepth < 256 {
      guardDepth += 1
      if let pid = currentParent, let parentNode = nodes[pid] {
        if parentNode.kind == .scrollView {
          origin.x -= parentNode.scrollOffset.x
          origin.y -= parentNode.scrollOffset.y
        }
        origin.x += parentNode.frame.origin.x
        origin.y += parentNode.frame.origin.y
        currentID = pid
        currentParent = parentNode.parentID
      } else if let owner = slotOwnerByRootID[currentID],
        let listNode = nodes[owner.listID],
        let slot = virtualSlots[owner.listID]?[owner.slotID]
      {
        let slotOrigin = virtualSlotOrigin(listNode: listNode, slot: slot)
        origin.x += slotOrigin.x + listNode.frame.origin.x
        origin.y += slotOrigin.y + listNode.frame.origin.y
        currentID = listNode.id
        currentParent = listNode.parentID
      } else {
        break
      }
    }
    return origin
  }

  private func makePointerTarget(_ node: MountedNode, rootFrame: Rect) -> PointerTargetNode {
    PointerTargetNode(
      id: Int(node.id.rawValue),
      rootFrame: rootFrame,
      visible: node.props.visible,
      enabled: node.props.enabled,
      hitTesting: node.props.hitTesting,
      activatesOnPress: node.props.activatesOnPress,
      handlers: node.handlers,
      textRuns: node.props.textRuns
    )
  }

  private func collectPointerHitChain(
    nodeID: NativeNodeID,
    parentOrigin: Point,
    point: Point,
    hover: Bool,
    into result: inout [PointerTargetNode]
  ) -> Bool {
    guard let node = nodes[nodeID],
      node.props.visible,
      node.props.enabled,
      node.props.hitTesting
    else {
      return false
    }

    let absFrame = Rect(
      x: parentOrigin.x + node.frame.minX,
      y: parentOrigin.y + node.frame.minY,
      width: node.frame.width,
      height: node.frame.height
    )
    let inside =
      point.x >= absFrame.minX && point.x < absFrame.maxX
      && point.y >= absFrame.minY && point.y < absFrame.maxY

    if !inside && (node.props.clipped || node.kind == .scrollView || node.kind == .virtualList) {
      return false
    }

    let childOrigin: Point =
      node.kind == .scrollView
      ? Point(x: absFrame.minX - node.scrollOffset.x, y: absFrame.minY - node.scrollOffset.y)
      : absFrame.origin

    // Visit children front-to-back (children are stored back-to-front in paint order).
    for childID in node.children.reversed() {
      if collectPointerHitChain(
        nodeID: childID,
        parentOrigin: childOrigin,
        point: point,
        hover: hover,
        into: &result
      ) {
        result.append(makePointerTarget(node, rootFrame: absFrame))
        return true
      }
    }

    if node.kind == .virtualList, let slots = virtualSlots[nodeID] {
      let boundSlots: [VirtualRowSlot]
      if let cached = sortedBoundSlotsCache[nodeID] {
        boundSlots = cached
      } else {
        let built = slots.values
          .filter { $0.boundRowIndex != nil && $0.rootNodeID != nil }
          .sorted { ($0.boundRowIndex ?? 0) > ($1.boundRowIndex ?? 0) }
        sortedBoundSlotsCache[nodeID] = built
        boundSlots = built
      }
      for slot in boundSlots {
        guard let slotRootID = slot.rootNodeID else { continue }
        let slotOffset = virtualSlotOrigin(listNode: node, slot: slot)
        let slotParentOrigin = Point(
          x: absFrame.minX + slotOffset.x,
          y: absFrame.minY + slotOffset.y
        )
        if collectPointerHitChain(
          nodeID: slotRootID,
          parentOrigin: slotParentOrigin,
          point: point,
          hover: hover,
          into: &result
        ) {
          result.append(makePointerTarget(node, rootFrame: absFrame))
          return true
        }
      }
    }

    guard inside else { return false }

    let h = node.handlers
    let interactive =
      h.action != nil || h.highPriorityAction != nil || !h.simultaneousActions.isEmpty
      || h.tapLocationAction != nil || h.doubleTapAction != nil || h.doubleTapLocationAction != nil
      || h.dragAction != nil || h.highPriorityDragAction != nil || !h.simultaneousDragActions.isEmpty
      || h.dragSource != nil || !h.dropTargets.isEmpty
      || h.longPressAction != nil || h.secondaryAction != nil
      || h.hoverAction != nil || h.continuousHoverAction != nil || h.pressedAction != nil
      || h.textAction != nil || h.boolAction != nil || h.doubleAction != nil || h.intAction != nil
      || !h.linkActions.isEmpty || node.props.focusable
    let painted: Bool
    switch node.kind {
    case .text, .button, .textField, .toggle, .checkbox, .slider, .picker, .progress,
      .image, .gradient, .hostedView:
      painted = true
    default:
      painted = (node.props.background?.opacity ?? 0) > 0
    }

    if interactive || painted {
      result.append(makePointerTarget(node, rootFrame: absFrame))
      return true
    }
    return false
  }
}

extension NativeTreeSession: PointerTargetScene {
  func hitTestTargets(at point: Point, hover: Bool) -> [PointerTargetNode] {
    var result: [PointerTargetNode] = []
    // Overlays take priority topmost-first before falling through to the main root tree.
    for overlayID in overlayIDs.reversed() {
      if collectPointerHitChain(
        nodeID: overlayID,
        parentOrigin: .zero,
        point: point,
        hover: hover,
        into: &result
      ) {
        return result
      }
    }
    if let rootID {
      _ = collectPointerHitChain(
        nodeID: rootID,
        parentOrigin: .zero,
        point: point,
        hover: hover,
        into: &result
      )
    }
    return result
  }

  func targetNode(for id: Int) -> PointerTargetNode? {
    guard id >= 0 else { return nil }
    let nid = NativeNodeID(rawValue: UInt32(id))
    guard let node = nodes[nid] else { return nil }
    let frame = Rect(origin: rootOrigin(of: node), size: node.frame.size)
    return makePointerTarget(node, rootFrame: frame)
  }
}
