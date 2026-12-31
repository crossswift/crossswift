// Appearance-driven iOS 27 grouped Form, Section, and row chrome.

private enum InIOS27GroupedFormKey: EnvironmentKey {
  static let defaultValue = false
}

final class _FormRowBackgroundViewBox: Equatable, @unchecked Sendable {
  let view: AnyView

  init(_ view: AnyView) {
    self.view = view
  }

  static func == (lhs: _FormRowBackgroundViewBox, rhs: _FormRowBackgroundViewBox) -> Bool {
    lhs === rhs
  }
}

enum MobileFormRowBackground: Equatable, Sendable {
  case automatic
  case clear
  case color(Color)
  case view(_FormRowBackgroundViewBox)
}

enum MobileFormRowInsets: Equatable, Sendable {
  case automatic
  case custom(EdgeInsets)
}

struct MobileFormRowSeparator: Equatable, Sendable {
  var top: Visibility? = nil
  var bottom: Visibility? = nil

  mutating func apply(_ visibility: Visibility, edges: VerticalEdge.Set) {
    if edges.contains(.top) { top = visibility }
    if edges.contains(.bottom) { bottom = visibility }
  }

  func merged(over fallback: MobileFormRowSeparator?) -> MobileFormRowSeparator {
    MobileFormRowSeparator(
      top: top ?? fallback?.top,
      bottom: bottom ?? fallback?.bottom
    )
  }
}

private enum MobileFormRowBackgroundKey: EnvironmentKey {
  static let defaultValue: MobileFormRowBackground? = nil
}

private enum MobileFormRowInsetsKey: EnvironmentKey {
  static let defaultValue: MobileFormRowInsets? = nil
}

private enum MobileFormRowSeparatorKey: EnvironmentKey {
  static let defaultValue: MobileFormRowSeparator? = nil
}

extension EnvironmentValues {
  var inIOS27GroupedForm: Bool {
    get { self[InIOS27GroupedFormKey.self] }
    set { self[InIOS27GroupedFormKey.self] = newValue }
  }

  /// True only when `.iOS27` composed appearance is explicitly configured and
  /// the active form style is grouped (default, `.automatic`, or `.grouped`),
  /// keeping macOS 27, unconfigured defaults, Harmony/Android native takeover,
  /// and `.formStyle(.columns)` intact.
  var usesIOS27GroupedForm: Bool {
    usesConfiguredIOS27Appearance && !usesNativeDefaultButton && formStyleKind != .columns
  }

  var mobileFormRowBackground: MobileFormRowBackground? {
    get { self[MobileFormRowBackgroundKey.self] }
    set { self[MobileFormRowBackgroundKey.self] = newValue }
  }

  var mobileFormRowInsets: MobileFormRowInsets? {
    get { self[MobileFormRowInsetsKey.self] }
    set { self[MobileFormRowInsetsKey.self] = newValue }
  }

  var mobileFormRowSeparator: MobileFormRowSeparator? {
    get { self[MobileFormRowSeparatorKey.self] }
    set { self[MobileFormRowSeparatorKey.self] = newValue }
  }
}

enum MobileFormMetrics {
  static let horizontalInset: CGFloat = 16
  static let formContentInsets = EdgeInsets(
    top: 20,
    leading: Double(horizontalInset),
    bottom: 20,
    trailing: Double(horizontalInset)
  )
  static let defaultSectionSpacing: Double = 20
  static let cardCornerRadius: CGFloat = 26
  static let sectionHeaderSpacing: Double = 8
  static let sectionHeaderTopSpacing: Double = 12
  static let sectionHeaderHorizontalInset: CGFloat = 20
  static let sectionFooterHorizontalInset: CGFloat = 20
  static let sectionHeaderFont: Font = .system(size: 17, weight: .medium)
  static let sectionFooterFont: Font = .system(size: 13, weight: .regular)
  static let defaultRowBodyFont: Font = .system(size: 17, weight: .regular)
  static let rowVerticalInset: Double = 15
  static let rowHorizontalInset: Double = 20
  static let rowInsets = EdgeInsets(
    top: rowVerticalInset,
    leading: rowHorizontalInset,
    bottom: rowVerticalInset,
    trailing: rowHorizontalInset
  )
  static let rowMinHeight: Double = 52
  static let legacyCompactTextFieldMinHeight: Double = 28
  static let switchInlineLayoutHeight: CGFloat = 22
  static let controlLabelPreferredMinSpacing: CGFloat = 14
  static let controlLabelCompactMinSpacing: CGFloat = 8
  static let compactFormReferenceRowInnerWidth: Double = 330
  static let adaptiveTrackingMinCompression: Double = -0.30
  static let adaptiveTrackingMaxCompressionRatio: Double = 0.04
  static let separatorHeight: Double = 1
  static let separatorInsets = EdgeInsets(
    top: 0,
    leading: rowHorizontalInset,
    bottom: 0,
    trailing: rowHorizontalInset
  )
  static let mixedGroupSpacing: Double = 12

