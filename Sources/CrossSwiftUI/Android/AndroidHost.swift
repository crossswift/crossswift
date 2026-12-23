import CSwiftUIAndroid
import Foundation
import CrossSwiftUIRuntime

private func encodeARGB(_ color: Color) -> UInt32 { color.argb }

private func finiteDouble(_ value: Double, fallback: Double = 0) -> Double {
  value.isFinite ? value : fallback
}

private func finiteArray(_ values: [Double]) -> [Double] {
  values.map { finiteDouble($0) }
}

private struct EncodedVectorLayer: Equatable, Encodable {
  let commands: [Double]
  let fill: UInt32?
  let stroke: UInt32?
  let strokeWidth: Double
  /// Dash pattern in points; nil draws a solid stroke.
  var dash: [Double]? = nil
}

private struct EncodedAlertAction: Equatable, Encodable {
  let title: String
  let role: String
  let enabled: Bool
}

private struct SnapshotDeltaEnvelope: Encodable {
  let mode: SnapshotDeltaMode
  let order: [String]?
  let upserts: [String: RenderNode]?
  let childOrders: [String: [String]]?
  let removes: [String]?
  let hasActiveAnimations: Bool
}

private struct RenderNode: Equatable, Encodable {
  let id: Int
  let kind: String
  let button: Bool
  let text: String
  let placeholder: String?
  let secure: Bool
  let multiline: Bool
  let plainTextField: Bool
  /// The color scheme this node resolved, when it is a text field. Compose's
  /// renderers paint a field's placeholder and inset themselves and used to
  /// read the system setting instead; a page that forces a scheme on a device
  /// set the other way then painted light chrome on a dark page. nil means the
  /// node said nothing, and the host falls back to the system value.
  let dark: Bool?
  let imagePath: String?
  let vectorBounds: [Double]?
  let vectorLayers: [EncodedVectorLayer]?
  let x, y, width, height: Double
  let fontSize: Double
  let fontFamily: String
  let fontWeight: Int
  let alignment: String
  let lineSpacing: Double
  let lineLimit: Int?
  let enabled: Bool
  let opacity: Double
  let blurRadius: Double
  let rotation: Double
  let scaleX: Double
  let scaleY: Double
  let clipCommands: [Double]?
  let shadowColor: UInt32?
  let shadowRadius: Double
  let shadowX: Double
  let shadowY: Double
  let foreground: UInt32?
  let background: UInt32?
  let borderColor: UInt32?
  let borderWidth: Double
  let cornerRadius: Double
  let accessibilityLabel: String
  let accessibilityHidden: Bool
  let draggable: Bool
  // Scroll & clip container properties
  let scrollVertical: Bool
  let scrollHorizontal: Bool
  let scrollOffsetX: Double
  let scrollOffsetY: Double
  let contentWidth: Double
  let contentHeight: Double
  // Gradient properties
  let gradientKind: String?
  let gradientColors: [UInt32]?
  let gradientStops: [Double]?
  let gradientStartX: Double
  let gradientStartY: Double
  let gradientEndX: Double
  let gradientEndY: Double
  // Semantic control properties (dual-style Android Native M3 / iOS-like)
  let boolValue: Bool
  let doubleValue: Double
  let minValue: Double
  let maxValue: Double
  let stepValue: Double
  let intValue: Int
  let items: [String]?
  let itemIcons: [String]?
  let title: String?
  let subtitle: String?
  let styleName: String?
  let tint: UInt32?
  let canGoBack: Bool
  let isIndeterminate: Bool
  let alertActions: [EncodedAlertAction]?

  private enum CodingKeys: String, CodingKey {
    case id, kind, button, text, placeholder, secure, multiline, plainTextField, imagePath, dark
    case vectorBounds, vectorLayers, x, y, width, height
    case fontSize, fontFamily, fontWeight, alignment, lineSpacing, lineLimit
    case enabled, opacity, blurRadius, rotation, scaleX, scaleY
    case clipCommands, shadowColor, shadowRadius, shadowX, shadowY
    case foreground, background, borderColor, borderWidth, cornerRadius
    case accessibilityLabel, accessibilityHidden, draggable
    case scrollVertical, scrollHorizontal, scrollOffsetX, scrollOffsetY
    case contentWidth, contentHeight
    case gradientKind, gradientColors, gradientStops
    case gradientStartX, gradientStartY, gradientEndX, gradientEndY
    case boolValue, doubleValue, minValue, maxValue, stepValue, intValue
    case items, itemIcons, title, subtitle, styleName, tint
    case canGoBack, isIndeterminate, alertActions
  }

