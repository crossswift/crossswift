import Foundation

/// Pure-native SwiftUI driver backed by ``LayoutEngine`` and ``NativeTreeSession``.
///
/// - ``LayoutEngine`` (using `backend.leafMeasurer`) is the sole layout authority,
///   emitting parent-local `batchSetFrames` deltas and explicit `setScrollContentSize`
///   updates across all desktop hosts.
/// - `LazyVStack` / `LazyHStack` / `LazyVGrid` / `LazyHGrid` / `List` use pull-based
///   native recycling (`VirtualList`), evaluating only visible rows on demand.
/// - `LayoutAnimator` drives `withAnimation` and `.animation(_:value:)` frame updates.
@MainActor @preconcurrency
public final class NativeRenderer {
  public let backend: any NativeNodeBackend
  private var root: AnyView
  private let rootPath = ViewPath()
  private let session = NativeTreeSession()
  private let evaluations = EvaluationGraph()

  private var isAttached = false
  private var isRendering = false
  public var isRenderingNow: Bool { isRendering }
  private var needsRender = false
  private var interactiveDepth = 0
  private var observableWakeupScheduled = false
  private var dirtySlots: [(listID: NativeNodeID, slotID: UInt64)] = []
  private var appliedColorScheme: ColorScheme?
  private var viewportSize: Size?
  private var activeDragExceeded: Set<NativeNodeID> = []
  private var previousNormalized: Element?
  private var previousResolvedScheme: ColorScheme?
  private var previousLaidOut: Element?
  private var elementIDAllocator = NodeIDAllocator()
  private var layoutRenderPass = 0
  private var layoutEngine = LayoutEngine()
  private let layoutAnimations = LayoutAnimator()
  private var pendingAnimation: Animation?
  private var pendingAnimationExplicit = false
  private var pendingDisablesAnimations = false
  private var animationLoopActive = false
  private let coalesceCache = NativeNodeCoalescer.CoalesceCache()

  /// Clock used for animation interpolation and pointer gesture timestamps; override in tests.
  public var clock: () -> TimeInterval = { Date.timeIntervalSinceReferenceDate }

  public private(set) var lastStats = NativeRenderStats()
  /// Optional performance collector; incurs no measurement work when `nil`.
  public var perfMonitor: PerfMonitor?
  public var onDidFinishRenderPasses: (() -> Void)?
  /// Unified Layer 3 root-coordinate pointer and gesture arbiter.
  public let pointerArbiter = PointerGestureArbiter()
  /// Stateful tri-state incremental bridge emitter (`noop` / `delta` / `full`).
  public let deltaEncoder = NativeTreeDeltaEncoder()

  public var rootNodeID: NativeNodeID? { session.rootID }
  public var liveNodeCount: Int { session.liveNodeCount }
  /// True while layout or color animations are still interpolating across frames.
  public var hasActiveAnimations: Bool { layoutAnimations.hasActiveMotions }
  public func firstNodeID(of kind: NativeNodeKind) -> NativeNodeID? {
    session.firstNodeID(of: kind)
  }
  /// Returns the latest parent-local frame committed for `id`.
  public func frame(for id: NativeNodeID) -> Rect? {
    session.node(for: id)?.frame
  }

  public init(
    backend: any NativeNodeBackend,
    root: AnyView
  ) {
    self.backend = backend
    self.root = root
    self.session.coalesceCache = coalesceCache
    attach()
  }

  private func syncLeafMeasurer() {
    let hostMeasurer = backend.leafMeasurer
    if layoutEngine.leafMeasurer !== hostMeasurer {
      layoutEngine.leafMeasurer = hostMeasurer
    }
  }

  /// Clears leaf measurement caches (e.g. on system font scale, DPI, or theme change)
  /// and schedules a single re-layout pass.
  public func invalidateMeasurements() {
    layoutEngine.invalidateMeasurements()
    coalesceCache.removeAll()
    previousLaidOut = nil
    setNeedsRender()
  }

  deinit {
    StateRegistry.shared.removeObserver(rootPath)
  }

  private static let traceEnabled: Bool = {
    let val = ProcessInfo.processInfo.environment["CROSSSWIFTUI_POINTER_TRACE"]
    return val == "1" || val == "true"
  }()

