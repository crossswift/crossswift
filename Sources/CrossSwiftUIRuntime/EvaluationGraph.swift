import CrossUICore
import Observation

/// Tracks state reads while evaluating bodies. A local state write invalidates
/// its readers and their ancestors; unrelated branches retain their raw element
/// trees, state slots and lifecycle registrations. Unknown notifications (for
/// example ObservableObject) conservatively invalidate the whole graph.
final class EvaluationGraph {
  static var active: EvaluationGraph?
  var onObservableChange: (() -> Void)?
  private static var nextID = 1
  private final class Node {
    let type: ObjectIdentifier
    let path: ViewPath
    let id: Int
    // Observed properties can change across evaluations. A one-shot
    // callback can still be retained by the old model after the view has
    // switched branches. Own the current callback lifetime here only.
    var observations: WeakPair?
    var wasObserving = false
    var revision = 0
    /// Increments only when this node's own inputs or state changed, not when
    /// only a descendant inside a `GeometryReader` scope became dirty.
    var inputRevision = 0
    weak var parent: Node?
    weak var graph: EvaluationGraph?
    var children: [Node] = []
    // Only populated for the unmatched suffix during a reorder.
    var remainingChildren: [ViewPath: Node]?
    var cursor = 0
    var dirty = true, descendantDirty = true, forceChildren = true
    var readsScrollViewport = false
    var lastScrollViewport: ScrollViewportContext?
    var readsVirtualRowDecorator = false
    var lastVirtualRowDecorator: NativeVirtualRowDecoratorBox?
    var inputChanged = true
    var result: Element?
    var join: JoinedChildren?
    var lastEquatableView: (any Equatable)?
    var lastEnvironment: EnvironmentValues?
    var lastModifierContentEnvironment: EnvironmentValues?
    var lastGlobalInvalidationEpoch = -1
    var reads = Set<StateKey>()
    var previousReads = Set<StateKey>()
    var state = Set<StateKey>()
    var lifecycle = Set<StateKey>()
    var subtreeHasStateOrLifecycle = false
    /// Dedicated child evaluation scope for `.geometry` nodes (`GeometryReader`).
    var geometryChild: Node?
    var geometryInputRevision = -1
    var geometryRect: CGRect?
    var geometryNamedOrigins: [AnyHashable: CGPoint]?
    var geometrySafeAreaInsets: EdgeInsets?
    var geometryDependsOnPosition = false
    lazy var reference = WeakNode(self)
    init(type: ObjectIdentifier, path: ViewPath, parent: Node?, graph: EvaluationGraph) {
      self.type = type
      self.path = path
      self.parent = parent
      self.graph = graph
      id = EvaluationGraph.nextID
      EvaluationGraph.nextID += 1
      graph.nodesByID[id] = WeakNode(self)
    }
    deinit {
      graph?.nodesByID.removeValue(forKey: id)
      graph?.scrollViewportReaders.remove(id)
      for key in reads {
        graph?.removeReader(id, of: key)
      }
      for key in state {
        graph?.removeStateOwner(id, of: key)
      }
    }
    func finishChildren() {
      if cursor < children.count {
        children.removeLast(children.count - cursor)
      }
      remainingChildren = nil
    }
    func retain() {
      guard subtreeHasStateOrLifecycle else { return }
      if !state.isEmpty { StateRegistry.shared.retain(state) }
      if !lifecycle.isEmpty { LifecycleRegistry.shared.retain(lifecycle) }
      for child in children where child.subtreeHasStateOrLifecycle {
        child.retain()
      }
    }
  }
  private final class WeakNode {
    weak var value: Node?
    init(_ value: Node) { self.value = value }
  }
  private final class WeakPair: @unchecked Sendable {
    weak var graph: EvaluationGraph?
    weak var node: Node?
    static func current(graph: EvaluationGraph, node: Node) -> WeakPair {
      if let pair = node.observations { return pair }
      let pair = WeakPair(graph: graph, node: node)
      node.observations = pair
      return pair
    }
    init(graph: EvaluationGraph, node: Node) {
      self.graph = graph
      self.node = node
    }
  }
  private var root: Node?
  private var current: Node?
  private struct ImageAssetKey: Hashable {
    let name: String
    let bundle: Bundle?
  }
  private var imagePaths: [ImageAssetKey: String] = [:]
  private var trackingObservation = false
  private var globalInvalidationEpoch = 0
  private var rootForced = false
  private var readers: [StateKey: [Int: WeakNode]] = [:]
  private var stateOwners: [StateKey: (id: Int, ref: WeakNode)] = [:]
  private var nodesByID: [Int: WeakNode] = [:]
  private var scrollViewportReaders: Set<Int> = []

