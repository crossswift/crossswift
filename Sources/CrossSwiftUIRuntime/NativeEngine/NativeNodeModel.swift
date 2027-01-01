/// Compact 32-bit handle for a retained native control node.
///
/// IDs are stable across updates and reused across recycled virtual-list rows
/// when the row view structure matches.
public struct NativeNodeID: Hashable, Comparable, Sendable, CustomStringConvertible {
  public let rawValue: UInt32

  public init(rawValue: UInt32) {
    self.rawValue = rawValue
  }

  public static func < (lhs: NativeNodeID, rhs: NativeNodeID) -> Bool {
    lhs.rawValue < rhs.rawValue
  }

  public var description: String { "N#\(rawValue)" }
}

/// Platform-neutral native control archetype mapped 1:1 to WinUI 3 / GTK 4 widgets.
public enum NativeNodeKind: UInt8, Hashable, Sendable, CustomStringConvertible {
  case container = 0
  case vStack = 1
  case hStack = 2
  case zStack = 3
  case spacer = 4
  case scrollView = 5
  case virtualList = 6
  case text = 7
  case button = 8
  case textField = 9
  case toggle = 10
  case slider = 11
  case progress = 12
  case image = 13
  case shape = 14
  case hostedView = 15
  case checkbox = 16
  case picker = 17
  case path = 18
  case gradient = 19
  case grid = 20

  public var description: String {
    switch self {
    case .container: return "Container"
    case .vStack: return "VStack"
    case .hStack: return "HStack"
    case .zStack: return "ZStack"
    case .spacer: return "Spacer"
    case .scrollView: return "ScrollView"
    case .virtualList: return "VirtualList"
    case .text: return "Text"
    case .button: return "Button"
    case .textField: return "TextField"
    case .toggle: return "Toggle"
    case .slider: return "Slider"
    case .progress: return "Progress"
    case .image: return "Image"
    case .shape: return "Shape"
    case .hostedView: return "HostedView"
    case .checkbox: return "Checkbox"
    case .picker: return "Picker"
    case .path: return "Path"
    case .gradient: return "Gradient"
    case .grid: return "Grid"
    }
  }
}

/// Bitmask of mutated fields on `NativeNodeProps`, so native hosts touch only
/// the native properties that actually changed.
public struct NativePropFields: OptionSet, Hashable, Sendable {
  public let rawValue: UInt64

  public init(rawValue: UInt64) {
    self.rawValue = rawValue
  }

  public static let text = NativePropFields(rawValue: 1 << 0)
  public static let placeholder = NativePropFields(rawValue: 1 << 1)
  public static let font = NativePropFields(rawValue: 1 << 2)
  public static let foreground = NativePropFields(rawValue: 1 << 3)
  public static let background = NativePropFields(rawValue: 1 << 4)
  public static let border = NativePropFields(rawValue: 1 << 5)
  public static let cornerRadius = NativePropFields(rawValue: 1 << 6)
  public static let opacity = NativePropFields(rawValue: 1 << 7)
  public static let visibility = NativePropFields(rawValue: 1 << 8)
  public static let enabled = NativePropFields(rawValue: 1 << 9)
  public static let layout = NativePropFields(rawValue: 1 << 10)
  public static let scroll = NativePropFields(rawValue: 1 << 11)
  public static let controlValue = NativePropFields(rawValue: 1 << 12)
  public static let image = NativePropFields(rawValue: 1 << 13)
  public static let shadow = NativePropFields(rawValue: 1 << 14)
  public static let clip = NativePropFields(rawValue: 1 << 15)
  public static let accessibility = NativePropFields(rawValue: 1 << 16)
  public static let interaction = NativePropFields(rawValue: 1 << 17)
  public static let virtualList = NativePropFields(rawValue: 1 << 18)
  public static let colorScheme = NativePropFields(rawValue: 1 << 19)
  public static let textFieldFlags = NativePropFields(rawValue: 1 << 20)
  public static let pickerItems = NativePropFields(rawValue: 1 << 21)
  public static let gradient = NativePropFields(rawValue: 1 << 22)
  public static let path = NativePropFields(rawValue: 1 << 23)
  public static let alphaMask = NativePropFields(rawValue: 1 << 24)
  public static let glass = NativePropFields(rawValue: 1 << 25)
  public static let popup = NativePropFields(rawValue: 1 << 26)

