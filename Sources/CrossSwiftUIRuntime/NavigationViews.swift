
// MARK: - NavigationPath & navigationDestination

/// Deferred JSON payload for custom `Codable & Hashable` `NavigationPath` elements
/// restored across hot-reload boundaries before `.navigationDestination(for:)` runs.
struct _DeferredCodableNavigationPayload: Hashable {
  let typeName: String
  let payload: String
  let label: String
}

/// Type-erased list of Hashable navigation values used with `NavigationStack(path:)`.
public struct NavigationPath: Equatable {
  struct Box: Equatable {
    let typeID: ObjectIdentifier
    let value: AnyHashable
    let raw: Any
    let label: String

    init<V: Hashable>(_ value: V) {
      self.typeID = ObjectIdentifier(V.self)
      self.value = AnyHashable(value)
      self.raw = value
      self.label = String(describing: value)
    }

    init(deferred: _DeferredCodableNavigationPayload) {
      self.typeID = ObjectIdentifier(_DeferredCodableNavigationPayload.self)
      self.value = AnyHashable(deferred)
      self.raw = deferred
      self.label = deferred.label
    }

    static func == (lhs: Box, rhs: Box) -> Bool {
      lhs.typeID == rhs.typeID && lhs.value == rhs.value
    }
  }

  var boxes: [Box] = []

  public init() {}

  public init<S: Sequence>(_ elements: S) where S.Element: Hashable {
    self.boxes = elements.map { Box($0) }
  }

  public var count: Int { boxes.count }
  public var isEmpty: Bool { boxes.isEmpty }

  public mutating func append<V: Hashable>(_ value: V) {
    boxes.append(Box(value))
  }

  public mutating func removeLast(_ k: Int = 1) {
    guard k > 0 else { return }
    let n = min(k, boxes.count)
    boxes.removeLast(n)
  }
}

final class _NavigationDestinationRegistry {
  var factories: [ObjectIdentifier: (Any) -> AnyView] = [:]
  var deferredFactories: [String: (String) -> AnyView?] = [:]
  var needsResolution = false

  func markNeedsResolution() {
    needsResolution = true
  }

  func register<D: Hashable>(_ type: D.Type, builder: @escaping (D) -> AnyView) {
    let typeID = ObjectIdentifier(type)
    let isNew = factories[typeID] == nil
    factories[typeID] = { raw in
      guard let value = raw as? D else { return AnyView(EmptyView()) }
      return builder(value)
    }
    if let decodableType = D.self as? any Decodable.Type {
      let typeName = HotReloadCodec.normalizeTypeName(String(reflecting: D.self))
      deferredFactories[typeName] = { payload in
        guard let decoded = HotReloadCodec.decodeCodable(decodableType, from: payload) as? D else {
          return nil
        }
        return builder(decoded)
      }
    }
    if isNew && needsResolution {
      needsResolution = false
      LifecycleRegistry.shared.enqueue {
        StateRegistry.shared.notifyChange()
      }
    }
  }

  func resolve(typeID: ObjectIdentifier, value: Any) -> AnyView? {
    factories[typeID]?(value)
  }

  func resolveDeferred(typeName: String, payload: String) -> AnyView? {
    deferredFactories[typeName]?(payload)
  }
}

private enum _NavigationDestinationRegistryKey: EnvironmentKey {
  static let defaultValue: _NavigationDestinationRegistry? = nil
}

extension EnvironmentValues {
  var _navigationDestinations: _NavigationDestinationRegistry? {
    get { self[_NavigationDestinationRegistryKey.self] }
    set { self[_NavigationDestinationRegistryKey.self] = newValue }
  }
}

@MainActor
private protocol _RootNavigationDestinations {
  func registerDestinations(in registry: _NavigationDestinationRegistry)
}

private struct _NavigationDestinationModifier<Content: View, D: Hashable, Destination: View>:
  View, _PrimitiveView, _RootNavigationDestinations
{
  typealias Body = Never
  let content: Content
  let dataType: D.Type
  let destination: (D) -> Destination
  var body: Never { fatalError("_NavigationDestinationModifier is primitive") }

  private func register(in registry: _NavigationDestinationRegistry) {
    registry.register(dataType) { value in
      AnyView(destination(value))
    }
  }

  func registerDestinations(in registry: _NavigationDestinationRegistry) {
    register(in: registry)
    (content as? any _RootNavigationDestinations)?.registerDestinations(in: registry)
  }

  func _makeElement(path: ViewPath) -> Element {
    if let registry = EnvironmentValues.current._navigationDestinations {
      register(in: registry)
    }
    return _render(content, path: path)
  }
}

private struct _NavigationPresentedDestinationModifier<Content: View, Destination: View>: View {
  let content: Content
  let isPresented: Binding<Bool>
  let destination: () -> Destination
  @Environment(\._navigationActions) private var navActions
  @State private var didPush = false

  var body: some View {
    content
      .onChange(of: isPresented.wrappedValue) { _, newValue in
        if newValue && !didPush {
          didPush = true
          navActions.push?("", AnyView(destination()))
        } else if !newValue && didPush {
          didPush = false
          navActions.pop?()
        }
      }
  }
}

extension View {
  public func navigationDestination<D: Hashable, C: View>(
    for data: D.Type,
    @ViewBuilder destination: @escaping (D) -> C
  ) -> some View {
    _NavigationDestinationModifier(content: self, dataType: data, destination: destination)
  }

  public func navigationDestination<V: View>(
    isPresented: Binding<Bool>,
    @ViewBuilder destination: @escaping () -> V
  ) -> some View {
    _NavigationPresentedDestinationModifier(
      content: self, isPresented: isPresented, destination: destination
    )
  }

  public func navigationDestination<D: Hashable, C: View>(
    item: Binding<D?>,
    @ViewBuilder destination: @escaping (D) -> C
  ) -> some View {
    let presented = Binding<Bool>(
      get: { item.wrappedValue != nil },
      set: { if !$0 { item.wrappedValue = nil } }
    )
    return _NavigationPresentedDestinationModifier(
      content: self,
      isPresented: presented,
      destination: {
        Group {
          if let val = item.wrappedValue {
            destination(val)
          }
        }
      }
    )
  }
}

// MARK: - NavigationSplitView, NavigationStack & NavigationLink

public struct NavigationSplitViewVisibility: Equatable, Sendable {
  public static let automatic = NavigationSplitViewVisibility()
  public static let all = NavigationSplitViewVisibility()
  public static let doubleColumn = NavigationSplitViewVisibility()
  public static let detailOnly = NavigationSplitViewVisibility()
}

public struct NavigationSplitViewStyle: Sendable {
  public static let automatic = NavigationSplitViewStyle()
  public static let balanced = NavigationSplitViewStyle()
  public static let prominentDetail = NavigationSplitViewStyle()
}

struct SidebarColumnWidthPreferenceKey: PreferenceKey {
  static var defaultValue: CGFloat? { nil }
  static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
    value = value ?? nextValue()
  }
}

struct _ToolbarContentBox {
  let view: AnyView
}

struct _ExternalSplitDetailBox {
  let depth: @MainActor () -> Int
  let topView: @MainActor () -> AnyView?
  let pageKey: @MainActor () -> String
  let pop: @MainActor () -> Void
  let popToRoot: @MainActor () -> Void
}

final class _SplitSidebarSelectionHandler: @unchecked Sendable {
  var handler: (@MainActor () -> Void)? = nil

  @MainActor func invoke() {
    handler?()
  }
}

final class _SplitDetailNavigationHost: @unchecked Sendable {
  var push: (@MainActor (String, AnyView) -> Void)? = nil
  var pop: (@MainActor () -> Void)? = nil
  var popToRoot: (@MainActor () -> Void)? = nil
  var activateExternal: (@MainActor (_ExternalSplitDetailBox) -> Void)? = nil
}

private enum _NavigationTitleOverrideKey: EnvironmentKey {
  static let defaultValue: String? = nil
}

private enum _NavigationToolbarContentKey: EnvironmentKey {
  static let defaultValue: _ToolbarContentBox? = nil
}

private enum _SplitDetailNavigationHostKey: EnvironmentKey {
  static let defaultValue: _SplitDetailNavigationHost? = nil
}

private enum _SplitSidebarDidSelectKey: EnvironmentKey {
  static let defaultValue: _SplitSidebarSelectionHandler? = nil
}

extension EnvironmentValues {
  var _navigationTitleOverride: String? {
    get { self[_NavigationTitleOverrideKey.self] }
    set { self[_NavigationTitleOverrideKey.self] = newValue }
  }

  var _navigationToolbarContent: _ToolbarContentBox? {
    get { self[_NavigationToolbarContentKey.self] }
    set { self[_NavigationToolbarContentKey.self] = newValue }
  }

  var _splitDetailNavigationHost: _SplitDetailNavigationHost? {
    get { self[_SplitDetailNavigationHostKey.self] }
    set { self[_SplitDetailNavigationHostKey.self] = newValue }
  }

  var _splitSidebarDidSelect: _SplitSidebarSelectionHandler? {
    get { self[_SplitSidebarDidSelectKey.self] }
    set { self[_SplitSidebarDidSelectKey.self] = newValue }
  }

  /// True only when `.iOS27` composed appearance is explicitly configured
  /// without native host control takeover, keeping macOS 27, unconfigured
  /// defaults, and native mobile hosts untouched.
  var usesIOS27ComposedNavigationBar: Bool {
    usesConfiguredIOS27Appearance && !usesNativeDefaultButton
  }
}

private enum _IOS27NavigationBarMetrics {
  static let inlineBarHeight: CGFloat = MobileNavigationBar.inlineHeight
  static let largeTitleRowHeight: CGFloat = MobileNavigationBar.titleHeight
  static let horizontalInset: CGFloat = 16
  static let slotSpacing: CGFloat = 8
  static let itemSpacing: Double = 8
  static let controlSize: CGFloat = 44
  static let backChevronFontSize: CGFloat = 18
  static let backChevronWidth: CGFloat = 18
  static let backChevronHeight: CGFloat = 18
  static let iconButtonGlyphFontSize: CGFloat = 18
  static let labelIconFontSize: CGFloat = 16
  static let textButtonFontSize: CGFloat = 17
  static let textButtonHorizontalPadding: CGFloat = 15
  static let inlineTitleFontSize: CGFloat = 17
  static let largeTitleFontSize: CGFloat = 34
  static let controlBorderWidth: CGFloat = 1
  static let controlShadowRadius: CGFloat = 5
  static let controlShadowY: CGFloat = 2
  static let minimumCenterReserveMax: Double = 56
  static let minimumCenterReserveFraction: Double = 0.22
}

