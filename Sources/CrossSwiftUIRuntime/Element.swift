/// A stable handle to one mounted element.
///
/// IDs are allocated by the renderer and survive re-evaluation when an element
/// keeps its identity. The native backend uses them as keys into its view map.

/// What an element is.
///
/// Kind is part of an element's diff identity: changing a `Text` into a
/// `Button` replaces the native control.

/// Everything about an element that can change without replacing the native
/// view. The native backend diffs these values; `.id(_:)` and `.onTapGesture`
/// are carried separately.

/// The engine's render tree node.

/// Structural identity used by the diff.
///
/// Keys are scoped to a sibling list. An explicit `.id` wins; otherwise the
/// child's position and kind determine identity. NodeID is the global handle.

/// Removes fragments and empty views from the tree and gives every child a
/// contiguous sibling index.

/// Assigns diff keys top-down and children left-to-right.

/// Resolves inherited `.foregroundColor` and `.disabled` values.
///
/// Foreground is inherited by every descendant; a value set on a descendant
/// wins. Disabled has the same shape, with `.disabled(false)` re-enabling a
/// subtree. This happens before diffing so the backend only sees effective
/// values.

/// Collects the current tap handlers keyed by node id.

public struct NodeID: Hashable, Comparable, CustomStringConvertible {
  public let rawValue: Int

  public init(rawValue: Int) {
    self.rawValue = rawValue
  }

  public static func < (lhs: NodeID, rhs: NodeID) -> Bool {
    lhs.rawValue < rhs.rawValue
  }

  public var description: String { "#\(rawValue)" }
}
public enum ElementKind: Hashable, CustomStringConvertible {
  /// A transparent fragment produced by a multi-child builder block. It never
  /// reaches a backend; containers flatten it away.
  case fragment
  /// A native container with `row` or `column` layout.
  case container(Axis)
  /// The element created by `.padding(...)`. It is a plain native container
  /// with padding and one stretched child.
  case padding
  case frame, layer, shape, styledButton
  case presentation, grid, zStack, scroll, geometry, customLayout, textField, image, path, gradient
  case hostedView
  case virtualList
  case text
  case button
  case spacer
  case empty

  var identityName: String {
    switch self {
    case .fragment: return "Fragment"
    case .container(.horizontal): return "HStack"
    case .container(.vertical): return "VStack"
    case .padding: return "Padding"
    case .presentation: return "Popover"
    case .grid: return "Grid"
    case .zStack: return "ZStack"
    case .scroll: return "ScrollView"
    case .geometry: return "GeometryReader"
    case .customLayout: return "Layout"
    case .textField: return "TextField"
    case .image: return "Image"
    case .path: return "Path"
    case .gradient: return "Gradient"
    case .hostedView: return "HostedView"
    case .virtualList: return "VirtualList"
    case .frame: return "Frame"
    case .layer: return "Layer"
    case .shape: return "Shape"
    case .styledButton: return "StyledButton"
    case .text: return "Text"
    case .button: return "Button"
    case .spacer: return "Spacer"
    case .empty: return "Empty"
    }
  }

  public var description: String { identityName }
}
extension VectorLayer: Equatable {
  public static func == (lhs: VectorLayer, rhs: VectorLayer) -> Bool {
    lhs.path == rhs.path && lhs.fill == rhs.fill && lhs.stroke == rhs.stroke
      && lhs.strokeWidth == rhs.strokeWidth
  }
}

extension VectorImage: Equatable {
  public static func == (lhs: VectorImage, rhs: VectorImage) -> Bool {
    lhs.bounds == rhs.bounds && lhs.layers == rhs.layers && lhs.strokeWidth == rhs.strokeWidth
  }
}

public struct SemanticControl: Equatable {
  public struct AlertActionItem: Equatable {
    public var title: String
    public var role: String // "default", "cancel", "destructive"
    public var enabled: Bool

    public init(title: String, role: String = "default", enabled: Bool = true) {
      self.title = title
      self.role = role
      self.enabled = enabled
    }
  }

  public var kind: String
  // Keep the value and actions on a composed control without replacing its
  // visual subtree with a platform leaf during measurement or coalescing.
  var usesComposedContent = false
  public var boolValue: Bool = false
  public var doubleValue: Double = 0
  public var minValue: Double = 0
  public var maxValue: Double = 1
  public var stepValue: Double = 0
  public var intValue: Int = 0
  public var items: [String] = []
  public var itemIcons: [String] = []
  public var itemIconVectors: [VectorImage?] = []
  public var title: String = ""
  public var subtitle: String = ""
  public var styleName: String = ""
  public var tint: Color? = nil
  public var canGoBack: Bool = false
  public var isIndeterminate: Bool = false
  public var disabledIndices: [Int] = []
  public var alertActions: [AlertActionItem] = []

  public init(
    kind: String,
    boolValue: Bool = false,
    doubleValue: Double = 0,
    minValue: Double = 0,
    maxValue: Double = 1,
    stepValue: Double = 0,
    intValue: Int = 0,
    items: [String] = [],
    itemIcons: [String] = [],
    itemIconVectors: [VectorImage?] = [],
    title: String = "",
    subtitle: String = "",
    styleName: String = "",
    tint: Color? = nil,
    canGoBack: Bool = false,
    isIndeterminate: Bool = false,
    disabledIndices: [Int] = [],
    alertActions: [AlertActionItem] = []
  ) {
    self.kind = kind
    self.boolValue = boolValue
    self.doubleValue = doubleValue
    self.minValue = minValue
    self.maxValue = maxValue
    self.stepValue = stepValue
    self.intValue = intValue
    self.items = items
    self.itemIcons = itemIcons
    self.itemIconVectors = itemIconVectors
    self.title = title
    self.subtitle = subtitle
    self.styleName = styleName
    self.tint = tint
    self.canGoBack = canGoBack
    self.isIndeterminate = isIndeterminate
    self.disabledIndices = disabledIndices
    self.alertActions = alertActions
  }
}

public struct NativeTextRun: Equatable, Sendable {
  public var text: String
  public var font: Font? = nil
  public var foreground: Color? = nil
  public var background: Color? = nil
  public var underline: Bool = false
  public var strikethrough: Bool = false
  public var tracking: Double = 0
  public var linkIndex: Int? = nil

  public init(
    text: String,
    font: Font? = nil,
    foreground: Color? = nil,
    background: Color? = nil,
    underline: Bool = false,
    strikethrough: Bool = false,
    tracking: Double = 0,
    linkIndex: Int? = nil
  ) {
    self.text = text
    self.font = font
    self.foreground = foreground
    self.background = background
    self.underline = underline
    self.strikethrough = strikethrough
    self.tracking = tracking
    self.linkIndex = linkIndex
  }
}

/// Semantic role of a text node within a composed layout container, used by
/// host backends to keep paired or stacked text baselines aligned without
/// altering standalone text or control titles.
package enum ComposedTextRole: Equatable, Hashable, Sendable {
  case none
  /// Leading label slot of a `LabeledContent` pair.
  case labeledContentLabel
  /// Trailing value/content slot of a `LabeledContent` pair.
  case labeledContentValue
  /// Secondary/smaller text stacked beneath a larger heading text in a `VStack`.
  case hierarchicalDescription
}

public struct NodeProps: Equatable {
  public var text: String = ""
  public var textRuns: [NativeTextRun] = []
  public var renderedText: String? = nil
  public var idealWidth: Double? = nil, idealHeight: Double? = nil
  public var tracking: Double = 0
  public var textAlignment: TextAlignment = .leading
  public var truncationMode: Text.TruncationMode = .tail
  public var dash: [Double] = []
  public var offsetX: Double = 0, offsetY: Double = 0
  public var scaleX: Double = 1, scaleY: Double = 1, rotation: Double = 0
  public var zIndex: Double = 0
  public var underline = false, strikethrough = false, aspectFit = false, hasAspectConstraint = false
  public var selectableText = false
  package var composedTextRole: ComposedTextRole = .none
  public var aspectRatio: Double? = nil
  package var intrinsicImageWidth: Double? = nil, intrinsicImageHeight: Double? = nil
  public var transition: AnyTransition? = nil
  public var hitTesting = true
  public var fixedWidth = false, fixedHeight = false
  public var showsScrollIndicators = true
  public var gridUnsizedAxes: Axis.Set = []
  public var scrollAxes: Axis.Set = .vertical
  public var scrollOffset = Point.zero
  public var scrollContentInsets: EdgeInsets = .zero
  public var scrollDismissesKeyboard: String? = nil
  var scrollTargetBox: ScrollTargetBox? = nil
  package var isLazyContainer = false
  public var placeholder = ""
  public var secure = false, multiline = false
  public var submitLabel: String? = nil
  public var keyboardType: String? = nil
  public var autocapitalization: String? = nil
  package var plainTextField = false
  package var hasDesktopFieldChrome = false
  package var autoGrowsMultiline = false
  public var imagePath = ""
  public var imageData: Data? = nil
  public var imageTemplate = false
  public var path = Path()
  public var gradient: LinearGradient.Data? = nil
  public var alphaMaskGradient: LinearGradient.Data? = nil
  public var isGlassSurface = false
  package var glassInfo: GlassSurfaceInfo?
  package var isGlassRim = false
  public var accessibilityLabel = "", accessibilityValue = "", accessibilityHidden = false
  public var keyboardShortcut: KeyboardShortcut? = nil
  public var coordinateSpace: AnyHashable? = nil
  public var focusable = false
  public var activatesOnPress = false
  public var accessibilityTraits = 0
  public var accessibilityIdentifier = ""

