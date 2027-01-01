
enum NativeNodeKey: Hashable {
  case explicit(AnyHashable)
  case structural(NativeNodeKind, Int)
}

private struct LayerChildKey: Hashable {
  let parent: AnyHashable
  let isLayer: Bool
  let index: Int
}

/// Bitmask summarizing side-effecting or context-sensitive descendants so
/// coalescing and reconciliation can safely short-circuit clean subtrees in O(1).
struct NativeSubtreeFlags: OptionSet, Hashable {
  let rawValue: UInt16

  static let hasPresentation = NativeSubtreeFlags(rawValue: 1 << 0)
  static let hasGeometry = NativeSubtreeFlags(rawValue: 1 << 1)
  static let hasAnchorToken = NativeSubtreeFlags(rawValue: 1 << 2)
  static let hasScrollTarget = NativeSubtreeFlags(rawValue: 1 << 3)
  static let hasHostedView = NativeSubtreeFlags(rawValue: 1 << 4)
  static let hasVirtualList = NativeSubtreeFlags(rawValue: 1 << 5)
  static let hasSubtreeOpacity = NativeSubtreeFlags(rawValue: 1 << 6)
  static let metadataFinalized = NativeSubtreeFlags(rawValue: 1 << 7)
  static let opacityNormalized = NativeSubtreeFlags(rawValue: 1 << 8)
}

/// Intermediate coalesced node ready for structural diffing against the
/// persistent native node arena.
struct CoalescedNativeNode {
  // A flattened node may appear in the snapshots of several nested layout
  // wrappers. Share the two large payloads until a parent changes one of them.
  @propertyWrapper
  struct Shared<Value> {
    private final class Box {
      var value: Value
      init(_ value: Value) { self.value = value }
    }
    private var box: Box
    init(wrappedValue: Value) { box = Box(wrappedValue) }
    var wrappedValue: Value {
      _read { yield box.value }
      _modify {
        if !isKnownUniquelyReferenced(&box) { box = Box(box.value) }
        yield &box.value
      }
    }
  }

  var kind: NativeNodeKind
  var key: NativeNodeKey
  var explicitID: AnyHashable?
  @Shared var props: NativeNodeProps
  var children: [CoalescedNativeNode]
  @Shared var handlers: NativeNodeHandlers
  var virtualListSource: NativeVirtualListSource?
  var hostedAdapter: AnyObject? = nil
  var anchorToken: AnyHashable? = nil
  var popupAnchorToken: AnyHashable? = nil
  var geometryKey: AnyHashable? = nil
  var scrollTarget: ScrollTarget? = nil
  var completeScrollTarget: (() -> Void)? = nil
  var scrollTargetBox: ScrollTargetBox? = nil
  var coalescedToken: UInt64 = 0
  var subtreeFlags: NativeSubtreeFlags = []
  var subtreeColorSchemeOverride: ColorScheme? = nil
  /// Source `Element.id` (for O(1) color-only animation fast path).
  var sourceElementID: NodeID = NodeID(rawValue: 0)
  /// True when this `.path` node was lowered from a vector `.image` (SF Symbol / SVG).
  var isVectorImagePath: Bool = false
  /// Parent-local frame computed by ``LayoutEngine``.
  var frame: Rect? = nil
  /// Explicit content canvas size for `.scrollView` nodes.
  var scrollContentSize: Size? = nil
  /// Stable pre-zIndex structural slot index when sibling paint order is z-sorted.
  var structuralIndexOverride: Int? = nil
}

/// Latest live Swift closures bound to a retained native node.
struct NativeNodeHandlers {
  var action: (() -> Void)?
  var highPriorityAction: (() -> Void)? = nil
  var simultaneousActions: [() -> Void] = []
  var tapLocationAction: ((CGPoint) -> Void)? = nil
  var doubleTapAction: (() -> Void)?
  var doubleTapLocationAction: ((CGPoint) -> Void)? = nil
  var hoverAction: ((Bool) -> Void)?
  var continuousHoverAction: ((HoverPhase) -> Void)? = nil
  var continuousHoverGlobal: Bool = false
  var secondaryAction: ((Point) -> Void)?
  var dragAction: ((DragGesture.Value, Bool) -> Void)?
  var dragMinimumDistance: Double = 10
  var dragUsesGlobalCoordinates: Bool = false
  var dragNamedCoordinateSpace: AnyHashable? = nil
  var highPriorityDragAction: ((DragGesture.Value, Bool) -> Void)? = nil
  var highPriorityDragMinimumDistance: Double = 10
  var highPriorityDragUsesGlobalCoordinates: Bool = false
  var highPriorityDragNamedCoordinateSpace: AnyHashable? = nil
  var simultaneousDragActions: [(DragGesture.Value, Bool) -> Void] = []
  var simultaneousDragUsesGlobalCoordinates: [Bool] = []
  var simultaneousDragNamedCoordinateSpaces: [AnyHashable?] = []
  var dragSource: Element.DragSourceConfig? = nil
  var dropTargets: [Element.DropTargetConfig] = []
  var dragSessionUpdatedAction: ((DragSession) -> Void)? = nil
  var dropSessionUpdatedAction: ((DropSession) -> Void)? = nil
  var namedOrigins: [AnyHashable: Point] = [:]
  var magnifyAction: Element.MagnifyConfig? = nil
  var highPriorityMagnifyAction: Element.MagnifyConfig? = nil
  var simultaneousMagnifyActions: [Element.MagnifyConfig] = []
  var longPressAction: Element.LongPressConfig? = nil
  var pressedAction: ((Bool) -> Void)? = nil
  var textAction: ((String) -> Void)?
  var boolAction: ((Bool) -> Void)?
  var doubleAction: ((Double, Bool) -> Void)?
  var intAction: ((Int) -> Void)?
  var keyAction: ((KeyPress) -> KeyPress.Result)?
  var focusAction: ((Bool) -> Void)? = nil
  var submitAction: (() -> Void)?
  var dismissAction: (() -> Void)? = nil
  var scrollGeometryHandlers: [(ScrollGeometry) -> Void] = []
  var linkActions: [Int: () -> Void] = [:]

  mutating func mergeOuter(_ outer: NativeNodeHandlers) {
    if action == nil { action = outer.action }
    if highPriorityAction == nil { highPriorityAction = outer.highPriorityAction }
    if !outer.simultaneousActions.isEmpty {
      simultaneousActions.append(contentsOf: outer.simultaneousActions)
    }
    if tapLocationAction == nil { tapLocationAction = outer.tapLocationAction }
    if doubleTapAction == nil { doubleTapAction = outer.doubleTapAction }
    if doubleTapLocationAction == nil { doubleTapLocationAction = outer.doubleTapLocationAction }
    if let outerHover = outer.hoverAction {
      if let innerHover = hoverAction {
        hoverAction = { hovered in
          innerHover(hovered)
          outerHover(hovered)
        }
      } else {
        hoverAction = outerHover
      }
    }
    if continuousHoverAction == nil {
      continuousHoverAction = outer.continuousHoverAction
      continuousHoverGlobal = outer.continuousHoverGlobal
    }
    if secondaryAction == nil { secondaryAction = outer.secondaryAction }
    if dragAction == nil {
      dragAction = outer.dragAction
      dragMinimumDistance = outer.dragMinimumDistance
      dragUsesGlobalCoordinates = outer.dragUsesGlobalCoordinates
      dragNamedCoordinateSpace = outer.dragNamedCoordinateSpace
    }
    if highPriorityDragAction == nil {
      highPriorityDragAction = outer.highPriorityDragAction
      highPriorityDragMinimumDistance = outer.highPriorityDragMinimumDistance
      highPriorityDragUsesGlobalCoordinates = outer.highPriorityDragUsesGlobalCoordinates
      highPriorityDragNamedCoordinateSpace = outer.highPriorityDragNamedCoordinateSpace
    }
    if !outer.simultaneousDragActions.isEmpty {
      simultaneousDragActions.append(contentsOf: outer.simultaneousDragActions)
      simultaneousDragUsesGlobalCoordinates.append(
        contentsOf: outer.simultaneousDragUsesGlobalCoordinates)
      simultaneousDragNamedCoordinateSpaces.append(
        contentsOf: outer.simultaneousDragNamedCoordinateSpaces)
    }
    if dragSource == nil { dragSource = outer.dragSource }
    if !outer.dropTargets.isEmpty {
      dropTargets.append(contentsOf: outer.dropTargets)
    }
    if let outerDragSession = outer.dragSessionUpdatedAction {
      if let innerDragSession = dragSessionUpdatedAction {
        dragSessionUpdatedAction = { session in
          innerDragSession(session)
          outerDragSession(session)
        }
      } else {
        dragSessionUpdatedAction = outerDragSession
      }
    }
    if let outerDropSession = outer.dropSessionUpdatedAction {
      if let innerDropSession = dropSessionUpdatedAction {
        dropSessionUpdatedAction = { session in
          innerDropSession(session)
          outerDropSession(session)
        }
      } else {
        dropSessionUpdatedAction = outerDropSession
      }
    }
    if namedOrigins.isEmpty { namedOrigins = outer.namedOrigins }
    if magnifyAction == nil { magnifyAction = outer.magnifyAction }
    if highPriorityMagnifyAction == nil { highPriorityMagnifyAction = outer.highPriorityMagnifyAction }
    if !outer.simultaneousMagnifyActions.isEmpty {
      simultaneousMagnifyActions.append(contentsOf: outer.simultaneousMagnifyActions)
    }
    if longPressAction == nil { longPressAction = outer.longPressAction }
    if pressedAction == nil { pressedAction = outer.pressedAction }
    if textAction == nil { textAction = outer.textAction }
    if boolAction == nil { boolAction = outer.boolAction }
    if doubleAction == nil { doubleAction = outer.doubleAction }
    if intAction == nil { intAction = outer.intAction }
    if submitAction == nil { submitAction = outer.submitAction }
    if let outerFocus = outer.focusAction {
      if let innerFocus = focusAction {
        focusAction = { focused in
          innerFocus(focused)
          outerFocus(focused)
        }
      } else {
        focusAction = outerFocus
      }
    }
    if dismissAction == nil { dismissAction = outer.dismissAction }
    if !outer.scrollGeometryHandlers.isEmpty {
      scrollGeometryHandlers.append(contentsOf: outer.scrollGeometryHandlers)
    }
    if linkActions.isEmpty && !outer.linkActions.isEmpty {
      linkActions = outer.linkActions
    }
    if let outerKey = outer.keyAction {
      if let innerKey = keyAction {
        keyAction = { press in
          if innerKey(press) == .handled { return .handled }
          return outerKey(press)
        }
      } else {
        keyAction = outerKey
      }
    }
  }
}

