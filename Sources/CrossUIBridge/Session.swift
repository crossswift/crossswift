import CrossUICore

// Core session lifecycle: schema handshake abort, tri-state
// noop/delta/full diffing with 70% fallback threshold, 8-pass re-entrancy
// cap, anti-stale event guard, controlled write-back + IME composition tracking,
// root-owned component state store, diagnostics, and thread-safe async refresh coalescing.

public final class BridgeSession: @unchecked Sendable {
  public static let maxReentrantPasses: Int = 8
  public static let fullFallbackMinNodeCount: Int = 8
  public static let fullFallbackChangeRatio: Double = 0.70

  private struct ControlledKey: Equatable, Hashable {
    let sessionEpoch: UInt64
    let nodeId: UInt64
    let propId: UInt16
  }

  private struct ControlledPropState {
    var lastLocalEditSeq: UInt64 = 0
    var stateRev: UInt64 = 0
    var isComposing: Bool = false
    var pendingAckSeq: UInt64? = nil
    var pendingIncomingValue: NativeValue? = nil
    var pendingExplicitForceOverride: Bool = false
    var lastCommittedValue: NativeValue? = nil
  }

  public let schema: BridgeSchema

  // Serializes root render, event dispatch, epoch reset, and teardown on the session.
  private let executionLock = CoreRecursiveLock()
  // Leaf lock protecting dirty/refresh coalescing flags and lifecycle state.
  // Never held across user or host callbacks, and never acquires `executionLock`.
  private let scheduleLock = CoreLock()

  private var _sessionEpoch: UInt64 = 1
  private var _terminated: Bool = false
  private var _handshakeCompleted: Bool = false
  private var _terminationError: BridgeError? = nil
  private var _lastRenderPassCount: Int = 0
  private var _didHitReentrantPassLimit: Bool = false
  private var _currentRoot: NativeNode? = nil
  private var _lastRenderDiagnostics: [BridgeDiagnostic] = []

  public var sessionEpoch: UInt64 {
    executionLock.withLock { _sessionEpoch }
  }
  public var terminated: Bool {
    scheduleLock.withLock { _terminated }
  }
  public var handshakeCompleted: Bool {
    executionLock.withLock { _handshakeCompleted }
  }
  public var terminationError: BridgeError? {
    scheduleLock.withLock { _terminationError }
  }
  public var lastRenderPassCount: Int {
    executionLock.withLock { _lastRenderPassCount }
  }
  public var didHitReentrantPassLimit: Bool {
    executionLock.withLock { _didHitReentrantPassLimit }
  }
  public var currentRoot: NativeNode? {
    executionLock.withLock { _currentRoot }
  }
  public var lastRenderDiagnostics: [BridgeDiagnostic] {
    executionLock.withLock { _lastRenderDiagnostics }
  }
  public var hasPendingRefresh: Bool {
    scheduleLock.withLock { !_terminated && _hasPendingExternalMutation }
  }

  package let stateStore = NativeStateStore()
  private var rootElementsBuilder: ((NativeTreeBuilder) -> [NativeNode])?
  private var isEvaluating: Bool = false
  private var evaluatingThread: CoreThreadToken? = nil
  private var isDispatchingEvent: Bool = false
  private var needsReevaluation: Bool = false
  private var _hasPendingExternalMutation: Bool = false
  private var refreshScheduled: Bool = false
  private var refreshHandler: (@Sendable () -> Void)? = nil
  private var nextHandlerToken: UInt64 = 1
  private var activeHandlersBySlot: [HandlerSlotKey: UInt64] = [:]
  private var activeHandlersByToken: [UInt64: RegisteredHandler] = [:]
  private var controlledStates: [ControlledKey: ControlledPropState] = [:]
  private var onTerminateHooks: [(BridgeError) -> Void] = []
  private var onDiagnosticHooks: [@Sendable (BridgeDiagnostic) -> Void] = []