  public var font: Font? = nil
  public var controlSize: ControlSize = .regular
  public var lineLimit: Int? = nil
  package var minLineLimit: Int? = nil
  public var lineSpacing: Double = 0
  public var minWidth: Double? = nil
  public var minHeight: Double? = nil
  public var maxWidth: Double? = nil
  public var maxHeight: Double? = nil
  public var fillWidth = false
  public var fillHeight = false
  public var alignment: Alignment = .center
  public var layerBehind = false
  public var cornerRadius: Double = 0
  public var hitRadius: Double = 0
  public var clipped = false
  public var borderColor: Color = .clear
  public var borderWidth: Double = 0
  public var opacity: Double = 1
  public var blurRadius: Double = 0
  public var backdropBlurRadius: Double = 0
  public var brightness: Double = 0
  public var contrast: Double = 1
  public var saturation: Double = 1
  public var compositingGroup: Bool = false
  public var layoutPriority: Double = 0
  public var shadows: [Shadow] = []
  public var animation: Animation? = nil
  package var animationDisabled = false
  package var animationPass = 0
  public var presentationBackgroundEnabled = false
  public var presentationBackground: Color? = nil
  public var focusRequested = false
  public var help = ""
  /// Effective visibility. `.hidden()` sets this to false.
  public var visible: Bool = true
  /// Effective enabled state, after `.disabled(...)` inheritance is resolved.
  public var enabled: Bool = true
  /// The explicit value from `.disabled(...)`, kept so environment resolution
  /// can distinguish "not set" from "set to false".
  public var disabledOverride: Bool? = nil
  /// Optional color scheme override set by `.preferredColorScheme` / `.colorScheme`.
  public var colorSchemeOverride: ColorScheme? = nil
  public var background: Color? = nil
  /// Effective foreground color, after environment inheritance is resolved.
  public var foreground: Color? = nil
  public var padding: EdgeInsets = .zero
  public var frameWidth: Double? = nil
  public var frameHeight: Double? = nil
  public var spacing: Double = 0
  public var horizontalAlignment: HorizontalAlignment = .center
  public var verticalAlignment: VerticalAlignment = .center
  public var gridColumnAlignment: HorizontalAlignment? = nil
  public var gridColumnSpan: Int = 1
  /// Main-axis share for `Spacer`; 0 means fixed.
  public var flex: Double = 0
  /// Minimum main-axis length for `Spacer(minLength:)`.
  public var spacerMinLength: Double = 0
  /// Optional semantic control metadata used by native platform hosts (e.g. Android Compose).
  public var semanticControl: SemanticControl? = nil
  public var ignoredSafeAreaEdges: Edge.Set = []
  public var statusBarHidden: Bool? = nil
  public var isLazyPlaceholder: Bool = false
  package var isListSection: Bool = false
  package var isGridSectionSpan: Bool = false
  /// True when a `.shape` element is a standard box primitive (`Rectangle`, `RoundedRectangle`,
  /// `Capsule`, `Circle`) that native engines can draw directly as a styled box/border without
  /// rasterizing or freezing a fixed-size `pathBuilder` geometry.
  public var isBoxShape: Bool = false
  package var shapeDrawing = ShapeDrawing()
  /// True when a filled shape/path uses the even-odd winding rule (`FillStyle(eoFill: true)`).
  public var isEOFilled: Bool = false

  /// Compares only properties that affect visual rendering, ignoring metadata
  /// such as `animationPass`, accessibility labels, tooltips, and focus flags
  /// that can differ across passes without changing pixels.
  public func visualEquals(_ other: NodeProps) -> Bool {
    if self == other { return true }
    var lhs = self
    var rhs = other
    lhs.animationPass = 0
    rhs.animationPass = 0
    lhs.animation = nil
    rhs.animation = nil
    lhs.animationDisabled = false
    rhs.animationDisabled = false
    lhs.focusRequested = false
    rhs.focusRequested = false
    lhs.focusable = false
    rhs.focusable = false
    lhs.hitTesting = true
    rhs.hitTesting = true
    lhs.help = ""
    rhs.help = ""
    lhs.accessibilityLabel = ""
    rhs.accessibilityLabel = ""
    lhs.accessibilityValue = ""
    rhs.accessibilityValue = ""
    lhs.accessibilityHidden = false
    rhs.accessibilityHidden = false
    lhs.accessibilityTraits = 0
    rhs.accessibilityTraits = 0
    lhs.accessibilityIdentifier = ""
    rhs.accessibilityIdentifier = ""
    lhs.keyboardShortcut = nil
    rhs.keyboardShortcut = nil
    lhs.coordinateSpace = nil
    rhs.coordinateSpace = nil
    lhs.disabledOverride = nil
    rhs.disabledOverride = nil
    lhs.colorSchemeOverride = nil
    rhs.colorSchemeOverride = nil
    lhs.semanticControl = nil
    rhs.semanticControl = nil
    lhs.statusBarHidden = nil
    rhs.statusBarHidden = nil
    lhs.isListSection = false
    rhs.isListSection = false
    lhs.submitLabel = nil
    rhs.submitLabel = nil
    lhs.keyboardType = nil
    rhs.keyboardType = nil
    lhs.autocapitalization = nil
    rhs.autocapitalization = nil
    lhs.transition = nil
    rhs.transition = nil
    lhs.scrollTargetBox = nil
    rhs.scrollTargetBox = nil
    return lhs == rhs
  }

  public init() {}
}
public struct Element {
  public internal(set) var id: NodeID
  public var kind: ElementKind
  // Render passes copy element trees, while most node properties stay shared.
  private final class Properties {
    var value: NodeProps
    init(_ value: NodeProps) { self.value = value }
  }
  private var properties: Properties

  // A layout identity needs the pre-placement inputs. Share the COW box
  // without keeping handlers and descendants alive in the identity table.
  struct PropertySnapshot {
    private let storage: Properties
    init(_ element: Element) { storage = element.properties }
    var value: NodeProps {
      _read { yield storage.value }
    }
  }

  // Layout supplies renderedText after environment resolution, so the mounted
  // property box usually differs even for a clean label. Compare the original
  // COW input instead. Dynamic colors must still run their providers.
  var staticTextInput = false

  // Read the three immutable snapshots by index so the optimizer can
  // compare fields without copying and retaining entire Element values.
  @inline(__always)
  fileprivate static func canReuseText(
    _ source: [Element], inputs: [Element], mounted: [Element], at i: Int
  ) -> Bool {
    mounted[i].staticTextInput && source[i].properties === inputs[i].properties
      && source[i].kind == .text && source[i].children.isEmpty
      && inputs[i].evaluationID == source[i].evaluationID
      && inputs[i].evaluationRevision == source[i].evaluationRevision
      && !mounted[i].hasLayoutAnimation && !mounted[i].hasScopedAnimation && !mounted[i].hasPresentation
      && canReuseNormalized(source[i], mounted[i])
  }
  public var props: NodeProps {
    _read { yield properties.value }
    _modify {
      if !isKnownUniquelyReferenced(&properties) {
        properties = Properties(properties.value)
      }
      yield &properties.value
    }
  }
  // Most nodes have neither a scroll request nor a selection tag. Avoid
  // opening two AnyHashable existentials just to compare empty metadata.
  @inline(__always)
  fileprivate func matchesNormalizationMetadata(_ previous: Element) -> Bool {
    if extras === Extras.empty && previous.extras === Extras.empty { return true }
    return scrollTarget == nil && tagValue == previous.tagValue
  }

  public var children: [Element]
  public internal(set) var frame: Rect

  /// Diff identity, assigned after evaluation.
  var key: ElementKey = .root
  /// Assigned only within one layout pass, including dynamically built geometry.
  var layoutID: Int = 0
  var evaluationID: Int = 0
  var evaluationRevision: Int = 0
  /// Set when a primitive modifier mutates an already-evaluated element in place
  /// outside the view's own `EvaluationGraph` scope, preventing stale reuse.
  var evaluationTransformed = false
  var resolvedColorScheme: ColorScheme = .light
  var subtreeColorSchemeOverride: ColorScheme? = nil
  package var reusesLayout = false
  package var hasOverflow = false
  var hasDynamicLayout = false
  var hasPresentation = false
  package var hasActivePresentation = false
  package var hasLayoutAnimation = false
  var hasScopedAnimation = false
  var hasPreferences = false
  var hasLazyCache = false
  var hasHorizontalGuides = false
  var layoutContext: [AnyHashable: CGPoint] = [:]
  var customLayoutFrames: [CGRect] = []
  var geometrySnapshot: GeometrySnapshot? {
    get { extras.geometrySnapshot }
    set { uniqueExtras().geometrySnapshot = newValue }
  }
  // An explicit diff key is also the ID exposed by the modifier. Keep a
  // single copy of the existential across evaluation, layout and mounting.
  var explicitID: AnyHashable? {
    get {
      if case .explicit(let value) = key { return value }
      return nil
    }
    set {
      key = newValue.map(ElementKey.explicit) ?? .root
      rowIdentity = 0
      reusesLayout = false
    }
  }