  private static func trace(_ message: String) {
    guard traceEnabled else { return }
    if let data = ("[CrossSwiftUI.Render] " + message + "\n").data(using: .utf8) {
      FileHandle.standardError.write(data)
    }
  }

  private func attach() {
    guard !isAttached else { return }
    isAttached = true

    StateRegistry.shared.observe(
      rootPath,
      change: { [weak self] in
        Self.trace("StateRegistry.notifyChange (invalidateAll)")
        self?.evaluations.invalidateAll()
        self?.scheduleRender()
      },
      stateChange: { [weak self] key in
        Self.trace("StateRegistry.stateChange prop=\(key.property)")
        self?.evaluations.invalidate(key)
        self?.scheduleRender()
      }
    )

    evaluations.onObservableChange = { [weak self] in
      self?.scheduleObservableRender()
    }

    session.onSlotInvalidated = { [weak self] listID, slotID in
      self?.scheduleSlotRebind(listID: listID, slotID: slotID)
    }

    backend.onTap = { [weak self] id in
      self?.dispatchTap(id)
    }
    backend.onDoubleTap = { [weak self] id in
      self?.dispatchDoubleTap(id)
    }
    backend.onLinkTap = { [weak self] id, linkIndex in
      self?.dispatchLinkTap(id, linkIndex: linkIndex)
    }
    backend.onHover = { [weak self] id, hovered in
      self?.dispatchHover(id, hovered: hovered)
    }
    backend.onSecondaryTap = { [weak self] id, point in
      self?.dispatchSecondaryTap(id, at: point)
    }
    backend.onDrag = { [weak self] id, phase, start, current in
      self?.dispatchDrag(id, phase: phase, start: start, current: current)
    }
    backend.onRawPointer = { [weak self] event in
      _ = self?.dispatchPointer(event)
    }
    backend.onNodeSizeChanged = { [weak self] id, size in
      self?.dispatchNodeSizeChanged(id, size: size)
    }
    backend.onNodeFrameChanged = { [weak self] id, frame in
      self?.dispatchNodeFrameChanged(id, frame: frame)
    }
    backend.onTextChanged = { [weak self] id, text in
      self?.dispatchTextChanged(id, text: text)
    }
    backend.onSubmit = { [weak self] id in
      self?.dispatchSubmit(id)
    }
    backend.onPopupDismiss = { [weak self] id in
      self?.dispatchPopupDismiss(id)
    }
    backend.onBoolChanged = { [weak self] id, value in
      self?.dispatchBoolChanged(id, value: value)
    }
    backend.onDoubleChanged = { [weak self] id, value in
      self?.dispatchDoubleChanged(id, value: value)
    }
    backend.onIntChanged = { [weak self] id, value in
      self?.dispatchIntChanged(id, value: value)
    }
    backend.onScrollGeometryChanged = { [weak self] id, offset, contentSize, containerSize in
      self?.dispatchScrollGeometry(
        id, offset: offset, contentSize: contentSize, containerSize: containerSize)
    }
    backend.onBindVirtualRow = { [weak self] listID, slotID, rowIndex in
      self?.bindVirtualRow(listID: listID, slotID: slotID, rowIndex: rowIndex)
    }
    backend.onRecycleVirtualRow = { [weak self] listID, slotID in
      self?.recycleVirtualRow(listID: listID, slotID: slotID)
    }
    backend.onTeardownVirtualRow = { [weak self] listID, slotID in
      self?.teardownVirtualRow(listID: listID, slotID: slotID)
    }
  }

