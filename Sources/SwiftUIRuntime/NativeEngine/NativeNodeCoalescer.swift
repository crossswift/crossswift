import Foundation

enum NativeNodeKey: Hashable {
  case explicit(AnyHashable)
  case structural(NativeNodeKind, Int)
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
}

/// Latest live Swift closures bound to a retained native node.
struct NativeNodeHandlers {
  var action: (() -> Void)?
  var hoverAction: ((Bool) -> Void)?
  var textAction: ((String) -> Void)?
  var boolAction: ((Bool) -> Void)?
  var doubleAction: ((Double, Bool) -> Void)?
  var intAction: ((Int) -> Void)?
  var keyAction: ((KeyPress) -> KeyPress.Result)?
  var submitAction: (() -> Void)?
  var scrollGeometryHandlers: [(ScrollGeometry) -> Void] = []

  mutating func mergeOuter(_ outer: NativeNodeHandlers) {
    if action == nil { action = outer.action }
    if hoverAction == nil { hoverAction = outer.hoverAction }
    if textAction == nil { textAction = outer.textAction }
    if boolAction == nil { boolAction = outer.boolAction }
    if doubleAction == nil { doubleAction = outer.doubleAction }
    if intAction == nil { intAction = outer.intAction }
    if submitAction == nil { submitAction = outer.submitAction }
    if !outer.scrollGeometryHandlers.isEmpty {
      scrollGeometryHandlers.append(contentsOf: outer.scrollGeometryHandlers)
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
  struct OptionalSize {
    var width: Double?
    var height: Double?
  }

  static func coalesce(
    _ element: Element,
    siblingIndex: Int = 0,
    proposedSize: OptionalSize? = nil
  ) -> CoalescedNativeNode {
    // 0. Expand `.geometry` (used by `GeometryReader` and `Canvas`) using the
    // best available frame size so Canvas paths and geometry-driven views materialize.
    if element.kind == .geometry, let builder = element.geometryBuilder {
      let w = element.props.frameWidth ?? proposedSize?.width ?? element.props.idealWidth ?? 300
      let h = element.props.frameHeight ?? proposedSize?.height ?? element.props.idealHeight ?? 200
      var built = builder(CGRect(x: 0, y: 0, width: w, height: h))
      built = normalize(built)
      resolveEnvironment(&built)
      return coalesce(
        built, siblingIndex: siblingIndex, proposedSize: OptionalSize(width: w, height: h))
    }

    // 1. Semantic controls (Switch/Toggle, CheckBox, Slider, Progress, Menu/Picker)
    // take priority BEFORE single-child frame/padding folding, because controls like
    // Slider and ProgressView attach `semanticControl` onto a `.frame` wrapper.
    if let semantic = element.props.semanticControl {
      switch semantic.kind {
      case "switch", "toggle":
        return makeSemanticNode(.toggle, from: element, semantic: semantic, siblingIndex: siblingIndex)
      case "checkbox":
        return makeSemanticNode(.checkbox, from: element, semantic: semantic, siblingIndex: siblingIndex)
      case "slider":
        return makeSemanticNode(.slider, from: element, semantic: semantic, siblingIndex: siblingIndex)
      case "progressLinear", "progress":
        return makeSemanticNode(.progress, from: element, semantic: semantic, siblingIndex: siblingIndex)
      case "progressCircular":
        var node = makeSemanticNode(.progress, from: element, semantic: semantic, siblingIndex: siblingIndex)
        node.props.isIndeterminate = true
        return node
      case "menu":
        return makeSemanticNode(.picker, from: element, semantic: semantic, siblingIndex: siblingIndex)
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
        var child = coalesce(contentEl, siblingIndex: siblingIndex, proposedSize: proposedSize)
        if !hasVisualChrome(child.props) {
          applyBackgroundShape(auxEl.props, onto: &child.props)
          if canFoldOuter(element, onto: child) {
            foldOuter(element, onto: &child, proposedSize: proposedSize)
            return child
          }
          return wrapAsContainer(element, children: [child], siblingIndex: siblingIndex, proposedSize: proposedSize)
        }
      } else if !element.props.layerBehind, isPureBorderOverlayShape(auxEl) {
        var child = coalesce(contentEl, siblingIndex: siblingIndex, proposedSize: proposedSize)
        if child.props.borderWidth == 0 {
          child.props.borderColor = auxEl.props.borderColor
          child.props.borderWidth = auxEl.props.borderWidth
          if auxEl.props.cornerRadius > 0 && child.props.cornerRadius == 0 {
            child.props.cornerRadius = auxEl.props.cornerRadius
          }
          if canFoldOuter(element, onto: child) {
            foldOuter(element, onto: &child, proposedSize: proposedSize)
            return child
          }
        }
      }
      // General multi-child `.layer` becomes a `.zStack` with proper back-to-front order.
      // The auxiliary `.background` / `.overlay` layer never expands its parent's intrinsic size.
      let c0 = coalesce(contentEl, siblingIndex: 0, proposedSize: proposedSize)
      var c1 = coalesce(auxEl, siblingIndex: 1, proposedSize: proposedSize)
      c1.props.nonSizingLayer = true
      let ordered = element.props.layerBehind ? [c1, c0] : [c0, c1]
      var props = extractProps(from: element, kind: .zStack, proposedSize: proposedSize)
      let handlers = extractHandlers(from: element)
      props.hasTapAction = handlers.action != nil
      props.hasHoverAction = handlers.hoverAction != nil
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
      if let fw = element.props.frameWidth { nextW = fw }
      if let fh = element.props.frameHeight { nextH = fh }
      if element.props.padding != .zero {
        if let w = nextW {
          nextW = max(0, w - element.props.padding.leading - element.props.padding.trailing)
        }
        if let h = nextH {
          nextH = max(0, h - element.props.padding.top - element.props.padding.bottom)
        }
      }
      let childProposed: OptionalSize? =
        (nextW != nil || nextH != nil) ? OptionalSize(width: nextW, height: nextH) : nil
      var child = coalesce(element.children[0], siblingIndex: siblingIndex, proposedSize: childProposed)
      if canFoldOuter(element, onto: child) {
        foldOuter(element, onto: &child, proposedSize: proposedSize)
        return child
      }
      return wrapAsContainer(element, children: [child], siblingIndex: siblingIndex, proposedSize: proposedSize)
    }

    // 4. Direct mapping for concrete native controls and containers.
    // Convert SF Symbols (`sf://...`) and vector SVG images directly into GPU `.path` nodes.
    if element.kind == .image, !element.props.imagePath.isEmpty,
      let vec = VectorImage.load(element.props.imagePath), !vec.layers.isEmpty
    {
      var props = extractProps(from: element, kind: .path, proposedSize: proposedSize)
      let fontSz = element.props.font.map { Double($0.size) }
      // Non-resizable SF Symbols size from their explicit `.frame` or `.font`, never
      // stretching to an enclosing GeometryReader / ZStack `proposedSize`.
      let explicitW = props.width
      let explicitH = props.height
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
      let bw = max(1.0, Double(vec.bounds.width))
      let bh = max(1.0, Double(vec.bounds.height))
      let rawStrokeBase = vec.layers.reduce(0.0) { max($0, $1.strokeWidth) }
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
      let approxScale = min(targetW / bw, targetH / bh)
      let estStrokeW = rawStrokeBase > 0 ? max(1.0, rawStrokeBase * approxScale * weightScale) : 0.0
      let insetW = max(1.0, targetW - estStrokeW)
      let insetH = max(1.0, targetH - estStrokeW)
      let scale = min(insetW / bw, insetH / bh)
      let tx = (targetW - bw * scale) * 0.5 - Double(vec.bounds.minX) * scale
      let ty = (targetH - bh * scale) * 0.5 - Double(vec.bounds.minY) * scale
      var combined: [Double] = []
      var strokeW = 0.0
      for layer in vec.layers {
        let scaled = layer.path.transformed(a: scale, b: 0, c: 0, d: scale, tx: tx, ty: ty)
        combined.append(contentsOf: scaled.commands)
        if layer.strokeWidth > 0 {
          strokeW = max(strokeW, max(1.0, layer.strokeWidth * scale * weightScale))
        }
      }
      let tint = props.foreground ?? .primary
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
        props.pathFillRule = 0
      }
      let handlers = extractHandlers(from: element)
      props.hasTapAction = handlers.action != nil
      props.hasHoverAction = handlers.hoverAction != nil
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
      var props = extractProps(from: element, kind: .container, proposedSize: proposedSize)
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
      var props = extractProps(from: element, kind: .path, proposedSize: proposedSize)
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
    var props = extractProps(from: element, kind: kind, proposedSize: proposedSize)
    let handlers = extractHandlers(from: element)
    props.hasTapAction = handlers.action != nil
    props.hasHoverAction = handlers.hoverAction != nil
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
      let childProposed: OptionalSize?
      switch kind {
      case .zStack, .container:
        childProposed = (innerW != nil || innerH != nil) ? OptionalSize(width: innerW, height: innerH) : nil
      case .vStack:
        childProposed = innerW.map { OptionalSize(width: $0, height: nil) }
      case .hStack:
        childProposed = innerH.map { OptionalSize(width: nil, height: $0) }
      default:
        childProposed = nil
      }
      children.reserveCapacity(element.children.count)
      for (i, child) in element.children.enumerated() {
        if child.kind == .empty { continue }
        children.append(coalesce(child, siblingIndex: i, proposedSize: childProposed))
      }
    }

    // Apply `safeAreaInset` scroll content insets as inner margins on the scroll child so
    // native ScrollViewer content starts below floating headers and clears floating footers.
    if kind == .scrollView, element.props.scrollContentInsets != .zero, !children.isEmpty {
      children[0].props.margin = addInsets(
        children[0].props.margin, element.props.scrollContentInsets)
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
      }
      if list.explicitID == nil { list.explicitID = element.explicitID }
      return list
    }

    let key = makeKey(kind: kind, explicitID: element.explicitID, index: siblingIndex)
    return CoalescedNativeNode(
      kind: kind,
      key: key,
      explicitID: element.explicitID,
      props: props,
      children: children,
      handlers: handlers,
      virtualListSource: element.virtualListSource,
      hostedAdapter: kind == .hostedView ? element.hostedViewAdapter : nil
    )
  }

