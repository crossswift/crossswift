// Appearance-driven TextField, SecureField, and TextEditor metrics, colors,
// and composed field chrome for iOS 27 mobile and macOS 27 desktop targets.

extension EnvironmentValues {
  /// Renders composed iOS 27 text-input chrome and typography when `.iOS27` is
  /// explicitly configured on a composed host, preserving macOS 27, unconfigured
  /// platform defaults, and native mobile takeover hosts.
  var usesComposedIOS27TextField: Bool {
    usesConfiguredIOS27Appearance && !usesNativeDefaultButton
  }
}

package struct DesktopTextFieldMetrics {
  let horizontalPadding: Double
  let verticalPadding: Double
  let cornerRadius: Double
  let font: Font

  init(_ size: ControlSize) {
    switch size {
    case .mini:
      (horizontalPadding, verticalPadding, cornerRadius, font) = (4, 2, 4, .system(size: 9))
    case .small:
      (horizontalPadding, verticalPadding, cornerRadius, font) = (5, 2, 5, .system(size: 11))
    case .regular:
      (horizontalPadding, verticalPadding, cornerRadius, font) = (6, 3, 6, .body)
    case .large, .extraLarge:
      (horizontalPadding, verticalPadding, cornerRadius, font) = (9, 5, 9, .body)
    }
  }

  package static let restingBorderWidth: Double = 1.0
  static let focusedBorderWidth: Double = 2.0
}

enum DesktopTextFieldPalette {
  static let roundedBackground = Color { scheme in
    let level = scheme == .dark ? 0.12 : 1.0
    return (r: level, g: level, b: level, a: 1.0)
  }

  static func restingBorder(enabled: Bool) -> Color {
    Color { scheme in
      if scheme == .dark {
        return (r: 1.0, g: 1.0, b: 1.0, a: enabled ? 0.16 : 0.10)
      }
      return (r: 0.0, g: 0.0, b: 0.0, a: enabled ? 0.16 : 0.10)
    }
  }

  static let disabledText = Color { scheme in
    scheme == .dark
      ? (r: 1.0, g: 1.0, b: 1.0, a: 0.35)
      : (r: 0.0, g: 0.0, b: 0.0, a: 0.35)
  }
}

struct IOS27TextFieldMetrics {
  let horizontalPadding: Double
  let verticalPadding: Double
  let multilineVerticalPadding: Double
  let cornerRadius: Double
  let minHeight: Double
  let font: Font

  init(_ size: ControlSize) {
    switch size {
    case .mini:
      (horizontalPadding, verticalPadding, multilineVerticalPadding, cornerRadius, minHeight, font) =
        (6, 3, 4.0, 4.5, 24, .system(size: 13))
    case .small:
      (horizontalPadding, verticalPadding, multilineVerticalPadding, cornerRadius, minHeight, font) =
        (7, 3, 5.0, 5.0, 28, .system(size: 15))
    case .regular:
      (horizontalPadding, verticalPadding, multilineVerticalPadding, cornerRadius, minHeight, font) =
        (8, 4, 20.0 / 3.0, 5.5, 34, .system(size: 17))
    case .large:
      (horizontalPadding, verticalPadding, multilineVerticalPadding, cornerRadius, minHeight, font) =
        (10, 7, 8.0, 6.0, 40, .system(size: 17))
    case .extraLarge:
      (horizontalPadding, verticalPadding, multilineVerticalPadding, cornerRadius, minHeight, font) =
        (12, 8, 10.0, 6.0, 46, .system(size: 19))
    }
  }

  static let restingBorderWidth: Double = 0.5
  static let focusedBorderWidth: Double = 1.0
  static let editorContentInsets = EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)

  static func dynamicTypeDelta(for size: DynamicTypeSize) -> CGFloat {
    switch size {
    case .xSmall: return -3
    case .small: return -2
    case .medium: return -1
    case .large: return 0
    case .xLarge: return 2
    case .xxLarge: return 4
    case .xxxLarge: return 6
    }
  }

  static func scaledFont(_ base: Font, dynamicTypeSize: DynamicTypeSize) -> Font {
    let delta = dynamicTypeDelta(for: dynamicTypeSize)
    guard delta != 0 else { return base }
    var scaled = base
    scaled.size = max(10, base.size + delta)
    return scaled
  }
}

