import CSwiftUIAndroid
import Foundation
import SwiftUIRuntime

private func encodeARGB(_ color: Color) -> UInt32 { color.argb }

private struct EncodedVectorLayer: Equatable, Encodable {
  let commands: [Double]
  let fill: UInt32?
  let stroke: UInt32?
  let strokeWidth: Double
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
    case id, kind, button, text, placeholder, secure, multiline, imagePath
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
    contentHeight: Double = 0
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
      case .shape: resolvedKind = "shape"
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
            strokeWidth: props.borderWidth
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
    imagePath = resolvedImagePath
    vectorBounds = resolvedVectorBounds
    vectorLayers = resolvedVectorLayers
    x = element.frame.minX - originX
    y = element.frame.minY - originY
    width = element.frame.width
    height = element.frame.height
    (fontSize, fontFamily, fontWeight) = (font.size, font.family, Int(font.weight.value))
    switch props.textAlignment {
    case .leading: alignment = "leading"
    case .center: alignment = "center"
    case .trailing: alignment = "trailing"
    }
    lineSpacing = props.lineSpacing
    lineLimit = props.lineLimit
    enabled = inheritedEnabled && props.enabled && props.hitTesting
    opacity = props.opacity
    blurRadius = props.blurRadius
    rotation = props.rotation
    scaleX = props.scaleX
    scaleY = props.scaleY
    if let clipBuilder = element.clipPathBuilder {
      let cmds = clipBuilder(CGRect(x: 0, y: 0, width: element.frame.width, height: element.frame.height)).commands
      clipCommands = cmds.isEmpty ? nil : cmds
    } else {
      clipCommands = nil
    }
    if let firstShadow = props.shadows.first, firstShadow.color.opacity > 0 {
      shadowColor = encodeARGB(firstShadow.color)
      shadowRadius = firstShadow.radius
      shadowX = firstShadow.x
      shadowY = firstShadow.y
    } else {
      shadowColor = nil
      shadowRadius = 0
      shadowX = 0
      shadowY = 0
    }
    foreground = props.foreground.map(encodeARGB)
    background = props.background.map(encodeARGB)
    borderColor = props.borderWidth > 0 ? encodeARGB(props.borderColor) : nil
    borderWidth = props.borderWidth
    cornerRadius = props.cornerRadius
    accessibilityLabel = props.accessibilityLabel
    accessibilityHidden = props.accessibilityHidden
    draggable = element.handlesPointerInput && kindOverride == "dragArea"

    scrollVertical = resolvedKind == "scroll" && props.scrollAxes.contains(.vertical)
    scrollHorizontal = resolvedKind == "scroll" && props.scrollAxes.contains(.horizontal)
    scrollOffsetX = resolvedKind == "scroll" ? props.scrollOffset.x : 0
    scrollOffsetY = resolvedKind == "scroll" ? props.scrollOffset.y : 0
    self.contentWidth = contentWidth
    self.contentHeight = contentHeight

    gradientKind = resolvedGradKind
    gradientColors = resolvedGradColors
    gradientStops = resolvedGradStops
    gradientStartX = gSX
    gradientStartY = gSY
    gradientEndX = gEX
    gradientEndY = gEY