  // A ForEach row evaluated at parent.appending(id: key) has a graph
  // node whose immutable path includes that key. Keep the original node ID
  // even when a wrapping view later stamps its own evaluationID on the row.
  fileprivate var rowIdentity = 0
  mutating func setEvaluatedRowID(_ key: AnyHashable) {
    explicitID = key
    rowIdentity = evaluationID
  }
  /// The action of a `Button`, or of `.onTapGesture` on a Button.
  package var action: (() -> Void)? = nil
  var hoverAction: ((Bool) -> Void)? {
    get { extras.hoverAction }
    set { uniqueExtras().hoverAction = newValue }
  }
  var focusAction: ((Bool) -> Void)? {
    get { extras.focusAction }
    set { uniqueExtras().focusAction = newValue }
  }
  public var pathBuilder: ((CGRect) -> Path)? {
    get { extras.pathBuilder }
    set { uniqueExtras().pathBuilder = newValue }
  }
  public var clipPathBuilder: ((CGRect) -> Path)? {
    get { extras.clipPathBuilder }
    set {
      let box = uniqueExtras()
      box.clipPathBuilder = newValue
      box.roundedClipRadius = nil
    }
  }
  var roundedClipRadius: CGFloat? {
    get { extras.roundedClipRadius }
    set { uniqueExtras().roundedClipRadius = newValue }
  }
  struct LongPressConfig {
    let minimumDuration: Double
    let maximumDistance: Double
    let onPressingChanged: ((Bool) -> Void)?
    let onEnded: () -> Void
  }
  struct MagnifyConfig {
    let minimumScaleDelta: Double
    let onChanged: (MagnifyGesture.Value) -> Void
    let onEnded: (MagnifyGesture.Value, Bool) -> Void
  }
  struct DragSourceConfig {
    let provider: () -> NSItemProvider
    let preview: AnyView
    let environment: EnvironmentValues
  }
  struct DropTargetConfig {
    let supportedTypeIdentifiers: [String]
    let delegate: any DropDelegate
  }
  var continuousHoverGlobal = false
  var lazyCacheKey: ViewPath? {
    get { extras.lazyCacheKey }
    set { uniqueExtras().lazyCacheKey = newValue }
  }
  package var tagValue: AnyHashable? {
    get { extras.tagValue }
    set { uniqueExtras().tagValue = newValue }
  }
  // Only ScrollView's private offset can use the geometry-only update path.
  var scrollStateKey: StateKey? {
    get { extras.scrollStateKey }
    set { uniqueExtras().scrollStateKey = newValue }
  }
  var dismissOnAction = false
  var presentationCentered = false
  var presentationPopoverChrome = false
  /// Rarely set handlers and metadata share one copy-on-write box, so
  /// copying an element retains one reference instead of each closure.
  private final class Extras {
    nonisolated(unsafe) static let empty = Extras()
    var tagValue: AnyHashable?
    var scrollStateKey: StateKey?
    var lazyCacheKey: ViewPath?
    var geometrySnapshot: GeometrySnapshot?
    var hoverAction: ((Bool) -> Void)?
    var focusAction: ((Bool) -> Void)?
    var pathBuilder: ((CGRect) -> Path)?
    var clipPathBuilder: ((CGRect) -> Path)?
    var roundedClipRadius: CGFloat?
    var horizontalGuides: [HorizontalAlignment: (ViewDimensions) -> CGFloat] = [:]
    var verticalGuides: [VerticalAlignment: (ViewDimensions) -> CGFloat] = [:]
    var layoutValues: [ObjectIdentifier: Any] = [:]
    var preferences: [ObjectIdentifier: PreferenceValue] = [:]
    var anchorPreferences: [(CGRect, inout [ObjectIdentifier: PreferenceValue]) -> Void] = []
    var preferenceTransforms: [(inout [ObjectIdentifier: PreferenceValue]) -> Void] = []
    var preferenceAction: (([ObjectIdentifier: PreferenceValue]) -> Void)? = nil
    var geometryBuilder: ((CGRect) -> Element)? = nil
    var layout: (any _LayoutBridge)? = nil
    var hostedViewAdapter: (any AnyObject)? = nil
    var hostedViewMeasure: ((ProposedViewSize) -> Size)? = nil
    var hostedViewHitTest: ((Int, CGPoint, EventModifiers) -> Bool)? = nil
    var hostedViewMouseInput: ((Int, CGPoint, EventModifiers) -> Bool)? = nil
    var textAction: ((String) -> Void)? = nil
    var submitAction: (() -> Void)? = nil
    var dragAction: ((DragGesture.Value, Bool) -> Void)? = nil
    var dragMinimumDistance: Double = 10
    var dragUsesGlobalCoordinates: Bool = false
    var dragNamedCoordinateSpace: AnyHashable? = nil
    var highPriorityAction: (() -> Void)? = nil
    var simultaneousActions: [() -> Void] = []
    var highPriorityDragAction: ((DragGesture.Value, Bool) -> Void)? = nil
    var highPriorityDragMinimumDistance: Double = 10
    var highPriorityDragUsesGlobalCoordinates: Bool = false
    var highPriorityDragNamedCoordinateSpace: AnyHashable? = nil
    var simultaneousDragActions: [(DragGesture.Value, Bool) -> Void] = []
    var simultaneousDragUsesGlobalCoordinates: [Bool] = []
    var simultaneousDragNamedCoordinateSpaces: [AnyHashable?] = []
    var dragSource: DragSourceConfig? = nil
    var dropTargets: [DropTargetConfig] = []
    var dragSessionUpdatedAction: ((DragSession) -> Void)? = nil
    var dropSessionUpdatedAction: ((DropSession) -> Void)? = nil
    var magnifyAction: MagnifyConfig? = nil
    var highPriorityMagnifyAction: MagnifyConfig? = nil
    var simultaneousMagnifyActions: [MagnifyConfig] = []
    var longPressAction: LongPressConfig? = nil
    var tapLocationAction: ((CGPoint) -> Void)? = nil
    var doubleTapLocationAction: ((CGPoint) -> Void)? = nil
    var doubleTapAction: (() -> Void)? = nil
    var continuousHoverAction: ((HoverPhase) -> Void)? = nil
    var keyAction: ((KeyPress) -> KeyPress.Result)? = nil
    var scrollTarget: ScrollTarget? = nil
    var completeScrollTarget: (() -> Void)? = nil
    var scrollAction: ((Point) -> Void)? = nil
    var scrollGeometryHandlers: [(ScrollGeometry) -> Void] = []
    var scrollPhaseHandlers: [(ScrollPhase, ScrollPhase) -> Void] = []
    var geometryChangeHandlers: [(GeometryProxy) -> Void] = []
    var secondaryAction: ((CGPoint) -> Void)? = nil
    var presentationPoint: CGPoint? = nil
    var presentationEdge: Edge? = nil
    var presentationColorScheme: ColorScheme = .light
    var dismissPresentation: (() -> Void)? = nil
    var presentationStyle: PresentationStyle = .modal
    var presentationAlignment: UnitPoint? = nil
    var presentationID: ObjectIdentifier? = nil
    var presentationConfig: PresentationConfig? = nil
    var popupPresentationIndex: Int? = nil
    var popupPresentationRole: PopupPresentationRole? = nil
    var popupPresentations: [PopupPresentationMetadata] = []
    var pressedAction: ((Bool) -> Void)? = nil
    var semanticBoolAction: ((Bool) -> Void)? = nil
    var semanticDoubleAction: ((Double, Bool) -> Void)? = nil
    var semanticIntAction: ((Int) -> Void)? = nil
    var semanticIncrementAction: (() -> Void)? = nil
    var semanticDecrementAction: (() -> Void)? = nil
    var semanticBackAction: (() -> Void)? = nil
    var semanticAlertActions: [() -> Void] = []
    var tabItemTitle: String? = nil
    var tabItemIcon: String? = nil
    var tabItemIconVector: VectorImage? = nil
    var tabItemContent: AnyView? = nil
    var virtualListSource: NativeVirtualListSource? = nil
    var alphaMaskBuilder: ((CGRect) -> LinearGradient.Data?)? = nil
    var linkActions: [Int: () -> Void] = [:]
    init() {}
    init(copying other: Extras) {
      tagValue = other.tagValue
      scrollStateKey = other.scrollStateKey
      lazyCacheKey = other.lazyCacheKey
      geometrySnapshot = other.geometrySnapshot
      hoverAction = other.hoverAction
      focusAction = other.focusAction
      pathBuilder = other.pathBuilder
      clipPathBuilder = other.clipPathBuilder
      roundedClipRadius = other.roundedClipRadius
      horizontalGuides = other.horizontalGuides
      verticalGuides = other.verticalGuides
      layoutValues = other.layoutValues
      preferences = other.preferences
      anchorPreferences = other.anchorPreferences
      preferenceTransforms = other.preferenceTransforms
      preferenceAction = other.preferenceAction
      geometryBuilder = other.geometryBuilder
      layout = other.layout
      hostedViewAdapter = other.hostedViewAdapter
      hostedViewMeasure = other.hostedViewMeasure
      hostedViewHitTest = other.hostedViewHitTest
      hostedViewMouseInput = other.hostedViewMouseInput
      textAction = other.textAction
      submitAction = other.submitAction
      dragAction = other.dragAction
      dragMinimumDistance = other.dragMinimumDistance
      dragUsesGlobalCoordinates = other.dragUsesGlobalCoordinates
      dragNamedCoordinateSpace = other.dragNamedCoordinateSpace
      highPriorityAction = other.highPriorityAction
      simultaneousActions = other.simultaneousActions
      highPriorityDragAction = other.highPriorityDragAction
      highPriorityDragMinimumDistance = other.highPriorityDragMinimumDistance
      highPriorityDragUsesGlobalCoordinates = other.highPriorityDragUsesGlobalCoordinates
      highPriorityDragNamedCoordinateSpace = other.highPriorityDragNamedCoordinateSpace
      simultaneousDragActions = other.simultaneousDragActions
      simultaneousDragUsesGlobalCoordinates = other.simultaneousDragUsesGlobalCoordinates
      simultaneousDragNamedCoordinateSpaces = other.simultaneousDragNamedCoordinateSpaces
      dragSource = other.dragSource
      dropTargets = other.dropTargets
      dragSessionUpdatedAction = other.dragSessionUpdatedAction
      dropSessionUpdatedAction = other.dropSessionUpdatedAction
      magnifyAction = other.magnifyAction
      highPriorityMagnifyAction = other.highPriorityMagnifyAction
      simultaneousMagnifyActions = other.simultaneousMagnifyActions
      longPressAction = other.longPressAction
      tapLocationAction = other.tapLocationAction
      doubleTapLocationAction = other.doubleTapLocationAction
      doubleTapAction = other.doubleTapAction
      continuousHoverAction = other.continuousHoverAction
      keyAction = other.keyAction
      scrollTarget = other.scrollTarget
      completeScrollTarget = other.completeScrollTarget
      scrollAction = other.scrollAction
      scrollGeometryHandlers = other.scrollGeometryHandlers
      scrollPhaseHandlers = other.scrollPhaseHandlers
      geometryChangeHandlers = other.geometryChangeHandlers
      secondaryAction = other.secondaryAction
      presentationPoint = other.presentationPoint
      presentationEdge = other.presentationEdge
      presentationColorScheme = other.presentationColorScheme
      dismissPresentation = other.dismissPresentation
      presentationStyle = other.presentationStyle
      presentationAlignment = other.presentationAlignment
      presentationID = other.presentationID
      presentationConfig = other.presentationConfig
      popupPresentationIndex = other.popupPresentationIndex
      popupPresentationRole = other.popupPresentationRole
      popupPresentations = other.popupPresentations
      pressedAction = other.pressedAction
      semanticBoolAction = other.semanticBoolAction
      semanticDoubleAction = other.semanticDoubleAction
      semanticIntAction = other.semanticIntAction
      semanticIncrementAction = other.semanticIncrementAction
      semanticDecrementAction = other.semanticDecrementAction
      semanticBackAction = other.semanticBackAction
      semanticAlertActions = other.semanticAlertActions
      tabItemTitle = other.tabItemTitle
      tabItemIcon = other.tabItemIcon
      tabItemIconVector = other.tabItemIconVector
      tabItemContent = other.tabItemContent
      virtualListSource = other.virtualListSource
      alphaMaskBuilder = other.alphaMaskBuilder
      linkActions = other.linkActions
    }
  }
  private var extras = Extras.empty
  private mutating func uniqueExtras() -> Extras {
    if !isKnownUniquelyReferenced(&extras) { extras = Extras(copying: extras) }
    return extras
  }
  var horizontalGuides: [HorizontalAlignment: (ViewDimensions) -> CGFloat] {
    get { extras.horizontalGuides }
    _modify {
      let box = uniqueExtras()
      yield &box.horizontalGuides
    }
  }
  package var virtualListSource: NativeVirtualListSource? {
    get { extras.virtualListSource }
    _modify {
      let box = uniqueExtras()
      yield &box.virtualListSource
    }
  }
  package var alphaMaskBuilder: ((CGRect) -> LinearGradient.Data?)? {
    get { extras.alphaMaskBuilder }
    _modify {
      let box = uniqueExtras()
      yield &box.alphaMaskBuilder
    }
  }
  package var linkActions: [Int: () -> Void] {
    get { extras.linkActions }
    _modify {
      let box = uniqueExtras()
      yield &box.linkActions
    }
  }
  var verticalGuides: [VerticalAlignment: (ViewDimensions) -> CGFloat] {
    get { extras.verticalGuides }
    _modify {
      let box = uniqueExtras()
      yield &box.verticalGuides
    }
  }
  var layoutValues: [ObjectIdentifier: Any] {
    get { extras.layoutValues }
    _modify {
      let box = uniqueExtras()
      yield &box.layoutValues
    }
  }
  var preferences: [ObjectIdentifier: PreferenceValue] {
    get { extras.preferences }
    _modify {
      let box = uniqueExtras()
      yield &box.preferences
    }
  }
  var anchorPreferences: [(CGRect, inout [ObjectIdentifier: PreferenceValue]) -> Void] {
    get { extras.anchorPreferences }
    _modify {
      let box = uniqueExtras()
      yield &box.anchorPreferences
    }
  }
  var preferenceTransforms: [(inout [ObjectIdentifier: PreferenceValue]) -> Void] {
    get { extras.preferenceTransforms }
    _modify {
      let box = uniqueExtras()
      yield &box.preferenceTransforms
    }
  }
  var preferenceAction: (([ObjectIdentifier: PreferenceValue]) -> Void)? {
    get { extras.preferenceAction }
    _modify {
      let box = uniqueExtras()
      yield &box.preferenceAction
    }
  }
  var geometryBuilder: ((CGRect) -> Element)? {
    get { extras.geometryBuilder }
    _modify {
      let box = uniqueExtras()
      yield &box.geometryBuilder
    }
  }
  var layout: (any _LayoutBridge)? {
    get { extras.layout }
    _modify {
      let box = uniqueExtras()
      yield &box.layout
    }
  }
  package var hostedViewAdapter: (any AnyObject)? {
    get { extras.hostedViewAdapter }
    _modify {
      let box = uniqueExtras()
      yield &box.hostedViewAdapter
    }
  }
  package var hostedViewMeasure: ((ProposedViewSize) -> Size)? {
    get { extras.hostedViewMeasure }
    _modify {
      let box = uniqueExtras()
      yield &box.hostedViewMeasure
    }
  }
  package var hostedViewHitTest: ((Int, CGPoint, EventModifiers) -> Bool)? {
    get { extras.hostedViewHitTest }
    _modify {
      let box = uniqueExtras()
      yield &box.hostedViewHitTest
    }
  }
  package var hostedViewMouseInput: ((Int, CGPoint, EventModifiers) -> Bool)? {
    get { extras.hostedViewMouseInput }
    _modify {
      let box = uniqueExtras()
      yield &box.hostedViewMouseInput
    }
  }
  var textAction: ((String) -> Void)? {
    get { extras.textAction }
    _modify {
      let box = uniqueExtras()
      yield &box.textAction
    }
  }
  var submitAction: (() -> Void)? {
    get { extras.submitAction }
    _modify {
      let box = uniqueExtras()
      yield &box.submitAction
    }
  }
  /// Whether this element has any attached drag gesture (standard, high-priority, or simultaneous).
  public var hasDragGesture: Bool {
    dragAction != nil || highPriorityDragAction != nil || !simultaneousDragActions.isEmpty
  }
  var dragAction: ((DragGesture.Value, Bool) -> Void)? {
    get { extras.dragAction }
    _modify {
      let box = uniqueExtras()
      yield &box.dragAction
    }
  }
  var dragMinimumDistance: Double {
    get { extras.dragMinimumDistance }
    _modify {
      let box = uniqueExtras()
      yield &box.dragMinimumDistance
    }
  }
  var dragUsesGlobalCoordinates: Bool {
    get { extras.dragUsesGlobalCoordinates }
    _modify {
      let box = uniqueExtras()
      yield &box.dragUsesGlobalCoordinates
    }
  }
  var dragNamedCoordinateSpace: AnyHashable? {
    get { extras.dragNamedCoordinateSpace }
    _modify {
      let box = uniqueExtras()
      yield &box.dragNamedCoordinateSpace
    }
  }
  var highPriorityAction: (() -> Void)? {
    get { extras.highPriorityAction }
    _modify {
      let box = uniqueExtras()
      yield &box.highPriorityAction
    }
  }
  var simultaneousActions: [() -> Void] {
    get { extras.simultaneousActions }
    _modify {
      let box = uniqueExtras()
      yield &box.simultaneousActions
    }
  }
  var highPriorityDragAction: ((DragGesture.Value, Bool) -> Void)? {
    get { extras.highPriorityDragAction }
    _modify {
      let box = uniqueExtras()
      yield &box.highPriorityDragAction
    }
  }
  var highPriorityDragMinimumDistance: Double {
    get { extras.highPriorityDragMinimumDistance }
    _modify {
      let box = uniqueExtras()
      yield &box.highPriorityDragMinimumDistance
    }
  }
  var highPriorityDragUsesGlobalCoordinates: Bool {
    get { extras.highPriorityDragUsesGlobalCoordinates }
    _modify {
      let box = uniqueExtras()
      yield &box.highPriorityDragUsesGlobalCoordinates
    }
  }
  var highPriorityDragNamedCoordinateSpace: AnyHashable? {
    get { extras.highPriorityDragNamedCoordinateSpace }
    _modify {
      let box = uniqueExtras()
      yield &box.highPriorityDragNamedCoordinateSpace
    }
  }
  var simultaneousDragActions: [(DragGesture.Value, Bool) -> Void] {
    get { extras.simultaneousDragActions }
    _modify {
      let box = uniqueExtras()
      yield &box.simultaneousDragActions
    }
  }
  var simultaneousDragUsesGlobalCoordinates: [Bool] {
    get { extras.simultaneousDragUsesGlobalCoordinates }
    _modify {
      let box = uniqueExtras()
      yield &box.simultaneousDragUsesGlobalCoordinates
    }
  }
  var simultaneousDragNamedCoordinateSpaces: [AnyHashable?] {
    get { extras.simultaneousDragNamedCoordinateSpaces }
    _modify {
      let box = uniqueExtras()
      yield &box.simultaneousDragNamedCoordinateSpaces
    }
  }
  var dragSource: DragSourceConfig? {
    get { extras.dragSource }
    _modify {
      let box = uniqueExtras()
      yield &box.dragSource
    }
  }
  var dropTargets: [DropTargetConfig] {
    get { extras.dropTargets }
    _modify {
      let box = uniqueExtras()
      yield &box.dropTargets
    }
  }
  var dragSessionUpdatedAction: ((DragSession) -> Void)? {
    get { extras.dragSessionUpdatedAction }
    _modify {
      let box = uniqueExtras()
      yield &box.dragSessionUpdatedAction
    }
  }
  var dropSessionUpdatedAction: ((DropSession) -> Void)? {
    get { extras.dropSessionUpdatedAction }
    _modify {
      let box = uniqueExtras()
      yield &box.dropSessionUpdatedAction
    }
  }
  /// Whether this element has any attached magnification gesture.
  public var hasMagnifyGesture: Bool {
    magnifyAction != nil || highPriorityMagnifyAction != nil || !simultaneousMagnifyActions.isEmpty
  }
  var magnifyAction: MagnifyConfig? {
    get { extras.magnifyAction }
    _modify {
      let box = uniqueExtras()
      yield &box.magnifyAction
    }
  }
  var highPriorityMagnifyAction: MagnifyConfig? {
    get { extras.highPriorityMagnifyAction }
    _modify {
      let box = uniqueExtras()
      yield &box.highPriorityMagnifyAction
    }
  }
  var simultaneousMagnifyActions: [MagnifyConfig] {
    get { extras.simultaneousMagnifyActions }
    _modify {
      let box = uniqueExtras()
      yield &box.simultaneousMagnifyActions
    }
  }
  var longPressAction: LongPressConfig? {
    get { extras.longPressAction }
    _modify {
      let box = uniqueExtras()
      yield &box.longPressAction
    }
  }
  var tapLocationAction: ((CGPoint) -> Void)? {
    get { extras.tapLocationAction }
    _modify {
      let box = uniqueExtras()
      yield &box.tapLocationAction
    }
  }
  var doubleTapLocationAction: ((CGPoint) -> Void)? {
    get { extras.doubleTapLocationAction }
    _modify {
      let box = uniqueExtras()
      yield &box.doubleTapLocationAction
    }
  }
  var doubleTapAction: (() -> Void)? {
    get { extras.doubleTapAction }
    _modify {
      let box = uniqueExtras()
      yield &box.doubleTapAction
    }
  }
  var continuousHoverAction: ((HoverPhase) -> Void)? {
    get { extras.continuousHoverAction }
    _modify {
      let box = uniqueExtras()
      yield &box.continuousHoverAction
    }
  }
  var keyAction: ((KeyPress) -> KeyPress.Result)? {
    get { extras.keyAction }
    _modify {
      let box = uniqueExtras()
      yield &box.keyAction
    }
  }
  var scrollTarget: ScrollTarget? {
    get { extras.scrollTarget }
    _modify {
      let box = uniqueExtras()
      yield &box.scrollTarget
    }
  }
  var completeScrollTarget: (() -> Void)? {
    get { extras.completeScrollTarget }
    _modify {
      let box = uniqueExtras()
      yield &box.completeScrollTarget
    }
  }
  var scrollAction: ((Point) -> Void)? {
    get { extras.scrollAction }
    _modify {
      let box = uniqueExtras()
      yield &box.scrollAction
    }
  }
  var scrollGeometryHandlers: [(ScrollGeometry) -> Void] {
    get { extras.scrollGeometryHandlers }
    _modify {
      let box = uniqueExtras()
      yield &box.scrollGeometryHandlers
    }
  }
  var scrollPhaseHandlers: [(ScrollPhase, ScrollPhase) -> Void] {
    get { extras.scrollPhaseHandlers }
    _modify {
      let box = uniqueExtras()
      yield &box.scrollPhaseHandlers
    }
  }
  var geometryChangeHandlers: [(GeometryProxy) -> Void] {
    get { extras.geometryChangeHandlers }
    _modify {
      let box = uniqueExtras()
      yield &box.geometryChangeHandlers
    }
  }
  var secondaryAction: ((CGPoint) -> Void)? {
    get { extras.secondaryAction }
    _modify {
      let box = uniqueExtras()
      yield &box.secondaryAction
    }
  }
  var presentationPoint: CGPoint? {
    get { extras.presentationPoint }
    _modify {
      let box = uniqueExtras()
      yield &box.presentationPoint
    }
  }
  var presentationEdge: Edge? {
    get { extras.presentationEdge }
    _modify {
      let box = uniqueExtras()
      yield &box.presentationEdge
    }
  }
  var presentationColorScheme: ColorScheme {
    get { extras.presentationColorScheme }
    _modify {
      let box = uniqueExtras()
      yield &box.presentationColorScheme
    }
  }
  var dismissPresentation: (() -> Void)? {
    get { extras.dismissPresentation }
    _modify {
      let box = uniqueExtras()
      yield &box.dismissPresentation
    }
  }
  package var presentationStyle: PresentationStyle {
    get { extras.presentationStyle }
    _modify {
      let box = uniqueExtras()
      yield &box.presentationStyle
    }
  }
  package var presentationAlignment: UnitPoint? {
    get { extras.presentationAlignment }
    _modify {
      let box = uniqueExtras()
      yield &box.presentationAlignment
    }
  }
  package var presentationID: ObjectIdentifier? {
    get { extras.presentationID }
    _modify {
      let box = uniqueExtras()
      yield &box.presentationID
    }
  }
  package var presentationConfig: PresentationConfig? {
    get { extras.presentationConfig }
    _modify {
      let box = uniqueExtras()
      yield &box.presentationConfig
    }
  }
  package var popupPresentationIndex: Int? {
    get { extras.popupPresentationIndex }
    _modify {
      let box = uniqueExtras()
      yield &box.popupPresentationIndex
    }
  }
  package var popupPresentationRole: PopupPresentationRole? {
    get { extras.popupPresentationRole }
    _modify {
      let box = uniqueExtras()
      yield &box.popupPresentationRole
    }
  }
  package var popupPresentations: [PopupPresentationMetadata] {
    get { extras.popupPresentations }
    _modify {
      let box = uniqueExtras()
      yield &box.popupPresentations
    }
  }
  var pressedAction: ((Bool) -> Void)? {
    get { extras.pressedAction }
    _modify {
      let box = uniqueExtras()
      yield &box.pressedAction
    }
  }
  package var semanticBoolAction: ((Bool) -> Void)? {
    get { extras.semanticBoolAction }
    _modify {
      let box = uniqueExtras()
      yield &box.semanticBoolAction
    }
  }
  package var semanticDoubleAction: ((Double, Bool) -> Void)? {
    get { extras.semanticDoubleAction }
    _modify {
      let box = uniqueExtras()
      yield &box.semanticDoubleAction
    }
  }
  package var semanticIntAction: ((Int) -> Void)? {
    get { extras.semanticIntAction }
    _modify {
      let box = uniqueExtras()
      yield &box.semanticIntAction
    }
  }
  package var semanticIncrementAction: (() -> Void)? {
    get { extras.semanticIncrementAction }
    _modify {
      let box = uniqueExtras()
      yield &box.semanticIncrementAction
    }
  }
  package var semanticDecrementAction: (() -> Void)? {
    get { extras.semanticDecrementAction }
    _modify {
      let box = uniqueExtras()
      yield &box.semanticDecrementAction
    }
  }
  package var semanticBackAction: (() -> Void)? {
    get { extras.semanticBackAction }
    _modify {
      let box = uniqueExtras()
      yield &box.semanticBackAction
    }
  }
  package var semanticAlertActions: [() -> Void] {
    get { extras.semanticAlertActions }
    _modify {
      let box = uniqueExtras()
      yield &box.semanticAlertActions
    }
  }
  package var tabItemTitle: String? {
    get { extras.tabItemTitle }
    _modify {
      let box = uniqueExtras()
      yield &box.tabItemTitle
    }
  }
  package var tabItemIcon: String? {
    get { extras.tabItemIcon }
    _modify {
      let box = uniqueExtras()
      yield &box.tabItemIcon
    }
  }
  package var tabItemIconVector: VectorImage? {
    get { extras.tabItemIconVector }
    _modify {
      let box = uniqueExtras()
      yield &box.tabItemIconVector
    }
  }
  package var tabItemContent: AnyView? {
    get { extras.tabItemContent }
    _modify {
      let box = uniqueExtras()
      yield &box.tabItemContent
    }
  }