enum IOS27TextFieldPalette {
  private static func dynamicHex(
    light: UInt32,
    dark: UInt32,
    lightOpacity: Double,
    darkOpacity: Double
  ) -> Color {
    Color { scheme in
      let isDark = scheme == .dark
      let hex = isDark ? dark : light
      let r = Double((hex >> 16) & 0xFF) / 255.0
      let g = Double((hex >> 8) & 0xFF) / 255.0
      let b = Double(hex & 0xFF) / 255.0
      let a = isDark ? darkOpacity : lightOpacity
      return (r: r, g: g, b: b, a: a)
    }
  }

  /// Light iOS 27 rounded fields paint a crisp white surface; dark fields stay
  /// transparent inside their hairline outline.
  static let roundedBackground = Color { scheme in
    scheme == .dark
      ? (r: 0.0, g: 0.0, b: 0.0, a: 0.0)
      : (r: 1.0, g: 1.0, b: 1.0, a: 1.0)
  }

  /// Default `TextEditor` system background (`#FFFFFF` light, `#000000` dark).
  static let editorBackground = Color { scheme in
    scheme == .dark
      ? (r: 0.0, g: 0.0, b: 0.0, a: 1.0)
      : (r: 1.0, g: 1.0, b: 1.0, a: 1.0)
  }

  static func restingBorder(enabled: Bool) -> Color {
    dynamicHex(
      light: 0x3C3C43,
      dark: 0xEBEBF5,
      lightOpacity: enabled ? 0.20 : 0.12,
      darkOpacity: enabled ? 0.22 : 0.14
    )
  }

  static let disabledText = dynamicHex(
    light: 0x3C3C43,
    dark: 0xEBEBF5,
    lightOpacity: 0.36,
    darkOpacity: 0.36
  )

  /// Matches iOS `UIColor.placeholderText` (`#3C3C43` @ 30% light, `#EBEBF5` @ 30% dark),
  /// softening when disabled and increasing contrast when requested.
  static func placeholderText(
    enabled: Bool,
    contrast: ColorSchemeContrast = .standard
  ) -> Color {
    let opacity: Double
    if contrast == .increased {
      opacity = enabled ? 0.40 : 0.28
    } else {
      opacity = enabled ? 0.30 : 0.22
    }
    return dynamicHex(
      light: 0x3C3C43,
      dark: 0xEBEBF5,
      lightOpacity: opacity,
      darkOpacity: opacity
    )
  }
}

struct TextFieldChromeSpec {
  let horizontalPadding: Double
  let verticalPadding: Double
  let cornerRadius: Double
  let minHeight: Double?
  let background: Color
  let restingBorderColor: Color
  let restingBorderWidth: Double
  let focusedBorderColor: Color
  let focusedBorderWidth: Double
  let usesOverlayRing: Bool
}

enum TextFieldAppearance {
  static func defaultFont(in env: EnvironmentValues) -> Font? {
    if env.drawsDesktopControls {
      return DesktopTextFieldMetrics(env.controlSize).font
    }
    if env.usesComposedIOS27TextField {
      return IOS27TextFieldMetrics.scaledFont(
        IOS27TextFieldMetrics(env.controlSize).font,
        dynamicTypeSize: env.dynamicTypeSize
      )
    }
    return nil
  }

  static func usesComposedPlaceholder(in env: EnvironmentValues) -> Bool {
    env.usesComposedIOS27TextField
  }

  static func placeholderColor(in env: EnvironmentValues) -> Color {
    IOS27TextFieldPalette.placeholderText(
      enabled: env.isEnabled,
      contrast: env.colorSchemeContrast
    )
  }

  static func makePlaceholderElement(
    text: String,
    font: Font?,
    prompt: Text?,
    textAlignment: TextAlignment,
    multiline: Bool,
    in env: EnvironmentValues
  ) -> Element {
    var resolvedFont = prompt?.textFont ?? font
    if let bold = prompt?.textBold {
      resolvedFont = (resolvedFont ?? .body).bold(bold)
    }
    if let italic = prompt?.textItalic {
      resolvedFont = (resolvedFont ?? .body).italic(italic)
    }
    var props = NodeProps()
    props.text = text
    props.font = resolvedFont
    props.foreground = prompt?.textColor ?? placeholderColor(in: env)
    props.tracking = prompt?.textTracking ?? 0
    props.fillWidth = true
    props.lineLimit = multiline ? nil : 1
    props.truncationMode = .tail
    props.textAlignment = textAlignment
    props.hitTesting = false
    props.accessibilityHidden = true
    return Element(kind: .text, props: props)
  }

