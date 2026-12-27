import CrossUICore

// Ordered modifier chains, deterministic FNV-1a tree builder, and logical
// component-path tracking for the native frameworks (`SwiftCompose` and `SwiftArkUI`).

public struct NativeModifierEntry {
  public let modifierId: UInt16
  public let args: [NativeValue]
  public let handler: ((NativeHostEvent) -> Void)?

  public init(
    modifierId: UInt16,
    args: [NativeValue] = [],
    handler: ((NativeHostEvent) -> Void)? = nil
  ) {
    self.modifierId = modifierId
    self.args = args
    self.handler = handler
  }
}

/// Ordered, duplicate-preserving modifier chain shared by SwiftCompose and SwiftArkUI.
public struct NativeModifierChain {
  public var entries: [NativeModifierEntry]

  public init(entries: [NativeModifierEntry] = []) {
    self.entries = entries
  }

  public static var empty: NativeModifierChain { NativeModifierChain() }

  public var isEmpty: Bool { entries.isEmpty }

  public func appending(modifierId: UInt16, args: [NativeValue] = []) -> NativeModifierChain {
    var copy = self
    copy.entries.append(NativeModifierEntry(modifierId: modifierId, args: args))
    return copy
  }

  public func appendingHandler(
    modifierId: UInt16,
    leadingArgs: [NativeValue] = [],
    handler: @escaping (NativeHostEvent) -> Void
  ) -> NativeModifierChain {
    var copy = self
    copy.entries.append(
      NativeModifierEntry(modifierId: modifierId, args: leadingArgs, handler: handler)
    )
    return copy
  }

  public func merged(with other: NativeModifierChain) -> NativeModifierChain {
    if entries.isEmpty { return other }
    if other.entries.isEmpty { return self }
    return NativeModifierChain(entries: entries + other.entries)
  }
}

internal struct HandlerSlotKey: Equatable, Hashable {
  let nodeId: UInt64
  let isModifier: Bool
  let targetId: UInt16
  let occurrence: UInt16
}

internal struct RegisteredHandler {
  let token: UInt64
  let nodeId: UInt64
  let closure: (NativeHostEvent) -> Void
}

/// Builds a deterministic `NativeNode` tree with FNV-1a structural + key + slot
/// identity, tracks logical component state scopes independently of wire `nodeId`s,
/// and registers event closures into stable handler tokens.
public final class NativeTreeBuilder {
  private struct Scope {
    var hash: UInt64
    var nextChildIndex: Int = 0
  }

  private struct ComponentScope {
    let path: ComponentPath
    var nextChildIndex: Int = 0
    var seenKeys: [String: Int] = [:]
  }

  // FNV-1a 64-bit constants. Output nodeIds are masked to 53 bits so they
  // round-trip losslessly through JSON `number` in ArkTS as well as Kotlin `Long`.
  private static let fnvOffsetBasis: UInt64 = 0xcbf29ce484222325
  private static let fnvPrime: UInt64 = 0x00000100000001b3
  private static let safeIntegerMask: UInt64 = 0x001F_FFFF_FFFF_FFFF

  private var scopes: [Scope] = [Scope(hash: fnvOffsetBasis)]
  private var componentScopes: [ComponentScope]
  private var mountScopes: [StateMountScope] = []
  private var usedNodeIds = Set<UInt64>()
  private let previousHandlers: [HandlerSlotKey: UInt64]
  private var nextHandlerToken: UInt64
  private let stateStore: NativeStateStore?
  internal private(set) var handlersBySlot: [HandlerSlotKey: UInt64] = [:]
  internal private(set) var handlersByToken: [UInt64: RegisteredHandler] = [:]
  internal private(set) var diagnostics: [BridgeDiagnostic] = []
  private var propHandlerCounts: [UInt64: [UInt16: UInt16]] = [:]
  private var modifierHandlerCounts: [UInt64: [UInt16: UInt16]] = [:]

  public init() {
    self.previousHandlers = [:]
    self.nextHandlerToken = 1
    self.stateStore = nil
    self.componentScopes = [ComponentScope(path: ComponentPath())]
  }

  internal init(
    previousHandlers: [HandlerSlotKey: UInt64],
    nextHandlerToken: UInt64,
    stateStore: NativeStateStore?
  ) {
    self.previousHandlers = previousHandlers
    self.nextHandlerToken = nextHandlerToken
    self.stateStore = stateStore
    self.componentScopes = [ComponentScope(path: stateStore?.rootPath ?? ComponentPath())]
  }

  internal var allocatedNextHandlerToken: UInt64 { nextHandlerToken }