  package init(
    id: NodeID = NodeID(rawValue: 0),
    kind: ElementKind,
    props: NodeProps = NodeProps(),
    children: [Element] = [],
    frame: Rect = .zero,
    explicitID: AnyHashable? = nil,
    action: (() -> Void)? = nil
  ) {
    self.id = id
    self.kind = kind
    self.properties = Properties(props)
    self.children = children
    self.frame = frame
    self.explicitID = explicitID
    self.action = action
  }

  package var boundFocus: Bool? { focusAction == nil ? nil : props.focusRequested }
  public var needsNativeFocus: Bool { props.focusable || focusAction != nil }

  /// Effective silhouette corner radius for `.shadow(...)`, walking through
  /// transparent `.background`, `.overlay`, and `.frame` wrappers whose filled,
  /// stroked, or clipped shape lives on a coextensive child.
  public var shadowCornerRadius: Double {
    silhouetteCornerRadius(matching: frame) ?? props.cornerRadius
  }

  private func silhouetteCornerRadius(matching bounds: Rect) -> Double? {
    guard props.visible, props.opacity > 0,
      abs(frame.minX - bounds.minX) < 0.5,
      abs(frame.minY - bounds.minY) < 0.5,
      abs(frame.width - bounds.width) < 0.5,
      abs(frame.height - bounds.height) < 0.5
    else { return nil }
    if props.clipped { return props.cornerRadius }
    let hasFill = (props.background?.opacity ?? 0) > 0
    let hasStroke = props.borderWidth > 0 && props.borderColor.opacity > 0
    if hasFill || hasStroke { return props.cornerRadius }
    var resolved: Double?
    for child in children {
      if let candidate = child.silhouetteCornerRadius(matching: bounds) {
        resolved = resolved.map { min($0, candidate) } ?? candidate
      }
    }
    return resolved
  }

