import Foundation

/// High-performance pure-native SwiftUI driver backed by `NativeTreeSession`.
///
/// Designed for GPU-composited native widget toolkits (WinUI 3 on Windows,
/// GTK 4 on Linux):
/// - Native containers own layout and compositor-thread scrolling.
/// - `LazyVStack` / `LazyHStack` / `LazyVGrid` / `LazyHGrid` / `List` use
///   pull-based native recycling (`ItemsRepeater` / `GtkListView`), evaluating
///   only single visible rows on demand.
/// - Modifier chains are folded into shallow retained nodes and patched via
///   field-level `NativePropFields` deltas.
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
  private var measuredGeometrySizes: [AnyHashable: Size] = [:]
  private var measuredGeometryFrames: [AnyHashable: CGRect] = [:]
  private var activeDragExceeded: Set<NativeNodeID> = []
  private var previousNormalized: Element?
  private var previousResolved: Element?
  private var previousResolvedScheme: ColorScheme?
  private var previousLaidOut: Element?
  private var layoutRenderPass = 0
  private var layoutEngine = LayoutEngine()
  private let coalesceCache = NativeNodeCoalescer.CoalesceCache()

  /// When true, ``LayoutEngine`` (using `backend.leafMeasurer`) acts as the sole
  /// layout authority, emitting parent-local `batchSetFrames` deltas and explicit
  /// `setScrollContentSize` updates without relying on native flow containers.
  public var usesEngineLayout: Bool = false {
    didSet {
      if oldValue != usesEngineLayout {
        coalesceCache.removeAll()
        previousLaidOut = nil
        layoutEngine.invalidateMeasurements()
      }
    }
  }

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
  public func firstNodeID(of kind: NativeNodeKind) -> NativeNodeID? {
    session.firstNodeID(of: kind)
  }
  /// Returns the latest parent-local frame committed for `id` when engine layout is active.
  public func frame(for id: NativeNodeID) -> Rect? {
    session.node(for: id)?.frame
  }

  public init(
    backend: any NativeNodeBackend,
    root: AnyView,
    usesEngineLayout: Bool = false
  ) {
    self.backend = backend
    self.root = root
    self.usesEngineLayout = usesEngineLayout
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

  private func attach() {
    guard !isAttached else { return }
    isAttached = true

    StateRegistry.shared.observe(
      rootPath,
      change: { [weak self] in
        self?.evaluations.invalidateAll()
        self?.scheduleRender()
      },
      stateChange: { [weak self] key in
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
    measuredGeometrySizes.removeAll()
    measuredGeometryFrames.removeAll()
    activeDragExceeded.removeAll()
    previousNormalized = nil
    previousResolved = nil
    previousResolvedScheme = nil
    previousLaidOut = nil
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
    previousResolved = nil
    previousResolvedScheme = nil
    previousLaidOut = nil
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
    if interactiveDepth == 0 && isAttached && needsRender && !isRendering {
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
    guard size.width > 1, size.height > 1,
      let node = session.node(for: id),
      let geoKey = node.geometryKey
    else { return }
    if let prev = measuredGeometrySizes[geoKey],
      abs(prev.width - size.width) <= 1.0 && abs(prev.height - size.height) <= 1.0
    {
      return
    }
    measuredGeometrySizes[geoKey] = size
    if let existing = measuredGeometryFrames[geoKey] {
      measuredGeometryFrames[geoKey] = CGRect(
        x: existing.minX, y: existing.minY, width: size.width, height: size.height)
    } else {
      measuredGeometryFrames[geoKey] = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    }
    scheduleRender()
  }

  public func dispatchNodeFrameChanged(_ id: NativeNodeID, frame: CGRect) {
    guard frame.width > 1, frame.height > 1,
      let node = session.node(for: id),
      let geoKey = node.geometryKey
    else { return }
    if let prev = measuredGeometryFrames[geoKey],
      abs(prev.minX - frame.minX) <= 1.0 && abs(prev.minY - frame.minY) <= 1.0
        && abs(prev.width - frame.width) <= 1.0 && abs(prev.height - frame.height) <= 1.0
    {
      return
    }
    measuredGeometryFrames[geoKey] = frame
    measuredGeometrySizes[geoKey] = Size(width: Double(frame.width), height: Double(frame.height))
    scheduleRender()
  }

  public func dispatchTextChanged(_ id: NativeNodeID, text: String) {
    guard let node = session.node(for: id), node.props.enabled else { return }
    performInteractiveAction {
      node.handlers.textAction?(text)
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
  /// over the mounted `NativeTreeSession` (overlays topmost-first, then root tree)
  /// when `usesEngineLayout == true`.
  @discardableResult
  public func dispatchPointer(_ event: PointerEvent) -> Bool {
    guard usesEngineLayout else { return false }
    return performInteractiveAction {
      pointerArbiter.handle(event, scene: session)
    }
  }

  /// Evaluates any pending long-press in ``pointerArbiter`` at `timestamp` when
  /// `usesEngineLayout == true`.
  @discardableResult
  public func checkPointerLongPressTimeout(at timestamp: TimeInterval) -> Bool {
    guard usesEngineLayout else { return false }
    return performInteractiveAction {
      pointerArbiter.checkLongPressTimeout(at: timestamp, scene: session)
    }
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
    if usesEngineLayout {
      syncLeafMeasurer()
    }
    var mutations: [NativeMutation] = []
    var frameUpdates: [(NativeNodeID, Rect)] = []
    var scrollContentSizes: [(NativeNodeID, Size)] = []
    var stats = NativeRenderStats()
    let boundID = session.bindVirtualRow(
      listID: listID,
      slotID: slotID,
      rowIndex: rowIndex,
      rootPath: rootPath,
      into: &mutations,
      frameUpdates: &frameUpdates,
      scrollContentSizes: &scrollContentSizes,
      engineLayout: usesEngineLayout ? layoutEngine : nil,
      stats: &stats
    )
    if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty {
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

  private func scheduleRender() {
    guard isAttached else { return }
    needsRender = true
    if isRendering || interactiveDepth > 0 { return }
    if !backend.requestRender({ [weak self] in
      self?.renderIfNeeded()
    }) {
      renderIfNeeded()
    }
  }

  private func scheduleObservableRender() {
    guard isAttached else { return }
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
      if usesEngineLayout {
        syncLeafMeasurer()
      }
      var mutations: [NativeMutation] = []
      var frameUpdates: [(NativeNodeID, Rect)] = []
      var scrollContentSizes: [(NativeNodeID, Size)] = []
      var stats = NativeRenderStats()
      for item in pending {
        _ = session.rebindVirtualSlot(
          listID: item.listID,
          slotID: item.slotID,
          rootPath: rootPath,
          into: &mutations,
          frameUpdates: &frameUpdates,
          scrollContentSizes: &scrollContentSizes,
          engineLayout: usesEngineLayout ? layoutEngine : nil,
          stats: &stats
        )
      }
      if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty {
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

      let savedEnv = EnvironmentValues.current
      var env = backend.environment
      env.usesNativeVirtualization = true
      env.usesNativeScroll = true
      EnvironmentValues.current = env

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

      let coalescedResult: NativeNodeCoalescer.CoalesceResult
      if usesEngineLayout {
        syncLeafMeasurer()
        let resolvePrev = (previousResolvedScheme == env.colorScheme) ? previousLaidOut : nil
        resolveEnvironment(&raw, colorScheme: env.colorScheme, previous: resolvePrev)
        let targetViewport: Size
        if let vp = viewportSize {
          targetViewport = vp
        } else {
          let natural = layoutEngine.measure(raw, .unspecified)
          targetViewport = Size(
            width: natural.width > 0 ? natural.width : 800,
            height: natural.height > 0 ? natural.height : 600
          )
        }
        layoutRenderPass += 1
        _ = layoutEngine.layout(
          root: &raw,
          in: targetViewport,
          safeAreaInsets: env.safeAreaInsets,
          animator: nil,
          evaluations: evaluations,
          previous: previousLaidOut,
          renderPass: layoutRenderPass,
          now: Date.timeIntervalSinceReferenceDate
        )
        previousLaidOut = raw
        previousResolved = raw
        previousResolvedScheme = env.colorScheme
        if markHasPreferences(&raw) {
          _ = resolvePreferences(raw)
        }
        let rootScheme = raw.subtreeColorSchemeOverride ?? env.colorScheme
        coalescedResult = NativeNodeCoalescer.coalesceEngineLayoutRoot(
          raw,
          colorScheme: rootScheme,
          usesNativeMenuPicker: env.usesNativeMenuPicker
        )
      } else {
        let resolvePrev = (previousResolvedScheme == env.colorScheme) ? previousResolved : nil
        resolveEnvironment(&raw, colorScheme: env.colorScheme, previous: resolvePrev)
        previousResolved = raw
        previousResolvedScheme = env.colorScheme
        if markHasPreferences(&raw) {
          _ = resolvePreferences(raw)
        }
        let proposed = viewportSize.map {
          NativeNodeCoalescer.OptionalSize(width: $0.width, height: $0.height)
        }
        let rootScheme = raw.subtreeColorSchemeOverride ?? env.colorScheme
        coalescedResult = NativeNodeCoalescer.coalesceRoot(
          raw,
          proposedSize: proposed,
          colorScheme: rootScheme,
          measuredGeometrySizes: measuredGeometrySizes,
          measuredGeometryFrames: measuredGeometryFrames,
          cache: coalesceCache,
          usesNativeMenuPicker: env.usesNativeMenuPicker
        )
      }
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
        engineLayout: usesEngineLayout ? layoutEngine : nil,
        stats: &stats
      )
      stats.reconcileMs = (Date.timeIntervalSinceReferenceDate - recStart) * 1000

      let scheme = coalesced.subtreeColorSchemeOverride
      if scheme != appliedColorScheme {
        appliedColorScheme = scheme
        backend.setColorScheme(scheme)
      }

      if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty {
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
        stats.commitMs = (Date.timeIntervalSinceReferenceDate - commitStart) * 1000
        stats.mutationsCount = mutations.count
        stats.frameUpdatesCount = frameUpdates.count
      }
      for (hostedID, adapter) in session.drainHostedSyncs() {
        backend.syncHostedView(id: hostedID, adapter: adapter)
      }

      lastStats = stats
      perfMonitor?.record(nativeStats: stats)
      isRendering = false
      passes += 1
    } while needsRender && passes < 8

    if !dirtySlots.isEmpty {
      flushDirtySlots()
    }

    onDidFinishRenderPasses?()
  }
}
