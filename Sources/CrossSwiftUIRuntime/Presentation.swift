/// Hoist presentations above scroll clipping while preserving the anchor's layout.


public enum PresentationStyle: Equatable, Sendable {
  /// In-window modal presentation (`.sheet`, `.alert`, `.confirmationDialog`).
  case modal
  /// Anchored `.popover` with arrow chrome.
  case popover
  /// Anchored dropdown (`Menu` / `Picker`) without arrow chrome.
  case menuPopover
  /// Point-anchored `.contextMenu` without arrow chrome.
  case contextMenu

  public var isPopup: Bool {
    switch self {
    case .modal: return false
    case .popover, .menuPopover, .contextMenu: return true
    }
  }
}

public enum PopupPresentationRole: Equatable, Sendable {
  case backdrop
  case chrome
  case content
}

public struct PopupPresentationMetadata {
  public var presentationID: ObjectIdentifier?
  public var style: PresentationStyle
  public var parentPresentationIndex: Int?
  public var anchorRect: Rect
  public var anchorPoint: CGPoint?
  public var preferredEdge: Edge
  public var drawsPopoverChrome: Bool
  public var colorScheme: ColorScheme
  public var dismissOnAction: Bool
  public var allowsBackgroundInteraction: Bool
  public var contentSize: Size
  public var dismiss: (() -> Void)?

  public init(
    presentationID: ObjectIdentifier? = nil,
    style: PresentationStyle,
    parentPresentationIndex: Int? = nil,
    anchorRect: Rect,
    anchorPoint: CGPoint? = nil,
    preferredEdge: Edge = .top,
    drawsPopoverChrome: Bool = false,
    colorScheme: ColorScheme = .light,
    dismissOnAction: Bool = false,
    allowsBackgroundInteraction: Bool = false,
    contentSize: Size,
    dismiss: (() -> Void)? = nil
  ) {
    self.presentationID = presentationID
    self.style = style
    self.parentPresentationIndex = parentPresentationIndex
    self.anchorRect = anchorRect
    self.anchorPoint = anchorPoint
    self.preferredEdge = preferredEdge
    self.drawsPopoverChrome = drawsPopoverChrome
    self.colorScheme = colorScheme
    self.dismissOnAction = dismissOnAction
    self.allowsBackgroundInteraction = allowsBackgroundInteraction
    self.contentSize = contentSize
    self.dismiss = dismiss
  }
}

public enum PopoverAttachmentAnchor {
  case rect(RectAnchor)
  case point(UnitPoint)
}
public enum RectAnchor { case bounds }
public struct PresentationBackgroundInteraction {
  let enabled: Bool
  public static let enabled = Self(enabled: true)
  public static let disabled = Self(enabled: false)
  public static let automatic = Self.disabled
}

public struct PresentationDetent: Hashable, Sendable {
  package enum Kind: Hashable, Sendable {
    case medium
    case large
    case fraction(Double)
    case height(Double)
  }
  package let kind: Kind
  private init(kind: Kind) { self.kind = kind }

  public static let medium = PresentationDetent(kind: .medium)
  public static let large = PresentationDetent(kind: .large)
  public static func fraction(_ fraction: CGFloat) -> PresentationDetent {
    PresentationDetent(kind: .fraction(Double(fraction)))
  }
  public static func height(_ height: CGFloat) -> PresentationDetent {
    PresentationDetent(kind: .height(Double(height)))
  }

  /// Resolves this detent's sheet height in logical points against `containerHeight`.
  package func resolvedHeight(in containerHeight: Double) -> Double {
    let base = max(0, containerHeight)
    let maxH = base * 0.92
    switch kind {
    case .medium:
      return min(maxH, max(120.0, base * 0.5))
    case .large:
      return maxH
    case .fraction(let f):
      let clamped = min(1.0, max(0.05, f.isFinite ? f : 0.5))
      return min(maxH, max(80.0, base * clamped))
    case .height(let h):
      let safe = h.isFinite ? h : 300.0
      return min(maxH, max(80.0, safe))
    }
  }

  package var wireSpec: String {
    switch kind {
    case .medium: return "medium"
    case .large: return "large"
    case .fraction(let f): return "fraction:\(f)"
    case .height(let h): return "height:\(h)"
    }
  }

  package static func sortDetents(
    _ detents: Set<PresentationDetent>,
    referenceHeight: Double
  ) -> [PresentationDetent] {
    detents.sorted { lhs, rhs in
      let lh = lhs.resolvedHeight(in: referenceHeight)
      let rh = rhs.resolvedHeight(in: referenceHeight)
      if lh != rh { return lh < rh }
      return lhs.wireSpec < rhs.wireSpec
    }
  }
}

public struct PresentationAdaptation: Equatable, Hashable, Sendable {
  private let rawValue: Int
  private init(rawValue: Int) { self.rawValue = rawValue }
  public static let automatic = PresentationAdaptation(rawValue: 0)
  public static let none = PresentationAdaptation(rawValue: 1)
  public static let popover = PresentationAdaptation(rawValue: 2)
  public static let sheet = PresentationAdaptation(rawValue: 3)
  public static let fullScreenCover = PresentationAdaptation(rawValue: 4)

  package var wireName: String {
    switch rawValue {
    case 1: return "none"
    case 2: return "popover"
    case 3: return "sheet"
    case 4: return "fullScreenCover"
    default: return "automatic"
    }
  }
}