  public init(
    schema: BridgeSchema,
    rootBuilder: @escaping (NativeTreeBuilder) -> NativeNode
  ) {
    self.schema = schema
    self.rootElementsBuilder = { builder in [rootBuilder(builder)] }
    self.stateStore.setMutationHandler { [weak self] in
      self?.markDirty()
    }
  }

  /// Creates a session whose root closure emits zero or more nodes.
  /// Emitting more than one root node is diagnosed and aborts the session
  /// instead of silently dropping sibling root nodes.
  public init(
    schema: BridgeSchema,
    rootElementsBuilder: @escaping (NativeTreeBuilder) -> [NativeNode]
  ) {
    self.schema = schema
    self.rootElementsBuilder = rootElementsBuilder
    self.stateStore.setMutationHandler { [weak self] in
      self?.markDirty()
    }
  }

  /// Registers a callback invoked immediately if the session terminates (e.g. on
  /// schema mismatch or multiple root nodes) so controllers can cancel pending async commands.
  public func onTerminate(_ hook: @escaping (BridgeError) -> Void) {
    let existingError: BridgeError? = executionLock.withLock {
      let err = scheduleLock.withLock { _terminationError }
      if err == nil {
        onTerminateHooks.append(hook)
      }
      return err
    }
    if let existingError {
      hook(existingError)
    }
  }

  /// Registers a diagnostic observer for non-fatal (e.g. duplicate key) and fatal
  /// (e.g. multiple root nodes) tree construction diagnostics.
  public func onDiagnostic(_ hook: @escaping @Sendable (BridgeDiagnostic) -> Void) {
    scheduleLock.withLock {
      onDiagnosticHooks.append(hook)
    }
  }

  /// Installs or clears the host async refresh callback.
  ///
  /// External mutations (for example from a background thread or async task outside
  /// `render()` and `dispatchEventAndRender`) coalesce into a single invocation of
  /// `handler` until the host consumes the pending update via `render()` or
  /// `renderIfNeeded()`.
  public func setRefreshHandler(_ handler: (@Sendable () -> Void)?) {
    let fireImmediately: (@Sendable () -> Void)? = scheduleLock.withLock {
      refreshHandler = handler
      guard let handler, !_terminated, _hasPendingExternalMutation,
            !isEvaluating, !isDispatchingEvent, !refreshScheduled
      else {
        return nil
      }
      refreshScheduled = true
      return handler
    }
    fireImmediately?()
  }

  /// Convenience alias for `setRefreshHandler(_:)`.
  public func onRefreshRequested(_ handler: @escaping @Sendable () -> Void) {
    setRefreshHandler(handler)
  }

  /// Validates the host's `(toolkitId, schemaVersion, schemaHash)` handshake.
  /// On any mismatch, aborts the session (`terminated = true`), clears live
  /// handlers and state, notifies termination hooks, and throws `.schemaMismatch`.
  public func validateHandshake(hostSchema: BridgeSchema) throws {
    let hooksToRun: (BridgeError, [(BridgeError) -> Void])? = try executionLock.withLock {
      if let err = scheduleLock.withLock({ _terminated ? (_terminationError ?? .sessionTerminated) : nil }) {
        throw err
      }
      let matches = hostSchema.toolkitId == schema.toolkitId
        && hostSchema.schemaVersion == schema.schemaVersion
        && hostSchema.schemaHash == schema.schemaHash
      guard matches else {
        let error = BridgeError.schemaMismatch(expected: schema, actual: hostSchema)
        let hooks = abortSessionLocked(with: error)
        return (error, hooks)
      }
      _handshakeCompleted = true
      return nil
    }
    if let (error, hooks) = hooksToRun {
      for hook in hooks {
        hook(error)
      }
      throw error
    }
  }