  static func scaledFont(_ base: Font, dynamicTypeSize: DynamicTypeSize) -> Font {
    IOS27TextFieldMetrics.scaledFont(base, dynamicTypeSize: dynamicTypeSize)
  }

  static func resolvedRowBodyFont(in env: EnvironmentValues) -> Font {
    scaledFont(defaultRowBodyFont, dynamicTypeSize: env.dynamicTypeSize)
  }

  static func resolvedSectionHeaderFont(in env: EnvironmentValues) -> Font {
    scaledFont(sectionHeaderFont, dynamicTypeSize: env.dynamicTypeSize)
  }

  static func resolvedSectionFooterFont(in env: EnvironmentValues) -> Font {
    scaledFont(sectionFooterFont, dynamicTypeSize: env.dynamicTypeSize)
  }

  /// Estimates the single-line width of Latin text in Apple SF Pro 17pt
  /// without hardcoding any strings, used solely to detect labels near the
  /// compact grouped-form single-line wrap threshold where uncalibrated host
  /// fonts at 17pt can overshoot native advances.
  static func estimatedSFPro17Width(of text: String, weight: Font.Weight = .regular) -> Double {
    var width = 0.0
    for scalar in text.unicodeScalars {
      switch scalar.value {
      case 0x20:
        width += 4.3
      case 0x69, 0x6A, 0x6C, 0x49, 0x21, 0x27, 0x2C, 0x2E, 0x3A, 0x3B, 0x7C:
        width += 4.4
      case 0x66, 0x72, 0x74, 0x28, 0x29, 0x2D, 0x2F, 0x5B, 0x5D:
        width += 5.5
      case 0x6D, 0x77:
        width += 13.2
      case 0x4D, 0x57:
        width += 14.5
      case 0x41...0x5A:
        width += 10.9
      case 0x30...0x39:
        width += 9.6
      default:
        width += 8.8
      }
    }
    if weight == .medium {
      width *= 1.025
    }
    return width
  }

  /// Computes a gentle, bounded negative tracking adjustment for default 17pt
  /// Latin control-row labels whose estimated native width falls in the
  /// compact single-line crowding zone. Short labels and genuinely multi-line
  /// labels keep zero tracking so neither is unnecessarily compressed.
  static func adaptiveRowLabelTracking(
    for text: String,
    font: Font,
    targetSingleLineWidth: Double,
    in env: EnvironmentValues
  ) -> Double {
    guard env.horizontalSizeClass == .compact,
      env.font == nil,
      env.dynamicTypeSize == .large,
      font.family == Font.body.family,
      !font.isItalic,
      abs(Double(font.size) - Double(defaultRowBodyFont.size)) < 0.01,
      font.weight == .regular || font.weight == .medium,
      text.count >= 2,
      !text.contains("\n"),
      TextMeasureRequest.usesDesktopMetrics(text),
      targetSingleLineWidth > 60
    else {
      return 0
    }

    let estimated = estimatedSFPro17Width(of: text, weight: font.weight)
    let lowerThreshold = targetSingleLineWidth * 0.67
    let upperThreshold = targetSingleLineWidth + 15.0
    guard estimated >= lowerThreshold, estimated <= upperThreshold else {
      return 0
    }

    let span = max(1.0, targetSingleLineWidth - lowerThreshold)
    let progress = min(1.0, max(0.0, (estimated - lowerThreshold) / span))
    let maxCompression = -min(0.68, Double(font.size) * adaptiveTrackingMaxCompressionRatio)
    return adaptiveTrackingMinCompression + progress * (maxCompression - adaptiveTrackingMinCompression)
  }
}

struct _ListRowBackgroundModifier<Content: View, Background: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let background: Background?

  var body: Never { fatalError("_ListRowBackgroundModifier is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    let resolved: MobileFormRowBackground = {
      guard let background else { return .automatic }
      if Background.self == EmptyView.self {
        return .clear
      }
      if let color = background as? Color {
        if color.resolved(in: env.colorScheme).opacity <= 0.001 {
          return .clear
        }
        return .color(color)
      }
      return .view(_FormRowBackgroundViewBox(AnyView(background)))
    }()

    let saved = EnvironmentValues.current
    var scoped = saved
    scoped.mobileFormRowBackground = resolved
    EnvironmentValues.current = scoped
    var element = _render(content, path: path)
    EnvironmentValues.current = saved

    let key = ObjectIdentifier(MobileFormRowBackgroundKey.self)
    if element.layoutValues[key] == nil {
      element.layoutValues[key] = resolved
      element.markExternallyTransformedIfEvaluated()
    }
    return element
  }
}

