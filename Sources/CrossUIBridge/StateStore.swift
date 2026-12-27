import CrossUICore

/// Interned logical identity path for mounted components inside a `BridgeSession`.
///
/// Component paths track logical composition structure (parent components, named
/// slots, conditional branches, explicit keys, and sibling positions) completely
/// independently of emitted wire `NativeNode.nodeId`s. A composite view may emit
/// zero, one, or multiple wire nodes while keeping a stable, unique state identity.
package final class ComponentPath: Hashable, @unchecked Sendable {
  package enum Segment: Hashable, Sendable {
    case index(Int)
    case branch(siblingIndex: Int, branch: Int)
    case slot(UInt16)
    case key(String)
    case duplicateKey(String, occurrence: Int)
    case node(kindId: UInt16, siblingIndex: Int)
    case keyedNode(kindId: UInt16, key: String)
    case duplicateKeyedNode(kindId: UInt16, key: String, occurrence: Int)
    case children
  }

  private final class WeakChild {
    weak var path: ComponentPath?
    let identity: ObjectIdentifier

    init(_ path: ComponentPath) {
      self.path = path
      self.identity = ObjectIdentifier(path)
    }
  }

  private let parent: ComponentPath?
  private let segment: Segment?
  private let lock = CoreLock()
  private var childTable: [Segment: WeakChild] = [:]

  package init() {
    self.parent = nil
    self.segment = nil
  }

  private init(parent: ComponentPath, segment: Segment) {
    self.parent = parent
    self.segment = segment
  }

  deinit {
    guard let parent, let segment else { return }
    parent.removeChildIfMatching(segment: segment, identity: ObjectIdentifier(self))
  }

  private func removeChildIfMatching(segment: Segment, identity: ObjectIdentifier) {
    lock.withLock {
      if let entry = childTable[segment], entry.identity == identity {
        childTable.removeValue(forKey: segment)
      }
    }
  }

  package func child(_ segment: Segment) -> ComponentPath {
    lock.withLock {
      if let existing = childTable[segment]?.path {
        return existing
      }
      let next = ComponentPath(parent: self, segment: segment)
      childTable[segment] = WeakChild(next)
      return next
    }
  }

  package func isDescendant(of ancestor: ComponentPath) -> Bool {
    var cursor: ComponentPath? = self
    while let current = cursor {
      if current === ancestor { return true }
      cursor = current.parent
    }
    return false
  }

  package static func == (lhs: ComponentPath, rhs: ComponentPath) -> Bool {
    lhs === rhs
  }

  package func hash(into hasher: inout Hasher) {
    hasher.combine(ObjectIdentifier(self))
  }
}

private protocol _BridgeStateProperty {
  func mount(
    in store: NativeStateStore,
    path: ComponentPath,
    ownerType: ObjectIdentifier,
    propertyIndex: Int
  ) -> StateMountBinding
}

private final class ValueSnapshot<T>: @unchecked Sendable {
  private let lock = CoreLock()
  private var value: T
  private var revision: UInt64

  init(_ value: T, revision: UInt64) {
    self.value = value
    self.revision = revision
  }

  func read() -> T {
    lock.withLock { value }
  }

  func update(_ newValue: T, revision newRevision: UInt64) {
    let discarded: T? = lock.withLock {
      guard newRevision >= revision else { return nil }
      let old = value
      value = newValue
      revision = newRevision
      return old
    }
    withExtendedLifetime(discarded) {}
  }
}

extension State: _BridgeStateProperty {
  fileprivate func mount(
    in store: NativeStateStore,
    path: ComponentPath,
    ownerType: ObjectIdentifier,
    propertyIndex: Int
  ) -> StateMountBinding {
    let key = NativeStateStore.SlotKey(
      path: path,
      ownerType: ownerType,
      propertyIndex: propertyIndex
    )
    let initial = initialValue
    let (generation, snapshot) = store.installSlot(key: key, initial: initial)
    let binding = Binding<Value>(
      get: { [weak store] in
        guard let store else { return snapshot.read() }
        return store.readSlot(key: key, generation: generation, snapshot: snapshot)
      },
      set: { [weak store] newValue in
        store?.writeSlot(
          key: key,
          generation: generation,
          newValue: newValue,
          snapshot: snapshot
        )
      }
    )
    if generation != 0 {
      attachMount(
        mountID: StateMountID(storeID: store.storeID, generation: generation),
        locationID: key,
        binding: binding
      )
    }
    return StateMountBinding(storageID: storageID, locationID: key, binding: binding)
  }
}