  /// Ends this mount permanently. Releases model captures, clears mounted state,
  /// cancels pending refresh callbacks, and notifies termination hooks once.
  public func close() {
    let hooksToRun: [(BridgeError) -> Void] = executionLock.withLock {
      let alreadyTerminated = scheduleLock.withLock { _terminated }
      guard !alreadyTerminated else { return [] }
      return abortSessionLocked(with: .sessionTerminated)
    }
    for hook in hooksToRun {
      hook(.sessionTerminated)
    }
  }

  /// Signals that reactive state changed.
  ///
  /// - During evaluation on the evaluating thread: schedules another re-entrant
  ///   pass within the active `render()` call (up to `maxReentrantPasses = 8`).
  /// - During synchronous host `dispatchEventAndRender`: records pending mutation
  ///   without firing a redundant external refresh callback.
  /// - From external/asynchronous callers or background threads: coalesces repeated
  ///   writes into a single invocation of the registered host refresh handler.
  public func markDirty() {
    let caller = CoreThreadToken.current()
    let callbackToInvoke: (@Sendable () -> Void)? = scheduleLock.withLock {
      guard !_terminated else { return nil }
      if isEvaluating && evaluatingThread == caller {
        needsReevaluation = true
        return nil
      }
      _hasPendingExternalMutation = true
      if isEvaluating {
        needsReevaluation = true
        return nil
      }
      if isDispatchingEvent {
        return nil
      }
      guard !refreshScheduled, let handler = refreshHandler else {
        return nil
      }
      refreshScheduled = true
      return handler
    }
    callbackToInvoke?()
  }

  /// Requests an explicit external override for a controlled property (e.g.,
  /// clear button or form reset). Allowed even when `isComposing == true`.
  public func requestForceOverride(nodeId: UInt64, propId: UInt16) {
    executionLock.withLock {
      guard !terminated else { return }
      let key = ControlledKey(sessionEpoch: _sessionEpoch, nodeId: nodeId, propId: propId)
      var state = controlledStates[key] ?? ControlledPropState()
      state.pendingExplicitForceOverride = true
      controlledStates[key] = state
    }
  }

  /// Increments `sessionEpoch` and clears the retained baseline & live handlers
  /// so the next `render()` emits a `"full"` commit batch and old epoch events
  /// are rejected. Mounted `@State` values are preserved across host reconnection.
  public func beginNewSessionEpoch() {
    executionLock.withLock {
      guard !terminated else { return }
      _sessionEpoch &+= 1
      _currentRoot = nil
      activeHandlersBySlot.removeAll()
      activeHandlersByToken.removeAll()
      controlledStates.removeAll()
    }
  }

  private func stoppedBatchLocked() -> NativeCommitBatch {
    _lastRenderPassCount = 0
    _didHitReentrantPassLimit = false
    return NativeCommitBatch(
      schema: schema,
      sessionEpoch: _sessionEpoch,
      mode: NativeCommitMode.noop.rawValue,
      root: nil,
      patches: [],
      ackEdits: []
    )
  }

  /// Renders only if there is an unrendered external mutation or no baseline root yet.
  /// Intended for host async refresh callbacks so already-flushed updates are skipped.
  public func renderIfNeeded(forceFull: Bool = false) -> NativeCommitBatch? {
    let shouldRender = executionLock.withLock { () -> Bool in
      let (isTerm, pending) = scheduleLock.withLock { (_terminated, _hasPendingExternalMutation) }
      guard !isTerm else { return false }
      if forceFull || pending || _currentRoot == nil {
        return true
      }
      scheduleLock.withLock { refreshScheduled = false }
      return false
    }
    guard shouldRender else { return nil }
    return render(forceFull: forceFull)
  }