  private static func isPureBackgroundShape(_ el: Element) -> Bool {
    guard (el.kind == .shape || el.kind == .gradient), el.children.isEmpty else { return false }
    guard el.action == nil, el.hoverAction == nil else { return false }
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
    let outerDrawsChrome =
      !outerOnlyClipsSameRadius
      && (op.background != nil || op.borderWidth > 0 || op.cornerRadius > 0 || !op.shadows.isEmpty || op.isGlassSurface)
    if outerDrawsChrome && hasVisualChrome(cp) { return false }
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
    // - If outer has padding and child already has explicit width/height, keep separate so
    //   padding expands outside the child's fixed frame (SwiftUI content-box, not WinUI border-box).
    // - If outer has padding and child already has margin, keep separate to preserve box spacing.
    // - If outer has padding AND outer draws chrome AND child already has padding, keep separate.
    let outerHasPadding = op.padding != .zero
    if outerHasPadding && (cp.width != nil || cp.height != nil) { return false }
    if outerHasPadding && cp.margin != .zero && hasVisualChrome(cp) { return false }
    if outerHasPadding && outerDrawsChrome && cp.padding != .zero { return false }

    // Interaction conflict: if both have distinct tap or hover handlers, keep separate.
    if outer.action != nil && child.handlers.action != nil { return false }
    if outer.hoverAction != nil && child.handlers.hoverAction != nil { return false }

    return true
  }