package struct PresentationConfig {
  package var detents: Set<PresentationDetent>? = nil
  package var selectedDetent: PresentationDetent? = nil
  package var setSelectedDetent: ((PresentationDetent) -> Void)? = nil
  // Transient displacement from the selected detent. Only a snap changes the binding.
  package var dragOffset: Double = 0
  var setDragOffset: ((Double) -> Void)?
  package var dragIndicator: Visibility? = nil
  package var compactAdaptationHorizontal: PresentationAdaptation? = nil
  package var compactAdaptationVertical: PresentationAdaptation? = nil

  package init(
    detents: Set<PresentationDetent>? = nil,
    selectedDetent: PresentationDetent? = nil,
    setSelectedDetent: ((PresentationDetent) -> Void)? = nil,
    dragIndicator: Visibility? = nil,
    compactAdaptationHorizontal: PresentationAdaptation? = nil,
    compactAdaptationVertical: PresentationAdaptation? = nil
  ) {
    self.detents = detents
    self.selectedDetent = selectedDetent
    self.setSelectedDetent = setSelectedDetent
    self.dragIndicator = dragIndicator
    self.compactAdaptationHorizontal = compactAdaptationHorizontal
    self.compactAdaptationVertical = compactAdaptationVertical
  }

  package mutating func merge(_ other: PresentationConfig) {
    if detents == nil, let d = other.detents {
      detents = d
      dragOffset = other.dragOffset
      setDragOffset = other.setDragOffset
    }
    if selectedDetent == nil, let s = other.selectedDetent { selectedDetent = s }
    if setSelectedDetent == nil, let fn = other.setSelectedDetent { setSelectedDetent = fn }
    if dragIndicator == nil, let di = other.dragIndicator { dragIndicator = di }
    if compactAdaptationHorizontal == nil, let h = other.compactAdaptationHorizontal {
      compactAdaptationHorizontal = h
    }
    if compactAdaptationVertical == nil, let v = other.compactAdaptationVertical {
      compactAdaptationVertical = v
    }
  }
}

@MainActor
func extractPresentationConfig(from root: Element) -> PresentationConfig {
  var result = PresentationConfig()
  func walk(_ el: Element, isRoot: Bool) {
    if !isRoot && el.kind == .presentation { return }
    if let cfg = el.presentationConfig {
      result.merge(cfg)
    }
    for child in el.children {
      walk(child, isRoot: false)
    }
  }
  walk(root, isRoot: true)
  return result
}

func resolveCompactAdaptation(
  config: PresentationConfig,
  in env: EnvironmentValues
) -> PresentationAdaptation? {
  guard !env.drawsDesktopControls else { return nil }
  let compactH = env.horizontalSizeClass == .compact
  let compactV = env.verticalSizeClass == .compact
  guard compactH || compactV else { return nil }
  if compactH && compactV {
    // Compact height wins when a phone rotates into landscape.
    if let v = config.compactAdaptationVertical, v != .automatic { return v }
    if let h = config.compactAdaptationHorizontal, h != .automatic { return h }
    return .automatic
  }
  if compactH {
    return config.compactAdaptationHorizontal ?? .automatic
  }
  return config.compactAdaptationVertical ?? .automatic
}

@MainActor
func buildConfiguredSheetElement(
  innerPanel: Element,
  path: ViewPath,
  scheme: ColorScheme,
  isFullScreen: Bool,
  mobileChrome: Bool = usesMobilePresentationChrome,
  onDismiss: @escaping () -> Void
) -> (element: Element, config: PresentationConfig, adaptedToPopover: Bool) {
  let probeEnv = EnvironmentValues.current
  let config = extractPresentationConfig(from: innerPanel)
  let compactAdaptation = resolveCompactAdaptation(config: config, in: probeEnv)
  if !isFullScreen && compactAdaptation == .popover {
    return (innerPanel, config, true)
  }
  let effectiveFullScreen = isFullScreen || compactAdaptation == .fullScreenCover
    || (compactAdaptation == .automatic && probeEnv.verticalSizeClass == .compact)

  let sortedDetents: [PresentationDetent] =
    config.detents.map { PresentationDetent.sortDetents($0, referenceHeight: probeEnv.viewportHeight) } ?? []
  let activeDetent: PresentationDetent? = {
    if let selected = config.selectedDetent,
      config.detents?.contains(selected) == true
    {
      return selected
    }
    return sortedDetents.first
  }()
  let selectedIndex: Int = activeDetent.flatMap { sortedDetents.firstIndex(of: $0) }
    ?? (sortedDetents.isEmpty ? -1 : 0)

  let showsDragIndicator: Bool = {
    if effectiveFullScreen { return false }
    switch config.dragIndicator {
    case .visible: return true
    case .hidden: return false
    case .automatic, .none:
      return sortedDetents.count > 1
    }
  }()

  let setDetent = config.setSelectedDetent
  let nextDetentAfter: (Int) -> Void = { targetIdx in
    guard targetIdx >= 0, targetIdx < sortedDetents.count else { return }
    setDetent?(sortedDetents[targetIdx])
  }

  var stackChildren: [Element] = []
  if showsDragIndicator {
    let grabberView = HStack {
      Spacer()
      Capsule()
        .fill(scheme == .dark ? Color.white.opacity(0.32) : Color.black.opacity(0.24))
        .frame(width: 56, height: 5)
      Spacer()
    }
    .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20)
    .contentShape(Rectangle())
    .accessibilityIdentifier("SwiftUI.SheetDragIndicator")
    .onTapGesture {
      guard sortedDetents.count > 1 else { return }
      let next = (max(0, selectedIndex) + 1) % sortedDetents.count
      nextDetentAfter(next)
    }
    .gesture(
      DragGesture(minimumDistance: 16)
        .onEnded { value in
          if value.translation.height < -24 {
            if selectedIndex >= 0 && selectedIndex + 1 < sortedDetents.count {
              nextDetentAfter(selectedIndex + 1)
            }
          } else if value.translation.height > 24 {
            if selectedIndex > 0 {
              nextDetentAfter(selectedIndex - 1)
            } else if value.translation.height > 80 {
              onDismiss()
            }
          }
        }
    )
    stackChildren.append(_render(grabberView, path: path.appending(index: 0)))
  }

  var bodyFrameProps = NodeProps()
  bodyFrameProps.fillWidth = true
  bodyFrameProps.fillHeight = effectiveFullScreen || activeDetent != nil
  bodyFrameProps.alignment = .top
  stackChildren.append(Element(kind: .frame, props: bodyFrameProps, children: [innerPanel]))

  var sheetProps = NodeProps()
  sheetProps.spacing = 0
  sheetProps.horizontalAlignment = .center
  sheetProps.background = scheme == .dark ? Color(hex: 0x1e1f24) : Color(hex: 0xf6f6f8)
  if mobileChrome && !effectiveFullScreen {
    sheetProps.background = innerPanel.props.presentationBackground ?? (scheme == .dark
      ? Color(hex: 0x242427).opacity(0.70) : Color(hex: 0xf2f2f7).opacity(0.60))
  }
  sheetProps.cornerRadius = effectiveFullScreen ? 0 : 12
  if !effectiveFullScreen {
    sheetProps.borderColor = scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
    sheetProps.borderWidth = 1
  }
  sheetProps.colorSchemeOverride = scheme
  sheetProps.semanticControl = SemanticControl(
    kind: "sheet",
    boolValue: showsDragIndicator,
    doubleValue: activeDetent?.resolvedHeight(in: probeEnv.viewportHeight) ?? 0,
    intValue: selectedIndex,
    items: sortedDetents.map(\.wireSpec),
    styleName: effectiveFullScreen ? "fullScreenCover" : "sheet"
  )

  var sheetEl = Element(kind: .container(.vertical), props: sheetProps, children: stackChildren)
  var resolvedConfig = config
  resolvedConfig.selectedDetent = activeDetent
  sheetEl.presentationConfig = resolvedConfig
  if !effectiveFullScreen, sortedDetents.count > 1, let preview = config.setDragOffset {
    sheetEl.semanticDoubleAction = { value, ended in
      preview(ended || !value.isFinite ? 0 : value)
    }
  }
  sheetEl.semanticIntAction = { idx in
    config.setDragOffset?(0)
    nextDetentAfter(idx)
  }
  sheetEl.dismissPresentation = onDismiss
  return (sheetEl, resolvedConfig, false)
}