  /// Enters a logical component scope, installs any `@State` properties on `view`
  /// against the owning session's `NativeStateStore`, and evaluates `body`.
  package func withComponent<V, R>(_ view: V, _ body: () -> R) -> R {
    let parentIdx = componentScopes.count - 1
    let siblingIndex = componentScopes[parentIdx].nextChildIndex
    componentScopes[parentIdx].nextChildIndex += 1
    let path = componentScopes[parentIdx].path.child(.index(siblingIndex))
    componentScopes.append(ComponentScope(path: path))
    defer { componentScopes.removeLast() }

    let mountedScope = stateStore?.mount(view, at: path)
    if let mountedScope {
      mountScopes.append(mountedScope)
    }
    defer {
      if mountedScope != nil {
        mountScopes.removeLast()
      }
    }
    return StateMountContext.withScopes(mountScopes) {
      body()
    }
  }

  /// Marks all mounted state slots under the current logical component scope as live.
  /// Used when a cached subtree is reused without re-evaluating its body.
  package func retainCurrentComponentSubtree() {
    guard let stateStore, let currentPath = componentScopes.last?.path else { return }
    stateStore.retainSubtree(under: currentPath)
  }

  package func recordDiagnostic(_ diagnostic: BridgeDiagnostic) {
    diagnostics.append(diagnostic)
  }

  /// Reserves one structural sibling index without emitting a node (used by
  /// `if` optional branches when nil so following siblings keep stable nodeIds
  /// and component state paths).
  public func consumeEmptySlot() {
    scopes[scopes.count - 1].nextChildIndex += 1
    componentScopes[componentScopes.count - 1].nextChildIndex += 1
  }

  /// Pushes a branch-isolated scope (used by `if / else` conditional branches).
  public func withBranch<T>(_ branch: Int, _ body: () -> T) -> T {
    let parentIdx = scopes.count - 1
    let siblingIndex = scopes[parentIdx].nextChildIndex
    scopes[parentIdx].nextChildIndex += 1
    var h = scopes[parentIdx].hash
    h = Self.mix(h, byte: 0x42) // 'B'
    h = Self.mix(h, int: siblingIndex)
    h = Self.mix(h, byte: 0x3A) // ':'
    h = Self.mix(h, int: branch)
    scopes.append(Scope(hash: h))

    let compParentIdx = componentScopes.count - 1
    let compSiblingIndex = componentScopes[compParentIdx].nextChildIndex
    componentScopes[compParentIdx].nextChildIndex += 1
    let compPath = componentScopes[compParentIdx].path.child(
      .branch(siblingIndex: compSiblingIndex, branch: branch)
    )
    componentScopes.append(ComponentScope(path: compPath))

    defer {
      componentScopes.removeLast()
      scopes.removeLast()
    }
    return body()
  }

  /// Pushes an explicit key scope independent of parent sibling order (for lists
  /// and keyed subtrees). Diagnoses duplicate keys under the same parent scope
  /// and disambiguates them so siblings never overwrite each other's state.
  public func withKey<T>(_ key: String, _ body: () -> T) -> T {
    let parentHash = scopes[scopes.count - 1].hash
    var h = parentHash
    h = Self.mix(h, byte: 0x4B) // 'K'
    h = Self.mix(h, string: key)
    scopes.append(Scope(hash: h))

    let compParentIdx = componentScopes.count - 1
    let seen = componentScopes[compParentIdx].seenKeys[key, default: 0] + 1
    componentScopes[compParentIdx].seenKeys[key] = seen
    let compPath: ComponentPath
    if seen == 1 {
      compPath = componentScopes[compParentIdx].path.child(.key(key))
    } else {
      diagnostics.append(.duplicateKey(key: key, occurrence: seen))
      compPath = componentScopes[compParentIdx].path.child(.duplicateKey(key, occurrence: seen))
    }
    componentScopes.append(ComponentScope(path: compPath))

    defer {
      componentScopes.removeLast()
      scopes.removeLast()
    }
    return body()
  }

  /// Pushes an isolated named-slot scope (`slotId`) so children in different
  /// named slots of the same parent never share or collide on `nodeId` or state path.
  public func withSlot(_ slotId: UInt16, _ body: () -> [NativeNode]) -> NativeSlot {
    let parentHash = scopes[scopes.count - 1].hash
    var h = parentHash
    h = Self.mix(h, byte: 0x53) // 'S'
    h = Self.mix(h, uint16: slotId)
    scopes.append(Scope(hash: h))

    let compParentIdx = componentScopes.count - 1
    let compPath = componentScopes[compParentIdx].path.child(.slot(slotId))
    componentScopes.append(ComponentScope(path: compPath))

    let children = body()

    componentScopes.removeLast()
    scopes.removeLast()
    return NativeSlot(slotId: slotId, children: children)
  }