  public static let all = NativePropFields(rawValue: (1 << 27) - 1)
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

/// Visual, content, control, and interaction property bag for a single retained
/// native node positioned by ``LayoutEngine``.
public struct NativeNodeProps: Equatable {
  // Text & input
  public var text: String = ""
  public var textRuns: [NativeTextRun] = []
  public var placeholder: String = ""
  public var font: Font? = nil
  public var textAlignment: TextAlignment = .leading
  public var truncationMode: Text.TruncationMode = .tail
  public var lineLimit: Int? = nil
  public var lineSpacing: Double = 0
  public var tracking: Double = 0
  public var underline: Bool = false
  public var strikethrough: Bool = false
  public var fixedWidth: Bool = false
  package var isMixedSizeBaselineText: Bool = false
  package var composedTextRole: ComposedTextRole = .none
  public var multiline: Bool = false
  public var secure: Bool = false
  public var plainTextField: Bool = false
  // Both plain and composed fields have a borderless native editor.
  package var hasDesktopFieldChrome = false
  public var focusRequested: Bool = false
  public var focusable: Bool = false
  public var isStyledButton: Bool = false
  public var keyboardShortcut: KeyboardShortcut? = nil

  // Colors & visual chrome
  public var foreground: Color? = nil
  public var background: Color? = nil
  public var borderColor: Color? = nil
  public var borderWidth: Double = 0
  public var cornerRadius: Double = 0
  public var opacity: Double = 1
  public var visible: Bool = true
  public var enabled: Bool = true
  public var hitTesting: Bool = true
  public var clipped: Bool = false
  public var shadowColor: Color? = nil
  public var shadowRadius: Double = 0
  public var shadowOffsetX: Double = 0
  public var shadowOffsetY: Double = 0
  public var colorSchemeOverride: ColorScheme? = nil
  public var isGlassSurface: Bool = false
  public var alphaMaskGradient: LinearGradient.Data? = nil

  // Visual transforms (frames are positioned exclusively by LayoutEngine via batchSetFrames)
  public var scaleX: Double = 1
  public var scaleY: Double = 1
  public var rotationDegrees: Double = 0

  // Anchored popup overlay positioning (0=modal/none, 1=popover, 2=menu, 3=contextMenu)
  public var popupAnchorID: NativeNodeID? = nil
  public var popupStyle: Int = 0
  /// 0=top, 1=bottom, 2=leading, 3=trailing
  public var popupEdge: Int = 0
  public var popupPointX: Double = 0
  public var popupPointY: Double = 0
  public var hasPopupPoint: Bool = false

  // Scroll
  public var scrollAxes: Axis.Set = .vertical
  public var showsScrollIndicators: Bool = true
  public var scrollContentInsets: EdgeInsets = .zero
  public var hasScrollGeometryHandler: Bool = false

  // Semantic controls
  public var boolValue: Bool = false
  public var doubleValue: Double = 0
  public var minValue: Double = 0
  public var maxValue: Double = 1
  public var stepValue: Double = 0
  public var isIndeterminate: Bool = false
  public var pickerItems: [String] = []
  public var selectedIndex: Int = -1

  // Image, Gradient & Vector Path
  public var imagePath: String = ""
  public var imageData: Data? = nil
  public var aspectFit: Bool = false
  public var gradient: LinearGradient.Data? = nil
  public var pathCommands: [Double] = []
  package var shapeDrawing = ShapeDrawing()
  /// 0 = EvenOdd (default for compound SF symbols), 1 = NonZero (unions/silhouettes).
  public var pathFillRule: Int = 0

  // Virtual list
  public var virtualListCount: Int = 0
  public var virtualListAxis: Axis = .vertical
  public var virtualListSpacing: Double = 0
  public var virtualListGridLanes: Int = 0
  public var virtualListGridMinItemExtent: Double = 0
  public var virtualListRevision: UInt64 = 0

