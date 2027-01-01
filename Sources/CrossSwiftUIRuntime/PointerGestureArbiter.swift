
/// Platform-neutral raw pointer event kind consumed by ``PointerGestureArbiter``
/// in the Layer 3 control plane.
public enum PointerEventKind: Equatable, Hashable, Sendable {
  case down
  case move
  case up
  case cancel
  case hover
  case hoverExit
  case secondaryDown
}

/// A raw pointer event reported by a Layer 2 host in root-content-relative
/// logical coordinates (origin at top-left of the root content view, `x` right, `y` down).
public struct PointerEvent: Equatable, Sendable {
  public var kind: PointerEventKind
  public var location: Point
  public var timestamp: TimeInterval
  public var modifiers: EventModifiers
  public var pointerID: Int

  public init(
    kind: PointerEventKind,
    location: Point,
    timestamp: TimeInterval = 0,
    modifiers: EventModifiers = [],
    pointerID: Int = 0
  ) {
    self.kind = kind
    self.location = location
    self.timestamp = timestamp
    self.modifiers = modifiers
    self.pointerID = pointerID
  }
}

/// Where a drag gesture's `location` and `startLocation` are measured from.
/// `.local` subtracts the target node's origin, `.global` uses root points,
/// and `.named` subtracts the origin registered for that coordinate space.
struct DragCoordinateResolution {
  let usesGlobal: Bool
  let namedSpace: AnyHashable?
  let namedOrigins: [AnyHashable: Point]

  static let nodeLocal = DragCoordinateResolution(usesGlobal: false, namedSpace: nil, namedOrigins: [:])

  func origin(fallbackNodeOrigin: Point) -> Point {
    if let namedSpace { return namedOrigins[namedSpace] ?? .zero }
    return usesGlobal ? .zero : fallbackNodeOrigin
  }
}

/// Lightweight target descriptor projected from either an `Element` tree or a
/// retained `NativeTreeSession` so ``PointerGestureArbiter`` runs a single
/// gesture state machine across both engines.
@MainActor
struct PointerTargetNode {
  let id: Int
  let rootFrame: Rect
  let visible: Bool
  let enabled: Bool
  let hitTesting: Bool
  let activatesOnPress: Bool

  let action: (() -> Void)?
  let highPriorityAction: (() -> Void)?
  let simultaneousActions: [() -> Void]
  let tapLocationAction: ((CGPoint) -> Void)?
  let doubleTapAction: (() -> Void)?
  let doubleTapLocationAction: ((CGPoint) -> Void)?
  let dragAction: ((DragGesture.Value, Bool) -> Void)?
  let dragMinimumDistance: Double
  let dragUsesGlobalCoordinates: Bool
  let dragNamedCoordinateSpace: AnyHashable?
  let highPriorityDragAction: ((DragGesture.Value, Bool) -> Void)?
  let highPriorityDragMinimumDistance: Double
  let highPriorityDragUsesGlobalCoordinates: Bool
  let highPriorityDragNamedCoordinateSpace: AnyHashable?
  let simultaneousDragActions: [(DragGesture.Value, Bool) -> Void]
  let simultaneousDragUsesGlobalCoordinates: [Bool]
  let simultaneousDragNamedCoordinateSpaces: [AnyHashable?]
  /// Named coordinate-space origins captured from `Element.layoutContext`.
  let namedOrigins: [AnyHashable: Point]
  let magnifyAction: Element.MagnifyConfig?
  let highPriorityMagnifyAction: Element.MagnifyConfig?
  let simultaneousMagnifyActions: [Element.MagnifyConfig]
  let longPressAction: Element.LongPressConfig?
  let secondaryAction: ((CGPoint) -> Void)?
  let hoverAction: ((Bool) -> Void)?
  let continuousHoverAction: ((HoverPhase) -> Void)?
  let continuousHoverGlobal: Bool
  let pressedAction: ((Bool) -> Void)?
  let dragSource: Element.DragSourceConfig?
  let dropTargets: [Element.DropTargetConfig]
  let dragSessionUpdatedAction: ((DragSession) -> Void)?
  let dropSessionUpdatedAction: ((DropSession) -> Void)?
  let textRuns: [NativeTextRun]
  let linkActions: [Int: () -> Void]

  init(element: Element) {
    self.id = element.id.rawValue
    self.rootFrame = element.frame
    self.visible = element.props.visible
    self.enabled = element.props.enabled
    self.hitTesting = element.props.hitTesting
    self.activatesOnPress = element.props.activatesOnPress
    self.action = element.action
    self.highPriorityAction = element.highPriorityAction
    self.simultaneousActions = element.simultaneousActions
    self.tapLocationAction = element.tapLocationAction
    self.doubleTapAction = element.doubleTapAction
    self.doubleTapLocationAction = element.doubleTapLocationAction
    self.dragAction = element.dragAction
    self.dragMinimumDistance = element.dragMinimumDistance
    self.dragUsesGlobalCoordinates = element.dragUsesGlobalCoordinates
    self.dragNamedCoordinateSpace = element.dragNamedCoordinateSpace
    self.highPriorityDragAction = element.highPriorityDragAction
    self.highPriorityDragMinimumDistance = element.highPriorityDragMinimumDistance
    self.highPriorityDragUsesGlobalCoordinates = element.highPriorityDragUsesGlobalCoordinates
    self.highPriorityDragNamedCoordinateSpace = element.highPriorityDragNamedCoordinateSpace
    self.simultaneousDragActions = element.simultaneousDragActions
    self.simultaneousDragUsesGlobalCoordinates = element.simultaneousDragUsesGlobalCoordinates
    self.simultaneousDragNamedCoordinateSpaces = element.simultaneousDragNamedCoordinateSpaces
    self.namedOrigins = Dictionary(
      uniqueKeysWithValues: element.layoutContext.map {
        ($0.key, Point(x: $0.value.x, y: $0.value.y))
      }
    )
    self.magnifyAction = element.magnifyAction
    self.highPriorityMagnifyAction = element.highPriorityMagnifyAction
    self.simultaneousMagnifyActions = element.simultaneousMagnifyActions
    self.longPressAction = element.longPressAction
    self.secondaryAction = element.secondaryAction
    self.hoverAction = element.hoverAction
    self.continuousHoverAction = element.continuousHoverAction
    self.continuousHoverGlobal = element.continuousHoverGlobal
    self.pressedAction = element.pressedAction
    self.dragSource = element.dragSource
    self.dropTargets = element.dropTargets
    self.dragSessionUpdatedAction = element.dragSessionUpdatedAction
    self.dropSessionUpdatedAction = element.dropSessionUpdatedAction
    self.textRuns = element.props.textRuns
    self.linkActions = element.linkActions
  }

  #if !os(WASI)
  init(
    id: Int,
    rootFrame: Rect,
    visible: Bool,
    enabled: Bool,
    hitTesting: Bool,
    activatesOnPress: Bool,
    handlers: NativeNodeHandlers,
    textRuns: [NativeTextRun] = []
  ) {
    self.id = id
    self.rootFrame = rootFrame
    self.visible = visible
    self.enabled = enabled
    self.hitTesting = hitTesting
    self.activatesOnPress = activatesOnPress
    self.action = handlers.action
    self.highPriorityAction = handlers.highPriorityAction
    self.simultaneousActions = handlers.simultaneousActions
    self.tapLocationAction = handlers.tapLocationAction
    self.doubleTapAction = handlers.doubleTapAction
    self.doubleTapLocationAction = handlers.doubleTapLocationAction
    self.dragAction = handlers.dragAction
    self.dragMinimumDistance = handlers.dragMinimumDistance
    self.dragUsesGlobalCoordinates = handlers.dragUsesGlobalCoordinates
    self.dragNamedCoordinateSpace = handlers.dragNamedCoordinateSpace
    self.highPriorityDragAction = handlers.highPriorityDragAction
    self.highPriorityDragMinimumDistance = handlers.highPriorityDragMinimumDistance
    self.highPriorityDragUsesGlobalCoordinates = handlers.highPriorityDragUsesGlobalCoordinates
    self.highPriorityDragNamedCoordinateSpace = handlers.highPriorityDragNamedCoordinateSpace
    self.simultaneousDragActions = handlers.simultaneousDragActions
    self.simultaneousDragUsesGlobalCoordinates = handlers.simultaneousDragUsesGlobalCoordinates
    self.simultaneousDragNamedCoordinateSpaces = handlers.simultaneousDragNamedCoordinateSpaces
    self.namedOrigins = handlers.namedOrigins
    self.magnifyAction = handlers.magnifyAction
    self.highPriorityMagnifyAction = handlers.highPriorityMagnifyAction
    self.simultaneousMagnifyActions = handlers.simultaneousMagnifyActions
    self.longPressAction = handlers.longPressAction
    self.secondaryAction = handlers.secondaryAction.map { fn in
      { pt in fn(Point(x: Double(pt.x), y: Double(pt.y))) }
    }
    self.hoverAction = handlers.hoverAction
    self.continuousHoverAction = handlers.continuousHoverAction
    self.continuousHoverGlobal = handlers.continuousHoverGlobal
    self.pressedAction = handlers.pressedAction
    self.dragSource = handlers.dragSource
    self.dropTargets = handlers.dropTargets
    self.dragSessionUpdatedAction = handlers.dragSessionUpdatedAction
    self.dropSessionUpdatedAction = handlers.dropSessionUpdatedAction
    self.textRuns = textRuns
    self.linkActions = handlers.linkActions
  }
  #endif

  func dragResolution(usesGlobal: Bool, namedSpace: AnyHashable?) -> DragCoordinateResolution {
    DragCoordinateResolution(
      usesGlobal: usesGlobal, namedSpace: namedSpace, namedOrigins: namedOrigins)
  }

  func primaryDragResolution(isHighPriority: Bool) -> DragCoordinateResolution {
    if isHighPriority {
      return dragResolution(
        usesGlobal: highPriorityDragUsesGlobalCoordinates,
        namedSpace: highPriorityDragNamedCoordinateSpace)
    }
    return dragResolution(
      usesGlobal: dragUsesGlobalCoordinates, namedSpace: dragNamedCoordinateSpace)
  }

  var simultaneousDrags: [(handler: (DragGesture.Value, Bool) -> Void, resolution: DragCoordinateResolution)] {
    simultaneousDragActions.enumerated().map { index, handler in
      (
        handler,
        dragResolution(
          usesGlobal: simultaneousDragUsesGlobalCoordinates.indices.contains(index)
            && simultaneousDragUsesGlobalCoordinates[index],
          namedSpace: simultaneousDragNamedCoordinateSpaces.indices.contains(index)
            ? simultaneousDragNamedCoordinateSpaces[index] : nil)
      )
    }
  }
}

