#if os(Windows)
  #if canImport(ucrt)
    import ucrt
  #endif
#elseif os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#endif

/// Zero-overhead, env-gated (`CROSSSWIFTUI_PERF_TRACE=<csv-path>`) buffered CSV
/// tracer for Layer 3 render and pointer-dispatch phase timings.
final class NativePerfCSVTracer: @unchecked Sendable {
  static let header =
    "timestamp_ms,trigger,eval_us,layout_us,coalesce_us,diff_us,apply_us,total_us,muts,frames,nodes,active_anim\n"

  static let shared: NativePerfCSVTracer? = {
    guard let rawPath = ProcessInfo.processInfo.environment["CROSSSWIFTUI_PERF_TRACE"],
      !rawPath.isEmpty
    else {
      return nil
    }
    let tracer = NativePerfCSVTracer(path: rawPath)
    atexit {
      NativePerfCSVTracer.shared?.flush()
    }
    return tracer
  }()

  private let lock = NSLock()
  private let path: String
  private var handle: FileHandle?
  private var buffer = ""
  private var bufferedRows = 0
  private var lastFlushTime: TimeInterval = Date.timeIntervalSinceReferenceDate
  private static let flushRowThreshold = 200
  private static let flushIntervalSeconds: TimeInterval = 0.5

  init(path: String) {
    self.path = path
    buffer.reserveCapacity(16_384)
    openFileIfNeededLocked()
  }

  deinit {
    flush()
    lock.lock()
    try? handle?.close()
    handle = nil
    lock.unlock()
  }

  private func openFileIfNeededLocked() {
    if handle != nil { return }
    let url = URL(fileURLWithPath: path)
    let parent = url.deletingLastPathComponent()
    if !parent.path.isEmpty {
      try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    }
    if !FileManager.default.fileExists(atPath: path) {
      _ = FileManager.default.createFile(atPath: path, contents: nil, attributes: nil)
    }
    guard let fh = FileHandle(forWritingAtPath: path) else { return }
    let fileEnd = fh.seekToEndOfFile()
    if fileEnd == 0, let headerData = Self.header.data(using: .utf8) {
      fh.write(headerData)
    }
    handle = fh
  }

  func record(
    trigger: String,
    evalUs: Int64,
    layoutUs: Int64,
    coalesceUs: Int64,
    diffUs: Int64,
    applyUs: Int64,
    totalUs: Int64,
    muts: Int,
    frames: Int,
    nodes: Int,
    activeAnim: Bool,
    flushImmediately: Bool = false
  ) {
    let now = Date.timeIntervalSinceReferenceDate
    let timestampMs = Int64((now + 978_307_200.0) * 1000.0)
    let row =
      "\(timestampMs),\(trigger),\(max(0, evalUs)),\(max(0, layoutUs)),\(max(0, coalesceUs)),\(max(0, diffUs)),\(max(0, applyUs)),\(max(0, totalUs)),\(muts),\(frames),\(nodes),\(activeAnim ? 1 : 0)\n"
    lock.lock()
    buffer.append(row)
    bufferedRows += 1
    if flushImmediately || bufferedRows >= Self.flushRowThreshold
      || (now - lastFlushTime) >= Self.flushIntervalSeconds
    {
      flushLocked(now: now)
    }
    lock.unlock()
  }

  func flush() {
    lock.lock()
    flushLocked(now: Date.timeIntervalSinceReferenceDate)
    lock.unlock()
  }

