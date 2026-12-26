// Reference headless host mirror for verification on macOS / Linux.
// Implements the exact host-side invariants from `specs/ui-bridge.md`:
// - Schema handshake validation with immediate session abort on mismatch
// - Atomic noop / delta / full batch application (never leaves partial state)
// - Per-(sessionEpoch, nodeId, propId) localEditSeq / ackEditSeq echo rejection
// - Idempotent stateRev > lastAppliedOverrideRev force-override (safe on full resync)
// - IME composition protection and programmatic write-back onChange loop suppression

public final class NativeHeadlessHost {
  private struct ControlledKey: Equatable, Hashable {
    let sessionEpoch: UInt64
    let nodeId: UInt64
    let propId: UInt16
  }

  private struct HostControlState {
    var localValue: NativeValue
    var localEditSeq: UInt64 = 0
    var lastAppliedOverrideRev: UInt64 = 0
    var isComposing: Bool = false
  }

  public let hostSchema: BridgeSchema
  public private(set) var sessionEpoch: UInt64 = 0
  public private(set) var terminated: Bool = false
  public private(set) var root: NativeNode? = nil
  public private(set) var programmaticWriteCount: Int = 0
  public private(set) var echoedOnChangeCount: Int = 0

  private var controlStates: [ControlledKey: HostControlState] = [:]
  private var suppressingOnChange: Bool = false

  public init(hostSchema: BridgeSchema) {
    self.hostSchema = hostSchema
  }

  /// Applies a wire commit batch atomically. Throws on schema mismatch,
  /// session epoch mismatch without a `"full"` resync, or `"delta"` without a baseline.
  public func applyBatch(_ batch: NativeCommitBatch) throws {
    if terminated {
      throw BridgeError.sessionTerminated
    }
    guard batch.schema == hostSchema else {
      terminated = true
      root = nil
      throw BridgeError.schemaMismatch(expected: hostSchema, actual: batch.schema)
    }

    switch batch.mode {
    case NativeCommitMode.noop.rawValue:
      guard root != nil, batch.sessionEpoch == sessionEpoch else {
        throw BridgeError.invalidSessionEpoch(
          expected: sessionEpoch,
          actual: batch.sessionEpoch
        )
      }
      return

    case NativeCommitMode.full.rawValue:
      guard let newRoot = batch.root else {
        throw BridgeError.invalidWirePayload("Full batch missing root node")
      }
      let nextEpoch = batch.sessionEpoch
      guard nextEpoch >= sessionEpoch else {
        throw BridgeError.invalidSessionEpoch(expected: sessionEpoch, actual: nextEpoch)
      }
      if nextEpoch != sessionEpoch {
        controlStates.removeAll()
      }
      sessionEpoch = nextEpoch
      root = newRoot
      applyControlledWriteBacks(root: newRoot, ackEdits: batch.ackEdits)

    case NativeCommitMode.delta.rawValue:
      guard let currentRoot = root else {
        throw BridgeError.missingBaselineForDelta
      }
      guard batch.sessionEpoch == sessionEpoch else {
        throw BridgeError.invalidSessionEpoch(
          expected: sessionEpoch,
          actual: batch.sessionEpoch
        )
      }
      let patchMap = Dictionary(uniqueKeysWithValues: batch.patches.map { ($0.nodeId, $0) })
      let updatedRoot = patchMap.isEmpty ? currentRoot : Self.applyPatches(node: currentRoot, patchMap: patchMap)
      root = updatedRoot
      applyControlledWriteBacks(root: updatedRoot, ackEdits: batch.ackEdits)

    default:
      throw BridgeError.invalidWirePayload("Unknown batch mode '\(batch.mode)'")
    }
  }

  public func applyBatchJSON(_ json: String) throws {
    let batch = try NativeWireJSON.decodeBatch(json)
    try applyBatch(batch)
  }

  /// Simulates local user input on a controlled widget (e.g. typing in a text
  /// field or flipping a switch), producing the host event to dispatch to Swift.
  public func simulateUserEdit(
    nodeId: UInt64,
    propId: UInt16,
    handlerToken: UInt64,
    newValue: NativeValue,
    isComposing: Bool = false
  ) -> NativeHostEvent {
    let key = ControlledKey(sessionEpoch: sessionEpoch, nodeId: nodeId, propId: propId)
    var state = controlStates[key] ?? HostControlState(localValue: newValue)
    state.localEditSeq &+= 1
    state.localValue = newValue
    state.isComposing = isComposing
    controlStates[key] = state
    return NativeHostEvent(
      sessionEpoch: sessionEpoch,
      nodeId: nodeId,
      propId: propId,
      handlerToken: handlerToken,
      localEditSeq: state.localEditSeq,
      isComposing: isComposing,
      value: newValue
    )
  }