  /// Stacks the composed placeholder above the native editor inside a `.zStack`
  /// so GTK paints it above `GtkEntry`/`GtkTextView` while `hitTesting = false`
  /// passes pointer events through to the editor.
  ///
  /// Standalone plain fields pass `colorScheme` to keep one stable transparent
  /// container across empty/non-empty transitions so sibling indices never shift
  /// and the native editor keeps focus. Inside `ComposedTextFieldChrome`,
  /// `colorScheme` is `nil` so the `.zStack` flattens into the chrome container
  /// while keeping a stable Element tree shape for non-coalescing renderers.
  static func composeEditorWithPlaceholder(
    editor: Element,
    placeholder: Element?,
    colorScheme: ColorScheme?,
    autoGrowing: Bool = false,
    minHeight: Double = 0
  ) -> Element {
    var stackProps = NodeProps()
    stackProps.alignment = editor.props.multiline ? .topLeading : .leading
    stackProps.fillWidth = true
    stackProps.colorSchemeOverride = colorScheme
    var children = [editor]
    if let placeholder {
      children.append(placeholder)
    }
    if autoGrowing && editor.props.multiline {
      var element = Element(kind: .customLayout, props: stackProps, children: children)
      element.layout = AutoGrowingMultilineFieldLayout(minHeight: minHeight)
      return element
    }
    return Element(kind: .zStack, props: stackProps, children: children)
  }

  static func disabledTextColor(in env: EnvironmentValues) -> Color? {
    if env.drawsDesktopControls {
      return DesktopTextFieldPalette.disabledText
    }
    if env.usesComposedIOS27TextField {
      return IOS27TextFieldPalette.disabledText
    }
    return nil
  }

  static func desktopChromeSpec(in env: EnvironmentValues) -> TextFieldChromeSpec {
    let metrics = DesktopTextFieldMetrics(env.controlSize)
    return TextFieldChromeSpec(
      horizontalPadding: metrics.horizontalPadding,
      verticalPadding: metrics.verticalPadding,
      cornerRadius: metrics.cornerRadius,
      minHeight: nil,
      background: DesktopTextFieldPalette.roundedBackground,
      restingBorderColor: DesktopTextFieldPalette.restingBorder(enabled: env.isEnabled),
      restingBorderWidth: DesktopTextFieldMetrics.restingBorderWidth,
      focusedBorderColor: env.tint.opacity(0.85),
      focusedBorderWidth: DesktopTextFieldMetrics.focusedBorderWidth,
      usesOverlayRing: false
    )
  }

  static func ios27ChromeSpec(
    in env: EnvironmentValues,
    multiline: Bool = false
  ) -> TextFieldChromeSpec {
    let metrics = IOS27TextFieldMetrics(env.controlSize)
    return TextFieldChromeSpec(
      horizontalPadding: metrics.horizontalPadding,
      verticalPadding: multiline ? metrics.multilineVerticalPadding : metrics.verticalPadding,
      cornerRadius: metrics.cornerRadius,
      minHeight: metrics.minHeight,
      background: IOS27TextFieldPalette.roundedBackground,
      restingBorderColor: IOS27TextFieldPalette.restingBorder(enabled: env.isEnabled),
      restingBorderWidth: IOS27TextFieldMetrics.restingBorderWidth,
      focusedBorderColor: MobileButtonPalette.tint(env.tint).opacity(0.75),
      focusedBorderWidth: IOS27TextFieldMetrics.focusedBorderWidth,
      usesOverlayRing: true
    )
  }
}

/// Sizes an auto-growing multiline `TextField(..., axis: .vertical)` to its
/// natural wrapped content (or placeholder) height instead of stretching
/// greedily to a finite height proposal (such as `.frame(maxHeight:)` or a
/// fixed container slot), while still clamping cleanly when content exceeds
/// that maximum height.
private struct AutoGrowingMultilineFieldLayout: _FillsHintingLayoutBridge {
  let minHeight: Double

  var translatesWithBounds: Bool { true }