  public var acceptsPointerInput: Bool { handlesPointerInput }

  package var handlesPointerInput: Bool {
    action != nil || doubleTapAction != nil || dragAction != nil
      || highPriorityDragAction != nil || !simultaneousDragActions.isEmpty
      || hasMagnifyGesture || secondaryAction != nil || longPressAction != nil
      || dragSource != nil || !dropTargets.isEmpty
  }

  package var supportsTranslation: Bool {
    if !hasDynamicLayout { return true }
    if (kind == .presentation && children.count > 1)
      || (!children.isEmpty && layout?.translatesWithBounds == false)
      || geometrySnapshot?.dependsOnPosition == true
    {
      return false
    }
    return children.allSatisfy(\.supportsTranslation)
  }

  mutating func updateOverflow() {
    if props.clipped {
      hasOverflow = false
      return
    }
    if kind == .scroll {
      hasOverflow = true
      return
    }
    if children.isEmpty {
      hasOverflow = false
      return
    }
    let r = frame
    hasOverflow = children.contains { child in
      guard child.props.visible else { return false }
      if child.hasOverflow { return true }
      let c = child.frame
      return c.minX < r.minX || c.minY < r.minY || c.maxX > r.maxX || c.maxY > r.maxY
    }
  }

  public var isContainer: Bool {
    switch kind {
    case .container, .padding, .frame, .layer, .styledButton, .presentation, .grid, .zStack,
      .scroll, .geometry, .customLayout:
      return true
    default:
      return false
    }
  }
}
enum ElementKey: Hashable {
  case root
  case explicit(AnyHashable)
  case structural(ElementKind, Int)
}
/// Finds the previous counterpart of `children[index]`. Children of a lazy
/// stack shift positions when its window moves, so an identified child that
/// no longer sits at its old index is looked up by its explicit ID instead.
struct PreviousChildren {
  private let previous: Element?
  private var byID: [AnyHashable: Int]?

  init(_ previous: Element?) { self.previous = previous }

  mutating func match(_ child: Element, at index: Int) -> Element? {
    guard let previous else { return nil }
    let children = previous.children
    if index < children.count, children[index].explicitID == child.explicitID {
      return children[index]
    }
    guard let id = child.explicitID else {
      return index < children.count ? children[index] : nil
    }
    if byID == nil {
      var map: [AnyHashable: Int] = [:]
      map.reserveCapacity(children.count)
      for (i, old) in children.enumerated() {
        if let oldID = old.explicitID, map[oldID] == nil { map[oldID] = i }
      }
      byID = map
    }
    return byID?[id].map { children[$0] }
  }
}

extension Element {
  var hasOnlyTextContent: Bool {
    if kind == .image || kind == .path || kind == .textField || kind == .hostedView {
      return false
    }
    return children.allSatisfy(\.hasOnlyTextContent)
  }

  /// Strict text-only check for the native default-button shortcut on mobile
  /// hosts: a label that paints a card, icon or gradient must stay a styled
  /// button instead of collapsing to a native title.
  var hasOnlyTextContentForNativeButton: Bool {
    switch kind {
    case .image, .path, .shape, .gradient, .textField, .hostedView,
      .presentation, .button, .styledButton:
      return false
    case .text, .empty, .fragment, .container, .padding, .frame, .layer,
      .zStack, .grid, .scroll, .geometry, .customLayout, .virtualList, .spacer:
      return children.allSatisfy(\.hasOnlyTextContentForNativeButton)
    }
  }

  var joinedText: String {
    if kind == .text { return props.text }
    return children.map(\.joinedText).filter { !$0.isEmpty }.joined(separator: " ")
  }

  var firstNonEmptyText: String {
    if kind == .text && !props.text.isEmpty { return props.text }
    for child in children {
      let text = child.firstNonEmptyText
      if !text.isEmpty { return text }
    }
    return ""
  }