private enum _IOS27NavigationBarPalette {
  private static func dynamicHex(
    light: UInt32,
    dark: UInt32,
    lightOpacity: Double = 1.0,
    darkOpacity: Double = 1.0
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

  static let defaultBarBackground = dynamicHex(light: 0xF7F7F9, dark: 0x0E0E10)
  static let controlSurfaceResting = dynamicHex(light: 0xFFFFFF, dark: 0x1C1C1E)
  static let controlSurfacePressed = dynamicHex(light: 0xE5E5EA, dark: 0x2C2C2E)
  static let controlSurfaceDisabled = dynamicHex(
    light: 0xFFFFFF,
    dark: 0x1C1C1E,
    lightOpacity: 0.78,
    darkOpacity: 0.72
  )
  static let controlBorder = Color { scheme in
    scheme == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.08)
  }
  static let controlShadow = Color { scheme in
    scheme == .dark ? (0, 0, 0, 0.32) : (0, 0, 0, 0.08)
  }

  static func barBackground(usesGroupedBackdrop: Bool) -> Color {
    usesGroupedBackdrop ? MobileListPalette.groupedBackground : defaultBarBackground
  }

  static func controlFill(enabled: Bool, pressed: Bool) -> Color {
    if !enabled { return controlSurfaceDisabled }
    return pressed ? controlSurfacePressed : controlSurfaceResting
  }
}

private struct _IOS27BackButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let isPressed = env.isEnabled && configuration.isPressed
    configuration.label
      .frame(
        width: _IOS27NavigationBarMetrics.controlSize,
        height: _IOS27NavigationBarMetrics.controlSize
      )
      .background(
        _IOS27NavigationBarPalette.controlFill(enabled: env.isEnabled, pressed: isPressed),
        in: Circle()
      )
      .overlay {
        Circle()
          .strokeBorder(
            _IOS27NavigationBarPalette.controlBorder,
            lineWidth: _IOS27NavigationBarMetrics.controlBorderWidth
          )
          .allowsHitTesting(false)
      }
      .shadow(
        color: _IOS27NavigationBarPalette.controlShadow,
        radius: _IOS27NavigationBarMetrics.controlShadowRadius,
        x: 0,
        y: _IOS27NavigationBarMetrics.controlShadowY
      )
      .contentShape(Circle())
  }
}

private struct _IOS27BackButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "chevron.left")
        .font(.system(size: _IOS27NavigationBarMetrics.backChevronFontSize, weight: .semibold))
        .foregroundStyle(Color.primary)
        .frame(
          width: _IOS27NavigationBarMetrics.backChevronWidth,
          height: _IOS27NavigationBarMetrics.backChevronHeight
        )
    }
    .buttonStyle(_IOS27BackButtonStyle())
    .accessibilityLabel("Back")
    .accessibilityIdentifier("SwiftUI.NavigationBackButton")
  }
}

private struct _RenderedElementView: View, _PrimitiveView {
  typealias Body = Never
  let element: Element

  var body: Never { fatalError("_RenderedElementView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    element
  }
}

private struct _IOS27ToolbarLabelAnalysis {
  var hasText = false
  var hasIcon = false
  var hasCustomSurface = false

  var isIconOnly: Bool { hasIcon && !hasText }
}

private func _analyzeIOS27ToolbarLabel(
  _ element: Element,
  colorScheme: ColorScheme,
  into analysis: inout _IOS27ToolbarLabelAnalysis
) {
  guard element.props.visible else { return }
  if let background = element.props.background,
    background.resolved(in: colorScheme).opacity > 0.01
  {
    analysis.hasCustomSurface = true
  }
  switch element.kind {
  case .text:
    if !element.props.text.isEmpty || !element.props.textRuns.isEmpty {
      analysis.hasText = true
    }
  case .image, .path:
    analysis.hasIcon = true
  case .shape, .gradient:
    if element.props.gradient != nil {
      analysis.hasCustomSurface = true
    } else if let background = element.props.background,
      background.resolved(in: colorScheme).opacity > 0.01
    {
      analysis.hasCustomSurface = true
    }
  default:
    break
  }
  for child in element.children {
    _analyzeIOS27ToolbarLabel(child, colorScheme: colorScheme, into: &analysis)
  }
}

@discardableResult
private func _applyIOS27ToolbarLabelDefaults(
  _ element: inout Element,
  inheritedCustomFont: Bool,
  defaultTextFont: Font,
  targetIconFont: Font
) -> Bool {
  var mutated = false
  switch element.kind {
  case .text:
    if element.props.lineLimit == nil {
      element.props.lineLimit = 1
      mutated = true
    }
  case .image:
    if !inheritedCustomFont, element.props.font == nil || element.props.font == defaultTextFont {
      element.props.font = targetIconFont
      mutated = true
    }
  default:
    break
  }
  for index in element.children.indices {
    if _applyIOS27ToolbarLabelDefaults(
      &element.children[index],
      inheritedCustomFont: inheritedCustomFont,
      defaultTextFont: defaultTextFont,
      targetIconFont: targetIconFont
    ) {
      mutated = true
    }
  }
  if mutated {
    element.markExternallyTransformedIfEvaluated()
  }
  return mutated
}

@discardableResult
private func _applyIOS27DisabledToolbarInk(
  _ element: inout Element,
  disabledInk: Color
) -> Bool {
  var mutated = false
  if element.props.foreground != nil {
    element.props.foreground = disabledInk
    mutated = true
  }
  if !element.props.textRuns.isEmpty {
    for index in element.props.textRuns.indices where element.props.textRuns[index].foreground != nil {
      element.props.textRuns[index].foreground = disabledInk
      mutated = true
    }
  }
  for index in element.children.indices {
    if _applyIOS27DisabledToolbarInk(&element.children[index], disabledInk: disabledInk) {
      mutated = true
    }
  }
  if mutated {
    element.markExternallyTransformedIfEvaluated()
  }
  return mutated
}

private struct _IOS27NavigationBarButtonFace: View, _PrimitiveView {
  typealias Body = Never
  let configuration: ButtonStyleConfiguration

  var body: Never { fatalError("_IOS27NavigationBarButtonFace is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    let isEnabled = env.isEnabled
    let isPressed = isEnabled && configuration.isPressed
    let defaultTextFont = Font.system(
      size: _IOS27NavigationBarMetrics.textButtonFontSize,
      weight: .regular
    )
    let defaultIconOnlyFont = Font.system(
      size: _IOS27NavigationBarMetrics.iconButtonGlyphFontSize,
      weight: .medium
    )
    let defaultLabelIconFont = Font.system(
      size: _IOS27NavigationBarMetrics.labelIconFontSize,
      weight: .medium
    )

    let savedFont = EnvironmentValues.current.font
    let inheritedCustomFont = savedFont != nil
    if !inheritedCustomFont {
      EnvironmentValues.current.font = defaultTextFont
    }
    var labelElement = _render(configuration.label, path: path.appending(index: 0))
    EnvironmentValues.current.font = savedFont

    var analysis = _IOS27ToolbarLabelAnalysis()
    _analyzeIOS27ToolbarLabel(labelElement, colorScheme: env.colorScheme, into: &analysis)

    if analysis.hasCustomSurface {
      let wrapped = _RenderedElementView(element: labelElement)
        .opacity(!isEnabled ? 0.40 : (isPressed ? 0.70 : 1.0))
      return _render(wrapped, path: path.appending(index: 1))
    }

    let targetIconFont = analysis.isIconOnly ? defaultIconOnlyFont : defaultLabelIconFont
    _applyIOS27ToolbarLabelDefaults(
      &labelElement,
      inheritedCustomFont: inheritedCustomFont,
      defaultTextFont: defaultTextFont,
      targetIconFont: targetIconFont
    )

    let foreground: Color = isEnabled
      ? MobileButtonPalette.accent(role: configuration.role, tint: env.tint)
      : MobileButtonPalette.borderlessDisabledForeground
    if !isEnabled {
      _applyIOS27DisabledToolbarInk(&labelElement, disabledInk: foreground)
    }
    let surfaceFill = _IOS27NavigationBarPalette.controlFill(enabled: isEnabled, pressed: isPressed)
    let borderColor = _IOS27NavigationBarPalette.controlBorder
    let shadowColor = _IOS27NavigationBarPalette.controlShadow

    if analysis.isIconOnly {
      let face = _RenderedElementView(element: labelElement)
        .frame(
          width: _IOS27NavigationBarMetrics.controlSize,
          height: _IOS27NavigationBarMetrics.controlSize
        )
        .foregroundStyle(foreground)
        .background(surfaceFill, in: Circle())
        .overlay {
          Circle()
            .strokeBorder(borderColor, lineWidth: _IOS27NavigationBarMetrics.controlBorderWidth)
            .allowsHitTesting(false)
        }
        .shadow(
          color: shadowColor,
          radius: _IOS27NavigationBarMetrics.controlShadowRadius,
          x: 0,
          y: _IOS27NavigationBarMetrics.controlShadowY
        )
        .contentShape(Circle())
      return _render(face, path: path.appending(index: 1))
    }

    let face = _RenderedElementView(element: labelElement)
      .padding(.horizontal, _IOS27NavigationBarMetrics.textButtonHorizontalPadding)
      .frame(
        minWidth: _IOS27NavigationBarMetrics.controlSize,
        minHeight: _IOS27NavigationBarMetrics.controlSize,
        maxHeight: _IOS27NavigationBarMetrics.controlSize
      )
      .foregroundStyle(foreground)
      .background(surfaceFill, in: Capsule(style: .continuous))
      .overlay {
        Capsule(style: .continuous)
          .strokeBorder(borderColor, lineWidth: _IOS27NavigationBarMetrics.controlBorderWidth)
          .allowsHitTesting(false)
      }
      .shadow(
        color: shadowColor,
        radius: _IOS27NavigationBarMetrics.controlShadowRadius,
        x: 0,
        y: _IOS27NavigationBarMetrics.controlShadowY
      )
      .contentShape(Capsule(style: .continuous))
    return _render(face, path: path.appending(index: 1))
  }
}

private struct _IOS27NavigationBarButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    _IOS27NavigationBarButtonFace(configuration: configuration)
  }
}

private struct _IOS27NavBarSlotRowView: View {
  let items: [AnyView]
  let slotKind: String
  let appliesBarButtonStyle: Bool

  var body: some View {
    let row = HStack(spacing: _IOS27NavigationBarMetrics.itemSpacing) {
      ForEach(Array(items.enumerated()), id: \.offset) { _, item in
        item
      }
    }
    if appliesBarButtonStyle {
      SemanticControlWrapper(
        semantic: SemanticControl(kind: slotKind),
        content: row.buttonStyle(_IOS27NavigationBarButtonStyle())
      )
    } else {
      SemanticControlWrapper(
        semantic: SemanticControl(kind: slotKind),
        content: row
      )
    }
  }
}