private struct PresentationDetentsView<Content: View>: View {
  let content: Content
  let detents: Set<PresentationDetent>
  var selection: Binding<PresentationDetent>? = nil
  @State private var selectedDetent: PresentationDetent? = nil
  @State private var dragOffset: Double = 0

  var body: some View {
    TransformView(content: content) { el in
      var cfg = el.presentationConfig ?? PresentationConfig()
      cfg.detents = detents
      cfg.selectedDetent = selection?.wrappedValue ?? selectedDetent
      cfg.setSelectedDetent = { next in
        guard detents.contains(next) else { return }
        if let selection {
          if selection.wrappedValue != next { selection.wrappedValue = next }
        } else if selectedDetent != next {
          selectedDetent = next
        }
      }
      cfg.dragOffset = dragOffset
      cfg.setDragOffset = { if dragOffset != $0 { dragOffset = $0 } }
      el.presentationConfig = cfg
    }
  }
}

extension View {
  public func presentationDetents(_ detents: Set<PresentationDetent>) -> some View {
    PresentationDetentsView(content: self, detents: detents)
  }

  public func presentationDetents(
    _ detents: Set<PresentationDetent>,
    selection: Binding<PresentationDetent>
  ) -> some View {
    PresentationDetentsView(content: self, detents: detents, selection: selection)
  }

  public func presentationDragIndicator(_ visibility: Visibility) -> some View {
    TransformView(content: self) { el in
      var cfg = el.presentationConfig ?? PresentationConfig()
      cfg.dragIndicator = visibility
      el.presentationConfig = cfg
    }
  }

  public func presentationCompactAdaptation(_ adaptation: PresentationAdaptation) -> some View {
    TransformView(content: self) { el in
      var cfg = el.presentationConfig ?? PresentationConfig()
      cfg.compactAdaptationHorizontal = adaptation
      cfg.compactAdaptationVertical = adaptation
      el.presentationConfig = cfg
    }
  }

  public func presentationCompactAdaptation(
    horizontal: PresentationAdaptation,
    vertical: PresentationAdaptation
  ) -> some View {
    TransformView(content: self) { el in
      var cfg = el.presentationConfig ?? PresentationConfig()
      cfg.compactAdaptationHorizontal = horizontal
      cfg.compactAdaptationVertical = vertical
      el.presentationConfig = cfg
    }
  }

  public func presentationBackgroundInteraction(_ interaction: PresentationBackgroundInteraction)
    -> some View
  {
    TransformView(content: self) { $0.props.presentationBackgroundEnabled = interaction.enabled }
  }