@MainActor
protocol PointerTargetScene {
  func hitTestTargets(at point: Point, hover: Bool) -> [PointerTargetNode]
  func targetNode(for id: Int) -> PointerTargetNode?
}

@MainActor
private struct ElementPointerScene: PointerTargetScene {
  let root: Element

  func hitTestTargets(at point: Point, hover: Bool) -> [PointerTargetNode] {
    var elements: [Element] = []
    _ = Self.collectHitChain(root, point: point, hover: hover, into: &elements)
    return elements.map(PointerTargetNode.init(element:))
  }

  func targetNode(for id: Int) -> PointerTargetNode? {
    Self.find(NodeID(rawValue: id), in: root).map(PointerTargetNode.init(element:))
  }

  static func find(_ id: NodeID, in node: Element?) -> Element? {
    guard let node else { return nil }
    if node.id == id { return node }
    for child in node.children {
      if let found = find(id, in: child) { return found }
    }
    return nil
  }

  static func collectHitChain(
    _ node: Element,
    point: Point,
    hover: Bool,
    into result: inout [Element]
  ) -> Bool {
    guard node.props.visible, node.props.hitTesting, node.props.enabled else { return false }
    let inside =
      point.x >= node.frame.minX && point.x < node.frame.maxX
      && point.y >= node.frame.minY && point.y < node.frame.maxY
    if !inside && (node.props.clipped || !node.hasOverflow) { return false }

    if !node.children.isEmpty {
      let behind = node.kind == .layer && node.props.layerBehind
      let count = node.children.count
      if count > 1 && node.children.contains(where: { $0.props.zIndex != 0 }) {
        let base = behind ? Array(node.children.reversed()) : node.children
        let sorted = base.enumerated().sorted {
          $0.element.props.zIndex == $1.element.props.zIndex
            ? $0.offset < $1.offset : $0.element.props.zIndex < $1.element.props.zIndex
        }
        for entry in sorted.reversed() {
          if collectHitChain(entry.element, point: point, hover: hover, into: &result) {
            result.append(node)
            return true
          }
        }
      } else if behind {
        for i in 0..<count {
          if collectHitChain(node.children[i], point: point, hover: hover, into: &result) {
            result.append(node)
            return true
          }
        }
      } else {
        for i in stride(from: count - 1, through: 0, by: -1) {
          if collectHitChain(node.children[i], point: point, hover: hover, into: &result) {
            result.append(node)
            return true
          }
        }
      }
    }

    guard inside else { return false }

    let interactive =
      node.action != nil || node.highPriorityAction != nil || !node.simultaneousActions.isEmpty
      || node.tapLocationAction != nil || node.doubleTapAction != nil
      || node.doubleTapLocationAction != nil
      || node.dragAction != nil || node.highPriorityDragAction != nil
      || !node.simultaneousDragActions.isEmpty
      || node.dragSource != nil || !node.dropTargets.isEmpty
      || node.hasMagnifyGesture
      || node.longPressAction != nil || node.scrollAction != nil
      || node.secondaryAction != nil || node.hoverAction != nil
      || node.continuousHoverAction != nil || node.pressedAction != nil
      || node.focusAction != nil || node.props.focusable
    let painted: Bool
    switch node.kind {
    case .text, .image, .gradient, .button, .styledButton, .textField:
      painted = true
    default:
      painted = (node.props.background?.opacity ?? 0) > 0
    }

    if interactive || painted {
      result.append(node)
      return true
    }
    return false
  }
}

/// Unified Layer 3 pointer & gesture arbiter.
///
/// Consumes raw root-content-relative logical ``PointerEvent``s from any platform
/// host and arbitrates hit-testing (including overlay pass-through), tap,
/// double-tap, long-press (duration + max-movement cancel), drag (minimum
/// distance threshold + root-relative translation immune to target widget movement),
/// hover tracking, secondary clicks, and pressed-state transitions for custom-styled
/// tappable nodes.
@MainActor @preconcurrency
public final class PointerGestureArbiter {
  public struct Configuration: Equatable, Sendable {
    /// Maximum elapsed time between two taps to recognize a double-tap.
    public var doubleTapTimeout: TimeInterval
    /// Maximum Euclidean distance in logical points between two taps for double-tap.
    public var doubleTapMaxDistance: Double
    /// Default minimum drag threshold in logical points.
    public var defaultDragMinimumDistance: Double
    /// Minimum pointer travel in logical points to initiate an `.onDrag` session.
    public var dragSessionMinimumDistance: Double

    public init(
      doubleTapTimeout: TimeInterval = 0.35,
      doubleTapMaxDistance: Double = 12.0,
      defaultDragMinimumDistance: Double = 10.0,
      dragSessionMinimumDistance: Double = 4.0
    ) {
      self.doubleTapTimeout = doubleTapTimeout
      self.doubleTapMaxDistance = doubleTapMaxDistance
      self.defaultDragMinimumDistance = defaultDragMinimumDistance
      self.dragSessionMinimumDistance = dragSessionMinimumDistance
    }
  }

  private struct PendingTap {
    let targetID: Int?
    let isHighPriority: Bool
    let simultaneousIDs: [Int]
    let doubleTapTargetID: Int?
    let linkTargetID: Int?
    let activatedOnPress: Bool
  }

  private struct LastTap {
    let nodeID: Int
    let location: Point
    let timestamp: TimeInterval
  }

  private struct PendingLongPress {
    let nodeID: Int
    let startLocation: Point
    let startTime: TimeInterval
    let config: Element.LongPressConfig
    var fired: Bool
  }

  private struct PendingDrag {
    var nodeID: Int
    let isHighPriority: Bool
    let simultaneousIDs: [Int]
    let startRoot: Point
    let initialNodeOrigin: Point
    let minimumDistance: Double
    var active: Bool
    var maxTravel: Double = 0
    var doubleTapTargetID: Int? = nil
    var fallbackAction: ((DragGesture.Value, Bool) -> Void)? = nil
    var fallbackResolution: DragCoordinateResolution = .nodeLocal
    var fallbackSimultaneousActions: [(DragGesture.Value, Bool) -> Void] = []
    var fallbackSimultaneousResolutions: [DragCoordinateResolution] = []
  }

  private struct PendingPinch {
    var nodeID: Int
    let isHighPriority: Bool
    let simultaneousIDs: [Int]
    let pointerA: Int
    let pointerB: Int
    let initialDistance: Double
    let startRootCenter: Point
    let targetFrame: Rect
    let minimumScaleDelta: Double
    var active: Bool
    var lastScale: Double
    var lastTimestamp: TimeInterval
    var fallbackAction: Element.MagnifyConfig?
    var fallbackSimultaneousActions: [Element.MagnifyConfig]
  }

  private struct ActiveDirectMagnify {
    var nodeID: Int
    let isHighPriority: Bool
    let simultaneousIDs: [Int]
    let startRootCenter: Point
    let targetFrame: Rect
    let minimumScaleDelta: Double
    var active: Bool
    var lastScale: Double
    var lastTimestamp: TimeInterval
    var fallbackAction: Element.MagnifyConfig?
    var fallbackSimultaneousActions: [Element.MagnifyConfig]
  }

  private struct PendingDragItem {
    let sourceNodeID: Int
    let startRoot: Point
    let sourceOrigin: Point
    let minimumDistance: Double
    let source: Element.DragSourceConfig
    let dragSessionUpdatedAction: ((DragSession) -> Void)?
  }

  private struct ActiveDropTarget {
    let nodeID: Int
    let targetIndex: Int
    var frame: Rect
    var config: Element.DropTargetConfig
    var dropSessionUpdatedAction: ((DropSession) -> Void)?
  }

  private struct ActiveDragSession {
    let id: UInt64
    let sourceNodeID: Int
    let provider: NSItemProvider
    let previewView: AnyView
    let previewEnvironment: EnvironmentValues
    let grabOffset: Point
    var location: Point
    var dragSessionUpdatedAction: ((DragSession) -> Void)?
    var activeTarget: ActiveDropTarget?
    var currentProposal: DropProposal?
  }

  public var configuration: Configuration

  /// Optional observer invoked whenever a tappable/styled node's pressed visual
  /// state transitions (`true` on press/re-enter, `false` on exit/up/cancel/drag).
  public var onPressedChange: ((NodeID, Bool) -> Void)?

  /// Optional observer invoked when an in-window `.onDrag` session starts,
  /// moves, completes, or is cancelled.
  public var onDragPreviewChanged: ((ActiveDragPreview?) -> Void)?

  #if !os(WASI)
    /// Optional observer for retained native nodes when driven through `NativeRenderer`.
    public var onPressedNativeChange: ((NativeNodeID, Bool) -> Void)?
  #endif

  private var pendingTap: PendingTap?
  private var lastTap: LastTap?
  private var pendingLongPress: PendingLongPress?
  private var pendingDrag: PendingDrag?
  private var pendingDragItem: PendingDragItem?
  private var activeDragSession: ActiveDragSession?
  private var nextDragSessionID: UInt64 = 1
  private var activePointers: [Int: Point] = [:]
  private var pendingPinch: PendingPinch?
  private var activeDirectMagnify: ActiveDirectMagnify?

  private var pressedTargetID: Int?
  private var pressedActive = false

  private var hoveredRawIDs: [Int] = []
  private var hoverActions: [Int: (Bool) -> Void] = [:]
  private var continuousHoverActions: [Int: (HoverPhase) -> Void] = [:]
  private var lastContinuousHoverPoints: [Int: CGPoint] = [:]

  public var hoveredNodeIDs: [NodeID] {
    hoveredRawIDs.map(NodeID.init(rawValue:))
  }

  #if !os(WASI)
    public var hoveredNativeNodeIDs: [NativeNodeID] {
      hoveredRawIDs.compactMap { $0 >= 0 ? NativeNodeID(rawValue: UInt32($0)) : nil }
    }
  #endif

  /// The node currently in the visual pressed state, if any.
  public var pressedNodeID: NodeID? {
    pressedActive ? pressedTargetID.map(NodeID.init(rawValue:)) : nil
  }

  #if !os(WASI)
    /// The retained native node currently in the visual pressed state, if any.
    public var pressedNativeNodeID: NativeNodeID? {
      guard pressedActive, let raw = pressedTargetID, raw >= 0 else { return nil }
      return NativeNodeID(rawValue: UInt32(raw))
    }
  #endif

  /// The node owning the currently active drag gesture, if any.
  public var activeDragNodeID: NodeID? {
    guard let drag = pendingDrag, drag.active else { return nil }
    return NodeID(rawValue: drag.nodeID)
  }