  private static func foldOuter(
    _ outer: Element,
    onto child: inout CoalescedNativeNode,
    proposedSize: OptionalSize? = nil
  ) {
    let op = outer.props

    // Padding outside an already-painted box becomes outer margin; otherwise inner padding.
    if op.padding != .zero {
      if hasVisualChrome(child.props) {
        child.props.margin = addInsets(child.props.margin, op.padding)
      } else {
        child.props.padding = addInsets(child.props.padding, op.padding)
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

    // Frame & alignment
    if let w = op.frameWidth { child.props.width = w }
    if let h = op.frameHeight { child.props.height = h }
    if let mw = op.minWidth { child.props.minWidth = mw }
    if let mh = op.minHeight { child.props.minHeight = mh }
    if let mw = op.maxWidth { child.props.maxWidth = mw }
    if let mh = op.maxHeight { child.props.maxHeight = mh }
    if op.fillWidth { child.props.fillWidth = true }
    if op.fillHeight { child.props.fillHeight = true }
    if outer.kind == .frame {
      child.props.alignment = op.alignment
      if child.kind == .container {
        child.props.horizontalAlignment = op.alignment.horizontal
        child.props.verticalAlignment = op.alignment.vertical
      }
    }
    if op.layoutPriority != 0 { child.props.layoutPriority = op.layoutPriority }
    if op.offsetX != 0 { child.props.offsetX += op.offsetX }
    if op.offsetY != 0 { child.props.offsetY += op.offsetY }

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
    child.props.hasHoverAction = child.handlers.hoverAction != nil
    child.props.hasScrollGeometryHandler = !child.handlers.scrollGeometryHandlers.isEmpty
  }

  private static func wrapAsContainer(
    _ element: Element,
    children: [CoalescedNativeNode],
    siblingIndex: Int,
    proposedSize: OptionalSize? = nil
  ) -> CoalescedNativeNode {
    var props = extractProps(from: element, kind: .container, proposedSize: proposedSize)
    let handlers = extractHandlers(from: element)
    props.hasTapAction = handlers.action != nil
    props.hasHoverAction = handlers.hoverAction != nil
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
    siblingIndex: Int
  ) -> CoalescedNativeNode {
    var props = extractProps(from: element, kind: kind)
    props.text = semantic.title
    props.boolValue = semantic.boolValue
    props.doubleValue = semantic.doubleValue
    props.minValue = semantic.minValue
    props.maxValue = semantic.maxValue
    props.stepValue = semantic.stepValue
    props.isIndeterminate = semantic.isIndeterminate
    props.pickerItems = semantic.items
    props.selectedIndex = semantic.intValue
    if let tint = semantic.tint, kind != .picker { props.foreground = tint }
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
    case .zStack, .grid, .customLayout, .geometry, .presentation: return .zStack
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
    proposedSize: OptionalSize? = nil
  ) -> NativeNodeProps {
    let ep = element.props
    var p = NativeNodeProps()
    p.text = ep.renderedText ?? ep.text
    p.placeholder = ep.placeholder
    p.font = ep.font
    p.textAlignment = ep.textAlignment
    p.lineLimit = ep.lineLimit
    p.multiline = ep.multiline
    p.secure = ep.secure
    p.plainTextField = ep.plainTextField
    p.focusRequested = ep.focusRequested
    p.isStyledButton = (element.kind == .styledButton)

    p.foreground = ep.foreground
    p.background = ep.background
    if kind == .shape && p.background == nil && ep.gradient == nil && ep.borderWidth == 0 {
      p.background = ep.foreground ?? .primary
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
    p.height = ep.frameHeight
    p.minWidth = ep.minWidth
    p.minHeight = ep.minHeight
    p.maxWidth = ep.maxWidth
    p.maxHeight = ep.maxHeight
    p.fillWidth = ep.fillWidth || (kind == .textField && ep.frameWidth == nil)
    p.fillHeight = ep.fillHeight
    p.spacing = ep.spacing
    if kind == .zStack || kind == .container {
      p.horizontalAlignment = ep.alignment.horizontal
      p.verticalAlignment = ep.alignment.vertical
    } else {
      p.horizontalAlignment = ep.horizontalAlignment
      p.verticalAlignment = ep.verticalAlignment
    }
    p.alignment = ep.alignment
    p.offsetX = ep.offsetX
    p.offsetY = ep.offsetY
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
        let w = ep.frameWidth ?? proposedSize?.width ?? ep.idealWidth ?? 24
        let h = ep.frameHeight ?? proposedSize?.height ?? ep.idealHeight ?? 24
        p.pathCommands = builder(CGRect(x: 0, y: 0, width: w, height: h)).commands
      }
    }

    p.accessibilityLabel = ep.accessibilityLabel
    p.tooltip = ep.help

    if kind == .virtualList, let source = element.virtualListSource {
      p.virtualListCount = source.count
      p.virtualListAxis = source.axis
      p.virtualListSpacing = source.spacing
      p.virtualListGridLanes = source.gridLanes
      p.virtualListRevision = source.revision
    }
    return p
  }

  private static func extractHandlers(from element: Element) -> NativeNodeHandlers {
    NativeNodeHandlers(
      action: element.action,
      hoverAction: element.hoverAction,
      textAction: element.textAction,
      boolAction: element.semanticBoolAction,
      doubleAction: element.semanticDoubleAction,
      intAction: element.semanticIntAction,
      keyAction: element.keyAction,
      submitAction: element.submitAction,
      scrollGeometryHandlers: element.scrollGeometryHandlers
    )
  }

  private static func addInsets(_ a: EdgeInsets, _ b: EdgeInsets) -> EdgeInsets {
    EdgeInsets(
      top: a.top + b.top,
      leading: a.leading + b.leading,
      bottom: a.bottom + b.bottom,
      trailing: a.trailing + b.trailing
    )
  }

  private static func subtreeWantsFillHeight(_ node: CoalescedNativeNode, depth: Int = 0) -> Bool {
    if node.props.height != nil { return false }
    if node.props.fillHeight || node.kind == .scrollView || node.kind == .virtualList {
      return true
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
}