  private func removeReader(_ id: Int, of key: StateKey) {
    readers[key]?.removeValue(forKey: id)
    if readers[key]?.isEmpty == true { readers.removeValue(forKey: key) }
  }

  private func removeStateOwner(_ id: Int, of key: StateKey) {
    if let entry = stateOwners[key], entry.id == id || entry.ref.value == nil {
      stateOwners.removeValue(forKey: key)
    }
  }

  func reset() {
    root = nil
    current = nil
    rootForced = false
    readers.removeAll()
    stateOwners.removeAll()
    nodesByID.removeAll()
    scrollViewportReaders.removeAll()
    globalInvalidationEpoch += 1
  }

  func invalidateAll() {
    globalInvalidationEpoch += 1
    rootForced = false
    root?.dirty = true
    root?.descendantDirty = true
    for entry in nodesByID.values {
      if let geo = entry.value?.geometryChild {
        geo.dirty = true
        geo.descendantDirty = true
      }
    }
  }

  /// Forces the root node to re-check its inputs on the next evaluation without
  /// incrementing `globalInvalidationEpoch`, so unchanged `Equatable` views
  /// (including an `Equatable` root or descendants during `VirtualList` slot
  /// rebinds) skip re-evaluation while changed inputs still flow downward.
  func markRootDirty() {
    rootForced = true
    if let geo = root?.geometryChild {
      geo.dirty = true
      geo.descendantDirty = true
    }
  }

  /// Marks only nodes that depend on scroll viewport metrics (and their
  /// ancestors) dirty. Falls back to `invalidateAll()` if no viewport readers
  /// have been registered yet.
  func invalidateScrollViewportReaders() {
    var found = false
    var staleIDs: [Int] = []
    for id in scrollViewportReaders {
      guard let node = nodesByID[id]?.value, node.readsScrollViewport else {
        staleIDs.append(id)
        continue
      }
      found = true
      markNodeDirty(node)
    }
    for id in staleIDs {
      scrollViewportReaders.remove(id)
    }
    if !found {
      invalidateAll()
    }
  }

  private func markNodeDirty(_ node: Node) {
    node.dirty = true
    var ancestor: Node? = node
    while let item = ancestor {
      if item.descendantDirty { break }
      item.descendantDirty = true
      ancestor = item.parent
    }
  }

  func hasReaders(for key: StateKey) -> Bool {
    guard let entries = readers[key] else { return false }
    return entries.values.contains(where: { $0.value != nil })
  }

  func invalidate(_ key: StateKey) {
    if let entries = readers[key] {
      var invalidated = false
      for entry in entries.values {
        guard let node = entry.value else { continue }
        markNodeDirty(node)
        invalidated = true
      }
      if invalidated { return }
    }
    if let owner = stateOwners[key]?.ref.value {
      markNodeDirty(owner)
      return
    }
    // External/published state with no tracked reader or owner conservatively invalidates all.
    invalidateAll()
  }
  func read(_ key: StateKey) {
    guard let current, current.reads.insert(key).inserted,
      !current.previousReads.contains(key)
    else { return }
    readers[key, default: [:]][current.id] = current.reference
  }
  func installState(_ key: StateKey) {
    guard let current else { return }
    current.state.insert(key)
    stateOwners[key] = (current.id, current.reference)
  }
  func installLifecycle(_ key: StateKey) { current?.lifecycle.insert(key) }
  func recordScrollViewportRead() {
    var item = current
    while let node = item {
      if node.readsScrollViewport { break }
      node.readsScrollViewport = true
      scrollViewportReaders.insert(node.id)
      item = node.parent
    }
  }
  func recordVirtualRowDecoratorRead() {
    var item = current
    while let node = item {
      if node.readsVirtualRowDecorator { break }
      node.readsVirtualRowDecorator = true
      item = node.parent
    }
  }
  /// A primitive's stored content is unchanged by its own internal state (for
  /// example a ScrollView offset). An ancestor supplying new input still wins.
  func withStoredContent(_ body: () -> Element) -> Element {
    guard let current, !current.inputChanged,
      current.lastGlobalInvalidationEpoch == globalInvalidationEpoch
    else { return body() }
    let previous = current.forceChildren
    current.forceChildren = false
    defer { current.forceChildren = previous }
    return body()
  }