  // Accessibility & interaction flags
  public var accessibilityLabel: String = ""
  public var tooltip: String = ""
  public var hasTapAction: Bool = false
  public var hasDoubleTapAction: Bool = false
  public var hasHoverAction: Bool = false
  public var hasSecondaryAction: Bool = false
  public var hasDragAction: Bool = false
  public var hasDragSource: Bool = false
  public var hasDropTarget: Bool = false
  public var hasTextAction: Bool = false
  public var hasBoolAction: Bool = false
  public var hasDoubleAction: Bool = false
  public var hasIntAction: Bool = false
  public var activatesOnPress: Bool = false

  public init() {}

  /// Computes the exact set of property groups that differ from `other`.
  public func changedFields(from other: NativeNodeProps) -> NativePropFields {
    if self == other { return [] }
    var mask: NativePropFields = []
    if text != other.text || textRuns != other.textRuns || lineLimit != other.lineLimit
      || textAlignment != other.textAlignment || truncationMode != other.truncationMode
      || lineSpacing != other.lineSpacing
      || tracking != other.tracking || underline != other.underline
      || strikethrough != other.strikethrough || fixedWidth != other.fixedWidth
      || isMixedSizeBaselineText != other.isMixedSizeBaselineText
      || composedTextRole != other.composedTextRole
    {
      mask.insert(.text)
    }
    if placeholder != other.placeholder {
      mask.insert(.placeholder)
    }
    if font != other.font {
      mask.insert(.font)
    }
    if foreground != other.foreground {
      mask.insert(.foreground)
    }
    if background != other.background {
      mask.insert(.background)
    }
    if borderColor != other.borderColor || borderWidth != other.borderWidth {
      mask.insert(.border)
    }
    if cornerRadius != other.cornerRadius {
      mask.insert(.cornerRadius)
    }
    if opacity != other.opacity {
      mask.insert(.opacity)
    }
    if visible != other.visible {
      mask.insert(.visibility)
    }
    if enabled != other.enabled || hitTesting != other.hitTesting {
      mask.insert(.enabled)
    }
    if scaleX != other.scaleX
      || scaleY != other.scaleY
      || rotationDegrees != other.rotationDegrees
      || isStyledButton != other.isStyledButton
    {
      mask.insert(.layout)
    }
    if popupAnchorID != other.popupAnchorID
      || popupStyle != other.popupStyle
      || popupEdge != other.popupEdge
      || popupPointX != other.popupPointX
      || popupPointY != other.popupPointY
      || hasPopupPoint != other.hasPopupPoint
    {
      mask.insert(.popup)
    }
    if scrollAxes != other.scrollAxes
      || showsScrollIndicators != other.showsScrollIndicators
      || scrollContentInsets != other.scrollContentInsets
      || hasScrollGeometryHandler != other.hasScrollGeometryHandler
    {
      mask.insert(.scroll)
    }
    if boolValue != other.boolValue || doubleValue != other.doubleValue
      || minValue != other.minValue || maxValue != other.maxValue
      || stepValue != other.stepValue || isIndeterminate != other.isIndeterminate
    {
      mask.insert(.controlValue)
    }
    if imagePath != other.imagePath || imageData != other.imageData || aspectFit != other.aspectFit {
      mask.insert(.image)
    }
    if shadowColor != other.shadowColor || shadowRadius != other.shadowRadius
      || shadowOffsetX != other.shadowOffsetX || shadowOffsetY != other.shadowOffsetY
    {
      mask.insert(.shadow)
    }
    if clipped != other.clipped {
      mask.insert(.clip)
    }
    if accessibilityLabel != other.accessibilityLabel || tooltip != other.tooltip {
      mask.insert(.accessibility)
    }
    if hasTapAction != other.hasTapAction || hasDoubleTapAction != other.hasDoubleTapAction
      || hasHoverAction != other.hasHoverAction
      || hasSecondaryAction != other.hasSecondaryAction || hasDragAction != other.hasDragAction
      || hasDragSource != other.hasDragSource || hasDropTarget != other.hasDropTarget
      || hasTextAction != other.hasTextAction || hasBoolAction != other.hasBoolAction
      || hasDoubleAction != other.hasDoubleAction || hasIntAction != other.hasIntAction
      || focusable != other.focusable || activatesOnPress != other.activatesOnPress
    {
      mask.insert(.interaction)
    }
    if virtualListCount != other.virtualListCount
      || virtualListAxis != other.virtualListAxis
      || virtualListSpacing != other.virtualListSpacing
      || virtualListGridLanes != other.virtualListGridLanes
      || virtualListGridMinItemExtent != other.virtualListGridMinItemExtent
    {
      mask.insert(.virtualList)
    }
    if colorSchemeOverride != other.colorSchemeOverride {
      mask.insert(.colorScheme)
    }
    if multiline != other.multiline || secure != other.secure
      || plainTextField != other.plainTextField || focusRequested != other.focusRequested
      || hasDesktopFieldChrome != other.hasDesktopFieldChrome
    {
      mask.insert(.textFieldFlags)
    }
    if pickerItems != other.pickerItems || selectedIndex != other.selectedIndex {
      mask.insert(.pickerItems)
    }
    if gradient != other.gradient {
      mask.insert(.gradient)
    }
    if pathCommands != other.pathCommands || pathFillRule != other.pathFillRule
      || shapeDrawing != other.shapeDrawing {
      mask.insert(.path)
    }
    if alphaMaskGradient != other.alphaMaskGradient {
      mask.insert(.alphaMask)
    }
    if isGlassSurface != other.isGlassSurface {
      mask.insert(.glass)
    }
    return mask
  }
}

/// Incremental mutation sent to a retained pure-native backend (WinUI 3 / GTK 4).
public enum NativeMutation: Equatable {
  case create(id: NativeNodeID, kind: NativeNodeKind, props: NativeNodeProps)
  case insert(id: NativeNodeID, parent: NativeNodeID?, index: Int)
  case move(id: NativeNodeID, parent: NativeNodeID?, index: Int)
  case remove(id: NativeNodeID)
  case updateProps(id: NativeNodeID, changed: NativePropFields, props: NativeNodeProps)
  case setRoot(id: NativeNodeID)
  case scrollToItem(listID: NativeNodeID, index: Int)
}

/// Performance diagnostics for the most recent retained render or slot bind.
public struct NativeRenderStats: Equatable, Sendable {
  public var evaluateMs: Double = 0
  /// Aggregate from normalization through coalescing, including layout.
  public var coalesceMs: Double = 0
  /// Time inside the layout engine (a subset of coalesceMs).
  public var layoutMs: Double = 0
  public var visitedCount: Int = 0
  public var reconcileMs: Double = 0
  public var commitMs: Double = 0
  public var mutationsCount: Int = 0
  public var createdCount: Int = 0
  public var updatedCount: Int = 0
  public var removedCount: Int = 0
  public var reusedSlotBinds: Int = 0
  public var frameUpdatesCount: Int = 0