struct _ListRowInsetsModifier<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let insets: EdgeInsets?

  var body: Never { fatalError("_ListRowInsetsModifier is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let resolved: MobileFormRowInsets = insets.map { .custom($0) } ?? .automatic

    let saved = EnvironmentValues.current
    var scoped = saved
    scoped.mobileFormRowInsets = resolved
    EnvironmentValues.current = scoped
    var element = _render(content, path: path)
    EnvironmentValues.current = saved

    let key = ObjectIdentifier(MobileFormRowInsetsKey.self)
    if element.layoutValues[key] == nil {
      element.layoutValues[key] = resolved
      element.markExternallyTransformedIfEvaluated()
    }
    return element
  }
}

struct _ListRowSeparatorModifier<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let visibility: Visibility
  let edges: VerticalEdge.Set

  var body: Never { fatalError("_ListRowSeparatorModifier is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let saved = EnvironmentValues.current
    var scoped = saved
    var nextEnv = saved.mobileFormRowSeparator ?? MobileFormRowSeparator()
    nextEnv.apply(visibility, edges: edges)
    scoped.mobileFormRowSeparator = nextEnv
    EnvironmentValues.current = scoped
    var element = _render(content, path: path)
    EnvironmentValues.current = saved

    let key = ObjectIdentifier(MobileFormRowSeparatorKey.self)
    var existing =
      (element.layoutValues[key] as? MobileFormRowSeparator) ?? MobileFormRowSeparator()
    if edges.contains(.top), existing.top == nil {
      existing.top = visibility
    }
    if edges.contains(.bottom), existing.bottom == nil {
      existing.bottom = visibility
    }
    element.layoutValues[key] = existing
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}

struct IOS27GroupedFormSectionChrome: Equatable, Sendable {
  let hasHeader: Bool
  let hasFooter: Bool
}

private enum IOS27GroupedFormSectionChromeKey: EnvironmentKey {
  static let defaultValue: IOS27GroupedFormSectionChrome? = nil
}

private func extractMobileFormLayoutValue<T>(
  _ key: ObjectIdentifier,
  from element: Element
) -> T? {
  if let value = element.layoutValues[key] as? T {
    return value
  }
  switch element.kind {
  case .frame, .padding, .fragment, .styledButton:
    if element.children.count == 1 {
      return extractMobileFormLayoutValue(key, from: element.children[0])
    }
  case .layer:
    if !element.children.isEmpty {
      return extractMobileFormLayoutValue(key, from: element.children[0])
    }
  default:
    break
  }
  return nil
}

struct IOS27GroupedFormSections<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let spacing: Double
  let content: Content

  var body: Never { fatalError("IOS27GroupedFormSections is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let savedAxis = EnvironmentValues.current.enclosingStackAxis
    let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
    let savedLazyKey = EnvironmentValues.current.lazyStackKey
    EnvironmentValues.current.enclosingStackAxis = .vertical
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    defer {
      EnvironmentValues.current.enclosingStackAxis = savedAxis
      EnvironmentValues.current.lazyContainerContext = savedLazyCtx
      EnvironmentValues.current.lazyStackKey = savedLazyKey
    }

    let raw = flattenChildren(_render(content, path: path))
    guard !raw.isEmpty else {
      var vp = NodeProps()
      vp.spacing = spacing
      vp.horizontalAlignment = .leading
      return Element(kind: .container(.vertical), props: vp)
    }

    let chromeKey = ObjectIdentifier(IOS27GroupedFormSectionChromeKey.self)
    var children: [Element] = []
    children.reserveCapacity(raw.count)

    var previousChrome: IOS27GroupedFormSectionChrome? = nil
    for (index, item) in raw.enumerated() {
      let currentChrome: IOS27GroupedFormSectionChrome? =
        extractMobileFormLayoutValue(chromeKey, from: item)
      let needsHeaderTopSpacing =
        index > 0
        && (currentChrome?.hasHeader ?? false)
        && !(previousChrome?.hasFooter ?? false)

      if needsHeaderTopSpacing {
        var padProps = NodeProps()
        padProps.padding = EdgeInsets(
          top: MobileFormMetrics.sectionHeaderTopSpacing,
          leading: 0,
          bottom: 0,
          trailing: 0
        )
        padProps.fillWidth = true
        padProps.isListSection = item.props.isListSection
        children.append(Element(kind: .padding, props: padProps, children: [item]))
      } else {
        children.append(item)
      }
      previousChrome = currentChrome
    }

    var vp = NodeProps()
    vp.spacing = spacing
    vp.horizontalAlignment = .leading
    return Element(kind: .container(.vertical), props: vp, children: children)
  }
}

/// Adaptive horizontal layout for labeled control rows (e.g., `Toggle`, `DatePicker`)
/// inside iOS 27 grouped forms. Prefers the native ~14pt minimum gap between label and
/// trailing control, relaxes smoothly down to 8pt only when doing so keeps a borderline
/// single-line label from wrapping, and restores the full 14pt gap when long text wraps.
private struct _IOS27AdaptiveLabeledRowLayout: _FillsHintingLayoutBridge {
  let preferredMinSpacing: CGFloat
  let compactMinSpacing: CGFloat

  func fills(horizontal: Bool) -> Bool? {
    horizontal ? true : false
  }

  private func resolve(
    width: CGFloat?,
    height: CGFloat?,
    children: [Element],
    engine: LayoutEngine
  ) -> (labelSize: CGSize, controlSize: CGSize, rowWidth: CGFloat, rowHeight: CGFloat) {
    guard children.count == 2 else {
      return (.zero, .zero, width ?? 0, 0)
    }
    let label = children[0]
    let control = children[1]

    let controlSize = engine.sizeThatFits(
      control,
      proposal: ProposedViewSize(width: nil, height: height)
    )
    let labelIdeal = engine.sizeThatFits(
      label,
      proposal: ProposedViewSize(width: nil, height: height)
    )

    guard let offeredWidth = width, offeredWidth.isFinite else {
      let totalW = labelIdeal.width + preferredMinSpacing + controlSize.width
      let totalH = max(labelIdeal.height, controlSize.height)
      return (labelIdeal, controlSize, totalW, totalH)
    }

    let remaining = max(0, offeredWidth - controlSize.width)
    let preferredBudget = max(0, remaining - preferredMinSpacing)
    let compactBudget = max(0, remaining - compactMinSpacing)

    let resolvedLabelSize: CGSize
    if labelIdeal.width <= preferredBudget {
      let safeIdealWidth = min(preferredBudget, max(labelIdeal.width, labelIdeal.width.rounded(.up)))
      if label.kind == .text {
        resolvedLabelSize = CGSize(width: safeIdealWidth, height: labelIdeal.height)
      } else {
        let offered = engine.sizeThatFits(
          label,
          proposal: ProposedViewSize(width: preferredBudget, height: height)
        )
        if offered.height <= labelIdeal.height + 0.5 {
          resolvedLabelSize = CGSize(
            width: max(safeIdealWidth, min(offered.width, preferredBudget)),
            height: max(labelIdeal.height, offered.height)
          )
        } else {
          resolvedLabelSize = CGSize(width: safeIdealWidth, height: labelIdeal.height)
        }
      }
    } else if labelIdeal.width <= compactBudget {
      let safeCompactWidth = min(compactBudget, max(labelIdeal.width, labelIdeal.width.rounded(.up)))
      resolvedLabelSize = CGSize(width: safeCompactWidth, height: labelIdeal.height)
    } else {
      let wrapped = engine.sizeThatFits(
        label,
        proposal: ProposedViewSize(width: preferredBudget, height: height)
      )
      resolvedLabelSize = CGSize(
        width: preferredBudget,
        height: wrapped.height
      )
    }

    let rowHeight = max(resolvedLabelSize.height, controlSize.height)
    return (resolvedLabelSize, controlSize, max(offeredWidth, controlSize.width), rowHeight)
  }

  func measure(
    _ proposal: ProposedViewSize,
    children: [Element],
    engine: LayoutEngine
  ) -> CGSize {
    let resolved = resolve(
      width: proposal.width,
      height: proposal.height,
      children: children,
      engine: engine
    )
    return CGSize(width: resolved.rowWidth, height: resolved.rowHeight)
  }

  func placements(
    _ bounds: CGRect,
    children: [Element],
    engine: LayoutEngine
  ) -> [CGRect] {
    guard children.count == 2 else {
      return Array(repeating: .zero, count: children.count)
    }
    let resolved = resolve(
      width: bounds.width,
      height: bounds.height,
      children: children,
      engine: engine
    )
    let labelY = bounds.minY + (bounds.height - resolved.labelSize.height) * 0.5
    let controlX = max(bounds.minX, bounds.maxX - resolved.controlSize.width)
    let controlY = bounds.minY + (bounds.height - resolved.controlSize.height) * 0.5
    return [
      CGRect(
        x: bounds.minX,
        y: labelY,
        width: resolved.labelSize.width,
        height: resolved.labelSize.height
      ),
      CGRect(
        x: controlX,
        y: controlY,
        width: resolved.controlSize.width,
        height: resolved.controlSize.height
      ),
    ]
  }
}

struct IOS27GroupedFormSectionRows<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content

  var body: Never { fatalError("IOS27GroupedFormSectionRows is primitive") }

  private struct PreparedRow {
    var element: Element
    let isClear: Bool
    let separator: MobileFormRowSeparator
  }

  private struct RowRun {
    let isClear: Bool
    var rows: [PreparedRow]
  }

  @discardableResult
  private static func applyDefaultRowTypography(
    _ element: inout Element,
    bodyFont: Font
  ) -> Bool {
    var changed = false
    if element.kind == .text, element.props.hitTesting, element.props.font == nil {
      element.props.font = bodyFont
      changed = true
    }
    for index in element.children.indices {
      if applyDefaultRowTypography(&element.children[index], bodyFont: bodyFont) {
        changed = true
      }
    }
    if changed {
      element.markExternallyTransformedIfEvaluated()
    }
    return changed
  }

  private static func constrainedRowWidth(
    _ availableRowWidth: Double,
    for props: NodeProps
  ) -> Double {
    var width = availableRowWidth
    if let frameWidth = props.frameWidth, frameWidth.isFinite {
      width = min(width, max(0, frameWidth))
    }
    if let maxWidth = props.maxWidth, maxWidth.isFinite {
      width = min(width, max(0, maxWidth))
    }
    return width
  }

  private static func trailingRowControlTargetLabelWidth(
    in element: Element,
    availableRowWidth: Double,
    preferredSpacing: Double
  ) -> Double? {
    if let semantic = element.props.semanticControl {
      switch semantic.kind {
      case "switch":
        return availableRowWidth
          - Double(IOS27SwitchMetrics.trackWidth)
          - preferredSpacing
      case "datePicker":
        let estimatedControlWidth: Double
        switch semantic.subtitle {
        case "hourAndMinute": estimatedControlWidth = 75
        case "dateAndTime": estimatedControlWidth = 195
        default: estimatedControlWidth = 125
        }
        return availableRowWidth
          - estimatedControlWidth
          - preferredSpacing
      default:
        break
      }
    }
    for child in element.children {
      if let width = trailingRowControlTargetLabelWidth(
        in: child,
        availableRowWidth: availableRowWidth,
        preferredSpacing: preferredSpacing
      ) {
        return width
      }
    }
    return nil
  }

  @discardableResult
  private static func applyAdaptiveLabelTracking(
    _ element: inout Element,
    targetSingleLineWidth: Double,
    in env: EnvironmentValues,
    bodyFont: Font
  ) -> Bool {
    switch element.kind {
    case .text:
      guard element.props.hitTesting,
        element.props.tracking == 0,
        element.props.textRuns.isEmpty,
        element.props.lineLimit == nil,
        !element.props.fixedWidth
      else {
        return false
      }
      let resolvedFont = element.props.font ?? bodyFont
      let tracking = MobileFormMetrics.adaptiveRowLabelTracking(
        for: element.props.text,
        font: resolvedFont,
        targetSingleLineWidth: targetSingleLineWidth,
        in: env
      )
      guard tracking != 0 else { return false }
      element.props.tracking = tracking
      element.markExternallyTransformedIfEvaluated()
      return true
    case .frame:
      guard !element.props.fixedWidth,
        !element.props.hasAspectConstraint,
        element.children.count == 1
      else {
        return false
      }
      let nextTarget = constrainedRowWidth(targetSingleLineWidth, for: element.props)
      if applyAdaptiveLabelTracking(
        &element.children[0],
        targetSingleLineWidth: nextTarget,
        in: env,
        bodyFont: bodyFont
      ) {
        element.markExternallyTransformedIfEvaluated()
        return true
      }
      return false
    case .padding:
      guard !element.props.fixedWidth, element.children.count == 1 else { return false }
      let nextTarget = max(
        0,
        constrainedRowWidth(targetSingleLineWidth, for: element.props)
          - element.props.padding.horizontal
      )
      if applyAdaptiveLabelTracking(
        &element.children[0],
        targetSingleLineWidth: nextTarget,
        in: env,
        bodyFont: bodyFont
      ) {
        element.markExternallyTransformedIfEvaluated()
        return true
      }
      return false
    case .fragment:
      guard !element.props.fixedWidth, element.children.count == 1 else { return false }
      if applyAdaptiveLabelTracking(
        &element.children[0],
        targetSingleLineWidth: targetSingleLineWidth,
        in: env,
        bodyFont: bodyFont
      ) {
        element.markExternallyTransformedIfEvaluated()
        return true
      }
      return false
    default:
      return false
    }
  }

  @discardableResult
  private static func applyAdaptiveLabeledControlRow(
    _ element: inout Element,
    in env: EnvironmentValues,
    bodyFont: Font,
    availableRowWidth: Double = MobileFormMetrics.compactFormReferenceRowInnerWidth
  ) -> Bool {
    guard !element.props.fixedWidth else {
      return false
    }

    switch element.kind {
    case .frame:
      guard !element.props.hasAspectConstraint, element.children.count == 1 else {
        return false
      }
      let childWidth = constrainedRowWidth(availableRowWidth, for: element.props)
      if applyAdaptiveLabeledControlRow(
        &element.children[0],
        in: env,
        bodyFont: bodyFont,
        availableRowWidth: childWidth
      ) {
        element.markExternallyTransformedIfEvaluated()
        return true
      }
      return false

    case .padding:
      guard element.children.count == 1 else {
        return false
      }
      let childWidth = max(
        0,
        constrainedRowWidth(availableRowWidth, for: element.props)
          - element.props.padding.horizontal
      )
      if applyAdaptiveLabeledControlRow(
        &element.children[0],
        in: env,
        bodyFont: bodyFont,
        availableRowWidth: childWidth
      ) {
        element.markExternallyTransformedIfEvaluated()
        return true
      }
      return false

    case .container(.vertical), .fragment:
      let childWidth = constrainedRowWidth(availableRowWidth, for: element.props)
      var changed = false
      for index in element.children.indices {
        if applyAdaptiveLabeledControlRow(
          &element.children[index],
          in: env,
          bodyFont: bodyFont,
          availableRowWidth: childWidth
        ) {
          changed = true
        }
      }
      if changed {
        element.markExternallyTransformedIfEvaluated()
      }
      return changed

    case .layer, .presentation:
      guard !element.children.isEmpty else {
        return false
      }
      let childWidth = constrainedRowWidth(availableRowWidth, for: element.props)
      if applyAdaptiveLabeledControlRow(
        &element.children[0],
        in: env,
        bodyFont: bodyFont,
        availableRowWidth: childWidth
      ) {
        element.markExternallyTransformedIfEvaluated()
        return true
      }
      return false

    case .container(.horizontal):
      guard element.props.spacing == 0,
        element.props.verticalAlignment == .center,
        element.children.count == 3,
        element.children[0].kind != .spacer,
        element.children[1].kind == .spacer
      else {
        return false
      }

      let spacerMinLength = CGFloat(element.children[1].props.spacerMinLength)
      let preferredGap = max(spacerMinLength, MobileFormMetrics.controlLabelPreferredMinSpacing)
      let compactGap =
        spacerMinLength > MobileFormMetrics.controlLabelPreferredMinSpacing
        ? spacerMinLength
        : min(preferredGap, MobileFormMetrics.controlLabelCompactMinSpacing)
      let rowWidth = constrainedRowWidth(availableRowWidth, for: element.props)
      guard let targetLabelWidth = trailingRowControlTargetLabelWidth(
        in: element.children[2],
        availableRowWidth: rowWidth,
        preferredSpacing: Double(preferredGap)
      ) else {
        return false
      }

      var leadingLabel = element.children[0]
      let trailingControl = element.children[2]

      _ = applyAdaptiveLabelTracking(
        &leadingLabel,
        targetSingleLineWidth: targetLabelWidth,
        in: env,
        bodyFont: bodyFont
      )

      element.kind = .customLayout
      element.children = [leadingLabel, trailingControl]
      element.layout = _IOS27AdaptiveLabeledRowLayout(
        preferredMinSpacing: preferredGap,
        compactMinSpacing: compactGap
      )
      element.markExternallyTransformedIfEvaluated()
      return true

    default:
      return false
    }
  }

  @discardableResult
  private static func stripLegacyCompactFieldMinHeight(_ element: inout Element) -> Bool {
    if element.kind == .textField,
      element.props.plainTextField,
      element.props.minHeight == MobileFormMetrics.legacyCompactTextFieldMinHeight
    {
      element.props.minHeight = nil
      element.markExternallyTransformedIfEvaluated()
      return true
    }
    var changed = false
    for index in element.children.indices {
      if stripLegacyCompactFieldMinHeight(&element.children[index]) {
        changed = true
      }
    }
    if changed {
      element.markExternallyTransformedIfEvaluated()
    }
    return changed
  }

  private static func overlayTopDivider(on row: Element) -> Element {
    let divider = MobileListAppearance.makeHairlineDivider(
      insets: MobileFormMetrics.separatorInsets,
      height: MobileFormMetrics.separatorHeight
    )
    var layerProps = NodeProps()
    layerProps.alignment = .top
    layerProps.layerBehind = false
    return Element(kind: .layer, props: layerProps, children: [row, divider])
  }

  private static func wrapCard(
    _ rowsStack: Element,
    path: ViewPath,
    groupIndex: Int
  ) -> Element {
    let cardShape = RoundedRectangle(
      cornerRadius: MobileFormMetrics.cardCornerRadius,
      style: .continuous
    )
    let cardBackgroundEl = _render(
      cardShape.fill(MobileListPalette.cardBackground),
      path: path.appending(id: "_ios27FormCard.\(groupIndex)")
    )
    var layerProps = NodeProps()
    layerProps.alignment = .center
    layerProps.layerBehind = true
    layerProps.cornerRadius = Double(MobileFormMetrics.cardCornerRadius)
    layerProps.clipped = true
    var card = Element(
      kind: .layer,
      props: layerProps,
      children: [rowsStack, cardBackgroundEl]
    )
    card.clipPathBuilder = { cardShape.path(in: $0) }
    card.roundedClipRadius = MobileFormMetrics.cardCornerRadius
    return card
  }

  func _makeElement(path: ViewPath) -> Element {
    let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
    let savedLazyKey = EnvironmentValues.current.lazyStackKey
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    defer {
      EnvironmentValues.current.lazyContainerContext = savedLazyCtx
      EnvironmentValues.current.lazyStackKey = savedLazyKey
    }

    let env = EnvironmentValues.current
    let raw = flattenChildren(_render(content, path: path))
    guard !raw.isEmpty else { return Element(kind: .empty) }

    let bgKey = ObjectIdentifier(MobileFormRowBackgroundKey.self)
    let insetsKey = ObjectIdentifier(MobileFormRowInsetsKey.self)
    let sepKey = ObjectIdentifier(MobileFormRowSeparatorKey.self)
    let bodyFont = MobileFormMetrics.resolvedRowBodyFont(in: env)

    var runs: [RowRun] = []
    for (idx, item) in raw.enumerated() {
      let resolvedBg: MobileFormRowBackground =
        extractMobileFormLayoutValue(bgKey, from: item) ?? env.mobileFormRowBackground ?? .automatic
      let resolvedInsets: MobileFormRowInsets =
        extractMobileFormLayoutValue(insetsKey, from: item) ?? env.mobileFormRowInsets ?? .automatic
      let rowSepOverride: MobileFormRowSeparator? = extractMobileFormLayoutValue(sepKey, from: item)
      let resolvedSep =
        (rowSepOverride ?? MobileFormRowSeparator()).merged(over: env.mobileFormRowSeparator)

      var normalizedItem = item
      Self.applyDefaultRowTypography(&normalizedItem, bodyFont: bodyFont)
      let padding: EdgeInsets
      let minHeight: Double?
      switch resolvedInsets {
      case .automatic:
        padding = MobileFormMetrics.rowInsets
        minHeight = MobileFormMetrics.rowMinHeight
        Self.stripLegacyCompactFieldMinHeight(&normalizedItem)
        Self.applyAdaptiveLabeledControlRow(&normalizedItem, in: env, bodyFont: bodyFont)
      case .custom(let customInsets):
        padding = customInsets
        minHeight = nil
      }

      let rowContent: Element
      if padding == .zero {
        rowContent = normalizedItem
      } else {
        var padProps = NodeProps()
        padProps.padding = padding
        padProps.fillWidth = true
        rowContent = Element(kind: .padding, props: padProps, children: [normalizedItem])
      }

      var rowFrameProps = NodeProps()
      rowFrameProps.fillWidth = true
      rowFrameProps.minHeight = minHeight
      rowFrameProps.alignment = .leading
      var itemSemantic = SemanticControl(kind: "listItem")
      itemSemantic.usesComposedContent = true
      rowFrameProps.semanticControl = itemSemantic
      var rowElement = Element(kind: .frame, props: rowFrameProps, children: [rowContent])

      let isClear: Bool
      switch resolvedBg {
      case .automatic:
        isClear = false
      case .clear:
        isClear = true
      case .color(let color):
        isClear = false
        let bgEl = _render(
          Rectangle().fill(color),
          path: path.appending(id: "_ios27FormRowBg.\(idx)")
        )
        var bgLayerProps = NodeProps()
        bgLayerProps.alignment = .center
        bgLayerProps.layerBehind = true
        rowElement = Element(kind: .layer, props: bgLayerProps, children: [rowElement, bgEl])
      case .view(let box):
        isClear = false
        let bgEl = _render(
          box.view,
          path: path.appending(id: "_ios27FormRowBg.\(idx)")
        )
        var bgLayerProps = NodeProps()
        bgLayerProps.alignment = .center
        bgLayerProps.layerBehind = true
        rowElement = Element(kind: .layer, props: bgLayerProps, children: [rowElement, bgEl])
      }

      let prepared = PreparedRow(element: rowElement, isClear: isClear, separator: resolvedSep)
      if let lastIndex = runs.indices.last, runs[lastIndex].isClear == isClear {
        runs[lastIndex].rows.append(prepared)
      } else {
        runs.append(RowRun(isClear: isClear, rows: [prepared]))
      }
    }

    var renderedGroups: [Element] = []
    renderedGroups.reserveCapacity(runs.count)

    for (groupIdx, run) in runs.enumerated() {
      var groupRows: [Element] = []
      groupRows.reserveCapacity(run.rows.count)
      for (rowIdx, row) in run.rows.enumerated() {
        var el = row.element
        if rowIdx > 0 {
          let prevSep = run.rows[rowIdx - 1].separator
          let currSep = row.separator
          let showSeparator: Bool
          if run.isClear {
            showSeparator =
              (prevSep.bottom == .visible || currSep.top == .visible)
              && prevSep.bottom != .hidden && currSep.top != .hidden
          } else {
            showSeparator = prevSep.bottom != .hidden && currSep.top != .hidden
          }
          if showSeparator {
            el = Self.overlayTopDivider(on: el)
          }
        }
        groupRows.append(el)
      }

      if run.isClear {
        if groupRows.count == 1 {
          renderedGroups.append(groupRows[0])
        } else {
          var vp = NodeProps()
          vp.spacing = 0
          vp.horizontalAlignment = .leading
          vp.fillWidth = true
          renderedGroups.append(Element(kind: .container(.vertical), props: vp, children: groupRows))
        }
      } else {
        var vp = NodeProps()
        vp.spacing = 0
        vp.horizontalAlignment = .leading
        vp.fillWidth = true
        let stack = Element(kind: .container(.vertical), props: vp, children: groupRows)
        renderedGroups.append(Self.wrapCard(stack, path: path, groupIndex: groupIdx))
      }
    }

    if renderedGroups.count == 1 {
      return renderedGroups[0]
    }
    var outerProps = NodeProps()
    outerProps.spacing = MobileFormMetrics.mixedGroupSpacing
    outerProps.horizontalAlignment = .leading
    outerProps.fillWidth = true
    return Element(kind: .container(.vertical), props: outerProps, children: renderedGroups)
  }
}