/// Lowers an `Element` tree already laid out by ``LayoutEngine`` into the minimal
/// retained native node model (`.container` / `.scrollView` / `.virtualList` plus
/// interactive and graphic leaves), positioned strictly via parent-local `frame`
/// rects and explicit `scrollContentSize`.
enum NativeNodeCoalescer {
  /// Bounded two-generation cache for scaled vector glyphs (SF Symbols / SVGs)
  /// so repeated frames avoid recomputing vector path transforms.
  final class CoalesceCache {
    struct VectorKey: Hashable {
      let path: String
      let widthMilli: Int
      let heightMilli: Int
      let weightMilli: Int
    }

    struct ScaledVector {
      let commands: [Double]
      let strokeWidth: Double
    }

    private struct CachedSubtree {
      let localXMilli: Int
      let localYMilli: Int
      let widthMilli: Int
      let heightMilli: Int
      let colorScheme: ColorScheme
      let usesNativeMenuPicker: Bool
      let truncationMode: Text.TruncationMode
      let nodes: [CoalescedNativeNode]

      func matches(
        localXMilli: Int,
        localYMilli: Int,
        widthMilli: Int,
        heightMilli: Int,
        colorScheme: ColorScheme,
        usesNativeMenuPicker: Bool,
        truncationMode: Text.TruncationMode
      ) -> Bool {
        self.localXMilli == localXMilli
          && self.localYMilli == localYMilli
          && self.widthMilli == widthMilli
          && self.heightMilli == heightMilli
          && self.colorScheme == colorScheme
          && self.usesNativeMenuPicker == usesNativeMenuPicker
          && self.truncationMode == truncationMode
      }
    }

    private static let subtreeGenerationLimit = 2048

    private let vectorStore: TwoGenerationCache<VectorKey, ScaledVector>
    private let ownsVectorStore: Bool
    private var previousSubtrees: [NodeID: CachedSubtree] = [:]
    private var currentSubtrees: [NodeID: CachedSubtree] = [:]
    private var nextToken: UInt64 = 1
    var isRootSubtreeCacheActive = false

    init() {
      vectorStore = TwoGenerationCache<VectorKey, ScaledVector>(generationLimit: 512)
      ownsVectorStore = true
    }

    init(sharingVectorCacheFrom parent: CoalesceCache) {
      vectorStore = parent.vectorStore
      ownsVectorStore = false
    }

    func beginRootPass() {
      isRootSubtreeCacheActive = true
    }

    func endRootPass() {
      isRootSubtreeCacheActive = false
    }

    func allocateToken() -> UInt64 {
      defer { nextToken &+= 1 }
      return nextToken
    }

    func lookupSubtree(
      elementID: NodeID,
      localFrame: Rect,
      colorScheme: ColorScheme,
      usesNativeMenuPicker: Bool,
      truncationMode: Text.TruncationMode = .tail
    ) -> [CoalescedNativeNode]? {
      guard isRootSubtreeCacheActive, elementID.rawValue != 0 else { return nil }
      let xMilli = Int((localFrame.minX * 1000).rounded())
      let yMilli = Int((localFrame.minY * 1000).rounded())
      let wMilli = Int((localFrame.width * 1000).rounded())
      let hMilli = Int((localFrame.height * 1000).rounded())
      if let hit = currentSubtrees[elementID] {
        guard hit.matches(
          localXMilli: xMilli,
          localYMilli: yMilli,
          widthMilli: wMilli,
          heightMilli: hMilli,
          colorScheme: colorScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: truncationMode
        ) else {
          return nil
        }
        return hit.nodes
      }
      guard let hit = previousSubtrees[elementID],
        hit.matches(
          localXMilli: xMilli,
          localYMilli: yMilli,
          widthMilli: wMilli,
          heightMilli: hMilli,
          colorScheme: colorScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: truncationMode
        )
      else {
        return nil
      }
      previousSubtrees.removeValue(forKey: elementID)
      if currentSubtrees.count >= Self.subtreeGenerationLimit {
        previousSubtrees = currentSubtrees
        currentSubtrees = [:]
      }
      currentSubtrees[elementID] = hit
      return hit.nodes
    }

    func storeSubtree(
      _ nodes: [CoalescedNativeNode],
      elementID: NodeID,
      localFrame: Rect,
      colorScheme: ColorScheme,
      usesNativeMenuPicker: Bool,
      truncationMode: Text.TruncationMode = .tail
    ) {
      guard isRootSubtreeCacheActive, elementID.rawValue != 0 else { return }
      if currentSubtrees.count >= Self.subtreeGenerationLimit && currentSubtrees[elementID] == nil {
        previousSubtrees = currentSubtrees
        currentSubtrees = [:]
      }
      previousSubtrees.removeValue(forKey: elementID)
      currentSubtrees[elementID] = CachedSubtree(
        localXMilli: Int((localFrame.minX * 1000).rounded()),
        localYMilli: Int((localFrame.minY * 1000).rounded()),
        widthMilli: Int((localFrame.width * 1000).rounded()),
        heightMilli: Int((localFrame.height * 1000).rounded()),
        colorScheme: colorScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: truncationMode,
        nodes: nodes
      )
    }

    func removeSubtree(elementID: NodeID) {
      guard elementID.rawValue != 0 else { return }
      currentSubtrees.removeValue(forKey: elementID)
      previousSubtrees.removeValue(forKey: elementID)
    }

    func lookupVector(path: String, width: Double, height: Double, weightScale: Double) -> ScaledVector? {
      let key = VectorKey(
        path: path,
        widthMilli: Int((width * 1000).rounded()),
        heightMilli: Int((height * 1000).rounded()),
        weightMilli: Int((weightScale * 1000).rounded())
      )
      return vectorStore.value(forKey: key)
    }

    func insertVector(
      _ value: ScaledVector,
      path: String,
      width: Double,
      height: Double,
      weightScale: Double
    ) {
      let key = VectorKey(
        path: path,
        widthMilli: Int((width * 1000).rounded()),
        heightMilli: Int((height * 1000).rounded()),
        weightMilli: Int((weightScale * 1000).rounded())
      )
      vectorStore.setValue(value, forKey: key)
    }

    func invalidateSubtrees() {
      previousSubtrees.removeAll(keepingCapacity: true)
      currentSubtrees.removeAll(keepingCapacity: true)
    }

    func removeAll() {
      if ownsVectorStore {
        vectorStore.removeAll(keepingCapacity: true)
      }
      previousSubtrees.removeAll(keepingCapacity: false)
      currentSubtrees.removeAll(keepingCapacity: false)
      isRootSubtreeCacheActive = false
    }
  }

  struct CoalesceResult {
    var root: CoalescedNativeNode
    var overlays: [CoalescedNativeNode]
  }

  /// Coalesces an `Element` tree already laid out by ``LayoutEngine`` into the
  /// minimal Layer 2 node model.
  static func coalesceEngineLayoutRoot(
    _ element: Element,
    viewportSize: Size = Size(width: 800, height: 600),
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme,
    usesNativeMenuPicker: Bool = true,
    cache: CoalesceCache? = nil
  ) -> CoalesceResult {
    cache?.beginRootPass()
    defer { cache?.endRootPass() }
    var hoistedOverlays: [CoalescedNativeNode] = []
    var root = coalesceEngineRootNode(
      element,
      parentOrigin: .zero,
      viewportSize: viewportSize,
      colorScheme: colorScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      cache: cache,
      hoistedOverlays: &hoistedOverlays
    )
    finalizeSubtreeMetadata(&root)
    normalizeRelativeOpacity(&root)
    for i in hoistedOverlays.indices {
      finalizeSubtreeMetadata(&hoistedOverlays[i])
      normalizeRelativeOpacity(&hoistedOverlays[i])
    }
    return CoalesceResult(root: root, overlays: hoistedOverlays)
  }