  /// The node owning the currently active magnification gesture, if any.
  public var activeMagnifyNodeID: NodeID? {
    if let pinch = pendingPinch, pinch.active {
      return NodeID(rawValue: pinch.nodeID)
    }
    if let direct = activeDirectMagnify, direct.active {
      return NodeID(rawValue: direct.nodeID)
    }
    return nil
  }

  #if !os(WASI)
    /// The retained native node owning the currently active drag gesture, if any.
    public var activeDragNativeNodeID: NativeNodeID? {
      guard let drag = pendingDrag, drag.active, drag.nodeID >= 0 else { return nil }
      return NativeNodeID(rawValue: UInt32(drag.nodeID))
    }
  #endif

  /// Whether a long-press recognition is currently pending (waiting for duration).
  public var isLongPressPending: Bool {
    guard let lp = pendingLongPress else { return false }
    return !lp.fired
  }

  /// Whether an in-window `.onDrag` / `.onDrop` session is currently active.
  public var isDragSessionActive: Bool {
    activeDragSession != nil
  }

  /// The active drag preview descriptor while a drag session is in flight, or `nil`.
  public var activeDragPreview: ActiveDragPreview? {
    guard let session = activeDragSession else { return nil }
    return ActiveDragPreview(
      id: session.id,
      view: session.previewView,
      environment: session.previewEnvironment,
      location: session.location,
      grabOffset: session.grabOffset
    )
  }

  /// The currently targeted drop node ID during an active drag session, if any.
  public var activeDropTargetNodeID: NodeID? {
    activeDragSession?.activeTarget.map { NodeID(rawValue: $0.nodeID) }
  }

  /// The most recent `DropProposal` returned by the active drop target, if any.
  public var activeDropProposal: DropProposal? {
    activeDragSession?.currentProposal
  }

  /// Cancels any pending or active in-window drag session, delivering `dropExited`
  /// to any targeted drop delegate and removing the drag preview overlay.
  /// Returns `true` if an active drag session was cancelled.
  @discardableResult
  public func cancelDragSession(in root: Element? = nil) -> Bool {
    cancelDragSession(scene: root.map(ElementPointerScene.init(root:)))
  }

  @discardableResult
  func cancelDragSession(scene: (any PointerTargetScene)?) -> Bool {
    pendingDragItem = nil
    guard let session = activeDragSession else { return false }
    activeDragSession = nil
    if let target = session.activeTarget {
      let resolved = resolveLatestDropTarget(target, in: scene)
      let info = makeDropInfo(location: session.location, targetFrame: resolved.frame, provider: session.provider)
      resolved.config.delegate.dropExited(info: info)
      resolved.dropSessionUpdatedAction?(
        DropSession(
          phase: .ended,
          location: info.location,
          size: CGSize(width: resolved.frame.width, height: resolved.frame.height)
        )
      )
    }
    session.dragSessionUpdatedAction?(
      DragSession(phase: .ended, location: CGPoint(x: session.location.x, y: session.location.y))
    )
    onDragPreviewChanged?(nil)
    return true
  }

  public init(configuration: Configuration = Configuration()) {
    self.configuration = configuration
  }

  /// Resets all active gesture, press, tap-window, and hover state.
  public func reset(in root: Element? = nil) {
    reset(scene: root.map(ElementPointerScene.init(root:)))
  }

  func reset(scene: (any PointerTargetScene)?) {
    releasePressed(in: scene)
    if let lp = pendingLongPress, !lp.fired {
      lp.config.onPressingChanged?(false)
    }
    pendingLongPress = nil
    pendingTap = nil
    cancelDrag(in: scene)
    _ = cancelDragSession(scene: scene)
    cancelPinch(in: scene)
    cancelDirectMagnify(in: scene)
    activePointers.removeAll()
    lastTap = nil
    clearHover()
  }

  /// Clears hover state and notifies all currently hovered nodes of exit.
  public func clearHover() {
    updateHover([], point: nil)
  }

  /// Performs leaf-first hit testing in root-content-relative logical coordinates,
  /// honoring `visible`, `enabled`, `hitTesting == false` pass-through, transparent
  /// non-interactive overlay pass-through, `zIndex`, `layerBehind`, and clipping.
  public func hitTest(_ root: Element, at point: Point, hover: Bool = false) -> [Element] {
    var result: [Element] = []
    _ = ElementPointerScene.collectHitChain(root, point: point, hover: hover, into: &result)
    return result
  }

  /// Evaluates whether a pending long-press has reached its `minimumDuration` at
  /// timestamp `now` and fires its completion if so.
  @discardableResult
  public func checkLongPressTimeout(at now: TimeInterval, in root: Element? = nil) -> Bool {
    checkLongPressTimeout(at: now, scene: root.map(ElementPointerScene.init(root:)))
  }

  @discardableResult
  func checkLongPressTimeout(at now: TimeInterval, scene: (any PointerTargetScene)?) -> Bool {
    guard var lp = pendingLongPress, !lp.fired else { return false }
    guard now - lp.startTime >= lp.config.minimumDuration else { return false }
    lp.fired = true
    pendingLongPress = lp
    pendingTap = nil
    cancelDrag(in: scene)
    releasePressed(in: scene)
    lp.config.onEnded()
    lp.config.onPressingChanged?(false)
    return true
  }

  /// Processes a single raw root-coordinate pointer event against the mounted `Element` tree.
  @discardableResult
  public func handle(_ event: PointerEvent, in root: Element?) -> Bool {
    handle(event, scene: root.map(ElementPointerScene.init(root:)))
  }

  /// Processes a native magnification/pinch gesture sample against the mounted `Element` tree.
  @discardableResult
  public func handleMagnify(
    phase: MagnifyPhase,
    magnification: Double,
    velocity: Double = 0,
    center: Point,
    timestamp: TimeInterval = 0,
    targetID: Int? = nil,
    in root: Element?
  ) -> Bool {
    handleMagnify(
      phase: phase,
      magnification: magnification,
      velocity: velocity,
      center: center,
      timestamp: timestamp,
      targetID: targetID,
      scene: root.map(ElementPointerScene.init(root:))
    )
  }

  @discardableResult
  func handleMagnify(
    phase: MagnifyPhase,
    magnification: Double,
    velocity: Double = 0,
    center: Point,
    timestamp: TimeInterval = 0,
    targetID: Int? = nil,
    scene: (any PointerTargetScene)?
  ) -> Bool {
    let clampedScale = max(0.01, magnification.isFinite ? magnification : 1.0)
    switch phase {
    case .began:
      cancelDirectMagnify(in: scene)
      guard let scene else { return false }
      let chain = resolveMagnifyChain(center: center, targetID: targetID, scene: scene)
      guard let resolved = pickMagnifyTarget(in: chain, scene: scene) else { return false }
      releasePressed(in: scene)
      if let lp = pendingLongPress, !lp.fired {
        lp.config.onPressingChanged?(false)
      }
      pendingLongPress = nil
      pendingTap = nil
      cancelDrag(in: scene)
      var state = ActiveDirectMagnify(
        nodeID: resolved.nodeID,
        isHighPriority: resolved.isHighPriority,
        simultaneousIDs: resolved.simultaneousIDs,
        startRootCenter: center,
        targetFrame: resolved.targetFrame,
        minimumScaleDelta: resolved.minimumScaleDelta,
        active: resolved.minimumScaleDelta <= 0 || abs(clampedScale - 1.0) >= resolved.minimumScaleDelta,
        lastScale: clampedScale,
        lastTimestamp: timestamp,
        fallbackAction: resolved.primaryConfig,
        fallbackSimultaneousActions: resolved.simultaneousConfigs
      )
      if state.active {
        emitMagnify(
          nodeID: &state.nodeID,
          isHighPriority: state.isHighPriority,
          simultaneousIDs: state.simultaneousIDs,
          startRootCenter: state.startRootCenter,
          targetFrame: state.targetFrame,
          scale: clampedScale,
          velocity: velocity,
          timestamp: timestamp,
          ended: false,
          cancelled: false,
          fallbackAction: &state.fallbackAction,
          fallbackSimultaneousActions: &state.fallbackSimultaneousActions,
          scene: scene
        )
      }
      activeDirectMagnify = state
      return true

    case .changed:
      if activeDirectMagnify == nil {
        _ = handleMagnify(
          phase: .began,
          magnification: 1.0,
          velocity: 0,
          center: center,
          timestamp: timestamp,
          targetID: targetID,
          scene: scene
        )
      }
      guard var state = activeDirectMagnify else { return false }
      if !state.active && abs(clampedScale - 1.0) >= state.minimumScaleDelta {
        state.active = true
      }
      let dt = timestamp - state.lastTimestamp
      let effectiveVelocity: Double
      if velocity != 0 && velocity.isFinite {
        effectiveVelocity = velocity
      } else if dt > 1e-6 {
        effectiveVelocity = (clampedScale - state.lastScale) / dt
      } else {
        effectiveVelocity = 0
      }
      state.lastScale = clampedScale
      state.lastTimestamp = timestamp
      if state.active {
        emitMagnify(
          nodeID: &state.nodeID,
          isHighPriority: state.isHighPriority,
          simultaneousIDs: state.simultaneousIDs,
          startRootCenter: state.startRootCenter,
          targetFrame: state.targetFrame,
          scale: clampedScale,
          velocity: effectiveVelocity,
          timestamp: timestamp,
          ended: false,
          cancelled: false,
          fallbackAction: &state.fallbackAction,
          fallbackSimultaneousActions: &state.fallbackSimultaneousActions,
          scene: scene
        )
      }
      activeDirectMagnify = state
      return true

    case .ended, .cancelled:
      guard var state = activeDirectMagnify else { return false }
      activeDirectMagnify = nil
      if state.active {
        let dt = timestamp - state.lastTimestamp
        let effectiveVelocity: Double
        if velocity != 0 && velocity.isFinite {
          effectiveVelocity = velocity
        } else if dt > 1e-6 {
          effectiveVelocity = (clampedScale - state.lastScale) / dt
        } else {
          effectiveVelocity = 0
        }
        emitMagnify(
          nodeID: &state.nodeID,
          isHighPriority: state.isHighPriority,
          simultaneousIDs: state.simultaneousIDs,
          startRootCenter: state.startRootCenter,
          targetFrame: state.targetFrame,
          scale: clampedScale,
          velocity: effectiveVelocity,
          timestamp: timestamp,
          ended: true,
          cancelled: phase == .cancelled,
          fallbackAction: &state.fallbackAction,
          fallbackSimultaneousActions: &state.fallbackSimultaneousActions,
          scene: scene
        )
      }
      return true
    }
  }