  /// Evaluates the root builder (coalescing up to 8 re-entrant passes), commits
  /// live state slots, and produces a `"noop"`, `"delta"`, or `"full"` commit batch.
  public func render(forceFull: Bool = false) -> NativeCommitBatch {
    let caller = CoreThreadToken.current()
    var diagnosticsToDeliver: [BridgeDiagnostic] = []
    var diagnosticHooksSnapshot: [@Sendable (BridgeDiagnostic) -> Void] = []
    var terminateToDeliver: (BridgeError, [(BridgeError) -> Void])? = nil
    var followUpRefresh: (@Sendable () -> Void)? = nil

    let batch: NativeCommitBatch = executionLock.withLock {
      let isTerm = scheduleLock.withLock { _terminated }
      guard !isTerm, let rootElementsBuilder else { return stoppedBatchLocked() }

      scheduleLock.withLock {
        refreshScheduled = false
        _hasPendingExternalMutation = false
        isEvaluating = true
        evaluatingThread = caller
      }

      var passes = 0
      var builtRoot: NativeNode!
      var finalBuilder: NativeTreeBuilder!
      var hitMultiRootCount: Int? = nil

      repeat {
        scheduleLock.withLock {
          needsReevaluation = false
          _hasPendingExternalMutation = false
        }
        passes += 1
        stateStore.beginPass()
        let builder = NativeTreeBuilder(
          previousHandlers: activeHandlersBySlot,
          nextHandlerToken: nextHandlerToken,
          stateStore: stateStore
        )
        let roots = rootElementsBuilder(builder)

        let becameTerminated = scheduleLock.withLock { _terminated }
        if becameTerminated {
          scheduleLock.withLock {
            isEvaluating = false
            evaluatingThread = nil
          }
          return stoppedBatchLocked()
        }

        if roots.count > 1 {
          builder.recordDiagnostic(.multipleRootNodes(count: roots.count))
          finalBuilder = builder
          hitMultiRootCount = roots.count
          break
        }

        builtRoot = roots.first ?? builder.emitNode(kindId: 0)
        finalBuilder = builder
        // Keep token allocation monotonic across passes within a render.
        nextHandlerToken = builder.allocatedNextHandlerToken
      } while scheduleLock.withLock({ needsReevaluation }) && passes < Self.maxReentrantPasses

      let (stillDirty, hitLimit, nextCallback, diagHooks) = scheduleLock.withLock {
        () -> (Bool, Bool, (@Sendable () -> Void)?, [@Sendable (BridgeDiagnostic) -> Void]) in
        let reentrantOverflow = needsReevaluation
        let externalRace = _hasPendingExternalMutation
        needsReevaluation = false
        isEvaluating = false
        evaluatingThread = nil
        var nextRefresh: (@Sendable () -> Void)? = nil
        if hitMultiRootCount == nil && !_terminated && externalRace && !refreshScheduled,
           let handler = refreshHandler
        {
          refreshScheduled = true
          nextRefresh = handler
        }
        return (externalRace, reentrantOverflow, nextRefresh, onDiagnosticHooks)
      }
      _ = stillDirty

      diagnosticsToDeliver = finalBuilder.diagnostics
      diagnosticHooksSnapshot = diagHooks
      _lastRenderDiagnostics = finalBuilder.diagnostics

      if let multiRootCount = hitMultiRootCount {
        let error = BridgeError.multipleRootNodes(count: multiRootCount)
        let hooks = abortSessionLocked(with: error)
        terminateToDeliver = (error, hooks)
        return stoppedBatchLocked()
      }

      followUpRefresh = nextCallback
      _didHitReentrantPassLimit = hitLimit
      _lastRenderPassCount = passes

      // Commit live state slots only after the final pass succeeds.
      stateStore.commitPass()

      activeHandlersBySlot = finalBuilder.handlersBySlot
      activeHandlersByToken = finalBuilder.handlersByToken

      let newIndex = controlledStates.isEmpty ? nil : Self.indexNodes(builtRoot)
      let acks = newIndex.map { collectControlledAcksLocked(newNodesById: $0) } ?? []
      let previous = _currentRoot
      _currentRoot = builtRoot

      func full() -> NativeCommitBatch {
        NativeCommitBatch(
          schema: schema,
          sessionEpoch: _sessionEpoch,
          mode: NativeCommitMode.full.rawValue,
          root: builtRoot,
          patches: [],
          ackEdits: acks
        )
      }
      guard !forceFull, let old = previous, old.nodeId == builtRoot.nodeId,
            old.kindId == builtRoot.kindId
      else {
        return full()
      }

      var diff = Diff()
      Self.collectPatches(old: old, new: builtRoot, into: &diff)
      // Unchanged branches and leaf edits need no ID maps. A subtree replacement
      // can hide moves, insertions and deletions, so count those by identity.
      if diff.replacedSubtree {
        let before = Self.indexNodes(old)
        let after = newIndex ?? Self.indexNodes(builtRoot)
        diff.visited = max(before.count, after.count)
        diff.changed = Self.countChangedNodes(oldIndex: before, newIndex: after)
      }
      if diff.visited >= Self.fullFallbackMinNodeCount,
         Double(diff.changed) / Double(diff.visited) >= Self.fullFallbackChangeRatio
      {
        return full()
      }
      let mode: NativeCommitMode = diff.patches.isEmpty && acks.isEmpty ? .noop : .delta
      return NativeCommitBatch(
        schema: schema,
        sessionEpoch: _sessionEpoch,
        mode: mode.rawValue,
        root: nil,
        patches: diff.patches,
        ackEdits: acks
      )
    }

    // Deliver diagnostics, termination hooks, and any follow-up refresh outside all locks.
    if !diagnosticsToDeliver.isEmpty && !diagnosticHooksSnapshot.isEmpty {
      for diagnostic in diagnosticsToDeliver {
        for hook in diagnosticHooksSnapshot {
          hook(diagnostic)
        }
      }
    }
    if let (error, hooks) = terminateToDeliver {
      for hook in hooks {
        hook(error)
      }
    }
    followUpRefresh?()
    return batch
  }