  /// Coalesces a single `VirtualList` row laid out by ``LayoutEngine`` into an
  /// absolute-positioning slot root `.container` of exact `slotSize`.
  static func coalesceEngineLayoutVirtualRow(
    _ element: Element,
    slotSize: Size,
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme,
    usesNativeMenuPicker: Bool = true,
    cache: CoalesceCache? = nil
  ) -> CoalescedNativeNode {
    let startedCachePass = cache != nil && !cache!.isRootSubtreeCacheActive
    if startedCachePass {
      cache?.beginRootPass()
    }
    defer {
      if startedCachePass {
        cache?.endRootPass()
      }
    }
    var hoistedOverlays: [CoalescedNativeNode] = []
    let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme
    let effectiveTruncationMode = element.props.truncationMode
    let slotFrame = Rect(origin: .zero, size: slotSize)

    if isEngineLayoutContainerKind(element.kind) && element.props.semanticControl == nil {
      var children: [CoalescedNativeNode] = []
      collectEngineChildren(
        of: element,
        parentOrigin: element.frame.origin,
        viewportSize: slotSize,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: effectiveTruncationMode,
        cache: cache,
        ancestorReusesLayout: element.reusesLayout && !element.hasLayoutAnimation && !element.hasPresentation,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .container,
        frame: slotFrame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      applyHandlerFlags(handlers, onto: &props)
      var slotRoot = CoalescedNativeNode(
        kind: .container,
        key: .structural(.container, 0),
        explicitID: nil,
        props: props,
        children: children,
        handlers: handlers,
        virtualListSource: nil,
        frame: slotFrame
      )
      finalizeSubtreeMetadata(&slotRoot)
      normalizeRelativeOpacity(&slotRoot)
      return slotRoot
    }

    var children: [CoalescedNativeNode] = []
    emitEngineElement(
      element,
      parentOrigin: element.frame.origin,
      viewportSize: slotSize,
      colorScheme: effectiveScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      cache: cache,
      hoistedOverlays: &hoistedOverlays,
      into: &children
    )
    if var single = children.first, children.count == 1 {
      single.key = .structural(single.kind, 0)
      single.frame = slotFrame
      finalizeSubtreeMetadata(&single)
      normalizeRelativeOpacity(&single)
      return single
    }
    assignFlattenedKeys(&children)
    var slotRoot = CoalescedNativeNode(
      kind: .container,
      key: .structural(.container, 0),
      explicitID: nil,
      props: NativeNodeProps(),
      children: children,
      handlers: NativeNodeHandlers(),
      virtualListSource: nil,
      frame: slotFrame
    )
    finalizeSubtreeMetadata(&slotRoot)
    normalizeRelativeOpacity(&slotRoot)
    return slotRoot
  }

  /// Converts cumulative opacities produced by `resolveEnvironment` into local
  /// per-node opacities for native scene graphs where parent and child opacity
  /// composite multiplicatively.
  @discardableResult
  static func normalizeRelativeOpacity(
    _ node: inout CoalescedNativeNode,
    ancestorOpacity: Double = 1.0
  ) -> Bool {
    if ancestorOpacity >= 0.9999 {
      if node.subtreeFlags.contains(.opacityNormalized)
        || !node.subtreeFlags.contains(.hasSubtreeOpacity)
      {
        return false
      }
    }
    let cumulative = max(0.0, min(1.0, node.props.opacity))
    let local: Double = ancestorOpacity > 1e-6
      ? max(0.0, min(1.0, cumulative / ancestorOpacity))
      : 1.0
    let snapped = abs(local - 1.0) < 1e-4 ? 1.0 : local
    var mutated = false
    if abs(node.props.opacity - snapped) > 1e-6 {
      node.props.opacity = snapped
      mutated = true
    }
    let nextAncestor = ancestorOpacity * snapped
    if nextAncestor < 0.9999 || node.subtreeFlags.contains(.hasSubtreeOpacity) {
      for i in node.children.indices {
        if normalizeRelativeOpacity(&node.children[i], ancestorOpacity: nextAncestor) {
          mutated = true
        }
      }
    }
    if ancestorOpacity >= 0.9999 {
      node.subtreeFlags.insert(.opacityNormalized)
    }
    if mutated {
      node.coalescedToken = 0
    }
    return mutated
  }

  private static func finalizeSubtreeMetadata(_ node: inout CoalescedNativeNode) {
    if node.coalescedToken != 0 || node.subtreeFlags.contains(.metadataFinalized) { return }
    var flags = node.subtreeFlags
    if node.anchorToken != nil || node.popupAnchorToken != nil {
      flags.insert(.hasAnchorToken)
    }
    if node.scrollTarget != nil {
      flags.insert(.hasScrollTarget)
    }
    if node.kind == .hostedView {
      flags.insert(.hasHostedView)
    }
    if node.kind == .virtualList {
      flags.insert(.hasVirtualList)
    }
    if node.props.opacity < 0.9999 {
      flags.insert(.hasSubtreeOpacity)
    }
    var scheme = node.props.colorSchemeOverride
    for i in node.children.indices {
      finalizeSubtreeMetadata(&node.children[i])
      flags.formUnion(
        node.children[i].subtreeFlags.subtracting([.metadataFinalized, .opacityNormalized])
      )
      if scheme == nil, let childScheme = node.children[i].subtreeColorSchemeOverride {
        scheme = childScheme
      }
    }
    flags.insert(.metadataFinalized)
    node.subtreeFlags = flags
    node.subtreeColorSchemeOverride = scheme
  }

  private static func wrapActionsWithDismiss(_ el: inout Element, dismiss: @escaping () -> Void) {
    if let action = el.action {
      el.action = {
        action()
        dismiss()
      }
    }
    for i in el.children.indices {
      wrapActionsWithDismiss(&el.children[i], dismiss: dismiss)
    }
  }

  private static func isEngineLayoutContainerKind(_ kind: ElementKind) -> Bool {
    switch kind {
    case .container, .zStack, .grid, .padding, .frame, .layer, .fragment, .customLayout, .geometry:
      return true
    default:
      return false
    }
  }

  private static func needsEngineContainerNode(_ element: Element) -> Bool {
    let p = element.props
    // `resolveEnvironment` already propagates effective `enabled` state to every
    // descendant leaf and interactive/styled node, so pure layout wrappers do not
    // need a native container solely for `!p.enabled`. Keeping disabled layout
    // wrappers flat preserves direct sibling paint order (critical on Win32 where
    // an isolated single-child background CanvasView cannot see overlapping siblings
    // above its wrapper and gets promoted to a WS_EX_LAYERED surface) and avoids
    // tearing down wrapper nodes when `.disabled(...)` toggles.
    if p.background != nil || p.borderWidth > 0 || p.cornerRadius > 0 || !p.shadows.isEmpty
      || p.opacity < 0.9999 || p.clipped || p.isGlassSurface || p.alphaMaskGradient != nil
      || element.alphaMaskBuilder != nil
      || p.scaleX != 1 || p.scaleY != 1 || p.rotation != 0
      || !p.visible || !p.hitTesting || p.colorSchemeOverride != nil
    {
      return true
    }
    if element.action != nil || element.highPriorityAction != nil
      || !element.simultaneousActions.isEmpty
      || element.tapLocationAction != nil || element.doubleTapAction != nil
      || element.doubleTapLocationAction != nil || element.hoverAction != nil
      || element.continuousHoverAction != nil || element.secondaryAction != nil
      || element.dragAction != nil || element.highPriorityDragAction != nil
      || !element.simultaneousDragActions.isEmpty || element.longPressAction != nil
      || element.dragSource != nil || !element.dropTargets.isEmpty
      || element.dragSessionUpdatedAction != nil || element.dropSessionUpdatedAction != nil
      || element.keyAction != nil || element.focusAction != nil
      || element.submitAction != nil || element.pressedAction != nil
      || p.focusable || p.focusRequested || p.keyboardShortcut != nil
      || !p.accessibilityLabel.isEmpty || !p.help.isEmpty
    {
      return true
    }
    if let semantic = p.semanticControl, semantic.usesComposedContent,
      semantic.kind == "progressLinear" || semantic.kind == "progressCircular"
    {
      return true
    }
    if element.explicitID != nil && element.children.count != 1 {
      // Flattening a bare `.layer` (e.g. `ForEach { Tooltip { Button } }`) avoids
      // wrapping out-of-bounds `.overlay` / `.background` children inside a tight
      // anchor-sized container; stable explicit keys are assigned in collectEngineChildren.
      if element.kind == .layer && element.children.count == 2 {
        return false
      }
      return true
    }
    return false
  }

  private static func localFrame(_ rect: Rect, relativeTo parentOrigin: Point) -> Rect {
    Rect(
      x: rect.minX - parentOrigin.x,
      y: rect.minY - parentOrigin.y,
      width: rect.width,
      height: rect.height
    )
  }

  private static func applyHandlerFlags(
    _ handlers: NativeNodeHandlers,
    onto props: inout NativeNodeProps
  ) {
    props.hasTapAction =
      handlers.action != nil || handlers.highPriorityAction != nil
      || !handlers.simultaneousActions.isEmpty || handlers.tapLocationAction != nil
    props.hasDoubleTapAction =
      handlers.doubleTapAction != nil || handlers.doubleTapLocationAction != nil
    props.hasHoverAction =
      handlers.hoverAction != nil || handlers.continuousHoverAction != nil
    props.hasSecondaryAction = handlers.secondaryAction != nil
    props.hasDragAction =
      handlers.dragAction != nil || handlers.highPriorityDragAction != nil
      || !handlers.simultaneousDragActions.isEmpty
    props.hasDragSource = handlers.dragSource != nil
    props.hasDropTarget = !handlers.dropTargets.isEmpty
    props.hasTextAction = handlers.textAction != nil
    props.hasBoolAction = handlers.boolAction != nil
    props.hasDoubleAction = handlers.doubleAction != nil
    props.hasIntAction = handlers.intAction != nil
    props.hasScrollGeometryHandler = !handlers.scrollGeometryHandlers.isEmpty
  }

  private static func assignFlattenedKeys(_ nodes: inout [CoalescedNativeNode]) {
    var usedKeys: Set<NativeNodeKey> = []
    usedKeys.reserveCapacity(nodes.count)
    var nextDisambiguator = 2_000_000
    for index in nodes.indices {
      let baseIndex = nodes[index].structuralIndexOverride ?? index
      var candidate = makeKey(
        kind: nodes[index].kind,
        explicitID: nodes[index].explicitID,
        index: baseIndex
      )
      if nodes[index].explicitID == nil && !usedKeys.insert(candidate).inserted {
        repeat {
          candidate = .structural(nodes[index].kind, nextDisambiguator)
          nextDisambiguator += 1
        } while !usedKeys.insert(candidate).inserted
      }
      nodes[index].key = candidate
    }
  }

  /// Bijective Cantor pairing into a high non-overlapping namespace so flattened
  /// multi-node children (even >64 nodes) and nested `.zIndex` sibling stacks
  /// never collide on `structuralIndexOverride`.
  @inline(__always)
  private static func pairStructuralIndex(slot: Int, subIndex: Int, nested: Bool) -> Int {
    let a = max(0, slot)
    let b = max(0, subIndex)
    let s = a &+ b
    let paired = (s &* (s &+ 1)) / 2 &+ b
    return (nested ? 500_000 : 100_000) &+ paired
  }

  private static func makeKey(
    kind: NativeNodeKind,
    explicitID: AnyHashable?,
    index: Int
  ) -> NativeNodeKey {
    if let explicitID { return .explicit(explicitID) }
    return .structural(kind, index)
  }

  private static func mapKind(_ element: Element) -> NativeNodeKind {
    switch element.kind {
    case .container(.vertical): return .vStack
    case .container(.horizontal): return .hStack
    case .grid: return .grid
    case .zStack, .customLayout, .geometry, .presentation: return .zStack
    case .spacer: return .spacer
    case .scroll: return .scrollView
    case .virtualList: return .virtualList
    case .text: return .text
    case .button, .styledButton: return .button
    case .textField: return .textField
    case .image: return .image
    case .path: return .path
    case .gradient: return .gradient
    case .shape: return (element.pathBuilder != nil && !element.props.isBoxShape) ? .path : .shape
    case .hostedView: return .hostedView
    case .padding, .frame, .layer, .fragment, .empty: return .container
    }
  }

  private static func extractHandlers(from element: Element) -> NativeNodeHandlers {
    let secAction: ((Point) -> Void)? = element.secondaryAction.map { fn in
      { pt in fn(CGPoint(x: pt.x, y: pt.y)) }
    }
    return NativeNodeHandlers(
      action: element.action,
      highPriorityAction: element.highPriorityAction,
      simultaneousActions: element.simultaneousActions,
      tapLocationAction: element.tapLocationAction,
      doubleTapAction: element.doubleTapAction,
      doubleTapLocationAction: element.doubleTapLocationAction,
      hoverAction: element.hoverAction,
      continuousHoverAction: element.continuousHoverAction,
      continuousHoverGlobal: element.continuousHoverGlobal,
      secondaryAction: secAction,
      dragAction: element.dragAction,
      dragMinimumDistance: element.dragMinimumDistance,
      dragUsesGlobalCoordinates: element.dragUsesGlobalCoordinates,
      dragNamedCoordinateSpace: element.dragNamedCoordinateSpace,
      highPriorityDragAction: element.highPriorityDragAction,
      highPriorityDragMinimumDistance: element.highPriorityDragMinimumDistance,
      highPriorityDragUsesGlobalCoordinates: element.highPriorityDragUsesGlobalCoordinates,
      highPriorityDragNamedCoordinateSpace: element.highPriorityDragNamedCoordinateSpace,
      simultaneousDragActions: element.simultaneousDragActions,
      simultaneousDragUsesGlobalCoordinates: element.simultaneousDragUsesGlobalCoordinates,
      simultaneousDragNamedCoordinateSpaces: element.simultaneousDragNamedCoordinateSpaces,
      dragSource: element.dragSource,
      dropTargets: element.dropTargets,
      dragSessionUpdatedAction: element.dragSessionUpdatedAction,
      dropSessionUpdatedAction: element.dropSessionUpdatedAction,
      namedOrigins: Dictionary(
        uniqueKeysWithValues: element.layoutContext.map {
          ($0.key, Point(x: $0.value.x, y: $0.value.y))
        }
      ),
      magnifyAction: element.magnifyAction,
      highPriorityMagnifyAction: element.highPriorityMagnifyAction,
      simultaneousMagnifyActions: element.simultaneousMagnifyActions,
      longPressAction: element.longPressAction,
      pressedAction: element.pressedAction,
      textAction: element.textAction,
      boolAction: element.semanticBoolAction,
      doubleAction: element.semanticDoubleAction,
      intAction: element.semanticIntAction,
      keyAction: element.keyAction,
      focusAction: element.focusAction,
      submitAction: element.submitAction,
      dismissAction: element.dismissPresentation,
      scrollGeometryHandlers: element.scrollGeometryHandlers,
      linkActions: element.linkActions
    )
  }

  /// When a shadow wrapper surrounds a clipped/rounded content box (e.g.
  /// `.background(...).clipShape(RoundedRectangle(...)).border(...).shadow(...)`),
  /// inherit the matching corner radius so native CSS/DWM box-shadows follow the
  /// rounded silhouette instead of being dropped or rendered with sharp corners.
  private static func inheritRoundedShadowRadius(
    into props: inout NativeNodeProps,
    frame: Rect,
    children: [CoalescedNativeNode]
  ) {
    guard props.shadowColor != nil, props.shadowRadius > 0, props.cornerRadius <= 0 else {
      return
    }
    if let roundedChild = children.first(where: { child in
      child.props.cornerRadius > 0
        && (child.props.background != nil || child.props.clipped || child.props.borderWidth > 0
          || child.props.shadowColor != nil)
        && abs((child.frame?.width ?? 0) - frame.width) <= 1.0
        && abs((child.frame?.height ?? 0) - frame.height) <= 1.0
    }) {
      props.cornerRadius = roundedChild.props.cornerRadius
    }
  }

  private static func coalesceEngineRootNode(
    _ element: Element,
    parentOrigin: Point,
    viewportSize: Size,
    colorScheme: ColorScheme,
    usesNativeMenuPicker: Bool,
    truncationMode: Text.TruncationMode = .tail,
    cache: CoalesceCache?,
    hoistedOverlays: inout [CoalescedNativeNode]
  ) -> CoalescedNativeNode {
    if isEngineLayoutContainerKind(element.kind) && element.props.semanticControl == nil {
      let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme
      let effectiveTruncationMode =
        element.props.truncationMode == .tail ? truncationMode : element.props.truncationMode
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      var children: [CoalescedNativeNode] = []
      collectEngineChildren(
        of: element,
        parentOrigin: element.frame.origin,
        viewportSize: viewportSize,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: effectiveTruncationMode,
        cache: cache,
        ancestorReusesLayout: element.reusesLayout && !element.hasLayoutAnimation && !element.hasPresentation,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .container,
        frame: frame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      inheritRoundedShadowRadius(into: &props, frame: frame, children: children)
      applyHandlerFlags(handlers, onto: &props)
      return CoalescedNativeNode(
        kind: .container,
        key: makeKey(kind: .container, explicitID: element.explicitID, index: 0),
        explicitID: element.explicitID,
        props: props,
        children: children,
        handlers: handlers,
        virtualListSource: nil,
        sourceElementID: element.id,
        frame: frame
      )
    }

    var emitted: [CoalescedNativeNode] = []
    emitEngineElement(
      element,
      parentOrigin: element.frame.origin,
      viewportSize: viewportSize,
      colorScheme: colorScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      truncationMode: truncationMode,
      cache: cache,
      hoistedOverlays: &hoistedOverlays,
      into: &emitted
    )
    let rootFrame = localFrame(element.frame, relativeTo: parentOrigin)
    if var first = emitted.first, emitted.count == 1 {
      first.key = makeKey(kind: first.kind, explicitID: first.explicitID, index: 0)
      if let childFrame = first.frame {
        first.frame = Rect(
          x: rootFrame.minX + childFrame.minX,
          y: rootFrame.minY + childFrame.minY,
          width: childFrame.width,
          height: childFrame.height
        )
      } else {
        first.frame = rootFrame
      }
      return first
    }
    assignFlattenedKeys(&emitted)
    return CoalescedNativeNode(
      kind: .container,
      key: .structural(.container, 0),
      explicitID: element.explicitID,
      props: NativeNodeProps(),
      children: emitted,
      handlers: NativeNodeHandlers(),
      virtualListSource: nil,
      frame: rootFrame
    )
  }

  // Identify the whole baseline group while the stack and its guides are
  // still available. A flattened host tree cannot distinguish it from a
  // center-aligned row. Do not change layout, hit testing or custom guides.
  private static func isMixedBaselineRow(_ row: Element) -> Bool {
    guard row.kind == .container(.horizontal) else { return false }
    let guide = row.props.verticalAlignment
    guard guide == .firstTextBaseline || guide == .lastTextBaseline else { return false }
    var firstSize: Int?
    var mixed = false
    for child in row.children {
      if child.kind == .spacer || child.kind == .empty { continue }
      var node = child
      while node.kind == .frame || node.kind == .padding || node.kind == .fragment {
        guard node.verticalGuides[guide] == nil, node.children.count == 1 else { return false }
        node = node.children[0]
      }
      let props = node.props
      guard node.kind == .text, node.verticalGuides[guide] == nil,
        props.textRuns.isEmpty, props.tracking == 0, props.lineSpacing >= 0,
        !props.text.contains(where: { $0.isNewline }),
        let line = TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight,
        abs(node.frame.height - line) < 0.01
      else { return false }
      let size = Int((props.font ?? .body).size)
      if let firstSize { mixed = mixed || firstSize != size } else { firstSize = size }
    }
    return mixed
  }

  // Identify a standalone desktop LabeledContent pair whose trailing value is
  // a selectable, regular, single-line plain text node.
  private static func isSelectableLabeledContentPair(_ row: Element) -> Bool {
    guard row.kind == .container(.horizontal),
      row.props.verticalAlignment == .firstTextBaseline
    else { return false }
    var pair: [(node: Element, selectable: Bool)] = []
    for child in row.children {
      if child.kind == .spacer || child.kind == .empty { continue }
      var node = child
      var selectable = node.props.selectableText
      while node.kind == .frame || node.kind == .padding || node.kind == .fragment {
        guard node.children.count == 1 else { return false }
        node = node.children[0]
        selectable = selectable || node.props.selectableText
      }
      guard node.kind == .text, node.props.textRuns.isEmpty else { return false }
      pair.append((node, selectable))
    }
    guard pair.count == 2 else { return false }
    let label = pair[0].node
    let value = pair[1].node
    guard label.props.composedTextRole == .labeledContentLabel,
      value.props.composedTextRole == .labeledContentValue,
      pair[1].selectable,
      !label.props.text.contains(where: { $0.isNewline }),
      !value.props.text.contains(where: { $0.isNewline })
    else { return false }
    let valueFont = value.props.font ?? .body
    guard valueFont.weight == .regular, !valueFont.isItalic else { return false }
    if value.props.lineLimit != 1,
      let line = TextMeasureRequest(text: value.props.text, font: value.props.font).desktopLineHeight,
      value.frame.height > line * 1.5
    {
      return false
    }
    return true
  }

  // Identify a vertical text hierarchy (a larger heading stacked above smaller
  // description/caption text) while the VStack structure is still available.
  // Returns the largest font size when all non-empty children are plain texts
  // with mixed font sizes.
  private static func hierarchicalTextVStackMaxFontSize(_ stack: Element) -> CGFloat? {
    guard stack.kind == .container(.vertical) else { return nil }
    var minSize: CGFloat = .greatestFiniteMagnitude
    var maxSize: CGFloat = 0
    var textCount = 0
    for child in stack.children {
      if child.kind == .spacer || child.kind == .empty { continue }
      var node = child
      while node.kind == .frame || node.kind == .padding || node.kind == .fragment {
        guard node.children.count == 1 else { return nil }
        node = node.children[0]
      }
      guard node.kind == .text, node.props.textRuns.isEmpty else { return nil }
      let size = (node.props.font ?? .body).size
      minSize = min(minSize, size)
      maxSize = max(maxSize, size)
      textCount += 1
    }
    guard textCount >= 2, maxSize > minSize else { return nil }
    return maxSize
  }

  private static func collectEngineChildren(
    of element: Element,
    parentOrigin: Point,
    viewportSize: Size,
    colorScheme: ColorScheme,
    usesNativeMenuPicker: Bool,
    truncationMode: Text.TruncationMode = .tail,
    cache: CoalesceCache?,
    ancestorReusesLayout: Bool = false,
    hoistedOverlays: inout [CoalescedNativeNode],
    into result: inout [CoalescedNativeNode]
  ) {
    let start = result.count
    defer {
      // Annotate the copies emitted for this row, after any cache lookup.
      // Leave independent child snapshots reusable in other contexts.
      if isMixedBaselineRow(element),
        result[start...].allSatisfy({ $0.kind == .text || $0.children.isEmpty && $0.kind == .container })
      {
        for i in start..<result.count where result[i].kind == .text {
          result[i].props.isMixedSizeBaselineText = true
          result[i].coalescedToken = 0
        }
      } else if isSelectableLabeledContentPair(element),
        result[start...].allSatisfy({ $0.kind == .text || $0.children.isEmpty && $0.kind == .container })
      {
        let textIndices = (start..<result.count).filter { result[$0].kind == .text }
        if textIndices.count == 2 {
          result[textIndices[0]].props.composedTextRole = .labeledContentLabel
          result[textIndices[0]].coalescedToken = 0
          result[textIndices[1]].props.composedTextRole = .labeledContentValue
          result[textIndices[1]].coalescedToken = 0
        }
      } else if let maxFontSize = hierarchicalTextVStackMaxFontSize(element),
        result[start...].allSatisfy({ $0.kind == .text || $0.children.isEmpty && $0.kind == .container })
      {
        for i in start..<result.count where result[i].kind == .text {
          let size = (result[i].props.font ?? .body).size
          if size < maxFontSize, result[i].props.composedTextRole == .none {
            result[i].props.composedTextRole = .hierarchicalDescription
            result[i].coalescedToken = 0
          }
        }
      }
    }
    if element.kind == .layer && element.children.count == 2 {
      let ordered: [(isLayer: Bool, child: Element)] = element.props.layerBehind
        ? [(true, element.children[1]), (false, element.children[0])]
        : [(false, element.children[0]), (true, element.children[1])]
      let layerExplicitID = !needsEngineContainerNode(element) ? element.explicitID : nil
      for (isLayer, child) in ordered {
        let start = result.count
        emitEngineElement(
          child,
          parentOrigin: parentOrigin,
          viewportSize: viewportSize,
          colorScheme: colorScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: truncationMode,
          cache: cache,
          ancestorReusesLayout: ancestorReusesLayout,
          hoistedOverlays: &hoistedOverlays,
          into: &result
        )
        if let eid = layerExplicitID {
          for idx in start..<result.count where result[idx].explicitID == nil {
            if !isLayer && idx == start {
              result[idx].explicitID = eid
            } else {
              result[idx].explicitID = AnyHashable(
                LayerChildKey(parent: eid, isLayer: isLayer, index: idx - start)
              )
            }
          }
        }
      }
      return
    }

    if element.children.count > 1 && element.children.contains(where: { $0.props.zIndex != 0 }) {
      // Emit in original declaration order so structural indices stay identical
      // when a child's zIndex toggles (e.g. Tooltip `.zIndex(open ? 1 : 0)`),
      // then reorder the emitted groups stably by zIndex so NativeTreeSession
      // moves existing nodes without swapping IDs across siblings.
      var groups: [(zIndex: Double, order: Int, nodes: [CoalescedNativeNode])] = []
      groups.reserveCapacity(element.children.count)
      var primarySlot = result.count
      for (idx, child) in element.children.enumerated() {
        if element.kind == .customLayout,
          child.props.clipped,
          child.frame.width <= 0.001,
          child.frame.height <= 0.001
        {
          continue
        }
        var emitted: [CoalescedNativeNode] = []
        emitEngineElement(
          child,
          parentOrigin: parentOrigin,
          viewportSize: viewportSize,
          colorScheme: colorScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: truncationMode,
          cache: cache,
          ancestorReusesLayout: ancestorReusesLayout,
          hoistedOverlays: &hoistedOverlays,
          into: &emitted
        )
        if !emitted.isEmpty {
          let slot = primarySlot
          primarySlot += 1
          for i in emitted.indices {
            if let nestedIndex = emitted[i].structuralIndexOverride {
              // Scope nested structural overrides by outer `slot` so two flattened
              // sibling stacks with `.zIndex` never collide on `0, 1, ...`.
              emitted[i].structuralIndexOverride = pairStructuralIndex(
                slot: slot,
                subIndex: nestedIndex,
                nested: true
              )
            } else {
              // Keep child's primary node on its stable non-empty flattened index so
              // sibling IDs stay identical when zIndex toggles or an overlay/tooltip
              // dynamically mounts extra flattened nodes on an earlier sibling.
              emitted[i].structuralIndexOverride =
                i == 0 ? slot : pairStructuralIndex(slot: slot, subIndex: i, nested: false)
            }
          }
        }
        groups.append((zIndex: child.props.zIndex, order: idx, nodes: emitted))
      }
      groups.sort { lhs, rhs in
        lhs.zIndex == rhs.zIndex ? lhs.order < rhs.order : lhs.zIndex < rhs.zIndex
      }
      for group in groups {
        result.append(contentsOf: group.nodes)
      }
      return
    }

    for child in element.children {
      if element.kind == .customLayout,
        child.props.clipped,
        child.frame.width <= 0.001,
        child.frame.height <= 0.001
      {
        continue
      }
      emitEngineElement(
        child,
        parentOrigin: parentOrigin,
        viewportSize: viewportSize,
        colorScheme: colorScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: truncationMode,
        cache: cache,
        ancestorReusesLayout: ancestorReusesLayout,
        hoistedOverlays: &hoistedOverlays,
        into: &result
      )
    }
  }

  private static func emitEngineElement(
    _ element: Element,
    parentOrigin: Point,
    viewportSize: Size,
    colorScheme: ColorScheme,
    usesNativeMenuPicker: Bool,
    truncationMode: Text.TruncationMode = .tail,
    cache: CoalesceCache?,
    ancestorReusesLayout: Bool = false,
    hoistedOverlays: inout [CoalescedNativeNode],
    into result: inout [CoalescedNativeNode]
  ) {
    let effectiveReusesLayout = ancestorReusesLayout || element.reusesLayout
    let canCache =
      cache != nil && cache!.isRootSubtreeCacheActive
      && element.id.rawValue != 0
      && !element.hasPresentation
      && !element.hasLayoutAnimation
      && element.props.opacity >= 0.9999
      && !(element.kind == .presentation && element.children.count > 1)
      && element.kind != .virtualList
      && element.kind != .hostedView
      && element.scrollTarget == nil
    let localRect = localFrame(element.frame, relativeTo: parentOrigin)
    if canCache, effectiveReusesLayout,
      let cachedNodes = cache!.lookupSubtree(
        elementID: element.id,
        localFrame: localRect,
        colorScheme: colorScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: truncationMode
      )
    {
      result.append(contentsOf: cachedNodes)
      return
    }
    let startCount = result.count
    let overlaysBefore = hoistedOverlays.count
    let childAncestorReusesLayout =
      effectiveReusesLayout && !element.hasLayoutAnimation && !element.hasPresentation
    emitEngineElementUncached(
      element,
      parentOrigin: parentOrigin,
      viewportSize: viewportSize,
      colorScheme: colorScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      truncationMode: truncationMode,
      cache: cache,
      ancestorReusesLayout: childAncestorReusesLayout,
      hoistedOverlays: &hoistedOverlays,
      into: &result
    )
    if canCache, hoistedOverlays.count == overlaysBefore, result.count > startCount {
      var eligible = true
      for i in startCount..<result.count {
        finalizeSubtreeMetadata(&result[i])
        if !result[i].subtreeFlags.isDisjoint(with: [
          .hasPresentation, .hasVirtualList,
          .hasAnchorToken, .hasScrollTarget, .hasHostedView,
        ]) {
          eligible = false
        }
      }
      if eligible {
        for i in startCount..<result.count {
          // `element.props.opacity >= 0.9999` guarantees ancestor opacity is 1.0,
          // so nested `.opacity(< 1)` descendants can be normalized once before caching.
          if result[i].subtreeFlags.contains(.hasSubtreeOpacity)
            && !result[i].subtreeFlags.contains(.opacityNormalized)
          {
            _ = normalizeRelativeOpacity(&result[i], ancestorOpacity: 1.0)
          }
          if result[i].coalescedToken == 0 {
            result[i].coalescedToken = cache!.allocateToken()
          }
        }
        cache!.storeSubtree(
          Array(result[startCount..<result.count]),
          elementID: element.id,
          localFrame: localRect,
          colorScheme: colorScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: truncationMode
        )
      } else {
        cache!.removeSubtree(elementID: element.id)
      }
    } else if let cache, cache.isRootSubtreeCacheActive, element.id.rawValue != 0 {
      cache.removeSubtree(elementID: element.id)
    }
  }

  private static func emitEngineElementUncached(
    _ element: Element,
    parentOrigin: Point,
    viewportSize: Size,
    colorScheme: ColorScheme,
    usesNativeMenuPicker: Bool,
    truncationMode: Text.TruncationMode = .tail,
    cache: CoalesceCache?,
    ancestorReusesLayout: Bool = false,
    hoistedOverlays: inout [CoalescedNativeNode],
    into result: inout [CoalescedNativeNode]
  ) {
    let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme
    let effectiveTruncationMode =
      element.props.truncationMode == .tail ? truncationMode : element.props.truncationMode

    if element.kind == .empty {
      return
    }

    if element.kind == .spacer && !needsEngineContainerNode(element) {
      return
    }

    // Active or inactive `.presentation`: anchor stays in main tree; active panel is hoisted.
    let lowersToNativeSemanticControl =
      element.props.semanticControl.flatMap {
        nativeSemanticControlKind(for: $0, usesNativeMenuPicker: usesNativeMenuPicker)
      } != nil
    if element.kind == .presentation,
      !lowersToNativeSemanticControl,
      !element.children.isEmpty
    {
      let isModal = element.presentationCentered || element.presentationStyle == .modal
      let overlaySeq = hoistedOverlays.count
      let overlayKey: AnyHashable = element.presentationID.map { AnyHashable($0) }
        ?? (element.id.rawValue != 0
          ? AnyHashable("engine-overlay-node-\(element.id.rawValue)")
          : AnyHashable("engine-overlay-\(overlaySeq)"))

      var anchorEl = element.children[0]
      if let sec = element.secondaryAction, anchorEl.secondaryAction == nil {
        anchorEl.secondaryAction = sec
      }
      if !element.props.accessibilityLabel.isEmpty && anchorEl.props.accessibilityLabel.isEmpty {
        anchorEl.props.accessibilityLabel = element.props.accessibilityLabel
      }
      let beforeAnchorCount = result.count
      let beforeOverlayCount = hoistedOverlays.count
      emitEngineElement(
        anchorEl,
        parentOrigin: parentOrigin,
        viewportSize: viewportSize,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: effectiveTruncationMode,
        cache: cache,
        ancestorReusesLayout: ancestorReusesLayout,
        hoistedOverlays: &hoistedOverlays,
        into: &result
      )
      if !isModal {
        let isPresented = element.children.count >= 2
        if result.count == beforeAnchorCount + 1 {
          if isPresented {
            result[beforeAnchorCount].anchorToken = overlayKey
            result[beforeAnchorCount].coalescedToken = 0
            result[beforeAnchorCount].subtreeFlags.remove(.metadataFinalized)
            result[beforeAnchorCount].subtreeFlags.insert(.hasAnchorToken)
          }
        } else if result.count > beforeAnchorCount + 1 {
          // Roll back any nested overlays collected during the speculative flat
          // emission before re-emitting `anchorEl` inside its stable container.
          if hoistedOverlays.count > beforeOverlayCount {
            hoistedOverlays.removeSubrange(beforeOverlayCount..<hoistedOverlays.count)
          }
          // Always wrap a multi-node non-modal presentation anchor in a stable
          // container so presenting/dismissing a popover or tooltip never
          // alters node topology and drops hover/focus state on the anchor.
          var wrappedChildren: [CoalescedNativeNode] = []
          emitEngineElement(
            anchorEl,
            parentOrigin: anchorEl.frame.origin,
            viewportSize: viewportSize,
            colorScheme: effectiveScheme,
            usesNativeMenuPicker: usesNativeMenuPicker,
            truncationMode: effectiveTruncationMode,
            cache: cache,
            ancestorReusesLayout: ancestorReusesLayout,
            hoistedOverlays: &hoistedOverlays,
            into: &wrappedChildren
          )
          assignFlattenedKeys(&wrappedChildren)
          result.removeSubrange(beforeAnchorCount..<result.count)
          result.append(
            CoalescedNativeNode(
              kind: .container,
              key: .structural(.container, 0),
              explicitID: anchorEl.explicitID,
              props: NativeNodeProps(),
              children: wrappedChildren,
              handlers: NativeNodeHandlers(),
              virtualListSource: nil,
              anchorToken: isPresented ? overlayKey : nil,
              frame: localFrame(anchorEl.frame, relativeTo: parentOrigin)
            )
          )
        }
      }

      if element.children.count >= 2 {
        var panelEl = element.children[1]
        let dismiss = element.dismissPresentation
        if element.dismissOnAction, let dismiss {
          wrapActionsWithDismiss(&panelEl, dismiss: dismiss)
        }
        var panelNode = coalesceEngineRootNode(
          panelEl,
          parentOrigin: .zero,
          viewportSize: viewportSize,
          colorScheme: effectiveScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: effectiveTruncationMode,
          cache: cache,
          hoistedOverlays: &hoistedOverlays
        )
        // Propagate non-interactive `.allowsHitTesting(false)` from wrapped
        // tooltip/overlay content (e.g. `Tooltip.panel.allowsHitTesting(false)`
        // inside `FloatingPanel`'s `.fixedSize().presentationBackground(.clear)`
        // wrapper) onto the hoisted popup root so desktop hosts keep tooltips
        // click-through and non-focus-stealing.
        if !isModal, panelNode.props.hitTesting, !panelNode.children.isEmpty,
          !panelNode.props.hasTapAction, !panelNode.props.hasDoubleTapAction,
          !panelNode.props.hasHoverAction, !panelNode.props.hasSecondaryAction,
          !panelNode.props.hasDragAction,
          !panelNode.props.hasDragSource, !panelNode.props.hasDropTarget,
          panelNode.children.allSatisfy({ !$0.props.hitTesting })
        {
          panelNode.props.hitTesting = false
        }
        let resolvedPresentationBg = panelEl.props.presentationBackground?.resolved(in: effectiveScheme)
        let clearPresentationBackground = (resolvedPresentationBg?.opacity ?? 1) <= 0
        let effectiveStyle: PresentationStyle =
          clearPresentationBackground && element.presentationStyle == .popover
          ? .menuPopover : element.presentationStyle

        if !isModal {
          if effectiveStyle == .popover && element.presentationPopoverChrome
            && panelNode.props.background == nil
          {
            let isDark = effectiveScheme == .dark
            panelNode.props.background = isDark
              ? Color(red: 0.165, green: 0.168, blue: 0.185, opacity: 0.98)
              : Color(red: 0.992, green: 0.992, blue: 0.996, opacity: 0.99)
            if panelNode.props.borderWidth == 0 {
              panelNode.props.borderColor = isDark
                ? Color.white.opacity(0.16) : Color.black.opacity(0.14)
              panelNode.props.borderWidth = 1.0
            }
            if panelNode.props.cornerRadius == 0 {
              panelNode.props.cornerRadius = 12.0
            }
            if panelNode.props.shadowRadius == 0 {
              panelNode.props.shadowColor = Color.black.opacity(isDark ? 0.45 : 0.18)
              panelNode.props.shadowRadius = 16.0
              panelNode.props.shadowOffsetX = 0
              panelNode.props.shadowOffsetY = 6.0
            }
          }

          // A leaf panel may carry its own cache token. The anchor, popup
          // position and dismiss action below belong to this presentation.
          panelNode.coalescedToken = 0
          panelNode.subtreeFlags.remove(.metadataFinalized)
          panelNode.popupAnchorToken = overlayKey
          switch effectiveStyle {
          case .popover: panelNode.props.popupStyle = 1
          case .menuPopover: panelNode.props.popupStyle = 2
          case .contextMenu: panelNode.props.popupStyle = 3
          case .modal: panelNode.props.popupStyle = 0
          }
          switch element.presentationEdge ?? .top {
          case .top: panelNode.props.popupEdge = 0
          case .bottom: panelNode.props.popupEdge = 1
          case .leading: panelNode.props.popupEdge = 2
          case .trailing: panelNode.props.popupEdge = 3
          }
          if let pt = element.presentationPoint {
            panelNode.props.hasPopupPoint = true
            panelNode.props.popupPointX = Double(pt.x)
            panelNode.props.popupPointY = Double(pt.y)
          } else {
            let align = element.presentationAlignment
            panelNode.props.popupPointX =
              align.map { Double($0.x) } ?? (effectiveStyle == .popover ? 0.5 : 0.0)
            panelNode.props.popupPointY = align.map { Double($0.y) } ?? 0.5
          }
          panelNode.handlers.dismissAction = dismiss
          panelNode.key = .explicit(overlayKey)
          panelNode.explicitID = overlayKey
          panelNode.subtreeFlags.insert(.hasPresentation)
          hoistedOverlays.append(panelNode)
        } else {
          let panelSize = panelNode.frame?.size ?? panelEl.frame.size
          let cx = max(0, (viewportSize.width - panelSize.width) * 0.5)
          let cy = max(0, (viewportSize.height - panelSize.height) * 0.5)
          panelNode.frame = Rect(x: cx, y: cy, width: panelSize.width, height: panelSize.height)
          panelNode.key = .explicit("modal-panel-\(overlaySeq)")

          var backdropProps = NativeNodeProps()
          backdropProps.background = Color.black.opacity(0.32)
          backdropProps.hasTapAction = dismiss != nil
          backdropProps.keyboardShortcut = .cancelAction
          let backdrop = CoalescedNativeNode(
            kind: .shape,
            key: .explicit("modal-backdrop-\(overlaySeq)"),
            explicitID: nil,
            props: backdropProps,
            children: [],
            handlers: NativeNodeHandlers(action: dismiss, dismissAction: dismiss),
            virtualListSource: nil,
            frame: Rect(origin: .zero, size: viewportSize)
          )

          var modalOverlay = CoalescedNativeNode(
            kind: .container,
            key: .explicit(overlayKey),
            explicitID: overlayKey,
            props: NativeNodeProps(),
            children: [backdrop, panelNode],
            handlers: NativeNodeHandlers(dismissAction: dismiss),
            virtualListSource: nil,
            frame: Rect(origin: .zero, size: viewportSize)
          )
          modalOverlay.subtreeFlags.insert(.hasPresentation)
          hoistedOverlays.append(modalOverlay)
        }
      }
      return
    }

    // Semantic interactive controls (Toggle, Checkbox, Slider, Progress, native Menu Picker).
    if let semantic = element.props.semanticControl,
      let kind = nativeSemanticControlKind(for: semantic, usesNativeMenuPicker: usesNativeMenuPicker)
    {
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: kind,
        frame: frame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      props.boolValue = semantic.boolValue
      props.doubleValue = semantic.doubleValue
      props.minValue = semantic.minValue
      props.maxValue = semantic.maxValue
      props.stepValue = semantic.stepValue
      props.isIndeterminate = semantic.isIndeterminate || semantic.kind == "progressCircular"
      props.pickerItems = semantic.items
      props.selectedIndex = semantic.intValue
      if !semantic.title.isEmpty && props.text.isEmpty {
        props.text = semantic.title
      }
      if let tint = semantic.tint {
        props.foreground = tint.resolved(in: effectiveScheme)
      }
      applyHandlerFlags(handlers, onto: &props)
      result.append(
        CoalescedNativeNode(
          kind: kind,
          key: .structural(kind, 0),
          explicitID: element.explicitID,
          props: props,
          children: [],
          handlers: handlers,
          virtualListSource: nil,
          sourceElementID: element.id,
          frame: frame
        )
      )
      return
    }

    // Pure layout containers: flatten when they carry no visual chrome or interaction,
    // otherwise emit as a plain absolute-positioning `.container`.
    if isEngineLayoutContainerKind(element.kind) {
      if !needsEngineContainerNode(element) {
        let beforeCount = result.count
        collectEngineChildren(
          of: element,
          parentOrigin: parentOrigin,
          viewportSize: viewportSize,
          colorScheme: effectiveScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: effectiveTruncationMode,
          cache: cache,
          ancestorReusesLayout: ancestorReusesLayout,
          hoistedOverlays: &hoistedOverlays,
          into: &result
        )
        if let eid = element.explicitID,
          result.count == beforeCount + 1,
          result[beforeCount].explicitID == nil
        {
          result[beforeCount].explicitID = eid
        }
        if (element.kind == .container(.vertical) || element.kind == .container(.horizontal)),
          result.count == beforeCount + 1,
          result[beforeCount].kind == .virtualList,
          result[beforeCount].props.virtualListSpacing == 0,
          element.props.spacing != 0
        {
          result[beforeCount].props.virtualListSpacing = element.props.spacing
        }
        return
      }

      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      var children: [CoalescedNativeNode] = []
      collectEngineChildren(
        of: element,
        parentOrigin: element.frame.origin,
        viewportSize: viewportSize,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: effectiveTruncationMode,
        cache: cache,
        ancestorReusesLayout: ancestorReusesLayout,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .container,
        frame: frame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      // Propagate alpha-mask gradients from a scroll wrapper onto its `.scrollView` child
      // (e.g. `ScrollView { ... }.mask(GeometryReader { LinearGradient })`).
      if let maskGrad = props.alphaMaskGradient,
        let scrollIdx = children.firstIndex(where: {
          $0.kind == .scrollView && $0.props.alphaMaskGradient == nil
        })
      {
        children[scrollIdx].props.alphaMaskGradient = maskGrad
        children[scrollIdx].coalescedToken = 0
      }
      inheritRoundedShadowRadius(into: &props, frame: frame, children: children)
      applyHandlerFlags(handlers, onto: &props)
      result.append(
        CoalescedNativeNode(
          kind: .container,
          key: .structural(.container, 0),
          explicitID: element.explicitID,
          props: props,
          children: children,
          handlers: handlers,
          virtualListSource: nil,
          sourceElementID: element.id,
          frame: frame
        )
      )
      return
    }

    // Scroll viewport container: outer frame from LayoutEngine + explicit `scrollContentSize`
    // + a single absolute-positioning content canvas `.container` (or direct `.virtualList`).
    if element.kind == .scroll {
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      let insets = element.props.scrollContentInsets
      let visibleW = max(0, frame.width - insets.leading - insets.trailing)
      let visibleH = max(0, frame.height - insets.top - insets.bottom)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .scrollView,
        frame: frame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      applyHandlerFlags(handlers, onto: &props)

      var scrollChildren: [CoalescedNativeNode] = []
      var contentSize = Size(width: frame.width, height: frame.height)
      if let content = element.children.first {
        let contentW = content.frame.width
        let contentH = content.frame.height
        contentSize = Size(
          width: contentW + insets.leading + insets.trailing,
          height: contentH + insets.top + insets.bottom
        )

        var contentNodes: [CoalescedNativeNode] = []
        emitEngineElement(
          content,
          parentOrigin: content.frame.origin,
          viewportSize: viewportSize,
          colorScheme: effectiveScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          truncationMode: effectiveTruncationMode,
          cache: cache,
          ancestorReusesLayout: ancestorReusesLayout,
          hoistedOverlays: &hoistedOverlays,
          into: &contentNodes
        )

        let virtualListIndices = contentNodes.indices.filter {
          contentNodes[$0].kind == .virtualList
        }
        let hasSinglePrimaryVirtualList: Bool = {
          guard virtualListIndices.count == 1 else { return false }
          let vlIdx = virtualListIndices[0]
          return contentNodes.indices.allSatisfy { idx in
            if idx == vlIdx { return true }
            let f = contentNodes[idx].frame
            return (f?.width ?? 0) <= 0.001 || (f?.height ?? 0) <= 0.001
          }
        }()

        if hasSinglePrimaryVirtualList {
          let vlIdx = virtualListIndices[0]
          var listNode = contentNodes[vlIdx]
          let rawFrame = listNode.frame
          let padL = max(0, rawFrame?.minX ?? 0)
          let padT = max(0, rawFrame?.minY ?? 0)
          let padR = max(0, contentW - (rawFrame?.maxX ?? contentW))
          let padB = max(0, contentH - (rawFrame?.maxY ?? contentH))
          let listW = max(0, visibleW - padL - padR)
          let listH = max(0, visibleH - padT - padB)
          listNode.frame = Rect(
            x: insets.leading + padL,
            y: insets.top + padT,
            width: listW,
            height: listH
          )
          if contentNodes.count == 1 {
            listNode.key = makeKey(kind: .virtualList, explicitID: listNode.explicitID, index: 0)
            scrollChildren = [listNode]
          } else {
            var adjustedNodes = contentNodes
            for idx in adjustedNodes.indices {
              if idx == vlIdx {
                adjustedNodes[idx] = listNode
              } else if let f = adjustedNodes[idx].frame {
                adjustedNodes[idx].frame = Rect(
                  x: insets.leading + f.minX,
                  y: insets.top + f.minY,
                  width: f.width,
                  height: f.height
                )
              }
            }
            assignFlattenedKeys(&adjustedNodes)
            scrollChildren = adjustedNodes
          }
          contentSize = Size(width: frame.width, height: frame.height)
        } else {
          let canvasFrame = Rect(
            x: insets.leading,
            y: insets.top,
            width: contentW,
            height: contentH
          )
          assignFlattenedKeys(&contentNodes)
          let canvas = CoalescedNativeNode(
            kind: .container,
            key: .structural(.container, 0),
            explicitID: nil,
            props: NativeNodeProps(),
            children: contentNodes,
            handlers: NativeNodeHandlers(),
            virtualListSource: nil,
            frame: canvasFrame
          )
          scrollChildren = [canvas]
        }
      }

      result.append(
        CoalescedNativeNode(
          kind: .scrollView,
          key: .structural(.scrollView, 0),
          explicitID: element.explicitID,
          props: props,
          children: scrollChildren,
          handlers: handlers,
          virtualListSource: nil,
          scrollTarget: element.scrollTarget,
          completeScrollTarget: element.completeScrollTarget,
          scrollTargetBox: element.props.scrollTargetBox,
          sourceElementID: element.id,
          frame: frame,
          scrollContentSize: contentSize
        )
      )
      return
    }

    // Virtualized list container.
    if element.kind == .virtualList {
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .virtualList,
        frame: frame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      applyHandlerFlags(handlers, onto: &props)
      result.append(
        CoalescedNativeNode(
          kind: .virtualList,
          key: .structural(.virtualList, 0),
          explicitID: element.explicitID,
          props: props,
          children: [],
          handlers: handlers,
          virtualListSource: element.virtualListSource,
          frame: frame
        )
      )
      return
    }

    // Styled button wraps its custom label subtree at exact engine-computed coordinates.
    if element.kind == .styledButton {
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      var children: [CoalescedNativeNode] = []
      collectEngineChildren(
        of: element,
        parentOrigin: element.frame.origin,
        viewportSize: viewportSize,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        truncationMode: effectiveTruncationMode,
        cache: cache,
        ancestorReusesLayout: ancestorReusesLayout,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .button,
        frame: frame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      props.isStyledButton = true
      if let semantic = element.props.semanticControl, semantic.usesComposedContent, semantic.kind == "button" {
        props.text = semantic.title
        if props.accessibilityLabel.isEmpty { props.accessibilityLabel = semantic.title }
      }
      applyHandlerFlags(handlers, onto: &props)
      result.append(
        CoalescedNativeNode(
          kind: .button,
          key: .structural(.button, 0),
          explicitID: element.explicitID,
          props: props,
          children: children,
          handlers: handlers,
          virtualListSource: nil,
          sourceElementID: element.id,
          frame: frame
        )
      )
      return
    }

    // Lower SF Symbols (`sf://...`) and vector `.svg` / `.pdf` images directly into crisp `.path` nodes.
    if element.kind == .image, element.props.imageData == nil, !element.props.imagePath.isEmpty,
      Self.isVectorImagePath(element.props.imagePath),
      let vec = VectorImage.load(element.props.imagePath), !vec.layers.isEmpty
    {
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      let fontSz = element.props.font.map { Double($0.size) }
      let targetW = frame.width > 0 ? frame.width : (fontSz ?? 16.0)
      let targetH = frame.height > 0 ? frame.height : (fontSz ?? 16.0)
      let weightScale: Double = {
        guard let w = element.props.font?.weight.value else { return 1.0 }
        switch w {
        case ..<150: return 0.55
        case ..<250: return 0.65
        case ..<350: return 0.80
        case ..<450: return 1.00
        case ..<550: return 1.12
        case ..<650: return 1.28
        case ..<750: return 1.45
        case ..<850: return 1.60
        default: return 1.75
        }
      }()
      let combined: [Double]
      let strokeW: Double
      if let cachedVec = cache?.lookupVector(
        path: element.props.imagePath,
        width: targetW,
        height: targetH,
        weightScale: weightScale
      ) {
        combined = cachedVec.commands
        strokeW = cachedVec.strokeWidth
      } else {
        let bw = max(1.0, Double(vec.bounds.width))
        let bh = max(1.0, Double(vec.bounds.height))
        let rawStrokeBase = vec.layers.reduce(0.0) { max($0, $1.strokeWidth) }
        let approxScale = min(targetW / bw, targetH / bh)
        let estStrokeW = rawStrokeBase > 0 ? max(1.0, rawStrokeBase * approxScale * weightScale) : 0.0
        let insetW = max(1.0, targetW - estStrokeW)
        let insetH = max(1.0, targetH - estStrokeW)
        let scale = min(insetW / bw, insetH / bh)
        let tx = (targetW - bw * scale) * 0.5 - Double(vec.bounds.minX) * scale
        let ty = (targetH - bh * scale) * 0.5 - Double(vec.bounds.minY) * scale
        var built: [Double] = []
        var maxStroke = 0.0
        for layer in vec.layers {
          let scaled = layer.path.transformed(a: scale, b: 0, c: 0, d: scale, tx: tx, ty: ty)
          built.append(contentsOf: scaled.commands)
          if layer.strokeWidth > 0 {
            maxStroke = max(maxStroke, max(1.0, layer.strokeWidth * scale * weightScale))
          }
        }
        combined = built
        strokeW = maxStroke
        cache?.insertVector(
          CoalesceCache.ScaledVector(commands: combined, strokeWidth: strokeW),
          path: element.props.imagePath,
          width: targetW,
          height: targetH,
          weightScale: weightScale
        )
      }
      var props = extractEngineLayoutProps(
        from: element,
        kind: .path,
        frame: frame,
        colorScheme: effectiveScheme,
        inheritedTruncationMode: effectiveTruncationMode
      )
      let tint = (props.foreground ?? .primary).resolved(in: effectiveScheme)
      props.pathCommands = combined
      if strokeW > 0 {
        props.borderWidth = strokeW
        props.borderColor = tint
        props.background = nil
        props.foreground = nil
        props.pathFillRule = 1
      } else {
        props.background = tint
        props.foreground = nil
        props.borderWidth = 0
        props.borderColor = nil
        props.pathFillRule = element.props.imagePath.hasPrefix("sf://") ? 0 : 1
      }
      let handlers = extractHandlers(from: element)
      applyHandlerFlags(handlers, onto: &props)
      result.append(
        CoalescedNativeNode(
          kind: .path,
          key: .structural(.path, 0),
          explicitID: element.explicitID,
          props: props,
          children: [],
          handlers: handlers,
          virtualListSource: nil,
          sourceElementID: element.id,
          isVectorImagePath: true,
          frame: frame
        )
      )
      return
    }

    // Canvas gradient fills carry their outline as a clip, just like masked shapes.
    if element.kind == .shape || element.kind == .gradient, let clipBuilder = element.clipPathBuilder {
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      let clipPath = clipBuilder(CGRect(origin: .zero, size: CGSize(width: frame.width, height: frame.height)))
      if !clipPath.commands.isEmpty {
        let handlers = extractHandlers(from: element)
        var props = extractEngineLayoutProps(
          from: element,
          kind: .path,
          frame: frame,
          colorScheme: effectiveScheme,
          inheritedTruncationMode: effectiveTruncationMode
        )
        props.pathCommands = clipPath.commands
        props.pathFillRule = element.props.isEOFilled ? 0 : 1
        if props.background == nil && props.gradient == nil {
          props.background = (element.props.foreground ?? .primary).resolved(in: effectiveScheme)
        }
        applyHandlerFlags(handlers, onto: &props)
        result.append(
          CoalescedNativeNode(
            kind: .path,
            key: .structural(.path, 0),
            explicitID: element.explicitID,
            props: props,
            children: [],
            handlers: handlers,
            virtualListSource: nil,
            sourceElementID: element.id,
            frame: frame
          )
        )
        return
      }
    }

    // Concrete interactive / graphic leaves (`.text`, `.button`, `.textField`, `.image`,
    // `.shape`, `.path`, `.gradient`, `.hostedView`, or styled `.spacer`).
    let kind: NativeNodeKind = (element.kind == .spacer) ? .container : mapKind(element)
    let frame = localFrame(element.frame, relativeTo: parentOrigin)
    let handlers = extractHandlers(from: element)
    var props = extractEngineLayoutProps(
      from: element,
      kind: kind,
      frame: frame,
      colorScheme: effectiveScheme,
      inheritedTruncationMode: effectiveTruncationMode
    )
    applyHandlerFlags(handlers, onto: &props)
    result.append(
      CoalescedNativeNode(
        kind: kind,
        key: .structural(kind, 0),
        explicitID: element.explicitID,
        props: props,
        children: [],
        handlers: handlers,
        virtualListSource: nil,
        hostedAdapter: kind == .hostedView ? element.hostedViewAdapter : nil,
        sourceElementID: element.id,
        frame: frame
      )
    )
  }

  private static func nativeSemanticControlKind(
    for semantic: SemanticControl,
    usesNativeMenuPicker: Bool
  ) -> NativeNodeKind? {
    guard !semantic.usesComposedContent else { return nil }
    switch semantic.kind {
    case "switch", "toggle": return .toggle
    case "checkbox": return .checkbox
    case "slider": return .slider
    case "progressLinear", "progress", "progressCircular": return .progress
    case "menu": return usesNativeMenuPicker ? .picker : nil
    default: return nil
    }
  }

  private static func isVectorImagePath(_ path: String) -> Bool {
    if path.hasPrefix("sf://") { return true }
    let lower = path.lowercased()
    return lower.hasSuffix(".svg") || lower.hasSuffix(".pdf")
  }

  private static func pathCommandBounds(_ commands: [Double]) -> CGRect? {
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    var hasPoint = false
    var i = 0
    while i < commands.count {
      let op = Int(commands[i])
      if (op == 0 || op == 1) && i + 2 < commands.count {
        let x = commands[i + 1]
        let y = commands[i + 2]
        minX = min(minX, x); minY = min(minY, y)
        maxX = max(maxX, x); maxY = max(maxY, y)
        hasPoint = true
        i += 3
      } else if op == 2 && i + 6 < commands.count {
        for offset in stride(from: 1, through: 5, by: 2) {
          let x = commands[i + offset]
          let y = commands[i + offset + 1]
          minX = min(minX, x); minY = min(minY, y)
          maxX = max(maxX, x); maxY = max(maxY, y)
          hasPoint = true
        }
        i += 7
      } else if op == 3 {
        i += 1
      } else {
        break
      }
    }
    guard hasPoint else { return nil }
    return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
  }

  /// Extracts visual, content, control, scroll, and interaction properties
  /// without native container-layout hints.
  private static func extractEngineLayoutProps(
    from element: Element,
    kind: NativeNodeKind,
    frame: Rect,
    colorScheme: ColorScheme,
    inheritedTruncationMode: Text.TruncationMode = .tail
  ) -> NativeNodeProps {
    let ep = element.props
    var p = NativeNodeProps()

    p.text = ep.renderedText ?? ep.text
    p.textRuns = ep.textRuns
    p.placeholder = ep.placeholder
    p.font = ep.font
    p.textAlignment = ep.textAlignment
    let resolvedTruncationMode =
      ep.truncationMode == .tail ? inheritedTruncationMode : ep.truncationMode
    p.truncationMode = kind == .text ? resolvedTruncationMode : ep.truncationMode
    p.lineLimit = ep.lineLimit
    p.lineSpacing = ep.lineSpacing
    p.tracking = ep.tracking
    p.underline = ep.underline
    p.strikethrough = ep.strikethrough
    p.fixedWidth = ep.fixedWidth
    p.multiline = ep.multiline
    p.secure = ep.secure
    p.plainTextField = ep.plainTextField
    p.hasDesktopFieldChrome = ep.hasDesktopFieldChrome
    p.focusRequested = ep.focusRequested
    p.focusable = ep.focusable
    p.activatesOnPress = ep.activatesOnPress
    p.isStyledButton = (element.kind == .styledButton)
    p.keyboardShortcut = ep.keyboardShortcut

    p.foreground = ep.foreground
    p.background = ep.background
    if kind == .shape && p.background == nil && ep.gradient == nil && ep.borderWidth == 0 {
      p.background = (ep.foreground ?? .primary).resolved(in: colorScheme)
    }
    if ep.borderWidth > 0 {
      p.borderColor = ep.borderColor
      p.borderWidth = ep.borderWidth
    }
    p.cornerRadius = ep.cornerRadius
    p.opacity = ep.opacity
    p.visible = ep.visible
    p.enabled = ep.enabled
    p.hitTesting = ep.hitTesting
    p.clipped = ep.clipped
    if let shadow = ep.shadows.first {
      p.shadowColor = shadow.color
      p.shadowRadius = shadow.radius
      p.shadowOffsetX = shadow.x
      p.shadowOffsetY = shadow.y
    }
    p.colorSchemeOverride = ep.colorSchemeOverride
    p.isGlassSurface = ep.isGlassSurface
    if let maskGrad = ep.alphaMaskGradient {
      p.alphaMaskGradient = maskGrad
    } else if let builder = element.alphaMaskBuilder {
      p.alphaMaskGradient = builder(CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
    }

    p.scaleX = ep.scaleX
    p.scaleY = ep.scaleY
    p.rotationDegrees = ep.rotation

    p.scrollAxes = ep.scrollAxes
    p.showsScrollIndicators = ep.showsScrollIndicators
    p.scrollContentInsets = ep.scrollContentInsets

    p.imagePath = ep.imagePath
    p.imageData = ep.imageData
    p.aspectFit = ep.aspectFit
    p.gradient = ep.gradient
    p.shapeDrawing = ep.shapeDrawing
    if kind == .path {
      p.pathFillRule = ep.isEOFilled ? 0 : 1
      if !ep.path.commands.isEmpty {
        p.pathCommands = ep.path.commands
      } else if let builder = element.pathBuilder {
        let baseRect = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
        let rawPath = builder(baseRect)
        if ep.borderWidth > 0 && frame.width > ep.borderWidth && frame.height > ep.borderWidth,
          let rawBounds = pathCommandBounds(rawPath.commands)
        {
          let half = ep.borderWidth * 0.5
          let clipsOuterEdge =
            rawBounds.minX < half - 0.01 || rawBounds.minY < half - 0.01
            || rawBounds.maxX > frame.width - half + 0.01
            || rawBounds.maxY > frame.height - half + 0.01
          if clipsOuterEdge {
            let insetPath = builder(baseRect.insetBy(dx: half, dy: half))
            if let insetBounds = pathCommandBounds(insetPath.commands),
              insetBounds.minX >= half - 0.05 && insetBounds.minY >= half - 0.05
                && insetBounds.maxX <= frame.width - half + 0.05
                && insetBounds.maxY <= frame.height - half + 0.05
            {
              p.pathCommands = insetPath.commands
            } else {
              p.pathCommands = rawPath.commands
            }
          } else {
            p.pathCommands = rawPath.commands
          }
        } else {
          p.pathCommands = rawPath.commands
        }
      }
    }

    p.accessibilityLabel = ep.accessibilityLabel
    p.tooltip = ep.help

    if kind == .container, let semantic = ep.semanticControl, semantic.usesComposedContent,
      semantic.kind == "progressLinear" || semantic.kind == "progressCircular"
    {
      p.doubleValue = semantic.doubleValue
      p.minValue = semantic.minValue
      p.maxValue = semantic.maxValue
      p.isIndeterminate = semantic.isIndeterminate
      if p.accessibilityLabel.isEmpty && !semantic.title.isEmpty {
        p.accessibilityLabel = semantic.title
      }
    }

    if kind == .virtualList, let source = element.virtualListSource {
      p.virtualListCount = source.count
      p.virtualListAxis = source.axis
      p.virtualListSpacing = source.spacing
      p.virtualListGridLanes = source.gridLanes
      p.virtualListGridMinItemExtent = source.gridMinItemExtent
      p.virtualListRevision = source.revision
    }

    return p
  }
}