  /// Drops any currently hovered node that has been unmounted, hidden,
  /// disabled, or lost hit-testing, delivering `onHover(false)` immediately.
  func pruneHover(in scene: (any PointerTargetScene)?) {
    guard !hoveredRawIDs.isEmpty else { return }
    var kept: [Int] = []
    kept.reserveCapacity(hoveredRawIDs.count)
    for id in hoveredRawIDs {
      if let node = scene?.targetNode(for: id), node.visible, node.enabled, node.hitTesting {
        kept.append(id)
        if let action = node.hoverAction {
          hoverActions[id] = action
        }
        if let cont = node.continuousHoverAction {
          continuousHoverActions[id] = cont
        }
      } else {
        hoverActions.removeValue(forKey: id)?(false)
        lastContinuousHoverPoints.removeValue(forKey: id)
        continuousHoverActions.removeValue(forKey: id)?(.ended)
      }
    }
    hoveredRawIDs = kept
  }

  /// Processes a single raw root-coordinate pointer event against any `PointerTargetScene`
  /// (`Element` tree or retained `NativeTreeSession`).
  @discardableResult
  func handle(_ event: PointerEvent, scene: (any PointerTargetScene)?) -> Bool {
    switch event.kind {
    case .hover:
      guard let scene else {
        clearHover()
        return false
      }
      let chain = scene.hitTestTargets(at: event.location, hover: true)
      updateHover(chain, point: event.location)
      return !chain.isEmpty

    case .hoverExit:
      if var session = activeDragSession, let target = session.activeTarget {
        let resolved = resolveLatestDropTarget(target, in: scene)
        let info = makeDropInfo(location: session.location, targetFrame: resolved.frame, provider: session.provider)
        resolved.config.delegate.dropExited(info: info)
        resolved.dropSessionUpdatedAction?(
          DropSession(
            phase: .exiting,
            location: info.location,
            size: CGSize(width: resolved.frame.width, height: resolved.frame.height)
          )
        )
        session.activeTarget = nil
        session.currentProposal = nil
        activeDragSession = session
      }
      clearHover()
      return true

    case .secondaryDown:
      guard let scene else { return false }
      let chain = scene.hitTestTargets(at: event.location, hover: false)
      guard let node = chain.first(where: { $0.secondaryAction != nil }) else {
        return false
      }
      let local = CGPoint(
        x: event.location.x - node.rootFrame.minX,
        y: event.location.y - node.rootFrame.minY
      )
      node.secondaryAction?(local)
      return true

    case .cancel:
      let hadActive =
        pressedTargetID != nil || pendingTap != nil || pendingLongPress != nil
        || pendingDrag != nil || pendingDragItem != nil || activeDragSession != nil
        || pendingPinch != nil || activeDirectMagnify != nil
      releasePressed(in: scene)
      if let lp = pendingLongPress, !lp.fired {
        lp.config.onPressingChanged?(false)
      }
      pendingLongPress = nil
      pendingTap = nil
      cancelDrag(in: scene)
      _ = cancelDragSession(scene: scene)
      cancelPinch(in: scene)
      cancelDirectMagnify(in: scene)
      activePointers.removeAll()
      lastTap = nil
      return hadActive

    case .down:
      return handleDown(event, scene: scene)

    case .move:
      return handleMove(event, scene: scene)

    case .up:
      return handleUp(event, scene: scene)
    }
  }

  private static let traceEnabled: Bool = {
    let val = ProcessInfo.processInfo.environment["CROSSSWIFTUI_POINTER_TRACE"]
    return val == "1" || val == "true"
  }()

  private static func trace(_ message: String) {
    guard traceEnabled else { return }
    if let data = ("[CrossSwiftUI.Pointer] " + message + "\n").data(using: .utf8) {
      FileHandle.standardError.write(data)
    }
  }

  private static func summarizeChain(_ chain: [PointerTargetNode]) -> String {
    chain.prefix(6).map { n in
      "id=\(n.id)(en=\(n.enabled ? 1 : 0),vis=\(n.visible ? 1 : 0),hit=\(n.hitTesting ? 1 : 0),act=\(n.action != nil ? 1 : 0),hi=\(n.highPriorityAction != nil ? 1 : 0),pr=\(n.pressedAction != nil ? 1 : 0),hv=\(n.hoverAction != nil ? 1 : 0),f=\(Int(n.rootFrame.minX)),\(Int(n.rootFrame.minY)),\(Int(n.rootFrame.width))x\(Int(n.rootFrame.height)))"
    }.joined(separator: " -> ")
  }

  // MARK: - Event Handlers

  private func handleDown(_ event: PointerEvent, scene: (any PointerTargetScene)?) -> Bool {
    activePointers[event.pointerID] = event.location

    if activePointers.count >= 2, pendingPinch == nil, let scene {
      let orderedIDs = activePointers.keys.sorted()
      let idA = orderedIDs[0]
      let idB = orderedIDs[1]
      if let pA = activePointers[idA], let pB = activePointers[idB] {
        let mid = Point(x: (pA.x + pB.x) * 0.5, y: (pA.y + pB.y) * 0.5)
        var chain = scene.hitTestTargets(at: mid, hover: false)
        if pickMagnifyTarget(in: chain, scene: scene) == nil {
          chain = scene.hitTestTargets(at: pA, hover: false)
        }
        if pickMagnifyTarget(in: chain, scene: scene) == nil {
          chain = scene.hitTestTargets(at: pB, hover: false)
        }
        if let resolved = pickMagnifyTarget(in: chain, scene: scene) {
          releasePressed(in: scene)
          if let lp = pendingLongPress, !lp.fired {
            lp.config.onPressingChanged?(false)
          }
          pendingLongPress = nil
          pendingTap = nil
          cancelDrag(in: scene)
          lastTap = nil
          let initDist = max(1.0, hypot(pB.x - pA.x, pB.y - pA.y))
          var pinch = PendingPinch(
            nodeID: resolved.nodeID,
            isHighPriority: resolved.isHighPriority,
            simultaneousIDs: resolved.simultaneousIDs,
            pointerA: idA,
            pointerB: idB,
            initialDistance: initDist,
            startRootCenter: mid,
            targetFrame: resolved.targetFrame,
            minimumScaleDelta: resolved.minimumScaleDelta,
            active: resolved.minimumScaleDelta <= 0,
            lastScale: 1.0,
            lastTimestamp: event.timestamp,
            fallbackAction: resolved.primaryConfig,
            fallbackSimultaneousActions: resolved.simultaneousConfigs
          )
          if pinch.active {
            emitMagnify(
              nodeID: &pinch.nodeID,
              isHighPriority: pinch.isHighPriority,
              simultaneousIDs: pinch.simultaneousIDs,
              startRootCenter: pinch.startRootCenter,
              targetFrame: pinch.targetFrame,
              scale: 1.0,
              velocity: 0,
              timestamp: event.timestamp,
              ended: false,
              cancelled: false,
              fallbackAction: &pinch.fallbackAction,
              fallbackSimultaneousActions: &pinch.fallbackSimultaneousActions,
              scene: scene
            )
          }
          pendingPinch = pinch
          return true
        }
      }
    }

    if pendingPinch != nil {
      return true
    }

    releasePressed(in: scene)
    if let lp = pendingLongPress, !lp.fired {
      lp.config.onPressingChanged?(false)
    }
    pendingLongPress = nil
    pendingTap = nil
    cancelDrag(in: scene)
    _ = cancelDragSession(scene: scene)

    guard let scene else { return false }
    let chain = scene.hitTestTargets(at: event.location, hover: false)
    Self.trace("down (\(Int(event.location.x)),\(Int(event.location.y))) chain=[\(Self.summarizeChain(chain))]")
    guard !chain.isEmpty else {
      lastTap = nil
      return false
    }

    let highPriorityTap = chain.reversed().first(where: { $0.highPriorityAction != nil })
    let standardTap = chain.first(where: { $0.action != nil || $0.tapLocationAction != nil })
    let primaryTapNode = highPriorityTap ?? standardTap
    let isHighPriorityTap = highPriorityTap != nil
    let simultaneousTapIDs = chain.filter { !$0.simultaneousActions.isEmpty }.map(\.id)
    let doubleTapNode = chain.first(where: {
      $0.doubleTapAction != nil || $0.doubleTapLocationAction != nil
    })
    let linkNode = chain.first(where: { !$0.linkActions.isEmpty })

    let simDragNodes = chain.filter { !$0.simultaneousDragActions.isEmpty }
    let simDragIDs = simDragNodes.map(\.id)
    let simDragFallbacks = simDragNodes.flatMap(\.simultaneousDrags)
    let fallbackHandlers = simDragFallbacks.map(\.handler)
    let fallbackResolutions = simDragFallbacks.map(\.resolution)
    let highDragIndex = chain.lastIndex(where: { $0.highPriorityDragAction != nil })
    let stdDragIndex = chain.firstIndex(where: { $0.dragAction != nil })
    let dragSourceIndex = chain.firstIndex(where: { $0.dragSource != nil })

    if highDragIndex == nil,
      let sourceIdx = dragSourceIndex,
      (stdDragIndex == nil || sourceIdx <= stdDragIndex!),
      let sourceConfig = chain[sourceIdx].dragSource
    {
      let sourceNode = chain[sourceIdx]
      let dragSessionObserver = chain[sourceIdx...].first(where: { $0.dragSessionUpdatedAction != nil })?
        .dragSessionUpdatedAction
      pendingDragItem = PendingDragItem(
        sourceNodeID: sourceNode.id,
        startRoot: event.location,
        sourceOrigin: sourceNode.rootFrame.origin,
        minimumDistance: max(0.0, configuration.dragSessionMinimumDistance),
        source: sourceConfig,
        dragSessionUpdatedAction: dragSessionObserver
      )
    } else if let highDrag = chain.reversed().first(where: { $0.highPriorityDragAction != nil }) {
      let minDist = highDrag.highPriorityDragMinimumDistance
      pendingDrag = PendingDrag(
        nodeID: highDrag.id,
        isHighPriority: true,
        simultaneousIDs: simDragIDs,
        startRoot: event.location,
        initialNodeOrigin: highDrag.rootFrame.origin,
        minimumDistance: minDist,
        active: minDist <= 0,
        fallbackAction: highDrag.highPriorityDragAction,
        fallbackResolution: highDrag.primaryDragResolution(isHighPriority: true),
        fallbackSimultaneousActions: fallbackHandlers,
        fallbackSimultaneousResolutions: fallbackResolutions
      )
    } else if let dragNode = chain.first(where: { $0.dragAction != nil }) {
      let minDist = dragNode.dragMinimumDistance
      pendingDrag = PendingDrag(
        nodeID: dragNode.id,
        isHighPriority: false,
        simultaneousIDs: simDragIDs,
        startRoot: event.location,
        initialNodeOrigin: dragNode.rootFrame.origin,
        minimumDistance: minDist,
        active: minDist <= 0,
        fallbackAction: dragNode.dragAction,
        fallbackResolution: dragNode.primaryDragResolution(isHighPriority: false),
        fallbackSimultaneousActions: fallbackHandlers,
        fallbackSimultaneousResolutions: fallbackResolutions
      )
    } else if let firstSimID = simDragIDs.first, let simNode = scene.targetNode(for: firstSimID) {
      pendingDrag = PendingDrag(
        nodeID: simNode.id,
        isHighPriority: false,
        simultaneousIDs: simDragIDs,
        startRoot: event.location,
        initialNodeOrigin: simNode.rootFrame.origin,
        minimumDistance: 0,
        active: true,
        fallbackAction: nil,
        fallbackResolution: simNode.simultaneousDrags.first?.resolution ?? .nodeLocal,
        fallbackSimultaneousActions: fallbackHandlers,
        fallbackSimultaneousResolutions: fallbackResolutions
      )
    }

    if let lpNode = chain.first(where: { $0.longPressAction != nil }),
      let lpConfig = lpNode.longPressAction
    {
      pendingLongPress = PendingLongPress(
        nodeID: lpNode.id,
        startLocation: event.location,
        startTime: event.timestamp,
        config: lpConfig,
        fired: false
      )
      lpConfig.onPressingChanged?(true)
      if lpConfig.minimumDuration <= 0 {
        _ = checkLongPressTimeout(at: event.timestamp, scene: scene)
        return true
      }
    }

    let pressNode = chain.first(where: { $0.pressedAction != nil }) ?? primaryTapNode
    let hasImmediateDrag = pendingDrag?.active == true
    if !hasImmediateDrag, let pressNode, pressNode.enabled {
      pressedTargetID = pressNode.id
      pressedActive = true
      pressNode.pressedAction?(true)
      notifyPressedChange(pressNode.id, true)
    }

    var activatedOnPress = false
    if !hasImmediateDrag,
      pendingLongPress == nil,
      doubleTapNode == nil,
      let primaryTapNode,
      primaryTapNode.activatesOnPress
    {
      activatedOnPress = true
      if isHighPriorityTap, let high = primaryTapNode.highPriorityAction {
        high()
      } else if let locAction = primaryTapNode.tapLocationAction {
        locAction(
          CGPoint(
            x: event.location.x - primaryTapNode.rootFrame.minX,
            y: event.location.y - primaryTapNode.rootFrame.minY
          )
        )
      } else {
        primaryTapNode.action?()
      }
    }

    if !hasImmediateDrag
      && (primaryTapNode != nil || !simultaneousTapIDs.isEmpty || doubleTapNode != nil || linkNode != nil)
    {
      Self.trace("down pendingTap targetID=\(String(describing: primaryTapNode?.id)) pressID=\(String(describing: pressNode?.id)) sim=\(simultaneousTapIDs) dbl=\(String(describing: doubleTapNode?.id))")
      pendingTap = PendingTap(
        targetID: primaryTapNode?.id,
        isHighPriority: isHighPriorityTap,
        simultaneousIDs: simultaneousTapIDs,
        doubleTapTargetID: doubleTapNode?.id,
        linkTargetID: linkNode?.id,
        activatedOnPress: activatedOnPress
      )
    }

    if var drag = pendingDrag, drag.active {
      drag.doubleTapTargetID = doubleTapNode?.id
      pendingDrag = drag
      pendingTap = nil
      releasePressed(in: scene)
      emitDrag(&drag, point: event.location, timestamp: event.timestamp, ended: false, scene: scene)
      pendingDrag = drag
      return true
    }

    return pendingTap != nil || pendingLongPress != nil || pendingDrag != nil
      || pendingDragItem != nil || pressedTargetID != nil
  }