    boolValue = sem?.boolValue ?? false
    doubleValue = sem?.doubleValue ?? 0
    minValue = sem?.minValue ?? 0
    maxValue = sem?.maxValue ?? 1
    stepValue = sem?.stepValue ?? 0
    intValue = sem?.intValue ?? 0
    items = sem.flatMap { $0.items.isEmpty ? nil : $0.items }
    itemIcons = sem.flatMap { $0.itemIcons.isEmpty ? nil : $0.itemIcons }
    title = sem.flatMap { $0.title.isEmpty ? nil : $0.title }
    subtitle = sem.flatMap { $0.subtitle.isEmpty ? nil : $0.subtitle }
    styleName = sem.flatMap { $0.styleName.isEmpty ? nil : $0.styleName }
    tint = sem?.tint.flatMap { color in
      // Treat SwiftUIRuntime's placeholder default accent (#0000FF) as unset so each Android style uses its native accent.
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
}

private final class AndroidBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()
  let needsRenderCommands = false
  private(set) var rootOrder: [String] = []
  private(set) var items: [SnapshotTreeItem<String, RenderNode>] = []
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
      if hasSize && element.props.clipped {
        var childKeys: [String] = []
        if element.props.background != nil || element.props.borderWidth > 0 {
          emitNode(
            RenderNode(
              element,
              originX: element.frame.minX,
              originY: element.frame.minY,
              inheritedEnabled: effectiveEnabled,
              kindOverride: "shape"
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
            kindOverride: "clip"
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

private final class TextMeasurer {
  struct Context {
    let env: SwiftUIJNIEnvironment
    let host: jobject
    let method: jmethodID
  }

  // JNIEnv and the host reference belong to the current JNI call.
  var context: Context?
  var method: jmethodID?
  private let cache = TwoGenerationCache<TextMetricKey, Size>(generationLimit: 1024)

  func measure(_ text: String, font: Font) -> Size {
    let key = TextMetricKey(text: text, font: font)
    if let cached = cache.value(forKey: key) {
      return cached
    }
    guard let context else {
      return Size(width: Double(text.count) * 8, height: Double(font.size))
    }
    let env = context.env
    let packed = UInt64(bitPattern: swiftui_android_measure_text(
      env, context.host, context.method, javaString(text, in: env), Double(font.size),
      javaString(font.family, in: env), Int32(font.weight.value)))
    let size = Size(
      width: Double(Float(bitPattern: UInt32(packed >> 32))),
      height: Double(Float(bitPattern: UInt32(truncatingIfNeeded: packed))))
    cache.setValue(size, forKey: key)
    return size
  }
}

/// Owns one Android Activity's renderer. SwiftUIComposeHost takes ownership
/// of the handle and releases it on the Android UI thread when closed.
@MainActor
public final class AndroidHost {
  private let renderer: Renderer
  private let backend: AndroidBackend
  private let textMeasurer: TextMeasurer
  private let deltaTracker = SnapshotDeltaTracker<String, RenderNode>()
  private let jsonEncoder = JSONEncoder()
  private var lastHasActiveAnimations = false
  private var bridge: OpaquePointer?

  private init(root: AnyView) {
    let backend = AndroidBackend()
    let textMeasurer = TextMeasurer()
    self.backend = backend
    self.textMeasurer = textMeasurer
    renderer = Renderer(
      backend: backend, root: root, size: .zero,
      layoutEngine: LayoutEngine(
        metrics: TextMetrics(buttonHorizontalPadding: 16, buttonVerticalPadding: 16),
        textMeasurer: textMeasurer.measure))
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
    if bridge == nil {
      bridge = swiftui_android_bridge_create(env, host)
    }
  }

  fileprivate func destroyBridge(env: SwiftUIJNIEnvironment) {
    if let bridge {
      self.bridge = nil
      swiftui_android_bridge_destroy(env, bridge)
    }
  }

  fileprivate func update(
    env: SwiftUIJNIEnvironment, host: jobject, change: (Renderer) -> Void
  ) -> jstring? {
    ensureBridge(env: env, host: host)
    if textMeasurer.method == nil {
      textMeasurer.method = swiftui_android_text_measurer(env, host)
    }
    guard let method = textMeasurer.method else { return nil }
    textMeasurer.context = TextMeasurer.Context(env: env, host: host, method: method)
    backend.isInSynchronousUpdate = true
    defer {
      backend.isInSynchronousUpdate = false
      textMeasurer.context = nil
    }
    change(renderer)
    if let pending = backend.pendingAsyncRender {
      backend.pendingAsyncRender = nil
      pending()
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