  public func unmount() {
    guard isAttached else { return }
    isAttached = false
    needsRender = false
    observableWakeupScheduled = false
    dirtySlots.removeAll()
    evaluations.reset()
    evaluations.onObservableChange = nil
    session.onSlotInvalidated = nil
    backend.onTap = nil
    backend.onDoubleTap = nil
    backend.onLinkTap = nil
    backend.onHover = nil
    backend.onSecondaryTap = nil
    backend.onDrag = nil
    backend.onRawPointer = nil
    pointerArbiter.reset(scene: session)
    deltaEncoder.bumpSessionGeneration()
    backend.onNodeSizeChanged = nil
    backend.onNodeFrameChanged = nil
    backend.onTextChanged = nil
    backend.onSubmit = nil
    backend.onPopupDismiss = nil
    backend.onBoolChanged = nil
    backend.onDoubleChanged = nil
    backend.onIntChanged = nil
    backend.onScrollGeometryChanged = nil
    backend.onBindVirtualRow = nil
    backend.onRecycleVirtualRow = nil
    backend.onTeardownVirtualRow = nil
    var removals: [NativeMutation] = session.overlayIDs.map { .remove(id: $0) }
    if let rootID = session.rootID {
      removals.append(.remove(id: rootID))
    }
    if !removals.isEmpty {
      backend.apply(removals)
    }
    activeDragExceeded.removeAll()
    previousNormalized = nil
    previousResolvedScheme = nil
    previousLaidOut = nil
    elementIDAllocator = NodeIDAllocator()
    layoutAnimations.reset()
    pendingAnimation = nil
    pendingAnimationExplicit = false
    pendingDisablesAnimations = false
    animationLoopActive = false
    layoutEngine.invalidateMeasurements()
    coalesceCache.removeAll()
    session.reset()
    StateRegistry.shared.removeObserver(rootPath)
  }

  public func mount() {
    if !isAttached { attach() }
    renderNow()
    StateRegistry.shared.finishHotReloadRestore()
  }

  public func setRoot(_ newRoot: AnyView) {
    root = newRoot
    previousNormalized = nil
    previousResolvedScheme = nil
    previousLaidOut = nil
    elementIDAllocator = NodeIDAllocator()
    layoutAnimations.reset()
    coalesceCache.removeAll()
    setNeedsRender()
  }

  public func resize(to size: Size) {
    if let prev = viewportSize,
      abs(prev.width - size.width) < 0.5 && abs(prev.height - size.height) < 0.5
    {
      return
    }
    viewportSize = size
    setNeedsRender()
  }

  public func setNeedsRender() {
    guard isAttached else { return }
    evaluations.invalidateAll()
    scheduleRender()
  }

  public func renderIfNeeded() {
    guard isAttached, !isRendering else { return }
    if needsRender {
      renderNow()
    } else if !dirtySlots.isEmpty {
      flushDirtySlots()
    }
  }

  // MARK: - Event dispatch

  /// Coalesces state/observable writes triggered by a discrete user interaction
  /// (tap, selection, toggle, picker, key press) and flushes the render pass
  /// synchronously before returning to the host toolkit, avoiding frame-timer
  /// scheduling lag.
  private func performInteractiveAction<T>(_ body: () -> T) -> T {
    interactiveDepth += 1
    let result = body()
    interactiveDepth -= 1
    if interactiveDepth == 0 && isAttached && (needsRender || !dirtySlots.isEmpty) && !isRendering {
      renderIfNeeded()
    }
    return result
  }

  public func dispatchTap(_ id: NativeNodeID) {
    guard let node = session.node(for: id), node.props.enabled, node.props.visible else { return }
    performInteractiveAction {
      node.handlers.action?()
    }
  }

  public func dispatchDoubleTap(_ id: NativeNodeID) {
    guard let node = session.node(for: id), node.props.enabled, node.props.visible else { return }
    node.handlers.doubleTapAction?()
  }

  public func dispatchLinkTap(_ id: NativeNodeID, linkIndex: Int) {
    guard let node = session.node(for: id), node.props.enabled, node.props.visible else { return }
    performInteractiveAction {
      node.handlers.linkActions[linkIndex]?()
    }
  }

  public func dispatchHover(_ id: NativeNodeID, hovered: Bool) {
    guard let node = session.node(for: id), node.props.enabled, node.props.visible else { return }
    node.handlers.hoverAction?(hovered)
  }

  public func dispatchSecondaryTap(_ id: NativeNodeID, at point: Point) {
    guard let node = session.node(for: id), node.props.enabled, node.props.visible else { return }
    performInteractiveAction {
      node.handlers.secondaryAction?(point)
    }
  }