  private func handleMove(_ event: PointerEvent, scene: (any PointerTargetScene)?) -> Bool {
    if activePointers[event.pointerID] != nil {
      activePointers[event.pointerID] = event.location
    }

    if var pinch = pendingPinch {
      if let pA = activePointers[pinch.pointerA], let pB = activePointers[pinch.pointerB] {
        let dist = hypot(pB.x - pA.x, pB.y - pA.y)
        let scale = max(0.01, dist / pinch.initialDistance)
        if !pinch.active && abs(scale - 1.0) >= pinch.minimumScaleDelta {
          pinch.active = true
        }
        let dt = event.timestamp - pinch.lastTimestamp
        let velocity = dt > 1e-6 ? (scale - pinch.lastScale) / dt : 0
        pinch.lastScale = scale
        pinch.lastTimestamp = event.timestamp
        if pinch.active {
          emitMagnify(
            nodeID: &pinch.nodeID,
            isHighPriority: pinch.isHighPriority,
            simultaneousIDs: pinch.simultaneousIDs,
            startRootCenter: pinch.startRootCenter,
            targetFrame: pinch.targetFrame,
            scale: scale,
            velocity: velocity,
            timestamp: event.timestamp,
            ended: false,
            cancelled: false,
            fallbackAction: &pinch.fallbackAction,
            fallbackSimultaneousActions: &pinch.fallbackSimultaneousActions,
            scene: scene
          )
        }
        pendingPinch = pinch
      }
      return true
    }

    var handled = false

    if let lp = pendingLongPress, !lp.fired {
      let moved = hypot(
        event.location.x - lp.startLocation.x,
        event.location.y - lp.startLocation.y
      )
      if moved > lp.config.maximumDistance {
        pendingLongPress = nil
        lp.config.onPressingChanged?(false)
      } else if event.timestamp - lp.startTime >= lp.config.minimumDuration {
        if checkLongPressTimeout(at: event.timestamp, scene: scene) {
          return true
        }
      }
    }

    if activeDragSession != nil {
      updateActiveDragSession(at: event.location, scene: scene)
      return true
    }

    if let pendingItem = pendingDragItem {
      let distance = hypot(
        event.location.x - pendingItem.startRoot.x,
        event.location.y - pendingItem.startRoot.y
      )
      if distance >= pendingItem.minimumDistance {
        pendingDragItem = nil
        pendingTap = nil
        lastTap = nil
        cancelDrag(in: scene)
        releasePressed(in: scene)
        if let lp = pendingLongPress, !lp.fired {
          pendingLongPress = nil
          lp.config.onPressingChanged?(false)
        }
        startDragSession(from: pendingItem, at: event.location, scene: scene)
        return true
      }
    }

    if var drag = pendingDrag {
      let distance = hypot(
        event.location.x - drag.startRoot.x,
        event.location.y - drag.startRoot.y
      )
      if distance > drag.maxTravel {
        drag.maxTravel = distance
        pendingDrag = drag
      }
      if !drag.active {
        if distance >= drag.minimumDistance {
          drag.active = true
          pendingDrag = drag
          pendingTap = nil
          lastTap = nil
          releasePressed(in: scene)
          if let lp = pendingLongPress, !lp.fired {
            pendingLongPress = nil
            lp.config.onPressingChanged?(false)
          }
        }
      }
      if drag.active {
        emitDrag(&drag, point: event.location, timestamp: event.timestamp, ended: false, scene: scene)
        if pendingDrag != nil {
          pendingDrag = drag
        }
        return true
      }
    }

    if let pressID = pressedTargetID {
      let inside = isPoint(event.location, insideTarget: pressID, scene: scene)
      if inside != pressedActive {
        pressedActive = inside
        if let node = scene?.targetNode(for: pressID) {
          node.pressedAction?(inside && node.enabled)
        }
        notifyPressedChange(pressID, inside)
      }
      handled = true
    } else if let scene {
      let chain = scene.hitTestTargets(at: event.location, hover: true)
      updateHover(chain, point: event.location)
      if !chain.isEmpty {
        handled = true
      }
    }

    return handled
  }