/// Three-slot iOS 27 inline navigation bar layout that keeps the center title
/// optically centered when space allows, shifts smoothly into the available
/// safe span when leading or trailing clusters are asymmetric, and truncates
/// without overlapping side controls on narrow widths.
private struct _IOS27NavigationBarRowLayout: _FillsHintingLayoutBridge {
  let leadingIndex: Int?
  let centerIndex: Int?
  let trailingIndex: Int?
  let rowHeight: CGFloat
  let slotSpacing: CGFloat

  var translatesWithBounds: Bool { true }

  func fills(horizontal: Bool) -> Bool? {
    horizontal ? true : false
  }

  private func gapCount() -> Int {
    let hasLeading = leadingIndex != nil
    let hasCenter = centerIndex != nil
    let hasTrailing = trailingIndex != nil
    if hasCenter {
      return (hasLeading ? 1 : 0) + (hasTrailing ? 1 : 0)
    }
    return (hasLeading && hasTrailing) ? 1 : 0
  }

  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    let resolvedHeight = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? rowHeight
    if let width = proposal.width, width.isFinite {
      return CGSize(width: max(0, width), height: resolvedHeight)
    }
    let leadingW = leadingIndex.map {
      engine.sizeThatFits(children[$0], proposal: ProposedViewSize(width: nil, height: resolvedHeight)).width
    } ?? 0
    let centerW = centerIndex.map {
      engine.sizeThatFits(children[$0], proposal: ProposedViewSize(width: nil, height: resolvedHeight)).width
    } ?? 0
    let trailingW = trailingIndex.map {
      engine.sizeThatFits(children[$0], proposal: ProposedViewSize(width: nil, height: resolvedHeight)).width
    } ?? 0
    let totalW = leadingW + centerW + trailingW + CGFloat(gapCount()) * slotSpacing
    return CGSize(width: totalW, height: resolvedHeight)
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    var frames = Array(repeating: CGRect.zero, count: children.count)
    let availableW = max(0, Double(bounds.width))
    let height = bounds.height
    let gap = Double(slotSpacing)
    let hasLeading = leadingIndex != nil
    let hasCenter = centerIndex != nil
    let hasTrailing = trailingIndex != nil

    let leadingIdeal = leadingIndex.map {
      engine.sizeThatFits(children[$0], proposal: ProposedViewSize(width: nil, height: height))
    } ?? .zero
    let trailingIdeal = trailingIndex.map {
      engine.sizeThatFits(children[$0], proposal: ProposedViewSize(width: nil, height: height))
    } ?? .zero
    let centerIdeal = centerIndex.map {
      engine.sizeThatFits(children[$0], proposal: ProposedViewSize(width: nil, height: height))
    } ?? .zero

    let totalGap = Double(gapCount()) * gap
    let minCenterReserve: Double = hasCenter
      ? min(
        Double(centerIdeal.width),
        max(
          0,
          min(
            _IOS27NavigationBarMetrics.minimumCenterReserveMax,
            availableW * _IOS27NavigationBarMetrics.minimumCenterReserveFraction
          )
        )
      )
      : 0
    let sideBudget = max(0, availableW - totalGap - minCenterReserve)
    let lIdeal = Double(leadingIdeal.width)
    let tIdeal = Double(trailingIdeal.width)

    let leadingAlloc: Double
    let trailingAlloc: Double
    if lIdeal + tIdeal <= sideBudget {
      leadingAlloc = lIdeal
      trailingAlloc = tIdeal
    } else if hasLeading && hasTrailing {
      if lIdeal <= sideBudget * 0.5 {
        leadingAlloc = lIdeal
        trailingAlloc = max(0, sideBudget - leadingAlloc)
      } else if tIdeal <= sideBudget * 0.5 {
        trailingAlloc = tIdeal
        leadingAlloc = max(0, sideBudget - trailingAlloc)
      } else {
        let total = max(1, lIdeal + tIdeal)
        leadingAlloc = sideBudget * (lIdeal / total)
        trailingAlloc = max(0, sideBudget - leadingAlloc)
      }
    } else if hasLeading {
      leadingAlloc = min(lIdeal, sideBudget)
      trailingAlloc = 0
    } else {
      leadingAlloc = 0
      trailingAlloc = min(tIdeal, sideBudget)
    }

    var leadingSize = leadingIdeal
    if let lIdx = leadingIndex {
      if leadingAlloc < lIdeal - 0.5 {
        leadingSize = engine.sizeThatFits(
          children[lIdx],
          proposal: ProposedViewSize(width: CGFloat(leadingAlloc), height: height)
        )
      }
      let clampedW = min(leadingSize.width, bounds.width)
      let clampedH = min(leadingSize.height, height)
      leadingSize = CGSize(width: clampedW, height: clampedH)
      frames[lIdx] = CGRect(
        x: bounds.minX,
        y: bounds.midY - clampedH * 0.5,
        width: clampedW,
        height: clampedH
      )
    }

    var trailingSize = trailingIdeal
    if let tIdx = trailingIndex {
      if trailingAlloc < tIdeal - 0.5 {
        trailingSize = engine.sizeThatFits(
          children[tIdx],
          proposal: ProposedViewSize(width: CGFloat(trailingAlloc), height: height)
        )
      }
      let maxTrailingW = hasLeading
        ? max(0, bounds.width - leadingSize.width - slotSpacing)
        : bounds.width
      let clampedW = min(trailingSize.width, maxTrailingW)
      let clampedH = min(trailingSize.height, height)
      trailingSize = CGSize(width: clampedW, height: clampedH)
      frames[tIdx] = CGRect(
        x: bounds.maxX - clampedW,
        y: bounds.midY - clampedH * 0.5,
        width: clampedW,
        height: clampedH
      )
    }

    if let cIdx = centerIndex {
      let safeMinX = bounds.minX + (hasLeading ? leadingSize.width + slotSpacing : 0)
      let safeMaxX = bounds.maxX - (hasTrailing ? trailingSize.width + slotSpacing : 0)
      let availableCenterW = max(0, safeMaxX - safeMinX)
      let centerMeasured = engine.sizeThatFits(
        children[cIdx],
        proposal: ProposedViewSize(width: availableCenterW, height: height)
      )
      let centerW = min(centerMeasured.width, availableCenterW)
      let centerH = min(centerMeasured.height, height)
      let idealCenterX = bounds.midX - centerW * 0.5
      let centerX = max(safeMinX, min(idealCenterX, safeMaxX - centerW))
      frames[cIdx] = CGRect(
        x: centerX,
        y: bounds.midY - centerH * 0.5,
        width: centerW,
        height: centerH
      )
    }

    return frames
  }
}

private struct _IOS27NavigationBarRowPrimitive: View, _PrimitiveView {
  typealias Body = Never
  let leading: AnyView?
  let center: AnyView?
  let trailing: AnyView?
  let rowHeight: CGFloat
  let slotSpacing: CGFloat

  var body: Never { fatalError("_IOS27NavigationBarRowPrimitive is primitive") }

  private func renderSlot(_ view: AnyView, path: ViewPath) -> Element {
    let element = _render(view, path: path)
    if element.kind == .fragment {
      var props = NodeProps()
      props.spacing = _IOS27NavigationBarMetrics.itemSpacing
      return Element(
        kind: .container(.horizontal),
        props: props,
        children: flattenChildren(element)
      )
    }
    return element
  }

  func _makeElement(path: ViewPath) -> Element {
    var children: [Element] = []
    children.reserveCapacity(3)

    var leadingIndex: Int? = nil
    var centerIndex: Int? = nil
    var trailingIndex: Int? = nil

    if let leading {
      leadingIndex = children.count
      children.append(renderSlot(leading, path: path.appending(index: 0)))
    }
    if let center {
      centerIndex = children.count
      children.append(renderSlot(center, path: path.appending(index: 1)))
    }
    if let trailing {
      trailingIndex = children.count
      children.append(renderSlot(trailing, path: path.appending(index: 2)))
    }

    var result = Element(kind: .customLayout, children: children)
    result.layout = _IOS27NavigationBarRowLayout(
      leadingIndex: leadingIndex,
      centerIndex: centerIndex,
      trailingIndex: trailingIndex,
      rowHeight: rowHeight,
      slotSpacing: slotSpacing
    )
    return result
  }
}

private struct _IOS27NavigationBarView: View {
  let activeTitle: String
  let backTitle: String
  let resolvedDisplayMode: String
  let isLargeTitle: Bool
  let canGoBack: Bool
  let leadingItems: [AnyView]
  let principalItems: [AnyView]
  let trailingItems: [AnyView]
  let usesGroupedBackdrop: Bool
  let popAction: () -> Void

  @ViewBuilder
  private var leadingSlotView: some View {
    if canGoBack && !leadingItems.isEmpty {
      HStack(spacing: _IOS27NavigationBarMetrics.itemSpacing) {
        _IOS27BackButton(action: popAction)
        _IOS27NavBarSlotRowView(
          items: leadingItems,
          slotKind: "navBarLeading",
          appliesBarButtonStyle: true
        )
      }
    } else if canGoBack {
      _IOS27BackButton(action: popAction)
    } else {
      _IOS27NavBarSlotRowView(
        items: leadingItems,
        slotKind: "navBarLeading",
        appliesBarButtonStyle: true
      )
    }
  }