  /// Returns the effective value currently displayed on the simulated native control.
  public func displayedValue(nodeId: UInt64, propId: UInt16) -> NativeValue? {
    let key = ControlledKey(sessionEpoch: sessionEpoch, nodeId: nodeId, propId: propId)
    if let state = controlStates[key] {
      return state.localValue
    }
    return findNode(id: nodeId)?.props.first(where: { $0.propId == propId })?.value
  }

  public func findNode(id: UInt64) -> NativeNode? {
    guard let root else { return nil }
    return Self.findNode(id: id, in: root)
  }

  // MARK: - Private Helpers

  private func applyControlledWriteBacks(root: NativeNode, ackEdits: [ControlledAck]) {
    let ackMap = Dictionary(
      uniqueKeysWithValues: ackEdits.map {
        (ControlledKey(sessionEpoch: $0.sessionEpoch, nodeId: $0.nodeId, propId: $0.propId), $0)
      }
    )

    for (key, var state) in controlStates {
      guard key.sessionEpoch == sessionEpoch else { continue }
      guard let node = Self.findNode(id: key.nodeId, in: root),
        let incomingProp = node.props.first(where: { $0.propId == key.propId })
      else {
        controlStates.removeValue(forKey: key)
        continue
      }

      if let ack = ackMap[key] {
        if ack.forceOverride {
          // Idempotent strong override: apply ONLY when stateRev strictly advances.
          if ack.ackEditSeq >= state.localEditSeq && ack.stateRev > state.lastAppliedOverrideRev {
            state.lastAppliedOverrideRev = ack.stateRev
            state.isComposing = false
            writeProgrammatically(&state, value: incomingProp.value)
          }
        } else {
          // Normal echo sync: ignore if composing or if user already typed ahead.
          if !state.isComposing && ack.ackEditSeq >= state.localEditSeq {
            writeProgrammatically(&state, value: incomingProp.value)
          }
        }
      } else {
        // Full snapshot resync without an ackEdit must NOT clobber ahead-of-ack
        // user input or active IME composition.
        if !state.isComposing && state.localEditSeq == 0 {
          writeProgrammatically(&state, value: incomingProp.value)
        }
      }
      controlStates[key] = state
    }
  }

  private func writeProgrammatically(_ state: inout HostControlState, value: NativeValue) {
    suppressingOnChange = true
    defer { suppressingOnChange = false }
    if state.localValue != value {
      state.localValue = value
      programmaticWriteCount += 1
      // Simulated native control `onChange` fires here; suppression prevents echo loop.
      if !suppressingOnChange {
        echoedOnChangeCount += 1
      }
    }
  }

  private static func applyPatches(
    node: NativeNode,
    patchMap: [UInt64: NativeNodePatch]
  ) -> NativeNode {
    if let patch = patchMap[node.nodeId] {
      return NativeNode(
        nodeId: patch.nodeId,
        kindId: patch.kindId,
        props: patch.props,
        modifiers: patch.modifiers,
        slots: patch.slots,
        children: patch.children
      )
    }
    let updatedSlots = node.slots.map { slot in
      NativeSlot(
        slotId: slot.slotId,
        children: slot.children.map { applyPatches(node: $0, patchMap: patchMap) }
      )
    }
    let updatedChildren = node.children.map { applyPatches(node: $0, patchMap: patchMap) }
    return NativeNode(
      nodeId: node.nodeId,
      kindId: node.kindId,
      props: node.props,
      modifiers: node.modifiers,
      slots: updatedSlots,
      children: updatedChildren
    )
  }

  private static func findNode(id: UInt64, in node: NativeNode) -> NativeNode? {
    if node.nodeId == id { return node }
    for slot in node.slots {
      for child in slot.children {
        if let found = findNode(id: id, in: child) { return found }
      }
    }
    for child in node.children {
      if let found = findNode(id: id, in: child) { return found }
    }
    return nil
  }
}