  private func handleUp(_ event: PointerEvent, scene: (any PointerTargetScene)?) -> Bool {
    activePointers.removeValue(forKey: event.pointerID)

    if var pinch = pendingPinch {
      if event.pointerID == pinch.pointerA || event.pointerID == pinch.pointerB || activePointers.count < 2 {
        pendingPinch = nil
        if pinch.active {
          emitMagnify(
            nodeID: &pinch.nodeID,
            isHighPriority: pinch.isHighPriority,
            simultaneousIDs: pinch.simultaneousIDs,
            startRootCenter: pinch.startRootCenter,
            targetFrame: pinch.targetFrame,
            scale: pinch.lastScale,
            velocity: 0,
            timestamp: event.timestamp,
            ended: true,
            cancelled: false,
            fallbackAction: &pinch.fallbackAction,
            fallbackSimultaneousActions: &pinch.fallbackSimultaneousActions,
            scene: scene
          )
        }
      }
      return true
    }

    releasePressed(in: scene)

    pendingDragItem = nil
    if activeDragSession != nil {
      pendingTap = nil
      if let lp = pendingLongPress, !lp.fired {
        pendingLongPress = nil
        lp.config.onPressingChanged?(false)
      } else {
        pendingLongPress = nil
      }
      cancelDrag(in: scene)
      finishDragSession(at: event.location, scene: scene)
      return true
    }

    if var drag = pendingDrag {
      pendingDrag = nil
      if drag.active {
        pendingTap = nil
        if let lp = pendingLongPress, !lp.fired {
          pendingLongPress = nil
          lp.config.onPressingChanged?(false)
        } else {
          pendingLongPress = nil
        }
        emitDrag(&drag, point: event.location, timestamp: event.timestamp, ended: true, scene: scene)
        // Allow zero-movement double-click (e.g. Splitter handle reset) when
        // DragGesture(minimumDistance: 0) and onTapGesture(count: 2) share a node.
        let endDist = hypot(
          event.location.x - drag.startRoot.x,
          event.location.y - drag.startRoot.y
        )
        let travel = max(drag.maxTravel, endDist)
        if let doubleID = drag.doubleTapTargetID,
          travel <= configuration.doubleTapMaxDistance,
          let scene
        {
          let upChain = scene.hitTestTargets(at: event.location, hover: false)
          if upChain.contains(where: { $0.id == doubleID }),
            let doubleNode = scene.targetNode(for: doubleID),
            doubleNode.enabled, doubleNode.visible, doubleNode.hitTesting
          {
            if let prev = lastTap,
              prev.nodeID == doubleID,
              event.timestamp >= prev.timestamp,
              event.timestamp - prev.timestamp <= configuration.doubleTapTimeout,
              hypot(event.location.x - prev.location.x, event.location.y - prev.location.y)
                <= configuration.doubleTapMaxDistance
            {
              lastTap = nil
              let local = CGPoint(
                x: event.location.x - doubleNode.rootFrame.minX,
                y: event.location.y - doubleNode.rootFrame.minY
              )
              doubleNode.doubleTapAction?()
              doubleNode.doubleTapLocationAction?(local)
            } else {
              lastTap = LastTap(
                nodeID: doubleID, location: event.location, timestamp: event.timestamp)
            }
          } else {
            lastTap = nil
          }
        } else {
          lastTap = nil
        }
        return true
      }
    }

    if let lp = pendingLongPress {
      pendingLongPress = nil
      if lp.fired {
        pendingTap = nil
        return true
      }
      let moved = hypot(
        event.location.x - lp.startLocation.x,
        event.location.y - lp.startLocation.y
      )
      if moved <= lp.config.maximumDistance && event.timestamp - lp.startTime >= lp.config.minimumDuration {
        pendingTap = nil
        lp.config.onEnded()
        lp.config.onPressingChanged?(false)
        return true
      }
      lp.config.onPressingChanged?(false)
    }

    guard let tap = pendingTap else {
      Self.trace("up (\(Int(event.location.x)),\(Int(event.location.y))) NO pendingTap")
      return false
    }
    pendingTap = nil

    guard let scene else { return false }
    let upChain = scene.hitTestTargets(at: event.location, hover: false)
    Self.trace("up (\(Int(event.location.x)),\(Int(event.location.y))) tapTarget=\(String(describing: tap.targetID)) inUpChain=\(tap.targetID.map { tid in upChain.contains(where: { $0.id == tid }) } ?? false) upChain=[\(Self.summarizeChain(upChain))]")

    if let doubleID = tap.doubleTapTargetID,
      upChain.contains(where: { $0.id == doubleID }),
      let doubleNode = scene.targetNode(for: doubleID)
    {
      if let prev = lastTap,
        prev.nodeID == doubleID,
        event.timestamp >= prev.timestamp,
        event.timestamp - prev.timestamp <= configuration.doubleTapTimeout,
        hypot(event.location.x - prev.location.x, event.location.y - prev.location.y)
          <= configuration.doubleTapMaxDistance
      {
        lastTap = nil
        let local = CGPoint(
          x: event.location.x - doubleNode.rootFrame.minX,
          y: event.location.y - doubleNode.rootFrame.minY
        )
        doubleNode.doubleTapAction?()
        doubleNode.doubleTapLocationAction?(local)
        return true
      }
      lastTap = LastTap(nodeID: doubleID, location: event.location, timestamp: event.timestamp)
    } else {
      lastTap = nil
    }

    var handledTap = false
    if let linkID = tap.linkTargetID,
      upChain.contains(where: { $0.id == linkID }),
      let linkNode = scene.targetNode(for: linkID),
      linkNode.enabled, linkNode.visible, linkNode.hitTesting,
      let hitLinkIndex = Self.resolveTappedLinkIndex(in: linkNode, at: event.location),
      let linkAction = linkNode.linkActions[hitLinkIndex]
    {
      linkAction()
      handledTap = true
    }

    if !handledTap,
      !tap.activatedOnPress,
      let targetID = tap.targetID,
      upChain.contains(where: { $0.id == targetID }),
      let node = scene.targetNode(for: targetID),
      node.enabled, node.visible, node.hitTesting
    {
      if tap.isHighPriority, let highAction = node.highPriorityAction {
        highAction()
      } else if let locAction = node.tapLocationAction {
        locAction(
          CGPoint(
            x: event.location.x - node.rootFrame.minX,
            y: event.location.y - node.rootFrame.minY
          )
        )
      } else {
        Self.trace("up FIRE action targetID=\(targetID)")
        node.action?()
      }
      handledTap = true
    } else if !handledTap, let targetID = tap.targetID {
      let targetNode = scene.targetNode(for: targetID)
      Self.trace("up SKIP action targetID=\(targetID) activatedOnPress=\(tap.activatedOnPress) inUpChain=\(upChain.contains(where: { $0.id == targetID })) targetExists=\(targetNode != nil) en=\(targetNode?.enabled ?? false) vis=\(targetNode?.visible ?? false) hit=\(targetNode?.hitTesting ?? false)")
    }

    for simID in tap.simultaneousIDs where upChain.contains(where: { $0.id == simID }) {
      if let simNode = scene.targetNode(for: simID),
        simNode.enabled, simNode.visible, simNode.hitTesting
      {
        for cb in simNode.simultaneousActions {
          cb()
        }
        handledTap = true
      }
    }

    return handledTap || (tap.doubleTapTargetID != nil && lastTap != nil)
  }

  // MARK: - Helpers

  private static func resolveTappedLinkIndex(in node: PointerTargetNode, at rootPoint: Point) -> Int? {
    guard !node.linkActions.isEmpty else { return nil }
    let width = max(1.0, node.rootFrame.width)
    let localX = max(0.0, min(width, rootPoint.x - node.rootFrame.minX))
    let runs = node.textRuns
    if runs.isEmpty {
      return node.linkActions.keys.sorted().first
    }
    let totalChars = runs.reduce(0) { $0 + max(0, $1.text.count) }
    guard totalChars > 0 else { return nil }
    let fraction = localX / width
    let targetChar = min(Double(totalChars) - 1e-6, max(0.0, fraction * Double(totalChars)))
    var cursor = 0.0
    for run in runs {
      let len = Double(run.text.count)
      if targetChar >= cursor && targetChar < cursor + len {
        if let idx = run.linkIndex, node.linkActions[idx] != nil {
          return idx
        }
        return nil
      }
      cursor += len
    }
    return nil
  }

  private func notifyPressedChange(_ rawID: Int, _ pressed: Bool) {
    onPressedChange?(NodeID(rawValue: rawID), pressed)
    #if !os(WASI)
      if rawID >= 0 {
        onPressedNativeChange?(NativeNodeID(rawValue: UInt32(rawID)), pressed)
      }
    #endif
  }

  private func cancelDrag(in scene: (any PointerTargetScene)?) {
    guard var drag = pendingDrag else { return }
    pendingDrag = nil
    if drag.active {
      emitDrag(&drag, point: drag.startRoot, timestamp: 0, ended: true, cancelled: true, scene: scene)
    }
  }

  private struct ResolvedMagnifyTarget {
    let nodeID: Int
    let isHighPriority: Bool
    let simultaneousIDs: [Int]
    let targetFrame: Rect
    let minimumScaleDelta: Double
    let primaryConfig: Element.MagnifyConfig?
    let simultaneousConfigs: [Element.MagnifyConfig]
  }

  private func resolveMagnifyChain(
    center: Point,
    targetID: Int?,
    scene: any PointerTargetScene
  ) -> [PointerTargetNode] {
    var chain = scene.hitTestTargets(at: center, hover: false)
    if let targetID, let explicit = scene.targetNode(for: targetID),
      !chain.contains(where: { $0.id == targetID })
    {
      chain.insert(explicit, at: 0)
    }
    return chain
  }

  private func pickMagnifyTarget(
    in chain: [PointerTargetNode],
    scene: any PointerTargetScene
  ) -> ResolvedMagnifyTarget? {
    let simNodes = chain.filter { !$0.simultaneousMagnifyActions.isEmpty }
    let simIDs = simNodes.map(\.id)
    let simConfigs = simNodes.flatMap(\.simultaneousMagnifyActions)

    if let high = chain.reversed().first(where: { $0.highPriorityMagnifyAction != nil }),
      let cfg = high.highPriorityMagnifyAction
    {
      return ResolvedMagnifyTarget(
        nodeID: high.id,
        isHighPriority: true,
        simultaneousIDs: simIDs,
        targetFrame: high.rootFrame,
        minimumScaleDelta: cfg.minimumScaleDelta,
        primaryConfig: cfg,
        simultaneousConfigs: simConfigs
      )
    }
    if let std = chain.first(where: { $0.magnifyAction != nil }),
      let cfg = std.magnifyAction
    {
      return ResolvedMagnifyTarget(
        nodeID: std.id,
        isHighPriority: false,
        simultaneousIDs: simIDs,
        targetFrame: std.rootFrame,
        minimumScaleDelta: cfg.minimumScaleDelta,
        primaryConfig: cfg,
        simultaneousConfigs: simConfigs
      )
    }
    if let firstSimID = simIDs.first,
      let simNode = scene.targetNode(for: firstSimID),
      let firstCfg = simNode.simultaneousMagnifyActions.first
    {
      return ResolvedMagnifyTarget(
        nodeID: simNode.id,
        isHighPriority: false,
        simultaneousIDs: simIDs,
        targetFrame: simNode.rootFrame,
        minimumScaleDelta: firstCfg.minimumScaleDelta,
        primaryConfig: nil,
        simultaneousConfigs: simConfigs
      )
    }
    return nil
  }

  private func cancelPinch(in scene: (any PointerTargetScene)?) {
    guard var pinch = pendingPinch else { return }
    pendingPinch = nil
    if pinch.active {
      emitMagnify(
        nodeID: &pinch.nodeID,
        isHighPriority: pinch.isHighPriority,
        simultaneousIDs: pinch.simultaneousIDs,
        startRootCenter: pinch.startRootCenter,
        targetFrame: pinch.targetFrame,
        scale: pinch.lastScale,
        velocity: 0,
        timestamp: pinch.lastTimestamp,
        ended: true,
        cancelled: true,
        fallbackAction: &pinch.fallbackAction,
        fallbackSimultaneousActions: &pinch.fallbackSimultaneousActions,
        scene: scene
      )
    }
  }

  private func cancelDirectMagnify(in scene: (any PointerTargetScene)?) {
    guard var state = activeDirectMagnify else { return }
    activeDirectMagnify = nil
    if state.active {
      emitMagnify(
        nodeID: &state.nodeID,
        isHighPriority: state.isHighPriority,
        simultaneousIDs: state.simultaneousIDs,
        startRootCenter: state.startRootCenter,
        targetFrame: state.targetFrame,
        scale: state.lastScale,
        velocity: 0,
        timestamp: state.lastTimestamp,
        ended: true,
        cancelled: true,
        fallbackAction: &state.fallbackAction,
        fallbackSimultaneousActions: &state.fallbackSimultaneousActions,
        scene: scene
      )
    }
  }