  public init() {}
}

/// Callbacks wired from a native control host back into `NativeRenderer`.
@MainActor
public protocol NativeNodeBackend: AnyObject {
  var environment: EnvironmentValues { get }
  func requestRender(_ render: @escaping () -> Void) -> Bool
  func apply(_ mutations: [NativeMutation])
  func setColorScheme(_ scheme: ColorScheme?)
  func syncHostedView(id: NativeNodeID, adapter: AnyObject?)

  var onTap: ((NativeNodeID) -> Void)? { get set }
  var onDoubleTap: ((NativeNodeID) -> Void)? { get set }
  var onLinkTap: ((NativeNodeID, Int) -> Void)? { get set }
  var onHover: ((NativeNodeID, Bool) -> Void)? { get set }
  var onSecondaryTap: ((NativeNodeID, Point) -> Void)? { get set }
  var onDrag: ((NativeNodeID, Int, Point, Point) -> Void)? { get set }
  /// Unified root-content-relative raw pointer callback routed through Layer 3 ``PointerGestureArbiter``.
  var onRawPointer: ((PointerEvent) -> Void)? { get set }
  var onNodeSizeChanged: ((NativeNodeID, Size) -> Void)? { get set }
  var onNodeFrameChanged: ((NativeNodeID, CGRect) -> Void)? { get set }
  var onTextChanged: ((NativeNodeID, String) -> Void)? { get set }
  var onFocusChanged: ((NativeNodeID, Bool) -> Void)? { get set }
  var onSubmit: ((NativeNodeID) -> Void)? { get set }
  var onPopupDismiss: ((NativeNodeID) -> Void)? { get set }
  var onBoolChanged: ((NativeNodeID, Bool) -> Void)? { get set }
  var onDoubleChanged: ((NativeNodeID, Double) -> Void)? { get set }
  var onIntChanged: ((NativeNodeID, Int) -> Void)? { get set }
  var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)? { get set }
  /// Invoked when the host environment changes (such as window activation, frame insets,
  /// or system appearance) so the renderer invalidates and re-evaluates views.
  var onEnvironmentChanged: (() -> Void)? { get set }