  public func dispatchDrag(_ id: NativeNodeID, phase: Int, start: Point, current: Point) {
    guard let node = session.node(for: id), node.props.enabled, node.props.visible else { return }
    let dx = current.x - start.x
    let dy = current.y - start.y
    let minDistance = max(0.0, node.handlers.dragMinimumDistance)
    if phase == 0 {
      activeDragExceeded.remove(id)
      if minDistance > 0 {
        return
      }
      activeDragExceeded.insert(id)
    } else if phase == 1 {
      if !activeDragExceeded.contains(id) {
        if hypot(dx, dy) < minDistance {
          return
        }
        activeDragExceeded.insert(id)
      }
    } else {
      let wasActive = activeDragExceeded.remove(id) != nil
      if !wasActive && minDistance > 0 {
        return
      }
    }
    let value = DragGesture.Value(
      location: CGPoint(x: current.x, y: current.y),
      startLocation: CGPoint(x: start.x, y: start.y),
      translation: CGSize(width: dx, height: dy),
      time: Date()
    )
    node.handlers.dragAction?(value, phase == 2)
  }

  public func dispatchNodeSizeChanged(_ id: NativeNodeID, size: Size) {
    _ = (id, size)
  }

  public func dispatchNodeFrameChanged(_ id: NativeNodeID, frame: CGRect) {
    _ = (id, frame)
  }

  public func dispatchTextChanged(_ id: NativeNodeID, text: String) {
    guard let node = session.node(for: id), node.props.enabled else { return }
    performInteractiveAction {
      node.handlers.textAction?(text)
    }
  }

  public func dispatchSubmit(_ id: NativeNodeID) {
    guard let node = session.node(for: id), node.props.enabled else { return }
    performInteractiveAction {
      node.handlers.submitAction?()
    }
  }

  public func dispatchPopupDismiss(_ id: NativeNodeID) {
    guard let node = session.node(for: id) else { return }
    performInteractiveAction {
      node.handlers.dismissAction?()
    }
  }

  public func dispatchBoolChanged(_ id: NativeNodeID, value: Bool) {
    guard let node = session.node(for: id), node.props.enabled else { return }
    performInteractiveAction {
      node.handlers.boolAction?(value)
    }
  }

  public func dispatchDoubleChanged(_ id: NativeNodeID, value: Double, ended: Bool = true) {
    guard let node = session.node(for: id), node.props.enabled else { return }
    node.handlers.doubleAction?(value, ended)
  }

  public func dispatchIntChanged(_ id: NativeNodeID, value: Int) {
    guard let node = session.node(for: id), node.props.enabled else { return }
    performInteractiveAction {
      node.handlers.intAction?(value)
    }
  }

  public func dispatchScrollGeometry(
    _ id: NativeNodeID,
    offset: Point,
    contentSize: Size,
    containerSize: Size
  ) {
    session.setScrollOffset(id, offset: offset)
    guard let node = session.node(for: id), !node.handlers.scrollGeometryHandlers.isEmpty else {
      return
    }
    let insets = node.props.scrollContentInsets
    let adjOffset = CGPoint(x: offset.x - insets.leading, y: offset.y - insets.top)
    let adjContent = CGSize(
      width: max(0, contentSize.width - insets.leading - insets.trailing),
      height: max(0, contentSize.height - insets.top - insets.bottom)
    )
    let geo = ScrollGeometry(
      contentOffset: adjOffset,
      contentSize: adjContent,
      contentInsets: insets,
      containerSize: CGSize(width: containerSize.width, height: containerSize.height)
    )
    for handler in node.handlers.scrollGeometryHandlers {
      handler(geo)
    }
  }

  public func dispatchKeyPress(_ press: KeyPress) -> Bool {
    performInteractiveAction {
      session.dispatchKeyPress(press)
    }
  }

  /// Dispatches a raw root-content-relative ``PointerEvent`` through ``pointerArbiter``
  /// over the mounted `NativeTreeSession` (overlays topmost-first, then root tree).
  @discardableResult
  public func dispatchPointer(_ event: PointerEvent) -> Bool {
    performInteractiveAction {
      pointerArbiter.handle(event, scene: session)
    }
  }

  /// Evaluates any pending long-press in ``pointerArbiter`` at `timestamp`.
  @discardableResult
  public func checkPointerLongPressTimeout(at timestamp: TimeInterval) -> Bool {
    performInteractiveAction {
      pointerArbiter.checkLongPressTimeout(at: timestamp, scene: session)
    }
  }

  /// Advances active layout/color animations to `clock()`.
  /// Returns `true` if animations remain in flight after this frame.
  @discardableResult
  public func stepAnimations() -> Bool {
    guard isAttached else {
      animationLoopActive = false
      return false
    }
    if needsRender {
      renderNow()
      let active = layoutAnimations.hasActiveMotions
      if !active { animationLoopActive = false }
      return active
    }
    guard layoutAnimations.hasActiveMotions else {
      animationLoopActive = false
      return false
    }
    renderNow()
    let active = layoutAnimations.hasActiveMotions
    if !active { animationLoopActive = false }
    return active
  }