  private func emitMagnify(
    nodeID: inout Int,
    isHighPriority: Bool,
    simultaneousIDs: [Int],
    startRootCenter: Point,
    targetFrame: Rect,
    scale: Double,
    velocity: Double,
    timestamp: TimeInterval,
    ended: Bool,
    cancelled: Bool,
    fallbackAction: inout Element.MagnifyConfig?,
    fallbackSimultaneousActions: inout [Element.MagnifyConfig],
    scene: (any PointerTargetScene)?
  ) {
    let localStart = CGPoint(
      x: startRootCenter.x - targetFrame.minX,
      y: startRootCenter.y - targetFrame.minY
    )
    let anchorX = targetFrame.width > 0 ? max(0, min(1, Double(localStart.x) / targetFrame.width)) : 0.5
    let anchorY = targetFrame.height > 0 ? max(0, min(1, Double(localStart.y) / targetFrame.height)) : 0.5
    let value = MagnifyGesture.Value(
      time: Date(timeIntervalSinceReferenceDate: timestamp),
      magnification: CGFloat(scale),
      velocity: CGFloat(velocity),
      startAnchor: UnitPoint(x: CGFloat(anchorX), y: CGFloat(anchorY)),
      startLocation: localStart
    )

    var primaryConfig: Element.MagnifyConfig? = scene?.targetNode(for: nodeID).flatMap {
      isHighPriority ? $0.highPriorityMagnifyAction : $0.magnifyAction
    }
    if primaryConfig == nil, let scene {
      let chain = scene.hitTestTargets(at: startRootCenter, hover: false)
      let replacement: PointerTargetNode? =
        isHighPriority
        ? chain.reversed().first(where: { $0.highPriorityMagnifyAction != nil })
        : chain.first(where: { $0.magnifyAction != nil })
      if let replacement {
        nodeID = replacement.id
        primaryConfig = isHighPriority ? replacement.highPriorityMagnifyAction : replacement.magnifyAction
      }
    }
    if let primaryConfig {
      fallbackAction = primaryConfig
      if ended {
        primaryConfig.onEnded(value, cancelled)
      } else {
        primaryConfig.onChanged(value)
      }
    } else if let fallback = fallbackAction {
      if ended {
        fallback.onEnded(value, cancelled)
      } else {
        fallback.onChanged(value)
      }
    }

    var invokedSimultaneous = false
    for simID in simultaneousIDs {
      if let simNode = scene?.targetNode(for: simID), !simNode.simultaneousMagnifyActions.isEmpty {
        invokedSimultaneous = true
        for cfg in simNode.simultaneousMagnifyActions {
          if ended {
            cfg.onEnded(value, cancelled)
          } else {
            cfg.onChanged(value)
          }
        }
      }
    }
    if !invokedSimultaneous && !fallbackSimultaneousActions.isEmpty {
      if let scene {
        let chain = scene.hitTestTargets(at: startRootCenter, hover: false)
        let fresh = chain.flatMap(\.simultaneousMagnifyActions)
        if !fresh.isEmpty {
          fallbackSimultaneousActions = fresh
          for cfg in fresh {
            if ended {
              cfg.onEnded(value, cancelled)
            } else {
              cfg.onChanged(value)
            }
          }
          invokedSimultaneous = true
        }
      }
      if !invokedSimultaneous {
        for cfg in fallbackSimultaneousActions {
          if ended {
            cfg.onEnded(value, cancelled)
          } else {
            cfg.onChanged(value)
          }
        }
      }
    }
  }

  private func emitDrag(
    _ drag: inout PendingDrag,
    point: Point,
    timestamp: TimeInterval,
    ended: Bool,
    cancelled: Bool = false,
    scene: (any PointerTargetScene)?
  ) {
    let translation = CGSize(
      width: point.x - drag.startRoot.x,
      height: point.y - drag.startRoot.y
    )
    let startRoot = drag.startRoot
    let initialOrigin = drag.initialNodeOrigin
    let time = Date(timeIntervalSinceReferenceDate: timestamp)
    func dragValue(resolution: DragCoordinateResolution) -> DragGesture.Value {
      let origin = resolution.origin(fallbackNodeOrigin: initialOrigin)
      return DragGesture.Value(
        location: CGPoint(x: point.x - origin.x, y: point.y - origin.y),
        startLocation: CGPoint(
          x: startRoot.x - origin.x, y: startRoot.y - origin.y),
        translation: translation,
        time: time,
        cancelled: cancelled
      )
    }

    // Look up the live drag target. If a mid-drag re-render recreated the
    // draggable node with a new ID (e.g. a sibling `if` branch toggled and
    // shifted flattened structural keys), rebind seamlessly to the replacement
    // drag target at the drag origin so `.onChanged` and `.onEnded` always run
    // with the latest view closures.
    var primary: (handler: (DragGesture.Value, Bool) -> Void, resolution: DragCoordinateResolution)? = nil
    if let target = scene?.targetNode(for: drag.nodeID) {
      if drag.isHighPriority, let handler = target.highPriorityDragAction {
        primary = (handler, target.primaryDragResolution(isHighPriority: true))
      } else if !drag.isHighPriority, let handler = target.dragAction {
        primary = (handler, target.primaryDragResolution(isHighPriority: false))
      }
    }
    if primary == nil, let scene {
      let chain = scene.hitTestTargets(at: drag.startRoot, hover: false)
      if drag.isHighPriority {
        if let replacement = chain.reversed().first(where: { $0.highPriorityDragAction != nil }),
          let handler = replacement.highPriorityDragAction
        {
          drag.nodeID = replacement.id
          primary = (handler, replacement.primaryDragResolution(isHighPriority: true))
        }
      } else if let replacement = chain.first(where: { $0.dragAction != nil }),
        let handler = replacement.dragAction
      {
        drag.nodeID = replacement.id
        primary = (handler, replacement.primaryDragResolution(isHighPriority: false))
      }
    }
    if let primary {
      drag.fallbackAction = primary.handler
      drag.fallbackResolution = primary.resolution
      primary.handler(dragValue(resolution: primary.resolution), ended)
    } else if let fallback = drag.fallbackAction {
      fallback(dragValue(resolution: drag.fallbackResolution), ended)
    }

    var invokedSimultaneous = false
    for simID in drag.simultaneousIDs {
      if let simNode = scene?.targetNode(for: simID), !simNode.simultaneousDragActions.isEmpty {
        invokedSimultaneous = true
        for entry in simNode.simultaneousDrags {
          entry.handler(dragValue(resolution: entry.resolution), ended)
        }
      }
    }
    if !invokedSimultaneous && !drag.fallbackSimultaneousActions.isEmpty {
      if let scene {
        let chain = scene.hitTestTargets(at: drag.startRoot, hover: false)
        let fresh = chain.flatMap(\.simultaneousDrags)
        if !fresh.isEmpty {
          drag.fallbackSimultaneousActions = fresh.map(\.handler)
          drag.fallbackSimultaneousResolutions = fresh.map(\.resolution)
          for entry in fresh {
            entry.handler(dragValue(resolution: entry.resolution), ended)
          }
          invokedSimultaneous = true
        }
      }
      if !invokedSimultaneous {
        for (index, handler) in drag.fallbackSimultaneousActions.enumerated() {
          let resolution =
            drag.fallbackSimultaneousResolutions.indices.contains(index)
            ? drag.fallbackSimultaneousResolutions[index] : .nodeLocal
          handler(dragValue(resolution: resolution), ended)
        }
      }
    }
  }

  private func releasePressed(in scene: (any PointerTargetScene)?) {
    guard let id = pressedTargetID else { return }
    let wasPressed = pressedActive
    pressedTargetID = nil
    pressedActive = false
    if wasPressed {
      scene?.targetNode(for: id)?.pressedAction?(false)
      notifyPressedChange(id, false)
    }
  }

  private func isPoint(
    _ point: Point,
    insideTarget targetID: Int,
    scene: (any PointerTargetScene)?
  ) -> Bool {
    guard let scene else { return false }
    let chain = scene.hitTestTargets(at: point, hover: false)
    return chain.contains(where: { $0.id == targetID })
  }

  private func updateHover(_ chain: [PointerTargetNode], point: Point?) {
    let hoverNodes = chain.filter { $0.hoverAction != nil || $0.continuousHoverAction != nil }
    let ids = hoverNodes.map(\.id)
    if hoveredRawIDs != ids {
      Self.trace("hover changed \(hoveredRawIDs) -> \(ids) pt=\(point.map { "(\(Int($0.x)),\(Int($0.y)))" } ?? "nil") chain=[\(Self.summarizeChain(chain))]")
      let previous = Set(hoveredRawIDs)
      let next = Set(ids)
      let old = hoveredRawIDs
      hoveredRawIDs = ids
      for id in old where !next.contains(id) {
        hoverActions.removeValue(forKey: id)?(false)
        lastContinuousHoverPoints.removeValue(forKey: id)
        continuousHoverActions.removeValue(forKey: id)?(.ended)
      }
      for node in hoverNodes {
        if let action = node.hoverAction {
          hoverActions[node.id] = action
          if !previous.contains(node.id) {
            action(true)
          }
        }
      }
    } else {
      for node in hoverNodes {
        if let action = node.hoverAction {
          hoverActions[node.id] = action
        }
      }
    }
    if let point {
      for node in hoverNodes {
        guard let cont = node.continuousHoverAction else { continue }
        let reported = node.continuousHoverGlobal
          ? CGPoint(x: point.x, y: point.y)
          : CGPoint(x: point.x - node.rootFrame.minX, y: point.y - node.rootFrame.minY)
        if lastContinuousHoverPoints[node.id] != reported {
          lastContinuousHoverPoints[node.id] = reported
          continuousHoverActions[node.id] = cont
          cont(.active(reported))
        }
      }
    }
  }

  // MARK: - In-Window Drag & Drop Session State Machine

  private func makeDropInfo(
    location: Point,
    targetFrame: Rect,
    provider: NSItemProvider
  ) -> DropInfo {
    DropInfo(
      location: CGPoint(
        x: location.x - targetFrame.minX,
        y: location.y - targetFrame.minY
      ),
      providers: [provider]
    )
  }

  private func providerMatches(
    _ provider: NSItemProvider,
    supportedTypeIdentifiers: [String]
  ) -> Bool {
    guard !supportedTypeIdentifiers.isEmpty else { return false }
    return supportedTypeIdentifiers.contains { typeID in
      provider.hasItemConformingToTypeIdentifier(typeID)
    }
  }

