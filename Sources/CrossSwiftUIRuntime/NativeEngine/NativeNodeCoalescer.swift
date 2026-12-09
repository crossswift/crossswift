import Foundation

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

enum NativeNodeKey: Hashable {
  case explicit(AnyHashable)
  case structural(NativeNodeKind, Int)
}

/// Bitmask summarizing side-effecting or context-sensitive descendants so
/// coalescing and reconciliation can safely short-circuit clean subtrees in O(1).
struct NativeSubtreeFlags: OptionSet, Hashable {
  let rawValue: UInt8

  static let hasPresentation = NativeSubtreeFlags(rawValue: 1 << 0)
  static let hasGeometry = NativeSubtreeFlags(rawValue: 1 << 1)
  static let hasAnchorToken = NativeSubtreeFlags(rawValue: 1 << 2)
  static let hasScrollTarget = NativeSubtreeFlags(rawValue: 1 << 3)
  static let hasHostedView = NativeSubtreeFlags(rawValue: 1 << 4)
  static let hasVirtualList = NativeSubtreeFlags(rawValue: 1 << 5)
  static let hasSubtreeOpacity = NativeSubtreeFlags(rawValue: 1 << 6)
}

/// Intermediate coalesced node ready for structural diffing against the
/// persistent native node arena.
struct CoalescedNativeNode {
  var kind: NativeNodeKind
  var key: NativeNodeKey
  var explicitID: AnyHashable?
  var props: NativeNodeProps
  var children: [CoalescedNativeNode]
  var handlers: NativeNodeHandlers
  var virtualListSource: NativeVirtualListSource?
  var hostedAdapter: AnyObject? = nil
  var anchorToken: AnyHashable? = nil
  var popupAnchorToken: AnyHashable? = nil
  var geometryKey: AnyHashable? = nil
  var scrollTarget: ScrollTarget? = nil
  var completeScrollTarget: (() -> Void)? = nil
  /// Non-zero when this node (and its entire subtree) was served from or stored
  /// into `NativeNodeCoalescer.CoalesceCache` without subsequent outer mutations.
  var cacheToken: UInt64 = 0
  var subtreeFlags: NativeSubtreeFlags = []
  var subtreeColorSchemeOverride: ColorScheme? = nil
  /// Parent-local frame computed by ``LayoutEngine`` when engine layout is enabled.
  var frame: Rect? = nil
  /// Explicit content canvas size for `.scrollView` nodes when engine layout is enabled.
  var scrollContentSize: Size? = nil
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
  var highPriorityDragAction: ((DragGesture.Value, Bool) -> Void)? = nil
  var highPriorityDragMinimumDistance: Double = 10
  var simultaneousDragActions: [(DragGesture.Value, Bool) -> Void] = []
  var longPressAction: Element.LongPressConfig? = nil
  var pressedAction: ((Bool) -> Void)? = nil
  var textAction: ((String) -> Void)?
  var boolAction: ((Bool) -> Void)?
  var doubleAction: ((Double, Bool) -> Void)?
  var intAction: ((Int) -> Void)?
  var keyAction: ((KeyPress) -> KeyPress.Result)?
  var submitAction: (() -> Void)?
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
    if hoverAction == nil { hoverAction = outer.hoverAction }
    if continuousHoverAction == nil {
      continuousHoverAction = outer.continuousHoverAction
      continuousHoverGlobal = outer.continuousHoverGlobal
    }
    if secondaryAction == nil { secondaryAction = outer.secondaryAction }
    if dragAction == nil {
      dragAction = outer.dragAction
      dragMinimumDistance = outer.dragMinimumDistance
    }
    if highPriorityDragAction == nil {
      highPriorityDragAction = outer.highPriorityDragAction
      highPriorityDragMinimumDistance = outer.highPriorityDragMinimumDistance
    }
    if !outer.simultaneousDragActions.isEmpty {
      simultaneousDragActions.append(contentsOf: outer.simultaneousDragActions)
    }
    if longPressAction == nil { longPressAction = outer.longPressAction }
    if pressedAction == nil { pressedAction = outer.pressedAction }
    if textAction == nil { textAction = outer.textAction }
    if boolAction == nil { boolAction = outer.boolAction }
    if doubleAction == nil { doubleAction = outer.doubleAction }
    if intAction == nil { intAction = outer.intAction }
    if submitAction == nil { submitAction = outer.submitAction }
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

/// Collapses SwiftUI's deep modifier wrapper chains (`.padding`, `.frame`,
/// `.layer` background shapes, `.opacity`, `.cornerRadius`, `.border`,
/// `.onTapGesture`, `.onHover`) into a shallow pure-native control tree.
enum NativeNodeCoalescer {
  struct OptionalSize: Equatable, Hashable {
    var width: Double?
    var height: Double?
    /// Set ONLY by a direct `.frame(width:height:)` wrapper so SF Symbols scale
    /// to explicit frames without stretching to enclosing containers.
    var explicitWidth: Double? = nil
    var explicitHeight: Double? = nil
  }

  /// Bounded two-generation cache keyed by `Element.evaluationID`, retaining
  /// coalesced native subtrees across frames so clean views bypass recursive
  /// coalescing and structural diffing in O(1).
  final class CoalesceCache {
    struct Key: Equatable {
      let evaluationID: Int
      let evaluationRevision: Int
      let explicitID: AnyHashable?
      let siblingIndex: Int
      let proposedSize: OptionalSize?
      let colorScheme: ColorScheme
    }

    private struct Entry {
      let key: Key
      let node: CoalescedNativeNode
    }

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

    private let store = TwoGenerationCache<Int, Entry>(generationLimit: 2048)
    private let vectorStore = TwoGenerationCache<VectorKey, ScaledVector>(generationLimit: 512)
    private var nextTokenValue: UInt64 = 1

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

    func allocateToken() -> UInt64 {
      let token = nextTokenValue
      nextTokenValue &+= 1
      if nextTokenValue == 0 { nextTokenValue = 1 }
      return token
    }

    func lookup(_ key: Key) -> CoalescedNativeNode? {
      guard let entry = store.value(forKey: key.evaluationID), entry.key == key else {
        return nil
      }
      return entry.node
    }

    func insert(_ node: CoalescedNativeNode, forKey key: Key) {
      store.setValue(Entry(key: key, node: node), forKey: key.evaluationID)
    }

    func removeAll() {
      store.removeAll(keepingCapacity: true)
    }
  }

  final class Context {
    let measuredGeometrySizes: [AnyHashable: Size]
    let measuredGeometryFrames: [AnyHashable: CGRect]
    let rootProposedSize: OptionalSize?
    let cache: CoalesceCache?
    let usesNativeMenuPicker: Bool
    var hoistedOverlays: [CoalescedNativeNode] = []
    var nextOverlaySeq: Int = 0
    var pathStack: [Int] = [0]

    init(
      measuredGeometrySizes: [AnyHashable: Size] = [:],
      measuredGeometryFrames: [AnyHashable: CGRect] = [:],
      rootProposedSize: OptionalSize? = nil,
      cache: CoalesceCache? = nil,
      usesNativeMenuPicker: Bool = true
    ) {
      self.measuredGeometrySizes = measuredGeometrySizes
      self.measuredGeometryFrames = measuredGeometryFrames
      self.rootProposedSize = rootProposedSize
      self.cache = cache
      self.usesNativeMenuPicker = usesNativeMenuPicker
      self.pathStack.reserveCapacity(16)
    }

    @inline(__always)
    func withPath<T>(_ index: Int, _ body: () -> T) -> T {
      pathStack.append(index)
      defer { pathStack.removeLast() }
      return body()
    }

    @inline(__always)
    func withPath<T>(_ i0: Int, _ i1: Int, _ body: () -> T) -> T {
      pathStack.append(i0)
      pathStack.append(i1)
      defer { pathStack.removeLast(2) }
      return body()
    }
  }

  struct CoalesceResult {
    var root: CoalescedNativeNode
    var overlays: [CoalescedNativeNode]
  }

  /// Proportional font measurer approximating desktop sans-serif (Segoe UI / SF Pro)
  /// used when resolving SwiftUI `Layout` protocol (`FlowLayout`, `ViewThatFits`).
  private static func desktopProportionalTextMeasure(_ text: String, _ font: Font) -> Size {
    let fontSize = max(8.0, Double(font.size))
    let isMono = font.family.lowercased().contains("mono") || font.family == "Consolas"
    let weightBoost: Double = font.weight.value >= 600 ? 1.05 : 1.0
    var width = 0.0
    var hasWideScript = false
    for scalar in text.unicodeScalars {
      if scalar.value > 0x2E80 {
        hasWideScript = true
      }
      if isMono {
        width += fontSize * 0.62
      } else if scalar.value > 0x2E80 {
        width += fontSize * 1.02
      } else {
        switch scalar {
        case "i", "l", "I", "j", ".", ",", ":", ";", "!", "|", "'":
          width += fontSize * 0.30
        case "t", "f", "r", "1", "(", ")":
          width += fontSize * 0.40
        case " ":
          width += fontSize * 0.33
        case "m", "w", "M", "W", "—", "–", "@", "%", "#":
          width += fontSize * 0.88
        case "A"..."Z":
          width += fontSize * 0.72
        default:
          width += fontSize * 0.58
        }
      }
    }
    let lineHeightFactor = hasWideScript ? 1.52 : 1.38
    return Size(
      width: (width * weightBoost).rounded(.up) + 2.0,
      height: (fontSize * lineHeightFactor).rounded(.up)
    )
  }

  /// Minimum unclipped single-line height for native text controls (e.g. WinUI `TextBlock`),
  /// where setting an explicit `Height` smaller than the font's ascent+descent clips glyphs
  /// vertically (unlike Apple SwiftUI, where `.frame(height:)` leaves text unclipped).
  private static func minimumUnclippedTextLineHeight(text: String, font: Font?) -> Double {
    let fontSize = max(8.0, Double(font?.size ?? 14.0))
    let hasWideScript = text.unicodeScalars.contains { $0.value > 0x2E80 }
    let factor = hasWideScript ? 1.52 : 1.36
    return (fontSize * factor).rounded(.up)
  }

  static func coalesceRoot(
    _ element: Element,
    proposedSize: OptionalSize? = nil,
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme,
    measuredGeometrySizes: [AnyHashable: Size] = [:],
    measuredGeometryFrames: [AnyHashable: CGRect] = [:],
    cache: CoalesceCache? = nil,
    usesNativeMenuPicker: Bool = true
  ) -> CoalesceResult {
    let ctx = Context(
      measuredGeometrySizes: measuredGeometrySizes,
      measuredGeometryFrames: measuredGeometryFrames,
      rootProposedSize: proposedSize,
      cache: cache,
      usesNativeMenuPicker: usesNativeMenuPicker
    )
    var root = coalesce(
      element,
      siblingIndex: 0,
      proposedSize: proposedSize,
      colorScheme: colorScheme,
      context: ctx
    )
    normalizeRelativeOpacity(&root)
    var overlays = ctx.hoistedOverlays
    for i in overlays.indices {
      normalizeRelativeOpacity(&overlays[i])
    }
    return CoalesceResult(root: root, overlays: overlays)
  }

