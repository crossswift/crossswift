// Core session lifecycle: schema handshake abort, tri-state
// noop/delta/full diffing with 70% fallback threshold, 8-pass re-entrancy
// cap, anti-stale event guard, and controlled write-back + IME composition tracking.

public final class BridgeSession {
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
  public private(set) var sessionEpoch: UInt64 = 1
  public private(set) var terminated: Bool = false
  public private(set) var handshakeCompleted: Bool = false
  public private(set) var terminationError: BridgeError? = nil
  public private(set) var lastRenderPassCount: Int = 0
  public private(set) var didHitReentrantPassLimit: Bool = false
  public private(set) var currentRoot: NativeNode? = nil

  private var rootBuilder: ((NativeTreeBuilder) -> NativeNode)?
  private var needsReevaluation: Bool = false
  private var nextHandlerToken: UInt64 = 1
  private var activeHandlersBySlot: [HandlerSlotKey: UInt64] = [:]
  private var activeHandlersByToken: [UInt64: RegisteredHandler] = [:]
  private var controlledStates: [ControlledKey: ControlledPropState] = [:]
  private var onTerminateHooks: [(BridgeError) -> Void] = []

  public init(
    schema: BridgeSchema,
    rootBuilder: @escaping (NativeTreeBuilder) -> NativeNode
  ) {
    self.schema = schema
    self.rootBuilder = rootBuilder
  }

  /// Registers a callback invoked immediately if the session terminates (e.g. on
  /// schema mismatch) so controllers can cancel pending async commands.
  public func onTerminate(_ hook: @escaping (BridgeError) -> Void) {
    if let err = terminationError {
      hook(err)
    } else {
      onTerminateHooks.append(hook)
    }
  }

  /// Validates the host's `(toolkitId, schemaVersion, schemaHash)` handshake.
  /// On any mismatch, aborts the session (`terminated = true`), clears live
  /// handlers, notifies termination hooks, and throws `.schemaMismatch`.
  public func validateHandshake(hostSchema: BridgeSchema) throws {
    if terminated {
      throw terminationError ?? BridgeError.sessionTerminated
    }
    let matches = hostSchema.toolkitId == schema.toolkitId
      && hostSchema.schemaVersion == schema.schemaVersion
      && hostSchema.schemaHash == schema.schemaHash
    guard matches else {
      let error = BridgeError.schemaMismatch(expected: schema, actual: hostSchema)
      abortSession(with: error)
      throw error
    }
    handshakeCompleted = true
  }

  /// Ends this mount permanently. Release model captures even if a client
  /// retains the session after its host has gone away.
  public func close() {
    guard !terminated else { return }
    abortSession(with: .sessionTerminated)
  }

  /// Signals that reactive state changed during evaluation so `render()` runs
  /// another pass, up to `maxReentrantPasses` (8).
  public func markDirty() {
    guard !terminated else { return }
    needsReevaluation = true
  }

  /// Requests an explicit external override for a controlled property (e.g.,
  /// clear button or form reset). Allowed even when `isComposing == true`.
  public func requestForceOverride(nodeId: UInt64, propId: UInt16) {
    guard !terminated else { return }
    let key = ControlledKey(sessionEpoch: sessionEpoch, nodeId: nodeId, propId: propId)
    var state = controlledStates[key] ?? ControlledPropState()
    state.pendingExplicitForceOverride = true
    controlledStates[key] = state
  }

  /// Increments `sessionEpoch` and clears the retained baseline & live handlers
  /// so the next `render()` emits a `"full"` commit batch and old epoch events
  /// are rejected.
  public func beginNewSessionEpoch() {
    guard !terminated else { return }
    sessionEpoch &+= 1
    currentRoot = nil
    activeHandlersBySlot.removeAll()
    activeHandlersByToken.removeAll()
    controlledStates.removeAll()
  }

  private func stoppedBatch() -> NativeCommitBatch {
    lastRenderPassCount = 0
    didHitReentrantPassLimit = false
    return NativeCommitBatch(
      schema: schema,
      sessionEpoch: sessionEpoch,
      mode: NativeCommitMode.noop.rawValue,
      root: nil,
      patches: [],
      ackEdits: []
    )
  }