struct IOS27GroupedFormSectionView<Header: View, Content: View, Footer: View>: View {
  let header: Header
  let content: Content
  let footer: Footer

  var body: some View {
    let env = EnvironmentValues.current
    let chrome = IOS27GroupedFormSectionChrome(
      hasHeader: Header.self != EmptyView.self,
      hasFooter: Footer.self != EmptyView.self
    )
    let sectionStack = VStack(alignment: .leading, spacing: MobileFormMetrics.sectionHeaderSpacing) {
      if Header.self != EmptyView.self {
        header
          .font(MobileFormMetrics.resolvedSectionHeaderFont(in: env))
          .foregroundStyle(MobileListPalette.sectionHeaderForeground)
          .padding(.horizontal, MobileFormMetrics.sectionHeaderHorizontalInset)
          ._applyMinListHeaderHeight(env.defaultMinListHeaderHeight)
      }
      IOS27GroupedFormSectionRows(content: content)
      if Footer.self != EmptyView.self {
        footer
          .font(MobileFormMetrics.resolvedSectionFooterFont(in: env))
          .foregroundStyle(MobileListPalette.sectionFooterForeground)
          .padding(.horizontal, MobileFormMetrics.sectionFooterHorizontalInset)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)

    TransformView(content: sectionStack) { element in
      element.layoutValues[ObjectIdentifier(IOS27GroupedFormSectionChromeKey.self)] = chrome
    }
  }
}