  /// A viewport-only replay can keep the same stored collection. New
  /// parent inputs or an invalidation of the collection itself cannot.
  var currentInputsChanged: Bool { current?.forceChildren ?? true }

  var currentNodeID: Int { current?.id ?? 0 }

  /// Isolates a `ViewModifier`'s `content` subtree from state mutations private
  /// to the modifier itself (e.g. `ThinScrollbar` or `EdgeDissolveMask`), while
  /// still re-evaluating when an ancestor rebuilt the modifier or the modifier
  /// changed the environment passed into `content`.
  func withModifierStoredContent(ownerID: Int, _ body: () -> Element) -> Element {
    guard let current, ownerID != 0, let owner = nodesByID[ownerID]?.value else {
      return body()
    }
    let env = EnvironmentValues.current
    let envUnchanged = owner.lastModifierContentEnvironment.map { $0.isEquivalent(to: env) } ?? false
    owner.lastModifierContentEnvironment = env
    guard !owner.inputChanged && envUnchanged
      && owner.lastGlobalInvalidationEpoch == globalInvalidationEpoch
    else { return body() }
    let previous = current.forceChildren
    current.forceChildren = false
    defer { current.forceChildren = previous }
    return body()
  }

  /// Duplicate icons within a render pass share the result of the bundle
  /// lookup. Recheck on the next pass, including previously missing files.
  func imagePath(named name: String, in bundle: Bundle?, resolve: () -> String) -> String {
    let key = ImageAssetKey(name: name, bundle: bundle)
    if let cached = imagePaths[key] { return cached }
    let path = resolve()
    imagePaths[key] = path
    return path
  }

  // A stack can join direct siblings with several already flat fragments.
  // While a fragment shares the very same immutable array as last time,
  // its slice needs no copying. Rotate two buffers so the previous normalized
  // tree stays available during resolution. Published arrays keep Swift COW.
  private final class JoinedChildren {
    let sources: [[Element]]
    let positions: [(source: Int, destination: Int)]
    var current: [Element]
    var spare: [Element] = []

    init?(_ parts: [Element]) {
      var sources: [[Element]] = []
      var positions: [(Int, Int)] = []
      var count = 0
      for (i, part) in parts.enumerated() {
        if part.kind == .fragment {
          guard part.isPlainFragment, part.children.count > 1,
            part.children.allSatisfy({ $0.kind != .fragment && $0.kind != .empty })
          else { return nil }
          sources.append(part.children)
          count += part.children.count
        } else {
          guard part.kind != .empty else { return nil }
          positions.append((i, count))
          sources.append([])
          count += 1
        }
      }
      self.sources = sources
      self.positions = positions
      current = []
      current.reserveCapacity(count)
      for i in parts.indices {
        if sources[i].isEmpty { current.append(parts[i]) }
        else { current.append(contentsOf: sources[i]) }
      }
    }

    func matches(_ parts: [Element]) -> Bool {
      guard parts.count == sources.count else { return false }
      for i in parts.indices {
        if sources[i].isEmpty {
          if parts[i].kind == .fragment || parts[i].kind == .empty { return false }
        } else {
          guard parts[i].isPlainFragment, parts[i].children.count == sources[i].count,
            sources[i].withUnsafeBufferPointer({ old in
              parts[i].children.withUnsafeBufferPointer { $0.baseAddress == old.baseAddress }
            })
          else { return false }
        }
      }
      return true
    }