  var allNonEmptyTexts: [String] {
    var out: [String] = []
    if kind == .text, !props.text.isEmpty { out.append(props.text) }
    for child in children {
      out.append(contentsOf: child.allNonEmptyTexts)
    }
    return out
  }

  /// Marks an already-evaluated element as externally mutated so incremental
  /// normalization, environment resolution, and native coalescing do not reuse
  /// a cached snapshot from before the outer modifier ran.
  mutating func markExternallyTransformedIfEvaluated() {
    if evaluationID != 0 {
      evaluationTransformed = true
    }
  }

  /// A plain builder fragment can share the array of its children.
  var isPlainFragment: Bool {
    kind == .fragment && extras === Extras.empty
      && action == nil && hoverAction == nil && focusAction == nil
      && explicitID == nil && tagValue == nil && props == NodeProps()
  }

  /// Propagates inheritable modifier properties from an enclosing `.fragment`
  /// wrapper down onto a flattened child element.
  mutating func applyInheritedFragmentProperties(
    from source: Element,
    inheritExplicitID: Bool
  ) {
    if source.props.isListSection { props.isListSection = true }
    let sourceHasBackground = source.props.background != nil
    let sourceHasBorder = source.props.borderWidth > 0
    let sourceHasClip =
      source.props.clipped || source.props.cornerRadius > 0
      || source.clipPathBuilder != nil || source.roundedClipRadius != nil
    let sourceHasMask =
      source.props.alphaMaskGradient != nil || source.alphaMaskBuilder != nil
    let sourceHasGlass = source.props.isGlassSurface
    let sourceHasBoxChrome =
      sourceHasBackground || sourceHasBorder || sourceHasClip || sourceHasMask || sourceHasGlass

    if sourceHasBoxChrome {
      let selfHasAnyChrome =
        props.background != nil || props.borderWidth > 0 || props.cornerRadius > 0
        || props.clipped || props.isGlassSurface || props.alphaMaskGradient != nil
        || alphaMaskBuilder != nil || clipPathBuilder != nil || roundedClipRadius != nil
      let conflicts =
        (sourceHasBackground && selfHasAnyChrome)
        || (sourceHasBorder && (props.borderWidth > 0 || props.clipped))
        || (sourceHasClip
          && (props.clipped || props.cornerRadius > 0 || clipPathBuilder != nil
            || roundedClipRadius != nil))
        || (sourceHasMask && (props.alphaMaskGradient != nil || alphaMaskBuilder != nil))
      if conflicts {
        var wrapperProps = NodeProps()
        wrapperProps.background = source.props.background
        if sourceHasBorder {
          wrapperProps.borderWidth = source.props.borderWidth
          wrapperProps.borderColor = source.props.borderColor
        }
        wrapperProps.cornerRadius = source.props.cornerRadius
        wrapperProps.clipped = source.props.clipped
        wrapperProps.isGlassSurface = source.props.isGlassSurface
        wrapperProps.glassInfo = source.props.glassInfo
        wrapperProps.alphaMaskGradient = source.props.alphaMaskGradient
        wrapperProps.layoutPriority = props.layoutPriority
        wrapperProps.zIndex = props.zIndex
        var wrapper = Element(kind: .frame, props: wrapperProps, children: [self])
        wrapper.clipPathBuilder = source.clipPathBuilder
        wrapper.roundedClipRadius = source.roundedClipRadius
        wrapper.alphaMaskBuilder = source.alphaMaskBuilder
        self = wrapper
      } else {
        if let bg = source.props.background {
          props.background = bg
        }
        if sourceHasBorder {
          props.borderWidth = source.props.borderWidth
          props.borderColor = source.props.borderColor
        }
        if source.props.cornerRadius > 0 {
          props.cornerRadius = source.props.cornerRadius
        }
        if source.props.clipped {
          props.clipped = true
        }
        if let builder = source.clipPathBuilder {
          clipPathBuilder = builder
        }
        if let radius = source.roundedClipRadius {
          roundedClipRadius = radius
        }
        if sourceHasGlass {
          props.isGlassSurface = true
          props.glassInfo = source.props.glassInfo
        }
        if let grad = source.props.alphaMaskGradient {
          props.alphaMaskGradient = grad
        }
        if let builder = source.alphaMaskBuilder {
          alphaMaskBuilder = builder
        }
      }
    }
    if source.props.blurRadius > 0 {
      props.blurRadius = max(props.blurRadius, source.props.blurRadius)
    }
    if source.props.backdropBlurRadius > 0 {
      props.backdropBlurRadius = max(props.backdropBlurRadius, source.props.backdropBlurRadius)
    }
    if source.props.brightness != 0 { props.brightness += source.props.brightness }
    if source.props.contrast != 1 { props.contrast *= source.props.contrast }
    if source.props.saturation != 1 { props.saturation *= source.props.saturation }
    if source.props.compositingGroup { props.compositingGroup = true }
    // A builder fragment has no frame of its own. Resolve its anchors on
    // each layout child, including children of nested groups and ForEach.
    if !source.anchorPreferences.isEmpty {
      anchorPreferences.append(contentsOf: source.anchorPreferences)
    }
    if !source.props.ignoredSafeAreaEdges.isEmpty {
      props.ignoredSafeAreaEdges.formUnion(source.props.ignoredSafeAreaEdges)
    }
    if props.lineLimit == nil && props.minLineLimit == nil {
      if let limit = source.props.lineLimit {
        props.lineLimit = limit
      }
      if let minLimit = source.props.minLineLimit {
        props.minLineLimit = minLimit
      }
    }
    if props.lineSpacing == 0, source.props.lineSpacing != 0 {
      props.lineSpacing = source.props.lineSpacing
    }
    if props.foreground == nil, let fg = source.props.foreground {
      props.foreground = fg
    }
    if props.font == nil, let font = source.props.font {
      props.font = font
    }
    if props.truncationMode == .tail, source.props.truncationMode != .tail {
      props.truncationMode = source.props.truncationMode
    }
    if source.props.opacity != 1 { props.opacity *= source.props.opacity }
    if !source.props.visible { props.visible = false }
    if source.props.accessibilityHidden { props.accessibilityHidden = true }
    if props.disabledOverride == nil, let disabled = source.props.disabledOverride {
      props.disabledOverride = disabled
    }
    if props.colorSchemeOverride == nil, let scheme = source.props.colorSchemeOverride {
      props.colorSchemeOverride = scheme
    }
    if source.props.fixedWidth { props.fixedWidth = true }
    if source.props.fixedHeight { props.fixedHeight = true }
    if props.gridColumnSpan <= 1, source.props.gridColumnSpan > 1 {
      props.gridColumnSpan = source.props.gridColumnSpan
    }
    if !source.props.gridUnsizedAxes.isEmpty {
      props.gridUnsizedAxes.formUnion(source.props.gridUnsizedAxes)
    }
    if props.gridColumnAlignment == nil, let align = source.props.gridColumnAlignment {
      props.gridColumnAlignment = align
      props.horizontalAlignment = align
    }
    if source.props.presentationBackgroundEnabled {
      props.presentationBackgroundEnabled = true
    }
    if props.presentationBackground == nil, let bg = source.props.presentationBackground {
      props.presentationBackground = bg
    }
    if let outerHover = source.hoverAction {
      if let innerHover = hoverAction {
        hoverAction = { hovered in
          innerHover(hovered)
          outerHover(hovered)
        }
      } else {
        hoverAction = outerHover
      }
    }
    if !source.layoutValues.isEmpty {
      layoutValues.merge(source.layoutValues) { _, outer in outer }
    }
    if props.layoutPriority == 0, source.props.layoutPriority != 0 {
      props.layoutPriority = source.props.layoutPriority
    }
    if props.zIndex == 0, source.props.zIndex != 0 {
      props.zIndex = source.props.zIndex
    }
    if source.props.offsetX != 0 { props.offsetX += source.props.offsetX }
    if source.props.offsetY != 0 { props.offsetY += source.props.offsetY }
    if source.props.rotation != 0 { props.rotation += source.props.rotation }
    if source.props.scaleX != 1 { props.scaleX *= source.props.scaleX }
    if source.props.scaleY != 1 { props.scaleY *= source.props.scaleY }
    if !source.props.shadows.isEmpty {
      props.shadows.append(contentsOf: source.props.shadows)
    }
    if props.transition == nil, let transition = source.props.transition {
      props.transition = transition
    }
    if props.hitRadius == 0, source.props.hitRadius != 0 {
      props.hitRadius = source.props.hitRadius
    }
    if !source.props.hitTesting { props.hitTesting = false }
    if props.help.isEmpty, !source.props.help.isEmpty {
      props.help = source.props.help
    }
    if props.accessibilityLabel.isEmpty, !source.props.accessibilityLabel.isEmpty {
      props.accessibilityLabel = source.props.accessibilityLabel
    }
    if props.accessibilityValue.isEmpty, !source.props.accessibilityValue.isEmpty {
      props.accessibilityValue = source.props.accessibilityValue
    }
    if props.accessibilityIdentifier.isEmpty, !source.props.accessibilityIdentifier.isEmpty {
      props.accessibilityIdentifier = source.props.accessibilityIdentifier
    }
    if source.props.accessibilityTraits != 0 {
      props.accessibilityTraits |= source.props.accessibilityTraits
    }
    if source.props.focusable { props.focusable = true }
    if source.props.focusRequested { props.focusRequested = true }
    if source.props.activatesOnPress { props.activatesOnPress = true }
    if props.keyboardShortcut == nil, let shortcut = source.props.keyboardShortcut {
      props.keyboardShortcut = shortcut
    }
    if props.animation == nil, let animation = source.props.animation {
      props.animation = animation
    }
    if source.props.animationDisabled { props.animationDisabled = true }
    if props.animationPass == 0, source.props.animationPass != 0 {
      props.animationPass = source.props.animationPass
    }
    if action == nil, let outerAction = source.action { action = outerAction }
    if highPriorityAction == nil, let outerHigh = source.highPriorityAction {
      highPriorityAction = outerHigh
    }
    if !source.simultaneousActions.isEmpty {
      simultaneousActions.append(contentsOf: source.simultaneousActions)
    }
    if tapLocationAction == nil, let outerTapLoc = source.tapLocationAction {
      tapLocationAction = outerTapLoc
    }
    if doubleTapAction == nil, let outerDouble = source.doubleTapAction {
      doubleTapAction = outerDouble
    }
    if doubleTapLocationAction == nil, let outerDoubleLoc = source.doubleTapLocationAction {
      doubleTapLocationAction = outerDoubleLoc
    }
    if continuousHoverAction == nil, let outerContHover = source.continuousHoverAction {
      continuousHoverAction = outerContHover
      continuousHoverGlobal = source.continuousHoverGlobal
    }
    if secondaryAction == nil, let outerSecondary = source.secondaryAction {
      secondaryAction = outerSecondary
    }
    if dragAction == nil, let outerDrag = source.dragAction {
      dragAction = outerDrag
      dragMinimumDistance = source.dragMinimumDistance
      dragUsesGlobalCoordinates = source.dragUsesGlobalCoordinates
      dragNamedCoordinateSpace = source.dragNamedCoordinateSpace
    }
    if highPriorityDragAction == nil, let outerHighDrag = source.highPriorityDragAction {
      highPriorityDragAction = outerHighDrag
      highPriorityDragMinimumDistance = source.highPriorityDragMinimumDistance
      highPriorityDragUsesGlobalCoordinates = source.highPriorityDragUsesGlobalCoordinates
      highPriorityDragNamedCoordinateSpace = source.highPriorityDragNamedCoordinateSpace
    }
    if !source.simultaneousDragActions.isEmpty {
      simultaneousDragActions.append(contentsOf: source.simultaneousDragActions)
      simultaneousDragUsesGlobalCoordinates.append(
        contentsOf: source.simultaneousDragUsesGlobalCoordinates)
      simultaneousDragNamedCoordinateSpaces.append(
        contentsOf: source.simultaneousDragNamedCoordinateSpaces)
    }
    if dragSource == nil, let outerDragSource = source.dragSource {
      dragSource = outerDragSource
    }
    if !source.dropTargets.isEmpty {
      dropTargets.append(contentsOf: source.dropTargets)
    }
    if let outerDragSession = source.dragSessionUpdatedAction {
      if let innerDragSession = dragSessionUpdatedAction {
        dragSessionUpdatedAction = { session in
          innerDragSession(session)
          outerDragSession(session)
        }
      } else {
        dragSessionUpdatedAction = outerDragSession
      }
    }
    if let outerDropSession = source.dropSessionUpdatedAction {
      if let innerDropSession = dropSessionUpdatedAction {
        dropSessionUpdatedAction = { session in
          innerDropSession(session)
          outerDropSession(session)
        }
      } else {
        dropSessionUpdatedAction = outerDropSession
      }
    }
    if longPressAction == nil, let outerLongPress = source.longPressAction {
      longPressAction = outerLongPress
    }
    if pressedAction == nil, let outerPressed = source.pressedAction {
      pressedAction = outerPressed
    }
    if focusAction == nil, let outerFocus = source.focusAction {
      focusAction = outerFocus
    }
    if let outerKey = source.keyAction {
      if let innerKey = keyAction {
        keyAction = { press in
          if innerKey(press) == .handled { return .handled }
          return outerKey(press)
        }
      } else {
        keyAction = outerKey
      }
    }
    if submitAction == nil, let outerSubmit = source.submitAction {
      submitAction = outerSubmit
    }
    if !source.scrollGeometryHandlers.isEmpty {
      scrollGeometryHandlers.append(contentsOf: source.scrollGeometryHandlers)
    }
    if !source.scrollPhaseHandlers.isEmpty {
      scrollPhaseHandlers.append(contentsOf: source.scrollPhaseHandlers)
    }
    if !source.geometryChangeHandlers.isEmpty {
      geometryChangeHandlers.append(contentsOf: source.geometryChangeHandlers)
    }
    if inheritExplicitID, explicitID == nil {
      explicitID = source.explicitID
    }
    if tagValue == nil, let tag = source.tagValue {
      tagValue = tag
    }
  }
}