  var body: some View {
    let showsLargeTitleRow = isLargeTitle && !activeTitle.isEmpty
    let showsInlineTitle = principalItems.isEmpty && !showsLargeTitleRow && !activeTitle.isEmpty
    let hasLeadingSlot = canGoBack || !leadingItems.isEmpty
    let hasTrailingSlot = !trailingItems.isEmpty
    let barHeight = _IOS27NavigationBarMetrics.inlineBarHeight
      + (showsLargeTitleRow ? _IOS27NavigationBarMetrics.largeTitleRowHeight : 0)

    let centerView: AnyView? = {
      if !principalItems.isEmpty {
        return AnyView(
          _IOS27NavBarSlotRowView(
            items: principalItems,
            slotKind: "navBarPrincipal",
            appliesBarButtonStyle: false
          )
        )
      }
      if showsInlineTitle {
        return AnyView(
          Text(verbatim: activeTitle)
            .font(.system(size: _IOS27NavigationBarMetrics.inlineTitleFontSize, weight: .semibold))
            .foregroundStyle(Color.primary)
            .lineLimit(1)
            .truncationMode(.tail)
            .multilineTextAlignment(.center)
        )
      }
      return nil
    }()

    SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "navBar",
        title: activeTitle,
        subtitle: backTitle,
        styleName: resolvedDisplayMode,
        canGoBack: canGoBack
      ),
      content: VStack(alignment: .leading, spacing: 0) {
        _IOS27NavigationBarRowPrimitive(
          leading: hasLeadingSlot ? AnyView(leadingSlotView) : nil,
          center: centerView,
          trailing: hasTrailingSlot
            ? AnyView(
              _IOS27NavBarSlotRowView(
                items: trailingItems,
                slotKind: "navBarTrailing",
                appliesBarButtonStyle: true
              )
            )
            : nil,
          rowHeight: _IOS27NavigationBarMetrics.inlineBarHeight,
          slotSpacing: _IOS27NavigationBarMetrics.slotSpacing
        )
        .padding(.horizontal, _IOS27NavigationBarMetrics.horizontalInset)
        .frame(
          maxWidth: .infinity,
          minHeight: _IOS27NavigationBarMetrics.inlineBarHeight,
          maxHeight: _IOS27NavigationBarMetrics.inlineBarHeight
        )

        if showsLargeTitleRow {
          Text(verbatim: activeTitle)
            .font(.system(size: _IOS27NavigationBarMetrics.largeTitleFontSize, weight: .bold))
            .foregroundStyle(Color.primary)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, _IOS27NavigationBarMetrics.horizontalInset)
            .padding(.bottom, 8)
            .frame(
              maxWidth: .infinity,
              minHeight: _IOS27NavigationBarMetrics.largeTitleRowHeight,
              maxHeight: _IOS27NavigationBarMetrics.largeTitleRowHeight,
              alignment: .bottomLeading
            )
        }
      }
      .frame(maxWidth: .infinity, minHeight: barHeight, maxHeight: barHeight)
      .background(_IOS27NavigationBarPalette.barBackground(usesGroupedBackdrop: usesGroupedBackdrop)),
      backAction: popAction
    )
  }
}

private struct _MacOSBackButton: View {
  let action: () -> Void
  @State private var hovered = false

  var body: some View {
    let isHovered = hovered
    Button(action: action) {
      ZStack {
        Image(systemName: "chevron.left")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(Color.primary.opacity(0.85))
          .frame(width: 11, height: 11)
      }
      .frame(width: 28, height: 28)
      .background(
        isHovered
          ? Color { s in s == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.06) }
          : Color { s in s == .dark ? (1, 1, 1, 0.07) : (1, 1, 1, 0.92) },
        in: Circle()
      )
      .overlay {
        Circle()
          .strokeBorder(
            Color { s in s == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.12) },
            lineWidth: 1
          )
          .allowsHitTesting(false)
      }
      .shadow(
        color: Color { s in s == .dark ? (0, 0, 0, 0.25) : (0, 0, 0, 0.06) },
        radius: 1.5,
        x: 0,
        y: 0.5
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Back")
    .accessibilityIdentifier("SwiftUI.NavigationBackButton")
    .onHover { hovered = $0 }
  }
}

private let _inactiveDesktopWindowTitleColor = Color { scheme in
  scheme == .dark ? (1, 1, 1, 0.25) : (0, 0, 0, 0.28)
}

private struct _SplitDetailChromeLayout<Content: View>: View, _PrimitiveView {
  @State var chromeCache = _NavigationChromeCache()
  typealias Body = Never
  let desktop: Bool
  let showsToolbar: Bool
  let hasHeaderBar: Bool
  let isPushed: Bool
  let sidebarHidden: Bool
  let toolbarHeight: Double
  let windowTitle: String?
  let activeTitle: String
  let backTitle: String
  let envToolbar: _ToolbarContentBox?
  let sidebarButton: AnyView
  let popDetail: () -> Void
  let content: Content