  private func resolveLatestDropTarget(
    _ cached: ActiveDropTarget,
    in scene: (any PointerTargetScene)?
  ) -> ActiveDropTarget {
    guard let liveNode = scene?.targetNode(for: cached.nodeID),
      liveNode.dropTargets.indices.contains(cached.targetIndex)
    else {
      return cached
    }
    return ActiveDropTarget(
      nodeID: cached.nodeID,
      targetIndex: cached.targetIndex,
      frame: liveNode.rootFrame,
      config: liveNode.dropTargets[cached.targetIndex],
      dropSessionUpdatedAction: liveNode.dropSessionUpdatedAction ?? cached.dropSessionUpdatedAction
    )
  }

  private func findEligibleDropTarget(
    at location: Point,
    provider: NSItemProvider,
    scene: (any PointerTargetScene)?
  ) -> (target: ActiveDropTarget, info: DropInfo)? {
    guard let scene else { return nil }
    let chain = scene.hitTestTargets(at: location, hover: false)
    for node in chain where !node.dropTargets.isEmpty {
      let info = makeDropInfo(location: location, targetFrame: node.rootFrame, provider: provider)
      for (index, config) in node.dropTargets.enumerated() {
        guard providerMatches(provider, supportedTypeIdentifiers: config.supportedTypeIdentifiers)
        else { continue }
        if config.delegate.validateDrop(info: info) {
          let target = ActiveDropTarget(
            nodeID: node.id,
            targetIndex: index,
            frame: node.rootFrame,
            config: config,
            dropSessionUpdatedAction: node.dropSessionUpdatedAction
          )
          return (target, info)
        }
      }
    }
    return nil
  }

  private func startDragSession(
    from pending: PendingDragItem,
    at location: Point,
    scene: (any PointerTargetScene)?
  ) {
    let provider = pending.source.provider()
    let sessionID = nextDragSessionID
    nextDragSessionID &+= 1
    let grabOffset = Point(
      x: pending.startRoot.x - pending.sourceOrigin.x,
      y: pending.startRoot.y - pending.sourceOrigin.y
    )
    let session = ActiveDragSession(
      id: sessionID,
      sourceNodeID: pending.sourceNodeID,
      provider: provider,
      previewView: pending.source.preview,
      previewEnvironment: pending.source.environment,
      grabOffset: grabOffset,
      location: location,
      dragSessionUpdatedAction: pending.dragSessionUpdatedAction,
      activeTarget: nil,
      currentProposal: nil
    )
    activeDragSession = session
    session.dragSessionUpdatedAction?(
      DragSession(phase: .initial, location: CGPoint(x: pending.startRoot.x, y: pending.startRoot.y))
    )
    session.dragSessionUpdatedAction?(
      DragSession(phase: .active, location: CGPoint(x: location.x, y: location.y))
    )
    onDragPreviewChanged?(activeDragPreview)
    updateActiveDragSession(at: location, scene: scene)
  }

  private func updateActiveDragSession(
    at location: Point,
    scene: (any PointerTargetScene)?
  ) {
    guard var session = activeDragSession else { return }
    session.location = location
    activeDragSession = session
    session.dragSessionUpdatedAction?(
      DragSession(phase: .active, location: CGPoint(x: location.x, y: location.y))
    )
    onDragPreviewChanged?(activeDragPreview)

    let found = findEligibleDropTarget(at: location, provider: session.provider, scene: scene)
    let previous = session.activeTarget
    let sameTarget: Bool = {
      guard let prev = previous, let next = found?.target else { return false }
      return prev.nodeID == next.nodeID && prev.targetIndex == next.targetIndex
    }()

    if !sameTarget {
      if let prev = previous {
        let resolvedPrev = resolveLatestDropTarget(prev, in: scene)
        let exitInfo = makeDropInfo(
          location: location,
          targetFrame: resolvedPrev.frame,
          provider: session.provider
        )
        resolvedPrev.config.delegate.dropExited(info: exitInfo)
        resolvedPrev.dropSessionUpdatedAction?(
          DropSession(
            phase: .exiting,
            location: exitInfo.location,
            size: CGSize(width: resolvedPrev.frame.width, height: resolvedPrev.frame.height)
          )
        )
      }
      if let found {
        session.activeTarget = found.target
        session.currentProposal = nil
        activeDragSession = session
        found.target.config.delegate.dropEntered(info: found.info)
        found.target.dropSessionUpdatedAction?(
          DropSession(
            phase: .entering,
            location: found.info.location,
            size: CGSize(width: found.target.frame.width, height: found.target.frame.height)
          )
        )
        guard var refreshed = activeDragSession,
          refreshed.id == session.id,
          let currentTarget = refreshed.activeTarget
        else { return }
        let proposal = currentTarget.config.delegate.dropUpdated(info: found.info)
        refreshed.currentProposal = proposal
        activeDragSession = refreshed
      } else {
        session.activeTarget = nil
        session.currentProposal = nil
        activeDragSession = session
      }
    } else if let found {
      session.activeTarget = found.target
      let proposal = found.target.config.delegate.dropUpdated(info: found.info)
      session.currentProposal = proposal
      activeDragSession = session
      found.target.dropSessionUpdatedAction?(
        DropSession(
          phase: .active,
          location: found.info.location,
          size: CGSize(width: found.target.frame.width, height: found.target.frame.height)
        )
      )
    }
  }

  private func finishDragSession(
    at location: Point,
    scene: (any PointerTargetScene)?
  ) {
    guard let session = activeDragSession else { return }
    activeDragSession = nil

    var targetToPerform: (target: ActiveDropTarget, info: DropInfo)? = nil
    var proposalToApply: DropProposal? = session.currentProposal

    if let found = findEligibleDropTarget(at: location, provider: session.provider, scene: scene) {
      let sameTarget: Bool = {
        guard let prev = session.activeTarget else { return false }
        return prev.nodeID == found.target.nodeID && prev.targetIndex == found.target.targetIndex
      }()
      if !sameTarget {
        if let prev = session.activeTarget {
          let resolvedPrev = resolveLatestDropTarget(prev, in: scene)
          let exitInfo = makeDropInfo(
            location: location,
            targetFrame: resolvedPrev.frame,
            provider: session.provider
          )
          resolvedPrev.config.delegate.dropExited(info: exitInfo)
        }
        found.target.config.delegate.dropEntered(info: found.info)
        proposalToApply = found.target.config.delegate.dropUpdated(info: found.info)
      }
      targetToPerform = found
    } else if let prev = session.activeTarget {
      let resolvedPrev = resolveLatestDropTarget(prev, in: scene)
      let prevInfo = makeDropInfo(
        location: location,
        targetFrame: resolvedPrev.frame,
        provider: session.provider
      )
      // If a live-reordering `dropEntered` just moved the target row right before
      // release at the same pointer position, still deliver `performDrop` when
      // the delegate remains valid.
      let releaseDelta = hypot(location.x - session.location.x, location.y - session.location.y)
      if releaseDelta <= 2.0,
        providerMatches(session.provider, supportedTypeIdentifiers: resolvedPrev.config.supportedTypeIdentifiers),
        resolvedPrev.config.delegate.validateDrop(info: prevInfo)
      {
        targetToPerform = (resolvedPrev, prevInfo)
      } else {
        resolvedPrev.config.delegate.dropExited(info: prevInfo)
        resolvedPrev.dropSessionUpdatedAction?(
          DropSession(
            phase: .ended,
            location: prevInfo.location,
            size: CGSize(width: resolvedPrev.frame.width, height: resolvedPrev.frame.height)
          )
        )
      }
    }

    if let (target, info) = targetToPerform {
      let operation = proposalToApply?.operation
      if operation == .cancel || operation == .forbidden {
        target.config.delegate.dropExited(info: info)
      } else {
        _ = target.config.delegate.performDrop(info: info)
      }
      target.dropSessionUpdatedAction?(
        DropSession(
          phase: .ended,
          location: info.location,
          size: CGSize(width: target.frame.width, height: target.frame.height)
        )
      )
    }

    session.dragSessionUpdatedAction?(
      DragSession(phase: .ended, location: CGPoint(x: location.x, y: location.y))
    )
    onDragPreviewChanged?(nil)
  }

  /// Bridges `Renderer.input(...)` (used by `WebBackend` and legacy input tests)
  /// into the shared drag-and-drop state machine when an `.onDrag` source is
  /// targeted or a drag session is active.
  @discardableResult
  func handleLegacyDragInput(
    event: Int,
    point: Point,
    in root: Element?
  ) -> Bool {
    let scene = root.map(ElementPointerScene.init(root:))
    switch event {
    case 2:
      _ = cancelDragSession(scene: scene)
      guard let scene else { return false }
      let chain = scene.hitTestTargets(at: point, hover: false)
      let highDragIndex = chain.lastIndex(where: { $0.highPriorityDragAction != nil })
      let stdDragIndex = chain.firstIndex(where: { $0.dragAction != nil })
      guard highDragIndex == nil,
        let sourceIdx = chain.firstIndex(where: { $0.dragSource != nil }),
        (stdDragIndex == nil || sourceIdx <= stdDragIndex!),
        let sourceConfig = chain[sourceIdx].dragSource
      else { return false }
      let sourceNode = chain[sourceIdx]
      let dragSessionObserver = chain[sourceIdx...].first(where: { $0.dragSessionUpdatedAction != nil })?
        .dragSessionUpdatedAction
      pendingDragItem = PendingDragItem(
        sourceNodeID: sourceNode.id,
        startRoot: point,
        sourceOrigin: sourceNode.rootFrame.origin,
        minimumDistance: max(0.0, configuration.dragSessionMinimumDistance),
        source: sourceConfig,
        dragSessionUpdatedAction: dragSessionObserver
      )
      return false
    case 1:
      if activeDragSession != nil {
        updateActiveDragSession(at: point, scene: scene)
        return true
      }
      if let pending = pendingDragItem {
        let dist = hypot(point.x - pending.startRoot.x, point.y - pending.startRoot.y)
        if dist >= pending.minimumDistance {
          pendingDragItem = nil
          startDragSession(from: pending, at: point, scene: scene)
          return true
        }
      }
      return false
    case 3:
      pendingDragItem = nil
      if activeDragSession != nil {
        finishDragSession(at: point, scene: scene)
        return true
      }
      return false
    case 10:
      if var session = activeDragSession, let target = session.activeTarget {
        let resolved = resolveLatestDropTarget(target, in: scene)
        let info = makeDropInfo(
          location: session.location,
          targetFrame: resolved.frame,
          provider: session.provider
        )
        resolved.config.delegate.dropExited(info: info)
        session.activeTarget = nil
        session.currentProposal = nil
        activeDragSession = session
        return true
      }
      return false
    default:
      return false
    }
  }
}