  public func presentationBackground<S: ShapeStyle>(_ style: S) -> some View {
    TransformView(content: self) {
      $0.props.presentationBackground = style._resolvePrimaryColor(in: EnvironmentValues.current)
    }
  }
}
extension View {
  public func popover<Panel: View>(
    isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
    @ViewBuilder content: () -> Panel
  ) -> some View {
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    let preferredEdge = Edge.bottom
    #else
    let preferredEdge = Edge.top
    #endif
    return popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor,
      arrowEdge: preferredEdge, content: content)
  }

  public func popover<Panel: View>(
    isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
    arrowEdge: Edge, @ViewBuilder content: () -> Panel
  ) -> some View {
    let alignment: UnitPoint?
    if case .point(let unit) = attachmentAnchor {
      alignment = unit
    } else {
      alignment = nil
    }
    return PopoverView(
      content: self, panel: content(), isPresented: isPresented, edge: arrowEdge,
      alignment: alignment, drawsPopoverChrome: true)
  }

  /// Internal anchored dropdown presentation for Menu and Picker without popover arrow chrome.
  package func _menuPopover<Panel: View>(
    isPresented: Binding<Bool>, arrowEdge: Edge = .top, @ViewBuilder content: () -> Panel
  ) -> some View {
    PopoverView(
      content: self, panel: content(), isPresented: isPresented, edge: arrowEdge,
      alignment: nil, drawsPopoverChrome: false)
  }
}
private struct PopoverView<Content: View, Panel: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content, panel: Panel
  let isPresented: Binding<Bool>
  let edge: Edge
  let alignment: UnitPoint?
  let drawsPopoverChrome: Bool
  @Environment(\.colorScheme) private var colorScheme
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    var children = [_render(content, path: path.appending(index: 0))]
    var adaptedStyle: PresentationAdaptation? = nil
    let dismissClosure: () -> Void = { isPresented.wrappedValue = false }
    if isPresented.wrappedValue {
      let savedScroll = EnvironmentValues.current.scrollViewportContext
      let savedStack = EnvironmentValues.current.lazyStackKey
      let savedLazy = EnvironmentValues.current.lazyContainerContext
      let savedLabelsHidden = EnvironmentValues.current.labelsHidden
      let savedGroupedForm = EnvironmentValues.current.inGroupedForm
      EnvironmentValues.current.scrollViewportContext = nil
      EnvironmentValues.current.lazyStackKey = nil
      EnvironmentValues.current.lazyContainerContext = nil
      EnvironmentValues.current.labelsHidden = false
      EnvironmentValues.current.inGroupedForm = false
      defer {
        EnvironmentValues.current.scrollViewportContext = savedScroll
        EnvironmentValues.current.lazyStackKey = savedStack
        EnvironmentValues.current.lazyContainerContext = savedLazy
        EnvironmentValues.current.labelsHidden = savedLabelsHidden
        EnvironmentValues.current.inGroupedForm = savedGroupedForm
      }
      let rawPanel = _render(
        panel.environment(\.dismiss, DismissAction(dismissClosure)),
        path: path.appending(index: 1)
      )
      if drawsPopoverChrome {
        let config = extractPresentationConfig(from: rawPanel)
        if let compact = resolveCompactAdaptation(config: config, in: EnvironmentValues.current) {
          switch compact {
          case .sheet, .fullScreenCover:
            adaptedStyle = compact
          case .none, .popover:
            adaptedStyle = nil
          default:
            #if os(Android) || os(iOS) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
              adaptedStyle = .sheet
            #else
              adaptedStyle = nil
            #endif
          }
        }
      }
      if let adapted = adaptedStyle {
        let built = buildConfiguredSheetElement(
          innerPanel: rawPanel,
          path: path.appending(index: 1),
          scheme: colorScheme,
          isFullScreen: adapted == .fullScreenCover,
          onDismiss: dismissClosure
        )
        children.append(built.element)
      } else {
        children.append(rawPanel)
      }
    }
    var element = Element(kind: .presentation, children: children)
    if adaptedStyle != nil {
      element.presentationStyle = .modal
      element.presentationCentered = true
      element.presentationPopoverChrome = false
      element.dismissOnAction = false
    } else {
      element.presentationStyle = drawsPopoverChrome ? .popover : .menuPopover
      element.presentationPopoverChrome = drawsPopoverChrome
      element.dismissOnAction = !drawsPopoverChrome
    }
    element.presentationID = ObjectIdentifier(path)
    element.presentationEdge = edge
    element.presentationAlignment = alignment
    element.presentationColorScheme = colorScheme
    element.dismissPresentation = dismissClosure
    return element
  }
}