  /// Registers a prop event handler closure for `(nodeId, propId)` and returns
  /// its stable (when retained) or newly allocated `handlerToken`.
  public func registerHandler(
    nodeId: UInt64,
    propId: UInt16,
    closure: @escaping (NativeHostEvent) -> Void
  ) -> UInt64 {
    let occurrence = propHandlerCounts[nodeId, default: [:]][propId, default: 0]
    propHandlerCounts[nodeId, default: [:]][propId] = occurrence &+ 1
    let key = HandlerSlotKey(
      nodeId: nodeId,
      isModifier: false,
      targetId: propId,
      occurrence: occurrence
    )
    return allocateOrReuseToken(for: key, nodeId: nodeId, closure: closure)
  }

  /// Registers a modifier event handler closure (e.g. `.clickable` / `.onClick`).
  public func registerModifierHandler(
    nodeId: UInt64,
    modifierId: UInt16,
    closure: @escaping (NativeHostEvent) -> Void
  ) -> UInt64 {
    let occurrence = modifierHandlerCounts[nodeId, default: [:]][modifierId, default: 0]
    modifierHandlerCounts[nodeId, default: [:]][modifierId] = occurrence &+ 1
    let key = HandlerSlotKey(
      nodeId: nodeId,
      isModifier: true,
      targetId: modifierId,
      occurrence: occurrence
    )
    return allocateOrReuseToken(for: key, nodeId: nodeId, closure: closure)
  }

  /// Materializes an ordered modifier chain into wire `NativeModifierOp`s,
  /// preserving duplicate modifier IDs and exact chain ordering.
  public func materializeModifiers(
    nodeId: UInt64,
    chain: NativeModifierChain
  ) -> [NativeModifierOp] {
    guard !chain.isEmpty else { return [] }
    var result: [NativeModifierOp] = []
    result.reserveCapacity(chain.entries.count)
    for entry in chain.entries {
      if let handler = entry.handler {
        let token = registerModifierHandler(
          nodeId: nodeId,
          modifierId: entry.modifierId,
          closure: handler
        )
        var args = entry.args
        args.append(.handler(token))
        result.append(NativeModifierOp(modifierId: entry.modifierId, args: args))
      } else {
        result.append(NativeModifierOp(modifierId: entry.modifierId, args: entry.args))
      }
    }
    return result
  }

  /// Appends additional ordered modifiers onto already-emitted nodes while
  /// keeping their `nodeId` intact.
  public func appendModifiers(
    _ chain: NativeModifierChain,
    to nodes: [NativeNode]
  ) -> [NativeNode] {
    guard !chain.isEmpty else { return nodes }
    return nodes.map { node in
      let extra = materializeModifiers(nodeId: node.nodeId, chain: chain)
      return NativeNode(
        nodeId: node.nodeId,
        kindId: node.kindId,
        props: node.props,
        modifiers: node.modifiers + extra,
        slots: node.slots,
        children: node.children
      )
    }
  }

  /// Emits a node with deterministic `nodeId`, registering prop & modifier handlers
  /// and isolating named slots and default children under the node's own path.
  public func emitNode(
    kindId: UInt16,
    explicitKey: String? = nil,
    modifiers: NativeModifierChain = .empty,
    buildProps: (_ nodeId: UInt64, _ builder: NativeTreeBuilder) -> [NativeProp] = { _, _ in [] },
    buildSlots: () -> [NativeSlot] = { [] },
    buildChildren: () -> [NativeNode] = { [] }
  ) -> NativeNode {
    let (nodeHash, nodeId) = deriveNodeId(kindId: kindId, explicitKey: explicitKey)

    let compParentIdx = componentScopes.count - 1
    let nodeCompPath: ComponentPath
    if let key = explicitKey {
      let seen = componentScopes[compParentIdx].seenKeys[key, default: 0] + 1
      componentScopes[compParentIdx].seenKeys[key] = seen
      if seen == 1 {
        nodeCompPath = componentScopes[compParentIdx].path.child(
          .keyedNode(kindId: kindId, key: key)
        )
      } else {
        diagnostics.append(.duplicateKey(key: key, occurrence: seen))
        nodeCompPath = componentScopes[compParentIdx].path.child(
          .duplicateKeyedNode(kindId: kindId, key: key, occurrence: seen)
        )
      }
    } else {
      let compSiblingIndex = componentScopes[compParentIdx].nextChildIndex
      componentScopes[compParentIdx].nextChildIndex += 1
      nodeCompPath = componentScopes[compParentIdx].path.child(
        .node(kindId: kindId, siblingIndex: compSiblingIndex)
      )
    }

    scopes.append(Scope(hash: nodeHash))
    componentScopes.append(ComponentScope(path: nodeCompPath))

    let props = buildProps(nodeId, self)
    let materializedModifiers = materializeModifiers(nodeId: nodeId, chain: modifiers)
    let slots = buildSlots()

    let childrenHash = Self.mix(nodeHash, byte: 0x43) // 'C'
    scopes.append(Scope(hash: childrenHash))
    componentScopes.append(ComponentScope(path: nodeCompPath.child(.children)))
    let children = buildChildren()
    componentScopes.removeLast()
    scopes.removeLast()

    componentScopes.removeLast()
    scopes.removeLast()
    return NativeNode(
      nodeId: nodeId,
      kindId: kindId,
      props: props,
      modifiers: materializedModifiers,
      slots: slots,
      children: children
    )
  }