    func rotate(_ parts: [Element]) -> [Element] {
      if positions.isEmpty { return current }
      swap(&current, &spare)
      if current.isEmpty { current = spare }
      for pair in positions { current[pair.destination] = parts[pair.source] }
      return current
    }

    func releaseSiblings() {
      // Do not extend the lifetime of a replaced callback, view or state.
      guard !positions.isEmpty else { return }
      let placeholder = Element(kind: .empty)
      for pair in positions { spare[pair.destination] = placeholder }
    }
  }

  // Opt in only for top-level render passes with a matching cleanup point.
  // Wait until their previous normalized inputs have gone out of scope
  // before clearing the spare slots to avoid another whole-array copy.
  private var pendingJoins: [JoinedChildren]?

  func beginJoins() { pendingJoins = [] }

  func finishJoins() {
    for join in pendingJoins ?? [] { join.releaseSiblings() }
    pendingJoins = nil
  }

  func joinStackChildren(_ input: Element) -> [Element]? {
    guard let current else { return nil }
    guard pendingJoins != nil, !current.forceChildren,
      input.kind == .fragment, input.children.count > 1,
      input.children.contains(where: { $0.kind == .fragment }), input.isPlainFragment
    else {
      current.join = nil
      return nil
    }
    if let join = current.join, join.matches(input.children) {
      if !join.positions.isEmpty { pendingJoins?.append(join) }
      return join.rotate(input.children)
    }
    current.join = JoinedChildren(input.children)
    return current.join?.current
  }

  func evaluateRoot(_ body: () -> Element) -> Element {
    imagePaths.removeAll(keepingCapacity: true)
    let previous = Self.active
    Self.active = self
    defer { Self.active = previous }
    return ReadTracking.withTracker(self) {
      body()
    }
  }
  private static func sameEquatableView(_ lhs: (any Equatable)?, _ rhs: any Equatable) -> Bool {
    guard let lhs else { return false }
    return existentialEquals(lhs, rhs)
  }

  /// Equivalent to the aligned, unforced cache hit in evaluate(), before
  /// constructing a row value. A ForEach builder can itself read state in
  /// the parent's observation scope. Replay such builders to renew reads.
  func consumeCleanChild(type: ObjectIdentifier, path: ViewPath) -> Element? {
    guard let parent = current, !parent.forceChildren, parent.previousReads.isEmpty, !parent.wasObserving,
      parent.remainingChildren == nil, parent.cursor < parent.children.count
    else { return nil }
    let node = parent.children[parent.cursor]
    guard node.type == type, node.path === path, !node.descendantDirty,
      !node.readsScrollViewport, !node.readsVirtualRowDecorator,
      let cached = node.result
    else { return nil }
    parent.cursor += 1
    node.retain()
    return cached
  }