  /// Pull-based virtual list lifecycle callbacks invoked by `VirtualList`.
  var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)? { get set }
  var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get set }
  var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get set }

  /// Same-process leaf measurer used by ``LayoutEngine``.
  var leafMeasurer: (any LeafMeasurer)? { get }
  /// Applies a compact batch of parent-local logical frame updates in one layout transaction.
  func batchSetFrames(_ updates: [(NativeNodeID, Rect)])
  /// Sets the explicit content canvas size of a native scroll viewport container.
  func setScrollContentSize(_ scrollID: NativeNodeID, size: Size)
  /// Updates the measured main-axis extent of a bound `VirtualList` slot when its content resizes.
  func setVirtualSlotExtent(_ listID: NativeNodeID, slotID: UInt64, extent: Double)
  /// Returns the live visual frame of a bound `VirtualList` slot relative to the
  /// list viewport's top-left corner, or `nil` when unavailable.
  func virtualSlotFrame(_ listID: NativeNodeID, slotID: UInt64) -> Rect?
  /// Requests a host frame timer callback for active animations; returns `true` if scheduled.
  func requestAnimationFrame(_ tick: @escaping () -> Bool) -> Bool
  /// Begins a batched commit transaction covering mutations, frame updates,
  /// scroll content sizes, and virtual slot extent updates.
  func beginCommit()
  /// Ends a commit transaction started by ``beginCommit()``.
  func endCommit()
}

extension EnvironmentValues {
  fileprivate static var nativeDefaults: EnvironmentValues {
    var env = EnvironmentValues()
    env.usesNativeVirtualization = true
    env.usesNativeScroll = true
    return env
  }
}

extension NativeNodeBackend {
  public var environment: EnvironmentValues { .nativeDefaults }
  public var onDoubleTap: ((NativeNodeID) -> Void)? {
    get { nil }
    set {}
  }
  public var onFocusChanged: ((NativeNodeID, Bool) -> Void)? {
    get { nil }
    set {}
  }
  public var onSecondaryTap: ((NativeNodeID, Point) -> Void)? {
    get { nil }
    set {}
  }
  public var onLinkTap: ((NativeNodeID, Int) -> Void)? {
    get { nil }
    set {}
  }
  public var onDrag: ((NativeNodeID, Int, Point, Point) -> Void)? {
    get { nil }
    set {}
  }
  public var onRawPointer: ((PointerEvent) -> Void)? {
    get { nil }
    set {}
  }
  public var onNodeSizeChanged: ((NativeNodeID, Size) -> Void)? {
    get { nil }
    set {}
  }
  public var onNodeFrameChanged: ((NativeNodeID, CGRect) -> Void)? {
    get { nil }
    set {}
  }
  public var onSubmit: ((NativeNodeID) -> Void)? {
    get { nil }
    set {}
  }
  public var onPopupDismiss: ((NativeNodeID) -> Void)? {
    get { nil }
    set {}
  }
  public var onEnvironmentChanged: (() -> Void)? {
    get { nil }
    set {}
  }
  public func requestRender(_ render: @escaping () -> Void) -> Bool { false }
  public func setColorScheme(_ scheme: ColorScheme?) {}
  public func syncHostedView(id: NativeNodeID, adapter: AnyObject?) {}
  public var leafMeasurer: (any LeafMeasurer)? { nil }
  public func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) {}
  public func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) {}
  public func setVirtualSlotExtent(_ listID: NativeNodeID, slotID: UInt64, extent: Double) {}
  public func virtualSlotFrame(_ listID: NativeNodeID, slotID: UInt64) -> Rect? { nil }
  public func requestAnimationFrame(_ tick: @escaping () -> Bool) -> Bool { false }
  public func beginCommit() {}
  public func endCommit() {}
}