/// Builds a single closed macOS NSPopover bubble path with an integrated smooth arrow beak.
func makeMacOSPopoverPath(
  bodyRect b: CGRect,
  edge: Edge,
  arrowCenter: Double,
  cornerRadius: Double,
  arrowHeight ah: Double,
  arrowWidth aw: Double
) -> Path {
  let r = min(cornerRadius, min(b.width, b.height) * 0.5)
  let k = r * 0.5522847498
  let halfW = aw * 0.5
  let tipShoulder = aw * 0.14
  let baseCurve = aw * 0.22

  var p = Path()
  p.move(to: CGPoint(x: b.minX + r, y: b.minY))

  // Top edge (left -> right)
  if edge == .top {
    let ax = b.minX + arrowCenter
    p.addLine(to: CGPoint(x: ax - halfW, y: b.minY))
    p.addCurve(
      to: CGPoint(x: ax, y: b.minY - ah),
      control1: CGPoint(x: ax - halfW + baseCurve, y: b.minY),
      control2: CGPoint(x: ax - tipShoulder, y: b.minY - ah)
    )
    p.addCurve(
      to: CGPoint(x: ax + halfW, y: b.minY),
      control1: CGPoint(x: ax + tipShoulder, y: b.minY - ah),
      control2: CGPoint(x: ax + halfW - baseCurve, y: b.minY)
    )
  }
  p.addLine(to: CGPoint(x: b.maxX - r, y: b.minY))
  // Top-right corner
  p.addCurve(
    to: CGPoint(x: b.maxX, y: b.minY + r),
    control1: CGPoint(x: b.maxX - r + k, y: b.minY),
    control2: CGPoint(x: b.maxX, y: b.minY + r - k)
  )

  // Right edge (top -> bottom)
  if edge == .trailing {
    let ay = b.minY + arrowCenter
    p.addLine(to: CGPoint(x: b.maxX, y: ay - halfW))
    p.addCurve(
      to: CGPoint(x: b.maxX + ah, y: ay),
      control1: CGPoint(x: b.maxX, y: ay - halfW + baseCurve),
      control2: CGPoint(x: b.maxX + ah, y: ay - tipShoulder)
    )
    p.addCurve(
      to: CGPoint(x: b.maxX, y: ay + halfW),
      control1: CGPoint(x: b.maxX + ah, y: ay + tipShoulder),
      control2: CGPoint(x: b.maxX, y: ay + halfW - baseCurve)
    )
  }
  p.addLine(to: CGPoint(x: b.maxX, y: b.maxY - r))
  // Bottom-right corner
  p.addCurve(
    to: CGPoint(x: b.maxX - r, y: b.maxY),
    control1: CGPoint(x: b.maxX, y: b.maxY - r + k),
    control2: CGPoint(x: b.maxX - r + k, y: b.maxY)
  )

  // Bottom edge (right -> left)
  if edge == .bottom {
    let ax = b.minX + arrowCenter
    p.addLine(to: CGPoint(x: ax + halfW, y: b.maxY))
    p.addCurve(
      to: CGPoint(x: ax, y: b.maxY + ah),
      control1: CGPoint(x: ax + halfW - baseCurve, y: b.maxY),
      control2: CGPoint(x: ax + tipShoulder, y: b.maxY + ah)
    )
    p.addCurve(
      to: CGPoint(x: ax - halfW, y: b.maxY),
      control1: CGPoint(x: ax - tipShoulder, y: b.maxY + ah),
      control2: CGPoint(x: ax - halfW + baseCurve, y: b.maxY)
    )
  }
  p.addLine(to: CGPoint(x: b.minX + r, y: b.maxY))
  // Bottom-left corner
  p.addCurve(
    to: CGPoint(x: b.minX, y: b.maxY - r),
    control1: CGPoint(x: b.minX + r - k, y: b.maxY),
    control2: CGPoint(x: b.minX, y: b.maxY - r + k)
  )

  // Left edge (bottom -> top)
  if edge == .leading {
    let ay = b.minY + arrowCenter
    p.addLine(to: CGPoint(x: b.minX, y: ay + halfW))
    p.addCurve(
      to: CGPoint(x: b.minX - ah, y: ay),
      control1: CGPoint(x: b.minX, y: ay + halfW - baseCurve),
      control2: CGPoint(x: b.minX - ah, y: ay + tipShoulder)
    )
    p.addCurve(
      to: CGPoint(x: b.minX, y: ay - halfW),
      control1: CGPoint(x: b.minX - ah, y: ay - tipShoulder),
      control2: CGPoint(x: b.minX, y: ay - halfW + baseCurve)
    )
  }
  p.addLine(to: CGPoint(x: b.minX, y: b.minY + r))
  // Top-left corner
  p.addCurve(
    to: CGPoint(x: b.minX + r, y: b.minY),
    control1: CGPoint(x: b.minX, y: b.minY + r - k),
    control2: CGPoint(x: b.minX + r - k, y: b.minY)
  )
  p.closeSubpath()
  return p
}

/// A backend that can draw above the window supplies its visible screen in client coordinates.
package protocol PopupViewport {
  var popupBounds: Rect? { get }
}

private var usesMobilePresentationChrome: Bool {
  #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
  true
  #else
  false
  #endif
}

