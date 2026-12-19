#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
/// State belongs to a mounted view/property, not the place its value was
/// constructed. Two same-typed siblings therefore keep independent slots.

/// Interns structural paths for the lifetime of the nodes and state using them.
/// Child lookup is local to the parent, so StateKey never hashes a full path.
package final class ViewPath: Hashable {
  private enum Component: Hashable {
    case index(Int)
    case id(AnyHashable)
  }
  private final class Child {
    weak var path: ViewPath?
    init(_ path: ViewPath) { self.path = path }
  }
  private let parent: ViewPath?
  // Nil for a root, so the cached shortcut never forms a retain cycle.
  private let rootPath: ViewPath?
  private let component: Component?
  private var children: [Component: Child] = [:]

  init() {
    parent = nil
    rootPath = nil
    component = nil
  }

  private init(parent: ViewPath, component: Component) {
    self.parent = parent
    rootPath = parent.root
    self.component = component
  }

  deinit {
    if let component { parent?.children.removeValue(forKey: component) }
  }

  var root: ViewPath { rootPath ?? self }

  func isDescendant(of ancestor: ViewPath) -> Bool {
    var cursor: ViewPath? = self
    while let current = cursor {
      if current === ancestor { return true }
      cursor = current.parent
    }
    return false
  }

  var stablePath: String {
    var segments: [String] = []
    var cursor: ViewPath? = self
    while let current = cursor {
      if let component = current.component {
        switch component {
        case .index(let index):
          segments.append("i:\(index)")
        case .id(let hashable):
          segments.append("id:\(HotReloadCodec.stableIDComponent(hashable))")
        }
      }
      cursor = current.parent
    }
    segments.reverse()
    return segments.joined(separator: "/")
  }

  func appending(index: Int) -> ViewPath { child(.index(index)) }
  func appending(id: AnyHashable) -> ViewPath { child(.id(id)) }

  private func child(_ component: Component) -> ViewPath {
    if let path = children[component]?.path { return path }
    let path = ViewPath(parent: self, component: component)
    children[component] = Child(path)
    return path
  }

  package static func == (lhs: ViewPath, rhs: ViewPath) -> Bool { lhs === rhs }
  package func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

private enum PublishedKeyTag {}

struct StateKey: Hashable {
  let path: ViewPath
  let owner: ObjectIdentifier
  let property: Int
}
protocol _StateProperty { func install(_ key: StateKey) }
public final class StateRegistry {
  public static let shared = StateRegistry()
  private let publishedKeyLock = NSLock()
  private let publishedRootPath = ViewPath()
  private var nextPublishedPropertyID = 1
  private(set) var values: [StateKey: Any] = [:]
  // Distinct from the current pass's live keys. Includes detached installs
  // and writes outside a render so teardown can reclaim them without a scan
  // of other renderers or virtual row slots.
  private var installedByRoot: [ObjectIdentifier: Set<StateKey>] = [:]
  private var liveByRoot: [ObjectIdentifier: Set<StateKey>] = [:]
  private var committingRoots: Set<ObjectIdentifier> = []
  var ownerTypeNames: [ObjectIdentifier: String] = [:]
  var propertyLabels: [ObjectIdentifier: [Int: String]] = [:]
  var pendingHotReload: HotReloadRestoreBuffer?
  var appStorageBindings: [StateKey: HotReloadAppStorageBinding] = [:]
  public var onChange: (() -> Void)?
  var onStateChange: ((StateKey) -> Void)?
  private struct Observer {
    let change: () -> Void
    let stateChange: (StateKey) -> Void
  }
  private var observers: [ObjectIdentifier: Observer] = [:]
  func registerOwnerType(_ id: ObjectIdentifier, name: String) {
    if ownerTypeNames[id] == nil {
      ownerTypeNames[id] = HotReloadCodec.normalizeTypeName(name)
    }
  }
  func registerPropertyLabel(owner: ObjectIdentifier, property: Int, label: String) {
    propertyLabels[owner, default: [:]][property] = label
  }
  func observe(_ root: ViewPath, change: @escaping () -> Void, stateChange: @escaping (StateKey) -> Void) {
    observers[ObjectIdentifier(root)] = Observer(change: change, stateChange: stateChange)
  }
  func removeObserver(_ root: ViewPath) {
    let rootID = ObjectIdentifier(root)
    observers.removeValue(forKey: rootID)
    for key in installedByRoot.removeValue(forKey: rootID) ?? [] {
      values.removeValue(forKey: key)
      appStorageBindings.removeValue(forKey: key)
    }
    liveByRoot.removeValue(forKey: rootID)
    LifecycleRegistry.shared.remove(root)
    SceneStorageStore.shared.remove(root: root)
    LazyHeightCache.shared.remove(root: root)
  }
  func makePublishedKey() -> StateKey {
    publishedKeyLock.lock()
    let id = nextPublishedPropertyID
    nextPublishedPropertyID += 1
    publishedKeyLock.unlock()
    return StateKey(
      path: publishedRootPath,
      owner: ObjectIdentifier(PublishedKeyTag.self),
      property: id
    )
  }
  func isPublishedKey(_ key: StateKey) -> Bool {
    key.owner == ObjectIdentifier(PublishedKeyTag.self)
  }
  func notifyPublishedChange(_ key: StateKey) {
    if let onStateChange {
      onStateChange(key)
    } else {
      onChange?()
    }
    for observer in Array(observers.values) { observer.stateChange(key) }
  }
  func notifyChange() {
    onChange?()
    for observer in Array(observers.values) { observer.change() }
  }
  private init() {}
  public func reset() {
    LifecycleRegistry.shared.reset()
    SceneStorageStore.shared.reset()
    LazyHeightCache.shared.reset()
    FocusedValues.active = FocusedValues()
    values.removeAll()
    installedByRoot.removeAll()
    liveByRoot.removeAll()
    appStorageBindings.removeAll()
    pendingHotReload = nil
    onChange = nil
    onStateChange = nil
    observers.removeAll()
  }
  func begin(root: ViewPath) {
    liveByRoot[ObjectIdentifier(root)] = []
  }
  func retain(_ keys: Set<StateKey>) {
    if let first = keys.first {
      liveByRoot[ObjectIdentifier(first.path.root), default: []].formUnion(keys)
    }
    GeometrySnapshot.active?.state.formUnion(keys)
  }
  func retainSubtree(under ancestor: ViewPath) {
    let rootID = ObjectIdentifier(ancestor.root)
    var retained: Set<StateKey> = []
    for key in installedByRoot[rootID] ?? [] where key.path.isDescendant(of: ancestor) {
      retained.insert(key)
    }
    if !retained.isEmpty {
      liveByRoot[rootID, default: []].formUnion(retained)
      GeometrySnapshot.active?.state.formUnion(retained)
      if let graph = EvaluationGraph.active {
        for key in retained {
          graph.installState(key)
        }
      }
    }
  }
  func end(root: ViewPath) {
    let rootID = ObjectIdentifier(root)
    let live = liveByRoot[rootID] ?? []
    for key in installedByRoot[rootID] ?? [] where !live.contains(key) {
      installedByRoot[rootID]?.remove(key)
      values.removeValue(forKey: key)
      appStorageBindings.removeValue(forKey: key)
    }
  }
  func install<Value>(_ key: StateKey, initial: Value, allowHotReloadRestore: Bool = true) {
    EvaluationGraph.active?.installState(key)
    GeometrySnapshot.active?.state.insert(key)
    liveByRoot[ObjectIdentifier(key.path.root), default: []].insert(key)
    if values[key] == nil {
      installedByRoot[ObjectIdentifier(key.path.root), default: []].insert(key)
      if allowHotReloadRestore, pendingHotReload != nil,
         let restored: Value = consumePendingHotReloadValue(for: key, as: Value.self)
      {
        values[key] = restored
      } else {
        values[key] = initial
      }
    }
  }
  func installLazy<Value>(_ key: StateKey, initial: () -> Value) -> Value {
    EvaluationGraph.active?.installState(key)
    GeometrySnapshot.active?.state.insert(key)
    liveByRoot[ObjectIdentifier(key.path.root), default: []].insert(key)
    if let value = values[key] as? Value { return value }
    installedByRoot[ObjectIdentifier(key.path.root), default: []].insert(key)
    if pendingHotReload != nil,
       let restored: Value = consumePendingHotReloadValue(for: key, as: Value.self)
    {
      values[key] = restored
      return restored
    }
    let value = initial()
    values[key] = value
    return value
  }
  func value<Value>(_ key: StateKey, initial: Value) -> Value {
    EvaluationGraph.active?.read(key)
    return values[key] as? Value ?? initial
  }
  func withCommittedLiveSet(root: ViewPath, _ body: () -> Void) {
    let rootID = ObjectIdentifier(root)
    let inserted = committingRoots.insert(rootID).inserted
    defer {
      if inserted { committingRoots.remove(rootID) }
    }
    body()
  }
  func set<Value>(_ key: StateKey, value: Value) {
    let rootID = ObjectIdentifier(key.path.root)
    if committingRoots.contains(rootID), liveByRoot[rootID]?.contains(key) == false {
      // Unmounted view's `onDisappear` writing to its own dead `@State` slot
      // that `end(root:)` is about to purge: ignore so it cannot trigger a
      // spurious `invalidateAll()` full re-render pass.
      return
    }
    if let old = values[key] {
      if existentialEquals(old, value) { return }
    } else {
      installedByRoot[rootID, default: []].insert(key)
    }
    values[key] = value
    if let observer = observers[rootID] {
      observer.stateChange(key)
    } else if let onStateChange {
      onStateChange(key)
    } else {
      onChange?()
    }
  }
}

/// Compares two arbitrary values using `Equatable` conformance when `lhs` conforms.
func existentialEquals(_ lhs: Any, _ rhs: Any) -> Bool {
  func openEqual<T: Equatable>(_ a: T, _ b: Any) -> Bool {
    guard let b = b as? T else { return false }
    return a == b
  }
  guard let eq = lhs as? any Equatable else { return false }
  return openEqual(eq, rhs)
}

/// Evaluates `body` under an ephemeral `ViewPath` root and reclaims any
/// state, lifecycle, or scene-storage entries created during the detached pass.
@MainActor
func withDetachedViewPath<R>(_ body: (ViewPath) -> R) -> R {
  let path = ViewPath()
  defer { StateRegistry.shared.removeObserver(path) }
  return body(path)
}
@propertyWrapper public struct State<Value>: _StateProperty, @unchecked Sendable {
  private final class Storage {
    var value: Value
    var key: StateKey?
    init(_ value: Value) { self.value = value }
  }
  private let storage: Storage
  nonisolated public init(wrappedValue: Value) { storage = Storage(wrappedValue) }
  nonisolated public init(initialValue: Value) { self.init(wrappedValue: initialValue) }
  func install(_ key: StateKey) {
    storage.key = key
    StateRegistry.shared.install(key, initial: storage.value)
  }
  public var wrappedValue: Value {
    get {
      guard let key = storage.key else { return storage.value }
      return StateRegistry.shared.value(key, initial: storage.value)
    }
    nonmutating set {
      storage.value = newValue
      if let key = storage.key { StateRegistry.shared.set(key, value: newValue) }
    }
  }
  public var projectedValue: Binding<Value> {
    Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
  }
  var installedKey: StateKey? { storage.key }
}