/// Headless retained-native backend for deterministic tests on all platforms.
@MainActor
public final class FakeNativeBackend: NativeNodeBackend {
  public internal(set) var environment: EnvironmentValues = .nativeDefaults
  public private(set) var batches: [[NativeMutation]] = []
  public private(set) var allMutations: [NativeMutation] = []
  public private(set) var liveNodes: [NativeNodeID: (kind: NativeNodeKind, props: NativeNodeProps)] = [:]
  public private(set) var childrenByParent: [NativeNodeID: [NativeNodeID]] = [:]
  public private(set) var overlayRootIDs: [NativeNodeID] = []
  public private(set) var rootID: NativeNodeID?
  public private(set) var colorScheme: ColorScheme?
  public var leafMeasurer: (any LeafMeasurer)? = nil
  public private(set) var frameBatches: [[(NativeNodeID, Rect)]] = []
  public private(set) var nodeFrames: [NativeNodeID: Rect] = [:]
  public private(set) var scrollContentSizes: [NativeNodeID: Size] = [:]
  public private(set) var scrollContentSizeUpdates: [(NativeNodeID, Size)] = []
  public private(set) var virtualSlotExtents: [NativeNodeID: [UInt64: Double]] = [:]
  public private(set) var virtualSlotExtentUpdates: [(NativeNodeID, UInt64, Double)] = []
  public var virtualSlotFrames: [NativeNodeID: [UInt64: Rect]] = [:]
  public private(set) var hostedSyncs: [NativeNodeID: AnyObject] = [:]
  public private(set) var hostedSyncHistory: [(NativeNodeID, AnyObject?)] = []
  public private(set) var beginCommitCount = 0
  public private(set) var endCommitCount = 0