  /// Encodes the current retained tree into a tri-state (`noop` / `delta` / `full`)
  /// cross-boundary bridge batch carrying node handles, kinds, frames, prop summaries,
  /// and child orders.
  public func encodeTreeDelta(
    acknowledgedGeneration: UInt64? = nil,
    forceFull: Bool = false
  ) -> NativeTreeDeltaBatch {
    deltaEncoder.encode(
      session: session,
      acknowledgedGeneration: acknowledgedGeneration,
      forceFull: forceFull
    )
  }

  /// Advances the bridge session generation and resets the delta baseline so the
  /// next ``encodeTreeDelta(acknowledgedGeneration:forceFull:)`` emits a `.full` snapshot.
  @discardableResult
  public func bumpBridgeSessionGeneration() -> UInt64 {
    deltaEncoder.bumpSessionGeneration()
  }

  // MARK: - Pull-based virtual list lifecycle

  @discardableResult
  public func bindVirtualRow(listID: NativeNodeID, slotID: UInt64, rowIndex: Int) -> NativeNodeID? {
    syncLeafMeasurer()
    var mutations: [NativeMutation] = []
    var frameUpdates: [(NativeNodeID, Rect)] = []
    var scrollContentSizes: [(NativeNodeID, Size)] = []
    var slotExtentUpdates: [(NativeNodeID, UInt64, Double)] = []
    var stats = NativeRenderStats()
    let boundID = session.bindVirtualRow(
      listID: listID,
      slotID: slotID,
      rowIndex: rowIndex,
      rootPath: rootPath,
      into: &mutations,
      frameUpdates: &frameUpdates,
      scrollContentSizes: &scrollContentSizes,
      slotExtentUpdates: &slotExtentUpdates,
      engineLayout: layoutEngine,
      stats: &stats
    )
    if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty
      || !slotExtentUpdates.isEmpty
    {
      let commitStart = Date.timeIntervalSinceReferenceDate
      if !mutations.isEmpty {
        backend.apply(mutations)
      }
      if !frameUpdates.isEmpty {
        backend.batchSetFrames(frameUpdates)
      }
      for (scrollID, contentSize) in scrollContentSizes {
        backend.setScrollContentSize(scrollID, size: contentSize)
      }
      for (slotListID, changedSlotID, newExtent) in slotExtentUpdates {
        backend.setVirtualSlotExtent(slotListID, slotID: changedSlotID, extent: newExtent)
      }
      stats.commitMs = (Date.timeIntervalSinceReferenceDate - commitStart) * 1000
      stats.mutationsCount = mutations.count
      stats.frameUpdatesCount = frameUpdates.count
    }
    lastStats = stats
    return boundID
  }

  public func recycleVirtualRow(listID: NativeNodeID, slotID: UInt64) {
    session.recycleVirtualRow(listID: listID, slotID: slotID)
  }

  public func teardownVirtualRow(listID: NativeNodeID, slotID: UInt64) {
    var mutations: [NativeMutation] = []
    var stats = NativeRenderStats()
    session.teardownVirtualRow(listID: listID, slotID: slotID, into: &mutations, stats: &stats)
    if !mutations.isEmpty {
      backend.apply(mutations)
    }
  }

  public func activeSlotCount(for listID: NativeNodeID) -> Int {
    session.activeSlotCount(for: listID)
  }

  // MARK: - Scheduling & Render pass

  private func capturePendingAnimationContext() {
    if AnimationContext.disablesAnimations {
      pendingDisablesAnimations = true
      pendingAnimation = nil
      pendingAnimationExplicit = true
    } else if AnimationContext.isExplicit {
      pendingAnimation = AnimationContext.current
      pendingAnimationExplicit = true
    } else if let animation = AnimationContext.current {
      pendingAnimation = animation
    }
  }