  /// Evaluates the root builder (coalescing up to 8 re-entrant passes) and
  /// produces a `"noop"`, `"delta"`, or `"full"` commit batch.
  public func render(forceFull: Bool = false) -> NativeCommitBatch {
    guard !terminated, let rootBuilder else { return stoppedBatch() }

    var passes = 0
    var builtRoot: NativeNode!
    var finalBuilder: NativeTreeBuilder!

    repeat {
      needsReevaluation = false
      passes += 1
      let builder = NativeTreeBuilder(
        previousHandlers: activeHandlersBySlot,
        nextHandlerToken: nextHandlerToken
      )
      builtRoot = rootBuilder(builder)
      if terminated { return stoppedBatch() }
      finalBuilder = builder
      // Keep token allocation monotonic across passes within a render.
      nextHandlerToken = builder.allocatedNextHandlerToken
    } while needsReevaluation && passes < Self.maxReentrantPasses

    didHitReentrantPassLimit = needsReevaluation
    needsReevaluation = false
    lastRenderPassCount = passes

    activeHandlersBySlot = finalBuilder.handlersBySlot
    activeHandlersByToken = finalBuilder.handlersByToken

    let newIndex = Self.indexNodes(builtRoot)
    let ackEdits = collectControlledAcks(newNodesById: newIndex)

    let previous = currentRoot
    currentRoot = builtRoot

    guard !forceFull, let oldRoot = previous else {
      return NativeCommitBatch(
        schema: schema,
        sessionEpoch: sessionEpoch,
        mode: NativeCommitMode.full.rawValue,
        root: builtRoot,
        patches: [],
        ackEdits: ackEdits
      )
    }

    if oldRoot == builtRoot {
      if ackEdits.isEmpty {
        return NativeCommitBatch(
          schema: schema,
          sessionEpoch: sessionEpoch,
          mode: NativeCommitMode.noop.rawValue,
          root: nil,
          patches: [],
          ackEdits: []
        )
      }
      return NativeCommitBatch(
        schema: schema,
        sessionEpoch: sessionEpoch,
        mode: NativeCommitMode.delta.rawValue,
        root: nil,
        patches: [],
        ackEdits: ackEdits
      )
    }

    if oldRoot.nodeId != builtRoot.nodeId || oldRoot.kindId != builtRoot.kindId {
      return NativeCommitBatch(
        schema: schema,
        sessionEpoch: sessionEpoch,
        mode: NativeCommitMode.full.rawValue,
        root: builtRoot,
        patches: [],
        ackEdits: ackEdits
      )
    }

    let oldIndex = Self.indexNodes(oldRoot)
    let totalNodes = max(oldIndex.count, newIndex.count)
    if totalNodes >= Self.fullFallbackMinNodeCount {
      let changedCount = Self.countChangedNodes(oldIndex: oldIndex, newIndex: newIndex)
      let ratio = Double(changedCount) / Double(totalNodes)
      if ratio >= Self.fullFallbackChangeRatio {
        return NativeCommitBatch(
          schema: schema,
          sessionEpoch: sessionEpoch,
          mode: NativeCommitMode.full.rawValue,
          root: builtRoot,
          patches: [],
          ackEdits: ackEdits
        )
      }
    }

    var patches: [NativeNodePatch] = []
    Self.collectPatches(old: oldRoot, new: builtRoot, into: &patches)

    return NativeCommitBatch(
      schema: schema,
      sessionEpoch: sessionEpoch,
      mode: NativeCommitMode.delta.rawValue,
      root: nil,
      patches: patches,
      ackEdits: ackEdits
    )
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
    guard !terminated else { return false }
    guard event.sessionEpoch == sessionEpoch else { return false }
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

  /// Decodes wire JSON and dispatches the resulting host event.
  @discardableResult
  public func dispatchEventJSON(_ json: String) throws -> Bool {
    let event = try NativeWireJSON.decodeEvent(json)
    return dispatchEvent(event)
  }

  // MARK: - Private Internals

  private func abortSession(with error: BridgeError) {
    terminated = true
    terminationError = error
    rootBuilder = nil
    currentRoot = nil
    activeHandlersBySlot.removeAll()
    activeHandlersByToken.removeAll()
    controlledStates.removeAll()
    let hooks = onTerminateHooks
    onTerminateHooks.removeAll()
    for hook in hooks {
      hook(error)
    }
  }

  private func collectControlledAcks(newNodesById: [UInt64: NativeNode]) -> [ControlledAck] {
    var acks: [ControlledAck] = []
    var prunedKeys: [ControlledKey] = []

    let sortedKeys = controlledStates.keys.sorted { lhs, rhs in
      if lhs.nodeId != rhs.nodeId { return lhs.nodeId < rhs.nodeId }
      return lhs.propId < rhs.propId
    }

    for key in sortedKeys {
      guard key.sessionEpoch == sessionEpoch else {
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
            sessionEpoch: sessionEpoch,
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
            sessionEpoch: sessionEpoch,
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
              sessionEpoch: sessionEpoch,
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

  private static func collectPatches(
    old: NativeNode,
    new: NativeNode,
    into patches: inout [NativeNodePatch]
  ) {
    if !shallowEquals(old, new) {
      // Node's own props, modifiers, slot layout, or direct child identity changed:
      // emit a single patch for this node carrying its updated slots/children.
      patches.append(NativeNodePatch(node: new))
      return
    }
    // Shallow properties and child identities match; recurse into slots & children.
    for sIdx in old.slots.indices {
      let oldChildren = old.slots[sIdx].children
      let newChildren = new.slots[sIdx].children
      for cIdx in oldChildren.indices {
        collectPatches(old: oldChildren[cIdx], new: newChildren[cIdx], into: &patches)
      }
    }
    for cIdx in old.children.indices {
      collectPatches(old: old.children[cIdx], new: new.children[cIdx], into: &patches)
    }
  }
}
