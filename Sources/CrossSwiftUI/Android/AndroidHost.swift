import CSwiftUIAndroid
import Foundation
import CrossSwiftUIRuntime

private func encodeARGB(_ color: Color) -> UInt32 { SnapshotBridgeHelpers.argb(color) }

private func finiteDouble(_ value: Double, fallback: Double = 0) -> Double {
  SnapshotBridgeHelpers.finite(value, fallback: fallback)
}

private func finiteArray(_ values: [Double]) -> [Double] {
  SnapshotBridgeHelpers.finiteArray(values)
}

private struct EncodedGlass: Equatable, Encodable {
  let clear: Bool
  let interactive: Bool
  let prominent: Bool
  let pressed: Bool
  let tint: UInt32?
  let container: String?
  let spacing: Double
  let identity: String?
  let union: String?
  let transition: String

  init(_ info: GlassSurfaceInfo) {
    clear = info.effect.variant == .clear
    interactive = info.effect.isInteractive
    prominent = info.prominent
    pressed = info.pressed
    tint = info.effect.tintColor.map(encodeARGB)
    container = info.container
    spacing = finiteDouble(info.spacing)
    identity = info.identity
    union = info.union
    transition = info.transition.name
  }
}

private struct EncodedVectorLayer: Equatable, Encodable {
  let commands: [Double]
  let fill: UInt32?
  let stroke: UInt32?
  let strokeWidth: Double
  /// Dash pattern in points; nil draws a solid stroke.
  var dash: [Double]? = nil
}

private struct EncodedVectorIcon: Equatable, Encodable {
  let bounds: [Double]
  let layers: [EncodedVectorLayer]
}

private struct EncodedAlertAction: Equatable, Encodable {
  let title: String
  let role: String
  let enabled: Bool
  var actionId: Int? = nil
}

private struct SnapshotDeltaEnvelope: Encodable {
  let mode: SnapshotDeltaMode
  let sessionGeneration: UInt64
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
  let keyboardType: String?
  let autocapitalization: String?
  let submitLabel: String?
  let boundFocus: Bool?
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
  let backdropBlurRadius: Double
  let glass: EncodedGlass?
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
  let magnifiable: Bool
  // Scroll & clip container properties
  let scrollVertical: Bool
  let scrollHorizontal: Bool
  let scrollOffsetX: Double
  let scrollOffsetY: Double
  let scrollDismissesKeyboard: String?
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
  // Semantic control properties (iOS 1:1 controls rendered in Compose)
  let boolValue: Bool
  let doubleValue: Double
  let minValue: Double
  let maxValue: Double
  let stepValue: Double
  let intValue: Int
  let items: [String]?
  let itemIcons: [String]?
  let itemIconVectors: [EncodedVectorIcon?]?
  let title: String?
  let subtitle: String?
  let styleName: String?
  let tint: UInt32?
  let isIndeterminate: Bool
  let alertActions: [EncodedAlertAction]?

  private enum CodingKeys: String, CodingKey {
    case id, kind, button, text, placeholder, secure, multiline, keyboardType, autocapitalization, submitLabel, boundFocus
    case plainTextField, imagePath, dark
    case vectorBounds, vectorLayers, x, y, width, height
    case fontSize, fontFamily, fontWeight, alignment, lineSpacing, lineLimit
    case enabled, opacity, blurRadius, backdropBlurRadius, glass, rotation, scaleX, scaleY
    case clipCommands, shadowColor, shadowRadius, shadowX, shadowY
    case foreground, background, borderColor, borderWidth, cornerRadius
    case accessibilityLabel, accessibilityHidden, draggable, magnifiable
    case scrollVertical, scrollHorizontal, scrollOffsetX, scrollOffsetY, scrollDismissesKeyboard
    case contentWidth, contentHeight
    case gradientKind, gradientColors, gradientStops
    case gradientStartX, gradientStartY, gradientEndX, gradientEndY
    case boolValue, doubleValue, minValue, maxValue, stepValue, intValue
    case items, itemIcons, itemIconVectors, title, subtitle, styleName, tint
    case isIndeterminate, alertActions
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
    try c.encodeIfPresent(keyboardType, forKey: .keyboardType)
    try c.encodeIfPresent(autocapitalization, forKey: .autocapitalization)
    try c.encodeIfPresent(submitLabel, forKey: .submitLabel)
    try c.encodeIfPresent(boundFocus, forKey: .boundFocus)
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
    try c.encodeIfPresent(glass, forKey: .glass)
    if backdropBlurRadius > 0 { try c.encode(backdropBlurRadius, forKey: .backdropBlurRadius) }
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
    if magnifiable { try c.encode(true, forKey: .magnifiable) }
    if scrollVertical { try c.encode(true, forKey: .scrollVertical) }
    if scrollHorizontal { try c.encode(true, forKey: .scrollHorizontal) }
    if scrollOffsetX != 0 { try c.encode(scrollOffsetX, forKey: .scrollOffsetX) }
    if scrollOffsetY != 0 { try c.encode(scrollOffsetY, forKey: .scrollOffsetY) }
    try c.encodeIfPresent(scrollDismissesKeyboard, forKey: .scrollDismissesKeyboard)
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
    try c.encodeIfPresent(itemIconVectors, forKey: .itemIconVectors)
    try c.encodeIfPresent(title, forKey: .title)
    try c.encodeIfPresent(subtitle, forKey: .subtitle)
    try c.encodeIfPresent(styleName, forKey: .styleName)
    try c.encodeIfPresent(tint, forKey: .tint)
    if isIndeterminate { try c.encode(true, forKey: .isIndeterminate) }
    try c.encodeIfPresent(alertActions, forKey: .alertActions)
  }