  /// Encodes a commit batch to deterministic flat-tagged wire JSON.
  public func encodeBatchJSON(_ batch: NativeCommitBatch) -> String {
    NativeWireJSON.encodeBatch(batch)
  }

  /// Dispatches an event from the host with `(sessionEpoch, nodeId, handlerToken)`
  /// anti-stale checking and `(sessionEpoch, nodeId, propId)` controlled edit
  /// sequence & IME composition tracking.
  @discardableResult
  public func dispatchEvent(_ event: NativeHostEvent) -> Bool {
    executionLock.withLock {
      dispatchEventLocked(event)
    }
  }

  /// Decodes wire JSON and dispatches the resulting host event.
  @discardableResult
  public func dispatchEventJSON(_ json: String) throws -> Bool {
    let event = try NativeWireJSON.decodeEvent(json)
    return dispatchEvent(event)
  }

  /// Dispatches a host event and immediately renders the resulting batch, suppressing
  /// redundant external async refresh callbacks for synchronous state mutations made
  /// inside the event handler.
  public func dispatchEventAndRender(_ event: NativeHostEvent) -> (handled: Bool, batch: NativeCommitBatch) {
    executionLock.withLock {
      scheduleLock.withLock { isDispatchingEvent = true }
      let handled = dispatchEventLocked(event)
      scheduleLock.withLock { isDispatchingEvent = false }
      let batch = render(forceFull: false)
      return (handled, batch)
    }
  }

  /// Decodes wire JSON, dispatches the event, and renders the resulting commit batch
  /// without triggering a duplicate external refresh callback.
  public func dispatchEventJSONAndRender(_ json: String) throws -> (handled: Bool, batch: NativeCommitBatch) {
    let event = try NativeWireJSON.decodeEvent(json)
    return dispatchEventAndRender(event)
  }

  // MARK: - Private Internals

