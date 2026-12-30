#if !os(macOS)
  import CrossSwiftUIRuntime
  import NativeAPI

  // MARK: - Interaction state tracking & deduplication

  /// Normalized control/view interaction state tracked by `NativeAPIViewBackend`,
  /// backed by `NativeAPI.View.interactionState` and `ViewEvent.interactionStateChanged`.
  internal struct DesktopInteractionState: Equatable, Sendable {
    var hovered: Bool = false
    var pressed: Bool = false
    var focused: Bool = false
    var windowFocused: Bool = false
    var disabled: Bool = false
    var checked: Bool? = nil
    var selected: Bool? = nil

    /// Merges a native `NativeAPI.ViewInteractionState` snapshot without fabricating
    /// active states from `.unsupported` or `.notApplicable` values.
    mutating func applyNative(_ native: NativeAPI.ViewInteractionState) {
      switch native.hovered {
      case .active: hovered = true
      case .inactive, .notApplicable: hovered = false
      case .unsupported: break
      }

      switch native.pressed {
      case .active: pressed = true
      case .inactive, .notApplicable: pressed = false
      case .unsupported: break
      }

      switch native.disabled {
      case .active: disabled = true
      case .inactive, .notApplicable: disabled = false
      case .unsupported: break
      }

      switch native.focused {
      case .active: focused = true
      case .inactive, .notApplicable: focused = false
      case .unsupported: break
      }

      switch native.windowFocused {
      case .active: windowFocused = true
      case .inactive, .notApplicable: windowFocused = false
      case .unsupported: break
      }

      switch native.checked {
      case .active: checked = true
      case .inactive: checked = false
      case .notApplicable: checked = nil
      case .unsupported: break
      }

      switch native.selected {
      case .active: selected = true
      case .inactive: selected = false
      case .notApplicable: selected = nil
      case .unsupported: break
      }
    }
  }

  /// Deduplicated state transitions emitted by `DesktopInteractionStateTracker`.
  internal struct DesktopInteractionTransition: Equatable, Sendable {
    /// Non-nil only when native hover state flipped and should be forwarded to `onHover`.
    var hoverChanged: Bool? = nil
    /// Non-nil only when effective control focus flipped (deduplicates `.focused`/`.blurred`
    /// against `.interactionStateChanged`).
    var focusChanged: Bool? = nil
    /// Non-nil only when pressed/armed state flipped.
    var pressedChanged: Bool? = nil
    /// Updated interaction state snapshot for the node.
    var state: DesktopInteractionState = DesktopInteractionState()
  }

  /// Tracks per-node hover, pressed, focus, and control states for desktop views,
  /// preventing duplicate action/callback firing and stale state across view updates,
  /// reuse/recycling, window deactivation, and teardown.
  internal struct DesktopInteractionStateTracker: Sendable {
    private var states: [NativeNodeID: DesktopInteractionState] = [:]
    /// Nodes whose hover `true` was dispatched via native `interactionStateChanged`
    /// (rather than `PointerGestureArbiter` via `onRawPointer`).
    private var nativeDispatchedHover: Set<NativeNodeID> = []
    /// Native OS button node IDs currently armed/pressed via native pointer interaction.
    private var activeNativeButtonPresses: Set<NativeNodeID> = []
    /// Generation counter for raw-pointer suppression when a native OS button owns click handling.
    private var rawPointerSuppressedButtonID: NativeNodeID? = nil
    /// Last click timestamp recorded per native button to guard against duplicate bursts.
    private var lastButtonClickTimestamp: [NativeNodeID: Double] = [:]

    /// Current cached interaction state for `id`, or neutral defaults if unknown.
    func state(for id: NativeNodeID) -> DesktopInteractionState {
      states[id] ?? DesktopInteractionState()
    }

    /// Initializes fresh interaction state for a newly created or recycled node.
    mutating func registerNode(
      id: NativeNodeID,
      kind: NativeNodeKind,
      props: NativeNodeProps,
      windowActive: Bool,
      nativeState: NativeAPI.ViewInteractionState? = nil
    ) {
      nativeDispatchedHover.remove(id)
      activeNativeButtonPresses.remove(id)
      if rawPointerSuppressedButtonID == id {
        rawPointerSuppressedButtonID = nil
      }
      lastButtonClickTimestamp.removeValue(forKey: id)

      var initial = DesktopInteractionState(
        hovered: false,
        pressed: false,
        focused: false,
        windowFocused: windowActive,
        disabled: !props.enabled,
        checked: (kind == .toggle || kind == .checkbox) ? props.boolValue : nil,
        selected: (kind == .picker) ? (props.selectedIndex >= 0) : nil
      )
      if let nativeState {
        initial.applyNative(nativeState)
      }
      // Never start a newly mounted/reused node with stale transient hover/pressed state
      // if it is hidden, disabled, or non-hit-testable.
      if !props.enabled || !props.visible || !props.hitTesting {
        initial.hovered = false
        initial.pressed = false
        initial.focused = false
      }
      states[id] = initial
    }

    /// Synchronizes state after a `NativeNodeProps` update; clears transient
    /// hover/pressed/focus states when a node becomes disabled, hidden, or
    /// non-hit-testable.
    @discardableResult
    mutating func syncProps(
      id: NativeNodeID,
      kind: NativeNodeKind,
      props: NativeNodeProps
    ) -> DesktopInteractionTransition {
      var current = states[id] ?? DesktopInteractionState()
      let prevHovered = current.hovered
      let prevPressed = current.pressed
      let prevFocused = current.focused

      current.disabled = !props.enabled
      if kind == .toggle || kind == .checkbox {
        current.checked = props.boolValue
      } else if kind == .picker {
        current.selected = props.selectedIndex >= 0
      }

      var transition = DesktopInteractionTransition()
      let cannotInteract = !props.enabled || !props.visible || !props.hitTesting
      if cannotInteract {
        current.hovered = false
        current.pressed = false
        activeNativeButtonPresses.remove(id)
        if rawPointerSuppressedButtonID == id {
          rawPointerSuppressedButtonID = nil
        }
        if prevHovered, nativeDispatchedHover.remove(id) != nil {
          transition.hoverChanged = false
        }
        if prevPressed {
          transition.pressedChanged = false
        }
        if !props.enabled || !props.visible {
          current.focused = false
          if prevFocused {
            transition.focusChanged = false
          }
        }
      }

      states[id] = current
      transition.state = current
      return transition
    }

    /// Applies an incoming `ViewEvent.interactionStateChanged` snapshot and returns
    /// deduplicated transitions.
    ///
    /// - Parameters:
    ///   - id: Target node ID.
    ///   - nativeState: Native interaction snapshot from `ViewEvent.interactionStateChanged`.
    ///   - props: Current node props (`nil` if node is already torn down).
    ///   - isNativeControl: `true` for native OS controls (non-styled `Button`, `TextField`,
    ///     `Toggle`, `Checkbox`, `Slider`, `Picker`).
    ///   - rawPointerCoversNode: `true` if `hostView`'s raw pointer stream already covers
    ///     this node's bounds (preventing duplicate `onHover` alongside `PointerGestureArbiter`).
    @discardableResult
    mutating func applyNativeInteractionState(
      id: NativeNodeID,
      nativeState: NativeAPI.ViewInteractionState,
      props: NativeNodeProps?,
      isNativeControl: Bool,
      rawPointerCoversNode: Bool
    ) -> DesktopInteractionTransition {
      guard let props else {
        return DesktopInteractionTransition()
      }
      var current = states[id] ?? DesktopInteractionState(disabled: !props.enabled)
      let prevPressed = current.pressed
      let prevFocused = current.focused

      current.applyNative(nativeState)

      // Guard against stale native transient states on disabled/hidden views.
      if !props.enabled || !props.visible {
        current.hovered = false
        current.pressed = false
        current.focused = false
        current.disabled = !props.enabled
      }

      var transition = DesktopInteractionTransition()

      if isNativeControl {
        if current.pressed {
          activeNativeButtonPresses.insert(id)
        } else {
          activeNativeButtonPresses.remove(id)
        }
      }

      // Hover forwarding: only emit `onHover` when a native control owns hover
      // without duplicating `PointerGestureArbiter`, and always emit matching `false`
      // if we previously emitted `true`.
      if current.hovered {
        if isNativeControl && props.hasHoverAction && !rawPointerCoversNode {
          if nativeDispatchedHover.insert(id).inserted {
            transition.hoverChanged = true
          }
        }
      } else if nativeDispatchedHover.remove(id) != nil {
        transition.hoverChanged = false
      }

      // Focus forwarding: deduplicate against explicit `.focused` / `.blurred` events.
      if nativeState.focused == .active || nativeState.focused == .inactive {
        if current.focused != prevFocused {
          transition.focusChanged = current.focused
        }
      }

      if current.pressed != prevPressed {
        transition.pressedChanged = current.pressed
      }

      states[id] = current
      transition.state = current
      return transition
    }

    /// Applies an explicit `.focused` or `.blurred` event, returning `true`/`false`
    /// only if focus actually changed (deduplicating against `.interactionStateChanged`).
    @discardableResult
    mutating func applyFocusEvent(
      id: NativeNodeID,
      focused: Bool,
      props: NativeNodeProps?
    ) -> Bool? {
      guard let props else { return nil }
      if focused && (!props.enabled || !props.visible) {
        return nil
      }
      var current = states[id] ?? DesktopInteractionState(disabled: !props.enabled)
      guard current.focused != focused else { return nil }
      current.focused = focused
      states[id] = current
      return focused
    }

    /// Validates and deduplicates a native `ButtonClickedEvent` so disabled/hidden
    /// controls never fire and rapid duplicate emissions from the same activation
    /// are suppressed.
    ///
    /// Preserves `rawPointerSuppressedButtonID` and `activeNativeButtonPresses` so
    /// when `.buttonClicked` fires before `hostView` delivers the matching `.pointer(.up)`,
    /// the trailing `.up` remains suppressed until `.up`/`.cancel`/`.leave` (or teardown/disable).
    mutating func acceptNativeButtonClick(
      id: NativeNodeID,
      props: NativeNodeProps?,
      timestamp: Double,
      dedupWindowSeconds: Double = 0.01
    ) -> Bool {
      guard let props, props.enabled, props.visible else { return false }
      if let last = lastButtonClickTimestamp[id],
        timestamp >= last,
        (timestamp - last) < dedupWindowSeconds
      {
        return false
      }
      lastButtonClickTimestamp[id] = timestamp
      return true
    }

    /// Determines whether a raw `hostView` pointer event should be suppressed from
    /// forwarding to `onRawPointer` because a native OS `Button` (`!isStyledButton`)
    /// already owns its press/click activation via `.buttonClicked`.
    ///
    /// Returns `true` when the raw pointer event should NOT be forwarded to
    /// `PointerGestureArbiter` (preventing duplicate `action()` firing).
    mutating func shouldSuppressRawPointerForNativeButton(
      kind: NativeAPI.ViewPointerEventKind,
      hitNativeButtonID: NativeNodeID?
    ) -> Bool {
      switch kind {
      case .down:
        if let hitID = hitNativeButtonID {
          rawPointerSuppressedButtonID = hitID
          activeNativeButtonPresses.insert(hitID)
          return true
        }
        rawPointerSuppressedButtonID = nil
        return false
      case .up, .cancel:
        if let suppressed = rawPointerSuppressedButtonID {
          rawPointerSuppressedButtonID = nil
          activeNativeButtonPresses.remove(suppressed)
          return true
        }
        if let hitID = hitNativeButtonID, activeNativeButtonPresses.remove(hitID) != nil {
          return true
        }
        return false
      case .leave:
        rawPointerSuppressedButtonID = nil
        activeNativeButtonPresses.removeAll()
        return false
      case .move, .enter, .secondaryDown:
        return false
      }
    }

    /// Clears native-dispatched hover for `id` if the raw pointer stream has taken
    /// over hover reporting or left the window, returning all node IDs that need
    /// `onHover(id, false)`.
    mutating func handleRawPointerHoverLeave() -> [NativeNodeID] {
      guard !nativeDispatchedHover.isEmpty else { return [] }
      let cleared = Array(nativeDispatchedHover)
      nativeDispatchedHover.removeAll()
      for id in cleared {
        if var state = states[id] {
          state.hovered = false
          states[id] = state
        }
      }
      return cleared
    }

    /// Updates `windowFocused` across tracked nodes and clears transient pressed/hover
    /// state on window deactivation. Returns node IDs whose hover transitioned to `false`.
    mutating func updateWindowActivation(_ active: Bool) -> [NativeNodeID] {
      var clearedHovers: [NativeNodeID] = []
      for id in Array(states.keys) {
        var state = states[id]!
        state.windowFocused = active
        if !active {
          state.pressed = false
          if state.hovered {
            state.hovered = false
            if nativeDispatchedHover.remove(id) != nil {
              clearedHovers.append(id)
            }
          }
        }
        states[id] = state
      }
      if !active {
        activeNativeButtonPresses.removeAll()
        rawPointerSuppressedButtonID = nil
      }
      return clearedHovers
    }

    /// Removes all tracked interaction state for `id` during teardown/recycle so
    /// reused views or reallocated IDs never inherit stale hover/pressed/focus state.
    mutating func removeNode(id: NativeNodeID) {
      states.removeValue(forKey: id)
      nativeDispatchedHover.remove(id)
      activeNativeButtonPresses.remove(id)
      if rawPointerSuppressedButtonID == id {
        rawPointerSuppressedButtonID = nil
      }
      lastButtonClickTimestamp.removeValue(forKey: id)
    }
  }

  // MARK: - Label vertical alignment & measured baseline policy (zero double-adjustment)

  /// Mutually exclusive vertical placement strategy for a desktop `NativeAPI.Label`.
  ///
  /// Structurally prevents double vertical adjustment:
  /// - `.native(alignment)` delegates vertical positioning to `Label.setTextVerticalAlignment(_:)`
  ///   and guarantees `frameYOffset == 0` and `frameHeightExpansion == 0`.
  /// - `.manualOffset(yOffset:heightExpansion:)` applies optical or Win32 GDI baseline
  ///   frame compensation and guarantees `nativeAlignment == .top`.
  internal enum DesktopLabelVerticalPlacement: Equatable {
    case native(NativeAPI.TextVerticalAlignment)
    case manualOffset(yOffset: Double, heightExpansion: Double)

    var nativeAlignment: NativeAPI.TextVerticalAlignment {
      switch self {
      case .native(let alignment): return alignment
      case .manualOffset: return .top
      }
    }

    var frameYOffset: Double {
      switch self {
      case .native: return 0
      case .manualOffset(let yOffset, _): return yOffset
      }
    }

    var frameHeightExpansion: Double {
      switch self {
      case .native: return 0
      case .manualOffset(_, let heightExpansion): return heightExpansion
      }
    }
  }

  /// Resolves whether a desktop `NativeAPI.Label` should use native
  /// `Label.setTextVerticalAlignment(_:)` or a manual optical/baseline frame offset,
  /// strictly guaranteeing no double adjustment on WinUI 3, Win32 GDI, or Linux GTK.
  internal enum DesktopLabelAlignmentPolicy {
    /// Minimum vertical slack (in logical points) required before delegating
    /// vertical centering to native `Label.setTextVerticalAlignment(.center)`.
    static let verticalCenterSlackThreshold: Double = 0.5

    /// Resolves vertical placement for a label given its backend, logical size,
    /// any computed manual optical/GDI adjustment, and optional native `TextLayoutMetrics`.
    ///
    /// When `nativeFrameWidth` is provided and does not yet match `logicalWidth`
    /// (for example on initial mount or width shrink before `View.setFrames` commits,
    /// where `Label.textLayoutMetrics` measures unconstrained), native `.center` is
    /// only permitted if the label is explicitly single-line (`isSingleLine`) or the
    /// measured text width fits within `logicalWidth + 0.5`.
    static func resolve(
      logicalHeight: Double,
      manualYOffset: Double,
      manualHeightExpansion: Double = 0,
      measuredLayout: NativeAPI.TextLayoutMetrics? = nil,
      expectedBackend: NativeAPI.ViewBackend? = nil,
      allowNativeCentering: Bool = true,
      logicalWidth: Double? = nil,
      nativeFrameWidth: Double? = nil,
      isSingleLine: Bool = false
    ) -> DesktopLabelVerticalPlacement {
      let safeYOffset = manualYOffset.isFinite ? manualYOffset : 0
      let safeExpansion = (manualHeightExpansion.isFinite && manualHeightExpansion > 0)
        ? manualHeightExpansion : 0

      // Rule 1: Whenever calibrated optical alignment (WinUI 3 / GTK) or Win32 GDI
      // baseline+descender frame expansion is active, enforce `.top` natively so
      // native vertical alignment never adds a second shift.
      if safeYOffset != 0 || safeExpansion > 0 {
        return .manualOffset(yOffset: safeYOffset, heightExpansion: safeExpansion)
      }

      // Rule 2: Only adopt native `.center` when valid measured layout metrics
      // confirm the label's box has vertical slack beyond its laid-out text block
      // and content insets (e.g. explicit `.frame(height:)` taller than text).
      guard allowNativeCentering,
        logicalHeight.isFinite, logicalHeight > 0,
        let metrics = measuredLayout,
        metrics.valid,
        metrics.lineCount > 0,
        metrics.size.height.isFinite, metrics.size.height > 0
      else {
        return .native(.top)
      }

      if let expectedBackend, metrics.backend != expectedBackend {
        return .native(.top)
      }

      if let logicalWidth, logicalWidth.isFinite, logicalWidth > 0,
        let nativeFrameWidth,
        (!nativeFrameWidth.isFinite || nativeFrameWidth <= 0
          || abs(nativeFrameWidth - logicalWidth) > verticalCenterSlackThreshold)
      {
        guard isSingleLine
          || (metrics.size.width.isFinite
            && metrics.size.width <= logicalWidth + verticalCenterSlackThreshold)
        else {
          return .native(.top)
        }
      }

      let insetHeight = max(0, metrics.contentInsets.top) + max(0, metrics.contentInsets.bottom)
      let contentHeight = metrics.size.height + insetHeight
      if logicalHeight > contentHeight + verticalCenterSlackThreshold {
        return .native(.center)
      }
      return .native(.top)
    }

    /// Computes a baseline alignment offset from valid native `TextLayoutMetrics`
    /// ONLY when no existing manual optical/GDI offset is active and native
    /// vertical alignment is `.top`.
    static func measuredBaselineOffset(
      targetFirstBaseline: Double,
      metrics: NativeAPI.TextLayoutMetrics?,
      expectedBackend: NativeAPI.ViewBackend? = nil,
      hasManualOffset: Bool
    ) -> Double {
      guard !hasManualOffset,
        targetFirstBaseline.isFinite, targetFirstBaseline > 0,
        let metrics,
        metrics.valid,
        metrics.lineCount > 0,
        metrics.firstBaseline.isFinite, metrics.firstBaseline > 0
      else { return 0 }
      if let expectedBackend, metrics.backend != expectedBackend {
        return 0
      }
      let delta = targetFirstBaseline - metrics.firstBaseline
      return delta.isFinite ? delta : 0
    }
  }

  // MARK: - Scale-aware pixel rounding (matching NativeAPI pixel_rounding.h)

  /// Deterministic logical <-> physical pixel rounding helpers matching upstream
  /// `nativeapi/core/src/pixel_rounding.h` so adjacent rects meet at identical
  /// physical edges with zero 1-pixel gaps or overlaps across all display scales.
  internal enum DesktopPixelRounding {
    static let halfPixelEpsilon: Double = 1e-8

    /// Returns `scale` when finite and positive, otherwise `1.0`.
    static func safeScale(_ scale: Double) -> Double {
      (scale.isFinite && scale > 0) ? scale : 1.0
    }

    /// Rounds a logical coordinate to an integer physical pixel boundary using
    /// consistent half-up tie breaking across positive and negative coordinates.
    static func snapCoordinateToPixel(_ logical: Double, scale: Double) -> Int {
      guard logical.isFinite else { return 0 }
      let s = safeScale(scale)
      return Int(floor(logical * s + 0.5 + halfPixelEpsilon))
    }

    /// Snaps a logical rectangle's left/top/right/bottom edges to physical pixels
    /// and converts back to logical coordinates at `scale`.
    static func snapLogicalRect(
      _ rect: CrossSwiftUIRuntime.Rect,
      scale: Double
    ) -> CrossSwiftUIRuntime.Rect {
      let s = safeScale(scale)
      let x = rect.origin.x.isFinite ? rect.origin.x : 0
      let y = rect.origin.y.isFinite ? rect.origin.y : 0
      let w = (rect.width.isFinite && rect.width > 0) ? rect.width : 0
      let h = (rect.height.isFinite && rect.height > 0) ? rect.height : 0

      let left = snapCoordinateToPixel(x, scale: s)
      let top = snapCoordinateToPixel(y, scale: s)
      let right = w > 0 ? max(left, snapCoordinateToPixel(x + w, scale: s)) : left
      let bottom = h > 0 ? max(top, snapCoordinateToPixel(y + h, scale: s)) : top

      return CrossSwiftUIRuntime.Rect(
        x: Double(left) / s,
        y: Double(top) / s,
        width: Double(right - left) / s,
        height: Double(bottom - top) / s
      )
    }

    /// Snaps a non-negative length (such as shadow padding or border inset) upward
    /// to a physical pixel boundary so clip/shadow gutters never under-allocate.
    static func ceilToPixel(_ logical: Double, scale: Double) -> Double {
      guard logical.isFinite, logical > 0 else { return 0 }
      let s = safeScale(scale)
      return ceil(logical * s - halfPixelEpsilon) / s
    }
  }

  // MARK: - Clip, cornerRadius, nested transform, and opacity capability checks & fallbacks

  /// Resolved rendering capability & fallback decision for a desktop view node.
  internal struct DesktopVisualCapabilities: Equatable {
    var backend: NativeAPI.ViewBackend
    var roundedCornerClipping: NativeAPI.ViewFeatureSupport
    var antialiasing: NativeAPI.ViewFeatureSupport
    /// Whether `View.setTransform` is rendered natively (WinUI 3, GTK 4) vs stored-only
    /// (Classic Win32 child HWNDs, GTK 3).
    var supportsNativeTransform: Bool
    /// Whether `View.setClipToBounds(true)` + `View.setCornerRadius(_:)` clips subviews
    /// or canvas paths natively (or via an approximate OS clip region).
    var supportsRoundedClipping: Bool
    /// Whether classic Win32 `SetWindowRgn` clips child HWNDs even when `clipped == false`.
    var cornerRadiusImplicitlyClipsChildren: Bool
  }

  /// Sanitized visual properties and fallback flags for a single desktop node.
  internal struct DesktopVisualEffectPlan: Equatable, Sendable {
    var opacity: Double
    var cornerRadius: Double
    var applyCornerRadiusNatively: Bool
    var clipToBounds: Bool
    var scaleX: Double
    var scaleY: Double
    var rotationDegrees: Double
    var applyTransformNatively: Bool
    var applyCanvasPathTransformFallback: Bool
    var roundedClipFallbackUsed: Bool
  }

  /// Pure capability & fallback resolver for rounded corner clipping, nested
  /// transforms, and group opacity across WinUI 3, Win32 GDI, and Linux GTK.
  internal enum DesktopVisualCapabilityResolver {
    static func resolveCapabilities(
      backend: NativeAPI.ViewBackend,
      roundedCornerClipping: NativeAPI.ViewFeatureSupport,
      antialiasing: NativeAPI.ViewFeatureSupport,
      isCanvas: Bool,
      isWindows: Bool,
      isLinux: Bool,
      hostRoundedCornerClipping: NativeAPI.ViewFeatureSupport? = nil
    ) -> DesktopVisualCapabilities {
      let supportsRounded: Bool
      if isCanvas {
        // CanvasView clips its own vector paths natively in Cairo / GDI+ / Win2D.
        supportsRounded = roundedCornerClipping != .unavailable
      } else {
        supportsRounded = roundedCornerClipping == .native || roundedCornerClipping == .approximate
      }

      let supportsTransform: Bool
      if isWindows {
        // WinUI 3 supports CompositeTransform natively; Classic Win32 child HWNDs are StoredOnly.
        supportsTransform = (backend == .winUi3)
      } else if isLinux {
        // GTK 4 reports `.native` for container RoundedCornerClipping and supports CSS transform;
        // GTK 3 reports `.storedOnly` for container RoundedCornerClipping and StoredOnly for transform.
        let containerClipSupport = hostRoundedCornerClipping ?? roundedCornerClipping
        supportsTransform = (containerClipSupport == .native)
      } else {
        supportsTransform = true
      }

      let implicitlyClipsChildren = isWindows && backend == .native && !isCanvas

      return DesktopVisualCapabilities(
        backend: backend,
        roundedCornerClipping: roundedCornerClipping,
        antialiasing: antialiasing,
        supportsNativeTransform: supportsTransform,
        supportsRoundedClipping: supportsRounded,
        cornerRadiusImplicitlyClipsChildren: implicitlyClipsChildren
      )
    }

    /// Computes sanitized visual effect parameters and fallback choices for a node.
    ///
    /// - Enforces single-application group opacity clamped to `[0, 1]` (never multiplies
    ///   ancestor opacity onto child views).
    /// - Enables `CanvasView.setCornerRadius(_:)` when `isCanvas && props.clipped && cornerRadius > 0`.
    /// - Avoids triggering Classic Win32 `SetWindowRgn` child clipping on transparent,
    ///   unbordered, unclipped containers.
    /// - Routes `CanvasView` 2D transforms through local path-geometry transformation
    ///   ONLY when the active backend's `View.setTransform` is StoredOnly (strictly no double transform).
    static func plan(
      props: NativeNodeProps,
      isCanvas: Bool,
      capabilities: DesktopVisualCapabilities
    ) -> DesktopVisualEffectPlan {
      let opacity: Double
      if props.opacity.isFinite {
        opacity = min(1.0, max(0.0, props.opacity))
      } else {
        opacity = 1.0
      }

      let rawCornerRadius = (props.cornerRadius.isFinite && props.cornerRadius > 0)
        ? props.cornerRadius : 0
      let hasBackground = (props.background?.opacity ?? 0) > 0
      let hasBorder = props.borderWidth.isFinite && props.borderWidth > 0 && props.borderColor != nil

      let applyCornerRadiusNatively: Bool
      let effectiveCornerRadius: Double
      if isCanvas {
        // On CanvasView, background/border are painted via vector paths; only pass
        // cornerRadius to the native view when clipped so Cairo/Win2D clips paths cleanly.
        applyCornerRadiusNatively = props.clipped && rawCornerRadius > 0
        effectiveCornerRadius = applyCornerRadiusNatively ? rawCornerRadius : 0
      } else if capabilities.cornerRadiusImplicitlyClipsChildren {
        // Classic Win32 SetWindowRgn clips children even when clipped == false;
        // skip cornerRadius on transparent, borderless, unclipped containers.
        applyCornerRadiusNatively = props.clipped || hasBackground || hasBorder
        effectiveCornerRadius = applyCornerRadiusNatively ? rawCornerRadius : 0
      } else {
        applyCornerRadiusNatively = true
        effectiveCornerRadius = rawCornerRadius
      }

      // Older upstream nativeapi-core builds (and WinUI 3 views without XAML
      // Border.CornerRadius child clipping) report non-`.native` support for
      // `.roundedCornerClipping` because attaching a Composition geometric clip
      // alongside `UIElement.Clip` triggers failfast 0xc000027b on WinAppSDK 1.6.
      // Keep the radius-0 bounds-clip guard unless the view reports `.native`
      // XAML rounded clipping.
      let rectangularClip = props.clipped && capabilities.backend == .winUi3
        && capabilities.roundedCornerClipping != .native
      let roundedClipFallbackUsed = props.clipped && rawCornerRadius > 0
        && (rectangularClip || !capabilities.supportsRoundedClipping)

      let scaleX = props.scaleX.isFinite ? props.scaleX : 1.0
      let scaleY = props.scaleY.isFinite ? props.scaleY : 1.0
      let rotation = props.rotationDegrees.isFinite ? props.rotationDegrees : 0.0
      let hasTransform = scaleX != 1.0 || scaleY != 1.0 || rotation != 0.0

      let applyTransformNatively = hasTransform && capabilities.supportsNativeTransform
      let applyCanvasPathTransformFallback =
        isCanvas && hasTransform && !capabilities.supportsNativeTransform

      return DesktopVisualEffectPlan(
        opacity: opacity,
        cornerRadius: rectangularClip ? 0 : effectiveCornerRadius,
        applyCornerRadiusNatively: !rectangularClip && applyCornerRadiusNatively,
        clipToBounds: props.clipped,
        scaleX: scaleX,
        scaleY: scaleY,
        rotationDegrees: rotation,
        applyTransformNatively: applyTransformNatively,
        applyCanvasPathTransformFallback: applyCanvasPathTransformFallback,
        roundedClipFallbackUsed: roundedClipFallbackUsed
      )
    }

    /// Applies a centered 2D scale + clockwise rotation transform to raw CrossSwiftUI
    /// path commands (`0=moveTo`, `1=lineTo`, `2=curveTo`, `3=close`) as a fallback
    /// for backends where `View.setTransform` is StoredOnly (e.g. Classic Win32 GDI).
    static func transformPathCommands(
      _ raw: [Double],
      width: Double,
      height: Double,
      scaleX: Double,
      scaleY: Double,
      rotationDegrees: Double
    ) -> [Double] {
      guard !raw.isEmpty,
        (scaleX != 1.0 || scaleY != 1.0 || rotationDegrees != 0.0),
        width.isFinite, height.isFinite,
        scaleX.isFinite, scaleY.isFinite, rotationDegrees.isFinite
      else {
        return raw
      }

      let cx = width * 0.5
      let cy = height * 0.5
      let radians = rotationDegrees * .pi / 180.0
      let cosA = cos(radians)
      let sinA = sin(radians)

      @inline(__always)
      func mapPoint(_ x: Double, _ y: Double) -> (Double, Double) {
        let dx = (x - cx) * scaleX
        let dy = (y - cy) * scaleY
        return (
          cx + dx * cosA - dy * sinA,
          cy + dx * sinA + dy * cosA
        )
      }

      var result = raw
      var i = 0
      while i < result.count {
        let op = Int(result[i])
        switch op {
        case 0, 1:
          guard i + 2 < result.count else { return result }
          let (nx, ny) = mapPoint(result[i + 1], result[i + 2])
          result[i + 1] = nx
          result[i + 2] = ny
          i += 3
        case 2:
          guard i + 6 < result.count else { return result }
          let (nx1, ny1) = mapPoint(result[i + 1], result[i + 2])
          let (nx2, ny2) = mapPoint(result[i + 3], result[i + 4])
          let (nx3, ny3) = mapPoint(result[i + 5], result[i + 6])
          result[i + 1] = nx1
          result[i + 2] = ny1
          result[i + 3] = nx2
          result[i + 4] = ny2
          result[i + 5] = nx3
          result[i + 6] = ny3
          i += 7
        case 3:
          i += 1
        default:
          return result
        }
      }
      return result
    }
  }
#endif