  /// Compact encoding omits default/zero/false/empty values to shrink JNI JSON payloads.
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(kind, forKey: .kind)
    if button { try c.encode(true, forKey: .button) }
    if !text.isEmpty { try c.encode(text, forKey: .text) }
    try c.encodeIfPresent(placeholder, forKey: .placeholder)
    if secure { try c.encode(true, forKey: .secure) }
    if multiline { try c.encode(true, forKey: .multiline) }
    if plainTextField { try c.encode(true, forKey: .plainTextField) }
    try c.encodeIfPresent(dark, forKey: .dark)
    try c.encodeIfPresent(imagePath, forKey: .imagePath)
    try c.encodeIfPresent(vectorBounds, forKey: .vectorBounds)
    try c.encodeIfPresent(vectorLayers, forKey: .vectorLayers)
    if x != 0 { try c.encode(x, forKey: .x) }
    if y != 0 { try c.encode(y, forKey: .y) }
    if width != 0 { try c.encode(width, forKey: .width) }
    if height != 0 { try c.encode(height, forKey: .height) }
    if fontSize != 14.0 { try c.encode(fontSize, forKey: .fontSize) }
    if fontFamily != "Segoe UI" { try c.encode(fontFamily, forKey: .fontFamily) }
    if fontWeight != 400 { try c.encode(fontWeight, forKey: .fontWeight) }
    if alignment != "leading" { try c.encode(alignment, forKey: .alignment) }
    if lineSpacing != 0 { try c.encode(lineSpacing, forKey: .lineSpacing) }
    try c.encodeIfPresent(lineLimit, forKey: .lineLimit)
    if !enabled { try c.encode(false, forKey: .enabled) }
    if opacity != 1 { try c.encode(opacity, forKey: .opacity) }
    if blurRadius != 0 { try c.encode(blurRadius, forKey: .blurRadius) }
    if rotation != 0 { try c.encode(rotation, forKey: .rotation) }
    if scaleX != 1 { try c.encode(scaleX, forKey: .scaleX) }
    if scaleY != 1 { try c.encode(scaleY, forKey: .scaleY) }
    try c.encodeIfPresent(clipCommands, forKey: .clipCommands)
    try c.encodeIfPresent(shadowColor, forKey: .shadowColor)
    if shadowRadius != 0 { try c.encode(shadowRadius, forKey: .shadowRadius) }
    if shadowX != 0 { try c.encode(shadowX, forKey: .shadowX) }
    if shadowY != 0 { try c.encode(shadowY, forKey: .shadowY) }
    try c.encodeIfPresent(foreground, forKey: .foreground)
    try c.encodeIfPresent(background, forKey: .background)
    try c.encodeIfPresent(borderColor, forKey: .borderColor)
    if borderWidth != 0 { try c.encode(borderWidth, forKey: .borderWidth) }
    if cornerRadius != 0 { try c.encode(cornerRadius, forKey: .cornerRadius) }
    if !accessibilityLabel.isEmpty { try c.encode(accessibilityLabel, forKey: .accessibilityLabel) }
    if accessibilityHidden { try c.encode(true, forKey: .accessibilityHidden) }
    if draggable { try c.encode(true, forKey: .draggable) }
    if scrollVertical { try c.encode(true, forKey: .scrollVertical) }
    if scrollHorizontal { try c.encode(true, forKey: .scrollHorizontal) }
    if scrollOffsetX != 0 { try c.encode(scrollOffsetX, forKey: .scrollOffsetX) }
    if scrollOffsetY != 0 { try c.encode(scrollOffsetY, forKey: .scrollOffsetY) }
    if contentWidth != 0 { try c.encode(contentWidth, forKey: .contentWidth) }
    if contentHeight != 0 { try c.encode(contentHeight, forKey: .contentHeight) }
    try c.encodeIfPresent(gradientKind, forKey: .gradientKind)
    try c.encodeIfPresent(gradientColors, forKey: .gradientColors)
    try c.encodeIfPresent(gradientStops, forKey: .gradientStops)
    if gradientStartX != 0 { try c.encode(gradientStartX, forKey: .gradientStartX) }
    if gradientStartY != 0 { try c.encode(gradientStartY, forKey: .gradientStartY) }
    if gradientEndX != 0 { try c.encode(gradientEndX, forKey: .gradientEndX) }
    if gradientEndY != 1 { try c.encode(gradientEndY, forKey: .gradientEndY) }
    if boolValue { try c.encode(true, forKey: .boolValue) }
    if doubleValue != 0 { try c.encode(doubleValue, forKey: .doubleValue) }
    if minValue != 0 { try c.encode(minValue, forKey: .minValue) }
    if maxValue != 1 { try c.encode(maxValue, forKey: .maxValue) }
    if stepValue != 0 { try c.encode(stepValue, forKey: .stepValue) }
    if intValue != 0 { try c.encode(intValue, forKey: .intValue) }
    try c.encodeIfPresent(items, forKey: .items)
    try c.encodeIfPresent(itemIcons, forKey: .itemIcons)
    try c.encodeIfPresent(title, forKey: .title)
    try c.encodeIfPresent(subtitle, forKey: .subtitle)
    try c.encodeIfPresent(styleName, forKey: .styleName)
    try c.encodeIfPresent(tint, forKey: .tint)
    if canGoBack { try c.encode(true, forKey: .canGoBack) }
    if isIndeterminate { try c.encode(true, forKey: .isIndeterminate) }
    try c.encodeIfPresent(alertActions, forKey: .alertActions)
  }

  init(
    _ element: Element,
    originX: Double,
    originY: Double,
    inheritedEnabled: Bool = true,
    kindOverride: String? = nil,
    contentWidth: Double = 0,
    contentHeight: Double = 0,
    stripEffects: Bool = false
  ) {
    let props = element.props
    let font = props.font ?? .body
    let sem = props.semanticControl
    id = element.id.rawValue

    var resolvedKind: String
    var resolvedImagePath: String? = nil
    var resolvedVectorBounds: [Double]? = nil
    var resolvedVectorLayers: [EncodedVectorLayer]? = nil
    var resolvedGradKind: String? = nil
    var resolvedGradColors: [UInt32]? = nil
    var resolvedGradStops: [Double]? = nil
    var gSX = 0.0, gSY = 0.0, gEX = 0.0, gEY = 1.0

    if let kindOverride {
      resolvedKind = kindOverride
    } else if let sem {
      resolvedKind = sem.kind == "button" ? "semanticButton" : sem.kind
    } else {
      switch element.kind {
      case .button: resolvedKind = "button"
      case .styledButton: resolvedKind = "hitArea"
      case .textField: resolvedKind = "textField"
      case .shape:
        // A shape drawn by a Path (Path.stroke/fill, custom Shape) carries its
        // geometry in `pathBuilder`, not in cornerRadius. Rendering it as a
        // rounded rectangle throws that geometry away and paints a border
        // around the whole frame instead, so route it through the vector path
        // renderer the way NativeNodeCoalescer.mapKind does for the other hosts.
        if let builder = element.pathBuilder, !props.isBoxShape {
          resolvedKind = "vector"
          let frame = element.frame
          let vw = frame.width > 0 ? Double(frame.width) : Double(props.idealWidth ?? 100)
          let vh = frame.height > 0 ? Double(frame.height) : Double(props.idealHeight ?? 100)
          resolvedVectorBounds = [0, 0, vw, vh]
          let commands = builder(CGRect(x: 0, y: 0, width: vw, height: vh)).commands
          resolvedVectorLayers = [
            EncodedVectorLayer(
              commands: commands,
              fill: (props.background ?? props.foreground).flatMap { $0.opacity > 0 ? encodeARGB($0) : nil },
              stroke: props.borderWidth > 0 ? encodeARGB(props.borderColor) : nil,
              strokeWidth: props.borderWidth,
              dash: props.dash.isEmpty ? nil : props.dash
            )
          ]
        } else {
          resolvedKind = "shape"
        }
      case .gradient:
        resolvedKind = "gradient"
        if let grad = props.gradient {
          switch grad.kind {
          case .linear:
            resolvedGradKind = "linear"
            gSX = Double(grad.start.x)
            gSY = Double(grad.start.y)
            gEX = Double(grad.end.x)
            gEY = Double(grad.end.y)
          case .radial:
            resolvedGradKind = "radial"
            gSX = Double(grad.start.x)
            gSY = Double(grad.start.y)
            gEX = grad.endRadius
            gEY = grad.startRadius
          case .angular:
            resolvedGradKind = "angular"
            gSX = Double(grad.start.x)
            gSY = Double(grad.start.y)
            gEX = grad.startAngle
            gEY = grad.endAngle
          }
          resolvedGradColors = grad.colors.map(encodeARGB)
          resolvedGradStops = grad.locations.isEmpty ? nil : grad.locations
        }
      case .path:
        resolvedKind = "vector"
        let b = element.frame
        resolvedVectorBounds = [0, 0, b.width, b.height]
        resolvedVectorLayers = [
          EncodedVectorLayer(
            commands: props.path.commands,
            fill: (props.background ?? props.foreground).map(encodeARGB),
            stroke: props.borderWidth > 0 ? encodeARGB(props.borderColor) : nil,
            strokeWidth: props.borderWidth,
            dash: props.dash.isEmpty ? nil : props.dash
          )
        ]
      case .image:
        let rawPath = props.imagePath
        if !rawPath.isEmpty, let vec = VectorImage.load(rawPath) {
          resolvedKind = "vector"
          resolvedVectorBounds = [vec.bounds.minX, vec.bounds.minY, vec.bounds.width, vec.bounds.height]
          let isTemplate = rawPath.hasPrefix("sf://") || props.imageTemplate
          let tintARGB = props.foreground.map(encodeARGB)
          resolvedVectorLayers = vec.layers.map { layer in
            let fillColor: UInt32?
            if let fill = layer.fill {
              fillColor = isTemplate ? (tintARGB ?? encodeARGB(fill)) : encodeARGB(fill)
            } else {
              fillColor = nil
            }
            let strokeColor: UInt32?
            if let stroke = layer.stroke {
              strokeColor = isTemplate ? (tintARGB ?? encodeARGB(stroke)) : encodeARGB(stroke)
            } else {
              strokeColor = nil
            }
            return EncodedVectorLayer(
              commands: layer.path.commands,
              fill: fillColor,
              stroke: strokeColor,
              strokeWidth: layer.strokeWidth
            )
          }
        } else {
          resolvedKind = "image"
          resolvedImagePath = rawPath.isEmpty ? nil : rawPath
        }
      default:
        resolvedKind = "text"
      }
    }

    kind = resolvedKind
    button = resolvedKind == "button"
    text = props.renderedText ?? props.text
    placeholder = element.kind == .textField ? props.placeholder : nil
    secure = props.secure
    multiline = props.multiline
    plainTextField = props.plainTextField
    dark = props.colorSchemeOverride.map { $0 == .dark }
    imagePath = resolvedImagePath
    vectorBounds = resolvedVectorBounds.map(finiteArray)
    vectorLayers = resolvedVectorLayers?.map { layer in
      EncodedVectorLayer(
        commands: finiteArray(layer.commands),
        fill: layer.fill,
        stroke: layer.stroke,
        strokeWidth: finiteDouble(layer.strokeWidth),
        dash: layer.dash.map(finiteArray)
      )
    }
    x = finiteDouble(element.frame.minX - originX)
    y = finiteDouble(element.frame.minY - originY)
    width = finiteDouble(element.frame.width)
    height = finiteDouble(element.frame.height)
    (fontSize, fontFamily, fontWeight) = (finiteDouble(font.size, fallback: 14), font.family, Int(font.weight.value))
    switch props.textAlignment {
    case .leading: alignment = "leading"
    case .center: alignment = "center"
    case .trailing: alignment = "trailing"
    }
    lineSpacing = finiteDouble(props.lineSpacing)
    lineLimit = props.lineLimit
    enabled = inheritedEnabled && props.enabled && props.hitTesting
    opacity = stripEffects ? 1 : finiteDouble(props.opacity, fallback: 1)
    blurRadius = stripEffects ? 0 : finiteDouble(props.blurRadius)
    rotation = stripEffects ? 0 : finiteDouble(props.rotation)
    scaleX = stripEffects ? 1 : finiteDouble(props.scaleX, fallback: 1)
    scaleY = stripEffects ? 1 : finiteDouble(props.scaleY, fallback: 1)
    if let clipBuilder = element.clipPathBuilder {
      let cmds = finiteArray(
        clipBuilder(CGRect(x: 0, y: 0, width: element.frame.width, height: element.frame.height)).commands
      )
      clipCommands = cmds.isEmpty ? nil : cmds
    } else {
      clipCommands = nil
    }
    if let firstShadow = props.shadows.first, firstShadow.color.opacity > 0 {
      shadowColor = encodeARGB(firstShadow.color)
      shadowRadius = finiteDouble(firstShadow.radius)
      shadowX = finiteDouble(firstShadow.x)
      shadowY = finiteDouble(firstShadow.y)
    } else {
      shadowColor = nil
      shadowRadius = 0
      shadowX = 0
      shadowY = 0
    }
    foreground = props.foreground.map(encodeARGB)
    background = props.background.map(encodeARGB)
    borderColor = props.borderWidth > 0 ? encodeARGB(props.borderColor) : nil
    borderWidth = finiteDouble(props.borderWidth)
    let clampedCorner = max(0, min(props.cornerRadius, element.frame.width / 2, element.frame.height / 2))
    cornerRadius = finiteDouble(clampedCorner)
    if !props.accessibilityLabel.isEmpty || props.accessibilityHidden || resolvedKind != "hitArea" {
      accessibilityLabel = props.accessibilityLabel
    } else {
      accessibilityLabel = Self.inferredAccessibilityLabel(from: element)
    }
    accessibilityHidden = props.accessibilityHidden
    draggable = element.handlesPointerInput && kindOverride == "dragArea"

    scrollVertical = resolvedKind == "scroll" && props.scrollAxes.contains(.vertical)
    scrollHorizontal = resolvedKind == "scroll" && props.scrollAxes.contains(.horizontal)
    scrollOffsetX = resolvedKind == "scroll" ? finiteDouble(props.scrollOffset.x) : 0
    scrollOffsetY = resolvedKind == "scroll" ? finiteDouble(props.scrollOffset.y) : 0
    self.contentWidth = finiteDouble(contentWidth)
    self.contentHeight = finiteDouble(contentHeight)

    gradientKind = resolvedGradKind
    gradientColors = resolvedGradColors
    gradientStops = resolvedGradStops.map(finiteArray)
    gradientStartX = finiteDouble(gSX)
    gradientStartY = finiteDouble(gSY)
    gradientEndX = finiteDouble(gEX)
    gradientEndY = finiteDouble(gEY, fallback: 1)

    boolValue = sem?.boolValue ?? false
    doubleValue = finiteDouble(sem?.doubleValue ?? 0)
    if resolvedKind == "dragArea" {
      minValue = finiteDouble(element.frame.minX)
      maxValue = finiteDouble(element.frame.minY)
    } else {
      minValue = finiteDouble(sem?.minValue ?? 0)
      maxValue = finiteDouble(sem?.maxValue ?? 1, fallback: 1)
    }
    stepValue = finiteDouble(sem?.stepValue ?? 0)
    intValue = sem?.intValue ?? 0
    items = sem.flatMap { $0.items.isEmpty ? nil : $0.items }
    itemIcons = sem.flatMap { $0.itemIcons.isEmpty ? nil : $0.itemIcons }
    title = sem.flatMap { $0.title.isEmpty ? nil : $0.title }
    subtitle = sem.flatMap { $0.subtitle.isEmpty ? nil : $0.subtitle }
    styleName = sem.flatMap { $0.styleName.isEmpty ? nil : $0.styleName }
    tint = sem?.tint.flatMap { color in
      // Treat CrossSwiftUIRuntime's placeholder default accent (#0000FF) as unset so each Android style uses its native accent.
      encodeARGB(color) == 0xFF0000FF ? nil : encodeARGB(color)
    }
    canGoBack = sem?.canGoBack ?? false
    isIndeterminate = sem?.isIndeterminate ?? false
    alertActions = sem.flatMap { s in
      s.alertActions.isEmpty
        ? nil
        : s.alertActions.map { EncodedAlertAction(title: $0.title, role: $0.role, enabled: $0.enabled) }
    }
  }

  private static func inferredAccessibilityLabel(from root: Element) -> String {
    var parts: [String] = []
    func visit(_ el: Element) {
      guard el.props.visible, !el.props.accessibilityHidden else { return }
      if !el.props.accessibilityLabel.isEmpty {
        parts.append(el.props.accessibilityLabel)
        return
      }
      if el.kind == .text || el.kind == .button {
        let raw = (el.props.renderedText ?? el.props.text).trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
          parts.append(raw)
        }
      }
      for child in el.children {
        visit(child)
      }
    }
    for child in root.children {
      visit(child)
    }
    return parts.joined(separator: " ")
  }
}