func resolvePresentations(
  _ root: Element, in size: Size, safeAreaInsets: EdgeInsets = .zero, popupBounds: Rect? = nil,
  mobileChrome: Bool = usesMobilePresentationChrome
) -> Element {
  // Layout already subtracts the safe area from panel sizes. Preserve its origin
  // when hoisting panels into window coordinates, even for an asymmetric cutout.
  let windowBounds = Rect(
    x: safeAreaInsets.leading, y: safeAreaInsets.top,
    width: max(0, size.width - safeAreaInsets.leading - safeAreaInsets.trailing),
    height: max(0, size.height - safeAreaInsets.top - safeAreaInsets.bottom)
  )
  var panels: [Element] = []
  var popupMetas: [PopupPresentationMetadata] = []
  var blocksBackground = false

  func translate(_ node: inout Element, dx: Double, dy: Double) {
    node.frame.origin.x += dx
    node.frame.origin.y += dy
    node.customLayoutFrames = node.customLayoutFrames.map { $0.offsetBy(dx: dx, dy: dy) }
    for i in node.children.indices { translate(&node.children[i], dx: dx, dy: dy) }
  }

  func collect(_ node: Element, parentPopupIndex: Int?, parentOriginOffset: CGPoint) -> Element {
    if !node.hasPresentation { return node }
    var node = node
    if node.kind != .presentation || node.children.count <= 1 {
      node.children = node.children.map {
        collect($0, parentPopupIndex: parentPopupIndex, parentOriginOffset: parentOriginOffset)
      }
      node.updateOverflow()
      return node
    }

    node.children[0] = collect(
      node.children[0],
      parentPopupIndex: parentPopupIndex,
      parentOriginOffset: parentOriginOffset
    )

    var panel = node.children.removeLast()
    let resolvedPresentationBg = panel.props.presentationBackground?.resolved(
      in: node.presentationColorScheme)
    let clearPresentationBackground = (resolvedPresentationBg?.opacity ?? 1) <= 0
    let style: PresentationStyle =
      node.presentationCentered
      ? .modal
      : (clearPresentationBackground && node.presentationStyle == .popover
        ? .menuPopover : node.presentationStyle)
    let isPopup = style.isPopup
    let isPopover = style == .popover && node.presentationPopoverChrome && node.presentationPoint == nil
    blocksBackground = blocksBackground || !panel.props.presentationBackgroundEnabled

    let natural = LayoutEngine().measuredSize(of: panel)
    // The layout pass has already used the backend's text metrics.
    let isActionPanel = mobileChrome && panel.props.semanticControl?.kind == "confirmationDialog"
    if isActionPanel, let dialog = panel.props.semanticControl {
      // Mobile hosts draw the actions as a vertical list and scroll long lists.
      let rows = Double(dialog.alertActions.count)
      let header: Double = (dialog.title.isEmpty ? 0 : 30) + (dialog.subtitle.isEmpty ? 0 : 44)
      panel.frame.size = Size(
        width: min(260, max(1, windowBounds.width - 24)),
        height: min(32 + header + rows * 50, max(1, windowBounds.height - 24)))
    }
    let width = panel.frame.width > 0 ? panel.frame.width : natural.width
    let height = panel.frame.height > 0 ? panel.frame.height : natural.height
    let anchor = node.frame
    let anchorMidX = anchor.minX + anchor.width * 0.5
    let anchorMidY = anchor.minY + anchor.height * 0.5
    let cornerRadius = mobileChrome ? min(28.0, height * 0.5) : 12.0
    let arrowHeight = 10.0
    let arrowWidth = 22.0
    let anchorGap = 2.0
    let bounds = isPopup ? popupBounds ?? windowBounds : windowBounds
    let isSheet = node.presentationCentered && panel.props.semanticControl?.kind == "sheet"
    let margin = isSheet ? 0.0 : (isPopover ? 8.0 : 4.0)
    let left = bounds.minX + margin, right = bounds.maxX - margin
    let top = bounds.minY + margin, bottom = bounds.maxY - margin

    var resolvedEdge = node.presentationEdge ?? .top
    var x = anchor.minX
    var y = anchor.maxY + 4

    if isPopover {
      let gap = arrowHeight + anchorGap
      switch resolvedEdge {
      case .top:
        x = anchorMidX - width * 0.5
        y = anchor.maxY + gap
        if y + height > bottom && anchor.minY - gap - height >= top {
          resolvedEdge = .bottom
          y = anchor.minY - gap - height
        }
      case .bottom:
        x = anchorMidX - width * 0.5
        y = anchor.minY - gap - height
        if y < top && anchor.maxY + gap + height <= bottom {
          resolvedEdge = .top
          y = anchor.maxY + gap
        }
      case .leading:
        x = anchor.maxX + gap
        y = anchorMidY - height * 0.5
        if x + width > right && anchor.minX - gap - width >= left {
          resolvedEdge = .trailing
          x = anchor.minX - gap - width
        }
      case .trailing:
        x = anchor.minX - gap - width
        y = anchorMidY - height * 0.5
        if x < left && anchor.maxX + gap + width <= right {
          resolvedEdge = .leading
          x = anchor.maxX + gap
        }
      }
      x = max(left, min(x, right - width))
      y = max(top, min(y, bottom - height))
    } else {
      if let point = node.presentationPoint {
        let px = anchor.minX + point.x
        let py = anchor.minY + point.y
        x = (px + width > right && px - width >= left) ? (px - width) : px
        y = (py + height > bottom && py - height >= top) ? (py - height) : py
      } else if node.presentationCentered {
        if isActionPanel {
          x = anchorMidX - width / 2
          let above = anchor.minY - height - 8
          let below = anchor.maxY + 8
          if above >= top {
            y = above
          } else if below + height <= bottom {
            y = below
          } else {
            // A dialog attached to a page has no single button to point at.
            y = anchorMidY - height - 8
          }
        } else if isSheet, panel.props.semanticControl?.styleName == "fullScreenCover" {
          x = bounds.minX
          y = bounds.minY
        } else if isSheet,
          panel.presentationConfig?.selectedDetent != nil,
          !EnvironmentValues.current.drawsDesktopControls,
          bounds.width <= 560
        {
          x = bounds.minX + (bounds.width - width) / 2
          y = bounds.maxY - height - (mobileChrome && height < bounds.height - 8 ? 8 : 0)
        } else {
          x = bounds.minX + (bounds.width - width) / 2
          y = bounds.minY + (bounds.height - height) / 2
        }
      } else {
        let align = node.presentationAlignment
        switch resolvedEdge {
        case .top, .bottom:
          if let align {
            if align.x >= 0.75 {
              x = anchor.maxX - width
            } else if align.x >= 0.25 {
              x = anchorMidX - width * 0.5
            } else {
              x = anchor.minX
            }
          }
          y = resolvedEdge == .bottom ? (anchor.minY - height - 4) : (anchor.maxY + 4)
          if resolvedEdge == .top && y + height > bottom
            && anchor.minY - height - 4 >= top
          {
            y = anchor.minY - height - 4
          } else if resolvedEdge == .bottom && y < top
            && anchor.maxY + 4 + height <= bottom
          {
            y = anchor.maxY + 4
          }
        case .leading:
          x = anchor.maxX + 4
          if let align {
            if align.y >= 0.75 {
              y = anchor.maxY - height
            } else if align.y >= 0.25 {
              y = anchorMidY - height * 0.5
            } else {
              y = anchor.minY
            }
          } else {
            y = anchor.minY
          }
          if x + width > right && anchor.minX - width - 4 >= left {
            x = anchor.minX - width - 4
          }
        case .trailing:
          x = anchor.minX - width - 4
          if let align {
            if align.y >= 0.75 {
              y = anchor.maxY - height
            } else if align.y >= 0.25 {
              y = anchorMidY - height * 0.5
            } else {
              y = anchor.minY
            }
          } else {
            y = anchor.minY
          }
          if x < left && anchor.maxX + 4 + width <= right {
            x = anchor.maxX + 4
          }
        }
      }
      x = max(left, min(x, right - width))
      y = max(top, min(y, bottom - height))
    }

    translate(&panel, dx: x - panel.frame.minX, dy: y - panel.frame.minY)

    var myPopupIndex: Int? = nil
    if isPopup {
      let idx = popupMetas.count
      myPopupIndex = idx
      let anchorForPopup = Rect(
        x: anchor.minX - Double(parentOriginOffset.x),
        y: anchor.minY - Double(parentOriginOffset.y),
        width: anchor.width,
        height: anchor.height
      )
      popupMetas.append(
        PopupPresentationMetadata(
          presentationID: node.presentationID,
          style: style,
          parentPresentationIndex: parentPopupIndex,
          anchorRect: anchorForPopup,
          anchorPoint: node.presentationPoint,
          preferredEdge: node.presentationEdge ?? .top,
          drawsPopoverChrome: isPopover,
          colorScheme: node.presentationColorScheme,
          dismissOnAction: node.dismissOnAction,
          allowsBackgroundInteraction: panel.props.presentationBackgroundEnabled,
          contentSize: Size(width: width, height: height),
          dismiss: node.dismissPresentation
        )
      )
    }

    let insertPos = panels.count
    // Extract any presentations nested inside this panel before wrapping actions,
    // so outer popups sit beneath nested popups and do not hijack inner actions.
    panel = collect(
      panel,
      parentPopupIndex: myPopupIndex ?? parentPopupIndex,
      parentOriginOffset: myPopupIndex != nil ? CGPoint(x: x, y: y) : parentOriginOffset
    )

    if node.dismissOnAction {
      func dismissAfterAction(_ panel: inout Element) {
        if panel.kind == .presentation { return }
        if let action = panel.action {
          let dismiss = node.dismissPresentation
          panel.action = {
            action()
            dismiss?()
          }
        }
        for i in panel.children.indices { dismissAfterAction(&panel.children[i]) }
      }
      dismissAfterAction(&panel)
    }

    var props = NodeProps()
    if node.presentationCentered && !isActionPanel {
      props.background = .black.opacity(mobileChrome ? 0.18 : 0.25)
    }
    let passThroughBackdrop =
      (parentPopupIndex != nil && style == .menuPopover)
      || (!node.presentationCentered && panel.props.presentationBackgroundEnabled)
    if !passThroughBackdrop {
      props.fillWidth = true
      props.fillHeight = true
    }
    props.keyboardShortcut = .cancelAction
    var backdrop = Element(
      kind: .shape, props: props,
      frame: passThroughBackdrop ? .zero : Rect(origin: .zero, size: size),
      action: node.dismissPresentation)
    if let myPopupIndex {
      backdrop.popupPresentationIndex = myPopupIndex
      backdrop.popupPresentationRole = .backdrop
      panel.popupPresentationIndex = myPopupIndex
      panel.popupPresentationRole = .content
    }
    node.updateOverflow()

    var myOverlays: [Element]
    if isPopover {
      let isDark = node.presentationColorScheme == .dark
      let surfaceFill = isDark
        ? Color(red: 0.165, green: 0.168, blue: 0.185, opacity: 0.98)
        : Color(red: 0.992, green: 0.992, blue: 0.996, opacity: 0.98)
      let borderStroke = isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)

      var shadowProps = NodeProps()
      shadowProps.cornerRadius = cornerRadius
      shadowProps.background = surfaceFill
      shadowProps.hitTesting = false
      shadowProps.shadows = [
        Shadow(color: .black.opacity(isDark ? 0.45 : 0.18), radius: 18, x: 0, y: 8),
        Shadow(color: .black.opacity(isDark ? 0.25 : 0.08), radius: 4, x: 0, y: 1),
      ]
      var shadowElement = Element(
        kind: .shape,
        props: shadowProps,
        frame: Rect(x: x, y: y, width: width, height: height)
      )

      let chromeFrame: Rect
      let bodyRectInChrome: CGRect
      let arrowCenter: Double
      switch resolvedEdge {
      case .top:
        chromeFrame = Rect(x: x, y: y - arrowHeight, width: width, height: height + arrowHeight)
        bodyRectInChrome = CGRect(x: 0, y: arrowHeight, width: width, height: height)
        let minC = cornerRadius + arrowWidth * 0.5 + 2
        arrowCenter = max(minC, min(anchorMidX - x, max(minC, width - minC)))
      case .bottom:
        chromeFrame = Rect(x: x, y: y, width: width, height: height + arrowHeight)
        bodyRectInChrome = CGRect(x: 0, y: 0, width: width, height: height)
        let minC = cornerRadius + arrowWidth * 0.5 + 2
        arrowCenter = max(minC, min(anchorMidX - x, max(minC, width - minC)))
      case .leading:
        chromeFrame = Rect(x: x - arrowHeight, y: y, width: width + arrowHeight, height: height)
        bodyRectInChrome = CGRect(x: arrowHeight, y: 0, width: width, height: height)
        let minC = cornerRadius + arrowWidth * 0.5 + 2
        arrowCenter = max(minC, min(anchorMidY - y, max(minC, height - minC)))
      case .trailing:
        chromeFrame = Rect(x: x, y: y, width: width + arrowHeight, height: height)
        bodyRectInChrome = CGRect(x: 0, y: 0, width: width, height: height)
        let minC = cornerRadius + arrowWidth * 0.5 + 2
        arrowCenter = max(minC, min(anchorMidY - y, max(minC, height - minC)))
      }

      var bubbleProps = NodeProps()
      bubbleProps.path = makeMacOSPopoverPath(
        bodyRect: bodyRectInChrome,
        edge: resolvedEdge,
        arrowCenter: arrowCenter,
        cornerRadius: cornerRadius,
        arrowHeight: arrowHeight,
        arrowWidth: arrowWidth
      )
      bubbleProps.background = surfaceFill
      bubbleProps.borderColor = borderStroke
      bubbleProps.borderWidth = 1.0
      var bubbleElement = Element(
        kind: .path,
        props: bubbleProps,
        frame: chromeFrame,
        action: {}
      )
      if let myPopupIndex {
        shadowElement.popupPresentationIndex = myPopupIndex
        shadowElement.popupPresentationRole = .chrome
        bubbleElement.popupPresentationIndex = myPopupIndex
        bubbleElement.popupPresentationRole = .chrome
      }
      myOverlays = [backdrop, shadowElement, bubbleElement, panel]
    } else {
      myOverlays = [backdrop, panel]
    }
    panels.insert(contentsOf: myOverlays, at: insertPos)
    node.updateOverflow()
    return node
  }
  var base = collect(root, parentPopupIndex: nil, parentOriginOffset: .zero)
  if blocksBackground {
    func block(_ node: inout Element) {
      node.props.hitTesting = false
      for i in node.children.indices { block(&node.children[i]) }
    }
    block(&base)
  }
  if panels.isEmpty { return base }
  var result = Element(
    kind: .zStack, children: [base] + panels, frame: Rect(origin: .zero, size: size))
  result.hasActivePresentation = true
  result.popupPresentations = popupMetas
  result.hasLayoutAnimation =
    base.hasLayoutAnimation || panels.contains { $0.hasLayoutAnimation }
  result.hasScopedAnimation =
    base.hasScopedAnimation || panels.contains { $0.hasScopedAnimation }
  result.updateOverflow()
  return result
}
extension View {
  /// Receives a secondary press in the view's local coordinates.
  public func onSecondaryClick(perform action: @escaping (CGPoint) -> Void) -> some View {
    TransformView(content: self) { $0.secondaryAction = action }
  }