/// Cache of `@State` property indices per concrete struct type so stateless views
/// avoid per-render `Mirror` reflection overhead.
private final class StatePropertyIndexCache: @unchecked Sendable {
  static let shared = StatePropertyIndexCache()
  private let lock = CoreLock()
  private var indicesByType: [ObjectIdentifier: [Int]] = [:]

  func indices(for typeID: ObjectIdentifier) -> [Int]? {
    lock.withLock { indicesByType[typeID] }
  }

  func store(_ indices: [Int], for typeID: ObjectIdentifier) {
    lock.withLock { indicesByType[typeID] = indices }
  }
}

/// Monotonic store ID generator so `StateMountID` never suffers from pointer-address ABA.
private final class StoreIDGenerator: @unchecked Sendable {
  static let shared = StoreIDGenerator()
  private let lock = CoreLock()
  private var nextID: UInt64 = 1

  func next() -> UInt64 {
    lock.withLock {
      let id = nextID
      nextID &+= 1
      if nextID == 0 { nextID = 1 }
      return id
    }
  }
}

/// Root-owned, thread-safe reactive state store for a `BridgeSession`.
///
/// Each mounted `(ComponentPath, ownerType, propertyIndex)` slot receives a monotonic
/// mount generation. Unmounted slots are pruned only after a render pass commits
/// cleanly. Bindings created for an earlier mount generation become safe no-ops on
/// write and retain their pre-unmount snapshot on read, preventing stale callbacks
/// from mutating or observing a newer component later mounted at the same path.
package final class NativeStateStore: @unchecked Sendable {
  package struct SlotKey: Hashable, @unchecked Sendable {
    let path: ComponentPath
    let ownerType: ObjectIdentifier
    let propertyIndex: Int
  }

  private struct Entry {
    var value: Any
    let generation: UInt64
    let snapshot: AnyObject
    var revision: UInt64
  }

  package let storeID: UInt64 = StoreIDGenerator.shared.next()
  package let rootPath = ComponentPath()

  // Recursive lock protects against same-thread re-entrancy inside `Equatable.==`
  // during `writeSlot`, while callbacks and removed-entry deallocations always run
  // outside the lock to prevent lock-inversion deadlocks.
  private let lock = CoreRecursiveLock()
  private var entries: [SlotKey: Entry] = [:]
  private var currentPassLiveKeys = Set<SlotKey>()
  private var nextGeneration: UInt64 = 1
  private var isClosed: Bool = false
  private var mutationHandler: (@Sendable () -> Void)?

  package init() {}

  package func setMutationHandler(_ handler: (@Sendable () -> Void)?) {
    let old: (@Sendable () -> Void)? = lock.withLock {
      let previous = mutationHandler
      mutationHandler = handler
      return previous
    }
    withExtendedLifetime(old) {}
  }

  package var activeSlotCount: Int {
    lock.withLock { entries.count }
  }

  package func beginPass() {
    let oldKeys: Set<SlotKey> = lock.withLock {
      let previous = currentPassLiveKeys
      currentPassLiveKeys = Set<SlotKey>(minimumCapacity: previous.count)
      return previous
    }
    withExtendedLifetime(oldKeys) {}
  }

  package func retainSubtree(under ancestor: ComponentPath) {
    lock.withLock {
      guard !isClosed else { return }
      for key in entries.keys where key.path.isDescendant(of: ancestor) {
        currentPassLiveKeys.insert(key)
      }
    }
  }

  package func commitPass() {
    let removed: ([SlotKey], [Entry]) = lock.withLock {
      guard !isClosed else { return ([], []) }
      var staleKeys: [SlotKey] = []
      var staleEntries: [Entry] = []
      for key in entries.keys where !currentPassLiveKeys.contains(key) {
        staleKeys.append(key)
      }
      staleEntries.reserveCapacity(staleKeys.count)
      for key in staleKeys {
        if let entry = entries.removeValue(forKey: key) {
          staleEntries.append(entry)
        }
      }
      return (staleKeys, staleEntries)
    }
    withExtendedLifetime(removed) {}
  }

  package func close() {
    let discarded: ([SlotKey: Entry], Set<SlotKey>, (@Sendable () -> Void)?) = lock.withLock {
      isClosed = true
      let oldEntries = entries
      let oldLive = currentPassLiveKeys
      let oldHandler = mutationHandler
      entries.removeAll()
      currentPassLiveKeys.removeAll()
      mutationHandler = nil
      return (oldEntries, oldLive, oldHandler)
    }
    withExtendedLifetime(discarded) {}
  }

  package func mount<V>(_ view: V, at path: ComponentPath) -> StateMountScope? {
    let ownerType = ObjectIdentifier(V.self)
    if let cachedIndices = StatePropertyIndexCache.shared.indices(for: ownerType) {
      if cachedIndices.isEmpty { return nil }
      let children = Mirror(reflecting: view).children
      var bindings: [StateMountBinding] = []
      bindings.reserveCapacity(cachedIndices.count)
      for index in cachedIndices {
        let child = children[children.index(children.startIndex, offsetBy: index)].value
        if let stateProp = child as? any _BridgeStateProperty {
          bindings.append(
            stateProp.mount(
              in: self,
              path: path,
              ownerType: ownerType,
              propertyIndex: index
            )
          )
        }
      }
      return bindings.isEmpty ? nil : StateMountScope(entries: bindings)
    }

    let mirror = Mirror(reflecting: view)
    var foundIndices: [Int] = []
    var bindings: [StateMountBinding] = []
    for (index, child) in mirror.children.enumerated() {
      if let stateProp = child.value as? any _BridgeStateProperty {
        bindings.append(
          stateProp.mount(
            in: self,
            path: path,
            ownerType: ownerType,
            propertyIndex: index
          )
        )
        foundIndices.append(index)
      }
    }
    if mirror.displayStyle == .struct, !(V.self is any CustomReflectable.Type) {
      StatePropertyIndexCache.shared.store(foundIndices, for: ownerType)
    }
    return bindings.isEmpty ? nil : StateMountScope(entries: bindings)
  }

  fileprivate func installSlot<Value>(
    key: SlotKey,
    initial: Value
  ) -> (generation: UInt64, snapshot: ValueSnapshot<Value>) {
    var discardedEntry: Entry? = nil
    let result: (UInt64, ValueSnapshot<Value>) = lock.withLock {
      guard !isClosed else {
        return (0, ValueSnapshot(initial, revision: 0))
      }
      currentPassLiveKeys.insert(key)
      if let existing = entries[key],
         existing.value is Value,
         let existingSnapshot = existing.snapshot as? ValueSnapshot<Value>
      {
        return (existing.generation, existingSnapshot)
      }
      let generation = nextGeneration
      nextGeneration &+= 1
      if nextGeneration == 0 { nextGeneration = 1 }
      let snapshot = ValueSnapshot(initial, revision: 0)
      discardedEntry = entries.updateValue(
        Entry(value: initial, generation: generation, snapshot: snapshot, revision: 0),
        forKey: key
      )
      return (generation, snapshot)
    }
    withExtendedLifetime(discardedEntry) {}
    return result
  }

  fileprivate func readSlot<Value>(
    key: SlotKey,
    generation: UInt64,
    snapshot: ValueSnapshot<Value>
  ) -> Value {
    let resolved: (Value, UInt64)? = lock.withLock {
      guard !isClosed,
            generation != 0,
            let entry = entries[key],
            entry.generation == generation,
            let typed = entry.value as? Value
      else {
        return nil
      }
      return (typed, entry.revision)
    }
    if let (value, revision) = resolved {
      snapshot.update(value, revision: revision)
      return value
    }
    return snapshot.read()
  }

  fileprivate func writeSlot<Value>(
    key: SlotKey,
    generation: UInt64,
    newValue: Value,
    snapshot: ValueSnapshot<Value>
  ) {
    let outcome: (didWrite: Bool, revision: UInt64, callback: (@Sendable () -> Void)?, oldValue: Any?) =
      lock.withLock {
        guard !isClosed,
              generation != 0,
              var entry = entries[key],
              entry.generation == generation
        else {
          return (false, 0, nil, nil)
        }
        if coreExistentialEquals(entry.value, newValue) {
          return (false, 0, nil, nil)
        }
        let previousValue = entry.value
        entry.value = newValue
        entry.revision &+= 1
        entries[key] = entry
        return (true, entry.revision, mutationHandler, previousValue)
      }
    withExtendedLifetime(outcome.oldValue) {}
    guard outcome.didWrite else { return }
    snapshot.update(newValue, revision: outcome.revision)
    outcome.callback?()
  }
}