  func evaluate(
    type: ObjectIdentifier,
    path: ViewPath,
    equatableView: (any Equatable)? = nil,
    _ body: () -> Element
  ) -> Element {
    let parent = current
    let node: Node
    if let parent {
      let index = parent.cursor
      parent.cursor += 1
      if parent.remainingChildren == nil, index < parent.children.count,
        parent.children[index].type == type && parent.children[index].path == path
      {
        node = parent.children[index]
      } else {
        // A mount or append needs no index. On the first mismatch only index
        // unconsumed children. Removing each match prevents a moved node from
        // being reused again, even if its old position still contains it.
        if parent.remainingChildren == nil, index < parent.children.count {
          var map: [ViewPath: Node] = [:]
          map.reserveCapacity(parent.children.count - index)
          for existing in parent.children[index...] {
            map[existing.path] = existing
          }
          parent.remainingChildren = map
        }
        if let reused = parent.remainingChildren?.removeValue(forKey: path), reused.type == type {
          node = reused
        } else {
          node = Node(type: type, path: path, parent: parent, graph: self)
        }
        if index < parent.children.count {
          parent.children[index] = node
        } else {
          parent.children.append(node)
        }
      }
    } else if let root, root.type == type, root.path == path {
      node = root
    } else {
      node = Node(type: type, path: path, parent: nil, graph: self)
      root = node
    }
    // Only nodes that read the viewport or virtual row decorator compare them;
    // static rows inside a List skip the lookup.
    let viewportChanged =
      node.readsScrollViewport
      && node.lastScrollViewport != EnvironmentValues.current.scrollViewportContext
    let decoratorChanged =
      node.readsVirtualRowDecorator
      && (node.lastVirtualRowDecorator !== EnvironmentValues.current.nativeVirtualRowDecorator)
    let rootWasForced: Bool
    if parent == nil {
      rootWasForced = rootForced
      rootForced = false
    } else {
      rootWasForced = false
    }
    var forced = parent?.forceChildren ?? rootWasForced
    if forced, !viewportChanged, !decoratorChanged, let eqView = equatableView, !node.dirty, node.result != nil,
      node.lastGlobalInvalidationEpoch == globalInvalidationEpoch,
      let prevEnv = node.lastEnvironment,
      prevEnv.isEquivalent(to: EnvironmentValues.current),
      Self.sameEquatableView(node.lastEquatableView, eqView)
    {
      forced = false
    }
    if !forced && !node.descendantDirty && !viewportChanged && !decoratorChanged, let result = node.result {
      node.retain()
      return result
    }
    node.wasObserving = node.observations != nil
    node.observations = nil
    swap(&node.reads, &node.previousReads)
    node.reads.removeAll(keepingCapacity: true)
    node.state.removeAll(keepingCapacity: true)
    node.lifecycle.removeAll(keepingCapacity: true)
    let inputsChanged = forced || node.dirty || node.result == nil
    if inputsChanged { node.inputRevision += 1 }
    node.forceChildren = forced || node.dirty
    node.inputChanged = forced || node.result == nil
    node.cursor = 0
    current = node
    var result = body()
    for key in node.previousReads where !node.reads.contains(key) { removeReader(node.id, of: key) }
    let isFresh = result.evaluationID == 0
    result.evaluationID = node.id
    // Builders already renewed all state and observation dependencies. Retain
    // the old output revision only when the host did not invalidate all inputs.
    if isFresh, case .container = result.kind, node.lastGlobalInvalidationEpoch == globalInvalidationEpoch,
      let previous = node.result, result.sameLabels(as: previous)
    {
      result = previous
    } else {
      node.revision += 1
      result.evaluationRevision = node.revision
      result.evaluationTransformed = false
    }
    current = parent
    node.finishChildren()
    node.result = result
    // Modifiers restore the environment, so this is the value seen on entry.
    node.lastScrollViewport =
      node.readsScrollViewport ? EnvironmentValues.current.scrollViewportContext : nil
    node.lastVirtualRowDecorator =
      node.readsVirtualRowDecorator ? EnvironmentValues.current.nativeVirtualRowDecorator : nil
    if let eqView = equatableView {
      node.lastEquatableView = eqView
      node.lastEnvironment = EnvironmentValues.current
    } else {
      node.lastEquatableView = nil
      node.lastEnvironment = nil
    }
    node.subtreeHasStateOrLifecycle =
      !node.state.isEmpty || !node.lifecycle.isEmpty
      || node.children.contains(where: \.subtreeHasStateOrLifecycle)
    node.lastGlobalInvalidationEpoch = globalInvalidationEpoch
    node.dirty = false
    node.descendantDirty = false
    return result
  }

  /// Tracks `@Observable` reads exclusively for the currently evaluating node,
  /// without nesting across recursive child `_render` calls.
  func trackObservation<T>(_ body: () -> T) -> T {
    guard !trackingObservation, let node = current else { return body() }
    trackingObservation = true
    defer { trackingObservation = false }
    // onChange is an autoclosure. Construct its weak references only when
    // the body actually reads an observable property.
    return withObservationTracking {
      body()
    } onChange: { [weak pair = WeakPair.current(graph: self, node: node)] in
      guard let pair else { return }
      if Thread.isMainThread {
        if let graph = pair.graph, let target = pair.node, target.observations === pair {
          graph.markNodeDirty(target)
          graph.onObservableChange?()
        }
      } else {
        Task { @MainActor [weak pair] in
          guard let pair, let graph = pair.graph, let target = pair.node,
            target.observations === pair
          else { return }
          graph.markNodeDirty(target)
          graph.onObservableChange?()
        }
      }
    }
  }