  public func contextMenu<Menu: View>(@ViewBuilder menuItems: () -> Menu) -> some View {
    ContextMenuView(content: self, menu: menuItems())
  }

  func _menuPopupChrome(shadowOpacity: Double = 0.16) -> some View {
    frame(maxWidth: .infinity, alignment: .leading)
      .padding(6)
      .frame(maxWidth: 300, alignment: .leading)
      .fixedSize(horizontal: true, vertical: false)
      .controlSurface(
        Color { s in s == .dark ? (0.15, 0.15, 0.17, 0.98) : (0.99, 0.99, 0.995, 0.98) },
        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .strokeBorder(
            Color { s in s == .dark ? (1, 1, 1, 0.13) : (0, 0, 0, 0.09) },
            lineWidth: 1
          )
      }
      .shadow(color: .black.opacity(shadowOpacity), radius: 14, x: 0, y: 5)
  }
}
private struct ContextMenuView<Content: View, Menu: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content, menu: Menu
  @State private var presented = false
  @State private var location = CGPoint.zero
  @Environment(\.colorScheme) private var colorScheme
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    var children = [_render(content, path: path.appending(index: 0))]
    var clearPresentationBackground = false
    if presented {
      let savedGroupedForm = EnvironmentValues.current.inGroupedForm
      EnvironmentValues.current.inGroupedForm = false
      defer { EnvironmentValues.current.inGroupedForm = savedGroupedForm }
      let rawMenu = _render(menu, path: path.appending(index: 1))
      let resolvedBg = rawMenu.props.presentationBackground?.resolved(in: colorScheme)
      clearPresentationBackground = (resolvedBg?.opacity ?? 1) <= 0
      if clearPresentationBackground {
        children.append(rawMenu)
      } else {
        let panel = VStack(alignment: .leading, spacing: 2) {
          menu
            ._menuItemButtonStyle()
        }
        ._menuPopupChrome(shadowOpacity: 0.18)
        children.append(_render(panel, path: path.appending(index: 1)))
      }
    }
    var element = Element(kind: .presentation, children: children)
    element.presentationStyle = .contextMenu
    element.presentationID = ObjectIdentifier(path)
    element.presentationColorScheme = colorScheme
    element.dismissOnAction = true
    element.presentationPoint = location
    element.secondaryAction = {
      location = $0
      presented = true
    }
    element.dismissPresentation = { presented = false }
    return element
  }
}

extension View {
  public func alert<Actions: View, Message: View>(
    _ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions,
    @ViewBuilder message: () -> Message
  ) -> some View {
    ModalCardPresentation(
      content: self,
      title: title,
      titleVisibility: .visible,
      isPresented: isPresented,
      actions: actions(),
      message: message(),
      emitsAlertSemanticControl: true
    )
  }

  public func alert<Actions: View>(
    _ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions
  ) -> some View {
    ModalCardPresentation(
      content: self,
      title: title,
      titleVisibility: .visible,
      isPresented: isPresented,
      actions: actions(),
      message: EmptyView(),
      emitsAlertSemanticControl: true
    )
  }
}