  private func dispatchEventLocked(_ event: NativeHostEvent) -> Bool {
    guard !terminated else { return false }
    guard event.sessionEpoch == _sessionEpoch else { return false }
    guard let registered = activeHandlersByToken[event.handlerToken] else { return false }
    guard registered.nodeId == event.nodeId else { return false }

    if event.localEditSeq > 0 {
      let key = ControlledKey(
        sessionEpoch: event.sessionEpoch,
        nodeId: event.nodeId,
        propId: event.propId
      )
      var state = controlledStates[key] ?? ControlledPropState()
      if event.localEditSeq > state.lastLocalEditSeq {
        state.lastLocalEditSeq = event.localEditSeq
        state.isComposing = event.isComposing
        state.pendingAckSeq = event.localEditSeq
        state.pendingIncomingValue = event.value
        controlledStates[key] = state
      } else {
        // Stale out-of-order controlled edit; drop without invoking handler.
        return false
      }
    }

    registered.closure(event)
    return true
  }

  private func abortSessionLocked(with error: BridgeError) -> [(BridgeError) -> Void] {
    scheduleLock.withLock {
      _terminated = true
      _terminationError = error
      needsReevaluation = false
      _hasPendingExternalMutation = false
      refreshScheduled = false
      refreshHandler = nil
    }
    stateStore.close()
    rootElementsBuilder = nil
    _currentRoot = nil
    activeHandlersBySlot.removeAll()
    activeHandlersByToken.removeAll()
    controlledStates.removeAll()
    let hooks = onTerminateHooks
    onTerminateHooks.removeAll()
    return hooks
  }

  private func collectControlledAcksLocked(newNodesById: [UInt64: NativeNode]) -> [ControlledAck] {
    var acks: [ControlledAck] = []
    var prunedKeys: [ControlledKey] = []

    let sortedKeys = controlledStates.keys.sorted { lhs, rhs in
      if lhs.nodeId != rhs.nodeId { return lhs.nodeId < rhs.nodeId }
      return lhs.propId < rhs.propId
    }

    for key in sortedKeys {
      guard key.sessionEpoch == _sessionEpoch else {
        prunedKeys.append(key)
        continue
      }
      guard let node = newNodesById[key.nodeId] else {
        // Node unmounted: clean up its controlled edit state.
        prunedKeys.append(key)
        continue
      }
      guard var state = controlledStates[key] else { continue }
      guard let renderedValue = node.props.first(where: { $0.propId == key.propId })?.value else {
        prunedKeys.append(key)
        continue
      }

      if state.pendingExplicitForceOverride {
        state.stateRev &+= 1
        state.isComposing = false
        state.pendingExplicitForceOverride = false
        state.pendingAckSeq = nil
        state.pendingIncomingValue = nil
        state.lastCommittedValue = renderedValue
        controlledStates[key] = state
        acks.append(
          ControlledAck(
            sessionEpoch: _sessionEpoch,
            nodeId: key.nodeId,
            propId: key.propId,
            ackEditSeq: state.lastLocalEditSeq,
            stateRev: state.stateRev,
            forceOverride: true
          )
        )
      } else if let ackSeq = state.pendingAckSeq {
        let incoming = state.pendingIncomingValue
        state.pendingAckSeq = nil
        state.pendingIncomingValue = nil

        let valueDiverged = incoming != nil && renderedValue != incoming
        let forceOverride: Bool
        if valueDiverged && !state.isComposing {
          state.stateRev &+= 1
          forceOverride = true
        } else {
          // During IME composition (`isComposing == true`), routine formatting
          // or validation must NOT force-override the active composing region.
          forceOverride = false
        }
        state.lastCommittedValue = renderedValue
        controlledStates[key] = state
        acks.append(
          ControlledAck(
            sessionEpoch: _sessionEpoch,
            nodeId: key.nodeId,
            propId: key.propId,
            ackEditSeq: ackSeq,
            stateRev: state.stateRev,
            forceOverride: forceOverride
          )
        )
      } else if state.lastLocalEditSeq > 0,
        state.lastCommittedValue != nil,
        renderedValue != state.lastCommittedValue
      {
        // External state mutation without a local edit event on this prop.
        if !state.isComposing {
          state.stateRev &+= 1
          state.lastCommittedValue = renderedValue
          controlledStates[key] = state
          acks.append(
            ControlledAck(
              sessionEpoch: _sessionEpoch,
              nodeId: key.nodeId,
              propId: key.propId,
              ackEditSeq: state.lastLocalEditSeq,
              stateRev: state.stateRev,
              forceOverride: true
            )
          )
        } else {
          state.lastCommittedValue = renderedValue
          controlledStates[key] = state
        }
      } else {
        state.lastCommittedValue = renderedValue
        controlledStates[key] = state
      }
    }

    for key in prunedKeys {
      controlledStates.removeValue(forKey: key)
    }
    return acks
  }