  /// Converts cumulative opacities produced by `resolveEnvironment` (which
  /// pre-multiplies `inheritedOpacity` for flat `Renderer` backends)
  /// into local per-node opacities for native scene graphs (WinUI 3 / GTK 4),
  /// where parent and child `Opacity` properties composite multiplicatively.
  @discardableResult
  static func normalizeRelativeOpacity(
    _ node: inout CoalescedNativeNode,
    ancestorOpacity: Double = 1.0
  ) -> Bool {
    if ancestorOpacity >= 0.9999 && !node.subtreeFlags.contains(.hasSubtreeOpacity) {
      return false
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
    if mutated {
      node.cacheToken = 0
    }
    return mutated
  }

  @inline(__always)
  private static func coalesceChild(
    _ element: Element,
    pathSegment: Int,
    siblingIndex: Int,
    proposedSize: OptionalSize?,
    colorScheme: ColorScheme,
    context: Context?
  ) -> CoalescedNativeNode {
    if let context {
      return context.withPath(pathSegment) {
        coalesce(
          element,
          siblingIndex: siblingIndex,
          proposedSize: proposedSize,
          colorScheme: colorScheme,
          context: context
        )
      }
    }
    return coalesce(
      element,
      siblingIndex: siblingIndex,
      proposedSize: proposedSize,
      colorScheme: colorScheme,
      context: nil
    )
  }

  private static func finalizeSubtreeMetadata(_ node: inout CoalescedNativeNode) {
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
    for child in node.children {
      flags.formUnion(child.subtreeFlags)
      if scheme == nil, let childScheme = child.subtreeColorSchemeOverride {
        scheme = childScheme
      }
    }
    node.subtreeFlags = flags
    node.subtreeColorSchemeOverride = scheme
  }

  static func coalesce(
    _ element: Element,
    siblingIndex: Int = 0,
    proposedSize: OptionalSize? = nil,
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme,
    context: Context? = nil
  ) -> CoalescedNativeNode {
    let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme
    let cache = context?.cache
    var cacheKey: CoalesceCache.Key? = nil
    if let cache, element.evaluationID != 0, !element.evaluationTransformed,
      element.scrollTarget == nil
    {
      let key = CoalesceCache.Key(
        evaluationID: element.evaluationID,
        evaluationRevision: element.evaluationRevision,
        explicitID: element.explicitID,
        siblingIndex: siblingIndex,
        proposedSize: proposedSize,
        colorScheme: effectiveScheme
      )
      if element.reusesLayout, let hit = cache.lookup(key) {
        return hit
      }
      cacheKey = key
    }

    var result = coalesceBody(
      element,
      siblingIndex: siblingIndex,
      proposedSize: proposedSize,
      effectiveScheme: effectiveScheme,
      context: context
    )
    finalizeSubtreeMetadata(&result)

    if let cache, let key = cacheKey {
      if result.subtreeFlags.isDisjoint(with: [.hasPresentation, .hasGeometry, .hasScrollTarget]) {
        result.cacheToken = cache.allocateToken()
        cache.insert(result, forKey: key)
      } else {
        result.cacheToken = 0
      }
    }
    return result
  }

  private static func coalesceBody(
    _ element: Element,
    siblingIndex: Int,
    proposedSize: OptionalSize?,
    effectiveScheme: ColorScheme,
    context: Context?
  ) -> CoalescedNativeNode {

    // 0a. Active or inactive `.presentation` (Popover, Menu, ContextMenu, Alert, Sheet, Dialog).
    // Skip semantic controls when mapped to a native picker (e.g. `Picker(.menu)` on GTK4);
    // when `usesNativeMenuPicker == false` (e.g. WinUI 3), render SwiftUI's custom menu popover.
    let bypassNativeMenuPicker =
      (element.props.semanticControl?.kind == "menu" && !(context?.usesNativeMenuPicker ?? true))
    if element.kind == .presentation,
      (element.props.semanticControl == nil || bypassNativeMenuPicker),
      !element.children.isEmpty
    {
      var anchorEl = element.children[0]
      if let sec = element.secondaryAction, anchorEl.secondaryAction == nil {
        anchorEl.secondaryAction = sec
        anchorEl.markExternallyTransformedIfEvaluated()
      }
      var anchor = coalesceChild(
        anchorEl,
        pathSegment: 0,
        siblingIndex: siblingIndex,
        proposedSize: proposedSize,
        colorScheme: effectiveScheme,
        context: context
      )
      anchor.subtreeFlags.insert(.hasPresentation)
      anchor.cacheToken = 0
      if element.children.count >= 2, let ctx = context {
        let overlaySeq = ctx.nextOverlaySeq
        ctx.nextOverlaySeq += 1
        let anchorToken: AnyHashable = element.presentationID.map { AnyHashable($0) }
          ?? AnyHashable("pres-\(ctx.pathStack)-\(overlaySeq)")
        if !element.presentationCentered {
          anchor.anchorToken = anchorToken
        }

        var panelEl = element.children[1]
        let dismiss = element.dismissPresentation
        if element.dismissOnAction, let dismiss {
          wrapActionsWithDismiss(&panelEl, dismiss: dismiss)
        }
        panelEl = normalize(panelEl)
        resolveEnvironment(&panelEl, colorScheme: effectiveScheme)
        var panelNode = coalesceChild(
          panelEl,
          pathSegment: 1,
          siblingIndex: 1,
          proposedSize: ctx.rootProposedSize,
          colorScheme: effectiveScheme,
          context: ctx
        )

        let isModal = element.presentationCentered
        let resolvedPresentationBg = panelEl.props.presentationBackground?.resolved(
          in: effectiveScheme)
        let clearPresentationBackground = (resolvedPresentationBg?.opacity ?? 1) <= 0
        let effectiveStyle: PresentationStyle =
          clearPresentationBackground && element.presentationStyle == .popover
          ? .menuPopover : element.presentationStyle
        let isPopover = !isModal && effectiveStyle == .popover && element.presentationPopoverChrome
        if isPopover {
          let maxPopW = max(180.0, (ctx.rootProposedSize?.width ?? 640.0) - 32.0)
          let maxPopH = max(160.0, (ctx.rootProposedSize?.height ?? 520.0) - 84.0)
          if panelNode.props.width == nil, let iw = findIdealWidth(panelEl), iw > 0 {
            panelNode.props.width = min(iw, maxPopW)
          }
          if panelNode.props.height == nil, let ih = findIdealHeight(panelEl), ih > 0 {
            panelNode.props.height = min(ih, maxPopH)
          }
          let isDark = effectiveScheme == .dark
          let surfaceFill = isDark
            ? Color(red: 0.165, green: 0.168, blue: 0.185, opacity: 0.98)
            : Color(red: 0.992, green: 0.992, blue: 0.996, opacity: 0.99)
          let borderStroke = isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.14)
          var bubbleProps = NativeNodeProps()
          bubbleProps.background = surfaceFill
          bubbleProps.borderColor = borderStroke
          bubbleProps.borderWidth = 1.0
          bubbleProps.cornerRadius = 12.0
          bubbleProps.maxWidth = maxPopW
          bubbleProps.maxHeight = maxPopH
          bubbleProps.shadowColor = Color.black.opacity(isDark ? 0.45 : 0.18)
          bubbleProps.shadowRadius = 16.0
          bubbleProps.shadowOffsetX = 0
          bubbleProps.shadowOffsetY = 6.0
          panelNode = CoalescedNativeNode(
            kind: .container,
            key: .explicit("popover-chrome-\(overlaySeq)"),
            explicitID: nil,
            props: bubbleProps,
            children: [panelNode],
            handlers: NativeNodeHandlers(),
            virtualListSource: nil
          )
          finalizeSubtreeMetadata(&panelNode)
        }

        if !isModal {
          panelNode.popupAnchorToken = anchorToken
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
        }

        var backdropProps = NativeNodeProps()
        backdropProps.background = isModal ? Color.black.opacity(0.32) : Color.black.opacity(0.001)
        backdropProps.fillWidth = true
        backdropProps.fillHeight = true
        backdropProps.hasTapAction = dismiss != nil
        backdropProps.keyboardShortcut = .cancelAction
        let backdrop = CoalescedNativeNode(
          kind: .shape,
          key: .explicit("overlay-backdrop-\(overlaySeq)"),
          explicitID: nil,
          props: backdropProps,
          children: [],
          handlers: NativeNodeHandlers(action: dismiss),
          virtualListSource: nil
        )

        var hostProps = NativeNodeProps()
        hostProps.fillWidth = true
        hostProps.fillHeight = true
        hostProps.alignment = isModal ? .center : .topLeading
        hostProps.horizontalAlignment = isModal ? .center : .leading
        hostProps.verticalAlignment = isModal ? .center : .top
        var overlay = CoalescedNativeNode(
          kind: .zStack,
          key: .explicit("overlay-root-\(anchorToken)"),
          explicitID: AnyHashable("overlay-root-\(anchorToken)"),
          props: hostProps,
          children: [backdrop, panelNode],
          handlers: NativeNodeHandlers(),
          virtualListSource: nil
        )
        finalizeSubtreeMetadata(&overlay)
        ctx.hoistedOverlays.append(overlay)
      }
      return anchor
    }

    // 0b. Expand `.geometry` (used by `GeometryReader` and `Canvas`) using the
    // best available measured or proposed size, and attach a live size reporter
    // so WinUI's real `ActualWidth`/`ActualHeight` refines layout dynamically.
    if element.kind == .geometry, let builder = element.geometryBuilder {
      let geoKey: AnyHashable = element.explicitID ?? AnyHashable(context?.pathStack ?? [])
      let measuredFrame = context?.measuredGeometryFrames[geoKey]
      let measured = context?.measuredGeometrySizes[geoKey]
      let originX = measuredFrame.map { Double($0.minX) } ?? 0
      let originY = measuredFrame.map { Double($0.minY) } ?? 0
      let w = element.props.frameWidth ?? measuredFrame.map { Double($0.width) } ?? measured?.width ?? proposedSize?.width ?? element.props.idealWidth ?? 300
      let h = element.props.frameHeight ?? measuredFrame.map { Double($0.height) } ?? measured?.height ?? proposedSize?.height ?? element.props.idealHeight ?? 200
      var built = builder(CGRect(x: originX, y: originY, width: w, height: h))
      built = normalize(built)
      resolveEnvironment(&built, colorScheme: effectiveScheme)
      if markHasPreferences(&built) {
        _ = resolvePreferences(built)
      }
      let inner = coalesceChild(
        built,
        pathSegment: 0,
        siblingIndex: 0,
        proposedSize: OptionalSize(width: w, height: h),
        colorScheme: effectiveScheme,
        context: context
      )
      var wrapProps = extractProps(
        from: element, kind: .zStack, proposedSize: proposedSize, colorScheme: effectiveScheme)
      wrapProps.alignment = .topLeading
      wrapProps.horizontalAlignment = .leading
      wrapProps.verticalAlignment = .top
      if wrapProps.width == nil { wrapProps.fillWidth = true }
      if wrapProps.height == nil { wrapProps.fillHeight = true }
      wrapProps.reportsSize = true
      let handlers = extractHandlers(from: element)
      wrapProps.hasTapAction = handlers.action != nil
      wrapProps.hasDoubleTapAction = handlers.doubleTapAction != nil
      wrapProps.hasHoverAction = handlers.hoverAction != nil
      wrapProps.hasSecondaryAction = handlers.secondaryAction != nil
      wrapProps.hasDragAction = handlers.dragAction != nil
      wrapProps.hasScrollGeometryHandler = !handlers.scrollGeometryHandlers.isEmpty
      return CoalescedNativeNode(
        kind: .zStack,
        key: makeKey(kind: .zStack, explicitID: element.explicitID, index: siblingIndex),
        explicitID: element.explicitID,
        props: wrapProps,
        children: [inner],
        handlers: handlers,
        virtualListSource: nil,
        geometryKey: geoKey,
        subtreeFlags: [.hasGeometry]
      )
    }

    // 0c. 2D `Grid` & `GridRow` -> native `.grid` node with row/col/span coordinates.
    if element.kind == .grid {
      var props = extractProps(
        from: element, kind: .grid, proposedSize: proposedSize, colorScheme: effectiveScheme)
      // `Grid._makeElement` encodes horizontalSpacing inside `padding.leading`.
      props.columnSpacing = element.props.padding.leading
      props.padding.leading = 0
      props.horizontalAlignment = element.props.alignment.horizontal
      props.verticalAlignment = element.props.alignment.vertical
      let handlers = extractHandlers(from: element)
      props.hasTapAction = handlers.action != nil
      props.hasHoverAction = handlers.hoverAction != nil
      props.hasSecondaryAction = handlers.secondaryAction != nil
      props.hasDragAction = handlers.dragAction != nil

      var maxCols = 1
      for rowEl in element.children where rowEl.kind == .container(.horizontal) {
        maxCols = max(maxCols, rowEl.children.count)
      }

      var cells: [CoalescedNativeNode] = []
      var rowIndex = 0
      var colAlignments: [Int: HorizontalAlignment] = [:]
      for (ci, rowEl) in element.children.enumerated() {
        if rowEl.kind == .empty { continue }
        if rowEl.kind == .container(.horizontal) {
          var colIndex = 0
          for (rawIdx, cellEl) in rowEl.children.enumerated() {
            var cell: CoalescedNativeNode
            if let context {
              cell = context.withPath(ci, rawIdx) {
                coalesce(
                  cellEl,
                  siblingIndex: cells.count,
                  proposedSize: nil,
                  colorScheme: effectiveScheme,
                  context: context
                )
              }
            } else {
              cell = coalesce(
                cellEl,
                siblingIndex: cells.count,
                proposedSize: nil,
                colorScheme: effectiveScheme,
                context: nil
              )
            }
            let span = max(1, cell.props.gridColumnSpan)
            let explicitAlign = cell.props.gridColumnAlignment ?? findGridColumnAlignment(cellEl)
            if let explicitAlign {
              cell.props.gridColumnAlignment = explicitAlign
              colAlignments[colIndex] = explicitAlign
            }
            cell.props.gridRow = rowIndex
            cell.props.gridColumn = colIndex
            cell.props.gridColumnSpan = span
            cell.cacheToken = 0
            cells.append(cell)
            colIndex += span
          }
          maxCols = max(maxCols, colIndex)
        } else {
          var spanCell = coalesceChild(
            rowEl,
            pathSegment: ci,
            siblingIndex: cells.count,
            proposedSize: proposedSize.map { OptionalSize(width: $0.width, height: nil) },
            colorScheme: effectiveScheme,
            context: context
          )
          spanCell.props.gridRow = rowIndex
          spanCell.props.gridColumn = 0
          spanCell.props.gridColumnSpan = maxCols
          spanCell.cacheToken = 0
          cells.append(spanCell)
        }
        rowIndex += 1
      }
      if !colAlignments.isEmpty {
        for i in cells.indices where cells[i].props.gridColumnSpan == 1 && cells[i].props.gridColumnAlignment == nil {
          if let a = colAlignments[cells[i].props.gridColumn] {
            cells[i].props.gridColumnAlignment = a
            cells[i].cacheToken = 0
          }
        }
      }
      return CoalescedNativeNode(
        kind: .grid,
        key: makeKey(kind: .grid, explicitID: element.explicitID, index: siblingIndex),
        explicitID: element.explicitID,
        props: props,
        children: cells,
        handlers: handlers,
        virtualListSource: nil
      )
    }

    // 0d. Custom `Layout` protocol (`FlowLayout`, `ViewThatFits`, custom layouts).
    if element.kind == .customLayout, let layout = element.layout {
      let engine = LayoutEngine(textMeasurer: desktopProportionalTextMeasure)
      let availW = element.props.frameWidth ?? proposedSize?.width
      let availH = element.props.frameHeight ?? proposedSize?.height
      let proposal = ProposedViewSize(
        width: availW.map { CGFloat($0) },
        height: availH.map { CGFloat($0) }
      )
      let fitted = layout.measure(proposal, children: element.children, engine: engine)
      // In SwiftUI, a parent places a custom `Layout` at its measured `sizeThatFits`
      // size (unless explicit frame/fill constraints expand it), not at the full
      // proposed width/height. Passing `availW` unconditionally caused trailing-aligned
      // layouts (e.g. `PreferenceSwatchLayout` placing at `bounds.maxX - rowWidth`) to
      // offset children past `fitted.width` and clip them off the trailing edge.
      let boundsW: CGFloat =
        element.props.frameWidth.map { CGFloat($0) }
        ?? (element.props.fillWidth
          ? (availW.map { max(CGFloat($0), fitted.width) } ?? fitted.width)
          : fitted.width)
      let boundsH: CGFloat =
        element.props.frameHeight.map { CGFloat($0) }
        ?? (element.props.fillHeight
          ? max(fitted.height, availH.map { CGFloat($0) } ?? 0)
          : fitted.height)
      let bounds = CGRect(x: 0, y: 0, width: boundsW, height: boundsH)
      let placements = layout.placements(bounds, children: element.children, engine: engine)
      let visibleIndices = placements.indices.filter { i in
        i < element.children.count && placements[i].width > 0.5 && placements[i].height > 0.5
      }

      // Proportional horizontal split custom `Layout` (e.g. `SplitRatioLayout` in `ThemePreview`)
      // measured inside a container with `proposedWidth == nil` (such as a `VirtualList` row):
      // probe with a 100pt reference width and lower side-by-side splits to a native `.hStack`.
      if visibleIndices.isEmpty, availW == nil, boundsW <= 0.5, element.children.count >= 2 {
        let probeW: CGFloat = 100
        let probeH: CGFloat = boundsH > 0.5 ? boundsH : 40
        let probeBounds = CGRect(x: 0, y: 0, width: probeW, height: probeH)
        let probed = layout.placements(probeBounds, children: element.children, engine: engine)
        if probed.count == element.children.count {
          var isHorizontalSplit = true
          var cursorX: CGFloat = 0
          for f in probed {
            if f.width <= 0.5 || f.height <= 0.5 || abs(f.minX - cursorX) > 1.0
              || abs(f.minY) > 1.0 || abs(f.height - probeH) > 1.0
            {
              isHorizontalSplit = false
              break
            }
            cursorX = f.maxX
          }
          if isHorizontalSplit && abs(cursorX - probeW) <= 1.0 {
            var hChildren: [CoalescedNativeNode] = []
            hChildren.reserveCapacity(probed.count)
            for i in probed.indices {
              let f = probed[i]
              var child = coalesceChild(
                element.children[i],
                pathSegment: i,
                siblingIndex: i,
                proposedSize: OptionalSize(
                  width: Double(f.width), height: boundsH > 0.5 ? Double(boundsH) : nil),
                colorScheme: effectiveScheme,
                context: context
              )
              if i < probed.count - 1 {
                if child.props.width == nil {
                  child.props.width = Double(f.width)
                }
                child.props.fillWidth = false
              } else {
                child.props.fillWidth = true
              }
              child.props.fillHeight = true
              child.cacheToken = 0
              hChildren.append(child)
            }
            var props = extractProps(
              from: element, kind: .hStack, proposedSize: proposedSize, colorScheme: effectiveScheme)
            props.spacing = 0
            props.fillWidth = true
            if boundsH > 0.5 && props.height == nil {
              props.height = Double(boundsH)
            }
            props.horizontalAlignment = .leading
            props.verticalAlignment = .center
            let handlers = extractHandlers(from: element)
            props.hasTapAction = handlers.action != nil
            props.hasDoubleTapAction = handlers.doubleTapAction != nil
            props.hasHoverAction = handlers.hoverAction != nil
            props.hasSecondaryAction = handlers.secondaryAction != nil
            props.hasDragAction = handlers.dragAction != nil
            return CoalescedNativeNode(
              kind: .hStack,
              key: makeKey(kind: .hStack, explicitID: element.explicitID, index: siblingIndex),
              explicitID: element.explicitID,
              props: props,
              children: hChildren,
              handlers: handlers,
              virtualListSource: nil
            )
          }
        }
      }

      // Single-child sizing wrapper (e.g. `Sized(width: 240)` wrapping a pull-based
      // `VirtualList` / `Tree` whose eager `sizeThatFits` is zero): preserve the child
      // and propagate the wrapper's resolved width/height rather than dropping it.
      if visibleIndices.isEmpty, element.children.count == 1 {
        let childW = boundsW > 0.5 ? Double(boundsW) : availW
        let childH = boundsH > 0.5 ? Double(boundsH) : availH
        var child = coalesceChild(
          element.children[0],
          pathSegment: 0,
          siblingIndex: siblingIndex,
          proposedSize: (childW != nil || childH != nil)
            ? OptionalSize(width: childW, height: childH) : nil,
          colorScheme: effectiveScheme,
          context: context
        )
        if boundsW > 0.5 && child.props.width == nil {
          child.props.width = Double(boundsW)
          child.cacheToken = 0
        }
        if boundsH > 0.5 && child.props.height == nil {
          child.props.height = Double(boundsH)
          child.cacheToken = 0
        }
        if canFoldOuter(element, onto: child) {
          foldOuter(element, onto: &child, proposedSize: proposedSize)
          return child
        }
        return wrapAsContainer(
          element, children: [child], siblingIndex: siblingIndex,
          proposedSize: proposedSize, colorScheme: effectiveScheme)
      }

      // Single selected candidate at origin (e.g. `ViewThatFits`, or single-child
      // sizing wrappers like `WorkbenchFillHeight(minHeight:)`): emit ONLY that winner.
      if visibleIndices.count == 1,
        let winIdx = visibleIndices.first,
        abs(placements[winIdx].minX) < 0.5 && abs(placements[winIdx].minY) < 0.5
      {
        var winnerEl = element.children[winIdx]
        // Unwrap `ViewThatFits`'s zero-allocation clip wrapper if present.
        if winnerEl.kind == .frame && winnerEl.children.count == 1
          && winnerEl.props.frameWidth == nil && winnerEl.props.frameHeight == nil
          && winnerEl.props.padding == .zero && winnerEl.props.background == nil
        {
          winnerEl = winnerEl.children[0]
        }
        let placed = placements[winIdx]
        let childProposedW = availW ?? (placed.width > 0.5 ? Double(placed.width) : nil)
        let childProposedH = availH ?? (placed.height > 0.5 ? Double(placed.height) : nil)
        var winner = coalesceChild(
          winnerEl,
          pathSegment: winIdx,
          siblingIndex: siblingIndex,
          proposedSize: (childProposedW != nil || childProposedH != nil)
            ? OptionalSize(width: childProposedW, height: childProposedH) : nil,
          colorScheme: effectiveScheme,
          context: context
        )
        // A single-child custom `Layout` that enforces a floor height inside an
        // unconstrained vertical container (e.g. `FillHeight(minHeight: proxy.size.height)`
        // inside a `ScrollView`) must propagate that floor as `minHeight` so native
        // star rows stretch to fill the viewport while still scrolling when taller.
        if element.children.count == 1, availH == nil {
          let floorH = layout.measure(proposal, children: [Element(kind: .empty)], engine: engine).height
          if floorH > 0.5 {
            winner.props.minHeight = max(winner.props.minHeight ?? 0, Double(floorH))
            winner.cacheToken = 0
          }
        }
        if canFoldOuter(element, onto: winner) {
          foldOuter(element, onto: &winner, proposedSize: proposedSize)
          return winner
        }
        return wrapAsContainer(
          element, children: [winner], siblingIndex: siblingIndex,
          proposedSize: proposedSize, colorScheme: effectiveScheme)
      }

      // Pure full-width vertical column custom `Layout` (e.g. `PreferencesColumnLayout`
      // that stacks full-width sections with custom per-gap spacing around dividers):
      // lower to a native `.vStack` with per-item top margins so the native layout engine
      // computes real text heights and responds cleanly to `maxWidth` / window resizes.
      let isFullWidthVerticalColumn: Bool = {
        guard visibleIndices.count >= 2, bounds.width > 0.5 else { return false }
        var prevMaxY: CGFloat = -.infinity
        for idx in visibleIndices {
          let f = placements[idx]
          if abs(f.minX) >= 0.5 || abs(f.width - bounds.width) >= 1.0 {
            return false
          }
          if prevMaxY.isFinite && f.minY < prevMaxY - 0.5 {
            return false
          }
          prevMaxY = f.maxY
        }
        return true
      }()

      if isFullWidthVerticalColumn {
        var columnChildren: [CoalescedNativeNode] = []
        columnChildren.reserveCapacity(visibleIndices.count)
        for (pos, idx) in visibleIndices.enumerated() {
          let f = placements[idx]
          var child = coalesceChild(
            element.children[idx],
            pathSegment: idx,
            siblingIndex: idx,
            proposedSize: availW.map { OptionalSize(width: $0, height: nil) },
            colorScheme: effectiveScheme,
            context: context
          )
          let topGap: Double
          if pos == 0 {
            topGap = f.minY > 0.5 ? Double(f.minY) : 0
          } else {
            let prev = placements[visibleIndices[pos - 1]]
            topGap = max(0, Double(f.minY - prev.maxY))
          }
          if topGap > 0.01 {
            child.props.margin = child.props.margin + EdgeInsets(top: topGap, leading: 0, bottom: 0, trailing: 0)
            child.cacheToken = 0
          }
          columnChildren.append(child)
        }
        var props = extractProps(
          from: element, kind: .vStack, proposedSize: proposedSize, colorScheme: effectiveScheme)
        props.spacing = 0
        props.alignment = .topLeading
        props.horizontalAlignment = .leading
        props.verticalAlignment = .top
        let handlers = extractHandlers(from: element)
        props.hasTapAction = handlers.action != nil
        props.hasDoubleTapAction = handlers.doubleTapAction != nil
        props.hasHoverAction = handlers.hoverAction != nil
        props.hasSecondaryAction = handlers.secondaryAction != nil
        props.hasDragAction = handlers.dragAction != nil
        return CoalescedNativeNode(
          kind: .vStack,
          key: makeKey(kind: .vStack, explicitID: element.explicitID, index: siblingIndex),
          explicitID: element.explicitID,
          props: props,
          children: columnChildren,
          handlers: handlers,
          virtualListSource: nil
        )
      }

      // Leading-aligned horizontal flow `Layout` with intrinsic-width children
      // (e.g. inline text runs and clickable action labels that wrap into rows):
      // lower to a native `.vStack` of `.hStack` rows so native font metrics drive
      // exact glyph widths and line heights without horizontal overlap or clipping.
      let leadingHorizontalFlowRows: [[Int]]? = {
        guard element.lazyCacheKey == nil, visibleIndices.count >= 2 else { return nil }
        var hasIntrinsicChild = false
        for idx in visibleIndices {
          let ch = element.children[idx]
          if elementWantsFillWidth(ch) { return nil }
          if knownFixedWidth(ch) == nil { hasIntrinsicChild = true }
        }
        guard hasIntrinsicChild else { return nil }
        var rows: [[Int]] = []
        var rowMinY: CGFloat = 0
        var rowMaxY: CGFloat = 0
        for idx in visibleIndices {
          let f = placements[idx]
          if rows.isEmpty {
            guard abs(f.minX) < 0.5 else { return nil }
            rows.append([idx])
            rowMinY = f.minY
            rowMaxY = f.maxY
          } else if f.minY < rowMaxY - 0.5 && f.maxY > rowMinY + 0.5 {
            guard let prevIdx = rows[rows.count - 1].last else { return nil }
            let prev = placements[prevIdx]
            guard f.minX >= prev.maxX - 0.5 else { return nil }
            rows[rows.count - 1].append(idx)
            rowMinY = min(rowMinY, f.minY)
            rowMaxY = max(rowMaxY, f.maxY)
          } else {
            guard f.minY >= rowMaxY - 0.5, abs(f.minX) < 0.5 else { return nil }
            rows.append([idx])
            rowMinY = f.minY
            rowMaxY = f.maxY
          }
        }
        guard rows.contains(where: { $0.count >= 2 }) else { return nil }
        return rows
      }()

      if let flowRows = leadingHorizontalFlowRows {
        var rowNodes: [CoalescedNativeNode] = []
        rowNodes.reserveCapacity(flowRows.count)
        var prevRowMaxY: CGFloat = 0
        for (rowPos, rowIndices) in flowRows.enumerated() {
          let rowMinY = rowIndices.map { placements[$0].minY }.min() ?? 0
          let rowMaxY = rowIndices.map { placements[$0].maxY }.max() ?? 0
          let topGap: Double =
            rowPos == 0
            ? (rowMinY > 0.5 ? Double(rowMinY) : 0)
            : max(0, Double(rowMinY - prevRowMaxY))
          prevRowMaxY = rowMaxY

          if rowIndices.count == 1 {
            let idx = rowIndices[0]
            var single = coalesceChild(
              element.children[idx],
              pathSegment: idx,
              siblingIndex: idx,
              proposedSize: availW.map { OptionalSize(width: $0, height: nil) },
              colorScheme: effectiveScheme,
              context: context
            )
            if topGap > 0.01 {
              single.props.margin = single.props.margin + EdgeInsets(top: topGap, leading: 0, bottom: 0, trailing: 0)
              single.cacheToken = 0
            }
            rowNodes.append(single)
          } else {
            var hChildren: [CoalescedNativeNode] = []
            hChildren.reserveCapacity(rowIndices.count)
            for (colPos, idx) in rowIndices.enumerated() {
              let f = placements[idx]
              var child = coalesceChild(
                element.children[idx],
                pathSegment: idx,
                siblingIndex: idx,
                proposedSize: OptionalSize(width: Double(f.width), height: Double(f.height)),
                colorScheme: effectiveScheme,
                context: context
              )
              if colPos > 0 {
                let prev = placements[rowIndices[colPos - 1]]
                let leadGap = max(0, Double(f.minX - prev.maxX))
                if leadGap > 0.01 {
                  child.props.margin = child.props.margin + EdgeInsets(top: 0, leading: leadGap, bottom: 0, trailing: 0)
                  child.cacheToken = 0
                }
              }
              hChildren.append(child)
            }
            var rowProps = NativeNodeProps()
            rowProps.spacing = 0
            rowProps.alignment = .leading
            rowProps.horizontalAlignment = .leading
            rowProps.verticalAlignment = .center
            if topGap > 0.01 {
              rowProps.margin = EdgeInsets(top: topGap, leading: 0, bottom: 0, trailing: 0)
            }
            rowNodes.append(
              CoalescedNativeNode(
                kind: .hStack,
                key: .structural(.hStack, rowPos),
                explicitID: nil,
                props: rowProps,
                children: hChildren,
                handlers: NativeNodeHandlers(),
                virtualListSource: nil
              )
            )
          }
        }
        var props = extractProps(
          from: element, kind: .vStack, proposedSize: proposedSize, colorScheme: effectiveScheme)
        props.spacing = 0
        props.alignment = .topLeading
        props.horizontalAlignment = .leading
        props.verticalAlignment = .top
        let handlers = extractHandlers(from: element)
        props.hasTapAction = handlers.action != nil
        props.hasDoubleTapAction = handlers.doubleTapAction != nil
        props.hasHoverAction = handlers.hoverAction != nil
        props.hasSecondaryAction = handlers.secondaryAction != nil
        props.hasDragAction = handlers.dragAction != nil
        return CoalescedNativeNode(
          kind: .vStack,
          key: makeKey(kind: .vStack, explicitID: element.explicitID, index: siblingIndex),
          explicitID: element.explicitID,
          props: props,
          children: rowNodes,
          handlers: handlers,
          virtualListSource: nil
        )
      }

      // General multi-child `Layout` (e.g. `FlowLayout`, non-virtualized `LazyVGrid`):
      // position each child inside a `.topLeading` ZStack.
      var placedChildren: [CoalescedNativeNode] = []
      placedChildren.reserveCapacity(visibleIndices.count)
      for idx in visibleIndices {
        let f = placements[idx]
        var child = coalesceChild(
          element.children[idx],
          pathSegment: idx,
          siblingIndex: idx,
          proposedSize: OptionalSize(width: Double(f.width), height: Double(f.height)),
          colorScheme: effectiveScheme,
          context: context
        )
        // A child that wants to fill its offered slot (e.g. a card button inside a
        // flexible `LazyVGrid` column) must take its exact computed slot width inside
        // the positioning ZStack rather than shrinking to intrinsic width or stretching
        // past its column boundary.
        if child.props.width == nil && f.width > 0.5 && subtreeWantsFillWidth(child) {
          child.props.width = Double(f.width)
          child.cacheToken = 0
        }
        let marginDelta = EdgeInsets(
          top: Double(f.minY),
          leading: Double(f.minX),
          bottom: 0,
          trailing: 0
        )
        if marginDelta != .zero {
          child.props.margin = child.props.margin + marginDelta
          child.cacheToken = 0
        }
        placedChildren.append(child)
      }
      var props = extractProps(
        from: element, kind: .zStack, proposedSize: proposedSize, colorScheme: effectiveScheme)
      props.alignment = .topLeading
      props.horizontalAlignment = .leading
      props.verticalAlignment = .top
      if !visibleIndices.isEmpty || hasVisualChrome(props) {
        if props.width == nil && bounds.width > 0 {
          props.width = Double(bounds.width)
        }
        if props.height == nil && bounds.height > 0 {
          props.height = Double(bounds.height)
        }
      }
      let handlers = extractHandlers(from: element)
      props.hasTapAction = handlers.action != nil
      props.hasHoverAction = handlers.hoverAction != nil
      props.hasSecondaryAction = handlers.secondaryAction != nil
      props.hasDragAction = handlers.dragAction != nil
      return CoalescedNativeNode(
        kind: .zStack,
        key: makeKey(kind: .zStack, explicitID: element.explicitID, index: siblingIndex),
        explicitID: element.explicitID,
        props: props,
        children: placedChildren,
        handlers: handlers,
        virtualListSource: nil
      )
    }

    // 1. Semantic controls (Switch/Toggle, CheckBox, Slider, Progress, Menu/Picker)
    // take priority BEFORE single-child frame/padding folding, because controls like
    // Slider and ProgressView attach `semanticControl` onto a `.frame` wrapper.
    if let semantic = element.props.semanticControl {
      switch semantic.kind {
      case "switch", "toggle":
        return makeSemanticNode(
          .toggle, from: element, semantic: semantic,
          siblingIndex: siblingIndex, colorScheme: effectiveScheme)
      case "checkbox":
        return makeSemanticNode(
          .checkbox, from: element, semantic: semantic,
          siblingIndex: siblingIndex, colorScheme: effectiveScheme)
      case "slider":
        return makeSemanticNode(
          .slider, from: element, semantic: semantic,
          siblingIndex: siblingIndex, colorScheme: effectiveScheme)
      case "progressLinear", "progress":
        return makeSemanticNode(
          .progress, from: element, semantic: semantic,
          siblingIndex: siblingIndex, colorScheme: effectiveScheme)
      case "progressCircular":
        var node = makeSemanticNode(
          .progress, from: element, semantic: semantic,
          siblingIndex: siblingIndex, colorScheme: effectiveScheme)
        node.props.isIndeterminate = true
        node.props.fillWidth = false
        return node
      case "menu":
        if context?.usesNativeMenuPicker ?? true {
          return makeSemanticNode(
            .picker, from: element, semantic: semantic,
            siblingIndex: siblingIndex, colorScheme: effectiveScheme)
        }
        break
      default:
        break
      }
    }

    // 2. Fold pure background or stroked-border overlay `.layer` (`children.count == 2`)
    // directly onto `content` when possible; otherwise map multi-child `.layer` to `.zStack`
    // (never single-child `.container`) so overlays and backgrounds never clobber each other.
    if element.kind == .layer, element.children.count == 2 {
      let contentEl = element.children[0]
      let auxEl = element.children[1]
      if element.props.layerBehind, isPureBackgroundShape(auxEl) {
        var child = coalesceChild(
          contentEl,
          pathSegment: 0,
          siblingIndex: siblingIndex,
          proposedSize: proposedSize,
          colorScheme: effectiveScheme,
          context: context
        )
        if !hasVisualChrome(child.props) {
          applyBackgroundShape(auxEl.props, onto: &child.props)
          child.cacheToken = 0
          if canFoldOuter(element, onto: child) {
            foldOuter(element, onto: &child, proposedSize: proposedSize)
            return child
          }
          return wrapAsContainer(
            element, children: [child], siblingIndex: siblingIndex,
            proposedSize: proposedSize, colorScheme: effectiveScheme)
        }
      } else if !element.props.layerBehind, isPureBorderOverlayShape(auxEl) {
        var child = coalesceChild(
          contentEl,
          pathSegment: 0,
          siblingIndex: siblingIndex,
          proposedSize: proposedSize,
          colorScheme: effectiveScheme,
          context: context
        )
        if child.props.borderWidth == 0 {
          child.props.borderColor = auxEl.props.borderColor
          child.props.borderWidth = auxEl.props.borderWidth
          if auxEl.props.cornerRadius > 0 && child.props.cornerRadius == 0 {
            child.props.cornerRadius = auxEl.props.cornerRadius
          }
          child.cacheToken = 0
          if canFoldOuter(element, onto: child) {
            foldOuter(element, onto: &child, proposedSize: proposedSize)
            return child
          }
        }
      }
      // General multi-child `.layer` becomes a `.zStack` with proper back-to-front order.
      // The auxiliary `.background` / `.overlay` layer never expands its parent's intrinsic size
      // and must receive only the primary content's resolved size (never an outer HStack flexible share).
      let c0 = coalesceChild(
        contentEl, pathSegment: 0, siblingIndex: 0, proposedSize: proposedSize,
        colorScheme: effectiveScheme, context: context)
      let auxW: Double? =
        resolvedFixedWidth(c0) ?? (subtreeWantsFillWidth(c0) ? proposedSize?.width : nil)
      let auxH: Double? =
        resolvedFixedHeight(c0) ?? (subtreeWantsFillHeight(c0) ? proposedSize?.height : nil)
      let auxProposed: OptionalSize? =
        (auxW != nil || auxH != nil) ? OptionalSize(width: auxW, height: auxH) : nil
      var c1 = coalesceChild(
        auxEl, pathSegment: 1, siblingIndex: 1, proposedSize: auxProposed,
        colorScheme: effectiveScheme, context: context)
      c1.props.nonSizingLayer = true
      c1.cacheToken = 0
      let ordered = element.props.layerBehind ? [c1, c0] : [c0, c1]
      var props = extractProps(
        from: element, kind: .zStack, proposedSize: proposedSize, colorScheme: effectiveScheme)
      let handlers = extractHandlers(from: element)
      props.hasTapAction = handlers.action != nil
      props.hasDoubleTapAction = handlers.doubleTapAction != nil
      props.hasHoverAction = handlers.hoverAction != nil
      props.hasSecondaryAction = handlers.secondaryAction != nil
      props.hasDragAction = handlers.dragAction != nil
      props.hasScrollGeometryHandler = !handlers.scrollGeometryHandlers.isEmpty
      return CoalescedNativeNode(
        kind: .zStack,
        key: makeKey(kind: .zStack, explicitID: element.explicitID, index: siblingIndex),
        explicitID: element.explicitID,
        props: props,
        children: ordered,
        handlers: handlers,
        virtualListSource: nil
      )
    }

    // 3. Single-child transparent wrappers (`.padding`, `.frame`, `.layer` with 1 child).
    if element.children.count == 1,
      element.kind == .padding || element.kind == .frame || element.kind == .layer
    {
      var nextW = proposedSize?.width
      var nextH = proposedSize?.height
      var nextExpW = proposedSize?.explicitWidth
      var nextExpH = proposedSize?.explicitHeight
      if let fw = element.props.frameWidth {
        nextW = fw
        nextExpW = fw
      }
      if let fh = element.props.frameHeight {
        nextH = fh
        nextExpH = fh
      }
      if let mw = element.props.maxWidth, mw.isFinite {
        nextW = nextW.map { min($0, mw) } ?? mw
      }
      if let mh = element.props.maxHeight, mh.isFinite {
        nextH = nextH.map { min($0, mh) } ?? mh
      }
      if element.props.padding != .zero {
        if let w = nextW {
          nextW = max(0, w - element.props.padding.leading - element.props.padding.trailing)
        }
        if let h = nextH {
          nextH = max(0, h - element.props.padding.top - element.props.padding.bottom)
        }
        nextExpW = nil
        nextExpH = nil
      }
      var aspectW: Double? = nil
      var aspectH: Double? = nil
      if element.props.hasAspectConstraint,
        let ratio = element.props.aspectRatio,
        ratio.isFinite,
        ratio > 0
      {
        if let w = nextW, let h = nextH, w > 0, h > 0 {
          if element.props.aspectFit {
            if w / h > ratio {
              aspectH = h
              aspectW = h * ratio
            } else {
              aspectW = w
              aspectH = w / ratio
            }
          } else {
            if w / h > ratio {
              aspectW = w
              aspectH = w / ratio
            } else {
              aspectH = h
              aspectW = h * ratio
            }
          }
        } else if let w = nextW, w > 0 {
          aspectW = w
          aspectH = w / ratio
        } else if let h = nextH, h > 0 {
          aspectH = h
          aspectW = h * ratio
        }
        if let aw = aspectW, let ah = aspectH {
          nextW = aw
          nextH = ah
          nextExpW = aw
          nextExpH = ah
        }
      }
      let childProposed: OptionalSize? =
        (nextW != nil || nextH != nil || nextExpW != nil || nextExpH != nil)
        ? OptionalSize(width: nextW, height: nextH, explicitWidth: nextExpW, explicitHeight: nextExpH)
        : nil
      var child = coalesceChild(
        element.children[0],
        pathSegment: 0,
        siblingIndex: siblingIndex,
        proposedSize: childProposed,
        colorScheme: effectiveScheme,
        context: context
      )
      if let aw = aspectW, let ah = aspectH {
        if child.props.width == nil { child.props.width = aw }
        if child.props.height == nil { child.props.height = ah }
      }
      if element.props.fixedWidth {
        collapseFillWidthForFixedSize(&child)
      }
      if canFoldOuter(element, onto: child) {
        foldOuter(element, onto: &child, proposedSize: proposedSize)
        return child
      }
      var wrapped = wrapAsContainer(
        element, children: [child], siblingIndex: siblingIndex,
        proposedSize: proposedSize, colorScheme: effectiveScheme)
      if let aw = aspectW, let ah = aspectH {
        if wrapped.props.width == nil { wrapped.props.width = aw }
        if wrapped.props.height == nil { wrapped.props.height = ah }
      }
      return wrapped
    }

    // 4. Direct mapping for concrete native controls and containers.
    // Convert SF Symbols (`sf://...`) and vector SVG images directly into GPU `.path` nodes.
    if element.kind == .image, !element.props.imagePath.isEmpty,
      let vec = VectorImage.load(element.props.imagePath), !vec.layers.isEmpty
    {
      var props = extractProps(
        from: element, kind: .path, proposedSize: proposedSize, colorScheme: effectiveScheme)
      let fontSz = element.props.font.map { Double($0.size) }
      // SF Symbols size from their explicit `.frame` (including direct `.frame` wrappers)
      // or `.font`, never stretching to an enclosing GeometryReader / ZStack `proposedSize`.
      let explicitW = props.width ?? proposedSize?.explicitWidth
      let explicitH = props.height ?? proposedSize?.explicitHeight
      let targetW: Double
      let targetH: Double
      if let w = explicitW, let h = explicitH {
        targetW = w
        targetH = h
      } else if let f = fontSz {
        targetW = explicitW ?? f
        targetH = explicitH ?? f
      } else {
        let fallback = explicitW ?? explicitH ?? 16
        targetW = explicitW ?? fallback
        targetH = explicitH ?? fallback
      }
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
      if let cachedVec = context?.cache?.lookupVector(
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
        context?.cache?.insertVector(
          CoalesceCache.ScaledVector(commands: combined, strokeWidth: strokeW),
          path: element.props.imagePath,
          width: targetW,
          height: targetH,
          weightScale: weightScale
        )
      }
      let tint = (props.foreground ?? .primary).resolved(in: effectiveScheme)
      props.pathCommands = combined
      props.width = targetW
      props.height = targetH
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
      props.hasTapAction = handlers.action != nil
      props.hasDoubleTapAction = handlers.doubleTapAction != nil
      props.hasHoverAction = handlers.hoverAction != nil
      props.hasSecondaryAction = handlers.secondaryAction != nil
      props.hasDragAction = handlers.dragAction != nil
      return CoalescedNativeNode(
        kind: .path,
        key: makeKey(kind: .path, explicitID: element.explicitID, index: siblingIndex),
        explicitID: element.explicitID,
        props: props,
        children: [],
        handlers: handlers,
        virtualListSource: nil
      )
    }

    // 4a. Heavily blurred text halos (e.g. Emoji selection ambient glow `.blur(radius: 16)`)
    // have no readable glyph form; omit the unblurred glyph so crisp selection chrome stands clean.
    if element.kind == .text, element.props.blurRadius >= 8 {
      var props = extractProps(
        from: element, kind: .container, proposedSize: proposedSize, colorScheme: effectiveScheme)
      props.opacity = 0
      props.hitTesting = false
      return CoalescedNativeNode(
        kind: .container,
        key: makeKey(kind: .container, explicitID: element.explicitID, index: siblingIndex),
        explicitID: element.explicitID,
        props: props,
        children: [],
        handlers: NativeNodeHandlers(),
        virtualListSource: nil
      )
    }

    // 4b. Solid shape masked by a compound geometric path (e.g. `CompactBar.scrim`:
    // `Theme.Colors.panelScrim.mask { silhouette(...) }`) renders directly as a filled
    // vector path so transparent gaps around floating glass pieces stay completely hollow.
    if element.kind == .shape,
      let clipBuilder = element.clipPathBuilder,
      element.props.cornerRadius == 0,
      element.props.gradient == nil
    {
      var props = extractProps(
        from: element, kind: .path, proposedSize: proposedSize, colorScheme: effectiveScheme)
      let w = props.width ?? proposedSize?.width ?? element.props.idealWidth ?? 100
      let h = props.height ?? proposedSize?.height ?? element.props.idealHeight ?? 56
      props.pathCommands = clipBuilder(CGRect(x: 0, y: 0, width: w, height: h)).commands
      props.pathFillRule = 1
      props.borderWidth = 0
      props.borderColor = nil
      props.foreground = nil
      let handlers = extractHandlers(from: element)
      props.hasTapAction = handlers.action != nil
      props.hasHoverAction = handlers.hoverAction != nil
      props.hasSecondaryAction = handlers.secondaryAction != nil
      props.hasDragAction = handlers.dragAction != nil
      return CoalescedNativeNode(
        kind: .path,
        key: makeKey(kind: .path, explicitID: element.explicitID, index: siblingIndex),
        explicitID: element.explicitID,
        props: props,
        children: [],
        handlers: handlers,
        virtualListSource: nil
      )
    }

    let kind = mapKind(element)
    var props = extractProps(
      from: element, kind: kind, proposedSize: proposedSize, colorScheme: effectiveScheme)
    let handlers = extractHandlers(from: element)
    props.hasTapAction = handlers.action != nil
    props.hasDoubleTapAction = handlers.doubleTapAction != nil
    props.hasHoverAction = handlers.hoverAction != nil
    props.hasSecondaryAction = handlers.secondaryAction != nil
    props.hasDragAction = handlers.dragAction != nil
    props.hasTextAction = handlers.textAction != nil
    props.hasBoolAction = handlers.boolAction != nil
    props.hasDoubleAction = handlers.doubleAction != nil
    props.hasIntAction = handlers.intAction != nil
    props.hasScrollGeometryHandler = !handlers.scrollGeometryHandlers.isEmpty

    var children: [CoalescedNativeNode] = []
    if kind != .virtualList && kind != .text && kind != .textField && kind != .image
      && kind != .spacer && kind != .path && kind != .gradient
    {
      var innerW = props.width ?? proposedSize?.width
      var innerH = props.height ?? proposedSize?.height
      if props.padding != .zero {
        if let w = innerW { innerW = max(0, w - props.padding.leading - props.padding.trailing) }
        if let h = innerH { innerH = max(0, h - props.padding.top - props.padding.bottom) }
      }

      // Compute per-child horizontal share for HStack when `innerW` is known
      // (so e.g. NavigationSplitView's detail pane knows `windowW - sidebarW - 1`,
      // and PreferenceRow gives trailing custom layouts full leftover width rather
      // than dividing equally with spacers and short labels).
      var hStackFlexibleWidth: Double? = nil
      var hStackChildWidths: [Int: Double] = [:]
      if kind == .hStack, let totalW = innerW {
        var nonEmptyCount = 0
        var fixedSum = 0.0
        var flexCount = 0
        let hasSpacer = element.children.contains { $0.kind == .spacer }
        let hasCustomLayout = element.children.contains { containsCustomLayout($0) }
        let hasFlexible = element.children.contains { elementWantsFillWidth($0) }
        let measureIntrinsic = hasSpacer || hasCustomLayout || hasFlexible
        lazy var engine = LayoutEngine(textMeasurer: desktopProportionalTextMeasure)
        for (idx, ch) in element.children.enumerated() where ch.kind != .empty {
          nonEmptyCount += 1
          if ch.kind == .spacer {
            fixedSum += max(0, ch.props.spacerMinLength)
          } else if let fw = knownFixedWidth(ch) {
            fixedSum += fw
            hStackChildWidths[idx] = fw
          } else if measureIntrinsic && !elementWantsFillWidth(ch) && !containsCustomLayout(ch) {
            let intrinsic = min(
              totalW,
              Double(
                engine.sizeThatFits(
                  ch,
                  proposal: ProposedViewSize(
                    width: nil, height: innerH.map { CGFloat($0) }
                  )
                ).width
              )
            )
            if intrinsic > 0 {
              fixedSum += intrinsic
              hStackChildWidths[idx] = intrinsic
            } else {
              flexCount += 1
            }
          } else {
            flexCount += 1
          }
        }
        let totalSpacing = max(0, Double(nonEmptyCount - 1)) * props.spacing
        if flexCount > 0 {
          hStackFlexibleWidth = max(0, (totalW - totalSpacing - fixedSum) / Double(flexCount))
        }
      }

      let hasCustomZ = (kind == .zStack) && element.children.contains(where: { $0.props.zIndex != 0 })
      children.reserveCapacity(element.children.count)

      func appendCoalescedChild(_ child: Element, origIdx: Int) {
        if child.kind == .empty { return }
        let childProposed: OptionalSize?
        switch kind {
        case .zStack, .container:
          childProposed = (innerW != nil || innerH != nil)
            ? OptionalSize(width: innerW, height: innerH) : nil
        case .vStack:
          childProposed = innerW.map { OptionalSize(width: $0, height: nil) }
        case .hStack:
          let cw = hStackChildWidths[origIdx] ?? knownFixedWidth(child) ?? hStackFlexibleWidth
          childProposed = (cw != nil || innerH != nil) ? OptionalSize(width: cw, height: innerH) : nil
        case .scrollView:
          let horiz = props.scrollAxes.contains(.horizontal)
          let vert = props.scrollAxes.contains(.vertical)
          let cw = horiz ? nil : innerW
          let ch = vert ? nil : innerH
          childProposed = (cw != nil || ch != nil) ? OptionalSize(width: cw, height: ch) : nil
        default:
          childProposed = nil
        }
        var coalescedChild = coalesceChild(
          child,
          pathSegment: origIdx,
          siblingIndex: origIdx,
          proposedSize: childProposed,
          colorScheme: effectiveScheme,
          context: context
        )
        if hasCustomZ && coalescedChild.explicitID == nil {
          let zKey = AnyHashable("z-\(origIdx)")
          coalescedChild.explicitID = zKey
          coalescedChild.key = .explicit(zKey)
          coalescedChild.cacheToken = 0
        }
        children.append(coalescedChild)
      }

      if !hasCustomZ {
        for origIdx in element.children.indices {
          appendCoalescedChild(element.children[origIdx], origIdx: origIdx)
        }
      } else {
        let sortedIndices = element.children.indices.sorted { lhs, rhs in
          let lz = element.children[lhs].props.zIndex
          let rz = element.children[rhs].props.zIndex
          if lz == rz { return lhs < rhs }
          return lz < rz
        }
        for origIdx in sortedIndices {
          appendCoalescedChild(element.children[origIdx], origIdx: origIdx)
        }
      }
    }

    // Apply `safeAreaInset` scroll content insets as inner margins on the scroll child so
    // native ScrollViewer content starts below floating headers and clears floating footers.
    if kind == .scrollView, element.props.scrollContentInsets != .zero, !children.isEmpty {
      children[0].props.margin = children[0].props.margin + element.props.scrollContentInsets
      children[0].cacheToken = 0
    }

    // Unwrap a single `.virtualList` directly inside a stack container whose only purpose
    // was hosting `LazyVStack { ForEach(...) }` so the native ScrollViewer directly hosts ItemsRepeater.
    if (kind == .vStack || kind == .hStack),
      children.count == 1,
      children[0].kind == .virtualList,
      !hasVisualChrome(props),
      props.padding == .zero,
      props.margin == .zero
    {
      var list = children[0]
      if list.props.virtualListSpacing == 0 && props.spacing != 0 {
        list.props.virtualListSpacing = props.spacing
        list.cacheToken = 0
      }
      if list.explicitID == nil, let eid = element.explicitID {
        list.explicitID = eid
        list.cacheToken = 0
      }
      return list
    }

    let key = makeKey(kind: kind, explicitID: element.explicitID, index: siblingIndex)
    var result = CoalescedNativeNode(
      kind: kind,
      key: key,
      explicitID: element.explicitID,
      props: props,
      children: children,
      handlers: handlers,
      virtualListSource: element.virtualListSource,
      hostedAdapter: kind == .hostedView ? element.hostedViewAdapter : nil,
      scrollTarget: kind == .scrollView ? element.scrollTarget : nil,
      completeScrollTarget: kind == .scrollView ? element.completeScrollTarget : nil
    )
    if element.props.fixedWidth {
      collapseFillWidthForFixedSize(&result)
    }
    return result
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

  /// Extracts an element's known fixed width by peeking through transparent wrappers,
  /// primary-content `.layer` / `.presentation` / `.styledButton` containers, and
  /// stacks whose children all have fixed widths.
  private static func knownFixedWidth(_ el: Element, depth: Int = 0) -> Double? {
    if let w = el.props.frameWidth { return w }
    if el.props.accessibilityIdentifier == "SwiftUI.Divider" { return 1 }
    guard depth < 16, !el.children.isEmpty else { return nil }
    let padH = el.props.padding.leading + el.props.padding.trailing
    let canPeekPrimary: Bool =
      (el.children.count == 1
        && (el.kind == .frame || el.kind == .layer || el.kind == .padding
          || el.kind == .styledButton || el.kind == .presentation || el.kind == .fragment))
      || (el.children.count == 2 && (el.kind == .layer || el.kind == .presentation))
    if canPeekPrimary, let inner = knownFixedWidth(el.children[0], depth: depth + 1) {
      return inner + padH
    }
    if el.kind == .container(.vertical) || el.kind == .zStack {
      var maxChildW: Double? = nil
      for child in el.children where child.kind != .empty {
        guard let cw = knownFixedWidth(child, depth: depth + 1) else { return nil }
        maxChildW = max(maxChildW ?? 0, cw)
      }
      if let maxChildW { return maxChildW + padH }
    } else if el.kind == .container(.horizontal) {
      var sumW = 0.0
      var count = 0
      for child in el.children where child.kind != .empty {
        guard let cw = knownFixedWidth(child, depth: depth + 1) else { return nil }
        sumW += cw
        count += 1
      }
      if count > 0 {
        return sumW + Double(count - 1) * el.props.spacing + padH
      }
    }
    return nil
  }

  private static func elementWantsFillWidth(_ el: Element, depth: Int = 0) -> Bool {
    if el.props.frameWidth != nil { return false }
    if el.props.fillWidth || el.kind == .spacer || el.kind == .scroll || el.kind == .virtualList
      || el.kind == .textField || el.kind == .geometry
    {
      return true
    }
    guard depth < 16, !el.children.isEmpty else { return false }
    if el.kind == .layer || el.kind == .presentation {
      return elementWantsFillWidth(el.children[0], depth: depth + 1)
    }
    for child in el.children {
      if child.kind == .spacer && (el.kind == .container(.vertical) || el.kind == .zStack) {
        continue
      }
      if elementWantsFillWidth(child, depth: depth + 1) { return true }
    }
    return false
  }

  private static func containsCustomLayout(_ el: Element, depth: Int = 0) -> Bool {
    if el.kind == .customLayout { return true }
    guard depth < 16, !el.children.isEmpty else { return false }
    if el.kind == .layer || el.kind == .presentation {
      return containsCustomLayout(el.children[0], depth: depth + 1)
    }
    for child in el.children {
      if containsCustomLayout(child, depth: depth + 1) { return true }
    }
    return false
  }

  /// Extracts a coalesced node's known fixed width, peeking through single-child wrappers
  /// and ignoring `nonSizingLayer` overlays/backgrounds.
  private static func resolvedFixedWidth(_ node: CoalescedNativeNode, depth: Int = 0) -> Double? {
    if let w = node.props.width {
      return w + node.props.margin.leading + node.props.margin.trailing
    }
    guard depth < 16 else { return nil }
    let padMargin =
      node.props.padding.leading + node.props.padding.trailing
      + node.props.margin.leading + node.props.margin.trailing
    if node.children.count == 1,
      (node.kind == .container || node.kind == .button)
    {
      if let inner = resolvedFixedWidth(node.children[0], depth: depth + 1) {
        return inner + padMargin
      }
    } else if node.kind == .zStack {
      let sizing = node.children.filter { !$0.props.nonSizingLayer }
      if sizing.count == 1, let inner = resolvedFixedWidth(sizing[0], depth: depth + 1) {
        return inner + padMargin
      }
    }
    return nil
  }

  /// Extracts a coalesced node's known fixed height, peeking through single-child wrappers
  /// and ignoring `nonSizingLayer` overlays/backgrounds.
  private static func resolvedFixedHeight(_ node: CoalescedNativeNode, depth: Int = 0) -> Double? {
    if let h = node.props.height {
      return h + node.props.margin.top + node.props.margin.bottom
    }
    guard depth < 16 else { return nil }
    let padMargin =
      node.props.padding.top + node.props.padding.bottom
      + node.props.margin.top + node.props.margin.bottom
    if node.children.count == 1,
      (node.kind == .container || node.kind == .button)
    {
      if let inner = resolvedFixedHeight(node.children[0], depth: depth + 1) {
        return inner + padMargin
      }
    } else if node.kind == .zStack {
      let sizing = node.children.filter { !$0.props.nonSizingLayer }
      if sizing.count == 1, let inner = resolvedFixedHeight(sizing[0], depth: depth + 1) {
        return inner + padMargin
      }
    }
    return nil
  }

  private static func findIdealWidth(_ el: Element, depth: Int = 0) -> Double? {
    if let w = el.props.idealWidth, w > 0 { return w }
    guard depth < 6 else { return nil }
    if el.children.count == 1 {
      return findIdealWidth(el.children[0], depth: depth + 1)
    }
    return nil
  }

  private static func findIdealHeight(_ el: Element, depth: Int = 0) -> Double? {
    if let h = el.props.idealHeight, h > 0 { return h }
    guard depth < 6 else { return nil }
    if el.children.count == 1 {
      return findIdealHeight(el.children[0], depth: depth + 1)
    }
    return nil
  }

  private static func findGridColumnAlignment(_ el: Element, depth: Int = 0) -> HorizontalAlignment? {
    if let a = el.props.gridColumnAlignment { return a }
    guard depth < 6 else { return nil }
    if el.children.count == 1 {
      return findGridColumnAlignment(el.children[0], depth: depth + 1)
    }
    return nil
  }

  /// Clears horizontal expansion inside a `.fixedSize()` subtree so controls like
  /// `Toggle("Dark").toggleStyle(.switch).fixedSize()` hug their intrinsic content.
  private static func collapseFillWidthForFixedSize(_ node: inout CoalescedNativeNode, depth: Int = 0) {
    node.cacheToken = 0
    node.props.fillWidth = false
    node.props.fixedWidth = true
    if node.kind == .spacer {
      node.props.flex = 0
      if node.props.width == nil {
        node.props.width = max(node.props.spacerMinLength, 8)
      }
      return
    }
    // A fixed-width VStack/Grid sizes to its widest child; preserve its children's
    // `fillWidth` so dividers and full-width menu rows stretch to the stack's width.
    if node.kind == .vStack || node.kind == .grid {
      return
    }
    guard depth < 4 else { return }
    for i in node.children.indices {
      collapseFillWidthForFixedSize(&node.children[i], depth: depth + 1)
    }
  }

  private static func isPureBackgroundShape(_ el: Element) -> Bool {
    guard (el.kind == .shape || el.kind == .gradient), el.children.isEmpty else { return false }
    guard el.action == nil, el.doubleTapAction == nil, el.hoverAction == nil,
      el.secondaryAction == nil, el.dragAction == nil
    else { return false }
    guard el.clipPathBuilder == nil || el.props.cornerRadius > 0 else { return false }
    guard el.pathBuilder == nil || el.props.isBoxShape else { return false }
    return true
  }

  private static func isPureBorderOverlayShape(_ el: Element) -> Bool {
    guard el.kind == .shape, el.children.isEmpty else { return false }
    guard el.action == nil, el.hoverAction == nil else { return false }
    guard el.pathBuilder == nil || el.props.isBoxShape else { return false }
    let noFill = (el.props.background == nil || el.props.background!.opacity == 0)
    return el.props.borderWidth > 0 && noFill && el.props.gradient == nil
  }

  private static func hasVisualChrome(_ p: NativeNodeProps) -> Bool {
    p.background != nil || p.gradient != nil || p.borderWidth > 0 || p.cornerRadius > 0
      || p.shadowRadius > 0 || p.isGlassSurface
  }

  /// Native controls that paint their own border/surface chrome (e.g. non-plain
  /// `.roundedBorder` TextField, Toggle, CheckBox, Slider, Picker, ProgressView)
  /// must treat outer `.padding(...)` as margin outside the control chrome rather
  /// than internal padding inside the border.
  private static func hasBuiltInControlChrome(_ node: CoalescedNativeNode) -> Bool {
    switch node.kind {
    case .textField:
      return !node.props.plainTextField
    case .toggle, .checkbox, .slider, .picker, .progress:
      return true
    default:
      return false
    }
  }

  private static func applyBackgroundShape(_ shape: NodeProps, onto target: inout NativeNodeProps) {
    if let bg = shape.background, bg.opacity > 0 { target.background = bg }
    if let grad = shape.gradient { target.gradient = grad }
    if shape.isGlassSurface { target.isGlassSurface = true }
    if shape.borderWidth > 0 {
      target.borderColor = shape.borderColor
      target.borderWidth = shape.borderWidth
    }
    if shape.cornerRadius > 0 { target.cornerRadius = shape.cornerRadius }
    if let firstShadow = shape.shadows.first {
      target.shadowColor = firstShadow.color
      target.shadowRadius = firstShadow.radius
      target.shadowOffsetX = firstShadow.x
      target.shadowOffsetY = firstShadow.y
    }
  }

  private static func canFoldOuter(_ outer: Element, onto child: CoalescedNativeNode) -> Bool {
    // Never fold chrome/padding onto a spacer or virtualList with conflicting layout.
    if child.kind == .spacer { return false }

    let op = outer.props
    let cp = child.props

    // Pure clipShape matching the child's corner radius can fold without creating a wrapper.
    let outerOnlyClipsSameRadius =
      op.background == nil && op.borderWidth == 0 && op.shadows.isEmpty && !op.isGlassSurface && op.clipped
      && (op.cornerRadius == 0 || op.cornerRadius == cp.cornerRadius)

    // Background / border / cornerRadius conflict: if both outer and child draw chrome, keep separate.
    let childDrawsChrome = hasVisualChrome(cp) || hasBuiltInControlChrome(child)
    let outerDrawsChrome =
      !outerOnlyClipsSameRadius
      && (op.background != nil || op.borderWidth > 0 || op.cornerRadius > 0 || !op.shadows.isEmpty || op.isGlassSurface)
    if outerDrawsChrome && childDrawsChrome { return false }
    if outer.alphaMaskBuilder != nil && cp.alphaMaskGradient != nil { return false }

    // Frame width/height conflict: if both specify different explicit widths or heights,
    // or outer expands (`fillWidth`/`fillHeight`) around a fixed-size, chrome-painted, or
    // button child (which positions the child within the larger frame via alignment),
    // or outer fixes a stack's primary axis size so the stack must be aligned inside it.
    if let ow = op.frameWidth, let cw = cp.width, ow != cw { return false }
    if let oh = op.frameHeight, let ch = cp.height, oh != ch { return false }
    if op.fillWidth && (cp.width != nil || hasVisualChrome(cp) || child.kind == .button) {
      return false
    }
    if op.fillHeight && (cp.height != nil || hasVisualChrome(cp) || child.kind == .button) {
      return false
    }
    if outer.kind == .frame {
      if child.kind == .container && cp.alignment != op.alignment {
        return false
      }
      if child.kind == .vStack && !cp.fillHeight {
        if op.frameHeight != nil || (op.fillHeight && !subtreeWantsFillHeight(child)) {
          return false
        }
      }
      if child.kind == .hStack && !cp.fillWidth {
        if op.frameWidth != nil || (op.fillWidth && !subtreeWantsFillWidth(child)) {
          return false
        }
      }
    }

    // Padding conflict:
    // - If outer has padding and child already has explicit width/height (or a finite
    //   maxWidth/maxHeight along the padded axis), keep separate so padding expands
    //   outside the child's constrained frame (SwiftUI content-box, not WinUI border-box).
    // - If outer has padding and child already has margin, keep separate to preserve box spacing.
    // - If outer has padding AND outer draws chrome AND child already has padding, keep separate.
    let outerHasPadding = op.padding != .zero
    let outerHasHorizontalPadding = op.padding.leading != 0 || op.padding.trailing != 0
    let outerHasVerticalPadding = op.padding.top != 0 || op.padding.bottom != 0
    if outerHasPadding && (cp.width != nil || cp.height != nil) { return false }
    if outerHasHorizontalPadding && (cp.maxWidth?.isFinite == true) { return false }
    if outerHasVerticalPadding && (cp.maxHeight?.isFinite == true) { return false }
    if outerHasPadding && cp.margin != .zero && childDrawsChrome { return false }
    if outerHasPadding && outerDrawsChrome && cp.padding != .zero { return false }

    // Interaction conflict: if both have distinct handlers, keep separate.
    if outer.action != nil && child.handlers.action != nil { return false }
    if outer.doubleTapAction != nil && child.handlers.doubleTapAction != nil { return false }
    if outer.hoverAction != nil && child.handlers.hoverAction != nil { return false }
    if outer.secondaryAction != nil && child.handlers.secondaryAction != nil { return false }
    if outer.dragAction != nil && child.handlers.dragAction != nil { return false }

    return true
  }

  private static func foldOuter(
    _ outer: Element,
    onto child: inout CoalescedNativeNode,
    proposedSize: OptionalSize? = nil
  ) {
    child.cacheToken = 0
    let op = outer.props

    // Padding outside an already-painted box or built-in control chrome becomes outer margin;
    // otherwise inner padding.
    if op.padding != .zero {
      if hasVisualChrome(child.props) || hasBuiltInControlChrome(child) {
        child.props.margin = child.props.margin + op.padding
      } else {
        child.props.padding = child.props.padding + op.padding
      }
    }

    // Visual chrome
    if let bg = op.background { child.props.background = bg }
    if op.isGlassSurface { child.props.isGlassSurface = true }
    if op.borderWidth > 0 {
      child.props.borderColor = op.borderColor
      child.props.borderWidth = op.borderWidth
    }
    if op.cornerRadius > 0 { child.props.cornerRadius = op.cornerRadius }
    if op.clipped { child.props.clipped = true }
    if let maskGrad = op.alphaMaskGradient {
      child.props.alphaMaskGradient = maskGrad
    } else if let builder = outer.alphaMaskBuilder {
      let w = op.frameWidth ?? child.props.width ?? proposedSize?.width ?? 750
      let h = op.frameHeight ?? child.props.height ?? proposedSize?.height ?? 475
      if let built = builder(CGRect(x: 0, y: 0, width: w, height: h)) {
        child.props.alphaMaskGradient = built
      }
    }
    if let shadow = op.shadows.first {
      child.props.shadowColor = shadow.color
      child.props.shadowRadius = shadow.radius
      child.props.shadowOffsetX = shadow.x
      child.props.shadowOffsetY = shadow.y
    }
    // Note: `resolveEnvironment` has already propagated effective `opacity`, `visible`,
    // and `enabled` onto `child`, so do not multiply `opacity` a second time.
    if !op.hitTesting { child.props.hitTesting = false }
    if let cs = op.colorSchemeOverride, child.props.colorSchemeOverride == nil {
      child.props.colorSchemeOverride = cs
    }
    if op.underline { child.props.underline = true }
    if op.strikethrough { child.props.strikethrough = true }
    if let gca = op.gridColumnAlignment, child.props.gridColumnAlignment == nil {
      child.props.gridColumnAlignment = gca
    }
    if op.gridColumnSpan > 1 && child.props.gridColumnSpan <= 1 {
      child.props.gridColumnSpan = op.gridColumnSpan
    }
    if op.tracking != 0 && child.props.tracking == 0 { child.props.tracking = op.tracking }
    if op.lineSpacing != 0 && child.props.lineSpacing == 0 { child.props.lineSpacing = op.lineSpacing }
    if op.fixedWidth { child.props.fixedWidth = true }
    if op.focusable { child.props.focusable = true }
    if op.focusRequested { child.props.focusRequested = true }
    if let ks = op.keyboardShortcut, child.props.keyboardShortcut == nil {
      child.props.keyboardShortcut = ks
    }

    // Frame, transforms & alignment
    if let w = op.frameWidth { child.props.width = w }
    if let h = op.frameHeight {
      if child.kind == .text && !op.clipped && !child.props.clipped {
        let minLineH = minimumUnclippedTextLineHeight(text: child.props.text, font: child.props.font)
        if h < minLineH {
          child.props.minHeight = max(child.props.minHeight ?? 0, h)
          child.props.height = nil
        } else {
          child.props.height = h
        }
      } else {
        child.props.height = h
      }
    }
    if let mw = op.minWidth { child.props.minWidth = mw }
    if let mh = op.minHeight { child.props.minHeight = mh }
    if let mw = op.maxWidth { child.props.maxWidth = mw }
    if let mh = op.maxHeight { child.props.maxHeight = mh }
    if op.fillWidth && !op.fixedWidth { child.props.fillWidth = true }
    if op.fillHeight { child.props.fillHeight = true }
    if outer.kind == .frame {
      child.props.alignment = op.alignment
      if child.kind == .container || child.kind == .text || child.kind == .image
        || child.kind == .path || child.kind == .button
      {
        child.props.horizontalAlignment = op.alignment.horizontal
        child.props.verticalAlignment = op.alignment.vertical
      }
    }
    if op.layoutPriority != 0 { child.props.layoutPriority = op.layoutPriority }
    if op.offsetX != 0 { child.props.offsetX += op.offsetX }
    if op.offsetY != 0 { child.props.offsetY += op.offsetY }
    if op.scaleX != 1 { child.props.scaleX *= op.scaleX }
    if op.scaleY != 1 { child.props.scaleY *= op.scaleY }
    if op.rotation != 0 { child.props.rotationDegrees += op.rotation }

    // Accessibility & tooltip
    if !op.accessibilityLabel.isEmpty && child.props.accessibilityLabel.isEmpty {
      child.props.accessibilityLabel = op.accessibilityLabel
    }
    if !op.help.isEmpty && child.props.tooltip.isEmpty {
      child.props.tooltip = op.help
    }

    // Explicit identity
    if let id = outer.explicitID, child.explicitID == nil {
      child.explicitID = id
      child.key = .explicit(id)
    }

    // Handlers
    let outerHandlers = extractHandlers(from: outer)
    child.handlers.mergeOuter(outerHandlers)
    child.props.hasTapAction = child.handlers.action != nil
    child.props.hasDoubleTapAction = child.handlers.doubleTapAction != nil
    child.props.hasHoverAction = child.handlers.hoverAction != nil
    child.props.hasSecondaryAction = child.handlers.secondaryAction != nil
    child.props.hasDragAction = child.handlers.dragAction != nil
    child.props.hasScrollGeometryHandler = !child.handlers.scrollGeometryHandlers.isEmpty
  }

  private static func wrapAsContainer(
    _ element: Element,
    children: [CoalescedNativeNode],
    siblingIndex: Int,
    proposedSize: OptionalSize? = nil,
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme
  ) -> CoalescedNativeNode {
    var props = extractProps(
      from: element, kind: .container, proposedSize: proposedSize, colorScheme: colorScheme)
    let handlers = extractHandlers(from: element)
    props.hasTapAction = handlers.action != nil
    props.hasDoubleTapAction = handlers.doubleTapAction != nil
    props.hasHoverAction = handlers.hoverAction != nil
    props.hasSecondaryAction = handlers.secondaryAction != nil
    props.hasDragAction = handlers.dragAction != nil
    props.hasScrollGeometryHandler = !handlers.scrollGeometryHandlers.isEmpty
    return CoalescedNativeNode(
      kind: .container,
      key: makeKey(kind: .container, explicitID: element.explicitID, index: siblingIndex),
      explicitID: element.explicitID,
      props: props,
      children: children,
      handlers: handlers,
      virtualListSource: nil
    )
  }

  private static func makeSemanticNode(
    _ kind: NativeNodeKind,
    from element: Element,
    semantic: SemanticControl,
    siblingIndex: Int,
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme
  ) -> CoalescedNativeNode {
    var props = extractProps(from: element, kind: kind, colorScheme: colorScheme)
    props.text = semantic.title
    props.boolValue = semantic.boolValue
    props.doubleValue = semantic.doubleValue
    props.minValue = semantic.minValue
    props.maxValue = semantic.maxValue
    props.stepValue = semantic.stepValue
    props.isIndeterminate = semantic.isIndeterminate
    props.pickerItems = semantic.items
    props.selectedIndex = semantic.intValue
    if kind == .slider || (kind == .progress && !semantic.isIndeterminate) {
      if props.width == nil { props.fillWidth = true }
    }
    if kind == .toggle || kind == .checkbox || kind == .slider || kind == .progress {
      // Never let inherited dark-mode text foreground (white) paint control tracks/fills;
      // only an explicit semantic `.tint(...)` overrides the native accent brush.
      props.foreground = semantic.tint?.resolved(in: colorScheme)
    } else if let tint = semantic.tint, kind != .picker {
      props.foreground = tint.resolved(in: colorScheme)
    }
    let handlers = extractHandlers(from: element)
    props.hasBoolAction = handlers.boolAction != nil
    props.hasDoubleAction = handlers.doubleAction != nil
    props.hasIntAction = handlers.intAction != nil
    props.hasScrollGeometryHandler = !handlers.scrollGeometryHandlers.isEmpty
    return CoalescedNativeNode(
      kind: kind,
      key: makeKey(kind: kind, explicitID: element.explicitID, index: siblingIndex),
      explicitID: element.explicitID,
      props: props,
      children: [],
      handlers: handlers,
      virtualListSource: nil
    )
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

  private static func extractProps(
    from element: Element,
    kind: NativeNodeKind,
    proposedSize: OptionalSize? = nil,
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme
  ) -> NativeNodeProps {
    let ep = element.props
    var p = NativeNodeProps()
    p.text = ep.renderedText ?? ep.text
    p.textRuns = ep.textRuns
    p.placeholder = ep.placeholder
    p.font = ep.font
    p.textAlignment = ep.textAlignment
    p.lineLimit = ep.lineLimit
    p.lineSpacing = ep.lineSpacing
    p.tracking = ep.tracking
    p.underline = ep.underline
    p.strikethrough = ep.strikethrough
    p.gridColumnAlignment = ep.gridColumnAlignment
    p.gridColumnSpan = max(1, ep.gridColumnSpan)
    p.fixedWidth = ep.fixedWidth
    p.multiline = ep.multiline
    p.secure = ep.secure
    p.plainTextField = ep.plainTextField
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
      let w = ep.frameWidth ?? proposedSize?.width ?? ep.idealWidth ?? 750
      let h = ep.frameHeight ?? proposedSize?.height ?? ep.idealHeight ?? 475
      p.alphaMaskGradient = builder(CGRect(x: 0, y: 0, width: w, height: h))
    }

    p.padding = ep.padding
    p.width = ep.frameWidth
    if kind == .text, let h = ep.frameHeight, !ep.clipped {
      let minLineH = minimumUnclippedTextLineHeight(text: p.text, font: p.font)
      if h < minLineH {
        p.height = nil
        p.minHeight = max(ep.minHeight ?? 0, h)
      } else {
        p.height = h
        p.minHeight = ep.minHeight
      }
    } else {
      p.height = ep.frameHeight
      p.minHeight = ep.minHeight
    }
    p.minWidth = ep.minWidth
    p.maxWidth = ep.maxWidth
    p.maxHeight = ep.maxHeight
    p.fillWidth = ep.fillWidth || (kind == .textField && ep.frameWidth == nil)
    p.fillHeight = ep.fillHeight
    p.spacing = ep.spacing
    if kind == .zStack || kind == .container || kind == .grid {
      p.horizontalAlignment = ep.alignment.horizontal
      p.verticalAlignment = ep.alignment.vertical
    } else {
      p.horizontalAlignment = ep.horizontalAlignment
      p.verticalAlignment = ep.verticalAlignment
    }
    p.alignment = ep.alignment
    p.offsetX = ep.offsetX
    p.offsetY = ep.offsetY
    p.scaleX = ep.scaleX
    p.scaleY = ep.scaleY
    p.rotationDegrees = ep.rotation
    p.layoutPriority = ep.layoutPriority
    p.flex = ep.flex
    p.spacerMinLength = ep.spacerMinLength

    p.scrollAxes = ep.scrollAxes
    p.showsScrollIndicators = ep.showsScrollIndicators
    p.scrollContentInsets = ep.scrollContentInsets

    p.imagePath = ep.imagePath
    p.aspectFit = ep.aspectFit
    p.gradient = ep.gradient
    if kind == .path {
      if !ep.path.commands.isEmpty {
        p.pathCommands = ep.path.commands
      } else if let builder = element.pathBuilder {
        let w = ep.frameWidth ?? proposedSize?.explicitWidth ?? proposedSize?.width ?? ep.idealWidth ?? 24
        let h = ep.frameHeight ?? proposedSize?.explicitHeight ?? proposedSize?.height ?? ep.idealHeight ?? 24
        let baseRect = CGRect(x: 0, y: 0, width: w, height: h)
        let rawPath = builder(baseRect)
        // Bounded vector Path controls (WinUI `muxs::Path`) clip strokes extending past `[0, w]×[0, h]`,
        // so inset stroked shapes that draw right up to the rect edge (e.g. `Circle().trim().stroke`)
        // while leaving custom shapes that already place pixel-aligned strokes (e.g. caption glyphs) untouched.
        if ep.borderWidth > 0 && w > ep.borderWidth && h > ep.borderWidth,
          let rawBounds = pathCommandBounds(rawPath.commands)
        {
          let half = ep.borderWidth * 0.5
          let clipsOuterEdge =
            rawBounds.minX < half - 0.01 || rawBounds.minY < half - 0.01
            || rawBounds.maxX > w - half + 0.01 || rawBounds.maxY > h - half + 0.01
          if clipsOuterEdge {
            let insetPath = builder(baseRect.insetBy(dx: half, dy: half))
            if let insetBounds = pathCommandBounds(insetPath.commands),
              insetBounds.minX >= half - 0.05 && insetBounds.minY >= half - 0.05
                && insetBounds.maxX <= w - half + 0.05 && insetBounds.maxY <= h - half + 0.05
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
      highPriorityDragAction: element.highPriorityDragAction,
      highPriorityDragMinimumDistance: element.highPriorityDragMinimumDistance,
      simultaneousDragActions: element.simultaneousDragActions,
      longPressAction: element.longPressAction,
      pressedAction: element.pressedAction,
      textAction: element.textAction,
      boolAction: element.semanticBoolAction,
      doubleAction: element.semanticDoubleAction,
      intAction: element.semanticIntAction,
      keyAction: element.keyAction,
      submitAction: element.submitAction,
      scrollGeometryHandlers: element.scrollGeometryHandlers,
      linkActions: element.linkActions
    )
  }

  private static func subtreeWantsFillHeight(_ node: CoalescedNativeNode, depth: Int = 0) -> Bool {
    if node.props.height != nil { return false }
    if node.props.fillHeight || node.kind == .virtualList {
      return true
    }
    if node.kind == .scrollView {
      return node.props.scrollAxes.contains(.vertical)
    }
    guard depth < 12 else { return false }
    for child in node.children {
      if child.props.nonSizingLayer { continue }
      if child.kind == .spacer && node.kind == .vStack { return true }
      if child.kind == .spacer { continue }
      if subtreeWantsFillHeight(child, depth: depth + 1) { return true }
    }
    return false
  }

  private static func subtreeWantsFillWidth(_ node: CoalescedNativeNode, depth: Int = 0) -> Bool {
    if node.props.width != nil { return false }
    if node.props.fillWidth || node.kind == .scrollView || node.kind == .virtualList {
      return true
    }
    guard depth < 12 else { return false }
    for child in node.children {
      if child.props.nonSizingLayer { continue }
      if child.kind == .spacer && node.kind == .hStack { return true }
      if child.kind == .spacer { continue }
      if subtreeWantsFillWidth(child, depth: depth + 1) { return true }
    }
    return false
  }

  private static func makeKey(
    kind: NativeNodeKind,
    explicitID: AnyHashable?,
    index: Int
  ) -> NativeNodeKey {
    if let explicitID { return .explicit(explicitID) }
    return .structural(kind, index)
  }

  // MARK: - Engine-Layout Coalescing (Layer 3 -> Layer 2)

  /// Coalesces an `Element` tree already laid out by ``LayoutEngine`` into the
  /// minimal Layer 2 node model (`.container` / `.scrollView` / `.virtualList`
  /// plus interactive/graphic leaves), placing every node strictly via parent-local
  /// `frame` rects and explicit `scrollContentSize` with zero native layout props.
  static func coalesceEngineLayoutRoot(
    _ element: Element,
    colorScheme: ColorScheme = EnvironmentValues.current.colorScheme,
    usesNativeMenuPicker: Bool = true
  ) -> CoalesceResult {
    var hoistedOverlays: [CoalescedNativeNode] = []
    var root = coalesceEngineRootNode(
      element,
      parentOrigin: .zero,
      colorScheme: colorScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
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
    usesNativeMenuPicker: Bool = true
  ) -> CoalescedNativeNode {
    var hoistedOverlays: [CoalescedNativeNode] = []
    let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme
    let slotFrame = Rect(origin: .zero, size: slotSize)

    // If the row root is itself a layout container, hoist its chrome/handlers
    // onto the slot root `.container` directly so the slot stays shallow.
    if isEngineLayoutContainerKind(element.kind) && element.props.semanticControl == nil {
      var children: [CoalescedNativeNode] = []
      collectEngineChildren(
        of: element,
        parentOrigin: element.frame.origin,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .container,
        frame: slotFrame,
        colorScheme: effectiveScheme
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
      parentOrigin: .zero,
      colorScheme: effectiveScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      hoistedOverlays: &hoistedOverlays,
      into: &children
    )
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
    if p.background != nil || p.borderWidth > 0 || p.cornerRadius > 0 || !p.shadows.isEmpty
      || p.opacity < 0.9999 || p.clipped || p.isGlassSurface || p.alphaMaskGradient != nil
      || element.alphaMaskBuilder != nil
      || p.scaleX != 1 || p.scaleY != 1 || p.rotation != 0
      || !p.visible || !p.enabled || !p.hitTesting || p.colorSchemeOverride != nil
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
      || element.keyAction != nil || element.submitAction != nil || element.pressedAction != nil
      || p.focusable || p.focusRequested || p.keyboardShortcut != nil
      || !p.accessibilityLabel.isEmpty || !p.help.isEmpty
    {
      return true
    }
    if element.explicitID != nil && element.children.count != 1 {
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
    props.hasTextAction = handlers.textAction != nil
    props.hasBoolAction = handlers.boolAction != nil
    props.hasDoubleAction = handlers.doubleAction != nil
    props.hasIntAction = handlers.intAction != nil
    props.hasScrollGeometryHandler = !handlers.scrollGeometryHandlers.isEmpty
  }

  private static func assignFlattenedKeys(_ nodes: inout [CoalescedNativeNode]) {
    for index in nodes.indices {
      nodes[index].key = makeKey(
        kind: nodes[index].kind,
        explicitID: nodes[index].explicitID,
        index: index
      )
    }
  }

  private static func coalesceEngineRootNode(
    _ element: Element,
    parentOrigin: Point,
    colorScheme: ColorScheme,
    usesNativeMenuPicker: Bool,
    hoistedOverlays: inout [CoalescedNativeNode]
  ) -> CoalescedNativeNode {
    if isEngineLayoutContainerKind(element.kind) && element.props.semanticControl == nil {
      let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme
      let frame = localFrame(element.frame, relativeTo: parentOrigin)
      var children: [CoalescedNativeNode] = []
      collectEngineChildren(
        of: element,
        parentOrigin: element.frame.origin,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .container,
        frame: frame,
        colorScheme: effectiveScheme
      )
      applyHandlerFlags(handlers, onto: &props)
      return CoalescedNativeNode(
        kind: .container,
        key: makeKey(kind: .container, explicitID: element.explicitID, index: 0),
        explicitID: element.explicitID,
        props: props,
        children: children,
        handlers: handlers,
        virtualListSource: nil,
        frame: frame
      )
    }

    var emitted: [CoalescedNativeNode] = []
    emitEngineElement(
      element,
      parentOrigin: parentOrigin,
      colorScheme: colorScheme,
      usesNativeMenuPicker: usesNativeMenuPicker,
      hoistedOverlays: &hoistedOverlays,
      into: &emitted
    )
    if var first = emitted.first, emitted.count == 1 {
      first.key = makeKey(kind: first.kind, explicitID: first.explicitID, index: 0)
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
      frame: localFrame(element.frame, relativeTo: parentOrigin)
    )
  }

  private static func collectEngineChildren(
    of element: Element,
    parentOrigin: Point,
    colorScheme: ColorScheme,
    usesNativeMenuPicker: Bool,
    hoistedOverlays: inout [CoalescedNativeNode],
    into result: inout [CoalescedNativeNode]
  ) {
    if element.kind == .layer && element.children.count == 2 {
      let ordered = element.props.layerBehind
        ? [element.children[1], element.children[0]]
        : [element.children[0], element.children[1]]
      for child in ordered {
        emitEngineElement(
          child,
          parentOrigin: parentOrigin,
          colorScheme: colorScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          hoistedOverlays: &hoistedOverlays,
          into: &result
        )
      }
      return
    }

    if element.kind == .zStack && element.children.count > 1
      && element.children.contains(where: { $0.props.zIndex != 0 })
    {
      let sortedIndices = element.children.indices.sorted { lhs, rhs in
        let lz = element.children[lhs].props.zIndex
        let rz = element.children[rhs].props.zIndex
        return lz == rz ? lhs < rhs : lz < rz
      }
      for idx in sortedIndices {
        emitEngineElement(
          element.children[idx],
          parentOrigin: parentOrigin,
          colorScheme: colorScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          hoistedOverlays: &hoistedOverlays,
          into: &result
        )
      }
      return
    }

    for child in element.children {
      emitEngineElement(
        child,
        parentOrigin: parentOrigin,
        colorScheme: colorScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        hoistedOverlays: &hoistedOverlays,
        into: &result
      )
    }
  }

  private static func emitEngineElement(
    _ element: Element,
    parentOrigin: Point,
    colorScheme: ColorScheme,
    usesNativeMenuPicker: Bool,
    hoistedOverlays: inout [CoalescedNativeNode],
    into result: inout [CoalescedNativeNode]
  ) {
    let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme

    if element.kind == .empty {
      return
    }

    if element.kind == .spacer && !needsEngineContainerNode(element) {
      return
    }

    // Active or inactive `.presentation`: anchor stays in main tree; active panel is hoisted.
    let bypassNativeMenuPicker =
      (element.props.semanticControl?.kind == "menu" && !usesNativeMenuPicker)
    if element.kind == .presentation,
      (element.props.semanticControl == nil || bypassNativeMenuPicker),
      !element.children.isEmpty
    {
      var anchorEl = element.children[0]
      if let sec = element.secondaryAction, anchorEl.secondaryAction == nil {
        anchorEl.secondaryAction = sec
      }
      emitEngineElement(
        anchorEl,
        parentOrigin: parentOrigin,
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        hoistedOverlays: &hoistedOverlays,
        into: &result
      )
      if element.children.count >= 2 {
        let overlaySeq = hoistedOverlays.count
        let overlayKey: AnyHashable = element.presentationID.map { AnyHashable($0) }
          ?? AnyHashable("engine-overlay-\(overlaySeq)")
        var panelEl = element.children[1]
        if element.dismissOnAction, let dismiss = element.dismissPresentation {
          wrapActionsWithDismiss(&panelEl, dismiss: dismiss)
        }
        var panelNode = coalesceEngineRootNode(
          panelEl,
          parentOrigin: .zero,
          colorScheme: effectiveScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          hoistedOverlays: &hoistedOverlays
        )
        panelNode.key = .explicit(overlayKey)
        panelNode.explicitID = overlayKey
        panelNode.subtreeFlags.insert(.hasPresentation)
        hoistedOverlays.append(panelNode)
      }
      return
    }

    // Semantic interactive controls (Toggle, Checkbox, Slider, Progress, native Menu Picker).
    if let semantic = element.props.semanticControl {
      let semanticKind: NativeNodeKind?
      switch semantic.kind {
      case "switch", "toggle": semanticKind = .toggle
      case "checkbox": semanticKind = .checkbox
      case "slider": semanticKind = .slider
      case "progressLinear", "progress", "progressCircular": semanticKind = .progress
      case "menu": semanticKind = usesNativeMenuPicker ? .picker : nil
      default: semanticKind = nil
      }
      if let kind = semanticKind {
        let frame = localFrame(element.frame, relativeTo: parentOrigin)
        let handlers = extractHandlers(from: element)
        var props = extractEngineLayoutProps(
          from: element,
          kind: kind,
          frame: frame,
          colorScheme: effectiveScheme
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
            frame: frame
          )
        )
        return
      }
    }

    // Pure layout containers: flatten when they carry no visual chrome or interaction,
    // otherwise emit as a plain absolute-positioning `.container`.
    if isEngineLayoutContainerKind(element.kind) {
      if !needsEngineContainerNode(element) {
        let beforeCount = result.count
        collectEngineChildren(
          of: element,
          parentOrigin: parentOrigin,
          colorScheme: effectiveScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          hoistedOverlays: &hoistedOverlays,
          into: &result
        )
        if let eid = element.explicitID,
          result.count == beforeCount + 1,
          result[beforeCount].explicitID == nil
        {
          result[beforeCount].explicitID = eid
        }
        // Propagate stack spacing onto a single unwrapped `.virtualList` child.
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
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .container,
        frame: frame,
        colorScheme: effectiveScheme
      )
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
        colorScheme: effectiveScheme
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
          colorScheme: effectiveScheme,
          usesNativeMenuPicker: usesNativeMenuPicker,
          hoistedOverlays: &hoistedOverlays,
          into: &contentNodes
        )

        if contentNodes.count == 1 && contentNodes[0].kind == .virtualList {
          var listNode = contentNodes[0]
          let listW = max(listNode.frame?.width ?? 0, visibleW)
          let listH = max(listNode.frame?.height ?? 0, visibleH)
          listNode.frame = Rect(x: insets.leading, y: insets.top, width: listW, height: listH)
          listNode.key = makeKey(kind: .virtualList, explicitID: listNode.explicitID, index: 0)
          scrollChildren = [listNode]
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
        colorScheme: effectiveScheme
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
        colorScheme: effectiveScheme,
        usesNativeMenuPicker: usesNativeMenuPicker,
        hoistedOverlays: &hoistedOverlays,
        into: &children
      )
      assignFlattenedKeys(&children)
      let handlers = extractHandlers(from: element)
      var props = extractEngineLayoutProps(
        from: element,
        kind: .button,
        frame: frame,
        colorScheme: effectiveScheme
      )
      props.isStyledButton = true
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
          frame: frame
        )
      )
      return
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
      colorScheme: effectiveScheme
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
        frame: frame
      )
    )
  }

  /// Extracts strictly visual, content, control, scroll, and interaction properties
  /// without setting native layout-container props (`fillWidth`, `fillHeight`,
  /// `nonSizingLayer`, `padding`, `margin`, `spacing`, `flex`, `width`/`height`).
  private static func extractEngineLayoutProps(
    from element: Element,
    kind: NativeNodeKind,
    frame: Rect,
    colorScheme: ColorScheme
  ) -> NativeNodeProps {
    let ep = element.props
    var p = NativeNodeProps()

    p.text = ep.renderedText ?? ep.text
    p.textRuns = ep.textRuns
    p.placeholder = ep.placeholder
    p.font = ep.font
    p.textAlignment = ep.textAlignment
    p.lineLimit = ep.lineLimit
    p.lineSpacing = ep.lineSpacing
    p.tracking = ep.tracking
    p.underline = ep.underline
    p.strikethrough = ep.strikethrough
    p.fixedWidth = ep.fixedWidth
    p.multiline = ep.multiline
    p.secure = ep.secure
    p.plainTextField = ep.plainTextField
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
    p.aspectFit = ep.aspectFit
    p.gradient = ep.gradient
    if kind == .path {
      if !ep.path.commands.isEmpty {
        p.pathCommands = ep.path.commands
      } else if let builder = element.pathBuilder {
        let baseRect = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
        p.pathCommands = builder(baseRect).commands
      }
    }

    p.accessibilityLabel = ep.accessibilityLabel
    p.tooltip = ep.help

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