  private func flushLocked(now: TimeInterval) {
    guard !buffer.isEmpty else { return }
    openFileIfNeededLocked()
    if let fh = handle, let data = buffer.data(using: .utf8) {
      fh.write(data)
    }
    buffer.removeAll(keepingCapacity: true)
    bufferedRows = 0
    lastFlushTime = now
  }
}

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
  private var isBeforeSessionCommit = false
  public var isRenderingNow: Bool { isRendering }
  private var needsRender = false
  private var hasPendingScrollTargets = false
  private var interactiveDepth = 0
  private var hostRenderRequested = false
  private var observableWakeupScheduled = false
  private var dirtySlots: [(listID: NativeNodeID, slotID: UInt64)] = []
  private var appliedColorScheme: ColorScheme?
  private var viewportSize: Size?
  private var activeDragExceeded: Set<NativeNodeID> = []
  private var previousNormalized: Element?
  private var previousResolvedScheme: ColorScheme?
  private var previousLaidOut: Element?
  private var mountedGeometryChildren: [Int: Element] = [:]
  private var elementIDAllocator = NodeIDAllocator()
  private var layoutRenderPass = 0
  private var slotRenderPass = 0
  private var layoutEngine = LayoutEngine()
  private let layoutAnimations = LayoutAnimator()
  private var pendingAnimation: Animation?
  private var pendingAnimationExplicit = false
  private var pendingDisablesAnimations = false
  private var animationLoopActive = false
  private let coalesceCache = NativeNodeCoalescer.CoalesceCache()
  private let dragPreviewPath = ViewPath().appending(id: "__crossswift_drag_preview")
  private var activeDragPreview: ActiveDragPreview?
  private var activeDragPreviewOverlayID: NativeNodeID?
  private var activeDragPreviewSize: Size = .zero

  /// Clock used for animation interpolation and pointer gesture timestamps; override in tests.
  public var clock: () -> TimeInterval = { Date.timeIntervalSinceReferenceDate }

  public private(set) var lastStats = NativeRenderStats()
  /// Optional performance collector; incurs no measurement work when `nil`.
  public var perfMonitor: PerfMonitor?
  internal var perfTracer: NativePerfCSVTracer? = NativePerfCSVTracer.shared
  private var pendingPerfTrigger: String = "mount"
  public var onDidFinishRenderPasses: (() -> Void)?
  /// Unified Layer 3 root-coordinate pointer and gesture arbiter.
  public let pointerArbiter = PointerGestureArbiter()
  /// Stateful tri-state incremental bridge emitter (`noop` / `delta` / `full`).
  public let deltaEncoder = NativeTreeDeltaEncoder()

  public var rootNodeID: NativeNodeID? { session.rootID }
  public var liveNodeCount: Int { session.liveNodeCount }
  /// True while an in-window `.onDrag` / `.onDrop` session is active.
  public var isDragSessionActive: Bool { pointerArbiter.isDragSessionActive }
  /// The mounted overlay node ID of the active drag preview, if any.
  public var activeDragPreviewNodeID: NativeNodeID? { activeDragPreviewOverlayID }
  /// The current root-coordinate frame of the active drag preview overlay, if any.
  public var activeDragPreviewFrame: Rect? {
    activeDragPreviewOverlayID.flatMap { session.node(for: $0)?.frame }
  }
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
    mountedGeometryChildren.removeAll()
    setNeedsRender()
  }

  deinit {
    perfTracer?.flush()
    StateRegistry.shared.removeObserver(rootPath)
  }

  private func notePerfTrigger(_ trigger: String) {
    guard perfTracer != nil else { return }
    if pendingPerfTrigger.isEmpty || pendingPerfTrigger == "state"
      || pendingPerfTrigger == "published" || pendingPerfTrigger == "external"
    {
      pendingPerfTrigger = trigger
    }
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
        self?.notePerfTrigger("published")
        self?.evaluations.invalidateAll()
        self?.scheduleRender()
      },
      stateChange: { [weak self] key in
        guard let self else { return }
        if StateRegistry.shared.isPublishedKey(key), !self.evaluations.hasReaders(for: key) {
          Self.trace("StateRegistry.stateChange skipped unread published prop=\(key.property)")
          return
        }
        Self.trace("StateRegistry.stateChange prop=\(key.property)")
        self.notePerfTrigger(StateRegistry.shared.isPublishedKey(key) ? "published" : "state")
        self.evaluations.invalidate(key)
        self.scheduleRender()
      }
    )

    evaluations.onObservableChange = { [weak self] in
      self?.notePerfTrigger("observable")
      self?.scheduleObservableRender()
    }

    session.onSlotInvalidated = { [weak self] listID, slotID in
      self?.scheduleSlotRebind(listID: listID, slotID: slotID)
    }
    session.onScrollTargetRequested = { [weak self] in
      self?.scheduleScrollTargetFlush()
    }
    session.virtualSlotFrameProvider = { [weak self] listID, slotID in
      self?.backend.virtualSlotFrame(listID, slotID: slotID)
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
    pointerArbiter.onDragPreviewChanged = { [weak self] preview in
      self?.handleDragPreviewChange(preview)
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
    backend.onFocusChanged = { [weak self] id, focused in
      self?.dispatchFocusChanged(id, focused: focused)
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
    backend.onEnvironmentChanged = { [weak self] in
      self?.setNeedsRender()
    }
  }

  public func unmount() {
    guard isAttached else { return }
    isAttached = false
    isBeforeSessionCommit = false
    needsRender = false
    hasPendingScrollTargets = false
    hostRenderRequested = false
    observableWakeupScheduled = false
    dirtySlots.removeAll()
    evaluations.reset()
    evaluations.onObservableChange = nil
    session.onSlotInvalidated = nil
    session.onScrollTargetRequested = nil
    session.virtualSlotFrameProvider = nil
    backend.onTap = nil
    backend.onDoubleTap = nil
    backend.onLinkTap = nil
    backend.onHover = nil
    backend.onSecondaryTap = nil
    backend.onDrag = nil
    backend.onRawPointer = nil
    pointerArbiter.onDragPreviewChanged = nil
    pointerArbiter.reset(scene: session)
    activeDragPreview = nil
    activeDragPreviewOverlayID = nil
    activeDragPreviewSize = .zero
    deltaEncoder.bumpSessionGeneration()
    backend.onNodeSizeChanged = nil
    backend.onNodeFrameChanged = nil
    backend.onTextChanged = nil
    backend.onFocusChanged = nil
    backend.onSubmit = nil
    backend.onPopupDismiss = nil
    backend.onBoolChanged = nil
    backend.onDoubleChanged = nil
    backend.onIntChanged = nil
    backend.onScrollGeometryChanged = nil
    backend.onBindVirtualRow = nil
    backend.onRecycleVirtualRow = nil
    backend.onTeardownVirtualRow = nil
    backend.onEnvironmentChanged = nil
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
    mountedGeometryChildren.removeAll()
    elementIDAllocator = NodeIDAllocator()
    layoutAnimations.reset()
    pendingAnimation = nil
    pendingAnimationExplicit = false
    pendingDisablesAnimations = false
    animationLoopActive = false
    layoutEngine.invalidateMeasurements()
    coalesceCache.removeAll()
    session.reset()
    perfTracer?.flush()
    StateRegistry.shared.removeObserver(rootPath)
  }

  public func mount() {
    if !isAttached { attach() }
    if perfTracer != nil { pendingPerfTrigger = "mount" }
    renderNow()
    StateRegistry.shared.finishHotReloadRestore()
  }

  public func setRoot(_ newRoot: AnyView) {
    root = newRoot
    previousNormalized = nil
    previousResolvedScheme = nil
    previousLaidOut = nil
    mountedGeometryChildren.removeAll()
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
    let previousSizeClasses = viewportSize.map {
      UserInterfaceSizeClass.resolve(
        for: $0,
        drawsDesktopControls: backend.environment.drawsDesktopControls
      )
    }
    let nextSizeClasses = UserInterfaceSizeClass.resolve(
      for: size,
      drawsDesktopControls: backend.environment.drawsDesktopControls
    )
    viewportSize = size
    guard isAttached else { return }
    if previousSizeClasses?.horizontal != nextSizeClasses.horizontal
      || previousSizeClasses?.vertical != nextSizeClasses.vertical
      || previousLaidOut?.hasPresentation == true
    {
      evaluations.invalidateAll()
    }
    notePerfTrigger("resize")
    scheduleRender()
  }

  public func setNeedsRender() {
    guard isAttached else { return }
    notePerfTrigger("external")
    evaluations.invalidateAll()
    scheduleRender()
  }

  public func renderIfNeeded() {
    guard isAttached, !isRendering else { return }
    if needsRender {
      renderNow()
    } else if !dirtySlots.isEmpty {
      flushDirtySlots()
    } else if hasPendingScrollTargets {
      flushPendingScrollTargets()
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
    if interactiveDepth == 0 && isAttached
      && (needsRender || !dirtySlots.isEmpty || hasPendingScrollTargets) && !isRendering
    {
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

  public func dispatchFocusChanged(_ id: NativeNodeID, focused: Bool) {
    var handlers: [(Bool) -> Void] = []
    var current: NativeNodeID? = id
    while let nodeID = current, let node = session.node(for: nodeID) {
      if let action = node.handlers.focusAction {
        handlers.append(action)
      }
      current = node.parentID
    }
    guard !handlers.isEmpty else { return }
    performInteractiveAction {
      for action in handlers {
        action(focused)
      }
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
    notePerfTrigger("key")
    return performInteractiveAction {
      if press.key == .escape, pointerArbiter.cancelDragSession(scene: session) {
        return true
      }
      return session.dispatchKeyPress(press)
    }
  }

  /// Dispatches a raw root-content-relative ``PointerEvent`` through ``pointerArbiter``
  /// over the mounted `NativeTreeSession` (overlays topmost-first, then root tree).
  @discardableResult
  public func dispatchPointer(_ event: PointerEvent) -> Bool {
    guard let tracer = perfTracer else {
      return performInteractiveAction {
        pointerArbiter.handle(event, scene: session)
      }
    }
    let ptrTrigger: String
    switch event.kind {
    case .move: ptrTrigger = "pointer_move"
    case .down: ptrTrigger = "pointer_down"
    case .up: ptrTrigger = "pointer_up"
    case .hover: ptrTrigger = "pointer_hover"
    case .hoverExit: ptrTrigger = "pointer_exit"
    case .secondaryDown: ptrTrigger = "pointer_secondary"
    case .cancel: ptrTrigger = "pointer_cancel"
    }
    notePerfTrigger(ptrTrigger)
    let start = Date.timeIntervalSinceReferenceDate
    let passBefore = layoutRenderPass
    let slotPassBefore = slotRenderPass
    let handled = performInteractiveAction {
      pointerArbiter.handle(event, scene: session)
    }
    if layoutRenderPass == passBefore && slotRenderPass == slotPassBefore {
      let elapsedUs = Int64((Date.timeIntervalSinceReferenceDate - start) * 1_000_000.0)
      tracer.record(
        trigger: "\(ptrTrigger)_noop",
        evalUs: 0,
        layoutUs: 0,
        coalesceUs: 0,
        diffUs: elapsedUs,
        applyUs: 0,
        totalUs: elapsedUs,
        muts: 0,
        frames: 0,
        nodes: session.liveNodeCount,
        activeAnim: layoutAnimations.hasActiveMotions
      )
      if pendingPerfTrigger == ptrTrigger {
        pendingPerfTrigger = ""
      }
    }
    return handled
  }

  /// Evaluates any pending long-press in ``pointerArbiter`` at `timestamp`.
  @discardableResult
  public func checkPointerLongPressTimeout(at timestamp: TimeInterval) -> Bool {
    performInteractiveAction {
      pointerArbiter.checkLongPressTimeout(at: timestamp, scene: session)
    }
  }

  /// Dispatches a magnification / pinch gesture sample over the retained `NativeTreeSession`.
  @discardableResult
  public func dispatchMagnify(
    phase: MagnifyPhase,
    magnification: Double,
    velocity: Double = 0,
    center: Point,
    timestamp: TimeInterval? = nil
  ) -> Bool {
    performInteractiveAction {
      pointerArbiter.handleMagnify(
        phase: phase,
        magnification: magnification,
        velocity: velocity,
        center: center,
        timestamp: timestamp ?? clock(),
        targetID: nil,
        scene: session
      )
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
      notePerfTrigger("anim")
      renderNow()
      let active = layoutAnimations.hasActiveMotions
      if !active { animationLoopActive = false }
      return active
    }
    guard layoutAnimations.hasActiveMotions else {
      animationLoopActive = false
      return false
    }
    if layoutAnimations.hasOnlyColorMotions,
      var mounted = previousLaidOut,
      mounted.hasLayoutAnimation
    {
      let start = perfTracer != nil ? Date.timeIntervalSinceReferenceDate : 0
      var colorChanges: [(id: NodeID, props: NodeProps)] = []
      let changed = layoutAnimations.advanceColors(in: &mounted, at: clock(), changes: &colorChanges)
      var fastMutations: [NativeMutation] = []
      let scheme = previousResolvedScheme ?? backend.environment.colorScheme
      if !changed
        || session.applyColorAnimationChanges(
          colorChanges,
          colorScheme: scheme,
          into: &fastMutations
        )
      {
        previousLaidOut = mounted
        if !colorChanges.isEmpty {
          for change in colorChanges {
            coalesceCache.removeSubtree(elementID: change.id)
          }
        }
        if mounted.hasDynamicLayout {
          refreshMountedGeometryChildren(mounted)
        }
        let applyStart = perfTracer != nil ? Date.timeIntervalSinceReferenceDate : 0
        if !fastMutations.isEmpty {
          backend.apply(fastMutations)
        }
        if let tracer = perfTracer {
          let end = Date.timeIntervalSinceReferenceDate
          tracer.record(
            trigger: "anim_color",
            evalUs: 0,
            layoutUs: Int64((applyStart - start) * 1_000_000.0),
            coalesceUs: 0,
            diffUs: 0,
            applyUs: Int64((end - applyStart) * 1_000_000.0),
            totalUs: Int64((end - start) * 1_000_000.0),
            muts: fastMutations.count,
            frames: 0,
            nodes: session.liveNodeCount,
            activeAnim: layoutAnimations.hasActiveMotions
          )
        }
        let active = layoutAnimations.hasActiveMotions
        if !active { animationLoopActive = false }
        return active
      }
    }
    if perfTracer != nil { pendingPerfTrigger = "anim" }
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
    let traceStart = perfTracer != nil ? Date.timeIntervalSinceReferenceDate : 0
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
    let applyStart = perfTracer != nil ? Date.timeIntervalSinceReferenceDate : 0
    if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty
      || !slotExtentUpdates.isEmpty
    {
      let commitStart = Date.timeIntervalSinceReferenceDate
      do {
        backend.beginCommit()
        defer { backend.endCommit() }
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
      }
      stats.commitMs = (Date.timeIntervalSinceReferenceDate - commitStart) * 1000
      stats.mutationsCount = mutations.count
      stats.frameUpdatesCount = frameUpdates.count
    }
    if let tracer = perfTracer {
      let end = Date.timeIntervalSinceReferenceDate
      tracer.record(
        trigger: "virtual_bind",
        evalUs: Int64(stats.evaluateMs * 1000.0),
        layoutUs: 0,
        coalesceUs: Int64(stats.coalesceMs * 1000.0),
        diffUs: Int64(stats.reconcileMs * 1000.0),
        applyUs: Int64((end - applyStart) * 1_000_000.0),
        totalUs: Int64((end - traceStart) * 1_000_000.0),
        muts: mutations.count,
        frames: frameUpdates.count,
        nodes: session.liveNodeCount,
        activeAnim: layoutAnimations.hasActiveMotions
      )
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
    requestHostRender()
  }

  // State invalidation and animation capture happen on every write. Only the
  // wakeup is shared, and a tap can still flush synchronously before it fires.
  private func requestHostRender() {
    if isRendering || interactiveDepth > 0 || hostRenderRequested { return }
    hostRenderRequested = true
    let scheduled = backend.requestRender { [weak self] in
      guard let self else { return }
      self.hostRenderRequested = false
      self.renderIfNeeded()
    }
    if !scheduled {
      hostRenderRequested = false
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
    if isRendering || interactiveDepth > 0 || observableWakeupScheduled { return }
    observableWakeupScheduled = true
    Task { @MainActor [weak self] in
      guard let self else { return }
      self.observableWakeupScheduled = false
      self.renderIfNeeded()
    }
  }

  private func scheduleScrollTargetFlush() {
    guard isAttached else { return }
    if isBeforeSessionCommit { return }
    hasPendingScrollTargets = true
    requestHostRender()
  }

  private func flushPendingScrollTargets() {
    guard isAttached, !isRendering, hasPendingScrollTargets else { return }
    hasPendingScrollTargets = false
    var mutations: [NativeMutation] = []
    session.drainPendingScrollTargets(into: &mutations)
    guard !mutations.isEmpty else { return }
    do {
      backend.beginCommit()
      defer { backend.endCommit() }
      backend.apply(mutations)
    }
  }

  private func flushDirtySlots() {
    guard isAttached, !isRendering, !dirtySlots.isEmpty else { return }
    var passes = 0
    while !dirtySlots.isEmpty && passes < 16 {
      let traceStart = perfTracer != nil ? Date.timeIntervalSinceReferenceDate : 0
      slotRenderPass += 1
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
      let applyStart = perfTracer != nil ? Date.timeIntervalSinceReferenceDate : 0
      if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty
        || !slotExtentUpdates.isEmpty
      {
        let commitStart = Date.timeIntervalSinceReferenceDate
        do {
          backend.beginCommit()
          defer { backend.endCommit() }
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
        }
        stats.commitMs = (Date.timeIntervalSinceReferenceDate - commitStart) * 1000
        stats.mutationsCount = mutations.count
        stats.frameUpdatesCount = frameUpdates.count
      }
      if let tracer = perfTracer {
        let end = Date.timeIntervalSinceReferenceDate
        tracer.record(
          trigger: "virtual_slot",
          evalUs: Int64(stats.evaluateMs * 1000.0),
          layoutUs: 0,
          coalesceUs: Int64(stats.coalesceMs * 1000.0),
          diffUs: Int64(stats.reconcileMs * 1000.0),
          applyUs: Int64((end - applyStart) * 1_000_000.0),
          totalUs: Int64((end - traceStart) * 1_000_000.0),
          muts: mutations.count,
          frames: frameUpdates.count,
          nodes: session.liveNodeCount,
          activeAnim: layoutAnimations.hasActiveMotions
        )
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
      isBeforeSessionCommit = true

      var stats = NativeRenderStats()
      var mutations: [NativeMutation] = []
      var frameUpdates: [(NativeNodeID, Rect)] = []
      var scrollContentSizes: [(NativeNodeID, Size)] = []
      var slotExtentUpdates: [(NativeNodeID, UInt64, Double)] = []

      let savedEnv = EnvironmentValues.current
      var env = backend.environment
      if let vp = viewportSize {
        env.applyViewportSize(vp)
      }
      env.usesNativeVirtualization = true
      env.usesNativeScroll = true
      EnvironmentValues.current = env

      layoutRenderPass += 1
      let savedAnimationRenderPass = AnimationContext.renderPass
      AnimationContext.renderPass = layoutRenderPass
      defer { AnimationContext.renderPass = savedAnimationRenderPass }

      let evalStart = Date.timeIntervalSinceReferenceDate
      let perfActive = perfTracer != nil
      let passTrigger: String = {
        guard perfActive else { return "" }
        let t = pendingPerfTrigger.isEmpty ? "render" : pendingPerfTrigger
        pendingPerfTrigger = ""
        return passes == 0 ? t : "\(t)_p\(passes)"
      }()
      StateRegistry.shared.begin(root: rootPath)
      LifecycleRegistry.shared.begin(root: rootPath)
      let savedActiveRoot = LifecycleRegistry.shared.activeRoot
      LifecycleRegistry.shared.activeRoot = ObjectIdentifier(rootPath)
      evaluations.beginJoins()
      defer { evaluations.finishJoins() }
      var raw = evaluations.evaluateRoot { _render(root, path: rootPath) }
      stats.evaluateMs = (Date.timeIntervalSinceReferenceDate - evalStart) * 1000

      let coalesceStart = Date.timeIntervalSinceReferenceDate
      raw = normalize(raw, previous: previousNormalized)
      let previousInput = previousNormalized
      previousNormalized = raw
      let layoutStart = perfActive ? Date.timeIntervalSinceReferenceDate : 0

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
      let geometryPrev = (previousResolvedScheme == env.colorScheme) ? mountedGeometryChildren : [:]
      resolveEnvironment(&raw, colorScheme: env.colorScheme, previous: resolvePrev, previousInput: previousInput)
      let schemeChanged = previousResolvedScheme != env.colorScheme
      layoutAnimations.beginPass()
      layoutAnimations.apply(
        to: &raw,
        previous: previousLaidOut,
        inheritedAnimation: nil,
        renderPass: layoutRenderPass,
        now: now,
        transactionDisabled: disablesAnimations,
        colorScheme: schemeChanged ? env.colorScheme : nil
      )
      let measureStart = Date.timeIntervalSinceReferenceDate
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
        mountedGeometryChildren: geometryPrev,
        previous: previousLaidOut,
        renderPass: layoutRenderPass,
        now: now
      )
      stats.layoutMs = (Date.timeIntervalSinceReferenceDate - measureStart) * 1000
      assignKeys(&raw)
      var noCommands: [RenderCommand]? = nil
      elementIDAllocator.structureChanged = false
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
        layoutAnimations.finishPass(mounted: raw, structureChanged: elementIDAllocator.structureChanged)
      }
      previousLaidOut = raw
      refreshMountedGeometryChildren(raw)
      previousResolvedScheme = env.colorScheme
      if raw.hasPreferences {
        _ = resolvePreferences(raw)
      }
      let coalesceOnlyStart = perfActive ? Date.timeIntervalSinceReferenceDate : 0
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
      var overlays = coalescedResult.overlays
      let previewOverlayKey: AnyHashable?
      if let preview = activeDragPreview {
        let built = buildDragPreviewOverlay(
          preview,
          viewportSize: targetViewport,
          usesNativeMenuPicker: env.usesNativeMenuPicker
        )
        activeDragPreviewSize = built.size
        previewOverlayKey = built.key
        overlays.append(built.node)
      } else {
        activeDragPreviewSize = .zero
        previewOverlayKey = nil
      }
      stats.coalesceMs = (Date.timeIntervalSinceReferenceDate - coalesceStart) * 1000

      EnvironmentValues.current = savedEnv

      let recStart = Date.timeIntervalSinceReferenceDate
      hasPendingScrollTargets = false
      session.commitRoot(
        coalesced,
        overlays: overlays,
        into: &mutations,
        frameUpdates: &frameUpdates,
        scrollContentSizes: &scrollContentSizes,
        slotExtentUpdates: &slotExtentUpdates,
        engineLayout: layoutEngine,
        stats: &stats
      )
      if let previewOverlayKey {
        activeDragPreviewOverlayID = session.overlayNodeID(forExplicitKey: previewOverlayKey)
      } else {
        activeDragPreviewOverlayID = nil
      }
      isBeforeSessionCommit = false
      let needsHoverPrune: Bool = {
        if !frameUpdates.isEmpty { return true }
        for mutation in mutations {
          switch mutation {
          case .create, .insert, .move, .remove, .setRoot, .scrollToItem:
            return true
          case .updateProps(_, let changed, _):
            if !changed.isDisjoint(with: [.visibility, .enabled, .interaction, .layout, .popup]) {
              return true
            }
          }
        }
        return false
      }()
      if needsHoverPrune {
        pointerArbiter.pruneHover(in: session)
      }
      stats.reconcileMs = (Date.timeIntervalSinceReferenceDate - recStart) * 1000

      let scheme = coalesced.subtreeColorSchemeOverride
      if scheme != appliedColorScheme {
        appliedColorScheme = scheme
        backend.setColorScheme(scheme)
      }

      let applyStart = perfActive ? Date.timeIntervalSinceReferenceDate : 0
      if !mutations.isEmpty || !frameUpdates.isEmpty || !scrollContentSizes.isEmpty
        || !slotExtentUpdates.isEmpty
      {
        let commitStart = Date.timeIntervalSinceReferenceDate
        do {
          backend.beginCommit()
          defer { backend.endCommit() }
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

      if let tracer = perfTracer {
        let passEnd = Date.timeIntervalSinceReferenceDate
        tracer.record(
          trigger: passTrigger,
          evalUs: Int64((layoutStart - evalStart) * 1_000_000.0),
          layoutUs: Int64((coalesceOnlyStart - layoutStart) * 1_000_000.0),
          coalesceUs: Int64((recStart - coalesceOnlyStart) * 1_000_000.0),
          diffUs: Int64((applyStart - recStart) * 1_000_000.0),
          applyUs: Int64((passEnd - applyStart) * 1_000_000.0),
          totalUs: Int64((passEnd - evalStart) * 1_000_000.0),
          muts: mutations.count,
          frames: frameUpdates.count,
          nodes: session.liveNodeCount,
          activeAnim: layoutAnimations.hasActiveMotions,
          flushImmediately: passTrigger == "mount"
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

    if hasPendingScrollTargets {
      flushPendingScrollTargets()
    }

    if layoutAnimations.hasActiveMotions {
      scheduleAnimationLoopIfNeeded()
    }

    onDidFinishRenderPasses?()
  }

  private func refreshMountedGeometryChildren(_ root: Element) {
    mountedGeometryChildren.removeAll(keepingCapacity: true)
    func visit(_ node: Element) {
      if node.kind == .geometry, node.evaluationID != 0, let child = node.children.first {
        mountedGeometryChildren[node.evaluationID] = child
      }
      guard node.hasDynamicLayout else { return }
      for child in node.children { visit(child) }
    }
    visit(root)
  }

  private func dragPreviewFrame(for preview: ActiveDragPreview, size: Size) -> Rect {
    let grabX = min(max(0.0, preview.grabOffset.x), size.width)
    let grabY = min(max(0.0, preview.grabOffset.y), size.height)
    return Rect(
      x: preview.location.x - grabX,
      y: preview.location.y - grabY,
      width: size.width,
      height: size.height
    )
  }

  private func handleDragPreviewChange(_ preview: ActiveDragPreview?) {
    if let preview {
      let sameSession = activeDragPreview?.id == preview.id
      activeDragPreview = preview
      if sameSession,
        !needsRender,
        let overlayID = activeDragPreviewOverlayID,
        (activeDragPreviewSize.width > 0 || activeDragPreviewSize.height > 0)
      {
        let nextFrame = dragPreviewFrame(for: preview, size: activeDragPreviewSize)
        if session.updateOverlayFrame(overlayID, frame: nextFrame) {
          backend.batchSetFrames([(overlayID, nextFrame)])
        }
        return
      }
      notePerfTrigger("drag_preview")
      needsRender = true
      requestHostRender()
    } else {
      let hadPreview = activeDragPreview != nil || activeDragPreviewOverlayID != nil
      activeDragPreview = nil
      activeDragPreviewOverlayID = nil
      activeDragPreviewSize = .zero
      if hadPreview {
        notePerfTrigger("drag_preview_end")
        needsRender = true
        requestHostRender()
      }
    }
  }

  private func buildDragPreviewOverlay(
    _ preview: ActiveDragPreview,
    viewportSize: Size,
    usesNativeMenuPicker: Bool
  ) -> (key: AnyHashable, size: Size, node: CoalescedNativeNode) {
    let savedEnv = EnvironmentValues.current
    var previewEnv = preview.environment
    previewEnv.usesNativeVirtualization = false
    previewEnv.usesNativeScroll = false
    EnvironmentValues.current = previewEnv
    defer { EnvironmentValues.current = savedEnv }

    var el = _render(preview.view, path: dragPreviewPath.appending(id: preview.id))
    el = normalize(el, previous: nil)
    let scheme = el.props.colorSchemeOverride ?? previewEnv.colorScheme
    resolveEnvironment(&el, colorScheme: scheme, previous: nil)
    let measured = layoutEngine.measure(el, .unspecified)
    let size = Size(
      width: max(1.0, min(viewportSize.width, measured.width)),
      height: max(1.0, min(viewportSize.height, measured.height))
    )
    _ = layoutEngine.layout(
      root: &el,
      in: size,
      animator: nil,
      evaluations: nil,
      previous: nil,
      renderPass: layoutRenderPass,
      now: clock()
    )
    assignKeys(&el)
    var coalesced = NativeNodeCoalescer.coalesceEngineLayoutRoot(
      el,
      viewportSize: size,
      colorScheme: scheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      cache: nil
    )
    func disableHitTestingRecursively(_ node: inout CoalescedNativeNode) {
      node.props.hitTesting = false
      for i in node.children.indices {
        disableHitTestingRecursively(&node.children[i])
      }
    }
    disableHitTestingRecursively(&coalesced.root)
    let key = AnyHashable("__crossswift_drag_preview_\(preview.id)")
    let frame = dragPreviewFrame(for: preview, size: size)
    var wrapperProps = NativeNodeProps()
    wrapperProps.hitTesting = false
    wrapperProps.popupStyle = 0
    wrapperProps.opacity = 0.92
    let wrapper = CoalescedNativeNode(
      kind: .container,
      key: .explicit(key),
      explicitID: key,
      props: wrapperProps,
      children: [coalesced.root],
      handlers: NativeNodeHandlers(),
      virtualListSource: nil,
      frame: frame
    )
    return (key, size, wrapper)
  }
}