  var body: Never { fatalError("_SplitDetailChromeLayout is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let collected = _NavigationChromeCollector()
    let savedCollector = EnvironmentValues.current._navigationChromeCollector
    if desktop {
      EnvironmentValues.current._navigationChromeCollector = collected
    }
    let renderedContent = _render(content, path: path.appending(index: 1))
    EnvironmentValues.current._navigationChromeCollector = savedCollector
    let collector = desktop ? chromeCache.resolve(collected, for: renderedContent) : collected

    let effectiveTitle: String = {
      if !activeTitle.isEmpty { return activeTitle }
      if let t = collector.title, !t.isEmpty { return t }
      return ""
    }()
    let slots = collector.toolbarSlots
    var trailingViews: [AnyView] = []
    if let searchView = collector.toolbarSearchView {
      trailingViews.append(searchView)
    }
    if !slots.secondary.isEmpty {
      trailingViews.append(contentsOf: slots.secondary)
    }
    trailingViews.append(contentsOf: slots.trailing)

    var stackChildren: [Element] = []
    if showsToolbar {
      let usesWindowTitle = effectiveTitle.isEmpty
      let displayTitle = usesWindowTitle ? (windowTitle ?? "") : effectiveTitle
      let titleColor: Color? =
        usesWindowTitle && EnvironmentValues.current.inactiveDesktopControls
        ? _inactiveDesktopWindowTitleColor
        : nil
      let toolbarBar = SemanticControlWrapper(
        semantic: SemanticControl(
          kind: "navBar",
          title: displayTitle,
          subtitle: backTitle,
          canGoBack: isPushed
        ),
        content: HStack(spacing: 10) {
          if sidebarHidden { sidebarButton }
          if isPushed {
            _MacOSBackButton { popDetail() }
          }
          if let toolbar = envToolbar { toolbar.view }
          if !slots.leading.isEmpty {
            _ToolbarSlotsRowView(items: slots.leading, slotKind: "navBarLeading")
          }
          if !displayTitle.isEmpty {
            Text(verbatim: displayTitle)
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(titleColor)
              .lineLimit(1)
          }
          Spacer(minLength: 8)
          if !trailingViews.isEmpty {
            _ToolbarSlotsRowView(items: trailingViews, slotKind: "navBarTrailing")
          }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: toolbarHeight, maxHeight: toolbarHeight)
        .background(Color.desktopToolbarBackground),
        backAction: { popDetail() }
      )
      stackChildren.append(_render(toolbarBar, path: path.appending(index: 0)))
    } else if hasHeaderBar && (!desktop || isPushed || envToolbar != nil) {
      let navBar = SemanticControlWrapper(
        semantic: SemanticControl(
          kind: "navBar",
          title: effectiveTitle,
          subtitle: backTitle,
          canGoBack: isPushed
        ),
        content: HStack(spacing: 10) {
          if sidebarHidden { sidebarButton }
          if isPushed {
            #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
            _ToolbarSlotsRowView(items: [], slotKind: "navBarLeading", backAction: popDetail)
            #else
            _MacOSBackButton {
              popDetail()
            }
            #endif
          }
          if let toolbar = envToolbar {
            toolbar.view
          }
          if !effectiveTitle.isEmpty {
            Text(verbatim: effectiveTitle)
              .font(.system(size: 15, weight: .semibold))
              .lineLimit(1)
          }
          Spacer()
          if !trailingViews.isEmpty {
            _ToolbarSlotsRowView(items: trailingViews, slotKind: "navBarTrailing")
          }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .background(Color { s in s == .dark ? (0.12, 0.12, 0.135, 1.0) : (0.975, 0.975, 0.982, 1.0) }),
        backAction: { popDetail() }
      )
      stackChildren.append(_render(navBar, path: path.appending(index: 0)))
      stackChildren.append(_render(Divider(), path: path.appending(index: 2)))
    }
    stackChildren.append(renderedContent)

    var vp = NodeProps()
    vp.spacing = 0
    vp.fillWidth = true
    vp.fillHeight = true
    return Element(kind: .container(.vertical), props: vp, children: stackChildren)
  }
}

private struct _NavigationSplitViewContent<Sidebar: View, Content: View, Detail: View>: View {
  let sidebar: Sidebar
  let content: Content
  let detail: Detail
  @Binding var sidebarWidth: CGFloat?
  @Binding var detailPrefTitle: String?
  let envTitle: String?
  let envToolbar: _ToolbarContentBox?

  @State private var detailEntries: [_NavigationEntry] = []
  @State private var detailNextID: Int = 1
  @State private var detailTitlesByID: [Int: String] = [:]
  @State private var externalBox: _ExternalSplitDetailBox? = nil
  @State private var externalTitle: String = ""
  @State private var splitDestinationRegistry = _NavigationDestinationRegistry()
  @State private var splitHost = _SplitDetailNavigationHost()
  @State private var sidebarHidden = false
  @State private var sidebarSelectionHandler = _SplitSidebarSelectionHandler()
  @State private var actionsToken = _EnvActionToken()

  var body: some View {
    let registry = splitDestinationRegistry
    let host = splitHost
    let sidebarHandler = sidebarSelectionHandler
    let externalDepth = externalBox?.depth() ?? 0
    let hasExternal = externalDepth > 0
    let totalDepth = hasExternal ? externalDepth : detailEntries.count
    let isPushed = totalDepth > 0

    let popDetail: @MainActor @Sendable () -> Void = {
      if let ext = externalBox, ext.depth() > 0 {
        ext.pop()
        externalTitle = ""
        if ext.depth() == 0 {
          externalBox = nil
        }
      } else if !detailEntries.isEmpty {
        let removed = detailEntries.removeLast()
        detailTitlesByID.removeValue(forKey: removed.id)
      }
    }

    let popDetailToRoot: @MainActor @Sendable () -> Void = {
      if let ext = externalBox, ext.depth() > 0 {
        ext.popToRoot()
      }
      externalBox = nil
      externalTitle = ""
      if !detailEntries.isEmpty {
        detailEntries.removeAll()
        detailTitlesByID.removeAll()
      }
    }

    let pushDetail: @MainActor @Sendable (String, AnyView) -> Void = { title, dest in
      let id = detailNextID
      detailNextID += 1
      detailTitlesByID[id] = ""
      detailEntries.append(_NavigationEntry(id: id, title: title, view: dest))
    }

    host.push = pushDetail
    host.pop = popDetail
    host.popToRoot = popDetailToRoot
    host.activateExternal = { box in
      externalBox = box
      externalTitle = ""
    }
    sidebarHandler.handler = {
      popDetailToRoot()
      if detailPrefTitle != nil {
        detailPrefTitle = nil
      }
    }

    let splitActions = _NavigationActions(
      token: actionsToken,
      push: pushDetail,
      pushValue: { typeID, _, raw, label in
        if let view = registry.resolve(typeID: typeID, value: raw) {
          pushDetail(label, view)
        }
      },
      pop: popDetail,
      popToRoot: popDetailToRoot
    )

    let rootTitle = (detailPrefTitle?.isEmpty == false ? detailPrefTitle : nil) ?? envTitle ?? ""
    let activeTitle: String = {
      if hasExternal {
        return externalTitle
      }
      if let top = detailEntries.last {
        return detailTitlesByID[top.id] ?? ""
      }
      return rootTitle
    }()
    let backTitle: String = {
      if totalDepth <= 1 {
        return rootTitle.isEmpty ? "Back" : rootTitle
      }
      if detailEntries.count >= 2 {
        let prev = detailEntries[detailEntries.count - 2]
        let prevTitle = detailTitlesByID[prev.id] ?? ""
        return prevTitle.isEmpty ? "Back" : prevTitle
      }
      return "Back"
    }()
    let pageKey: String = {
      if hasExternal, let ext = externalBox {
        return ext.pageKey()
      }
      return detailEntries.last.map { String($0.id) } ?? "0"
    }()
    let hasHeaderBar = isPushed || envToolbar != nil || !activeTitle.isEmpty

    let desktop = EnvironmentValues.current.drawsDesktopControls
    let usesMacOS27Split = EnvironmentValues.current.usesConfiguredMacOS27SplitView
    let windowTitle = EnvironmentValues.current.desktopWindowTitle
    let showsToolbar = desktop && windowTitle != nil
    let frameInsets = desktop ? EnvironmentValues.current.desktopFrameInsets : .zero
    let toolbarHeight = 52.0
    let topInset = frameInsets.top > 0 && !showsToolbar ? max(0, toolbarHeight - frameInsets.top) : 0
    // The default width includes decorations along the outside edge. An
    // explicit column width always describes the content itself.
    let defaultWidth = desktop ? max(0, 289 - frameInsets.leading) : 232
    let active = EnvironmentValues.current.desktopWindowActive
    let sidebarBackground = DesktopSplitViewPalette.sidebarBackground(
      forDesktop: usesMacOS27Split,
      isWindowActive: active
    )
    let detailBackground = DesktopSplitViewPalette.detailBackground(
      forDesktop: usesMacOS27Split
    )
    return HStack(spacing: 0) {
      if !sidebarHidden {
        VStack(spacing: 0) {
          if showsToolbar {
            HStack {
              Spacer()
              sidebarButton
            }
            .padding(.horizontal, 8)
            .frame(height: toolbarHeight)
          }
          if let sidebarSearch = EnvironmentValues.current._sidebarSearchBox {
            sidebarSearch.view
          }
          sidebar
            .environment(\.desktopSidebarInset, frameInsets.leading)
            .environment(\._inSplitSidebar, true)
            .environment(\._sidebarSearchBox, nil)
            .environment(\._navigationToolbarContent, nil)
            .environment(\._navigationTitleOverride, nil)
            .environment(\._splitSidebarDidSelect, sidebarHandler)
        }
        .frame(width: sidebarWidth ?? defaultWidth)
        .frame(maxHeight: .infinity)
        .background(sidebarBackground)
        .onPreferenceChange(SidebarColumnWidthPreferenceKey.self) { w in
          if let w, w > 0 { sidebarWidth = w }
        }
        Divider()
      }
      if Content.self != EmptyView.self {
        content
          .environment(\._navigationToolbarContent, nil)
          .environment(\._navigationTitleOverride, nil)
          .environment(\._splitSidebarDidSelect, sidebarHandler)
          .frame(maxHeight: .infinity)
          .background(Color { s in s == .dark ? (0.105, 0.105, 0.12, 1.0) : (0.965, 0.965, 0.973, 1.0) })
        Divider()
      }
      SemanticControlWrapper(
        semantic: SemanticControl(
          kind: "navStack",
          intValue: totalDepth,
          subtitle: pageKey,
          canGoBack: isPushed
        ),
        content: _SplitDetailChromeLayout(
          desktop: desktop,
          showsToolbar: showsToolbar,
          hasHeaderBar: hasHeaderBar,
          isPushed: isPushed,
          sidebarHidden: sidebarHidden,
          toolbarHeight: toolbarHeight,
          windowTitle: windowTitle,
          activeTitle: activeTitle,
          backTitle: backTitle,
          envToolbar: envToolbar,
          sidebarButton: AnyView(sidebarButton),
          popDetail: popDetail,
          content: {
            let activeExternalView = hasExternal ? externalBox?.topView() : nil
            let hasPushedContent = activeExternalView != nil || detailEntries.last != nil
            return _NavigationContentSwitch(
              trailingDecoration: frameInsets.trailing,
              isPushed: hasPushedContent,
              root: {
                detail
                  .frame(maxWidth: .infinity, maxHeight: .infinity)
                  .environment(\._navigationActions, splitActions)
                  .environment(\._splitDetailNavigationHost, host)
                  .environment(\._navigationDestinations, registry)
                  .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                    let normalized = (title?.isEmpty == false) ? title : nil
                    if detailPrefTitle != normalized {
                      detailPrefTitle = normalized
                    }
                  }
              },
              pushed: {
                Group {
                  if let extView = activeExternalView {
                    extView
                      .id(pageKey)
                      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                      .environment(\.dismiss, DismissAction { popDetail() })
                      .environment(\._navigationActions, splitActions)
                      .environment(\._splitDetailNavigationHost, host)
                      .environment(\._navigationDestinations, registry)
                      .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                        externalTitle = (title?.isEmpty == false) ? (title ?? "") : ""
                      }
                  } else if let top = detailEntries.last {
                    let topID = top.id
                    top.view
                      .id(topID)
                      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                      .environment(\.dismiss, DismissAction { popDetail() })
                      .environment(\._navigationActions, splitActions)
                      .environment(\._splitDetailNavigationHost, host)
                      .environment(\._navigationDestinations, registry)
                      .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                        detailTitlesByID[topID] = (title?.isEmpty == false) ? (title ?? "") : ""
                      }
                  }
                }
              }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }()
        )
        .environment(\._navigationToolbarContent, nil)
        .environment(\._navigationTitleOverride, nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(detailBackground),
        backAction: { popDetail() }
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .padding(.top, topInset)
    .environment(\.desktopFrameInsets, .zero)
  }

  private var sidebarButton: some View {
    Button { sidebarHidden.toggle() } label: {
      Image(systemName: "sidebar.left")
        .frame(width: 38, height: 38)
        .background(Color.primary.opacity(0.05), in: Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(sidebarHidden ? "Show Sidebar" : "Hide Sidebar")
  }
}

public struct NavigationSplitView<Sidebar: View, Content: View, Detail: View>: View {
  let sidebar: Sidebar
  let content: Content
  let detail: Detail
  @State private var sidebarWidth: CGFloat? = nil
  @State private var detailPrefTitle: String? = nil
  @Environment(\._navigationTitleOverride) private var envTitle
  @Environment(\._navigationToolbarContent) private var envToolbar

  public init(
    columnVisibility: Binding<NavigationSplitViewVisibility> = .constant(.all),
    @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder detail: () -> Detail
  ) where Content == EmptyView {
    self.sidebar = sidebar()
    self.content = EmptyView()
    self.detail = detail()
  }

  public init(
    columnVisibility: Binding<NavigationSplitViewVisibility> = .constant(.all),
    @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder content: () -> Content,
    @ViewBuilder detail: () -> Detail
  ) {
    self.sidebar = sidebar()
    self.content = content()
    self.detail = detail()
  }

  public var body: some View {
    _NavigationSplitViewContent(
      sidebar: sidebar,
      content: content,
      detail: detail,
      sidebarWidth: $sidebarWidth,
      detailPrefTitle: $detailPrefTitle,
      envTitle: envTitle,
      envToolbar: envToolbar
    )
  }
}

private struct _NavigationEntry: Identifiable {
  let id: Int
  let title: String
  let view: AnyView
}

struct _NavigationActions: Equatable, Sendable {
  let token: _EnvActionToken
  let push: (@MainActor @Sendable (String, AnyView) -> Void)?
  let pushValue: (@MainActor @Sendable (ObjectIdentifier, AnyHashable, Any, String) -> Void)?
  let pop: (@MainActor @Sendable () -> Void)?
  let popToRoot: (@MainActor @Sendable () -> Void)?

  init(
    token: _EnvActionToken = _EnvActionToken(),
    push: (@MainActor @Sendable (String, AnyView) -> Void)?,
    pushValue: (@MainActor @Sendable (ObjectIdentifier, AnyHashable, Any, String) -> Void)?,
    pop: (@MainActor @Sendable () -> Void)?,
    popToRoot: (@MainActor @Sendable () -> Void)?
  ) {
    self.token = token
    self.push = push
    self.pushValue = pushValue
    self.pop = pop
    self.popToRoot = popToRoot
  }

  static func == (lhs: _NavigationActions, rhs: _NavigationActions) -> Bool {
    lhs.token == rhs.token
  }
}

private enum _NavigationActionsKey: EnvironmentKey {
  static let defaultValue = _NavigationActions(push: nil, pushValue: nil, pop: nil, popToRoot: nil)
}

extension EnvironmentValues {
  var _navigationActions: _NavigationActions {
    get { self[_NavigationActionsKey.self] }
    set { self[_NavigationActionsKey.self] = newValue }
  }
}

struct _NavigationTitlePreferenceKey: PreferenceKey {
  static let defaultValue: String? = nil
  static func reduce(value: inout String?, nextValue: () -> String?) {
    if let next = nextValue() { value = next }
  }
}

public struct NavigationStack<Data, Root: View>: View {
  let root: Root
  private let pathBinding: Binding<NavigationPath>?
  private let arrayPathPush: ((Any) -> Void)?
  private let arrayPathPop: (() -> Void)?
  private let arrayPathCount: (() -> Int)?
  private let arrayPathLast: (() -> NavigationPath.Box?)?
  @State private var entries: [_NavigationEntry] = []
  @State private var nextID: Int = 1
  @State private var rootTitle: String = ""
  @State private var detailTitle: String = ""
  @State private var destinationRegistry = _NavigationDestinationRegistry()

  public init(@ViewBuilder root: () -> Root) where Data == Never {
    self.root = root()
    self.pathBinding = nil
    self.arrayPathPush = nil
    self.arrayPathPop = nil
    self.arrayPathCount = nil
    self.arrayPathLast = nil
  }

  public init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) where Data == NavigationPath {
    self.root = root()
    self.pathBinding = path
    self.arrayPathPush = nil
    self.arrayPathPop = nil
    self.arrayPathCount = nil
    self.arrayPathLast = nil
  }

  public init<Element: Hashable>(
    path: Binding<[Element]>,
    @ViewBuilder root: () -> Root
  ) where Data == [Element] {
    self.root = root()
    self.pathBinding = nil
    self.arrayPathPush = { raw in
      if let typed = raw as? Element {
        path.wrappedValue.append(typed)
      }
    }
    self.arrayPathPop = {
      if !path.wrappedValue.isEmpty {
        path.wrappedValue.removeLast()
      }
    }
    self.arrayPathCount = { path.wrappedValue.count }
    self.arrayPathLast = { path.wrappedValue.last.map { NavigationPath.Box($0) } }
  }

  @_disfavoredOverload
  public init(path: Binding<Data>, @ViewBuilder root: () -> Root) {
    self.root = root()
    self.pathBinding = nil
    self.arrayPathPush = nil
    self.arrayPathPop = nil
    self.arrayPathCount = nil
    self.arrayPathLast = nil
  }

  public var body: some View {
    let registry = destinationRegistry
    let splitHost = EnvironmentValues.current._splitDetailNavigationHost
    let parentRegistry = EnvironmentValues.current._navigationDestinations
    let hasExternalPath = pathBinding != nil || arrayPathPush != nil

    let resolveExternalBox: (NavigationPath.Box) -> AnyView? = { box in
      // A pushed page replaces the root before its modifiers render. Refresh
      // the root builders first so they capture this update's routes, without
      // mounting the hidden root or firing its lifecycle callbacks.
      (root as? any _RootNavigationDestinations)?.registerDestinations(in: registry)
      let resolved: AnyView?
      if let deferred = box.raw as? _DeferredCodableNavigationPayload {
        resolved = registry.resolveDeferred(typeName: deferred.typeName, payload: deferred.payload)
      } else if let payload = box.raw as? _RawBoxPayload {
        resolved = registry.resolve(typeID: payload.typeID, value: payload.raw)
          ?? parentRegistry?.resolve(typeID: payload.typeID, value: payload.raw)
      } else {
        resolved = registry.resolve(typeID: box.typeID, value: box.raw)
          ?? parentRegistry?.resolve(typeID: box.typeID, value: box.raw)
      }
      if resolved == nil {
        registry.markNeedsResolution()
      }
      return resolved
    }

    let makeExternalSplitBox: () -> _ExternalSplitDetailBox = {
      let pb = pathBinding
      let aCount = arrayPathCount
      let aLast = arrayPathLast
      let aPop = arrayPathPop
      return _ExternalSplitDetailBox(
        depth: {
          if let pb { return pb.wrappedValue.count }
          if let aCount { return aCount() }
          return 0
        },
        topView: {
          let box: NavigationPath.Box? = {
            if let pb { return pb.wrappedValue.boxes.last }
            if let aLast { return aLast() }
            return nil
          }()
          return box.flatMap(resolveExternalBox)
        },
        pageKey: {
          let d: Int = {
            if let pb { return pb.wrappedValue.count }
            if let aCount { return aCount() }
            return 0
          }()
          let box: NavigationPath.Box? = {
            if let pb { return pb.wrappedValue.boxes.last }
            if let aLast { return aLast() }
            return nil
          }()
          if let box { return "path-\(d)-\(box.label)" }
          return "0"
        },
        pop: {
          if let pb, !pb.wrappedValue.isEmpty {
            pb.wrappedValue.removeLast()
          } else if let aPop, (aCount?() ?? 0) > 0 {
            aPop()
          }
        },
        popToRoot: {
          if let pb {
            pb.wrappedValue.removeLast(pb.wrappedValue.count)
          } else if let aPop, let c = aCount?(), c > 0 {
            for _ in 0..<c { aPop() }
          }
        }
      )
    }

    let actions = _NavigationActions(
      push: { title, dest in
        if let splitHost {
          splitHost.push?(title, dest)
          return
        }
        let id = nextID
        nextID += 1
        detailTitle = ""
        entries.append(_NavigationEntry(id: id, title: title, view: dest))
      },
      pushValue: { typeID, hashable, raw, label in
        if let pathBinding {
          pathBinding.wrappedValue.boxes.append(NavigationPath.Box(hashable))
          // Preserve concrete payload for typed destination resolution.
          let idx = pathBinding.wrappedValue.boxes.count - 1
          pathBinding.wrappedValue.boxes[idx] = NavigationPath.Box(
            _RawBoxPayload(typeID: typeID, hashable: hashable, raw: raw, label: label)
          )
          if let splitHost {
            splitHost.activateExternal?(makeExternalSplitBox())
          }
        } else if let arrayPathPush {
          arrayPathPush(raw)
          if let splitHost {
            splitHost.activateExternal?(makeExternalSplitBox())
          }
        } else if let view = registry.resolve(typeID: typeID, value: raw)
          ?? parentRegistry?.resolve(typeID: typeID, value: raw)
        {
          if let splitHost {
            splitHost.push?(label, view)
          } else {
            let id = nextID
            nextID += 1
            detailTitle = ""
            entries.append(_NavigationEntry(id: id, title: label, view: view))
          }
        }
      },
      pop: {
        if let splitHost, !hasExternalPath {
          splitHost.pop?()
          return
        }
        if let pathBinding, !pathBinding.wrappedValue.isEmpty {
          pathBinding.wrappedValue.removeLast()
          detailTitle = ""
        } else if let arrayPathPop, (arrayPathCount?() ?? 0) > 0 {
          arrayPathPop()
          detailTitle = ""
        } else if !entries.isEmpty {
          entries.removeLast()
          detailTitle = ""
        }
      },
      popToRoot: {
        if let splitHost, !hasExternalPath {
          splitHost.popToRoot?()
          return
        }
        if let pathBinding {
          pathBinding.wrappedValue.removeLast(pathBinding.wrappedValue.count)
        } else if let arrayPathPop, let count = arrayPathCount?(), count > 0 {
          for _ in 0..<count { arrayPathPop() }
        }
        entries.removeAll()
        detailTitle = ""
      }
    )

    let externalDepth: Int = {
      if let pathBinding { return pathBinding.wrappedValue.count }
      if let arrayPathCount { return arrayPathCount() }
      return 0
    }()

    if let splitHost {
      if hasExternalPath && externalDepth > 0 {
        let extBox = makeExternalSplitBox()
        LifecycleRegistry.shared.enqueue {
          splitHost.activateExternal?(extBox)
        }
      }
      if EnvironmentValues.current.drawsDesktopControls {
        return AnyView(
          root
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\._navigationActions, actions)
            .environment(\._navigationDestinations, registry)
        )
      }
      return AnyView(
        VStack(spacing: 0) {
          if !rootTitle.isEmpty {
            HStack(spacing: 10) {
              Text(verbatim: rootTitle)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
              Spacer()
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
            .background(Color { s in s == .dark ? (0.12, 0.12, 0.135, 1.0) : (0.975, 0.975, 0.982, 1.0) })
            Divider()
          }
          root
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
              let next = title ?? ""
              if rootTitle != next {
                rootTitle = next
              }
            }
        }
        .transformPreference(_NavigationTitlePreferenceKey.self) { value in
          value = nil
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\._navigationActions, actions)
        .environment(\._navigationDestinations, registry)
      )
    }

    let totalDepth = externalDepth > 0 ? externalDepth : entries.count
    let topExternalBox: NavigationPath.Box? = {
      if let pathBinding { return pathBinding.wrappedValue.boxes.last }
      if let arrayPathLast { return arrayPathLast() }
      return nil
    }()
    let topExternalView: AnyView? = topExternalBox.flatMap(resolveExternalBox)

    let activeTitle: String = {
      if totalDepth == 0 {
        return rootTitle
      }
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      return detailTitle.isEmpty ? (entries.last?.title ?? topExternalBox?.label ?? "") : detailTitle
      #else
      return detailTitle
      #endif
    }()
    let backTitle = totalDepth <= 1
      ? (rootTitle.isEmpty ? "Back" : rootTitle)
      : (entries.count >= 2 ? entries[entries.count - 2].title : "Back")

    let pageKey: String = {
      if let box = topExternalBox {
        return "path-\(totalDepth)-\(box.label)"
      }
      return entries.last.map { String($0.id) } ?? "0"
    }()

    let hasPushedContent = topExternalView != nil || entries.last != nil
    let pageContent = _NavigationContentSwitch(
      isPushed: hasPushedContent,
      root: {
        root
          .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
            rootTitle = (title?.isEmpty == false) ? (title ?? "") : ""
          }
      },
      pushed: {
        Group {
          if let topExternalView {
            topExternalView
              .id(pageKey)
              .environment(\.dismiss, DismissAction { actions.pop?() })
              .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                detailTitle = (title?.isEmpty == false) ? (title ?? "") : ""
              }
          } else if let top = entries.last {
            top.view
              .id(top.id)
              .environment(\.dismiss, DismissAction { actions.pop?() })
              .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                detailTitle = (title?.isEmpty == false) ? (title ?? "") : ""
              }
          }
        }
      }
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .environment(\._navigationActions, actions)
    .environment(\._navigationDestinations, registry)

    return AnyView(
      _NavigationChromeLayoutView(
        totalDepth: totalDepth,
        fallbackTitle: activeTitle,
        backTitle: backTitle,
        pageKey: pageKey,
        popAction: { actions.pop?() },
        pageContent: pageContent
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    )
  }
}

// Pressing a toolbar button can redraw just the toolbar. When the graph
// retains the page, its title, search and toolbar modifiers do not run again.
private final class _NavigationChromeCache {
  var pageID = 0
  var revision = 0
  var chrome: _NavigationChromeCollector?
  var listChrome: _MobileListChromeCollector?

  func resolve(_ collected: _NavigationChromeCollector, for page: Element) -> _NavigationChromeCollector {
    if page.evaluationID != 0, page.evaluationID == pageID,
      page.evaluationRevision == revision, let chrome {
      return chrome
    }
    pageID = page.evaluationID
    revision = page.evaluationRevision
    chrome = collected
    return collected
  }

  func resolve(
    _ collected: _NavigationChromeCollector,
    listChrome collectedListChrome: _MobileListChromeCollector,
    for page: Element
  ) -> (_NavigationChromeCollector, _MobileListChromeCollector) {
    if page.evaluationID != 0, page.evaluationID == pageID,
      page.evaluationRevision == revision, let chrome, let listChrome {
      return (chrome, listChrome)
    }
    pageID = page.evaluationID
    revision = page.evaluationRevision
    chrome = collected
    listChrome = collectedListChrome
    return (collected, collectedListChrome)
  }
}

// Only the page's primary vertical scroll view owns the large title. A carousel,
// a nested stack or a list further down a form must not drive the top bar.
enum MobileNavigationBar {
  static let inlineHeight: CGFloat = 56
  static let titleHeight: CGFloat = 48

  static func displayMode(
    _ mode: NavigationBarItem.TitleDisplayMode, depth: Int, title: String,
    hasPrincipal: Bool, pinnedSearch: Bool, compactHeight: Bool
  ) -> String {
    guard !title.isEmpty, !hasPrincipal, !compactHeight else { return "inline" }
    switch mode {
    case .inline: return "inline"
    case .large: return "large"
    case .automatic: return depth == 0 && !pinnedSearch ? "large" : "inline"
    }
  }

  private static func isSearchDrawer(_ element: Element) -> Bool {
    if let control = element.props.semanticControl {
      return control.kind == "searchField" && control.styleName == "navigationBarDrawer.always"
    }
    return element.children.count == 1 && isSearchDrawer(element.children[0])
  }

  // Inline pages have the same scroll edges but do not reserve large-title space.
  static func attachScroll(_ title: String?, to page: inout Element, pinnedDrawer: Bool = false) -> Bool {
    guard page.props.semanticControl == nil, !page.children.isEmpty else { return false }
    switch page.kind {
    case .scroll:
      guard page.props.scrollAxes == .vertical else { return false }
      page.props.semanticControl = SemanticControl(
        kind: "scroll", doubleValue: inlineHeight, intValue: title == nil ? 0 : Int(titleHeight),
        title: title ?? "", styleName: title == nil ? "navigationContent" : "navigationTitle")
    case .container(.vertical) where pinnedDrawer && page.children.count == 2:
      guard isSearchDrawer(page.children[0]), attachScroll(title, to: &page.children[1]) else { return false }
    case .frame, .padding, .layer, .fragment, .container(.vertical):
      guard page.children.count == 1,
        attachScroll(title, to: &page.children[0], pinnedDrawer: pinnedDrawer)
      else { return false }
    default: return false
    }
    page.markExternallyTransformedIfEvaluated()
    return true
  }
}

private struct _NavigationChromeLayoutView<PageContent: View>: View, _PrimitiveView {
  @State var chromeCache = _NavigationChromeCache()
  typealias Body = Never
  let totalDepth: Int
  let fallbackTitle: String
  let backTitle: String
  let pageKey: String
  let popAction: () -> Void
  let pageContent: PageContent

  var body: Never { fatalError("_NavigationChromeLayoutView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let collected = _NavigationChromeCollector()
    let collectedListChrome = _MobileListChromeCollector()
    let savedCollector = EnvironmentValues.current._navigationChromeCollector
    let savedListChrome = EnvironmentValues.current._mobileListChromeCollector
    EnvironmentValues.current._navigationChromeCollector = collected
    EnvironmentValues.current._mobileListChromeCollector = collectedListChrome
    let renderedPage = _render(pageContent, path: path.appending(index: 1))
    EnvironmentValues.current._navigationChromeCollector = savedCollector
    EnvironmentValues.current._mobileListChromeCollector = savedListChrome
    let (collector, listChrome) = chromeCache.resolve(
      collected,
      listChrome: collectedListChrome,
      for: renderedPage
    )

    let env = EnvironmentValues.current
    if let tabCollector = env._tabBarVisibilityCollector {
      if let tabVis = collector.barVisibilities[.tabBar] {
        tabCollector.record(tabVis, for: .tabBar)
      } else if let autoVis = collector.barVisibilities[.automatic] {
        tabCollector.record(autoVis, for: .automatic)
      }
    }
    let desktop = env.drawsDesktopControls
    let activeTitle = (collector.title?.isEmpty == false ? collector.title : nil) ?? fallbackTitle
    let explicitMode = collector.titleDisplayMode ?? .automatic
    let slots = collector.toolbarSlots
    let navBarVisibility = collector.resolvedVisibility(for: .navigationBar)
    let bottomBarVisibility = collector.resolvedVisibility(for: .bottomBar)
    let hasNavBar = navBarVisibility != .hidden
      && (!activeTitle.isEmpty || totalDepth > 0 || slots.hasTopBarItems || collector.toolbarSearchView != nil)
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    // The mobile hosts pin the drawer below the title while the title scrolls away.
    let scrollsAboveDrawer = collector.keepsSearchDrawerVisible
    #else
    let scrollsAboveDrawer = false
    #endif
    #if os(Android) || os(iOS) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    let requestedMode = MobileNavigationBar.displayMode(
      explicitMode, depth: totalDepth, title: activeTitle,
      hasPrincipal: !slots.principal.isEmpty, pinnedSearch: collector.keepsSearchDrawerVisible && !scrollsAboveDrawer,
      compactHeight: env.verticalSizeClass == .compact)
    #else
    let requestedMode: String
    if env.usesConfiguredIOS27Appearance {
      requestedMode = MobileNavigationBar.displayMode(
        explicitMode, depth: totalDepth, title: activeTitle,
        hasPrincipal: !slots.principal.isEmpty, pinnedSearch: collector.keepsSearchDrawerVisible && !scrollsAboveDrawer,
        compactHeight: env.verticalSizeClass == .compact)
    } else {
      requestedMode = explicitMode == .large ? "large" : "inline"
    }
    #endif
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    var contentEl = renderedPage
    let scrollsTitle = requestedMode == "large"
      && MobileNavigationBar.attachScroll(activeTitle, to: &contentEl, pinnedDrawer: scrollsAboveDrawer)
    #if CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP
    if requestedMode == "inline" && hasNavBar {
      _ = MobileNavigationBar.attachScroll(nil, to: &contentEl, pinnedDrawer: scrollsAboveDrawer)
    }
    #endif
    let resolvedDisplayMode = scrollsTitle ? "collapsible" : requestedMode
    #else
    let contentEl = renderedPage
    let resolvedDisplayMode = requestedMode
    #endif
    let isLargeTitle = resolvedDisplayMode == "large"

    var trailingViews: [AnyView] = []
    if let searchView = collector.toolbarSearchView {
      trailingViews.append(searchView)
    }
    if !slots.secondary.isEmpty {
      if desktop {
        trailingViews.append(contentsOf: slots.secondary)
      } else {
        trailingViews.append(AnyView(_SecondaryOverflowMenuButton(items: slots.secondary)))
      }
    }
    trailingViews.append(contentsOf: slots.trailing)

    var stackChildren: [Element] = []

    if hasNavBar {
      let navBarView: AnyView
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      let barHeight = MobileNavigationBar.inlineHeight + (isLargeTitle ? MobileNavigationBar.titleHeight : 0)
      navBarView = AnyView(
        SemanticControlWrapper(
          semantic: SemanticControl(
            kind: "navBar",
            intValue: scrollsTitle ? Int(MobileNavigationBar.titleHeight) : 0,
            title: activeTitle,
            subtitle: backTitle,
            styleName: resolvedDisplayMode,
            canGoBack: totalDepth > 0
          ),
          content: VStack(alignment: .leading, spacing: 0) {
            ZStack {
              HStack(spacing: 8) {
                if totalDepth > 0 || !slots.leading.isEmpty {
                  _ToolbarSlotsRowView(
                    items: slots.leading, slotKind: "navBarLeading",
                    backAction: totalDepth > 0 ? popAction : nil)
                }
                Spacer(minLength: 8)
                if !trailingViews.isEmpty {
                  _ToolbarSlotsRowView(items: trailingViews, slotKind: "navBarTrailing")
                }
              }
              if !slots.principal.isEmpty {
                _ToolbarSlotsRowView(items: slots.principal, slotKind: "navBarPrincipal")
              } else if !isLargeTitle && !activeTitle.isEmpty {
                Text(verbatim: activeTitle)
                  .font(.headline)
                  .lineLimit(1)
              }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: MobileNavigationBar.inlineHeight, maxHeight: MobileNavigationBar.inlineHeight)

            if isLargeTitle && !activeTitle.isEmpty {
              Text(verbatim: activeTitle)
                .font(.system(size: 34, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, minHeight: MobileNavigationBar.titleHeight, maxHeight: MobileNavigationBar.titleHeight, alignment: .bottomLeading)
            }
          }
          .frame(maxWidth: .infinity, minHeight: barHeight, maxHeight: barHeight)
          .background(Color { s in s == .dark ? (0.11, 0.11, 0.12, 1) : (0.97, 0.97, 0.98, 1) }),
          backAction: popAction
        )
      )
      #else
      if env.usesIOS27ComposedNavigationBar {
        navBarView = AnyView(
          _IOS27NavigationBarView(
            activeTitle: activeTitle,
            backTitle: backTitle,
            resolvedDisplayMode: resolvedDisplayMode,
            isLargeTitle: isLargeTitle,
            canGoBack: totalDepth > 0,
            leadingItems: slots.leading,
            principalItems: slots.principal,
            trailingItems: trailingViews,
            usesGroupedBackdrop: listChrome.hasInsetGroupedBackdrop,
            popAction: popAction
          )
        )
      } else {
        let barHeight: CGFloat = isLargeTitle ? (desktop ? 82 : 96) : (desktop ? 44 : 56)
        let topRowHeight: CGFloat = isLargeTitle ? 44 : barHeight
        let largeRowHeight: CGFloat = desktop ? 38 : 52
        let largeFontSize: CGFloat = desktop ? 22 : 34
        navBarView = AnyView(
          VStack(spacing: 0) {
            SemanticControlWrapper(
              semantic: SemanticControl(
                kind: "navBar",
                title: activeTitle,
                subtitle: backTitle,
                styleName: resolvedDisplayMode,
                canGoBack: totalDepth > 0
              ),
              content: VStack(alignment: .leading, spacing: 0) {
                ZStack {
                  HStack(spacing: 10) {
                    if totalDepth > 0 {
                      _MacOSBackButton {
                        popAction()
                      }
                    }
                    if !slots.leading.isEmpty {
                      _ToolbarSlotsRowView(items: slots.leading, slotKind: "navBarLeading")
                    }
                    if desktop && !isLargeTitle && slots.principal.isEmpty && !activeTitle.isEmpty {
                      Text(verbatim: activeTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if !trailingViews.isEmpty {
                      _ToolbarSlotsRowView(items: trailingViews, slotKind: "navBarTrailing")
                    }
                  }
                  if !slots.principal.isEmpty {
                    _ToolbarSlotsRowView(items: slots.principal, slotKind: "navBarPrincipal")
                  } else if !desktop && !isLargeTitle && !activeTitle.isEmpty {
                    Text(verbatim: activeTitle)
                      .font(.system(size: 17, weight: .semibold))
                      .lineLimit(1)
                  }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: topRowHeight, maxHeight: topRowHeight)

                if isLargeTitle && !activeTitle.isEmpty {
                  Text(verbatim: activeTitle)
                    .font(.system(size: largeFontSize, weight: .bold))
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .padding(.bottom, desktop ? 6 : 8)
                    .frame(
                      maxWidth: .infinity,
                      minHeight: largeRowHeight,
                      maxHeight: largeRowHeight,
                      alignment: .bottomLeading
                    )
                }
              }
              .frame(maxWidth: .infinity, minHeight: barHeight, maxHeight: barHeight)
              .background(Color { s in s == .dark ? (0.12, 0.12, 0.135, 1.0) : (0.975, 0.975, 0.982, 1.0) }),
              backAction: popAction
            )
            Divider()
          }
        )
      }
      #endif
      stackChildren.append(_render(navBarView, path: path.appending(index: 0)))
    }

    let pageContentEl: Element
    if env.usesConfiguredIOS27Appearance, !env.usesNativeDefaultButton,
      listChrome.hasInsetGroupedBackdrop,
      MobileListAppearance.isPrimaryInsetGroupedPage(contentEl)
    {
      pageContentEl = MobileListAppearance.applyingPageBackdrop(to: contentEl)
    } else {
      pageContentEl = contentEl
    }
    stackChildren.append(pageContentEl)

    if slots.hasBottomBarItems && bottomBarVisibility != .hidden {
      stackChildren.append(
        _render(
          _ToolbarBottomBarView(bottomItems: slots.bottom, statusItems: slots.status),
          path: path.appending(index: 2)
        )
      )
    }

    if slots.hasKeyboardItems && (env.drawsDesktopControls || env.hasFocusedEditor) {
      stackChildren.append(
        _render(
          _ToolbarKeyboardAccessoryView(items: slots.keyboard),
          path: path.appending(index: 3)
        )
      )
    }

    var vp = NodeProps()
    vp.spacing = 0
    vp.fillWidth = true
    vp.fillHeight = true
    var pageEl = Element(kind: .container(.vertical), props: vp, children: stackChildren)
    #if CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP
    // ArkUI retains both pages through a transition. Reusing the page element
    // would mutate the covered destination into a copy of the incoming one.
    pageEl.explicitID = pageKey
    #endif

    var outerProps = NodeProps()
    outerProps.fillWidth = true
    outerProps.fillHeight = true
    var descriptor = SemanticControl(
      kind: "navStack",
      intValue: totalDepth,
      subtitle: pageKey,
      canGoBack: totalDepth > 0
    )
    descriptor.usesComposedContent = desktop
    outerProps.semanticControl = descriptor
    outerProps.colorSchemeOverride = env.colorScheme
    var rootEl = Element(kind: .frame, props: outerProps, children: [pageEl])
    rootEl.semanticBackAction = popAction
    return rootEl
  }
}

private extension Element {
  // Only an unbounded row can reach the outside of the split. Avoid probing
  // custom layouts or hosted views during evaluation.
  var spansDetailWidth: Bool {
    guard !hasDetailWidthLimit else { return false }
    if props.fillWidth { return true }
    switch kind {
    case .frame, .padding, .layer: return children.first?.spansDetailWidth == true
    case .fragment:
      // Conditional content is still a transparent fragment before normalization.
      return children.count == 1 && children[0].spansDetailWidth
    case .container(let axis):
      return children.contains { (axis == .horizontal && $0.kind == .spacer) || $0.spansDetailWidth }
    default: return false
    }
  }

  var hasDetailWidthLimit: Bool {
    props.fixedWidth || props.frameWidth != nil || props.maxWidth?.isFinite == true || props.hasAspectConstraint
  }

  // A solid resize border occupies part of the outer margin. Count it once
  // in each full-width branch and keep the scroll viewport inside the client.
  mutating func includeTrailingDecoration(_ width: Double) -> Bool {
    guard width > 0, !hasDetailWidthLimit, !children.isEmpty else { return false }
    switch kind {
    case .padding where props.padding.trailing != 0:
      guard props.padding.trailing > 0, spansDetailWidth else { return false }
      props.padding.trailing = max(0, props.padding.trailing - width)
    case .frame, .padding, .layer, .scroll, .fragment:
      guard kind != .fragment || children.count == 1 else { return false }
      guard kind != .scroll || props.scrollAxes == .vertical else { return false }
      guard children[0].includeTrailingDecoration(width) else { return false }
    case .container(.vertical):
      var changed = false
      for index in children.indices where children[index].includeTrailingDecoration(width) {
        changed = true
      }
      guard changed else { return false }
    default: return false
    }
    markExternallyTransformedIfEvaluated()
    return true
  }
}

private struct _NavigationContentSwitch<Root: View, Pushed: View>: View, _PrimitiveView {
  typealias Body = Never
  var trailingDecoration: Double = 0
  let isPushed: Bool
  let root: () -> Root
  let pushed: () -> Pushed

  var body: Never { fatalError("_NavigationContentSwitch is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let rootPath = path.appending(index: 0)
    var element: Element
    if isPushed {
      StateRegistry.shared.retainSubtree(under: rootPath)
      LifecycleRegistry.shared.retainSubtree(under: rootPath)
      element = _render(pushed(), path: path.appending(index: 1))
    } else {
      element = _render(root(), path: rootPath)
    }
    _ = element.includeTrailingDecoration(trailingDecoration)
    return element
  }
}

struct _RawBoxPayload: Hashable {
  let typeID: ObjectIdentifier
  let hashable: AnyHashable
  let raw: Any
  let label: String

  static func == (lhs: _RawBoxPayload, rhs: _RawBoxPayload) -> Bool {
    lhs.typeID == rhs.typeID && lhs.hashable == rhs.hashable
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(typeID)
    hasher.combine(hashable)
  }
}

public struct NavigationLink<Label: View, Destination: View>: View {
  let label: Label
  private let destinationBuilder: (() -> AnyView)?
  let fallbackTitle: String
  private let valuePush: (@MainActor (_NavigationActions) -> Void)?
  @Environment(\._navigationActions) private var navActions

  public init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
    let dest = destination()
    self.destinationBuilder = { AnyView(dest) }
    self.label = label()
    self.fallbackTitle = ""
    self.valuePush = nil
  }
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder destination: () -> Destination)
  where Label == Text {
    let dest = destination()
    self.destinationBuilder = { AnyView(dest) }
    self.label = Text(titleKey)
    self.fallbackTitle = titleKey.resolved()
    self.valuePush = nil
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder destination: () -> Destination)
  where Label == Text {
    let str = String(title)
    let dest = destination()
    self.destinationBuilder = { AnyView(dest) }
    self.label = Text(verbatim: str)
    self.fallbackTitle = str
    self.valuePush = nil
  }

  public init<P: Hashable>(
    value: P?,
    @ViewBuilder label: () -> Label
  ) where Destination == Never {
    self.destinationBuilder = nil
    self.label = label()
    self.fallbackTitle = value.map { String(describing: $0) } ?? ""
    if let value {
      self.valuePush = { actions in
        actions.pushValue?(ObjectIdentifier(P.self), AnyHashable(value), value, String(describing: value))
      }
    } else {
      self.valuePush = nil
    }
  }

  public init<P: Hashable>(
    _ titleKey: LocalizedStringKey,
    value: P?
  ) where Label == Text, Destination == Never {
    self.destinationBuilder = nil
    self.label = Text(titleKey)
    self.fallbackTitle = titleKey.resolved()
    if let value {
      let title = titleKey.resolved()
      self.valuePush = { actions in
        actions.pushValue?(ObjectIdentifier(P.self), AnyHashable(value), value, title)
      }
    } else {
      self.valuePush = nil
    }
  }

  @_disfavoredOverload
  public init<S: StringProtocol, P: Hashable>(
    _ title: S,
    value: P?
  ) where Label == Text, Destination == Never {
    let str = String(title)
    self.destinationBuilder = nil
    self.label = Text(verbatim: str)
    self.fallbackTitle = str
    if let value {
      self.valuePush = { actions in
        actions.pushValue?(ObjectIdentifier(P.self), AnyHashable(value), value, str)
      }
    } else {
      self.valuePush = nil
    }
  }

  public var body: some View {
    let isDisabled = valuePush == nil && destinationBuilder == nil
    if EnvironmentValues.current.inGroupedForm {
      Button {
        if let valuePush {
          valuePush(navActions)
        } else if let destinationBuilder {
          navActions.push?(fallbackTitle, destinationBuilder())
        }
      } label: {
        HStack(spacing: 8) {
          label
          Spacer(minLength: 8)
          Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(isDisabled)
    } else if EnvironmentValues.current.inIOS27InsetGroupedList {
      Button {
        if let valuePush {
          valuePush(navActions)
        } else if let destinationBuilder {
          navActions.push?(fallbackTitle, destinationBuilder())
        }
      } label: {
        IOS27InsetGroupedNavigationLinkRow(label: label)
      }
      .buttonStyle(.plain)
      .disabled(isDisabled)
    } else if EnvironmentValues.current.inheritedButtonStyle != nil {
      Button {
        if let valuePush {
          valuePush(navActions)
        } else if let destinationBuilder {
          navActions.push?(fallbackTitle, destinationBuilder())
        }
      } label: {
        label
      }
      .disabled(isDisabled)
    } else {
      Button {
        if let valuePush {
          valuePush(navActions)
        } else if let destinationBuilder {
          navActions.push?(fallbackTitle, destinationBuilder())
        }
      } label: {
        label
      }
      .buttonStyle(.bordered)
      .disabled(isDisabled)
    }
  }
}

extension View {
  public func navigationSplitViewStyle(_ style: NavigationSplitViewStyle) -> some View { self }

  public func navigationSplitViewColumnWidth(_ width: CGFloat) -> some View {
    preference(key: SidebarColumnWidthPreferenceKey.self, value: width)
  }

  public func navigationSplitViewColumnWidth(
    min: CGFloat? = nil,
    ideal: CGFloat,
    max: CGFloat? = nil
  ) -> some View {
    preference(key: SidebarColumnWidthPreferenceKey.self, value: ideal)
  }

  public func navigationTitle(_ titleKey: LocalizedStringKey) -> some View {
    let resolved = titleKey.resolved()
    return _NavigationTitleModifier(content: self, title: resolved)
  }

  @_disfavoredOverload
  public func navigationTitle<S: StringProtocol>(_ title: S) -> some View {
    let resolved = String(title)
    return _NavigationTitleModifier(content: self, title: resolved)
  }

  public func navigationTitle(_ title: Text) -> some View {
    _NavigationTitleModifier(content: self, title: title.content)
  }

  public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View { self }

  @_disfavoredOverload
  public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View { self }
}

private struct _NavigationTitleModifier<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let title: String

  var body: Never { fatalError("_NavigationTitleModifier is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    if let collector = EnvironmentValues.current._navigationChromeCollector {
      collector.title = title
    }
    return _render(
      content
        .preference(key: _NavigationTitlePreferenceKey.self, value: title)
        .environment(\._navigationTitleOverride, title),
      path: path
    )
  }
}