  /// Convenience overload for emitting a node with pre-built static props.
  public func emitNode(
    kindId: UInt16,
    explicitKey: String? = nil,
    props: [NativeProp],
    modifiers: NativeModifierChain = .empty,
    buildSlots: () -> [NativeSlot] = { [] },
    buildChildren: () -> [NativeNode] = { [] }
  ) -> NativeNode {
    emitNode(
      kindId: kindId,
      explicitKey: explicitKey,
      modifiers: modifiers,
      buildProps: { _, _ in props },
      buildSlots: buildSlots,
      buildChildren: buildChildren
    )
  }

  // MARK: - Private Helpers

  private func allocateOrReuseToken(
    for key: HandlerSlotKey,
    nodeId: UInt64,
    closure: @escaping (NativeHostEvent) -> Void
  ) -> UInt64 {
    let token: UInt64
    if let reused = previousHandlers[key] {
      token = reused
    } else {
      token = nextHandlerToken
      nextHandlerToken &+= 1
    }
    let boundClosure: (NativeHostEvent) -> Void
    if mountScopes.isEmpty {
      boundClosure = closure
    } else {
      let capturedScopes = mountScopes
      boundClosure = { event in
        StateMountContext.withScopes(capturedScopes) {
          closure(event)
        }
      }
    }
    handlersBySlot[key] = token
    handlersByToken[token] = RegisteredHandler(token: token, nodeId: nodeId, closure: boundClosure)
    return token
  }

  private func deriveNodeId(kindId: UInt16, explicitKey: String?) -> (hash: UInt64, nodeId: UInt64) {
    let parentIdx = scopes.count - 1
    var h = scopes[parentIdx].hash
    if let key = explicitKey {
      h = Self.mix(h, byte: 0x45) // 'E' explicit key
      h = Self.mix(h, string: key)
    } else {
      let siblingIndex = scopes[parentIdx].nextChildIndex
      scopes[parentIdx].nextChildIndex += 1
      h = Self.mix(h, byte: 0x49) // 'I' structural index
      h = Self.mix(h, int: siblingIndex)
    }
    h = Self.mix(h, byte: 0x4E) // 'N' kindId
    h = Self.mix(h, uint16: kindId)

    var candidate = Self.maskSafeId(h)
    var disambiguator: UInt64 = 1
    while usedNodeIds.contains(candidate) {
      h = Self.mix(h, uint64: disambiguator)
      candidate = Self.maskSafeId(h)
      disambiguator &+= 1
    }
    usedNodeIds.insert(candidate)
    return (h, candidate)
  }

  private static func maskSafeId(_ hash: UInt64) -> UInt64 {
    let masked = hash & safeIntegerMask
    return masked == 0 ? 1 : masked
  }

  private static func mix(_ hash: UInt64, byte: UInt8) -> UInt64 {
    (hash ^ UInt64(byte)) &* fnvPrime
  }

  private static func mix(_ hash: UInt64, uint16: UInt16) -> UInt64 {
    var h = mix(hash, byte: UInt8(truncatingIfNeeded: uint16))
    h = mix(h, byte: UInt8(truncatingIfNeeded: uint16 >> 8))
    return h
  }

  private static func mix(_ hash: UInt64, uint64: UInt64) -> UInt64 {
    var h = hash
    var v = uint64
    for _ in 0..<8 {
      h = mix(h, byte: UInt8(truncatingIfNeeded: v))
      v >>= 8
    }
    return h
  }

  private static func mix(_ hash: UInt64, int: Int) -> UInt64 {
    mix(hash, uint64: UInt64(bitPattern: Int64(int)))
  }

  private static func mix(_ hash: UInt64, string: String) -> UInt64 {
    var h = hash
    for b in string.utf8 {
      h = mix(h, byte: b)
    }
    h = mix(h, byte: 0xFF)
    return h
  }
}