  private func scheduleAnimationLoopIfNeeded() {
    guard isAttached, layoutAnimations.hasActiveMotions, !animationLoopActive else { return }
    animationLoopActive = true
    if !backend.requestAnimationFrame({ [weak self] in
      guard let self else { return false }
      return self.stepAnimations()
    }) {
      Self.trace("requestAnimationFrame returned false")
      animationLoopActive = false
    } else {
      Self.trace("requestAnimationFrame scheduled")
    }
  }

  private func scheduleRender() {
    guard isAttached else { return }
    capturePendingAnimationContext()
    needsRender = true
    if isRendering || interactiveDepth > 0 { return }
    let asyncScheduled = backend.requestRender({ [weak self] in
      Self.trace("requestRender callback fired")
      self?.renderIfNeeded()
    })
    Self.trace("scheduleRender async=\(asyncScheduled)")
    if !asyncScheduled {
      renderIfNeeded()
    }
  }

  private func scheduleObservableRender() {
    guard isAttached else { return }
    capturePendingAnimationContext()
    needsRender = true
    if isRendering || interactiveDepth > 0 || observableWakeupScheduled { return }
    observableWakeupScheduled = true
    Task { @MainActor [weak self] in
      guard let self else { return }
      self.observableWakeupScheduled = false
      self.renderIfNeeded()
    }
  }

  private func scheduleSlotRebind(listID: NativeNodeID, slotID: UInt64) {
    guard isAttached else { return }
    if !dirtySlots.contains(where: { $0.listID == listID && $0.slotID == slotID }) {
      dirtySlots.append((listID, slotID))
    }
    if isRendering || observableWakeupScheduled { return }
    observableWakeupScheduled = true
    Task { @MainActor [weak self] in
      guard let self else { return }
      self.observableWakeupScheduled = false
      self.renderIfNeeded()
    }
  }

  private func flushDirtySlots() {
    guard isAttached, !isRendering, !dirtySlots.isEmpty else { return }
    var passes = 0
    while !dirtySlots.isEmpty && passes < 16 {
      let pending = dirtySlots
      dirtySlots.removeAll(keepingCapacity: true)
      isRendering = true
      syncLeafMeasurer()
      var mutations: [NativeMutation] = []
      var frameUpdates: [(NativeNodeID, Rect)] = []
      var scrollContentSizes: [(NativeNodeID, Size)] = []
      var slotExtentUpdates: [(NativeNodeID, UInt64, Double)] = []
      var stats = NativeRenderStats()
      for item in pending {
        _ = session.rebindVirtualSlot(
          listID: item.listID,
          slotID: item.slotID,
          rootPath: rootPath,
          into: &mutations,
          frameUpdates: &frameUpdates,
          scrollContentSizes: &scrollContentSizes,
          slotExtentUpdates: &slotExtentUpdates,
          engineLayout: layoutEngine,
          stats: &stats
        )
      }
      if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty
        || !slotExtentUpdates.isEmpty
      {
        let commitStart = Date.timeIntervalSinceReferenceDate
        if !mutations.isEmpty {
          backend.apply(mutations)
        }
        if !frameUpdates.isEmpty {
          backend.batchSetFrames(frameUpdates)
        }
        for (scrollID, contentSize) in scrollContentSizes {
          backend.setScrollContentSize(scrollID, size: contentSize)
        }
        for (slotListID, changedSlotID, newExtent) in slotExtentUpdates {
          backend.setVirtualSlotExtent(slotListID, slotID: changedSlotID, extent: newExtent)
        }
        stats.commitMs = (Date.timeIntervalSinceReferenceDate - commitStart) * 1000
        stats.mutationsCount = mutations.count
        stats.frameUpdatesCount = frameUpdates.count
      }
      lastStats = stats
      perfMonitor?.record(nativeStats: stats)
      isRendering = false
      passes += 1
      if needsRender {
        renderNow()
        return
      }
    }
  }