  func fills(horizontal: Bool) -> Bool? {
    horizontal ? true : false
  }

  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    let widthOffer: CGFloat? = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil }
    let contentProposal = ProposedViewSize(width: widthOffer, height: nil)
    var naturalWidth: Double = 0
    var naturalHeight: Double = max(0, minHeight)
    for child in children {
      let measured = engine.sizeThatFits(child, proposal: contentProposal)
      naturalWidth = max(naturalWidth, Double(measured.width))
      naturalHeight = max(naturalHeight, Double(measured.height))
    }
    let resolvedWidth = widthOffer.map { Double($0) } ?? naturalWidth
    let resolvedHeight: Double
    if let proposedHeight = proposal.height, proposedHeight.isFinite {
      resolvedHeight = min(naturalHeight, max(0, Double(proposedHeight)))
    } else {
      resolvedHeight = naturalHeight
    }
    return CGSize(width: resolvedWidth, height: resolvedHeight)
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    guard !children.isEmpty else { return [] }
    let width = max(0, bounds.width)
    let height = max(0, bounds.height)
    let widthProposal = ProposedViewSize(width: width, height: nil)
    return children.enumerated().map { index, child in
      if index == 0 {
        return CGRect(x: bounds.minX, y: bounds.minY, width: width, height: height)
      }
      let measured = engine.sizeThatFits(child, proposal: widthProposal)
      let childHeight = min(height, max(0, measured.height))
      return CGRect(x: bounds.minX, y: bounds.minY, width: width, height: childHeight)
    }
  }
}

/// Keeps the native editor mounted while the surrounding border and focus ring update.
struct ComposedTextFieldChrome: View, _PrimitiveView {
  typealias Body = Never
  let editor: Element
  var placeholder: Element? = nil
  let spec: TextFieldChromeSpec
  @State var focused = false

  var body: Never { fatalError() }

  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    let active = focused && env.isEnabled

    if !spec.usesOverlayRing {
      var chrome = NodeProps()
      chrome.fillWidth = true
      chrome.padding = EdgeInsets(
        top: spec.verticalPadding,
        leading: spec.horizontalPadding,
        bottom: spec.verticalPadding,
        trailing: spec.horizontalPadding
      )
      chrome.cornerRadius = spec.cornerRadius
      chrome.background = spec.background
      chrome.borderWidth = active ? spec.focusedBorderWidth : spec.restingBorderWidth
      chrome.borderColor = active ? spec.focusedBorderColor : spec.restingBorderColor
      var border = Element(kind: .padding, props: chrome, children: [editor])
      // Native focus events bubble from the editor to its retained parent chrome.
      border.focusAction = { focused = $0 }
      return border
    }

    let innerMinHeight = spec.minHeight.map { max(0, $0 - spec.verticalPadding * 2) } ?? 0
    let bodyChild: Element
    if editor.props.multiline {
      bodyChild = TextFieldAppearance.composeEditorWithPlaceholder(
        editor: editor,
        placeholder: placeholder,
        colorScheme: nil,
        autoGrowing: true,
        minHeight: innerMinHeight
      )
    } else {
      var alignProps = NodeProps()
      alignProps.fillWidth = true
      if innerMinHeight > 0 {
        alignProps.minHeight = innerMinHeight
      }
      alignProps.alignment = .leading
      let editorContent = TextFieldAppearance.composeEditorWithPlaceholder(
        editor: editor,
        placeholder: placeholder,
        colorScheme: nil
      )
      bodyChild = Element(kind: .frame, props: alignProps, children: [editorContent])
    }

    var chrome = NodeProps()
    chrome.fillWidth = true
    chrome.padding = EdgeInsets(
      top: spec.verticalPadding,
      leading: spec.horizontalPadding,
      bottom: spec.verticalPadding,
      trailing: spec.horizontalPadding
    )
    chrome.cornerRadius = spec.cornerRadius
    chrome.background = spec.background
    var bodyElement = Element(kind: .padding, props: chrome, children: [bodyChild])
    // Native focus events bubble from the editor to its retained ancestors.
    bodyElement.focusAction = { focused = $0 }

    var ringProps = NodeProps()
    ringProps.fillWidth = true
    ringProps.fillHeight = true
    ringProps.hitTesting = false
    ringProps.cornerRadius = spec.cornerRadius
    ringProps.borderWidth = active ? spec.focusedBorderWidth : spec.restingBorderWidth
    ringProps.borderColor = active ? spec.focusedBorderColor : spec.restingBorderColor
    ringProps.isBoxShape = true
    ringProps.shapeDrawing = ShapeDrawing(box: .rounded(.continuous), stroke: .inside)
    let ring = Element(kind: .shape, props: ringProps)

    var layerProps = NodeProps()
    layerProps.layerBehind = false
    layerProps.alignment = .center
    layerProps.fillWidth = true
    return Element(kind: .layer, props: layerProps, children: [bodyElement, ring])
  }
}
