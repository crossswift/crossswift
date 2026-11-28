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
}

/// Latest live Swift closures bound to a retained native node.
struct NativeNodeHandlers {
  var action: (() -> Void)?
  var hoverAction: ((Bool) -> Void)?
  var textAction: ((String) -> Void)?
  var boolAction: ((Bool) -> Void)?
  var doubleAction: ((Double, Bool) -> Void)?
  var intAction: ((Int) -> Void)?

  mutating func mergeOuter(_ outer: NativeNodeHandlers) {
    if action == nil { action = outer.action }
    if hoverAction == nil { hoverAction = outer.hoverAction }
    if textAction == nil { textAction = outer.textAction }
    if boolAction == nil { boolAction = outer.boolAction }
    if doubleAction == nil { doubleAction = outer.doubleAction }
    if intAction == nil { intAction = outer.intAction }
  }
}

/// Collapses SwiftUI's deep modifier wrapper chains (`.padding`, `.frame`,
/// `.layer` background shapes, `.opacity`, `.cornerRadius`, `.border`,
/// `.onTapGesture`, `.onHover`) into a shallow pure-native control tree.
enum NativeNodeCoalescer {
  static func coalesce(
    _ element: Element,
    siblingIndex: Int = 0,
    proposedSize: Size? = nil
  ) -> CoalescedNativeNode {
    // 0. Expand `.geometry` (used by `GeometryReader` and `Canvas`) using the
    // best available frame size so Canvas paths and geometry-driven views materialize.
    if element.kind == .geometry, let builder = element.geometryBuilder {
      let w = element.props.frameWidth ?? proposedSize?.width ?? element.props.idealWidth ?? 300
      let h = element.props.frameHeight ?? proposedSize?.height ?? element.props.idealHeight ?? 200
      var built = builder(CGRect(x: 0, y: 0, width: w, height: h))
      built = normalize(built)
      resolveEnvironment(&built)
      return coalesce(built, siblingIndex: siblingIndex, proposedSize: Size(width: w, height: h))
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
            foldOuter(element, onto: &child)
            return child
          }
          return wrapAsContainer(element, children: [child], siblingIndex: siblingIndex)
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
            foldOuter(element, onto: &child)
            return child
          }
        }
      }
      // General multi-child `.layer` becomes a `.zStack` with proper back-to-front order.
      let c0 = coalesce(contentEl, siblingIndex: 0, proposedSize: proposedSize)
      let c1 = coalesce(auxEl, siblingIndex: 1, proposedSize: proposedSize)
      let ordered = element.props.layerBehind ? [c1, c0] : [c0, c1]
      var props = extractProps(from: element, kind: .zStack)
      let handlers = extractHandlers(from: element)
      props.hasTapAction = handlers.action != nil
      props.hasHoverAction = handlers.hoverAction != nil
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
      let childProposed: Size?
      if element.kind == .frame,
        (element.props.frameWidth != nil || element.props.frameHeight != nil)
      {
        childProposed = Size(
          width: element.props.frameWidth ?? proposedSize?.width ?? 300,
          height: element.props.frameHeight ?? proposedSize?.height ?? 200
        )
      } else {
        childProposed = proposedSize
      }
      var child = coalesce(element.children[0], siblingIndex: siblingIndex, proposedSize: childProposed)
      if canFoldOuter(element, onto: child) {
        foldOuter(element, onto: &child)
        return child
      }
      return wrapAsContainer(element, children: [child], siblingIndex: siblingIndex)
    }

    // 4. Direct mapping for concrete native controls and containers.
    // Convert SF Symbols (`sf://...`) and vector SVG images directly into GPU `.path` nodes.
    if element.kind == .image, !element.props.imagePath.isEmpty,
      let vec = VectorImage.load(element.props.imagePath), !vec.layers.isEmpty
    {
      var props = extractProps(from: element, kind: .path)
      let targetW = props.width ?? proposedSize?.width ?? element.props.font.map { Double($0.size) } ?? 16
      let targetH = props.height ?? proposedSize?.height ?? targetW
      let bw = max(1.0, Double(vec.bounds.width))
      let bh = max(1.0, Double(vec.bounds.height))
      let scale = min(targetW / bw, targetH / bh)
      let tx = (targetW - bw * scale) * 0.5 - Double(vec.bounds.minX) * scale
      let ty = (targetH - bh * scale) * 0.5 - Double(vec.bounds.minY) * scale
      var combined: [Double] = []
      var strokeW = 0.0
      for layer in vec.layers {
        let scaled = layer.path.transformed(a: scale, b: 0, c: 0, d: scale, tx: tx, ty: ty)
        combined.append(contentsOf: scaled.commands)
        if layer.strokeWidth > 0 { strokeW = max(strokeW, layer.strokeWidth * scale) }
      }
      props.pathCommands = combined
      props.width = targetW
      props.height = targetH
      if strokeW > 0 {
        props.borderWidth = strokeW
        props.borderColor = props.foreground ?? .primary
        props.background = nil
      } else {
        props.background = props.foreground ?? .primary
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

    let kind = mapKind(element)
    var props = extractProps(from: element, kind: kind, proposedSize: proposedSize)
    let handlers = extractHandlers(from: element)
    props.hasTapAction = handlers.action != nil
    props.hasHoverAction = handlers.hoverAction != nil
    props.hasTextAction = handlers.textAction != nil
    props.hasBoolAction = handlers.boolAction != nil
    props.hasDoubleAction = handlers.doubleAction != nil
    props.hasIntAction = handlers.intAction != nil

    var children: [CoalescedNativeNode] = []
    if kind != .virtualList && kind != .text && kind != .textField && kind != .image
      && kind != .spacer && kind != .path && kind != .gradient
    {
      children.reserveCapacity(element.children.count)
      for (i, child) in element.children.enumerated() {
        if child.kind == .empty { continue }
        children.append(coalesce(child, siblingIndex: i))
      }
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
      virtualListSource: element.virtualListSource
    )
  }

  private static func isPureBackgroundShape(_ el: Element) -> Bool {
    guard (el.kind == .shape || el.kind == .gradient), el.children.isEmpty else { return false }
    guard el.action == nil, el.hoverAction == nil else { return false }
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
    p.background != nil || p.gradient != nil || p.borderWidth > 0 || p.cornerRadius > 0 || p.shadowRadius > 0
  }

  private static func applyBackgroundShape(_ shape: NodeProps, onto target: inout NativeNodeProps) {
    if let bg = shape.background, bg.opacity > 0 { target.background = bg }
    if let grad = shape.gradient { target.gradient = grad }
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
      op.background == nil && op.borderWidth == 0 && op.shadows.isEmpty && op.clipped
      && (op.cornerRadius == 0 || op.cornerRadius == cp.cornerRadius)

    // Background / border / cornerRadius conflict: if both outer and child draw chrome, keep separate.
    let outerDrawsChrome =
      !outerOnlyClipsSameRadius
      && (op.background != nil || op.borderWidth > 0 || op.cornerRadius > 0 || !op.shadows.isEmpty)
    if outerDrawsChrome && hasVisualChrome(cp) { return false }

    // Frame width/height conflict: if both specify different explicit widths or heights, keep separate.
    if let ow = op.frameWidth, let cw = cp.width, ow != cw { return false }
    if let oh = op.frameHeight, let ch = cp.height, oh != ch { return false }

    // Padding conflict:
    // - If outer has padding and child already has margin, keep separate to preserve box spacing.
    // - If outer has padding AND outer draws chrome AND child already has padding, keep separate.
    let outerHasPadding = op.padding != .zero
    if outerHasPadding && cp.margin != .zero && hasVisualChrome(cp) { return false }
    if outerHasPadding && outerDrawsChrome && cp.padding != .zero { return false }

    // Interaction conflict: if both have distinct tap or hover handlers, keep separate.
    if outer.action != nil && child.handlers.action != nil { return false }
    if outer.hoverAction != nil && child.handlers.hoverAction != nil { return false }

    return true
  }

  private static func foldOuter(_ outer: Element, onto child: inout CoalescedNativeNode) {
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
    if op.borderWidth > 0 {
      child.props.borderColor = op.borderColor
      child.props.borderWidth = op.borderWidth
    }
    if op.cornerRadius > 0 { child.props.cornerRadius = op.cornerRadius }
    if op.clipped { child.props.clipped = true }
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
      if child.kind == .container || child.kind == .zStack {
        child.props.horizontalAlignment = op.alignment.horizontal
        child.props.verticalAlignment = op.alignment.vertical
      }
    }
    if op.layoutPriority != 0 { child.props.layoutPriority = op.layoutPriority }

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
  }

  private static func wrapAsContainer(
    _ element: Element,
    children: [CoalescedNativeNode],
    siblingIndex: Int
  ) -> CoalescedNativeNode {
    var props = extractProps(from: element, kind: .container)
    let handlers = extractHandlers(from: element)
    props.hasTapAction = handlers.action != nil
    props.hasHoverAction = handlers.hoverAction != nil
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
    if let tint = semantic.tint { props.foreground = tint }
    let handlers = extractHandlers(from: element)
    props.hasBoolAction = handlers.boolAction != nil
    props.hasDoubleAction = handlers.doubleAction != nil
    props.hasIntAction = handlers.intAction != nil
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
    proposedSize: Size? = nil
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
    p.isStyledButton = (element.kind == .styledButton)

    p.foreground = ep.foreground
    p.background = ep.background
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

    p.padding = ep.padding
    p.width = ep.frameWidth
    p.height = ep.frameHeight
    p.minWidth = ep.minWidth
    p.minHeight = ep.minHeight
    p.maxWidth = ep.maxWidth
    p.maxHeight = ep.maxHeight
    p.fillWidth = ep.fillWidth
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
    p.layoutPriority = ep.layoutPriority
    p.flex = ep.flex
    p.spacerMinLength = ep.spacerMinLength

    p.scrollAxes = ep.scrollAxes
    p.showsScrollIndicators = ep.showsScrollIndicators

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
      intAction: element.semanticIntAction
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

  private static func makeKey(
    kind: NativeNodeKind,
    explicitID: AnyHashable?,
    index: Int
  ) -> NativeNodeKey {
    if let explicitID { return .explicit(explicitID) }
    return .structural(kind, index)
  }
}