  private static func indexNodes(_ root: NativeNode) -> [UInt64: NativeNode] {
    var result: [UInt64: NativeNode] = [:]
    func visit(_ node: NativeNode) {
      result[node.nodeId] = node
      for slot in node.slots {
        for child in slot.children {
          visit(child)
        }
      }
      for child in node.children {
        visit(child)
      }
    }
    visit(root)
    return result
  }

  private static func countChangedNodes(
    oldIndex: [UInt64: NativeNode],
    newIndex: [UInt64: NativeNode]
  ) -> Int {
    var changed = 0
    for (id, newNode) in newIndex {
      guard let oldNode = oldIndex[id] else {
        changed += 1
        continue
      }
      if !shallowEquals(oldNode, newNode) {
        changed += 1
      }
    }
    for id in oldIndex.keys where newIndex[id] == nil {
      changed += 1
    }
    return changed
  }

  private static func shallowEquals(_ lhs: NativeNode, _ rhs: NativeNode) -> Bool {
    if lhs.kindId != rhs.kindId { return false }
    if lhs.props != rhs.props { return false }
    if lhs.modifiers != rhs.modifiers { return false }
    if lhs.slots.count != rhs.slots.count { return false }
    for idx in lhs.slots.indices {
      if lhs.slots[idx].slotId != rhs.slots[idx].slotId { return false }
      let lc = lhs.slots[idx].children
      let rc = rhs.slots[idx].children
      if lc.count != rc.count { return false }
      for cIdx in lc.indices {
        if lc[cIdx].nodeId != rc[cIdx].nodeId || lc[cIdx].kindId != rc[cIdx].kindId {
          return false
        }
      }
    }
    if lhs.children.count != rhs.children.count { return false }
    for idx in lhs.children.indices {
      if lhs.children[idx].nodeId != rhs.children[idx].nodeId
        || lhs.children[idx].kindId != rhs.children[idx].kindId
      {
        return false
      }
    }
    return true
  }

  private struct Diff {
    var patches: [NativeNodePatch] = []
    var visited = 0
    var changed = 0
    var replacedSubtree = false
  }

  private static func collectPatches(
    old: NativeNode,
    new: NativeNode,
    into diff: inout Diff
  ) {
    diff.visited += 1
    if !shallowEquals(old, new) {
      // Node's own props, modifiers, slot layout, or direct child identity changed:
      // emit a single patch for this node carrying its updated slots/children.
      if !old.children.isEmpty || !old.slots.isEmpty || !new.children.isEmpty || !new.slots.isEmpty {
        diff.replacedSubtree = true
      }
      diff.changed += 1
      diff.patches.append(NativeNodePatch(node: new))
      return
    }
    // Shallow properties and child identities match; recurse into slots & children.
    for sIdx in old.slots.indices {
      let oldChildren = old.slots[sIdx].children
      let newChildren = new.slots[sIdx].children
      for cIdx in oldChildren.indices {
        collectPatches(old: oldChildren[cIdx], new: newChildren[cIdx], into: &diff)
      }
    }
    for cIdx in old.children.indices {
      collectPatches(old: old.children[cIdx], new: new.children[cIdx], into: &diff)
    }
  }
}
