import Foundation

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

/// Platform-neutral raw pointer event kind consumed by ``PointerGestureArbiter``
/// in the Layer 3 control plane.
public enum PointerEventKind: Equatable, Hashable, Sendable {
  case down
  case move
  case up
  case cancel
  case hover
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

    public init(
      doubleTapTimeout: TimeInterval = 0.35,
      doubleTapMaxDistance: Double = 12.0,
      defaultDragMinimumDistance: Double = 10.0
    ) {
      self.doubleTapTimeout = doubleTapTimeout
      self.doubleTapMaxDistance = doubleTapMaxDistance
      self.defaultDragMinimumDistance = defaultDragMinimumDistance
    }
  }

  private struct PendingTap {
    let targetID: NodeID?
    let isHighPriority: Bool
    let simultaneousIDs: [NodeID]
    let doubleTapTargetID: NodeID?
    let activatedOnPress: Bool
  }

  private struct LastTap {
    let nodeID: NodeID
    let location: Point
    let timestamp: TimeInterval
  }

  private struct PendingLongPress {
    let nodeID: NodeID
    let startLocation: Point
    let startTime: TimeInterval
    let config: Element.LongPressConfig
    var fired: Bool
  }

  private struct PendingDrag {
    let nodeID: NodeID
    let isHighPriority: Bool
    let simultaneousIDs: [NodeID]
    let startRoot: Point
    let initialNodeOrigin: Point
    let minimumDistance: Double
    var active: Bool
  }

  public var configuration: Configuration

  /// Optional observer invoked whenever a tappable/styled node's pressed visual
  /// state transitions (`true` on press/re-enter, `false` on exit/up/cancel/drag).
  public var onPressedChange: ((NodeID, Bool) -> Void)?

  private var pendingTap: PendingTap?
  private var lastTap: LastTap?
  private var pendingLongPress: PendingLongPress?
  private var pendingDrag: PendingDrag?

  private var pressedTargetID: NodeID?
  private var pressedActive = false

  public private(set) var hoveredNodeIDs: [NodeID] = []
  private var hoverActions: [NodeID: (Bool) -> Void] = [:]
  private var continuousHoverActions: [NodeID: (HoverPhase) -> Void] = [:]
  private var lastContinuousHoverPoints: [NodeID: CGPoint] = [:]

  /// The node currently in the visual pressed state, if any.
  public var pressedNodeID: NodeID? {
    pressedActive ? pressedTargetID : nil
  }

  /// The node owning the currently active drag gesture, if any.
  public var activeDragNodeID: NodeID? {
    guard let drag = pendingDrag, drag.active else { return nil }
    return drag.nodeID
  }

  /// Whether a long-press recognition is currently pending (waiting for duration).
  public var isLongPressPending: Bool {
    guard let lp = pendingLongPress else { return false }
    return !lp.fired
  }

  public init(configuration: Configuration = Configuration()) {
    self.configuration = configuration
  }

  /// Resets all active gesture, press, tap-window, and hover state.
  public func reset(in root: Element? = nil) {
    releasePressed(in: root)
    if let lp = pendingLongPress, !lp.fired {
      lp.config.onPressingChanged?(false)
    }
    pendingLongPress = nil
    pendingTap = nil
    pendingDrag = nil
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
    _ = collectHitChain(root, point: point, hover: hover, into: &result)
    return result
  }

  /// Evaluates whether a pending long-press has reached its `minimumDuration` at
  /// timestamp `now` and fires its completion if so.
  @discardableResult
  public func checkLongPressTimeout(at now: TimeInterval, in root: Element? = nil) -> Bool {
    guard var lp = pendingLongPress, !lp.fired else { return false }
    guard now - lp.startTime >= lp.config.minimumDuration else { return false }
    lp.fired = true
    pendingLongPress = lp
    pendingTap = nil
    pendingDrag = nil
    releasePressed(in: root)
    lp.config.onEnded()
    lp.config.onPressingChanged?(false)
    return true
  }

  /// Processes a single raw root-coordinate pointer event against the mounted tree.
  @discardableResult
  public func handle(_ event: PointerEvent, in root: Element?) -> Bool {
    switch event.kind {
    case .hover:
      guard let root else {
        clearHover()
        return false
      }
      let chain = hitTest(root, at: event.location, hover: true)
      updateHover(chain, point: event.location)
      return !chain.isEmpty

    case .secondaryDown:
      guard let root else { return false }
      let chain = hitTest(root, at: event.location, hover: false)
      guard let node = chain.first(where: { $0.secondaryAction != nil }) else {
        return false
      }
      let local = CGPoint(
        x: event.location.x - node.frame.minX,
        y: event.location.y - node.frame.minY
      )
      node.secondaryAction?(local)
      return true

    case .cancel:
      let hadActive =
        pressedTargetID != nil || pendingTap != nil || pendingLongPress != nil || pendingDrag != nil
      releasePressed(in: root)
      if let lp = pendingLongPress, !lp.fired {
        lp.config.onPressingChanged?(false)
      }
      pendingLongPress = nil
      pendingTap = nil
      pendingDrag = nil
      lastTap = nil
      return hadActive

    case .down:
      return handleDown(event, in: root)

    case .move:
      return handleMove(event, in: root)

    case .up:
      return handleUp(event, in: root)
    }
  }

  // MARK: - Event Handlers

  private func handleDown(_ event: PointerEvent, in root: Element?) -> Bool {
    // Clear any stale in-flight gesture from a previous pointer sequence.
    releasePressed(in: root)
    if let lp = pendingLongPress, !lp.fired {
      lp.config.onPressingChanged?(false)
    }
    pendingLongPress = nil
    pendingTap = nil
    pendingDrag = nil

    guard let root else { return false }
    let chain = hitTest(root, at: event.location, hover: false)
    guard !chain.isEmpty else {
      lastTap = nil
      return false
    }

    // 1. Identify tap & double-tap targets.
    let highPriorityTap = chain.reversed().first(where: { $0.highPriorityAction != nil })
    let standardTap = chain.first(where: { $0.action != nil || $0.tapLocationAction != nil })
    let primaryTapNode = highPriorityTap ?? standardTap
    let isHighPriorityTap = highPriorityTap != nil
    let simultaneousTapIDs = chain.filter { !$0.simultaneousActions.isEmpty }.map(\.id)
    let doubleTapNode = chain.first(where: {
      $0.doubleTapAction != nil || $0.doubleTapLocationAction != nil
    })

    // 2. Identify drag target (captures fixed root start & frozen initial node origin).
    let simDragIDs = chain.filter { !$0.simultaneousDragActions.isEmpty }.map(\.id)
    if let highDrag = chain.reversed().first(where: { $0.highPriorityDragAction != nil }) {
      let minDist = highDrag.highPriorityDragMinimumDistance
      pendingDrag = PendingDrag(
        nodeID: highDrag.id,
        isHighPriority: true,
        simultaneousIDs: simDragIDs,
        startRoot: event.location,
        initialNodeOrigin: highDrag.frame.origin,
        minimumDistance: minDist,
        active: minDist <= 0
      )
    } else if let dragNode = chain.first(where: { $0.dragAction != nil }) {
      let minDist = dragNode.dragMinimumDistance
      pendingDrag = PendingDrag(
        nodeID: dragNode.id,
        isHighPriority: false,
        simultaneousIDs: simDragIDs,
        startRoot: event.location,
        initialNodeOrigin: dragNode.frame.origin,
        minimumDistance: minDist,
        active: minDist <= 0
      )
    } else if let firstSimID = simDragIDs.first, let simNode = find(firstSimID, in: root) {
      pendingDrag = PendingDrag(
        nodeID: simNode.id,
        isHighPriority: false,
        simultaneousIDs: simDragIDs,
        startRoot: event.location,
        initialNodeOrigin: simNode.frame.origin,
        minimumDistance: 0,
        active: true
      )
    }

    // 3. Identify long-press target.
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
        _ = checkLongPressTimeout(at: event.timestamp, in: root)
        return true
      }
    }

    // 4. Pressed state for custom-styled tappable nodes.
    let pressNode = chain.first(where: { $0.pressedAction != nil }) ?? primaryTapNode
    let hasImmediateDrag = pendingDrag?.active == true
    if !hasImmediateDrag, let pressNode, pressNode.props.enabled {
      pressedTargetID = pressNode.id
      pressedActive = true
      pressNode.pressedAction?(true)
      onPressedChange?(pressNode.id, true)
    }

    // 5. Immediate activation (`activatesOnPress`, e.g., sidebar navigation items).
    var activatedOnPress = false
    if !hasImmediateDrag,
      pendingLongPress == nil,
      doubleTapNode == nil,
      let primaryTapNode,
      primaryTapNode.props.activatesOnPress
    {
      activatedOnPress = true
      if isHighPriorityTap, let high = primaryTapNode.highPriorityAction {
        high()
      } else if let locAction = primaryTapNode.tapLocationAction {
        locAction(
          CGPoint(
            x: event.location.x - primaryTapNode.frame.minX,
            y: event.location.y - primaryTapNode.frame.minY
          )
        )
      } else {
        primaryTapNode.action?()
      }
    }

    if !hasImmediateDrag
      && (primaryTapNode != nil || !simultaneousTapIDs.isEmpty || doubleTapNode != nil)
    {
      pendingTap = PendingTap(
        targetID: primaryTapNode?.id,
        isHighPriority: isHighPriorityTap,
        simultaneousIDs: simultaneousTapIDs,
        doubleTapTargetID: doubleTapNode?.id,
        activatedOnPress: activatedOnPress
      )
    }

    // 6. If drag has minimumDistance <= 0, emit initial changed immediately.
    if let drag = pendingDrag, drag.active {
      pendingTap = nil
      releasePressed(in: root)
      emitDrag(drag, point: event.location, timestamp: event.timestamp, ended: false, in: root)
      return true
    }

    return pendingTap != nil || pendingLongPress != nil || pendingDrag != nil || pressedTargetID != nil
  }

  private func handleMove(_ event: PointerEvent, in root: Element?) -> Bool {
    var handled = false

    // 1. Update pending long-press: cancel on exceeding maximumDistance or fire on duration.
    if let lp = pendingLongPress, !lp.fired {
      let moved = hypot(
        event.location.x - lp.startLocation.x,
        event.location.y - lp.startLocation.y
      )
      if moved > lp.config.maximumDistance {
        pendingLongPress = nil
        lp.config.onPressingChanged?(false)
      } else if event.timestamp - lp.startTime >= lp.config.minimumDuration {
        if checkLongPressTimeout(at: event.timestamp, in: root) {
          return true
        }
      }
    }

    // 2. Drag activation & root-relative movement (immune to target widget moving).
    if var drag = pendingDrag {
      if !drag.active {
        let distance = hypot(
          event.location.x - drag.startRoot.x,
          event.location.y - drag.startRoot.y
        )
        if distance >= drag.minimumDistance {
          drag.active = true
          pendingDrag = drag
          pendingTap = nil
          lastTap = nil
          releasePressed(in: root)
          if let lp = pendingLongPress, !lp.fired {
            pendingLongPress = nil
            lp.config.onPressingChanged?(false)
          }
        }
      }
      if drag.active {
        emitDrag(drag, point: event.location, timestamp: event.timestamp, ended: false, in: root)
        return true
      }
    }

    // 3. Track pressed state while pointer moves in/out of the captured tappable node.
    if let pressID = pressedTargetID {
      let inside = isPoint(event.location, insideTarget: pressID, in: root)
      if inside != pressedActive {
        pressedActive = inside
        if let node = find(pressID, in: root) {
          node.pressedAction?(inside && node.props.enabled)
        }
        onPressedChange?(pressID, inside)
      }
      handled = true
    }

    return handled
  }

  private func handleUp(_ event: PointerEvent, in root: Element?) -> Bool {
    // 1. Always release pressed state on pointer up.
    releasePressed(in: root)

    // 2. Finalize active drag first.
    if let drag = pendingDrag {
      pendingDrag = nil
      if drag.active {
        pendingTap = nil
        if let lp = pendingLongPress, !lp.fired {
          pendingLongPress = nil
          lp.config.onPressingChanged?(false)
        } else {
          pendingLongPress = nil
        }
        emitDrag(drag, point: event.location, timestamp: event.timestamp, ended: true, in: root)
        return true
      }
    }

    // 3. Finalize pending long-press.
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

    // 4. Arbitrate double-tap and single-tap.
    guard let tap = pendingTap else { return false }
    pendingTap = nil

    guard let root else { return false }
    let upChain = hitTest(root, at: event.location, hover: false)

    // Check double-tap window if a double-tap target was hit on both down and up.
    if let doubleID = tap.doubleTapTargetID,
      upChain.contains(where: { $0.id == doubleID }),
      let doubleNode = find(doubleID, in: root)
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
          x: event.location.x - doubleNode.frame.minX,
          y: event.location.y - doubleNode.frame.minY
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
    if !tap.activatedOnPress,
      let targetID = tap.targetID,
      upChain.contains(where: { $0.id == targetID }),
      let node = find(targetID, in: root),
      node.props.enabled, node.props.visible, node.props.hitTesting
    {
      if tap.isHighPriority, let highAction = node.highPriorityAction {
        highAction()
      } else if let locAction = node.tapLocationAction {
        locAction(
          CGPoint(
            x: event.location.x - node.frame.minX,
            y: event.location.y - node.frame.minY
          )
        )
      } else {
        node.action?()
      }
      handledTap = true
    }

    for simID in tap.simultaneousIDs where upChain.contains(where: { $0.id == simID }) {
      if let simNode = find(simID, in: root),
        simNode.props.enabled, simNode.props.visible, simNode.props.hitTesting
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

  private func emitDrag(
    _ drag: PendingDrag,
    point: Point,
    timestamp: TimeInterval,
    ended: Bool,
    in root: Element?
  ) {
    // Translation and start/current positions are computed strictly from the
    // root-coordinate pointer and the frozen initial node origin captured at
    // pointer down, preventing feedback jitter when the dragged widget moves.
    let translation = CGSize(
      width: point.x - drag.startRoot.x,
      height: point.y - drag.startRoot.y
    )
    let startLocal = CGPoint(
      x: drag.startRoot.x - drag.initialNodeOrigin.x,
      y: drag.startRoot.y - drag.initialNodeOrigin.y
    )
    let currentLocal = CGPoint(
      x: point.x - drag.initialNodeOrigin.x,
      y: point.y - drag.initialNodeOrigin.y
    )
    let value = DragGesture.Value(
      location: currentLocal,
      startLocation: startLocal,
      translation: translation,
      time: Date(timeIntervalSinceReferenceDate: timestamp)
    )

    if let node = find(drag.nodeID, in: root) {
      if drag.isHighPriority {
        node.highPriorityDragAction?(value, ended)
      } else {
        node.dragAction?(value, ended)
      }
    }
    for simID in drag.simultaneousIDs {
      if let simNode = find(simID, in: root) {
        for handler in simNode.simultaneousDragActions {
          handler(value, ended)
        }
      }
    }
  }

  private func releasePressed(in root: Element?) {
    guard let id = pressedTargetID else { return }
    let wasPressed = pressedActive
    pressedTargetID = nil
    pressedActive = false
    if wasPressed {
      find(id, in: root)?.pressedAction?(false)
      onPressedChange?(id, false)
    }
  }

  private func isPoint(_ point: Point, insideTarget targetID: NodeID, in root: Element?) -> Bool {
    guard let root else { return false }
    let chain = hitTest(root, at: point, hover: false)
    return chain.contains(where: { $0.id == targetID })
  }

  private func updateHover(_ chain: [Element], point: Point?) {
    let ids = chain.map(\.id)
    if hoveredNodeIDs != ids {
      let previous = Set(hoveredNodeIDs)
      let next = Set(ids)
      let old = hoveredNodeIDs
      hoveredNodeIDs = ids
      for id in old where !next.contains(id) {
        hoverActions.removeValue(forKey: id)?(false)
        lastContinuousHoverPoints.removeValue(forKey: id)
        continuousHoverActions.removeValue(forKey: id)?(.ended)
      }
      for node in chain where !previous.contains(node.id) {
        if let action = node.hoverAction {
          hoverActions[node.id] = action
          action(true)
        }
      }
    }
    if let point {
      for node in chain {
        guard let cont = node.continuousHoverAction else { continue }
        let reported = node.continuousHoverGlobal
          ? CGPoint(x: point.x, y: point.y)
          : CGPoint(x: point.x - node.frame.minX, y: point.y - node.frame.minY)
        if lastContinuousHoverPoints[node.id] != reported {
          lastContinuousHoverPoints[node.id] = reported
          continuousHoverActions[node.id] = cont
          cont(.active(reported))
        }
      }
    }
  }

  private func find(_ id: NodeID, in node: Element?) -> Element? {
    guard let node else { return nil }
    if node.id == id { return node }
    for child in node.children {
      if let found = find(id, in: child) { return found }
    }
    return nil
  }

  private func collectHitChain(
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

    if interactive || (!hover && painted) {
      result.append(node)
      return true
    }
    return false
  }
}