  public var onTap: ((NativeNodeID) -> Void)?
  public var onLinkTap: ((NativeNodeID, Int) -> Void)?
  public var onHover: ((NativeNodeID, Bool) -> Void)?
  public var onSecondaryTap: ((NativeNodeID, Point) -> Void)?
  public var onDrag: ((NativeNodeID, Int, Point, Point) -> Void)?
  public var onRawPointer: ((PointerEvent) -> Void)?
  public var onNodeSizeChanged: ((NativeNodeID, Size) -> Void)?
  public var onTextChanged: ((NativeNodeID, String) -> Void)?
  public var onFocusChanged: ((NativeNodeID, Bool) -> Void)?
  public var onSubmit: ((NativeNodeID) -> Void)?
  public var onPopupDismiss: ((NativeNodeID) -> Void)?
  public var onBoolChanged: ((NativeNodeID, Bool) -> Void)?
  public var onDoubleChanged: ((NativeNodeID, Double) -> Void)?
  public var onIntChanged: ((NativeNodeID, Int) -> Void)?
  public var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)?
  public var onEnvironmentChanged: (() -> Void)?
  public var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)?
  public var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)?
  public var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)?

  public init() {}

  public func resetHistory() {
    batches.removeAll()
    allMutations.removeAll()
    frameBatches.removeAll()
    scrollContentSizeUpdates.removeAll()
    virtualSlotExtentUpdates.removeAll()
    hostedSyncHistory.removeAll()
    beginCommitCount = 0
    endCommitCount = 0
  }

  public func beginCommit() {
    beginCommitCount += 1
  }

  public func endCommit() {
    endCommitCount += 1
  }

  public func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) {
    guard !updates.isEmpty else { return }
    frameBatches.append(updates)
    for (id, rect) in updates {
      nodeFrames[id] = rect
    }
  }

  public func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) {
    scrollContentSizes[scrollID] = size
    scrollContentSizeUpdates.append((scrollID, size))
  }

  public func setVirtualSlotExtent(_ listID: NativeNodeID, slotID: UInt64, extent: Double) {
    virtualSlotExtents[listID, default: [:]][slotID] = extent
    virtualSlotExtentUpdates.append((listID, slotID, extent))
  }

  public func virtualSlotFrame(_ listID: NativeNodeID, slotID: UInt64) -> Rect? {
    virtualSlotFrames[listID]?[slotID]
  }

  public func syncHostedView(id: NativeNodeID, adapter: AnyObject?) {
    if let adapter {
      hostedSyncs[id] = adapter
    } else {
      hostedSyncs.removeValue(forKey: id)
    }
    hostedSyncHistory.append((id, adapter))
  }

  public func setColorScheme(_ scheme: ColorScheme?) {
    colorScheme = scheme
  }

  public func apply(_ mutations: [NativeMutation]) {
    guard !mutations.isEmpty else { return }
    batches.append(mutations)
    allMutations.append(contentsOf: mutations)
    for m in mutations {
      switch m {
      case .create(let id, let kind, let props):
        liveNodes[id] = (kind, props)
      case .insert(let id, let parent, let index):
        if let parent {
          var list = childrenByParent[parent, default: []]
          let clamped = max(0, min(index, list.count))
          list.insert(id, at: clamped)
          childrenByParent[parent] = list
        } else if id != rootID {
          overlayRootIDs.removeAll { $0 == id }
          let clamped = max(0, min(index, overlayRootIDs.count))
          overlayRootIDs.insert(id, at: clamped)
        }
      case .move(let id, let parent, let index):
        if let parent {
          var list = childrenByParent[parent, default: []]
          if let oldIdx = list.firstIndex(of: id) {
            list.remove(at: oldIdx)
          }
          let clamped = max(0, min(index, list.count))
          list.insert(id, at: clamped)
          childrenByParent[parent] = list
        } else if id != rootID {
          overlayRootIDs.removeAll { $0 == id }
          let clamped = max(0, min(index, overlayRootIDs.count))
          overlayRootIDs.insert(id, at: clamped)
        }
      case .remove(let id):
        func removeSubtree(_ nodeID: NativeNodeID) {
          if let children = childrenByParent.removeValue(forKey: nodeID) {
            for child in children {
              removeSubtree(child)
            }
          }
          liveNodes.removeValue(forKey: nodeID)
          nodeFrames.removeValue(forKey: nodeID)
          scrollContentSizes.removeValue(forKey: nodeID)
          virtualSlotExtents.removeValue(forKey: nodeID)
          virtualSlotFrames.removeValue(forKey: nodeID)
          hostedSyncs.removeValue(forKey: nodeID)
          overlayRootIDs.removeAll { $0 == nodeID }
        }
        removeSubtree(id)
        for key in Array(childrenByParent.keys) {
          childrenByParent[key]?.removeAll { $0 == id }
        }
      case .updateProps(let id, _, let props):
        if let existing = liveNodes[id] {
          liveNodes[id] = (existing.kind, props)
        }
      case .setRoot(let id):
        rootID = id
      case .scrollToItem:
        break
      }
    }
  }

  public func simulateTap(_ id: NativeNodeID) { onTap?(id) }
  public func simulateLinkTap(_ id: NativeNodeID, linkIndex: Int) { onLinkTap?(id, linkIndex) }
  public func simulatePointer(_ event: PointerEvent) { onRawPointer?(event) }
  public func simulateHover(_ id: NativeNodeID, _ hovered: Bool) { onHover?(id, hovered) }
  public func simulateText(_ id: NativeNodeID, _ text: String) { onTextChanged?(id, text) }
  public func simulateSubmit(_ id: NativeNodeID) { onSubmit?(id) }
  public func simulatePopupDismiss(_ id: NativeNodeID) { onPopupDismiss?(id) }
  public func simulateBool(_ id: NativeNodeID, _ value: Bool) { onBoolChanged?(id, value) }
  public func simulateDouble(_ id: NativeNodeID, _ value: Double) { onDoubleChanged?(id, value) }
  public func simulateInt(_ id: NativeNodeID, _ value: Int) { onIntChanged?(id, value) }

  @discardableResult
  public func simulateBindRow(listID: NativeNodeID, slotID: UInt64, rowIndex: Int) -> NativeNodeID? {
    onBindVirtualRow?(listID, slotID, rowIndex)
  }

  public func simulateRecycleRow(listID: NativeNodeID, slotID: UInt64) {
    onRecycleVirtualRow?(listID, slotID)
  }

  public func simulateTeardownRow(listID: NativeNodeID, slotID: UInt64) {
    onTeardownVirtualRow?(listID, slotID)
  }
}