@inline(__always)
private func canReuseNormalized(_ element: Element, _ previous: Element) -> Bool {
  !element.evaluationTransformed && !previous.evaluationTransformed
    && element.evaluationID != 0
    && element.evaluationID == previous.evaluationID
    && element.evaluationRevision == previous.evaluationRevision
    && ((element.rowIdentity != 0 && element.rowIdentity == previous.rowIdentity)
      || element.explicitID == previous.explicitID)
    && element.kind == previous.kind
    && element.matchesNormalizationMetadata(previous)
}

extension Element {
  // A rebuilt parent can force the builders of an unchanged stack of labels.
  // Keep evaluating them for their dependencies, then compare only inert data.
  private var isStaticInput: Bool {
    extras === Extras.empty && action == nil && !evaluationTransformed
      && !hasDynamicLayout && !hasPreferences && !hasLazyCache
      && !props.isLazyContainer && !props.isLazyPlaceholder && props.semanticControl == nil
      && props.foreground?.isDynamic != true && props.background?.isDynamic != true
      && !props.borderColor.isDynamic && props.presentationBackground == nil
      && props.shadows.isEmpty && props.textRuns.isEmpty
      && props.gradient == nil && props.alphaMaskGradient == nil
      && props.animation == nil && props.animationPass == 0 && !props.animationDisabled
      && props.transition == nil && props.scrollTargetBox == nil
  }

  private func sameStaticInput(as old: Element) -> Bool {
    evaluationID == old.evaluationID && (evaluationID != 0 || kind == .text) && kind == old.kind
      && children.count == old.children.count
      && ((rowIdentity != 0 && rowIdentity == old.rowIdentity) || explicitID == old.explicitID)
      && isStaticInput && old.isStaticInput && props == old.props
  }

  private func sameLabel(as old: Element) -> Bool {
    switch kind {
    case .text:
      return children.isEmpty && props.text == old.props.text && sameStaticInput(as: old)
    case .padding, .frame:
      return children.count == 1 && sameStaticInput(as: old)
        && children[0].sameLabel(as: old.children[0])
    default:
      return false
    }
  }

  func sameLabels(as old: Element) -> Bool {
    guard let first = children.first, children.count == old.children.count,
      first.evaluationRevision != old.children[0].evaluationRevision,
      first.sameLabel(as: old.children[0]), sameStaticInput(as: old)
    else { return false }
    return children.indices.dropFirst().allSatisfy { children[$0].sameLabel(as: old.children[$0]) }
  }
}