  func retainGeometry(ownerID: Int) {
    guard ownerID != 0, let geo = nodesByID[ownerID]?.value?.geometryChild else { return }
    geo.retain()
  }

  /// Evaluates a `GeometryReader` builder inside this `EvaluationGraph` so its
  /// descendants participate in incremental `@State` / `@Observable` tracking,
  /// `evaluationID` stability, and `reusesLayout` caching.
  func evaluateGeometry(
    ownerID: Int,
    rect: CGRect,
    namedOrigins: [AnyHashable: CGPoint],
    _ body: () -> Element
  ) -> Element {
    guard ownerID != 0, let owner = nodesByID[ownerID]?.value else {
      return body()
    }
    let currentSafeArea = GeometrySnapshot.active?.safeAreaInsets ?? .zero
    let scopeRoot: Node
    let needsFullRebuild: Bool
    if let existing = owner.geometryChild {
      scopeRoot = existing
      let geometryChanged: Bool
      if owner.geometryDependsOnPosition {
        geometryChanged =
          owner.geometryRect != rect
          || owner.geometryNamedOrigins != namedOrigins
      } else {
        geometryChanged = owner.geometryRect?.size != rect.size
      }
      needsFullRebuild =
        owner.geometryInputRevision != owner.inputRevision
        || geometryChanged
        || owner.geometrySafeAreaInsets != currentSafeArea
        || scopeRoot.dirty
    } else {
      scopeRoot = Node(
        type: ObjectIdentifier(EvaluationGraph.self),
        path: owner.path,
        parent: owner,
        graph: self
      )
      owner.geometryChild = scopeRoot
      needsFullRebuild = true
    }
    let currentViewport = EnvironmentValues.current.scrollViewportContext
    let viewportChanged =
      scopeRoot.readsScrollViewport && scopeRoot.lastScrollViewport != currentViewport
    if !needsFullRebuild && !scopeRoot.descendantDirty && !viewportChanged, let cached = scopeRoot.result {
      if owner.geometryDependsOnPosition {
        GeometrySnapshot.active?.dependsOnPosition = true
      }
      scopeRoot.retain()
      return cached
    }
    let previousActive = Self.active
    let previousCurrent = current
    Self.active = self
    current = scopeRoot
    defer {
      current = previousCurrent
      Self.active = previousActive
    }
    return ReadTracking.withTracker(self) {
      scopeRoot.wasObserving = scopeRoot.observations != nil
      scopeRoot.observations = nil
      swap(&scopeRoot.reads, &scopeRoot.previousReads)
      scopeRoot.reads.removeAll(keepingCapacity: true)
      scopeRoot.state.removeAll(keepingCapacity: true)
      scopeRoot.lifecycle.removeAll(keepingCapacity: true)
      scopeRoot.forceChildren = needsFullRebuild
      scopeRoot.inputChanged = needsFullRebuild
      scopeRoot.cursor = 0
      let result = body()
      for key in scopeRoot.previousReads where !scopeRoot.reads.contains(key) {
        removeReader(scopeRoot.id, of: key)
      }
      scopeRoot.finishChildren()
      let readPosition = GeometrySnapshot.active?.dependsOnPosition ?? false
      owner.geometryDependsOnPosition =
        needsFullRebuild ? readPosition : (owner.geometryDependsOnPosition || readPosition)
      if owner.geometryDependsOnPosition {
        GeometrySnapshot.active?.dependsOnPosition = true
      }
      owner.geometryInputRevision = owner.inputRevision
      owner.geometryRect = rect
      owner.geometryNamedOrigins = owner.geometryDependsOnPosition ? namedOrigins : nil
      owner.geometrySafeAreaInsets = currentSafeArea
      scopeRoot.result = result
      scopeRoot.lastScrollViewport = scopeRoot.readsScrollViewport ? currentViewport : nil
      scopeRoot.subtreeHasStateOrLifecycle =
        !scopeRoot.state.isEmpty || !scopeRoot.lifecycle.isEmpty
        || scopeRoot.children.contains(where: \.subtreeHasStateOrLifecycle)
      scopeRoot.dirty = false
      scopeRoot.descendantDirty = false
      return result
    }
  }
}