private final class AndroidBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()
  let needsRenderCommands = false
  private(set) var rootOrder: [String] = []
  private(set) var items: [SnapshotTreeItem<String, RenderNode>] = []
  private(set) var resolvedStatusBarHidden: Bool? = nil
  var isInSynchronousUpdate = false
  var pendingAsyncRender: (() -> Void)?
  var onScheduleAsyncRender: (() -> Void)?

  func requestRender(_ render: @escaping () -> Void) -> Bool {
    if isInSynchronousUpdate {
      return false
    }
    pendingAsyncRender = render
    onScheduleAsyncRender?()
    return true
  }

  func perform(_ commands: [RenderCommand]) {}

  func didRender(_ root: Element) {
    rootOrder.removeAll(keepingCapacity: true)
    items.removeAll(keepingCapacity: true)
    resolvedStatusBarHidden = nil
    var seenCounts: [String: Int] = [:]
    collect(
      root,
      originX: 0,
      originY: 0,
      inheritedEnabled: true,
      seenCounts: &seenCounts,
      orderOut: &rootOrder
    )
  }

  private func emitNode(
    _ node: RenderNode,
    childKeys: [String] = [],
    seenCounts: inout [String: Int],
    orderOut: inout [String]
  ) {
    let base = "\(node.kind):\(node.id)"
    let dup = seenCounts[base, default: 0]
    seenCounts[base] = dup + 1
    let key = dup == 0 ? base : "\(base)#\(dup)"
    orderOut.append(key)
    items.append(SnapshotTreeItem(key: key, payload: node, childKeys: childKeys))
  }

  private func collect(
    _ element: Element,
    originX: Double,
    originY: Double,
    inheritedEnabled: Bool,
    seenCounts: inout [String: Int],
    orderOut: inout [String]
  ) {
    guard element.props.visible else { return }
    if let sbh = element.props.statusBarHidden {
      resolvedStatusBarHidden = sbh
    }
    let effectiveEnabled = inheritedEnabled && element.props.enabled && (element.props.disabledOverride.map { !$0 } ?? true)
    let hasSize = !element.frame.size.isEmpty

    // Semantic dual-style controls render natively in Compose (Material 3 or iOS-like)
    if let sem = element.props.semanticControl {
      if sem.kind == "sheet" || sem.kind == "navStack" || sem.kind == "listItem" {
        var childKeys: [String] = []
        element.children.forEach {
          collect(
            $0,
            originX: element.frame.minX,
            originY: element.frame.minY,
            inheritedEnabled: effectiveEnabled,
            seenCounts: &seenCounts,
            orderOut: &childKeys
          )
        }
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: originY,
            inheritedEnabled: effectiveEnabled,
            contentWidth: element.frame.width,
            contentHeight: element.frame.height
          ),
          childKeys: childKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        return
      }
      if sem.kind == "alert" || hasSize {
        emitNode(
          RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        if sem.kind == "nativeSurface", hasSize, element.handlesPointerInput {
          let hitKind = element.action != nil ? "hitArea" : "dragArea"
          emitNode(
            RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
      }
      return
    }

    switch element.kind {
    case .text, .button, .image, .shape, .path, .textField, .gradient:
      if hasSize {
        emitNode(
          RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        if element.kind != .button && element.kind != .textField && element.handlesPointerInput {
          let hitKind = element.action != nil ? "hitArea" : "dragArea"
          emitNode(
            RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
      }
    case .styledButton:
      let hasGroupEffect =
        element.props.rotation != 0
        || element.props.scaleX != 1
        || element.props.scaleY != 1
        || element.props.opacity < 0.999
        || element.props.blurRadius > 0.1
      if hasSize && hasGroupEffect {
        var childKeys: [String] = []
        element.children.forEach {
          collect(
            $0,
            originX: element.frame.minX,
            originY: element.frame.minY,
            inheritedEnabled: effectiveEnabled,
            seenCounts: &seenCounts,
            orderOut: &childKeys
          )
        }
        emitNode(
          RenderNode(
            element,
            originX: element.frame.minX,
            originY: element.frame.minY,
            inheritedEnabled: effectiveEnabled,
            kindOverride: "hitArea",
            stripEffects: true
          ),
          seenCounts: &seenCounts,
          orderOut: &childKeys
        )
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: originY,
            inheritedEnabled: effectiveEnabled,
            kindOverride: "group"
          ),
          childKeys: childKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      } else {
        element.children.forEach {
          collect($0, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
        }
        if hasSize {
          emitNode(
            RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, kindOverride: "hitArea"),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
      }
    case .scroll:
      guard hasSize else { return }
      var childKeys: [String] = []
      var maxRight = element.frame.width
      var maxBottom = element.frame.height
      for child in element.children {
        maxRight = max(maxRight, child.frame.maxX - element.frame.minX)
        maxBottom = max(maxBottom, child.frame.maxY - element.frame.minY)
        collect(
          child,
          originX: element.frame.minX,
          originY: element.frame.minY,
          inheritedEnabled: effectiveEnabled,
          seenCounts: &seenCounts,
          orderOut: &childKeys
        )
      }
      if element.props.background != nil || element.props.borderWidth > 0 {
        emitNode(
          RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, kindOverride: "shape"),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      }
      emitNode(
        RenderNode(
          element,
          originX: originX,
          originY: originY,
          inheritedEnabled: effectiveEnabled,
          kindOverride: "scroll",
          contentWidth: maxRight,
          contentHeight: maxBottom
        ),
        childKeys: childKeys,
        seenCounts: &seenCounts,
        orderOut: &orderOut
      )
    case .layer:
      if element.children.count >= 2 {
        let base = element.children[0]
        let layer = element.children[1]
        if element.props.layerBehind {
          collect(layer, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
          collect(base, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
        } else {
          collect(base, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
          collect(layer, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
        }
      } else {
        element.children.forEach {
          collect($0, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
        }
      }
      if hasSize && element.handlesPointerInput {
        let hitKind = element.action != nil ? "hitArea" : "dragArea"
        emitNode(
          RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      }
    case .fragment, .container, .padding, .frame, .grid, .zStack, .geometry, .customLayout:
      let hasGroupEffect =
        element.props.rotation != 0
        || element.props.scaleX != 1
        || element.props.scaleY != 1
        || element.props.opacity < 0.999
        || element.props.blurRadius > 0.1
      if hasSize && (element.props.clipped || hasGroupEffect) {
        var childKeys: [String] = []
        if element.props.background != nil || element.props.borderWidth > 0 {
          emitNode(
            RenderNode(
              element,
              originX: element.frame.minX,
              originY: element.frame.minY,
              inheritedEnabled: effectiveEnabled,
              kindOverride: "shape",
              stripEffects: true
            ),
            seenCounts: &seenCounts,
            orderOut: &childKeys
          )
        }
        element.children.forEach {
          collect(
            $0,
            originX: element.frame.minX,
            originY: element.frame.minY,
            inheritedEnabled: effectiveEnabled,
            seenCounts: &seenCounts,
            orderOut: &childKeys
          )
        }
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: originY,
            inheritedEnabled: effectiveEnabled,
            kindOverride: element.props.clipped ? "clip" : "group"
          ),
          childKeys: childKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      } else {
        if hasSize && (element.props.background != nil || element.props.borderWidth > 0) {
          emitNode(
            RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, kindOverride: "shape"),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
        element.children.forEach {
          collect($0, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
        }
      }
      if hasSize && element.handlesPointerInput {
        let hitKind = element.action != nil ? "hitArea" : "dragArea"
        emitNode(
          RenderNode(element, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      }
    case .presentation:
      if let base = element.children.first {
        collect(base, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, seenCounts: &seenCounts, orderOut: &orderOut)
      }
    default:
      break
    }
  }
}

private func javaString(_ value: String, in env: SwiftUIJNIEnvironment) -> jstring? {
  Array(value.utf16).withUnsafeBufferPointer {
    swiftui_android_string(env, $0.baseAddress, Int32($0.count))
  }
}

private struct NativeBridgeNodeWire: Encodable {
  let id: UInt32
  let kind: String
  let x: Double
  let y: Double
  let width: Double
  let height: Double
  let contentWidth: Double?
  let contentHeight: Double?
  let text: String?
  let placeholder: String?
  let enabled: Bool
  let visible: Bool
  let opacity: Double
  let foreground: UInt32?
  let background: UInt32?
  let borderColor: UInt32?
  let borderWidth: Double?
  let cornerRadius: Double?
  let boolValue: Bool?
  let doubleValue: Double?
  let intValue: Int?
  let items: [String]?
  let accessibilityLabel: String?

  init(_ node: NativeBridgeNodeSnapshot) {
    self.id = node.id.rawValue
    self.kind = node.kind.description
    self.x = finiteDouble(node.frame.origin.x)
    self.y = finiteDouble(node.frame.origin.y)
    self.width = finiteDouble(node.frame.width)
    self.height = finiteDouble(node.frame.height)
    self.contentWidth = node.scrollContentSize.map { finiteDouble($0.width) }
    self.contentHeight = node.scrollContentSize.map { finiteDouble($0.height) }
    self.text = node.props.text.isEmpty ? nil : node.props.text
    self.placeholder = node.props.placeholder.isEmpty ? nil : node.props.placeholder
    self.enabled = node.props.enabled
    self.visible = node.props.visible
    self.opacity = finiteDouble(node.props.opacity, fallback: 1)
    self.foreground = node.props.foreground.map(encodeARGB)
    self.background = node.props.background.map(encodeARGB)
    self.borderColor = node.props.borderColor.map(encodeARGB)
    self.borderWidth = node.props.borderWidth > 0 ? finiteDouble(node.props.borderWidth) : nil
    self.cornerRadius = node.props.cornerRadius > 0 ? finiteDouble(node.props.cornerRadius) : nil
    self.boolValue = node.props.boolValue ? true : nil
    self.doubleValue = node.props.doubleValue != 0 ? finiteDouble(node.props.doubleValue) : nil
    self.intValue = node.props.selectedIndex != 0 ? node.props.selectedIndex : nil
    self.items = node.props.pickerItems.isEmpty ? nil : node.props.pickerItems
    self.accessibilityLabel = node.props.accessibilityLabel.isEmpty ? nil : node.props.accessibilityLabel
  }
}

private struct NativeTreeDeltaWireEnvelope: Encodable {
  let mode: SnapshotDeltaMode
  let sessionGeneration: UInt64
  let rootOrder: [UInt32]?
  let upserts: [NativeBridgeNodeWire]?
  let childOrders: [String: [UInt32]]?
  let removes: [UInt32]?
  let hasActiveAnimations: Bool
}

/// Owns one Android Activity's renderer. SwiftUIComposeHost takes ownership
/// of the handle and releases it on the Android UI thread when closed.
@MainActor
public final class AndroidHost {
  private static weak var activeHost: AndroidHost?
  private static var pendingOrientation: Int32?
  private let renderer: Renderer
  private let backend: AndroidBackend
  public let leafMeasurer: AndroidLeafMeasurer
  /// Optional hook invoked when a host opts into consuming unified
  /// ``NativeTreeDeltaBatch`` updates alongside the legacy Compose snapshot path.
  public var onNativeTreeDelta: ((NativeTreeDeltaBatch) -> Void)?
  private let deltaTracker = SnapshotDeltaTracker<String, RenderNode>()
  private let jsonEncoder = JSONEncoder()
  private var lastHasActiveAnimations = false
  private var lastStatusBarHidden = false
  private var bridge: OpaquePointer?

  /// Requests native Android Activity screen orientation (`0` = all/unspecified, `1` = portrait, `2` = sensor landscape).
  public static func requestOrientation(_ mode: Int32) {
    if let bridge = activeHost?.bridge {
      swiftui_android_bridge_set_orientation(bridge, mode)
    } else {
      pendingOrientation = mode
    }
  }

  private init(root: AnyView) {
    let backend = AndroidBackend()
    let metrics = TextMetrics(buttonHorizontalPadding: 16, buttonVerticalPadding: 16)
    let leafMeasurer = AndroidLeafMeasurer(metrics: metrics)
    self.backend = backend
    self.leafMeasurer = leafMeasurer
    renderer = Renderer(
      backend: backend, root: root, size: .zero,
      layoutEngine: LayoutEngine(
        metrics: metrics,
        leafMeasurer: leafMeasurer))
    backend.onScheduleAsyncRender = { [weak self] in
      guard let self, let bridge = self.bridge else { return }
      swiftui_android_bridge_schedule_render(bridge)
    }
    backend.environment.openURL = OpenURLAction { [weak self] url in
      guard let self, let bridge = self.bridge else { return .discarded }
      url.absoluteString.withCString { cStr in
        swiftui_android_bridge_open_url(bridge, cStr)
      }
      return .handled
    }
  }

  /// Clears cached text and control measurements (for density or font-scale changes).
  public func invalidateMeasurementCaches() {
    renderer.layoutEngine.invalidateMeasurements()
    leafMeasurer.invalidateCaches()
  }

  /// Encodes a tri-state ``NativeTreeDeltaBatch`` (`noop`/`delta`/`full`) into compact
  /// JSON for hosts adopting the unified `NativeTreeDeltaEncoder` wire protocol.
  public static func encodeNativeTreeDeltaJSON(
    _ batch: NativeTreeDeltaBatch,
    hasActiveAnimations: Bool = false
  ) -> Data? {
    let rootOrder: [UInt32]? =
      (batch.mode == .full || batch.rootOrderChanged) ? batch.rootOrder.map(\.rawValue) : nil
    let upserts: [NativeBridgeNodeWire]? =
      batch.upserts.isEmpty ? nil : batch.upserts.map(NativeBridgeNodeWire.init)
    let childOrders: [String: [UInt32]]? =
      batch.childOrders.isEmpty
      ? nil
      : Dictionary(
        uniqueKeysWithValues: batch.childOrders.map {
          (String($0.id.rawValue), $0.children.map(\.rawValue))
        }
      )
    let removes: [UInt32]? = batch.removes.isEmpty ? nil : batch.removes.map(\.rawValue)
    let envelope = NativeTreeDeltaWireEnvelope(
      mode: batch.mode,
      sessionGeneration: batch.sessionGeneration,
      rootOrder: rootOrder,
      upserts: upserts,
      childOrders: childOrders,
      removes: removes,
      hasActiveAnimations: hasActiveAnimations
    )
    return try? JSONEncoder().encode(envelope)
  }

  /// Dispatches a ``NativeTreeDeltaBatch`` to ``onNativeTreeDelta`` and returns its
  /// compact JSON representation (returning `nil` for `.noop` batches with no animations).
  public func consumeNativeTreeDelta(
    _ batch: NativeTreeDeltaBatch,
    hasActiveAnimations: Bool = false
  ) -> Data? {
    onNativeTreeDelta?(batch)
    if batch.mode == .noop && !hasActiveAnimations {
      return nil
    }
    return Self.encodeNativeTreeDeltaJSON(batch, hasActiveAnimations: hasActiveAnimations)
  }

  public static func retain(root: AnyView) -> Int64 {
    let host = Unmanaged.passRetained(AndroidHost(root: root)).toOpaque()
    return Int64(Int(bitPattern: host))
  }

  /// Installs extracted Android app resources (`*.xcstrings` catalogs and `*.xcassets` imagesets)
  /// and preferred device language before mounting the root SwiftUI view tree.
  public static func configureResources(directory: String, preferredLanguage: String? = nil) {
    BundleResourceLoader.configureResources(
      directory: directory,
      preferredLanguage: preferredLanguage
    )
  }

  fileprivate static func fromHandle(_ handle: jlong) -> Unmanaged<AndroidHost> {
    Unmanaged.fromOpaque(UnsafeRawPointer(bitPattern: Int(handle))!)
  }

  fileprivate func ensureBridge(env: SwiftUIJNIEnvironment, host: jobject) {
    Self.activeHost = self
    if bridge == nil {
      bridge = swiftui_android_bridge_create(env, host)
    }
    if let pending = Self.pendingOrientation, let bridge {
      Self.pendingOrientation = nil
      swiftui_android_bridge_set_orientation(bridge, pending)
    }
  }

  fileprivate func destroyBridge(env: SwiftUIJNIEnvironment) {
    if Self.activeHost === self {
      Self.activeHost = nil
    }
    if let bridge {
      self.bridge = nil
      swiftui_android_bridge_destroy(env, bridge)
    }
  }

  fileprivate func update(
    env: SwiftUIJNIEnvironment, host: jobject, change: (Renderer) -> Void
  ) -> jstring? {
    ensureBridge(env: env, host: host)
    if leafMeasurer.method == nil {
      leafMeasurer.method = swiftui_android_text_measurer(env, host)
    }
    guard let method = leafMeasurer.method else { return nil }
    leafMeasurer.context = AndroidLeafMeasurer.Context(env: env, host: host, method: method)
    backend.isInSynchronousUpdate = true
    defer {
      backend.isInSynchronousUpdate = false
      leafMeasurer.context = nil
    }
    change(renderer)
    if let pending = backend.pendingAsyncRender {
      backend.pendingAsyncRender = nil
      pending()
    }
    let hideBars = backend.resolvedStatusBarHidden ?? false
    if hideBars != lastStatusBarHidden, let bridge {
      lastStatusBarHidden = hideBars
      swiftui_android_bridge_set_system_bars_hidden(bridge, hideBars ? 1 : 0)
    }
    let hasAnimations = renderer.hasActiveAnimations || (renderer.tree?.hasLayoutAnimation ?? false)
    let delta = deltaTracker.diff(rootOrder: backend.rootOrder, items: backend.items)
    if delta.mode == .noop && !hasAnimations && !lastHasActiveAnimations {
      return nil
    }
    lastHasActiveAnimations = hasAnimations

    let envelope: SnapshotDeltaEnvelope
    switch delta.mode {
    case .noop:
      envelope = SnapshotDeltaEnvelope(
        mode: .noop,
        order: nil,
        upserts: nil,
        childOrders: nil,
        removes: nil,
        hasActiveAnimations: hasAnimations
      )
    case .full:
      let upserts = Dictionary(uniqueKeysWithValues: delta.upserts)
      let childOrders = delta.childOrders.isEmpty
        ? nil
        : Dictionary(uniqueKeysWithValues: delta.childOrders)
      envelope = SnapshotDeltaEnvelope(
        mode: .full,
        order: delta.rootOrder,
        upserts: upserts,
        childOrders: childOrders,
        removes: nil,
        hasActiveAnimations: hasAnimations
      )
    case .delta:
      let upserts = delta.upserts.isEmpty
        ? nil
        : Dictionary(uniqueKeysWithValues: delta.upserts)
      let childOrders = delta.childOrders.isEmpty
        ? nil
        : Dictionary(uniqueKeysWithValues: delta.childOrders)
      envelope = SnapshotDeltaEnvelope(
        mode: .delta,
        order: delta.rootOrderChanged ? delta.rootOrder : nil,
        upserts: upserts,
        childOrders: childOrders,
        removes: delta.removes.isEmpty ? nil : delta.removes,
        hasActiveAnimations: hasAnimations
      )
    }
    guard let data = try? jsonEncoder.encode(envelope) else { return nil }
    return javaString(String(decoding: data, as: UTF8.self), in: env)
  }

  fileprivate func flushAsyncRender(env: SwiftUIJNIEnvironment, host: jobject) -> jstring? {
    update(env: env, host: host) { renderer in
      if let pending = backend.pendingAsyncRender {
        backend.pendingAsyncRender = nil
        pending()
      } else {
        renderer.renderIfNeeded()
      }
    }
  }

  fileprivate func tickAnimation(env: SwiftUIJNIEnvironment, host: jobject) -> jstring? {
    update(env: env, host: host) { renderer in
      _ = renderer.stepAnimations()
    }
  }

  fileprivate func setColorScheme(
    env: SwiftUIJNIEnvironment, host: jobject, isDark: Bool
  ) -> jstring? {
    let target: ColorScheme = isDark ? .dark : .light
    guard backend.environment.colorScheme != target else {
      return nil
    }
    backend.environment.colorScheme = target
    return update(env: env, host: host) { renderer in
      renderer.setNeedsRender()
      renderer.renderIfNeeded()
    }
  }

  fileprivate func setSafeAreaInsets(
    env: SwiftUIJNIEnvironment,
    host: jobject,
    top: Double,
    leading: Double,
    bottom: Double,
    trailing: Double
  ) -> jstring? {
    let next = EdgeInsets(
      top: max(0, top),
      leading: max(0, leading),
      bottom: max(0, bottom),
      trailing: max(0, trailing)
    )
    guard backend.environment.safeAreaInsets != next else {
      return nil
    }
    backend.environment.safeAreaInsets = next
    return update(env: env, host: host) { renderer in
      renderer.setNeedsRender()
      renderer.renderIfNeeded()
    }
  }
}

/// Lifecycle and display-refresh callbacks for an embedded native Android `ANativeWindow` surface.
@MainActor
public protocol AndroidNativeSurfaceDelegate: AnyObject {
  func surfaceDidCreate(rawWindow: UInt64, widthPoints: Double, heightPoints: Double, scale: Double)
  func surfaceDidChange(widthPoints: Double, heightPoints: Double, scale: Double)
  /// Called synchronously on the Android UI thread before the underlying `Surface` is released.
  func surfaceWillDestroy()
  /// Called on Choreographer vsync while active; return `0` for next vsync (60fps),
  /// `> 0` for delayed frame in milliseconds, or `< 0` to pause until invalidated.
  func surfaceRenderFrame() -> Int32
}

@MainActor
public final class AndroidNativeSurfaceRegistry {
  public static let shared = AndroidNativeSurfaceRegistry()

  private struct WeakEntry {
    weak var delegate: (any AndroidNativeSurfaceDelegate)?
  }

  private var nextToken: Int = 1
  private var entries: [Int: WeakEntry] = [:]

  private init() {}

  public func register(_ delegate: any AndroidNativeSurfaceDelegate) -> Int {
    let token = nextToken
    nextToken &+= 1
    entries[token] = WeakEntry(delegate: delegate)
    return token
  }

  public func unregister(_ token: Int) {
    entries.removeValue(forKey: token)
  }

  fileprivate func delegate(for token: Int) -> (any AndroidNativeSurfaceDelegate)? {
    guard let entry = entries[token] else { return nil }
    if entry.delegate == nil {
      entries.removeValue(forKey: token)
      return nil
    }
    return entry.delegate
  }
}

/// Embeds a hardware-accelerated Android `TextureView` (`ANativeWindow`) inside the Compose tree.
public struct AndroidNativeSurface: View {
  private let token: Int
  private let active: Bool
  private let revision: Int

  public init(token: Int, active: Bool = true, revision: Int = 0) {
    self.token = token
    self.active = active
    self.revision = revision
  }

  public var body: some View {
    Color.clear
      ._semanticNativeSurface(token: token, active: active, revision: revision)
  }
}

// SwiftUIComposeHost calls these synchronously on the Android UI thread.
@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeResize")
public func androidResize(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ width: jdouble, _ height: jdouble,
  _ invalidateMeasurements: jboolean
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.resize(to: Size(width: width, height: height), invalidateMeasurements: invalidateMeasurements != 0)
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeTap")
public func androidTap(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.performTap(NodeID(rawValue: Int(id)))
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeTextInput")
public func androidTextInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ text: jstring?
) -> jstring? {
  let swiftText: String
  if let text, let cStr = swiftui_android_get_utf8(env, text) {
    swiftText = String(cString: cStr)
    swiftui_android_release_utf8(env, text, cStr)
  } else {
    swiftText = ""
  }
  return AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.input(id: NodeID(rawValue: Int(id)), event: 7, text: swiftText)
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeBoolInput")
public func androidBoolInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ value: jboolean
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.performBoolInput(NodeID(rawValue: Int(id)), value: value != 0)
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeDoubleInput")
public func androidDoubleInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong,
  _ value: jdouble, _ ended: jboolean
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.performDoubleInput(NodeID(rawValue: Int(id)), value: value, ended: ended != 0)
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeIntInput")
public func androidIntInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ value: jint
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.performIntInput(NodeID(rawValue: Int(id)), value: Int(value))
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeStepInput")
public func androidStepInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ delta: jint
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.performStepInput(NodeID(rawValue: Int(id)), delta: Int(delta))
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeBack")
public func androidBack(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.performBackInput(NodeID(rawValue: Int(id)))
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeDrag")
public func androidDrag(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong,
  _ phase: jint, _ x: jdouble, _ y: jdouble
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.input(id: NodeID(rawValue: Int(id)), event: Int(phase), point: CGPoint(x: x, y: y))
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeDismissPresentation")
public func androidDismissPresentation(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    $0.dismissActivePresentation()
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeFlushRender")
public func androidFlushRender(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().flushAsyncRender(env: env, host: host)
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeTickAnimation")
public func androidTickAnimation(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().tickAnimation(env: env, host: host)
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeSetColorScheme")
public func androidSetColorScheme(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ isDark: jboolean
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().setColorScheme(
    env: env, host: host, isDark: isDark != 0
  )
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeSetSafeAreaInsets")
public func androidSetSafeAreaInsets(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong,
  _ top: jdouble, _ leading: jdouble, _ bottom: jdouble, _ trailing: jdouble
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().setSafeAreaInsets(
    env: env, host: host, top: top, leading: leading, bottom: bottom, trailing: trailing
  )
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeSurfaceCreated")
public func androidSurfaceCreated(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ token: jint,
  _ surface: jobject?, _ width: jdouble, _ height: jdouble, _ scale: jdouble
) {
  _ = host
  _ = handle
  let rawWindow = swiftui_android_window_from_surface(env, surface)
  guard rawWindow != 0 else { return }
  AndroidNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceDidCreate(
    rawWindow: rawWindow,
    widthPoints: width,
    heightPoints: height,
    scale: scale
  )
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeSurfaceChanged")
public func androidSurfaceChanged(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ token: jint,
  _ width: jdouble, _ height: jdouble, _ scale: jdouble
) {
  _ = env
  _ = host
  _ = handle
  AndroidNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceDidChange(
    widthPoints: width,
    heightPoints: height,
    scale: scale
  )
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeSurfaceDestroyed")
public func androidSurfaceDestroyed(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ token: jint
) {
  _ = env
  _ = host
  _ = handle
  AndroidNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceWillDestroy()
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeSurfaceFrame")
public func androidSurfaceFrame(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ token: jint
) -> jint {
  _ = env
  _ = host
  _ = handle
  return AndroidNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceRenderFrame() ?? -1
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeSubmit")
public func androidSubmit(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong
) -> jstring? {
  AndroidHost.fromHandle(handle).takeUnretainedValue().update(env: env, host: host) {
    _ = $0.input(id: NodeID(rawValue: Int(id)), event: 6, value: 13)
  }
}

@MainActor @_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeDestroy")
public func androidDestroy(_ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong) {
  let unmanaged = AndroidHost.fromHandle(handle)
  unmanaged.takeUnretainedValue().destroyBridge(env: env)
  unmanaged.release()
}

/// Resolves a `mem://frame/…` image node to its encoded bytes for the Compose
/// host, which decodes in memory instead of reading a temporary file. The
/// store is lock-protected and the call only uses the caller's JNIEnv, so the
/// host may invoke this off the main thread and keep large byte copies away
/// from the UI thread.
@_cdecl("Java_dev_crossswiftui_android_SwiftUIComposeHost_nativeImageBytes")
public func androidImageBytes(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ path: jstring?
) -> jbyteArray? {
  _ = host
  _ = handle
  guard let path, let cStr = swiftui_android_get_utf8(env, path) else { return nil }
  let key = String(cString: cStr)
  swiftui_android_release_utf8(env, path, cStr)
  guard let data = ImageFrameStore.shared.bytes(for: key) else { return nil }
  return data.withUnsafeBytes { buffer in
    swiftui_android_byte_array(env, buffer.baseAddress, buffer.count)
  }
}