  private func renderNow() {
    guard isAttached, !isRendering else { return }
    var passes = 0
    repeat {
      needsRender = false
      dirtySlots.removeAll(keepingCapacity: true)
      isRendering = true

      var stats = NativeRenderStats()
      var mutations: [NativeMutation] = []
      var frameUpdates: [(NativeNodeID, Rect)] = []
      var scrollContentSizes: [(NativeNodeID, Size)] = []
      var slotExtentUpdates: [(NativeNodeID, UInt64, Double)] = []

      let savedEnv = EnvironmentValues.current
      var env = backend.environment
      env.usesNativeVirtualization = true
      env.usesNativeScroll = true
      EnvironmentValues.current = env

      layoutRenderPass += 1
      let savedAnimationRenderPass = AnimationContext.renderPass
      AnimationContext.renderPass = layoutRenderPass
      defer { AnimationContext.renderPass = savedAnimationRenderPass }

      let evalStart = Date.timeIntervalSinceReferenceDate
      StateRegistry.shared.begin(root: rootPath)
      LifecycleRegistry.shared.begin(root: rootPath)
      let savedActiveRoot = LifecycleRegistry.shared.activeRoot
      LifecycleRegistry.shared.activeRoot = ObjectIdentifier(rootPath)
      var raw = evaluations.evaluateRoot { _render(root, path: rootPath) }
      stats.evaluateMs = (Date.timeIntervalSinceReferenceDate - evalStart) * 1000

      let coalesceStart = Date.timeIntervalSinceReferenceDate
      raw = normalize(raw, previous: previousNormalized)
      previousNormalized = raw

      syncLeafMeasurer()
      let now = clock()
      let transactionAnimation = pendingAnimation
      let explicitTransaction = pendingAnimationExplicit
      let disablesAnimations = pendingDisablesAnimations
      pendingAnimation = nil
      pendingAnimationExplicit = false
      pendingDisablesAnimations = false
      if let animation = transactionAnimation {
        raw.props.animation = animation
        raw.props.animationDisabled = false
        raw.props.animationPass = layoutRenderPass
      } else if explicitTransaction {
        raw.props.animation = nil
        raw.props.animationDisabled = true
        raw.props.animationPass = layoutRenderPass
      }

      let resolvePrev = (previousResolvedScheme == env.colorScheme) ? previousLaidOut : nil
      resolveEnvironment(&raw, colorScheme: env.colorScheme, previous: resolvePrev)
      layoutAnimations.beginPass()
      layoutAnimations.apply(
        to: &raw,
        previous: previousLaidOut,
        inheritedAnimation: nil,
        renderPass: layoutRenderPass,
        now: now,
        transactionDisabled: disablesAnimations
      )
      let targetViewport: Size
      if let vp = viewportSize {
        targetViewport = vp
      } else {
        let natural = layoutEngine.measure(raw, .unspecified)
        targetViewport = Size(
          width: max(800, natural.width),
          height: max(600, natural.height)
        )
      }
      _ = layoutEngine.layout(
        root: &raw,
        in: targetViewport,
        safeAreaInsets: env.safeAreaInsets,
        animator: layoutAnimations,
        evaluations: evaluations,
        previous: previousLaidOut,
        renderPass: layoutRenderPass,
        now: now
      )
      assignKeys(&raw)
      var noCommands: [RenderCommand]? = nil
      let isInitialMount = (previousLaidOut == nil)
      if let prev = previousLaidOut {
        reconcile(
          old: prev,
          new: &raw,
          parent: nil,
          index: 0,
          commands: &noCommands,
          allocator: &elementIDAllocator
        )
      } else {
        mountSubtree(
          &raw,
          parent: nil,
          index: 0,
          commands: &noCommands,
          allocator: &elementIDAllocator
        )
      }
      if isInitialMount {
        layoutAnimations.seed(raw)
      } else {
        layoutAnimations.finishPass(mounted: raw)
        layoutAnimations.seed(raw)
      }
      previousLaidOut = raw
      previousResolvedScheme = env.colorScheme
      if markHasPreferences(&raw) {
        _ = resolvePreferences(raw)
      }
      let rootScheme = raw.subtreeColorSchemeOverride ?? env.colorScheme
      let coalescedResult = NativeNodeCoalescer.coalesceEngineLayoutRoot(
        raw,
        viewportSize: targetViewport,
        colorScheme: rootScheme,
        usesNativeMenuPicker: env.usesNativeMenuPicker,
        cache: coalesceCache
      )
      LifecycleRegistry.shared.activeRoot = savedActiveRoot
      StateRegistry.shared.withCommittedLiveSet(root: rootPath) {
        LifecycleRegistry.shared.commit(root: rootPath)
      }
      StateRegistry.shared.end(root: rootPath)
      let coalesced = coalescedResult.root
      stats.coalesceMs = (Date.timeIntervalSinceReferenceDate - coalesceStart) * 1000

      EnvironmentValues.current = savedEnv

      let recStart = Date.timeIntervalSinceReferenceDate
      session.commitRoot(
        coalesced,
        overlays: coalescedResult.overlays,
        into: &mutations,
        frameUpdates: &frameUpdates,
        scrollContentSizes: &scrollContentSizes,
        slotExtentUpdates: &slotExtentUpdates,
        engineLayout: layoutEngine,
        stats: &stats
      )
      pointerArbiter.pruneHover(in: session)
      stats.reconcileMs = (Date.timeIntervalSinceReferenceDate - recStart) * 1000

      let scheme = coalesced.subtreeColorSchemeOverride
      if scheme != appliedColorScheme {
        appliedColorScheme = scheme
        backend.setColorScheme(scheme)
      }

      if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty
        || !slotExtentUpdates.isEmpty
      {
        let commitStart = Date.timeIntervalSinceReferenceDate
        if !mutations.isEmpty {
          backend.apply(mutations)
        }
        if !frameUpdates.isEmpty {
          backend.batchSetFrames(frameUpdates)
        }
        for (scrollID, contentSize) in scrollContentSizes {
          backend.setScrollContentSize(scrollID, size: contentSize)
        }
        for (slotListID, changedSlotID, newExtent) in slotExtentUpdates {
          backend.setVirtualSlotExtent(slotListID, slotID: changedSlotID, extent: newExtent)
        }
        stats.commitMs = (Date.timeIntervalSinceReferenceDate - commitStart) * 1000
        stats.mutationsCount = mutations.count
        stats.frameUpdatesCount = frameUpdates.count
      }
      for (hostedID, adapter) in session.drainHostedSyncs() {
        backend.syncHostedView(id: hostedID, adapter: adapter)
      }
      for geo in session.collectChangedScrollGeometries() {
        dispatchScrollGeometry(
          geo.id,
          offset: geo.offset,
          contentSize: geo.contentSize,
          containerSize: geo.containerSize
        )
      }

      lastStats = stats
      perfMonitor?.record(nativeStats: stats)
      if Self.traceEnabled {
        var mutSummary = ""
        if !mutations.isEmpty && mutations.count <= 60 {
          let parts = mutations.prefix(12).map { m -> String in
            switch m {
            case .create(let id, let kind, let p):
              return "+(\(id.rawValue):\(kind),op=\(String(format: "%.2f", p.opacity)),clip=\(p.clipped ? 1 : 0),t='\(p.text.prefix(14))')"
            case .insert(let id, let parent, let idx):
              return "ins(\(id.rawValue)->\(parent?.rawValue ?? 0)@\(idx))"
            case .move(let id, let parent, let idx):
              return "mv(\(id.rawValue)->\(parent?.rawValue ?? 0)@\(idx))"
            case .remove(let id):
              return "-(\(id.rawValue))"
            case .updateProps(let id, let ch, let p):
              let bg = p.background.map { String(format: "%.2f,%.2f,%.2f,%.2f", $0.red, $0.green, $0.blue, $0.opacity) } ?? "nil"
              let fg = p.foreground.map { String(format: "%.2f,%.2f,%.2f,%.2f", $0.red, $0.green, $0.blue, $0.opacity) } ?? "nil"
              return "~(\(id.rawValue):f=\(ch.rawValue),op=\(String(format: "%.2f", p.opacity)),bg=\(bg),fg=\(fg),w=\(p.font?.weight.value ?? 0))"
            case .setRoot(let id):
              return "root(\(id.rawValue))"
            case .scrollToItem(let id, let idx):
              return "scroll(\(id.rawValue)@\(idx))"
            }
          }
          mutSummary = " [\(parts.joined(separator: "; "))]"
        }
        Self.trace("renderNow pass=\(passes) muts=\(mutations.count) frames=\(frameUpdates.count) activeAnim=\(layoutAnimations.hasActiveMotions) needsRender=\(needsRender) dirtySlots=\(dirtySlots.count)\(mutSummary)")
      }
      isRendering = false
      passes += 1
    } while needsRender && passes < 8

    if !dirtySlots.isEmpty {
      flushDirtySlots()
    }

    if layoutAnimations.hasActiveMotions {
      scheduleAnimationLoopIfNeeded()
    }

    onDidFinishRenderPasses?()
  }
}