func normalize(_ element: Element, previous: Element? = nil) -> Element {
  if let previous, canReuseNormalized(element, previous) { return previous }
  var result = element
  var counterparts = PreviousChildren(previous)
  if element.kind == .layer {
    result.children = element.children.enumerated().map { index, child in
      if index == 1, child.kind == .fragment {
        // An `.overlay` / `.background` ViewBuilder with multiple siblings (e.g. `ForEach`)
        // stacks them on the Z axis, not vertically like a top-level fragment.
        var flat: [Element] = []
        for (ci, sub) in child.children.enumerated() {
          let norm = normalize(sub, previous: counterparts.match(sub, at: ci))
          switch norm.kind {
          case .fragment:
            for var nested in norm.children {
              nested.applyInheritedFragmentProperties(from: norm, inheritExplicitID: false)
              flat.append(nested)
            }
          case .empty: break
          default: flat.append(norm)
          }
        }
        if flat.isEmpty { return Element(kind: .empty) }
        if flat.count == 1 {
          var single = flat[0]
          single.applyInheritedFragmentProperties(from: child, inheritExplicitID: true)
          return single
        }
        var zp = child.props
        zp.alignment = element.props.alignment
        return Element(kind: .zStack, props: zp, children: flat)
      }
      return normalize(child, previous: counterparts.match(child, at: index))
    }
    return result
  }
  if result.children.isEmpty && element.kind != .fragment { return result }
  // Already-flat siblings need no normalization. Keep the builder's
  // buffer, even if some children contain further ordinary containers.
  // Only descend into branches that could contain a fragment or empty view.
  if element.kind != .fragment,
    element.children.allSatisfy({ $0.kind != .fragment && $0.kind != .empty })
  {
    for index in element.children.indices where !element.children[index].children.isEmpty {
      let child = element.children[index]
      if child.children.allSatisfy({
        $0.children.isEmpty && $0.kind != .fragment && $0.kind != .empty
      }) { continue }
      result.children[index] = normalize(child, previous: counterparts.match(child, at: index))
    }
    return result
  }
  var children: [Element] = []
  children.reserveCapacity(element.children.count)
  for child in element.children {
    if child.kind == .fragment, child.evaluationID == 0, !child.evaluationTransformed,
      child.preferences.isEmpty, child.anchorPreferences.isEmpty,
      child.preferenceTransforms.isEmpty, child.preferenceAction == nil
    {
      let inheritID = child.children.count == 1
      for sub in child.children {
        let normalized = normalize(sub, previous: counterparts.match(sub, at: children.count))
        switch normalized.kind {
        case .fragment:
          let nestedInheritID = inheritID && normalized.children.count == 1
          for var nested in normalized.children {
            nested.applyInheritedFragmentProperties(
              from: normalized, inheritExplicitID: nestedInheritID)
            nested.applyInheritedFragmentProperties(
              from: child, inheritExplicitID: nestedInheritID)
            children.append(nested)
          }
        case .empty: break
        default:
          var adjusted = normalized
          adjusted.applyInheritedFragmentProperties(from: child, inheritExplicitID: inheritID)
          children.append(adjusted)
        }
      }
      continue
    }
    let normalized = normalize(child, previous: counterparts.match(child, at: children.count))
    switch normalized.kind {
    case .fragment:
      let inheritID = normalized.children.count == 1
      for var nested in normalized.children {
        nested.applyInheritedFragmentProperties(from: normalized, inheritExplicitID: inheritID)
        children.append(nested)
      }
    case .empty: break
    default: children.append(normalized)
    }
  }
  result.children = children
  if result.kind == .fragment {
    switch result.children.count {
    case 0:
      return Element(kind: .empty)
    case 1:
      var single = result.children[0]
      single.applyInheritedFragmentProperties(from: result, inheritExplicitID: true)
      for (k, v) in result.preferences {
        if let existing = single.preferences[k] {
          single.preferences[k] = PreferenceValue(value: v.reduce(existing.value, v.value), reduce: v.reduce)
        } else {
          single.preferences[k] = v
        }
      }
      single.preferenceTransforms.append(contentsOf: result.preferenceTransforms)
      if let outerAction = result.preferenceAction {
        let innerAction = single.preferenceAction
        single.preferenceAction = { values in
          innerAction?(values)
          outerAction(values)
        }
      }
      return single
    default:
      var props = result.props
      props.spacing = 0
      var box = Element(kind: .container(.vertical), props: props, children: result.children)
      box.preferences = result.preferences
      box.anchorPreferences = result.anchorPreferences
      box.preferenceTransforms = result.preferenceTransforms
      box.preferenceAction = result.preferenceAction
      return box
    }
  }
  return result
}
func assignKeys(_ element: inout Element, index: Int = 0) {
  let reused = element.reusesLayout && element.id.rawValue != 0
  switch element.key {
  case .explicit:
    if reused { return }
  case .structural(let kind, let position) where reused && position == index && kind == element.kind:
    return
  default:
    element.key = .structural(element.kind, index)
  }
  for childIndex in element.children.indices {
    assignKeys(&element.children[childIndex], index: childIndex)
  }
}
func resolveEnvironment(
  _ element: inout Element,
  colorScheme: ColorScheme = EnvironmentValues.current.colorScheme,
  inheritedForeground: Color? = nil,
  inheritedDisabled: Bool = false,
  inheritedOpacity: Double = 1,
  inheritedBlurRadius: Double = 0,
  inheritedVisible: Bool = true,
  inheritedLineLimit: Int? = nil,
  inheritedLineSpacing: Double = 0,
  previous: Element? = nil,
  previousInput: Element? = nil,
  inheritedHitTesting: Bool = true,
  inheritedMinLineLimit: Int? = nil
) {
  // Capture this on the resolved copy, before dynamic providers are replaced
  // by their current values. The input box must still match on a later pass.
  element.staticTextInput = element.kind == .text && element.children.isEmpty
    && element.props.animationPass == 0 && element.props.animation == nil
    && !element.props.animationDisabled && element.props.textRuns.isEmpty
    && element.props.gradient == nil && element.props.alphaMaskGradient == nil
    && element.props.shadows.isEmpty && element.props.foreground?.isDynamic != true
    && element.props.background?.isDynamic != true && !element.props.borderColor.isDynamic
  let effectiveScheme = element.props.colorSchemeOverride ?? colorScheme
  let baseInheritedForeground: Color?
  if let overrideScheme = element.props.colorSchemeOverride {
    baseInheritedForeground = overrideScheme == .dark ? Color.primary.resolved(in: .dark) : nil
  } else {
    baseInheritedForeground =
      inheritedForeground ?? (effectiveScheme == .dark ? Color.primary.resolved(in: .dark) : nil)
  }
  // Resolve the desktop default only on text leaves, after explicit and
  // inherited styles. Otherwise a nil light-mode label uses the host theme.
  let defaultText: Color? =
    element.kind == .text && EnvironmentValues.current.drawsDesktopControls ? .primary : nil
  let foreground = (element.props.foreground ?? baseInheritedForeground ?? defaultText)?
    .resolved(in: effectiveScheme)
  let disabled = element.props.disabledOverride ?? inheritedDisabled

  // Resolving into a retained tree must not force a copy of the property
  // storage for already resolved colors and default inherited values.
  if element.props.foreground != foreground { element.props.foreground = foreground }
  if element.kind == .text, EnvironmentValues.current.usesConfiguredIOS27Appearance {
    let resolvedFont = (element.props.font ?? .body).resolved(for: EnvironmentValues.current)
    if element.props.font != resolvedFont {
      element.props.font = resolvedFont
    }
  }
  if !element.props.textRuns.isEmpty {
    for i in element.props.textRuns.indices {
      if let fg = element.props.textRuns[i].foreground {
        element.props.textRuns[i].foreground = fg.resolved(in: effectiveScheme)
      }
      if let bg = element.props.textRuns[i].background {
        element.props.textRuns[i].background = bg.resolved(in: effectiveScheme)
      }
    }
  }
  if let background = element.props.background {
    let resolved = background.resolved(in: effectiveScheme)
    if resolved != background { element.props.background = resolved }
  }
  let border = element.props.borderColor.resolved(in: effectiveScheme)
  if element.props.borderColor != border { element.props.borderColor = border }
  if let grad = element.props.gradient {
    element.props.gradient = grad.mappingColors { $0.resolved(in: effectiveScheme) }
  }
  if let maskGrad = element.props.alphaMaskGradient {
    element.props.alphaMaskGradient = maskGrad.mappingColors { $0.resolved(in: effectiveScheme) }
  }
  if !element.props.shadows.isEmpty {
    element.props.shadows = element.props.shadows.map {
      Shadow(
        color: $0.color.resolved(in: effectiveScheme),
        radius: $0.radius,
        x: $0.x,
        y: $0.y
      )
    }
  }
  if element.props.enabled == disabled { element.props.enabled = !disabled }
  if !inheritedVisible && element.props.visible { element.props.visible = false }
  // A container's `.allowsHitTesting(false)` disables the whole subtree, not
  // just the container node; native hosts emit clickable areas per element.
  #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
  // A container's `.allowsHitTesting(false)` disables the whole subtree on
  // native mobile hosts, which emit clickable areas per element.
  element.props.hitTesting = element.props.hitTesting && inheritedHitTesting
  #endif
  if inheritedOpacity != 1 { element.props.opacity *= inheritedOpacity }
  if inheritedBlurRadius > element.props.blurRadius { element.props.blurRadius = inheritedBlurRadius }
  let hasExplicitLineLimit = element.props.lineLimit != nil || element.props.minLineLimit != nil
  if !hasExplicitLineLimit {
    if let inheritedLineLimit {
      element.props.lineLimit = inheritedLineLimit
    }
    if let inheritedMinLineLimit {
      element.props.minLineLimit = inheritedMinLineLimit
    }
  }
  if element.props.lineSpacing == 0 && inheritedLineSpacing != 0 {
    element.props.lineSpacing = inheritedLineSpacing
  }

  element.resolvedColorScheme = effectiveScheme

  if let previous, !element.evaluationTransformed, !previous.evaluationTransformed,
    element.scrollTarget == nil,
    element.evaluationID != 0,
    element.evaluationID == previous.evaluationID,
    element.evaluationRevision == previous.evaluationRevision,
    element.explicitID == previous.explicitID,
    element.tagValue == previous.tagValue,
    previous.resolvedColorScheme == effectiveScheme,
    !previous.hasPresentation, !previous.hasLayoutAnimation, !previous.hasScopedAnimation
  {
    let propsMatch: Bool
    if element.props.animation == nil && previous.props.animation == nil
      && !element.props.animationDisabled && !previous.props.animationDisabled
      && element.props.animationPass == previous.props.animationPass
      && element.props.renderedText == previous.props.renderedText
    {
      propsMatch = (previous.props == element.props)
    } else {
      var oldProps = previous.props
      oldProps.renderedText = element.props.renderedText
      oldProps.animation = nil
      oldProps.animationDisabled = false
      oldProps.animationPass = 0
      var candidateProps = element.props
      if candidateProps.animationPass != AnimationContext.renderPass {
        candidateProps.animation = nil
        candidateProps.animationDisabled = false
        candidateProps.animationPass = 0
      }
      propsMatch = (oldProps == candidateProps)
    }
    if propsMatch {
      let staticInput = element.staticTextInput
      element = previous
      element.staticTextInput = staticInput
      if element.props.animation != nil || element.props.animationDisabled || element.props.animationPass != 0 {
        element.props.animation = nil
        element.props.animationDisabled = false
        element.props.animationPass = 0
      }
      element.reusesLayout = true
      return
    }
  }

  var hasPresentation = element.kind == .presentation && element.children.count > 1
  var hasHorizontalGuides = !element.horizontalGuides.isEmpty
  var schemeOverride = element.props.colorSchemeOverride
  guard !element.children.isEmpty else {
    element.hasPresentation = hasPresentation
    element.hasHorizontalGuides = hasHorizontalGuides
    element.subtreeColorSchemeOverride = schemeOverride
    return
  }
  var counterparts = PreviousChildren(previous)
  let inputs = previousInput?.children ?? []
  // Only a clean text child can use the mounted buffer. Wrapper-only
  // branches can keep their own storage and simply descend in place.
  let mayReuseText = element.children.count == inputs.count
    && element.children.contains { $0.kind == .text }
  let aligned = mayReuseText && previous.map {
    $0.children.count == inputs.count && $0.resolvedColorScheme == effectiveScheme
      && $0.props.foreground == foreground && $0.props.enabled == !disabled
      && $0.props.opacity == element.props.opacity && $0.props.blurRadius == element.props.blurRadius
      && $0.props.visible == element.props.visible && $0.props.lineLimit == element.props.lineLimit
      && $0.props.minLineLimit == element.props.minLineLimit
      && $0.props.lineSpacing == element.props.lineSpacing && !$0.hasLayoutAnimation
  } ?? false
  // Work from the mounted buffer when the scopes align. A clean sibling
  // then requires no mutation (and no repeated release/retain of its payload).
  let reuseBuffer = aligned
  let source = reuseBuffer ? element.children : []
  if reuseBuffer { element.children = previous?.children ?? [] }
  for index in element.children.indices {
    // Only earlier indices have been changed. Read the old child from
    // the working array to avoid scanning a second copy of the mounted tree.
    if reuseBuffer, Element.canReuseText(source, inputs: inputs, mounted: element.children, at: index) {
      if !element.children[index].reusesLayout { element.children[index].reusesLayout = true }
    } else {
      if reuseBuffer { element.children[index] = source[index] }
      let counterpart = counterparts.match(element.children[index], at: index)
      resolveEnvironment(
        &element.children[index],
        colorScheme: effectiveScheme,
        inheritedForeground: foreground,
        inheritedDisabled: disabled,
        inheritedOpacity: element.props.opacity,
        inheritedBlurRadius: element.props.blurRadius,
        inheritedVisible: element.props.visible,
        inheritedLineLimit: element.props.lineLimit,
        inheritedLineSpacing: element.props.lineSpacing,
        previous: counterpart,
        previousInput: index < inputs.count ? inputs[index] : nil,
        inheritedHitTesting: element.props.hitTesting,
        inheritedMinLineLimit: element.props.minLineLimit
      )
    }
    if element.children[index].hasPresentation {
      hasPresentation = true
    }
    if element.children[index].hasHorizontalGuides {
      hasHorizontalGuides = true
    }
    if schemeOverride == nil, let childScheme = element.children[index].subtreeColorSchemeOverride {
      schemeOverride = childScheme
    }
  }
  element.hasPresentation = hasPresentation
  element.hasHorizontalGuides = hasHorizontalGuides
  element.subtreeColorSchemeOverride = schemeOverride
}