  init(
    _ element: Element,
    originX: Double,
    originY: Double,
    inheritedEnabled: Bool = true,
    kindOverride: String? = nil,
    idOverride: Int? = nil,
    textOverride: String? = nil,
    placeholderOverride: String? = nil,
    boolValueOverride: Bool? = nil,
    titleOverride: String? = nil,
    subtitleOverride: String? = nil,
    darkOverride: Bool? = nil,
    alertActionsOverride: [EncodedAlertAction]? = nil,
    contentWidth: Double = 0,
    contentHeight: Double = 0,
    stripEffects: Bool = false,
    heightDelta: Double = 0
  ) {
    let props = element.props
    let font = props.font ?? .body
    let sem = props.semanticControl
    id = idOverride ?? element.id.rawValue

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

    kind = props.isGlassRim && resolvedKind == "shape" ? "glassRim" : resolvedKind
    button = resolvedKind == "button" || (resolvedKind == "hitArea" && element.kind == .styledButton)
    text = textOverride ?? (props.renderedText ?? props.text)
    if let placeholderOverride {
      placeholder = placeholderOverride
    } else if element.kind == .textField || resolvedKind == "searchField" {
      placeholder = props.placeholder.isEmpty ? nil : props.placeholder
    } else {
      placeholder = nil
    }
    secure = props.secure
    multiline = props.multiline
    keyboardType = props.keyboardType
    autocapitalization = props.autocapitalization
    submitLabel = props.submitLabel
    boundFocus = element.boundFocus
    plainTextField = props.plainTextField
    dark = darkOverride ?? props.colorSchemeOverride.map { $0 == .dark }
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
    let resolvedHeight = max(0, element.frame.height + heightDelta)
    height = finiteDouble(resolvedHeight)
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
    glass = resolvedKind == "shape" ? props.glassInfo.map(EncodedGlass.init) : nil
    backdropBlurRadius = stripEffects ? 0 : finiteDouble(props.backdropBlurRadius)
    rotation = stripEffects ? 0 : finiteDouble(props.rotation)
    scaleX = stripEffects ? 1 : finiteDouble(props.scaleX, fallback: 1)
    scaleY = stripEffects ? 1 : finiteDouble(props.scaleY, fallback: 1)
    if let clipBuilder = element.clipPathBuilder {
      let cmds = finiteArray(
        clipBuilder(CGRect(x: 0, y: 0, width: element.frame.width, height: resolvedHeight)).commands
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
    cornerRadius = SnapshotBridgeHelpers.clampedCornerRadius(
      props.cornerRadius, width: element.frame.width, height: resolvedHeight)
    if !props.accessibilityLabel.isEmpty || props.accessibilityHidden || resolvedKind != "hitArea" {
      accessibilityLabel = props.accessibilityLabel
    } else {
      accessibilityLabel = Self.inferredAccessibilityLabel(from: element)
    }
    accessibilityHidden = props.accessibilityHidden
    draggable = element.handlesPointerInput && kindOverride == "dragArea"
    magnifiable = element.hasMagnifyGesture && kindOverride == "dragArea"

    scrollVertical = resolvedKind == "scroll" && props.scrollAxes.contains(.vertical)
    scrollHorizontal = resolvedKind == "scroll" && props.scrollAxes.contains(.horizontal)
    scrollOffsetX = resolvedKind == "scroll" ? finiteDouble(props.scrollOffset.x) : 0
    scrollOffsetY = resolvedKind == "scroll" ? finiteDouble(props.scrollOffset.y) : 0
    scrollDismissesKeyboard = resolvedKind == "scroll" ? props.scrollDismissesKeyboard : nil
    self.contentWidth = finiteDouble(contentWidth)
    self.contentHeight = finiteDouble(contentHeight)

    gradientKind = resolvedGradKind
    gradientColors = resolvedGradColors
    gradientStops = resolvedGradStops.map(finiteArray)
    gradientStartX = finiteDouble(gSX)
    gradientStartY = finiteDouble(gSY)
    gradientEndX = finiteDouble(gEX)
    gradientEndY = finiteDouble(gEY, fallback: 1)

    boolValue = boolValueOverride ?? (sem?.boolValue ?? false)
    doubleValue = finiteDouble(sem?.doubleValue ?? 0)
    if resolvedKind == "dragArea" || resolvedKind == "contextAnchor" {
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
    if sem?.kind == "tabBar" {
      itemIconVectors = Self.resolveTabBarIconVectors(element: element, sem: sem!)
    } else {
      itemIconVectors = nil
    }
    title = titleOverride ?? sem.flatMap { $0.title.isEmpty ? nil : $0.title }
    subtitle = subtitleOverride ?? sem.flatMap { $0.subtitle.isEmpty ? nil : $0.subtitle }
    styleName = sem.flatMap { $0.styleName.isEmpty ? nil : $0.styleName }
    tint = SnapshotBridgeHelpers.resolvedTint(sem?.tint)
    isIndeterminate = sem?.isIndeterminate ?? false
    alertActions = alertActionsOverride ?? sem.flatMap { s in
      s.alertActions.isEmpty
        ? nil
        : s.alertActions.map { EncodedAlertAction(title: $0.title, role: $0.role, enabled: $0.enabled) }
    }
  }

  private static func encodeVectorImageAsTemplate(_ vec: VectorImage) -> EncodedVectorIcon? {
    let layers = vec.layers.map { layer in
      EncodedVectorLayer(
        commands: finiteArray(layer.path.commands),
        fill: layer.fill != nil ? 0xFFFF_FFFF : nil,
        stroke: layer.stroke != nil ? 0xFFFF_FFFF : nil,
        strokeWidth: finiteDouble(layer.strokeWidth)
      )
    }
    guard !layers.isEmpty else { return nil }
    return EncodedVectorIcon(
      bounds: finiteArray([vec.bounds.minX, vec.bounds.minY, vec.bounds.width, vec.bounds.height]),
      layers: layers
    )
  }

  private static func extractVectorIconFromSubtree(_ root: Element) -> EncodedVectorIcon? {
    var layers: [EncodedVectorLayer] = []
    var boundsWidth = 0.0
    var boundsHeight = 0.0
    var fallbackImageIcon: EncodedVectorIcon? = nil

    func walk(_ el: Element) {
      guard el.props.visible else { return }
      switch el.kind {
      case .shape:
        if let builder = el.pathBuilder, !el.props.isBoxShape {
          let vw = el.frame.width > 0 ? Double(el.frame.width) : (el.props.frameWidth ?? el.props.idealWidth ?? 24.0)
          let vh = el.frame.height > 0 ? Double(el.frame.height) : (el.props.frameHeight ?? el.props.idealHeight ?? 24.0)
          let cmds = finiteArray(builder(CGRect(x: 0, y: 0, width: vw, height: vh)).commands)
          if !cmds.isEmpty {
            let isStroked = el.props.borderWidth > 0 && (el.props.background == nil || el.props.background!.opacity <= 0.001)
            layers.append(
              EncodedVectorLayer(
                commands: cmds,
                fill: isStroked ? nil : 0xFFFF_FFFF,
                stroke: el.props.borderWidth > 0 ? 0xFFFF_FFFF : nil,
                strokeWidth: finiteDouble(el.props.borderWidth),
                dash: el.props.dash.isEmpty ? nil : finiteArray(el.props.dash)
              )
            )
            boundsWidth = max(boundsWidth, vw)
            boundsHeight = max(boundsHeight, vh)
          }
          return
        }
      case .path:
        let cmds = finiteArray(el.props.path.commands)
        if !cmds.isEmpty {
          let vw = el.frame.width > 0 ? Double(el.frame.width) : (el.props.frameWidth ?? el.props.idealWidth ?? 24.0)
          let vh = el.frame.height > 0 ? Double(el.frame.height) : (el.props.frameHeight ?? el.props.idealHeight ?? 24.0)
          let isStroked = el.props.borderWidth > 0 && (el.props.background == nil || el.props.background!.opacity <= 0.001)
          layers.append(
            EncodedVectorLayer(
              commands: cmds,
              fill: isStroked ? nil : 0xFFFF_FFFF,
              stroke: el.props.borderWidth > 0 ? 0xFFFF_FFFF : nil,
              strokeWidth: finiteDouble(el.props.borderWidth),
              dash: el.props.dash.isEmpty ? nil : finiteArray(el.props.dash)
            )
          )
          boundsWidth = max(boundsWidth, vw)
          boundsHeight = max(boundsHeight, vh)
        }
        return
      case .image:
        let rawPath = el.props.imagePath
        if fallbackImageIcon == nil, !rawPath.isEmpty, let vec = VectorImage.load(rawPath) {
          fallbackImageIcon = encodeVectorImageAsTemplate(vec)
        }
        return
      default:
        break
      }
      for child in el.children {
        walk(child)
      }
    }

    walk(root)
    if !layers.isEmpty {
      return EncodedVectorIcon(
        bounds: finiteArray([0, 0, max(boundsWidth, 1.0), max(boundsHeight, 1.0)]),
        layers: layers
      )
    }
    return fallbackImageIcon
  }

  private static func resolveTabBarIconVectors(element: Element, sem: SemanticControl) -> [EncodedVectorIcon?]? {
    let tabCount = max(sem.items.count, max(sem.itemIcons.count, sem.itemIconVectors.count))
    guard tabCount > 0 else { return nil }

    var resolved = Array<EncodedVectorIcon?>(repeating: nil, count: tabCount)

    // 1. Prefer custom pure-SwiftUI Shape/Path vector icons captured by CrossSwiftUIRuntime
    for idx in 0..<min(tabCount, sem.itemIconVectors.count) {
      if let vec = sem.itemIconVectors[idx] {
        resolved[idx] = encodeVectorImageAsTemplate(vec)
      }
    }

    // 2. Fall back to named SF Symbols / VectorImage paths from sem.itemIcons
    for idx in 0..<min(tabCount, sem.itemIcons.count) where resolved[idx] == nil {
      let iconName = sem.itemIcons[idx]
      guard !iconName.isEmpty else { continue }
      if let vec = VectorImage.load("sf://\(iconName)") ?? VectorImage.load(iconName) {
        resolved[idx] = encodeVectorImageAsTemplate(vec)
      }
    }

    // 3. Final fallback: inspect tabBar child button subtrees for custom Shape/Path vector icons
    if resolved.contains(where: { $0 == nil }) {
      var tabSlots: [Element] = []
      func collectSlots(_ el: Element) {
        if el.kind == .styledButton || el.kind == .button {
          tabSlots.append(el)
          return
        }
        for c in el.children { collectSlots(c) }
      }
      collectSlots(element)
      if tabSlots.count == tabCount {
        for idx in 0..<tabCount where resolved[idx] == nil {
          resolved[idx] = extractVectorIconFromSubtree(tabSlots[idx])
        }
      }
    }

    return resolved.contains(where: { $0 != nil }) ? resolved : nil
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

  func didRender(_ root: Element) {
    rootOrder.removeAll(keepingCapacity: true)
    items.removeAll(keepingCapacity: true)
    resolvedStatusBarHidden = nil
    var seenCounts: [String: Int] = [:]
    if root.hasActivePresentation, root.kind == .zStack, root.children.count >= 2 {
      collectPresentedRoot(root, seenCounts: &seenCounts, orderOut: &rootOrder)
      return
    }
    collect(
      root,
      originX: 0,
      originY: 0,
      inheritedEnabled: true,
      seenCounts: &seenCounts,
      orderOut: &rootOrder
    )
  }

  /// Intercepts active presentations in the resolved root ZStack so SwiftUI
  /// `.popover` and `.confirmationDialog` render as iOS 1:1 overlays (without
  /// macOS beak-arrow chrome).
  private func collectPresentedRoot(
    _ root: Element,
    seenCounts: inout [String: Int],
    orderOut: inout [String]
  ) {
    let popups = root.popupPresentations
    var popoverIndices: Set<Int> = []
    for (idx, meta) in popups.enumerated() where meta.style.isPopup {
      popoverIndices.insert(idx)
    }

    let rootDark = root.props.colorSchemeOverride.map { $0 == .dark }
    var idx = 0
    while idx < root.children.count {
      let child = root.children[idx]

      // 1. Popover presentation overlays (backdrop / chrome / content)
      if let popIdx = child.popupPresentationIndex, popoverIndices.contains(popIdx) {
        if child.popupPresentationRole == .content {
          let meta = popups[popIdx]
          var popChildren: [String] = []
          collect(
            child,
            originX: child.frame.minX,
            originY: child.frame.minY,
            inheritedEnabled: true,
            inheritedDark: meta.colorScheme == .dark,
            seenCounts: &seenCounts,
            orderOut: &popChildren
          )
          emitNode(
            RenderNode(
              child,
              originX: 0,
              originY: 0,
              inheritedEnabled: true,
              kindOverride: "popover",
              darkOverride: meta.colorScheme == .dark,
              contentWidth: child.frame.width,
              contentHeight: child.frame.height
            ),
            childKeys: popChildren,
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
        // Skip .backdrop and macOS .chrome beak-arrow layers; Compose handles scrim & card chrome.
        idx += 1
        continue
      }

      // 2. Backdrop + modal card pair for .confirmationDialog / .alert / .sheet
      if idx + 1 < root.children.count,
         child.kind == .shape,
         child.props.keyboardShortcut == .cancelAction
      {
        let panel = root.children[idx + 1]
        if let sem = panel.props.semanticControl,
           sem.kind == "alert" || sem.kind == "confirmationDialog" || sem.kind == "sheet"
        {
          // Native ModalBottomSheet / AlertDialog owns its own scrim; skip synthetic dim backdrop.
          collect(
            panel,
            originX: 0,
            originY: 0,
            inheritedEnabled: true,
            inheritedDark: rootDark,
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
          idx += 2
          continue
        }
        if let dialog = Self.detectModalConfirmationDialog(panel) {
          emitNode(
            RenderNode(
              panel,
              originX: 0,
              originY: 0,
              inheritedEnabled: true,
              kindOverride: "confirmationDialog",
              titleOverride: dialog.title,
              subtitleOverride: dialog.message,
              darkOverride: dialog.isDark ?? rootDark,
              alertActionsOverride: dialog.actions
            ),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
          idx += 2
          continue
        }
      }

      collect(
        child,
        originX: 0,
        originY: 0,
        inheritedEnabled: true,
        inheritedDark: rootDark,
        seenCounts: &seenCounts,
        orderOut: &orderOut
      )
      idx += 1
    }
  }

  private struct DetectedConfirmationDialog {
    let title: String
    let message: String
    let isDark: Bool?
    let actions: [EncodedAlertAction]
  }

  private static func detectModalConfirmationDialog(_ panel: Element) -> DetectedConfirmationDialog? {
    guard panel.props.semanticControl == nil,
          panel.popupPresentationIndex == nil,
          panel.frame.width >= 260 && panel.frame.width <= 380
    else { return nil }

    var actionButtons: [Element] = []
    var headerTexts: [(text: String, weight: Int)] = []

    func walk(_ el: Element, insideButton: Bool) {
      guard el.props.visible else { return }
      if el.kind == .styledButton || el.kind == .button {
        actionButtons.append(el)
        return
      }
      if !insideButton, el.kind == .text {
        let t = (el.props.renderedText ?? el.props.text).trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty {
          headerTexts.append((t, Int(el.props.font?.weight.value ?? 400)))
        }
      }
      for child in el.children {
        walk(child, insideButton: insideButton)
      }
    }

    walk(panel, insideButton: false)
    guard !actionButtons.isEmpty else { return nil }

    // Ensure every button is an action button with a non-empty label.
    func collectTexts(_ el: Element) -> [String] {
      var out: [String] = []
      if el.kind == .text || el.kind == .button {
        let t = (el.props.renderedText ?? el.props.text).trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { out.append(t) }
      }
      for c in el.children { out.append(contentsOf: collectTexts(c)) }
      return out
    }
    var actions: [EncodedAlertAction] = []
    for btn in actionButtons {
      let label = btn.props.text.isEmpty ? collectTexts(btn).joined(separator: " ") : btn.props.text
      guard !label.isEmpty else { continue }
      let role: String
      if btn.props.keyboardShortcut == .cancelAction {
        role = "cancel"
      } else if Self.hasDestructiveTextColor(btn) {
        role = "destructive"
      } else {
        role = "default"
      }
      actions.append(
        EncodedAlertAction(
          title: label,
          role: role,
          enabled: btn.props.enabled && (btn.props.disabledOverride.map { !$0 } ?? true),
          actionId: btn.id.rawValue
        )
      )
    }
    guard !actions.isEmpty else { return nil }

    let title: String
    let message: String
    if let first = headerTexts.first, first.weight >= 600 {
      title = first.text
      message = headerTexts.dropFirst().map(\.text).joined(separator: "\n")
    } else {
      title = ""
      message = headerTexts.map(\.text).joined(separator: "\n")
    }

    let isDark = panel.props.colorSchemeOverride.map { $0 == .dark }
    return DetectedConfirmationDialog(title: title, message: message, isDark: isDark, actions: actions)
  }

  private static func hasDestructiveTextColor(_ el: Element) -> Bool {
    if let fg = el.props.foreground {
      let argb = encodeARGB(fg)
      let r = Int((argb >> 16) & 0xFF)
      let g = Int((argb >> 8) & 0xFF)
      let b = Int(argb & 0xFF)
      if r >= 180 && g <= 90 && b <= 90 {
        return true
      }
    }
    for c in el.children {
      if hasDestructiveTextColor(c) { return true }
    }
    return false
  }

  private static func findFirstTextField(in el: Element) -> Element? {
    if el.kind == .textField { return el }
    for child in el.children {
      if let found = findFirstTextField(in: child) { return found }
    }
    return nil
  }

  private static func detectSearchField(in layer: Element) -> Element? {
    guard layer.kind == .layer,
          !layer.props.layerBehind,
          layer.children.count >= 2,
          layer.frame.height >= 24 && layer.frame.height <= 64
    else { return nil }

    var hasSearchIcon = false
    var foundField: Element? = nil
    var hasDisqualifyingLeaf = false

    func inspect(_ el: Element) {
      guard el.props.visible else { return }
      if el.props.semanticControl != nil {
        hasDisqualifyingLeaf = true
        return
      }
      switch el.kind {
      case .textField:
        if el.props.plainTextField && !el.props.multiline && !el.props.secure {
          if foundField == nil { foundField = el } else { hasDisqualifyingLeaf = true }
        } else {
          hasDisqualifyingLeaf = true
        }
      case .image:
        if el.props.imagePath == "sf://magnifyingglass" {
          hasSearchIcon = true
        } else if el.props.imagePath != "sf://xmark.circle.fill" {
          hasDisqualifyingLeaf = true
        }
      case .text, .button:
        hasDisqualifyingLeaf = true
      default:
        for child in el.children {
          inspect(child)
          if hasDisqualifyingLeaf { return }
        }
      }
    }

    inspect(layer.children[0])
    guard hasSearchIcon, !hasDisqualifyingLeaf, let field = foundField else { return nil }
    return field
  }

  private struct DetectedDisclosureHeader {
    let expanded: Bool
    let chevronElementID: NodeID
  }

  private static func detectDisclosureHeader(in button: Element) -> DetectedDisclosureHeader? {
    guard button.kind == .styledButton else { return nil }
    // Look for DisclosureGroup's HStack starting with sf://chevron.down or sf://chevron.right
    var chevronEl: Element? = nil
    var expanded = false
    var foundNonChevronContent = false

    func walk(_ el: Element) {
      guard el.props.visible else { return }
      switch el.kind {
      case .image:
        if chevronEl == nil {
          if el.props.imagePath == "sf://chevron.down" {
            chevronEl = el
            expanded = true
            return
          } else if el.props.imagePath == "sf://chevron.right" {
            chevronEl = el
            expanded = false
            return
          }
        }
        foundNonChevronContent = true
      case .text, .shape, .path, .button:
        foundNonChevronContent = true
      default:
        for child in el.children {
          walk(child)
        }
      }
    }

    // Ensure the chevron sits on the leading edge of a horizontal row
    func findRow(_ el: Element) -> Element? {
      if case .container(.horizontal) = el.kind { return el }
      if el.children.count == 1 { return findRow(el.children[0]) }
      return nil
    }
    guard let row = findRow(button), row.children.count >= 2 else { return nil }
    walk(row)
    guard let chevron = chevronEl,
          foundNonChevronContent,
          chevron.frame.minX <= button.frame.minX + 16.0,
          chevron.frame.width <= 20.0
    else { return nil }
    return DetectedDisclosureHeader(expanded: expanded, chevronElementID: chevron.id)
  }

  private struct ToolbarHoistMatch {
    let navBarPath: [Int]
    let toolbarBarPath: [Int]
    let toolbarContentElement: Element
    let toolbarContentUseChildrenOnly: Bool
    let dividerPath: [Int]?
    let toolbarBarMaxY: Double
    let shiftY: Double
    let navStackMaxY: Double
  }

  private struct ToolbarHoistContext {
    let navBarPath: [Int]
    let toolbarBarPath: [Int]
    let dividerPath: [Int]?
    let toolbarBarMaxY: Double
    let shiftY: Double
    let navStackMaxY: Double
    let actionKeys: [String]
    let actionsWidth: Double
    let actionsHeight: Double
  }

  private static func isToolbarStripColor(_ color: Color?) -> Bool {
    guard let color else { return false }
    let argb = encodeARGB(color)
    let a = Int((argb >> 24) & 0xFF)
    let r = Int((argb >> 16) & 0xFF)
    let g = Int((argb >> 8) & 0xFF)
    let b = Int(argb & 0xFF)
    guard a >= 250 else { return false }
    let isLight = abs(r - 245) <= 3 && abs(g - 245) <= 3 && abs(b - 247) <= 3
    let isDark = abs(r - 33) <= 3 && abs(g - 33) <= 3 && abs(b - 37) <= 3
    return isLight || isDark
  }

  private static func extractToolbarContentIfStrip(_ el: Element) -> (content: Element, childrenOnly: Bool)? {
    if el.kind == .layer && el.props.layerBehind && el.children.count >= 2 {
      var bgNode = el.children[1]
      while (bgNode.kind == .fragment || bgNode.kind == .frame) && bgNode.children.count == 1 && bgNode.props.background == nil {
        bgNode = bgNode.children[0]
      }
      if isToolbarStripColor(bgNode.props.background) {
        return (el.children[0], false)
      }
    }
    if isToolbarStripColor(el.props.background) {
      return (el, true)
    }
    return nil
  }

  private static func findNavBarPath(in el: Element, path: [Int]) -> (path: [Int], element: Element)? {
    guard el.props.visible else { return nil }
    if let sem = el.props.semanticControl {
      if sem.kind == "navBar" {
        return (path, el)
      }
      if !path.isEmpty && (sem.kind == "navStack" || sem.kind == "sheet") {
        return nil
      }
    }
    if el.kind == .scroll { return nil }
    for (idx, child) in el.children.enumerated() {
      if let found = findNavBarPath(in: child, path: path + [idx]) {
        return found
      }
    }
    return nil
  }

  private static func findHoistedToolbar(in navStack: Element) -> ToolbarHoistMatch? {
    guard let navBarFound = findNavBarPath(in: navStack, path: []) else { return nil }
    let navBarMaxY = navBarFound.element.frame.maxY
    let navBarWidth = navBarFound.element.frame.width
    guard navBarWidth > 0 else { return nil }

    func search(_ el: Element, path: [Int]) -> ToolbarHoistMatch? {
      guard el.props.visible else { return nil }
      if path == navBarFound.path { return nil }
      if !path.isEmpty, let sem = el.props.semanticControl, sem.kind == "navStack" || sem.kind == "sheet" {
        return nil
      }
      if el.kind == .scroll { return nil }

      if case .container(.vertical) = el.kind {
        let visibleIndices = el.children.indices.filter { el.children[$0].props.visible }
        if visibleIndices.count >= 2 {
          let firstIdx = visibleIndices[0]
          let firstEl = el.children[firstIdx]
          if abs(firstEl.frame.minY - navBarMaxY) <= 2.5,
             firstEl.frame.height >= 36.0 && firstEl.frame.height <= 48.0,
             abs(firstEl.frame.width - navBarWidth) <= 4.0,
             let extracted = extractToolbarContentIfStrip(firstEl)
          {
            var dividerPath: [Int]? = nil
            var contentIdx = visibleIndices[1]
            let secondEl = el.children[visibleIndices[1]]
            if visibleIndices.count >= 3,
               secondEl.frame.height <= 2.5,
               abs(secondEl.frame.minY - firstEl.frame.maxY) <= 2.5
            {
              dividerPath = path + [visibleIndices[1]]
              contentIdx = visibleIndices[2]
            }
            let contentEl = el.children[contentIdx]
            let shiftY = contentEl.frame.minY - navBarMaxY
            if shiftY >= 36.0 && shiftY <= 52.0 {
              return ToolbarHoistMatch(
                navBarPath: navBarFound.path,
                toolbarBarPath: path + [firstIdx],
                toolbarContentElement: extracted.content,
                toolbarContentUseChildrenOnly: extracted.childrenOnly,
                dividerPath: dividerPath,
                toolbarBarMaxY: firstEl.frame.maxY,
                shiftY: shiftY,
                navStackMaxY: navStack.frame.maxY
              )
            }
          }
        }
      }

      for (idx, child) in el.children.enumerated() {
        if let found = search(child, path: path + [idx]) {
          return found
        }
      }
      return nil
    }

    return search(navStack, path: [])
  }

  private static func measureToolbarActionBounds(_ el: Element) -> Rect? {
    guard el.props.visible else { return nil }
    var bounds: Rect? = nil
    func include(_ r: Rect) {
      guard r.width > 0 && r.height > 0 else { return }
      if let existing = bounds {
        let minX = min(existing.minX, r.minX)
        let minY = min(existing.minY, r.minY)
        let maxX = max(existing.maxX, r.maxX)
        let maxY = max(existing.maxY, r.maxY)
        bounds = Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
      } else {
        bounds = r
      }
    }
    func walk(_ node: Element) {
      guard node.props.visible else { return }
      if node.props.semanticControl != nil {
        include(node.frame)
        return
      }
      switch node.kind {
      case .text, .button, .image, .shape, .path, .textField, .gradient:
        include(node.frame)
      case .styledButton:
        include(node.frame)
      case .presentation:
        if let base = node.children.first { walk(base) }
      default:
        if node.props.background != nil || node.props.borderWidth > 0 {
          include(node.frame)
        }
        for child in node.children { walk(child) }
      }
    }
    walk(el)
    return bounds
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
    inheritedDark: Bool? = nil,
    seenCounts: inout [String: Int],
    orderOut: inout [String],
    hoist: ToolbarHoistContext? = nil,
    path: [Int] = []
  ) {
    guard element.props.visible else { return }
    // An unselected ViewThatFits candidate has an empty clip. Its fixed-size
    // descendants must not leak into the navigation bar at the origin.
    if element.props.clipped && element.frame.size.isEmpty { return }
    if let h = hoist {
      if path == h.toolbarBarPath || (h.dividerPath != nil && path == h.dividerPath) {
        return
      }
    }
    if let sbh = element.props.statusBarHidden {
      resolvedStatusBarHidden = sbh
    }
    let effectiveEnabled = inheritedEnabled && element.props.enabled && (element.props.disabledOverride.map { !$0 } ?? true)
    let effectiveDark = element.props.colorSchemeOverride.map { $0 == .dark } ?? inheritedDark
    let hasSize = !element.frame.size.isEmpty

    let emitOriginY: Double
    let emitHeightDelta: Double
    if let h = hoist, element.frame.minY >= h.toolbarBarMaxY - 1.0 {
      emitOriginY = originY + h.shiftY
      emitHeightDelta = abs(element.frame.maxY - h.navStackMaxY) <= 2.5 ? h.shiftY : 0
    } else {
      emitOriginY = originY
      emitHeightDelta = 0
    }

    // Semantic controls render with iOS 1:1 visual styling in Compose
    // A scroll view may carry navigation title metadata. Keep its scroll children.
    if let sem = element.props.semanticControl, sem.kind != "scroll" {
      if sem.kind == "navBar" {
        var slotKeys: [String] = []
        func collectNavSlots(_ node: Element) {
          guard node.props.visible else { return }
          if let slotSem = node.props.semanticControl,
            slotSem.kind == "navBarLeading" || slotSem.kind == "navBarPrincipal"
              || slotSem.kind == "navBarTrailing"
          {
            var innerKeys: [String] = []
            for c in node.children {
              collect(
                c,
                originX: node.frame.minX,
                originY: node.frame.minY,
                inheritedEnabled: effectiveEnabled,
                inheritedDark: effectiveDark,
                seenCounts: &seenCounts,
                orderOut: &innerKeys
              )
            }
            if !innerKeys.isEmpty {
              emitNode(
                RenderNode(
                  node,
                  originX: element.frame.minX,
                  originY: element.frame.minY,
                  inheritedEnabled: effectiveEnabled,
                  kindOverride: slotSem.kind,
                  darkOverride: effectiveDark,
                  contentWidth: node.frame.width,
                  contentHeight: node.frame.height
                ),
                childKeys: innerKeys,
                seenCounts: &seenCounts,
                orderOut: &slotKeys
              )
            }
            return
          }
          for c in node.children {
            collectNavSlots(c)
          }
        }
        for c in element.children {
          collectNavSlots(c)
        }
        if let h = hoist, path == h.navBarPath {
          if !h.actionKeys.isEmpty {
            slotKeys.append(contentsOf: h.actionKeys)
          }
          emitNode(
            RenderNode(
              element,
              originX: originX,
              originY: originY,
              inheritedEnabled: effectiveEnabled,
              darkOverride: effectiveDark,
              contentWidth: h.actionsWidth,
              contentHeight: h.actionsHeight
            ),
            childKeys: slotKeys,
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
          return
        }
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: emitOriginY,
            inheritedEnabled: effectiveEnabled,
            darkOverride: effectiveDark,
            heightDelta: emitHeightDelta
          ),
          childKeys: slotKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        return
      }
      if sem.kind == "bottomBar" || sem.kind == "keyboardToolbar" || sem.kind == "tabContent" {
        var childKeys: [String] = []
        for child in element.children {
          collect(
            child,
            originX: element.frame.minX,
            originY: element.frame.minY,
            inheritedEnabled: effectiveEnabled,
            inheritedDark: effectiveDark,
            seenCounts: &seenCounts,
            orderOut: &childKeys
          )
        }
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: emitOriginY,
            inheritedEnabled: effectiveEnabled,
            darkOverride: effectiveDark,
            contentWidth: element.frame.width,
            contentHeight: element.frame.height + emitHeightDelta,
            heightDelta: emitHeightDelta
          ),
          childKeys: childKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        return
      }
      if sem.kind == "sheet" || sem.kind == "navStack" || sem.kind == "listItem" {
        var childKeys: [String] = []
        var childHoist: ToolbarHoistContext? = nil
        if sem.kind == "navStack", let match = Self.findHoistedToolbar(in: element) {
          var actionKeys: [String] = []
          var actionsW = 0.0
          var actionsH = 0.0
          let bounds: Rect?
          if match.toolbarContentUseChildrenOnly {
            var merged: Rect? = nil
            for c in match.toolbarContentElement.children {
              if let r = Self.measureToolbarActionBounds(c) {
                if let ex = merged {
                  let minX = min(ex.minX, r.minX)
                  let minY = min(ex.minY, r.minY)
                  merged = Rect(x: minX, y: minY, width: max(ex.maxX, r.maxX) - minX, height: max(ex.maxY, r.maxY) - minY)
                } else {
                  merged = r
                }
              }
            }
            bounds = merged
          } else {
            bounds = Self.measureToolbarActionBounds(match.toolbarContentElement)
          }
          if let bounds, bounds.width > 0 && bounds.height > 0 {
            actionsW = bounds.width
            actionsH = bounds.height
            if match.toolbarContentUseChildrenOnly {
              for c in match.toolbarContentElement.children {
                collect(
                  c,
                  originX: bounds.minX,
                  originY: bounds.minY,
                  inheritedEnabled: effectiveEnabled,
                  inheritedDark: effectiveDark,
                  seenCounts: &seenCounts,
                  orderOut: &actionKeys
                )
              }
            } else {
              collect(
                match.toolbarContentElement,
                originX: bounds.minX,
                originY: bounds.minY,
                inheritedEnabled: effectiveEnabled,
                inheritedDark: effectiveDark,
                seenCounts: &seenCounts,
                orderOut: &actionKeys
              )
            }
          }
          childHoist = ToolbarHoistContext(
            navBarPath: match.navBarPath,
            toolbarBarPath: match.toolbarBarPath,
            dividerPath: match.dividerPath,
            toolbarBarMaxY: match.toolbarBarMaxY,
            shiftY: match.shiftY,
            navStackMaxY: match.navStackMaxY,
            actionKeys: actionKeys,
            actionsWidth: actionsW,
            actionsHeight: actionsH
          )
        }
        var sheetGrabberShift = 0.0
        for (idx, child) in element.children.enumerated() {
          if sem.kind == "sheet",
            child.props.accessibilityIdentifier == "SwiftUI.SheetDragIndicator"
          {
            sheetGrabberShift = max(sheetGrabberShift, child.frame.height)
            continue
          }
          collect(
            child,
            originX: element.frame.minX,
            originY: element.frame.minY + sheetGrabberShift,
            inheritedEnabled: effectiveEnabled,
            inheritedDark: effectiveDark,
            seenCounts: &seenCounts,
            orderOut: &childKeys,
            hoist: childHoist,
            path: childHoist != nil ? [idx] : []
          )
        }
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: emitOriginY,
            inheritedEnabled: effectiveEnabled,
            darkOverride: effectiveDark,
            contentWidth: element.frame.width,
            contentHeight: max(0, element.frame.height - sheetGrabberShift) + emitHeightDelta,
            heightDelta: emitHeightDelta
          ),
          childKeys: childKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        return
      }
      if sem.kind == "searchField" {
        if hasSize {
          let innerField = Self.findFirstTextField(in: element)
          let selfText = element.props.renderedText ?? element.props.text
          let resolvedText = !selfText.isEmpty
            ? selfText
            : (!sem.subtitle.isEmpty ? sem.subtitle : (innerField.map { $0.props.renderedText ?? $0.props.text } ?? ""))
          let selfPlaceholder = element.props.placeholder.isEmpty ? nil : element.props.placeholder
          let innerPlaceholder = innerField.flatMap { $0.props.placeholder.isEmpty ? nil : $0.props.placeholder }
          let resolvedPlaceholder = selfPlaceholder
            ?? (sem.title.isEmpty ? nil : sem.title)
            ?? innerPlaceholder
          let resolvedDark = element.props.colorSchemeOverride.map { $0 == .dark }
            ?? innerField?.props.colorSchemeOverride.map { $0 == .dark }
            ?? effectiveDark
          emitNode(
            RenderNode(
              element,
              originX: originX,
              originY: emitOriginY,
              inheritedEnabled: effectiveEnabled,
              kindOverride: "searchField",
              idOverride: element.id.rawValue,
              textOverride: resolvedText,
              placeholderOverride: resolvedPlaceholder,
              darkOverride: resolvedDark,
              heightDelta: emitHeightDelta
            ),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
        return
      }
      if sem.kind == "alert" || sem.kind == "confirmationDialog" || hasSize {
        emitNode(
          RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, darkOverride: effectiveDark, heightDelta: emitHeightDelta),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        if sem.kind == "nativeSurface", hasSize, element.handlesPointerInput {
          let hitKind = (element.hasDragGesture || element.hasMagnifyGesture) ? "dragArea" : (element.action != nil ? "hitArea" : "dragArea")
          emitNode(
            RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind, darkOverride: effectiveDark, heightDelta: emitHeightDelta),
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
          RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, darkOverride: effectiveDark, heightDelta: emitHeightDelta),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        if element.kind != .button && element.kind != .textField && element.handlesPointerInput {
          let hitKind = (element.hasDragGesture || element.hasMagnifyGesture) ? "dragArea" : (element.action != nil ? "hitArea" : "dragArea")
          emitNode(
            RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind, darkOverride: effectiveDark, heightDelta: emitHeightDelta),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
      }
    case .styledButton:
      if hasSize, let disclosure = Self.detectDisclosureHeader(in: element) {
        var labelKeys: [String] = []
        func collectExcludingChevron(_ node: Element) {
          guard node.props.visible, node.id != disclosure.chevronElementID else { return }
          if node.children.isEmpty || node.props.semanticControl != nil
              || node.kind == .text || node.kind == .image || node.kind == .shape
              || node.kind == .path || node.kind == .button || node.kind == .textField
          {
            collect(
              node,
              originX: element.frame.minX,
              originY: element.frame.minY,
              inheritedEnabled: effectiveEnabled,
              inheritedDark: effectiveDark,
              seenCounts: &seenCounts,
              orderOut: &labelKeys
            )
            return
          }
          for c in node.children {
            collectExcludingChevron(c)
          }
        }
        for child in element.children {
          collectExcludingChevron(child)
        }
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: emitOriginY,
            inheritedEnabled: effectiveEnabled,
            kindOverride: "disclosureHeader",
            boolValueOverride: disclosure.expanded,
            darkOverride: effectiveDark,
            heightDelta: emitHeightDelta
          ),
          childKeys: labelKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        return
      }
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
            inheritedDark: effectiveDark,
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
            darkOverride: effectiveDark,
            stripEffects: true
          ),
          seenCounts: &seenCounts,
          orderOut: &childKeys
        )
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: emitOriginY,
            inheritedEnabled: effectiveEnabled,
            kindOverride: "group",
            darkOverride: effectiveDark,
            heightDelta: emitHeightDelta
          ),
          childKeys: childKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      } else {
        for (idx, child) in element.children.enumerated() {
          collect(
            child,
            originX: originX,
            originY: originY,
            inheritedEnabled: effectiveEnabled,
            inheritedDark: effectiveDark,
            seenCounts: &seenCounts,
            orderOut: &orderOut,
            hoist: hoist,
            path: hoist != nil ? path + [idx] : []
          )
        }
        if hasSize {
          emitNode(
            RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, kindOverride: "hitArea", darkOverride: effectiveDark, heightDelta: emitHeightDelta),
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
        // The bottom safeAreaInset overlays this viewport, outside the child frame.
        maxBottom = max(maxBottom, child.frame.maxY - element.frame.minY + element.props.scrollContentInsets.bottom)
        collect(
          child,
          originX: element.frame.minX,
          originY: element.frame.minY,
          inheritedEnabled: effectiveEnabled,
          inheritedDark: effectiveDark,
          seenCounts: &seenCounts,
          orderOut: &childKeys
        )
      }
      if element.props.background != nil || element.props.borderWidth > 0 {
        emitNode(
          RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, kindOverride: "shape", darkOverride: effectiveDark, heightDelta: emitHeightDelta),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      }
      emitNode(
        RenderNode(
          element,
          originX: originX,
          originY: emitOriginY,
          inheritedEnabled: effectiveEnabled,
          kindOverride: "scroll",
          darkOverride: effectiveDark,
          contentWidth: maxRight,
          contentHeight: maxBottom,
          heightDelta: emitHeightDelta
        ),
        childKeys: childKeys,
        seenCounts: &seenCounts,
        orderOut: &orderOut
      )
    case .layer:
      if hasSize, let searchField = Self.detectSearchField(in: element) {
        let resolvedText = searchField.props.renderedText ?? searchField.props.text
        let resolvedPlaceholder = searchField.props.placeholder.isEmpty ? nil : searchField.props.placeholder
        let resolvedDark = searchField.props.colorSchemeOverride.map { $0 == .dark }
          ?? element.props.colorSchemeOverride.map { $0 == .dark }
          ?? effectiveDark
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: emitOriginY,
            inheritedEnabled: effectiveEnabled && searchField.props.enabled,
            kindOverride: "searchField",
            idOverride: searchField.id.rawValue,
            textOverride: resolvedText,
            placeholderOverride: resolvedPlaceholder,
            darkOverride: resolvedDark,
            heightDelta: emitHeightDelta
          ),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
        return
      }
      if element.children.count >= 2 {
        let base = element.children[0]
        let layer = element.children[1]
        if element.props.layerBehind {
          collect(layer, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark, seenCounts: &seenCounts, orderOut: &orderOut, hoist: hoist, path: hoist != nil ? path + [1] : [])
          collect(base, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark, seenCounts: &seenCounts, orderOut: &orderOut, hoist: hoist, path: hoist != nil ? path + [0] : [])
        } else {
          collect(base, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark, seenCounts: &seenCounts, orderOut: &orderOut, hoist: hoist, path: hoist != nil ? path + [0] : [])
          collect(layer, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark, seenCounts: &seenCounts, orderOut: &orderOut, hoist: hoist, path: hoist != nil ? path + [1] : [])
        }
      } else {
        for (idx, child) in element.children.enumerated() {
          collect(child, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark, seenCounts: &seenCounts, orderOut: &orderOut, hoist: hoist, path: hoist != nil ? path + [idx] : [])
        }
      }
      if hasSize && element.handlesPointerInput {
        let hitKind = (element.hasDragGesture || element.hasMagnifyGesture) ? "dragArea" : (element.action != nil ? "hitArea" : "dragArea")
        emitNode(
          RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind, darkOverride: effectiveDark, heightDelta: emitHeightDelta),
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
              darkOverride: effectiveDark,
              stripEffects: true,
              heightDelta: emitHeightDelta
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
            inheritedDark: effectiveDark,
            seenCounts: &seenCounts,
            orderOut: &childKeys
          )
        }
        emitNode(
          RenderNode(
            element,
            originX: originX,
            originY: emitOriginY,
            inheritedEnabled: effectiveEnabled,
            kindOverride: element.props.clipped ? "clip" : "group",
            darkOverride: effectiveDark,
            heightDelta: emitHeightDelta
          ),
          childKeys: childKeys,
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      } else {
        if hasSize && (element.props.background != nil || element.props.borderWidth > 0) {
          emitNode(
            RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, kindOverride: "shape", darkOverride: effectiveDark, heightDelta: emitHeightDelta),
            seenCounts: &seenCounts,
            orderOut: &orderOut
          )
        }
        for (idx, child) in element.children.enumerated() {
          collect(child, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark, seenCounts: &seenCounts, orderOut: &orderOut, hoist: hoist, path: hoist != nil ? path + [idx] : [])
        }
      }
      if hasSize && element.handlesPointerInput {
        let hitKind = (element.hasDragGesture || element.hasMagnifyGesture) ? "dragArea" : (element.action != nil ? "hitArea" : "dragArea")
        emitNode(
          RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled, kindOverride: hitKind, darkOverride: effectiveDark, heightDelta: emitHeightDelta),
          seenCounts: &seenCounts,
          orderOut: &orderOut
        )
      }
    case .presentation:
      if let base = element.children.first, element.presentationStyle == .contextMenu, hasSize {
        var children: [String] = []
        collect(base, originX: element.frame.minX, originY: element.frame.minY,
          inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark,
          seenCounts: &seenCounts, orderOut: &children)
        emitNode(
          RenderNode(element, originX: originX, originY: emitOriginY, inheritedEnabled: effectiveEnabled,
            kindOverride: "contextAnchor", darkOverride: effectiveDark, heightDelta: emitHeightDelta),
          childKeys: children, seenCounts: &seenCounts, orderOut: &orderOut)
      } else if let base = element.children.first {
        collect(base, originX: originX, originY: originY, inheritedEnabled: effectiveEnabled, inheritedDark: effectiveDark, seenCounts: &seenCounts, orderOut: &orderOut, hoist: hoist, path: hoist != nil ? path + [0] : [])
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

/// Owns one Android Activity's renderer. SwiftUIComposeHost takes ownership
/// of the handle and releases it on the Android UI thread when closed.
@MainActor
public final class AndroidHost {
  private static weak var activeHost: AndroidHost?
  private static var pendingOrientation: Int32?
  private let renderer: Renderer
  private let backend: AndroidBackend
  public let leafMeasurer: AndroidLeafMeasurer
  private let deltaTracker = SnapshotDeltaTracker<String, RenderNode>()
  private let jsonEncoder = JSONEncoder()
  private var lastHasActiveAnimations = false
  private var lastStatusBarHidden = false
  private let bridgeLock = NSLock()
  nonisolated(unsafe) private var _bridge: OpaquePointer?

  private nonisolated func withRetainedBridge<T>(_ body: (OpaquePointer) -> T) -> T? {
    bridgeLock.lock()
    let ptr = _bridge
    if let ptr {
      swiftui_android_bridge_retain(ptr)
    }
    bridgeLock.unlock()
    guard let ptr else { return nil }
    defer { swiftui_android_bridge_release(ptr) }
    return body(ptr)
  }

  /// Requests native Android Activity screen orientation (`0` = all/unspecified, `1` = portrait, `2` = sensor landscape).
  public static func requestOrientation(_ mode: Int32) {
    if let host = activeHost, host.withRetainedBridge({ swiftui_android_bridge_set_orientation($0, mode) }) != nil {
      return
    }
    pendingOrientation = mode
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
      self?.withRetainedBridge { swiftui_android_bridge_schedule_render($0) }
    }
    backend.environment.openURL = OpenURLAction { [weak self] url in
      guard let self else { return .discarded }
      let handled = self.withRetainedBridge { ptr in
        url.absoluteString.withCString { cStr in
          swiftui_android_bridge_open_url(ptr, cStr)
        }
      } != nil
      return handled ? .handled : .discarded
    }
    CrossSoftKeyboard.shared.registerDismissHandler { [weak self] in
      self?.withRetainedBridge { swiftui_android_bridge_hide_keyboard($0) }
    }
  }

  /// Clears cached text and control measurements (for density or font-scale changes).
  public func invalidateMeasurementCaches() {
    renderer.layoutEngine.invalidateMeasurements()
    leafMeasurer.invalidateCaches()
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

  fileprivate static func fromHandle(_ handle: jlong) -> Unmanaged<AndroidHost>? {
    guard handle != 0, let ptr = UnsafeRawPointer(bitPattern: Int(truncatingIfNeeded: handle)) else {
      return nil
    }
    return Unmanaged.fromOpaque(ptr)
  }

  fileprivate func ensureBridge(env: SwiftUIJNIEnvironment, host: jobject) {
    Self.activeHost = self
    bridgeLock.lock()
    let needsCreate = _bridge == nil
    bridgeLock.unlock()
    if needsCreate, let created = swiftui_android_bridge_create(env, host) {
      bridgeLock.lock()
      if _bridge == nil {
        _bridge = created
        bridgeLock.unlock()
      } else {
        bridgeLock.unlock()
        swiftui_android_bridge_destroy(env, created)
      }
    }
    if let pending = Self.pendingOrientation {
      if withRetainedBridge({ swiftui_android_bridge_set_orientation($0, pending) }) != nil {
        Self.pendingOrientation = nil
      }
    }
  }

  fileprivate func destroyBridge(env: SwiftUIJNIEnvironment) {
    if Self.activeHost === self {
      Self.activeHost = nil
      CrossSoftKeyboard.shared.registerDismissHandler(nil)
    }
    bridgeLock.lock()
    let ptr = _bridge
    _bridge = nil
    bridgeLock.unlock()
    if let ptr {
      swiftui_android_bridge_destroy(env, ptr)
    }
  }

  fileprivate func update(
    env: SwiftUIJNIEnvironment,
    host: jobject,
    forceFull: Bool = false,
    change: (Renderer) -> Void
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
    if hideBars != lastStatusBarHidden {
      lastStatusBarHidden = hideBars
      _ = withRetainedBridge { swiftui_android_bridge_set_system_bars_hidden($0, hideBars ? 1 : 0) }
    }
    if forceFull {
      deltaTracker.reset()
    }
    let hasAnimations = renderer.hasActiveAnimations || (renderer.tree?.hasLayoutAnimation ?? false)
    let delta = deltaTracker.diff(rootOrder: backend.rootOrder, items: backend.items, forceFull: forceFull)
    if delta.mode == .noop && !hasAnimations && !lastHasActiveAnimations {
      return nil
    }
    lastHasActiveAnimations = hasAnimations

    let envelope: SnapshotDeltaEnvelope
    switch delta.mode {
    case .noop:
      envelope = SnapshotDeltaEnvelope(
        mode: .noop,
        sessionGeneration: delta.sessionGeneration,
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
        sessionGeneration: delta.sessionGeneration,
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
        sessionGeneration: delta.sessionGeneration,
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
@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeResize")
public func androidResize(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ width: jdouble, _ height: jdouble,
  _ invalidateMeasurements: jboolean
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.resize(to: Size(width: width, height: height), invalidateMeasurements: invalidateMeasurements != 0)
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeTap")
public func androidTap(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.performTap(NodeID(rawValue: Int(id)))
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativePress")
public func androidPress(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ pressed: jboolean
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.interact(NodeID(rawValue: Int(id)), .pressed(pressed != 0))
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeTextInput")
public func androidTextInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ text: jstring?
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  let swiftText: String
  if let text, let cStr = swiftui_android_get_utf8(env, text) {
    swiftText = String(cString: cStr)
    swiftui_android_release_utf8(env, text, cStr)
  } else {
    swiftText = ""
  }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.input(id: NodeID(rawValue: Int(id)), event: 7, text: swiftText)
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeBoolInput")
public func androidBoolInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ value: jboolean
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.performBoolInput(NodeID(rawValue: Int(id)), value: value != 0)
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeDoubleInput")
public func androidDoubleInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong,
  _ value: jdouble, _ ended: jboolean
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.performDoubleInput(NodeID(rawValue: Int(id)), value: value, ended: ended != 0)
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeIntInput")
public func androidIntInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ value: jint
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.performIntInput(NodeID(rawValue: Int(id)), value: Int(value))
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeStepInput")
public func androidStepInput(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ delta: jint
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.performStepInput(NodeID(rawValue: Int(id)), delta: Int(delta))
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeBack")
public func androidBack(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.performBackInput(NodeID(rawValue: Int(id)))
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeDrag")
public func androidDrag(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong,
  _ phase: jint, _ x: jdouble, _ y: jdouble
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.input(id: NodeID(rawValue: Int(id)), event: Int(phase), point: CGPoint(x: x, y: y))
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeMagnify")
public func androidMagnify(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong,
  _ phase: jint, _ magnification: jdouble, _ velocity: jdouble, _ centerX: jdouble, _ centerY: jdouble
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  let resolvedPhase = MagnifyPhase(rawValue: Int(phase)) ?? .changed
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    _ = $0.performMagnify(
      id: id == 0 ? nil : NodeID(rawValue: Int(id)),
      phase: resolvedPhase,
      magnification: magnification,
      velocity: velocity,
      center: CGPoint(x: centerX, y: centerY)
    )
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeDismissPresentation")
public func androidDismissPresentation(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.dismissActivePresentation()
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeFlushRender")
public func androidFlushRender(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().flushAsyncRender(env: env, host: host)
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeRequestFullSync")
public func androidRequestFullSync(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host, forceFull: true) { renderer in
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeTickAnimation")
public func androidTickAnimation(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().tickAnimation(env: env, host: host)
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeSetColorScheme")
public func androidSetColorScheme(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ isDark: jboolean
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().setColorScheme(
    env: env, host: host, isDark: isDark != 0
  )
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeSetSafeAreaInsets")
public func androidSetSafeAreaInsets(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong,
  _ top: jdouble, _ leading: jdouble, _ bottom: jdouble, _ trailing: jdouble
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().setSafeAreaInsets(
    env: env, host: host, top: top, leading: leading, bottom: bottom, trailing: trailing
  )
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeSurfaceCreated")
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

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeSurfaceChanged")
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

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeSurfaceDestroyed")
public func androidSurfaceDestroyed(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ token: jint
) {
  _ = env
  _ = host
  _ = handle
  AndroidNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceWillDestroy()
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeSurfaceFrame")
public func androidSurfaceFrame(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ token: jint
) -> jint {
  _ = env
  _ = host
  _ = handle
  return AndroidNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceRenderFrame() ?? -1
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeFocus")
public func androidFocus(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong, _ focused: jboolean
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    $0.interact(NodeID(rawValue: Int(id)), .focus(focused != 0))
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeKeyboardHeightChanged")
public func androidKeyboardHeightChanged(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong,
  _ heightDp: jdouble, _ viewportWidthDp: jdouble, _ viewportHeightDp: jdouble
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) { renderer in
    CrossSoftKeyboard.shared.updateKeyboardHeight(
      heightDp,
      viewportWidth: viewportWidthDp,
      viewportHeight: viewportHeightDp
    )
    renderer.renderIfNeeded()
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeSubmit")
public func androidSubmit(
  _ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong, _ id: jlong
) -> jstring? {
  guard let hostRef = AndroidHost.fromHandle(handle) else { return nil }
  return hostRef.takeUnretainedValue().update(env: env, host: host) {
    _ = $0.input(id: NodeID(rawValue: Int(id)), event: 6, value: 13)
  }
}

@MainActor @_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeDestroy")
public func androidDestroy(_ env: SwiftUIJNIEnvironment, _ host: jobject, _ handle: jlong) {
  guard let unmanaged = AndroidHost.fromHandle(handle) else { return }
  unmanaged.takeUnretainedValue().destroyBridge(env: env)
  unmanaged.release()
}

/// Resolves a `mem://frame/…` image node to its encoded bytes for the Compose
/// host, which decodes in memory instead of reading a temporary file. The
/// store is lock-protected and the call only uses the caller's JNIEnv, so the
/// host may invoke this off the main thread and keep large byte copies away
/// from the UI thread.
@_cdecl("Java_dev_crossswift_swiftui_SwiftUIComposeHost_nativeImageBytes")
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
