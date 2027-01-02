#if !os(macOS)
  #if os(Windows)
    import WinSDK
  #endif
  // FoundationEssentials builds do not link CrossAppKit (see `crossSwiftUIDeps` in Package.swift).
  #if canImport(CrossAppKit)
    import CrossAppKit
  #endif
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Pure-Swift Layer-2 desktop backend implementing ``NativeNodeBackend`` solely
  /// over `NativeAPI` with zero C++ host glue.
  ///
  /// - Layout authority lives exclusively in Layer 3 (`LayoutEngine` via ``NativeRenderer``).
  /// - Leaf measurements flow through ``NativeAPILeafMeasurer`` backed by
  ///   `NativeAPI.View.measureText(_:options:)`,
  ///   `NativeAPI.View.measureControl(_:items:window:)`, and real native `intrinsicSize`.
  /// - Geometry placement commits in a single batch call via `NativeAPI.View.setFrames`.
  /// - Root-content-relative raw pointer events forward to ``onRawPointer`` for
  ///   Layer 3 ``PointerGestureArbiter`` arbitration.
  /// - Anchored popovers/menus/context menus present as Layer-1 owned light-dismiss
  ///   `NativeAPI.Window` popups positioned via ``AnchoredPopupBridge``.
  /// - Note on OS visual effects: plain Win32/GTK child views do not expose arbitrary
  ///   per-widget backdrop blur/vibrancy (`isGlassSurface` / `blurRadius`) or arbitrary
  ///   `alphaMaskGradient` shaders; those fall back cleanly to translucent fills/clipping.
  @MainActor
  public final class NativeAPIViewBackend: NativeNodeBackend {
    /// Ensures NativeAPI's early platform runtime setup has run before any
    /// standalone windows are created.
    public static func prepareApplication() {
      _ = NativeAPI.Application.shared.isRunning()
    }

    #if os(Windows)
      /// Only for windows created by CrossSwift after application quit was accepted.
      /// NativeAPI.close() queues a close request, but the message loop has stopped.
      /// Deliver WM_DESTROY now so the XAML island can release its composition
      /// resources on the UI thread before WinUI starts tearing down.
      static func destroyWindowOnExit(_ window: NativeAPI.Window) {
        guard let pointer = NativeAPI.WindowManager.shared.get(window.id)?.nativeObject,
          pointer == window.nativeObject
        else { return }
        let hwnd = pointer.assumingMemoryBound(to: HWND__.self)
        guard GetWindowThreadProcessId(hwnd, nil) == GetCurrentThreadId() else { return }
        _ = DestroyWindow(hwnd)
      }
    #endif

    public static func setApplicationIdentifier(_ identifier: String) {
      #if os(Windows)
        guard !identifier.isEmpty else { return }
        _ = NativeAPI.Application.shared.setIdentifier(identifier)
      #else
        _ = identifier
      #endif
    }

    public var onTap: ((NativeNodeID) -> Void)?
    public var onDoubleTap: ((NativeNodeID) -> Void)?
    public var onLinkTap: ((NativeNodeID, Int) -> Void)?
    public var onHover: ((NativeNodeID, Bool) -> Void)?
    public var onSecondaryTap: ((NativeNodeID, CrossSwiftUIRuntime.Point) -> Void)?
    public var onDrag: ((NativeNodeID, Int, CrossSwiftUIRuntime.Point, CrossSwiftUIRuntime.Point) -> Void)?
    public var onRawPointer: ((PointerEvent) -> Void)?
    public var onNodeSizeChanged: ((NativeNodeID, CrossSwiftUIRuntime.Size) -> Void)?
    public var onNodeFrameChanged: ((NativeNodeID, CGRect) -> Void)?
    public var onTextChanged: ((NativeNodeID, String) -> Void)?
    public var onFocusChanged: ((NativeNodeID, Bool) -> Void)?
    public var onSubmit: ((NativeNodeID) -> Void)?
    public var onPopupDismiss: ((NativeNodeID) -> Void)?
    public var onBoolChanged: ((NativeNodeID, Bool) -> Void)?
    public var onDoubleChanged: ((NativeNodeID, Double) -> Void)?
    public var onIntChanged: ((NativeNodeID, Int) -> Void)?
    public var onScrollGeometryChanged:
      ((NativeNodeID, CrossSwiftUIRuntime.Point, CrossSwiftUIRuntime.Size, CrossSwiftUIRuntime.Size) -> Void)?
    public var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)?
    public var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onPreKeyDown: ((Int, EventModifiers) -> Bool)?
    public var onResize: ((CrossSwiftUIRuntime.Size) -> Void)?

    public var onEnvironmentChanged: (() -> Void)?
    public var environmentTransform: ((inout EnvironmentValues) -> Void)?

    private lazy var baseHostingEnvironment: EnvironmentValues = {
      var env = EnvironmentValues.hosting(
        window,
        backend: NativeAPISystemAppearance.preferredBackend(for: hostView)
      )
      env.usesNativeVirtualization = true
      env.supportsNativeVirtualGrid = false
      env.usesNativeScroll = true
      #if CROSS_SWIFTUI_DEFAULT_IOS27
        let defaultAppearance: CrossSwiftUIAppearance = .iOS27
      #else
        let defaultAppearance: CrossSwiftUIAppearance = .macOS27
      #endif
      env.configureHostAppearance(
        default: defaultAppearance,
        processEnvironment: ProcessInfo.processInfo.environment
      )
      return env
    }()
    public var environment: EnvironmentValues {
      var env = baseHostingEnvironment
      environmentTransform?(&env)
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        let appearanceChanged =
          leafEnvironment.map {
            $0.crossSwiftUIAppearance != env.crossSwiftUIAppearance
              || $0.drawsDesktopControls != env.drawsDesktopControls
          } ?? true
        if appearanceChanged {
          leafEnvironment = env
          if hasNativeLeafMeasurer {
            nativeLeafMeasurer.environment = env
          }
        }
      #endif
      return env
    }

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      private var leafEnvironment: EnvironmentValues?
      private var hasNativeLeafMeasurer = false
    #endif

    private lazy var nativeLeafMeasurer: NativeAPILeafMeasurer = {
      let measurer = NativeAPILeafMeasurer(controlMeasurer: { [weak self] request in
        self?.measureNativeControlIntrinsicSize(request)
      })
      #if os(Windows)
        measurer.usesWinUILabels = usesWinUI
        measurer.rasterScale = rasterScale
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        let env = leafEnvironment ?? environment
        measurer.environment = env
        hasNativeLeafMeasurer = true
      #endif
      return measurer
    }()
    public var leafMeasurer: (any LeafMeasurer)? { nativeLeafMeasurer }

    private let window: NativeAPI.Window
    private let hostView: NativeAPI.View
    #if os(Windows)
      private lazy var usesWinUI = hostView.backend == .winUi3
      private var centersNativeLabels: Bool { usesWinUI }
      private var titleSnaps: [NativeNodeID: Double] = [:]
      private var scrollResiduals: [NativeNodeID: CrossSwiftUIRuntime.Point] = [:]
      private var scrollPositions: [NativeNodeID: CrossSwiftUIRuntime.Point] = [:]
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      private let centersNativeLabels = true
      private var gtkRemainders: [NativeNodeID: CrossSwiftUIRuntime.Point] = [:]
    #endif
    private lazy var rasterScale: Double = {
      let scale = window.scaleFactor
      return scale.isFinite && scale > 0 ? scale : 1
    }()
    private var hostListener: NativeAPI.ListenerId?
    private var windowListener: NativeAPI.ListenerId?
    private var systemAppearanceObserver: NativeAPISystemAppearanceObserver?
    private var pendingRender: (() -> Void)?
    private var renderScheduled = false
    private var animationTick: (() -> Bool)?
    private var animationTimer: NativeAPI.RunLoopTimer?
    #if os(Linux)
      private var pendingFocusEvents: [(NativeNodeID, Bool)] = []
      private var focusDispatchTimer: NativeAPI.RunLoopTimer?
    #endif
    #if os(Windows)
      private var animationUpdateRequested = false
    #endif

    private var views: [NativeNodeID: NativeAPI.View] = [:]
    private var kinds: [NativeNodeID: NativeNodeKind] = [:]
    private var propsCache: [NativeNodeID: NativeNodeProps] = [:]
    private var nodeFrames: [NativeNodeID: CrossSwiftUIRuntime.Rect] = [:]
    private var scrollContentSizes: [NativeNodeID: CrossSwiftUIRuntime.Size] = [:]
    private var parentMap: [NativeNodeID: NativeNodeID] = [:]
    private var childOrder: [NativeNodeID: [NativeNodeID]] = [:]
    private var viewListeners: [NativeNodeID: NativeAPI.ListenerId] = [:]
    private struct InWindowPopupState {
      var bounds: CrossSwiftUIRuntime.Rect
      var interactive: Bool
      var onDismiss: () -> Void
    }
    private struct ActivePopupState {
      var window: NativeAPI.Window
      var listener: NativeAPI.ListenerId
      var contentView: NativeAPI.View?
      var pointerListener: NativeAPI.ListenerId?
      var shadowPadding: Double
      var contentSize: CrossSwiftUIRuntime.Size
      var nonInteractive: Bool
    }
    private var activePopups: [NativeNodeID: ActivePopupState] = [:]
    private var inWindowPopups: [NativeNodeID: InWindowPopupState] = [:]
    private var inWindowPopupOrder: [NativeNodeID] = []
    private var overlayRootIDs: Set<NativeNodeID> = []
    private var modalOverlayViews: Set<NativeNodeID> = []
    private var modalOverlayOrder: [NativeNodeID] = []
    private var scrollViewsWithHandler: Set<NativeNodeID> = []
    private var unmonitoredScrollViews: Set<NativeNodeID> = []
    private var lastSyncedScrollOffsets: [NativeNodeID: CrossSwiftUIRuntime.Point] = [:]
    #if os(Windows)
      private var wrappedLabels: Set<NativeNodeID> = []
    #endif
    private var appliedLabelTracking: [NativeNodeID: Double] = [:]
    private var appliedLabelDisplayText: [NativeNodeID: String] = [:]
    private var appliedLabelVerticalAlignment: [NativeNodeID: NativeAPI.TextVerticalAlignment] = [:]
    private var truncationAccessibleText: [NativeNodeID: String] = [:]
    private var pendingTruncationRefresh: Set<NativeNodeID> = []
    private var deferredLabelTextWrite: Set<NativeNodeID> = []
    private var pendingDeferredFrames: [NativeNodeID: CrossSwiftUIRuntime.Rect] = [:]
    private var virtualSlotParents: [NativeNodeID: (listID: NativeNodeID, slotID: Int64)] = [:]
    private var hostedMounts: [NativeNodeID: any _HostedViewMount] = [:]
    private var hostedBridges: [NativeNodeID: any _HostedViewBackendBridge] = [:]
    private var imageNaturalSizes: [NativeNodeID: CrossSwiftUIRuntime.Size] = [:]
    private let imageCache = TwoGenerationCache<String, NativeAPI.Image>(generationLimit: 128)
    private var canvasDrawCache: [NativeNodeID: CanvasDrawState] = [:]
    private var pendingInitialCanvasDraws: Set<NativeNodeID> = []
    private var recycledCanvasIDs: Set<NativeNodeID> = []
    private var intrinsicChromeCache: [ControlMeasureKind: CrossSwiftUIRuntime.Size] = [:]
    private var interactionTracker = DesktopInteractionStateTracker()
    private var lastRawPointerRootPoint: CrossSwiftUIRuntime.Point?
    private var nodeCapabilitiesCache: [NativeNodeID: DesktopVisualCapabilities] = [:]
    private lazy var hostRoundedCornerClippingSupport =
      hostView.getFeatureSupport(.roundedCornerClipping)
    private lazy var hostAntialiasingSupport = hostView.getFeatureSupport(.antialiasing)
    private var commitDepth = 0
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      private var commitUsesConfiguredIOS27Appearance = false
    #endif

    internal var diagnosticHostView: NativeAPI.View { hostView }
    internal var diagnosticWindow: NativeAPI.Window { window }
    internal var diagnosticRootNodeID: NativeNodeID? { rootNodeID }
    internal var diagnosticOverlayRootIDs: [NativeNodeID] { Array(overlayRootIDs) }
    internal var diagnosticAllNodeIDs: [NativeNodeID] { Array(views.keys) }
    internal func nativeView(for id: NativeNodeID) -> NativeAPI.View? { views[id] }
    internal func diagnosticNodeKind(for id: NativeNodeID) -> NativeNodeKind? { kinds[id] }
    internal func diagnosticNodeProps(for id: NativeNodeID) -> NativeNodeProps? { propsCache[id] }
    internal func diagnosticNodeFrame(for id: NativeNodeID) -> CrossSwiftUIRuntime.Rect? {
      nodeFrames[id]
    }
    internal func diagnosticParentID(for id: NativeNodeID) -> NativeNodeID? { parentMap[id] }
    internal func diagnosticChildOrder(for id: NativeNodeID) -> [NativeNodeID] {
      childOrder[id] ?? []
    }
    internal var currentRasterScale: Double { rasterScale }
    internal func nodeInteractionState(for id: NativeNodeID) -> DesktopInteractionState {
      var state = interactionTracker.state(for: id)
      if let view = views[id] {
        state.applyNative(view.interactionState)
      }
      return state
    }
    internal func nodeVisualCapabilities(for id: NativeNodeID) -> DesktopVisualCapabilities? {
      if let cached = nodeCapabilitiesCache[id] {
        return cached
      }
      guard let view = views[id], let kind = kinds[id] else { return nil }
      let isCanvas = (kind == .shape || kind == .path || kind == .gradient)
      return resolveVisualCapabilities(id: id, view: view, isCanvas: isCanvas)
    }

    internal var orderedModalOverlayIDs: [NativeNodeID] { modalOverlayOrder }
    internal func hasScrollHandlerAttached(for id: NativeNodeID) -> Bool {
      scrollViewsWithHandler.contains(id)
    }
    internal func activePopupIsNonInteractive(_ id: NativeNodeID) -> Bool {
      activePopups[id]?.nonInteractive ?? false
    }
    internal func effectiveLabelDisplayText(for id: NativeNodeID) -> String? {
      guard kinds[id] == .text, let props = propsCache[id] else { return nil }
      return appliedLabelDisplayText[id] ?? DesktopTextTruncation.logicalText(for: props)
    }
    /// The label string supplied by CrossSwift, before any additional native clipping.
    /// This opt-in probe excludes editable fields and secure labels.
    @_spi(UIParity)
    public func parityLabelEvidence(for id: NativeNodeID) -> (display: String, shortened: Bool, nativeTruncated: Bool?)? {
      guard propsCache[id]?.secure == false, let display = effectiveLabelDisplayText(for: id) else {
        return nil
      }
      guard let raw = views[id]?.diagnostics.text, !raw.isSecure else { return nil }
      return (display, hasTruncatedDisplayText(for: id), raw.hasTruncation ? raw.isTruncated : nil)
    }

    internal func hasTruncatedDisplayText(for id: NativeNodeID) -> Bool {
      appliedLabelDisplayText[id] != nil
    }
    internal func truncationAccessibilityFallback(for id: NativeNodeID) -> String? {
      truncationAccessibleText[id]
    }
    private lazy var usesNativeTruncation = hostView.getFeatureSupport(.textTruncation) == .native
    internal func nativeLabel(for id: NativeNodeID) -> NativeAPI.Label? {
      views[id] as? NativeAPI.Label
    }
    internal var supportsDesktopSingleLineTruncation: Bool {
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        return true
      #else
        return false
      #endif
    }

    private enum PooledViewBucket: Hashable {
      case container
      case text
      case canvas
    }
    private static let maxPooledViewsPerBucket = 64
    private static let maxPooledViewsTotal = 256
    private var viewPool: [PooledViewBucket: [NativeAPI.View]] = [:]
    private var pooledViewCount = 0

    private struct CanvasDrawState: Equatable {
      var width: Double
      var height: Double
      var drawing: ShapeDrawing
      var antialiasing: CanvasAntialiasingState
      var outset: Double
      var outlineWidth: Double
      var pathCommands: [Double]
      var pathFillRule: Int
      var cornerRadius: Double
      var gradient: LinearGradient.Data?
      var fillColor: CrossSwiftUIRuntime.Color?
      var strokeColor: CrossSwiftUIRuntime.Color?
      var strokeWidth: Double
      var fallbackScaleX: Double = 1.0
      var fallbackScaleY: Double = 1.0
      var fallbackRotationDegrees: Double = 0.0
    }
    private var rootNodeID: NativeNodeID?
    private var colorSchemeOverride: ColorScheme?

    public convenience init?(window: NativeAPI.Window) {
      guard let content = window.contentView else { return nil }
      self.init(view: content, window: window)
    }

    public init(view: NativeAPI.View, window: NativeAPI.Window) {
      self.window = window
      self.hostView = view
      view.setLayout(.absolute)
      #if os(Windows)
        if window.backgroundColor.a < 255 {
          view.setBackgroundColor(.transparent)
        }
      #elseif os(Linux)
        // CrossSwiftUI's default EnvironmentValues.colorScheme is .light; keep
        // GTK's palette aligned so dark OS themes (e.g. Adwaita-dark) do not
        // paint dark chrome or light-on-light text until .preferredColorScheme(.dark)
        // is explicitly requested.
        _ = NativeAPI.Application.shared.setBrightness(.light)
      #endif
      installRootListeners()
    }

    deinit {
      DesktopPerfLogger.shared?.flush()
      systemAppearanceObserver?.stop()
      for bucketViews in viewPool.values {
        for view in bucketViews {
          view.dispose()
        }
      }
      viewPool.removeAll(keepingCapacity: false)
      pooledViewCount = 0
      imageCache.removeAll(keepingCapacity: false)
      if let hostListener {
        _ = hostView.removeListener(hostListener)
      }
      if let windowListener {
        _ = window.removeListener(windowListener)
      }
    }

    private func drainViewPool() {
      for bucketViews in viewPool.values {
        for view in bucketViews {
          view.dispose()
        }
      }
      viewPool.removeAll(keepingCapacity: false)
      pooledViewCount = 0
    }

    /// Zero-overhead env-gated Layer 2 performance tracer.
    /// Enabled only when `CROSSSWIFTUI_L2_PERF_TRACE` or `CROSSSWIFTUI_PERF_TRACE` is set.
    private final class DesktopPerfLogger: @unchecked Sendable {
      static let shared: DesktopPerfLogger? = {
        let env = ProcessInfo.processInfo.environment
        let path: String?
        if let explicit = env["CROSSSWIFTUI_L2_PERF_TRACE"], !explicit.isEmpty {
          path = explicit
        } else if let shared = env["CROSSSWIFTUI_PERF_TRACE"], !shared.isEmpty {
          path = shared + ".l2.csv"
        } else {
          path = nil
        }
        guard let path else { return nil }
        return DesktopPerfLogger(path: path)
      }()

      private let startNs: UInt64 = DesktopPerfLogger.monotonicNs()
      private let lock = NSLock()
      private let handle: FileHandle
      private var buffer: [String] = []

      @inline(__always)
      private static func monotonicNs() -> UInt64 {
        #if CROSS_SWIFTUI_ESSENTIALS
          UInt64(max(0, Date().timeIntervalSinceReferenceDate * 1_000_000_000))
        #else
          DispatchTime.now().uptimeNanoseconds
        #endif
      }

      private init?(path: String) {
        let fm = FileManager.default
        if !fm.createFile(atPath: path, contents: nil) { return nil }
        guard let fh = FileHandle(forWritingAtPath: path) else { return nil }
        self.handle = fh
        self.buffer.reserveCapacity(128)
        fh.write(Data("timestamp_ms,event,duration_us,count,live_views,live_popups,live_hosted\n".utf8))
      }

      @inline(__always)
      func nowNs() -> UInt64 {
        DesktopPerfLogger.monotonicNs()
      }

      func record(
        since start: UInt64,
        event: String,
        count: Int,
        views: Int,
        popups: Int,
        hosted: Int
      ) {
        let end = DesktopPerfLogger.monotonicNs()
        let tsUs = (end &- startNs) / 1_000
        let durUs10 = (end &- start) / 100
        let tsMsWhole = tsUs / 1_000
        let tsMsFrac = tsUs % 1_000
        let durWhole = durUs10 / 10
        let durFrac = durUs10 % 10
        let tsFracStr = tsMsFrac < 10 ? "00\(tsMsFrac)" : (tsMsFrac < 100 ? "0\(tsMsFrac)" : "\(tsMsFrac)")
        lock.lock()
        buffer.append(
          "\(tsMsWhole).\(tsFracStr),\(event),\(durWhole).\(durFrac),\(count),\(views),\(popups),\(hosted)\n"
        )
        if buffer.count >= 64 {
          flushLocked()
        }
        lock.unlock()
      }

      func flush() {
        lock.lock()
        flushLocked()
        lock.unlock()
      }

      private func flushLocked() {
        guard !buffer.isEmpty else { return }
        let chunk = buffer.joined()
        buffer.removeAll(keepingCapacity: true)
        handle.write(Data(chunk.utf8))
      }
    }

    public func invalidateMeasurementCaches() {
      NativeAPI.View.releaseControlMeasureResources()
      intrinsicChromeCache.removeAll()
      nativeLeafMeasurer.invalidateCaches()
    }

    /// Read-only geometry conformance query returning `id`'s actual logical bounds
    /// relative to the root content view via `NativeAPI.View.boundsInRoot`.
    public func queryNodeBounds(_ id: NativeNodeID) -> CrossSwiftUIRuntime.Rect? {
      guard let view = views[id] else { return nil }
      let r = view.boundsInRoot
      return CrossSwiftUIRuntime.Rect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    private static func isWaylandSession() -> Bool {
      #if os(Linux)
        let env = ProcessInfo.processInfo.environment
        if let waylandDisplay = env["WAYLAND_DISPLAY"], !waylandDisplay.isEmpty {
          return true
        }
        if env["XDG_SESSION_TYPE"]?.lowercased() == "wayland" {
          return true
        }
      #endif
      return false
    }

    /// Presents or repositions an anchored popup window for `nodeID` using Layer 1
    /// (`AnchoredPopupBridge` -> `Window.clientToScreen` + `PositioningStrategy.computeAnchoredPopupLayout`
    /// + `Window.setLightDismiss(true)`).
    @discardableResult
    public func presentAnchoredPopup(
      nodeID: NativeNodeID,
      anchorID: NativeNodeID?,
      preferredEdge: CrossSwiftUIRuntime.Edge = .bottom,
      popupSize: CrossSwiftUIRuntime.Size,
      anchorPoint: CrossSwiftUIRuntime.Point? = nil,
      margin: Double = 8.0,
      gap: Double = 6.0,
      nonInteractive: Bool = false,
      onDismiss: @escaping () -> Void
    ) -> AnchoredPopupSolution? {
      let anchorRect: CrossSwiftUIRuntime.Rect
      if let anchorPoint {
        // `anchorPoint` (e.g. secondary-click location for contextMenu) is local
        // to `anchorID`; offset by `anchorID`'s root bounds to get client coords.
        if let anchorID, let anchorBounds = queryNodeBounds(anchorID) ?? nodeFrames[anchorID] {
          anchorRect = CrossSwiftUIRuntime.Rect(
            x: anchorBounds.origin.x + anchorPoint.x,
            y: anchorBounds.origin.y + anchorPoint.y,
            width: 0,
            height: 0
          )
        } else {
          anchorRect = CrossSwiftUIRuntime.Rect(
            x: anchorPoint.x,
            y: anchorPoint.y,
            width: 0,
            height: 0
          )
        }
      } else if let anchorID, let measured = queryNodeBounds(anchorID) ?? nodeFrames[anchorID] {
        anchorRect = measured
      } else {
        anchorRect = CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 0, height: 0)
      }

      // Layer 1 (`nativeapi` GTK 4) backs owned frameless non-activating popup
      // windows with a native `GtkPopover` (`xdg_popup`) on Wayland, so popups
      // position accurately AND can overflow outside the parent window.
      // Because Wayland does not expose the parent window's global monitor
      // origin (`window.getPosition()` is `(0, 0)`), pass an unconstrained
      // work area so `AnchoredPopupBridge.solve` preserves negative left/top
      // overflow coordinates and lets Wayland's `xdg_positioner` clamp/flip
      // against the real physical monitor bounds.
      let useInWindowPopup = false
      let overrideWorkArea: NativeAPI.Rectangle?
      if Self.isWaylandSession() {
        let hostOrigin = window.clientToScreen(NativeAPI.Point(x: 0, y: 0))
        overrideWorkArea = NativeAPI.Rectangle(
          x: hostOrigin.x - 10_000.0,
          y: hostOrigin.y - 10_000.0,
          width: 20_000.0,
          height: 20_000.0
        )
      } else {
        overrideWorkArea = nil
      }

      let solution = AnchoredPopupBridge.solve(
        in: window,
        anchorClientRect: anchorRect,
        popupSize: popupSize,
        preferredEdge: preferredEdge,
        margin: margin,
        gap: gap,
        workArea: overrideWorkArea
      )

      if useInWindowPopup {
        if let popupRootView = views[nodeID] {
          let isNew = inWindowPopups[nodeID] == nil
          if isNew {
            hostView.addSubview(popupRootView)
            inWindowPopupOrder.append(nodeID)
          }
          inWindowPopups[nodeID] = InWindowPopupState(
            bounds: solution.clientBounds,
            interactive: !nonInteractive,
            onDismiss: onDismiss
          )
          popupRootView.setHitTestVisible(!nonInteractive)
          popupRootView.setFrame(
            NativeAPI.Rectangle(
              x: solution.clientBounds.origin.x,
              y: solution.clientBounds.origin.y,
              width: max(1, solution.clientBounds.width),
              height: max(1, solution.clientBounds.height)
            )
          )
        }
        return solution
      }

      // Reserve transparent margin around popup content so its own drop shadow
      // (including shadowLg with y=10, blur=30 on menus/popovers) renders
      // unclipped inside the borderless transparent popup window.
      let shadowPad: Double = computePopupShadowPadding(
        nodeID: nodeID,
        nonInteractive: nonInteractive
      )

      if var existing = activePopups[nodeID] {
        existing.shadowPadding = shadowPad
        existing.contentSize = solution.screenBounds.size
        if existing.nonInteractive != nonInteractive {
          existing.nonInteractive = nonInteractive
          existing.window.setFocusable(!nonInteractive)
          _ = existing.window.setIgnoreMouseEvents(nonInteractive, forward: false)
        }
        activePopups[nodeID] = existing
        existing.window.setContentBounds(
          NativeAPI.Rectangle(
            x: solution.screenBounds.origin.x - shadowPad,
            y: solution.screenBounds.origin.y - shadowPad,
            width: solution.screenBounds.width + shadowPad * 2.0,
            height: solution.screenBounds.height + shadowPad * 2.0
          )
        )
        if let popupRootView = views[nodeID] {
          popupRootView.setFrame(
            NativeAPI.Rectangle(
              x: shadowPad,
              y: shadowPad,
              width: solution.screenBounds.width,
              height: solution.screenBounds.height
            )
          )
        }
        return solution
      }

      guard let popupWindow = NativeAPI.Window.create() else {
        return solution
      }
      let listener = AnchoredPopupBridge.configurePopupWindow(
        popupWindow,
        owner: window,
        solution: solution,
        lightDismiss: !nonInteractive,
        shadowPadding: shadowPad
      ) { [weak self] in
        MainActor.assumeIsolated {
          self?.dismissAnchoredPopup(nodeID: nodeID)
          onDismiss()
        }
      }
      if nonInteractive {
        popupWindow.setFocusable(false)
        _ = popupWindow.setIgnoreMouseEvents(true, forward: false)
      }
      var popupContentView: NativeAPI.View?
      var popupPointerListener: NativeAPI.ListenerId?
      if let popupRootView = views[nodeID], let content = popupWindow.contentView {
        content.setLayout(.absolute)
        content.setBackgroundColor(.transparent)
        content.addSubview(popupRootView)
        popupRootView.setFrame(
          NativeAPI.Rectangle(
            x: shadowPad,
            y: shadowPad,
            width: solution.screenBounds.width,
            height: solution.screenBounds.height
          )
        )
        popupContentView = content
        if !nonInteractive {
          popupPointerListener = content.addListener { [weak self] event in
            MainActor.assumeIsolated {
              switch event {
              case .pointer(_, let kind, let rootX, let rootY, let modifiers, clickCount: _):
                let pad = self?.activePopups[nodeID]?.shadowPadding ?? shadowPad
                let localX = rootX - pad
                let localY = rootY - pad
                // Clicks in the transparent shadow gutter outside the popup
                // panel should dismiss the popup cleanly.
                if (kind == .down || kind == .secondaryDown),
                  let size = self?.activePopups[nodeID]?.contentSize,
                  (localX < 0 || localY < 0 || localX > size.width || localY > size.height)
                {
                  self?.dismissAnchoredPopup(nodeID: nodeID)
                  onDismiss()
                  return
                }
                // Layer 3 hit-tests popup overlays in host-root coordinates at
                // `nodeFrames[nodeID].origin`, while popup content reports local coords.
                let origin = self?.nodeFrames[nodeID]?.origin ?? .zero
                self?.dispatchRawPointer(
                  kind: kind,
                  rootX: localX + origin.x,
                  rootY: localY + origin.y,
                  modifiers: modifiers
                )
              case .key(_, let keyCode, let keyDown, let modifiers, _, request: _) where keyDown:
                _ = self?.onPreKeyDown?(Int(keyCode), EventModifiers(rawValue: Int(modifiers)))
              default:
                break
              }
            }
          }
        }
      }
      // Show without activating so tooltips, menus, and popovers never steal
      // focus from the main owner window on Windows or Linux X11.
      popupWindow.showInactive()
      activePopups[nodeID] = ActivePopupState(
        window: popupWindow,
        listener: listener,
        contentView: popupContentView,
        pointerListener: popupPointerListener,
        shadowPadding: shadowPad,
        contentSize: solution.screenBounds.size,
        nonInteractive: nonInteractive
      )
      return solution
    }

    private func computePopupShadowPadding(
      nodeID: NativeNodeID,
      nonInteractive: Bool
    ) -> Double {
      var maxSpread: Double = 0
      func visit(_ id: NativeNodeID, depth: Int) {
        if let p = propsCache[id], p.shadowColor != nil, p.shadowRadius > 0 {
          // SwiftUI shadow radius is blur/2; reserve 2.5x radius plus offset
          // so GTK 4 CSS and WinUI 3 Gaussian tails fade to zero unclipped.
          let offset = max(abs(p.shadowOffsetX), abs(p.shadowOffsetY))
          maxSpread = max(maxSpread, ceil(offset + p.shadowRadius * 2.5))
        }
        guard depth < 2, let kids = childOrder[id] else { return }
        for childID in kids {
          visit(childID, depth: depth + 1)
        }
      }
      visit(nodeID, depth: 0)
      if maxSpread > 0 {
        return DesktopPixelRounding.ceilToPixel(min(64.0, max(20.0, maxSpread)), scale: rasterScale)
      }
      return nonInteractive ? 24.0 : 48.0
    }

    /// Dismisses and disposes any active Layer-1 popup window owned by `nodeID`.
    public func dismissAnchoredPopup(nodeID: NativeNodeID) {
      if inWindowPopups.removeValue(forKey: nodeID) != nil {
        inWindowPopupOrder.removeAll { $0 == nodeID }
        if let view = views[nodeID] {
          _ = hostView.removeSubview(view)
        }
        return
      }
      guard let entry = activePopups.removeValue(forKey: nodeID) else { return }
      if let content = entry.contentView {
        if let ptrListener = entry.pointerListener {
          _ = content.removeListener(ptrListener)
        }
        if let view = views[nodeID] {
          _ = content.removeSubview(view)
        }
      }
      _ = entry.window.removeListener(entry.listener)
      #if os(Linux)
        // Close before hiding so GTK 4's gtk_window_close() sees the mapped
        // window and destroys its X11/Wayland surface without touching a
        // destroyed widget via a subsequent hide().
        if !entry.window.close() {
          entry.window.hide()
        }
      #else
        entry.window.hide()
        _ = entry.window.close()
      #endif
    }

    private func refreshFrameInsets() {
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        let cs = window.contentSize
        let previous = baseHostingEnvironment.desktopFrameInsets
        // Only count client-side decoration contained in the logical window.
        // A window manager may add external borders around the same content.
        let outer = window.size
        let frame = window.frameInsets
        if window.titleBarStyle == .normal, frame.top > 0,
          abs(cs.width + frame.left + frame.right - outer.width) < 1,
          abs(cs.height + frame.top + frame.bottom - outer.height) < 1
        {
          baseHostingEnvironment.desktopFrameInsets = CrossSwiftUIRuntime.EdgeInsets(
            top: frame.top, leading: frame.left, bottom: frame.bottom, trailing: frame.right)
        } else {
          baseHostingEnvironment.desktopFrameInsets = .zero
        }
        // A GTK window maps after the first mount. Its content size may
        // already be current, so resize alone need not re-evaluate the split.
        if previous != baseHostingEnvironment.desktopFrameInsets {
          onEnvironmentChanged?()
        }
      #endif
    }

    private func refreshRasterScaleIfNeeded() {
      let scale = window.scaleFactor
      guard scale.isFinite, scale > 0, rasterScale != scale else { return }
      #if os(Windows)
        let previousScale = rasterScale
      #endif
      rasterScale = scale
      #if os(Windows)
        nativeLeafMeasurer.rasterScale = scale
        refreshScrollOrigins()
      #endif
      invalidateMeasurementCaches()
      var redraw: [(NativeNodeID, CrossSwiftUIRuntime.Rect)] = []
      for (id, state) in canvasDrawCache
      where state.antialiasing.needsRedrawOnScaleChange(stroke: state.drawing.stroke) {
        if let frame = nodeFrames[id] { redraw.append((id, frame)) }
      }
      for (id, _) in redraw { pendingInitialCanvasDraws.insert(id) }
      #if os(Windows)
        for (id, kind) in kinds where kind == .text || (usesWinUI && kind == .textField) {
          if kind == .textField, let props = propsCache[id],
            let field = views[id] as? NativeAPI.TextField,
            let size = Self.winUIEditorPointSizeOnScaleChange(props, from: previousScale, to: scale)
          {
            field.setFontSize(size)
          }
          if let frame = nodeFrames[id] {
            redraw.append((id, frame))
          }
          if kind == .text, let props = propsCache[id], usesDisplayTruncation(props) {
            pendingTruncationRefresh.insert(id)
          }
        }
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        for (id, kind) in kinds where kind == .text {
          if let props = propsCache[id], usesDisplayTruncation(props) {
            pendingTruncationRefresh.insert(id)
          }
        }
      #endif
      batchSetFrames(redraw)
      flushPendingLabelTruncations()
    }

    public func syncSize() {
      refreshRasterScaleIfNeeded()
      refreshFrameInsets()
      updateWindowActivation(NativeAPISystemAppearance.fallbackWindowActive(for: window))
      let cs = window.contentSize
      if cs.width > 0 && cs.height > 0 {
        onResize?(CrossSwiftUIRuntime.Size(width: cs.width, height: cs.height))
      }
    }

    public func setContentLayout(offsetX: Double, offsetY: Double, width: Double, height: Double) {
      hostView.setFrame(
        NativeAPI.Rectangle(
          x: offsetX,
          y: offsetY,
          width: max(1, width),
          height: max(1, height)
        )
      )
    }

    public func resize(width: Double, height: Double) {
      let current = hostView.frame
      hostView.setFrame(
        NativeAPI.Rectangle(
          x: current.x,
          y: current.y,
          width: max(1, width),
          height: max(1, height)
        )
      )
    }

    public func setBackgroundColor(_ color: CrossSwiftUIRuntime.Color?) {
      if let color {
        hostView.setBackgroundColor(Self.nativeColor(color))
      } else {
        hostView.setBackgroundColor(.transparent)
      }
    }

    public func focusPrimaryInput() {
      for (id, kind) in kinds where kind == .textField {
        if let view = views[id] {
          view.focus()
          return
        }
      }
    }

    public func scrollToOffset(
      scrollNodeID: NativeNodeID,
      x: Double,
      y: Double,
      animated: Bool = false
    ) {
      if let scroll = views[scrollNodeID] as? NativeAPI.ScrollView {
        scroll.setScrollOffset(NativeAPI.Point(x: x, y: y), animated: animated)
        let pt = CrossSwiftUIRuntime.Point(x: x, y: y)
        lastSyncedScrollOffsets[scrollNodeID] = pt
        #if os(Windows)
          if usesWinUI { scrollPositions[scrollNodeID] = pt }
        #endif
      }
    }

    public func requestRender(_ render: @escaping () -> Void) -> Bool {
      pendingRender = render
      guard !renderScheduled else { return true }
      renderScheduled = true
      #if CROSS_SWIFTUI_ESSENTIALS
        Task { @MainActor [weak self] in
          guard let self else { return }
          self.renderScheduled = false
          let block = self.pendingRender
          self.pendingRender = nil
          block?()
        }
      #else
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          self.renderScheduled = false
          let block = self.pendingRender
          self.pendingRender = nil
          block?()
        }
      #endif
      return true
    }

    public func requestAnimationFrame(_ tick: @escaping () -> Bool) -> Bool {
      animationTick = tick
      #if os(Windows)
        // Drive Windows animations on NativeAPI's DWM-refresh-synced high-res
        // waitable timer (`View.requestUpdate` -> `.updating`) to avoid Win32
        // SetTimer's 31.25ms (32 FPS) tick quantization and WM_TIMER starvation.
        if animationUpdateRequested {
          return true
        }
        if hostView.requestUpdate() {
          animationUpdateRequested = true
          return true
        }
      #endif
      guard animationTimer == nil else { return true }
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        animationTimer = NativeAPI.RunLoopTimer(frameOf: hostView) { [weak self] in
          self?.runAnimationTick()
        }
        if animationTimer != nil { return true }
      #endif
      // Keep a UI-loop fallback when the host cannot register a frame source.
      animationTimer = NativeAPI.RunLoopTimer(milliseconds: 16) { [weak self] in
        self?.runAnimationTick()
      }
      return true
    }

    private func runAnimationTick() {
      // The callback can request a different animation before returning.
      // Preserve that request even when the current animation finishes.
      let tick = animationTick
      animationTick = nil
      if tick?() == true, animationTick == nil { animationTick = tick }
      if animationTick == nil {
        animationTimer?.invalidate()
        animationTimer = nil
      }
    }

    #if os(Linux)
      /// Defers GTK 4 focus/blur delivery to the next main-loop turn so a
      /// synchronous SwiftUI re-render cannot mutate or remove controllers
      /// while `gtk_widget_run_controllers` is still walking its GList.
      private func enqueueLinuxFocus(_ id: NativeNodeID, focused: Bool) {
        pendingFocusEvents.append((id, focused))
        guard focusDispatchTimer == nil else { return }
        focusDispatchTimer = NativeAPI.RunLoopTimer(milliseconds: 1) { [weak self] in
          guard let self else { return }
          self.focusDispatchTimer?.invalidate()
          self.focusDispatchTimer = nil
          let events = self.pendingFocusEvents
          self.pendingFocusEvents.removeAll()
          for (nodeID, isFocused) in events {
            guard self.views[nodeID] != nil else { continue }
            self.onFocusChanged?(nodeID, isFocused)
          }
        }
      }

      private func defaultLinuxPrimaryColor(for scheme: ColorScheme? = nil) -> NativeAPI.Color {
        NativeAPISystemAppearance.defaultPrimaryTextColor(
          appearance: baseHostingEnvironment.crossSwiftUIAppearance,
          scheme: scheme ?? colorSchemeOverride,
          snapshot: baseHostingEnvironment.nativeSystemAppearance
        )
      }

      private func defaultLinuxTextFieldColor(props: NativeNodeProps) -> NativeAPI.Color {
        NativeAPISystemAppearance.defaultTextFieldTextColor(
          appearance: baseHostingEnvironment.crossSwiftUIAppearance,
          scheme: props.colorSchemeOverride ?? colorSchemeOverride,
          enabled: props.enabled,
          snapshot: baseHostingEnvironment.nativeSystemAppearance
        )
      }
    #endif

    public func setColorScheme(_ scheme: ColorScheme?) {
      colorSchemeOverride = scheme
      #if os(Windows)
        let brightness = NativeAPISystemAppearance.nativeBrightness(
          for: scheme,
          defaultToLightWhenNil: false
        )
        _ = NativeAPI.Application.shared.setBrightness(brightness)
        if NativeAPI.Window.isBrightnessSupported() {
          _ = window.setBrightness(brightness)
        }
        if let refreshed = systemAppearanceObserver?.refresh(),
          baseHostingEnvironment.applySystemAppearanceSnapshot(
            refreshed,
            preservesColorSchemeOverride: colorSchemeOverride != nil
          )
        {
          onEnvironmentChanged?()
        }
        if window.backgroundColor.a < 255 {
          // Preserve transparent backdrop on frameless/overlay windows so
          // .preferredColorScheme() updates WinUI control theme without
          // painting an opaque slab over the desktop.
          hostView.setBackgroundColor(.transparent)
        } else if let scheme {
          hostView.setBackgroundColor(
            NativeAPISystemAppearance.defaultWindowBackgroundColor(
              appearance: baseHostingEnvironment.crossSwiftUIAppearance,
              scheme: scheme,
              snapshot: baseHostingEnvironment.nativeSystemAppearance
            )
          )
        }
      #elseif os(Linux)
        let brightness = NativeAPISystemAppearance.nativeBrightness(
          for: scheme,
          defaultToLightWhenNil: true
        )
        _ = NativeAPI.Application.shared.setBrightness(brightness)
        if NativeAPI.Window.isBrightnessSupported() {
          _ = window.setBrightness(brightness)
        }
        if let refreshed = systemAppearanceObserver?.refresh(),
          baseHostingEnvironment.applySystemAppearanceSnapshot(
            refreshed,
            preservesColorSchemeOverride: colorSchemeOverride != nil
          )
        {
          onEnvironmentChanged?()
        }
        let primary = defaultLinuxPrimaryColor()
        #if !CROSS_SWIFTUI_HARMONY
          // GTK supplies its own header. Keep the native drag, system menu
          // and window controls when the app explicitly requests an appearance.
          if window.titleBarStyle == .normal {
            if let scheme {
              let colors = NativeAPISystemAppearance.defaultTitleBarColors(
                appearance: baseHostingEnvironment.crossSwiftUIAppearance,
                scheme: scheme,
                snapshot: baseHostingEnvironment.nativeSystemAppearance
              )
              _ = window.setTitleBarColors(colors.background, foreground: colors.foreground)
            } else {
              _ = window.resetTitleBarColors()
            }
          }
        #endif
        for (id, kind) in kinds {
          guard let props = propsCache[id], props.foreground == nil else { continue }
          if kind == .text, let label = views[id] as? NativeAPI.Label {
            label.setTextColor(primary)
            if !props.textRuns.isEmpty || labelUsesSyntheticRun(props) {
              applyLabelProps(id: id, label, changed: .foreground, props: props)
            }
          } else if kind == .textField, let tf = views[id] as? NativeAPI.TextField {
            tf.setTextColor(defaultLinuxTextFieldColor(props: props))
          }
        }
      #endif
    }

    public func syncHostedView(id: NativeNodeID, adapter: AnyObject?) {
      guard let adapter else {
        hostedBridges.removeValue(forKey: id)
        hostedMounts.removeValue(forKey: id)?.dismantle()
        return
      }
      guard let bridge = adapter as? _HostedViewBackendBridge else { return }
      let frame = rootCGRect(for: id)
      if let view = views[id], let surface = bridge.materialSurface() {
        view.setBackgroundColor(Self.nativeColor(surface.fillColor))
        view.setBorder(Self.nativeColor(surface.borderColor), width: 1.0)
        view.setCornerRadius(surface.cornerRadius)
      }
      hostedBridges[id] = bridge
      if let existing = hostedMounts[id] {
        bridge.updateMount(existing, frame: frame)
      } else {
        hostedMounts[id] = bridge.createMount(frame: frame)
      }
    }

    private func rootCGRect(for id: NativeNodeID) -> CGRect {
      if let measured = queryNodeBounds(id), measured.width > 0 || measured.height > 0 {
        return CGRect(
          x: measured.origin.x,
          y: measured.origin.y,
          width: measured.width,
          height: measured.height
        )
      }
      var rect = nodeFrames[id] ?? .zero
      var parent = parentMap[id]
      var guardDepth = 0
      while let pid = parent, guardDepth < 256 {
        if let pframe = nodeFrames[pid] {
          rect.origin.x += pframe.origin.x
          rect.origin.y += pframe.origin.y
        }
        parent = parentMap[pid]
        guardDepth += 1
      }
      return CGRect(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
    }

    private func presentOrUpdateOverlayPopup(id: NativeNodeID) {
      guard let props = propsCache[id], props.popupStyle > 0 else { return }
      let frameSize = nodeFrames[id]?.size ?? CrossSwiftUIRuntime.Size(width: 240, height: 180)
      let popupSize = CrossSwiftUIRuntime.Size(
        width: max(1, frameSize.width),
        height: max(1, frameSize.height)
      )
      let preferredEdge: CrossSwiftUIRuntime.Edge
      if props.popupStyle == 3 {
        // Right-click context menus open below the cursor (flipping upward only
        // when near the bottom of the screen).
        preferredEdge = .bottom
      } else {
        // SwiftUI `arrowEdge` names the edge of the *popover* where the arrow
        // attaches, which is the opposite side of the anchor button:
        // arrowEdge .top -> popover sits below (.bottom) the anchor, etc.
        switch props.popupEdge {
        case 0: preferredEdge = .bottom
        case 1: preferredEdge = .top
        case 2: preferredEdge = .trailing
        case 3: preferredEdge = .leading
        default: preferredEdge = .bottom
        }
      }
      let anchorPoint: CrossSwiftUIRuntime.Point? =
        props.hasPopupPoint
        ? CrossSwiftUIRuntime.Point(x: props.popupPointX, y: props.popupPointY)
        : nil
      _ = presentAnchoredPopup(
        nodeID: id,
        anchorID: props.popupAnchorID,
        preferredEdge: preferredEdge,
        popupSize: popupSize,
        anchorPoint: anchorPoint,
        nonInteractive: !props.hitTesting,
        onDismiss: { [weak self] in
          self?.onPopupDismiss?(id)
        }
      )
    }

    // MARK: - NativeNodeBackend mutations & batch layout

    public func beginCommit() {
      commitDepth += 1
      if commitDepth == 1 {
        #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
          let usesIOS27 = environment.usesConfiguredIOS27Appearance
          if usesIOS27 != commitUsesConfiguredIOS27Appearance {
            commitUsesConfiguredIOS27Appearance = usesIOS27
            for (id, kind) in kinds where kind == .shape {
              if let fill = propsCache[id]?.background ?? propsCache[id]?.foreground, fill.opacity > 0, fill.opacity < 1 {
                pendingInitialCanvasDraws.insert(id)
              }
            }
          }
        #endif
        NativeAPI.View.beginUpdates()
      }
    }

    public func endCommit() {
      guard commitDepth > 0 else { return }
      commitDepth -= 1
      if commitDepth == 0 {
        flushPendingDeferredFrames()
        flushPendingLabelTruncations()
        flushPendingCanvasInitialDraws()
        NativeAPI.View.endUpdates(true)
      }
    }

    private func scheduleDeferredFrameUpdate(id: NativeNodeID, rect: CrossSwiftUIRuntime.Rect) {
      if commitDepth > 0 {
        pendingDeferredFrames[id] = rect
      } else {
        batchSetFrames([(id, rect)])
      }
    }

    private func flushPendingDeferredFrames() {
      guard !pendingDeferredFrames.isEmpty else { return }
      let batch = pendingDeferredFrames.map { ($0.key, $0.value) }
      pendingDeferredFrames.removeAll(keepingCapacity: true)
      batchSetFrames(batch)
    }

    private func flushPendingCanvasInitialDraws() {
      guard !pendingInitialCanvasDraws.isEmpty else { return }
      let pending = pendingInitialCanvasDraws
      pendingInitialCanvasDraws.removeAll(keepingCapacity: true)
      for id in pending {
        if let canvas = views[id] as? NativeAPI.CanvasView, let props = propsCache[id] {
          applyCanvasDrawing(id: id, canvas, kind: kinds[id] ?? .shape, props: props, frame: nodeFrames[id])
        }
      }
    }

    public func apply(_ mutations: [NativeMutation]) {
      guard !mutations.isEmpty else { return }
      let perf = DesktopPerfLogger.shared
      let t0 = perf?.nowNs() ?? 0
      let startedBatch = commitDepth == 0
      if startedBatch {
        beginCommit()
      }
      defer {
        if startedBatch {
          endCommit()
        }
        perf?.record(
          since: t0,
          event: "applyMutations",
          count: mutations.count,
          views: views.count,
          popups: activePopups.count,
          hosted: hostedMounts.count
        )
      }

      for mutation in mutations {
        switch mutation {
        case .create(let id, let kind, let props):
          createNode(id: id, kind: kind, props: props)
        case .insert(let id, let parent, let index):
          insertNode(id: id, parent: parent, index: index)
        case .move(let id, let parent, let index):
          moveNode(id: id, parent: parent, index: index)
        case .remove(let id):
          removeNode(id: id)
        case .updateProps(let id, let changed, let props):
          updateNodeProps(id: id, changed: changed, props: props)
        case .setRoot(let id):
          setRootNode(id: id)
        case .scrollToItem(let listID, let index):
          if let list = views[listID] as? NativeAPI.VirtualList {
            list.scrollToIndex(CInt(index), animated: false)
          }
        }
      }
    }

    private func canvasOutset(_ props: NativeNodeProps) -> Double {
      guard !props.clipped, props.gradient == nil else { return 0 }
      // GTK allocates children on the logical grid, Win32 on device pixels.
      #if os(Windows)
        let grid = rasterScale
      #else
        let grid = 1.0
      #endif
      return props.shapeDrawing.paintOutset(lineWidth: props.borderWidth, allocationScale: grid)
    }

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      // WinUI Border insets its child canvas by the pixel-rounded stroke.
      // Keep the editor at its resting origin when the focus ring thickens.
      nonisolated static func winUIFieldBorderDelta(width: Double, scale: Double) -> Double {
        let resting = DesktopTextFieldMetrics.restingBorderWidth
        guard width > resting, width.isFinite, scale.isFinite, scale > 0 else { return 0 }
        return ((width * scale).rounded() - (resting * scale).rounded()) / scale
      }

      nonisolated static func winUIEditorPointSize(_ props: NativeNodeProps, scale: Double) -> Double {
        let font = props.font ?? .body
        let size = Double(font.size)
        guard props.hasDesktopFieldChrome, props.plainTextField, !props.multiline, !props.secure,
          font.family == Font.body.family, !font.isItalic, font.weight == .regular,
          size >= 12, size < 16, scale.isFinite, scale >= 1,
          (size * scale).truncatingRemainder(dividingBy: 1) == 0.5
        else { return size }
        // At an exact half-pixel, text and placeholder baselines diverge.
        // Bias the native font by 1/64 DIP only at that tie. Keep both the
        // SwiftUI layout size and the editor font stable while typing.
        return size - 1.0 / 64
      }

      nonisolated static func winUIEditorPointSizeRefresh(
        previous: NativeNodeProps?,
        current: NativeNodeProps,
        changed: NativePropFields,
        scale: Double
      ) -> Double? {
        guard !changed.contains(.font), changed.contains(.textFieldFlags) else { return nil }
        let next = winUIEditorPointSize(current, scale: scale)
        guard let previous else { return next }
        return winUIEditorPointSize(previous, scale: scale) != next ? next : nil
      }

      nonisolated static func winUIEditorPointSizeOnScaleChange(
        _ props: NativeNodeProps,
        from previousScale: Double,
        to scale: Double
      ) -> Double? {
        let next = winUIEditorPointSize(props, scale: scale)
        return winUIEditorPointSize(props, scale: previousScale) != next ? next : nil
      }

      // Only offset the transparent editor. SwiftUI draws its surrounding frame.
      // WinUI's password bullets sit lower than its placeholder text.
      nonisolated static func winUISingleLineTextFieldYOffset(
        _ props: NativeNodeProps, scale: Double = 1
      ) -> Double {
        guard props.hasDesktopFieldChrome, props.plainTextField, !props.multiline
        else { return 0 }
        if props.text.isEmpty, !props.placeholder.isEmpty,
          winUIEditorPointSize(props, scale: scale) != Double((props.font ?? .body).size)
        {
          return -1.25 - 1 / scale
        }
        return props.secure && !props.text.isEmpty ? -2.5 : -1.25
      }

      nonisolated static func needsDeferredWinUITextFieldFrameUpdate(
        previous: NativeNodeProps,
        current: NativeNodeProps,
        changed: NativePropFields,
        scale: Double
      ) -> Bool {
        guard !changed.isDisjoint(with: [.text, .placeholder, .font, .textFieldFlags]) else {
          return false
        }
        return winUISingleLineTextFieldYOffset(previous, scale: scale)
          != winUISingleLineTextFieldYOffset(current, scale: scale)
      }

      /// Pure native-frame resolver for desktop nodes, isolating Win32 GDI label
      /// baseline/height adjustments from WinUI, Linux, and non-text views.
      nonisolated static func resolvedNativeFrame(
        kind: NativeNodeKind,
        logicalRect: CrossSwiftUIRuntime.Rect,
        offset: CrossSwiftUIRuntime.Point = .zero,
        outset: Double = 0,
        usesWinUI: Bool,
        centersNativeLabels: Bool,
        winUIOverflow: () -> Double = { 0 },
        gdiAdjustment: () -> NativeAPILeafMeasurer.LabelFrameAdjustment = { .zero },
        winUITextFieldYOffset: () -> Double = { 0 }
      ) -> NativeAPI.Rectangle {
        var adjustedRect = logicalRect
        if kind == .text {
          if centersNativeLabels {
            adjustedRect.origin.y -= winUIOverflow()
          } else if !usesWinUI {
            adjustedRect = gdiAdjustment().applied(to: logicalRect)
          }
        } else if kind == .textField, usesWinUI {
          adjustedRect.origin.y += winUITextFieldYOffset()
        }
        return NativeAPI.Rectangle(
          x: adjustedRect.origin.x + offset.x - outset,
          y: adjustedRect.origin.y + offset.y - outset,
          width: max(0, adjustedRect.width + 2 * outset),
          height: max(0, adjustedRect.height + 2 * outset)
        )
      }

      /// Returns whether a Win32 GDI label requires a deferred native frame update
      /// after a property mutation that left its logical layout frame unchanged.
      nonisolated static func needsDeferredGDILabelFrameUpdate(
        kind: NativeNodeKind,
        usesWinUI: Bool,
        changed: NativePropFields,
        previousAdjustment: @autoclosure () -> NativeAPILeafMeasurer.LabelFrameAdjustment,
        currentAdjustment: @autoclosure () -> NativeAPILeafMeasurer.LabelFrameAdjustment
      ) -> Bool {
        guard kind == .text, !usesWinUI,
          !changed.isDisjoint(with: [.font, .text, .clip, .background])
        else { return false }
        return previousAdjustment() != currentAdjustment()
      }

      /// Returns whether a Linux GTK label requires a deferred native frame update
      /// after a property mutation that left its logical layout frame unchanged.
      nonisolated static func needsDeferredLinuxLabelFrameUpdate(
        kind: NativeNodeKind,
        centersNativeLabels: Bool,
        changed: NativePropFields,
        previousAdjustment: @autoclosure () -> NativeAPILeafMeasurer.LabelFrameAdjustment,
        currentAdjustment: @autoclosure () -> NativeAPILeafMeasurer.LabelFrameAdjustment
      ) -> Bool {
        guard kind == .text, centersNativeLabels,
          !changed.isDisjoint(with: [.font, .text, .clip, .background, .border])
        else { return false }
        return previousAdjustment() != currentAdjustment()
      }
    #endif

    #if os(Windows)
      nonisolated static func hasButtonAncestor(
        of id: NativeNodeID,
        parentMap: [NativeNodeID: NativeNodeID],
        kinds: [NativeNodeID: NativeNodeKind]
      ) -> Bool {
        var current = parentMap[id]
        var remaining = parentMap.count
        while let parent = current, remaining > 0 {
          if kinds[parent] == .button { return true }
          current = parentMap[parent]
          remaining -= 1
        }
        return false
      }

      // Mixed-size baseline rows keep their exact typographic baseline without
      // an extra upward pixel shift so cap-bottoms stay flush across sizes.
      private func winUILabelOverflow(
        _ id: NativeNodeID, props: NativeNodeProps, height: Double, width: Double? = nil
      ) -> Double {
        let title = parentMap[id].flatMap { kinds[$0] } == .button
        let isControlTitle = title || Self.hasButtonAncestor(of: id, parentMap: parentMap, kinds: kinds)
        return nativeLeafMeasurer.labelOverflow(
          props, height: height, isButtonTitle: title, isControlTitle: isControlTitle,
          titleSnap: titleSnaps[id] ?? 0, width: width)
      }

      private func updateLabelOriginIfNeeded(
        _ id: NativeNodeID, previous: NativeNodeProps, current: NativeNodeProps
      ) {
        guard centersNativeLabels, let rect = nodeFrames[id] else { return }
        if winUILabelOverflow(id, props: previous, height: rect.height, width: rect.width)
          != winUILabelOverflow(id, props: current, height: rect.height, width: rect.width)
          || nativeLeafMeasurer.winUILabelHeightExpansion(
            previous, height: rect.height, width: rect.width)
            != nativeLeafMeasurer.winUILabelHeightExpansion(
              current, height: rect.height, width: rect.width)
          || (usesWinUI
            && nativeLeafMeasurer.winUILabelXOffset(previous)
              != nativeLeafMeasurer.winUILabelXOffset(current))
        {
          scheduleDeferredFrameUpdate(id: id, rect: rect)
        }
      }
    #endif

    private func applyLabelVerticalAlignment(
      _ id: NativeNodeID,
      placement: DesktopLabelVerticalPlacement
    ) {
      guard let label = views[id] as? NativeAPI.Label else { return }
      let desired = placement.nativeAlignment
      let previous = appliedLabelVerticalAlignment[id] ?? .top
      guard previous != desired else { return }
      label.setTextVerticalAlignment(desired)
      appliedLabelVerticalAlignment[id] = (desired == .top) ? nil : desired
    }

    private func resolveLabelPlacement(
      _ id: NativeNodeID,
      props: NativeNodeProps,
      logicalWidth: Double,
      logicalHeight: Double,
      manualYOffset: Double,
      manualHeightExpansion: Double = 0,
      expectedBackend: NativeAPI.ViewBackend? = nil
    ) -> DesktopLabelVerticalPlacement {
      if manualYOffset != 0 || manualHeightExpansion > 0 {
        return DesktopLabelAlignmentPolicy.resolve(
          logicalHeight: logicalHeight,
          manualYOffset: manualYOffset,
          manualHeightExpansion: manualHeightExpansion,
          measuredLayout: nil,
          expectedBackend: expectedBackend,
          allowNativeCentering: false
        )
      }
      // Only query `label.textLayoutMetrics` when the logical box is taller than
      // the font size by more than the centering threshold, avoiding per-frame
      // layout queries for tight single-line labels.
      let baseFontSize = Double((props.font ?? .body).size)
      let measured: NativeAPI.TextLayoutMetrics?
      let committedFrameWidth: Double?
      if logicalHeight > baseFontSize + DesktopLabelAlignmentPolicy.verticalCenterSlackThreshold,
        let label = views[id] as? NativeAPI.Label
      {
        committedFrameWidth = label.frame.width
        measured = label.textLayoutMetrics
      } else {
        committedFrameWidth = nil
        measured = nil
      }
      return DesktopLabelAlignmentPolicy.resolve(
        logicalHeight: logicalHeight,
        manualYOffset: 0,
        manualHeightExpansion: 0,
        measuredLayout: measured,
        expectedBackend: expectedBackend,
        allowNativeCentering: true,
        logicalWidth: logicalWidth,
        nativeFrameWidth: committedFrameWidth,
        isSingleLine: props.lineLimit == 1
      )
    }

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      private func updateLabelTracking(_ id: NativeNodeID, props: NativeNodeProps, width: Double) {
        guard props.textRuns.isEmpty, let label = views[id] as? NativeAPI.Label else { return }
        let tracking = nativeLeafMeasurer.labelTracking(props, width: width)
        if tracking != (appliedLabelTracking[id] ?? 0) {
          label.setTracking(tracking)
          appliedLabelTracking[id] = tracking
        }
      }
    #endif

    private func nativeFrame(
      _ id: NativeNodeID, _ rect: CrossSwiftUIRuntime.Rect, offset: CrossSwiftUIRuntime.Point = .zero
    ) -> NativeAPI.Rectangle {
      let effectiveRect: CrossSwiftUIRuntime.Rect
      if kinds[id] == .image, propsCache[id]?.aspectFit == true,
        let natural = imageNaturalSizes[id], natural.width > 0 && natural.height > 0
      {
        effectiveRect = DesktopPixelRounding.snapLogicalRect(
          Self.aspectFitRect(natural: natural, inside: rect),
          scale: rasterScale
        )
      } else {
        effectiveRect = rect
      }
      let outset = kinds[id] == .shape ? propsCache[id].map(canvasOutset) ?? 0 : 0
      #if os(Windows)
        var nativeOffset = offset
        if usesWinUI, kinds[id] == .textField, propsCache[id]?.hasDesktopFieldChrome == true,
          let parent = parentMap[id], let chrome = propsCache[parent]
        {
          let delta = Self.winUIFieldBorderDelta(width: chrome.borderWidth, scale: rasterScale)
          nativeOffset.x -= delta
          nativeOffset.y -= delta
        }
        if kinds[id] == .text, let props = propsCache[id] {
          if usesWinUI, props.lineLimit == nil {
            updateWrappedLabel(id, props: props, width: effectiveRect.width)
          } else if usesWinUI, (props.lineLimit == 1 && props.truncationMode != .head)
            || nativeLeafMeasurer.usesParagraphSpacing(props)
          {
            updateLabelTracking(id, props: props, width: effectiveRect.width)
          }
          let placement: DesktopLabelVerticalPlacement
          if centersNativeLabels {
            let overflow = winUILabelOverflow(
              id, props: props, height: effectiveRect.height, width: effectiveRect.width)
            let heightExpansion = nativeLeafMeasurer.winUILabelHeightExpansion(
              props, height: effectiveRect.height, width: effectiveRect.width)
            placement = resolveLabelPlacement(
              id,
              props: props,
              logicalWidth: effectiveRect.width,
              logicalHeight: effectiveRect.height,
              manualYOffset: -overflow,
              manualHeightExpansion: heightExpansion,
              expectedBackend: usesWinUI ? .winUi3 : .native
            )
          } else {
            let gdi = nativeLeafMeasurer.gdiLabelFrameAdjustment(
              props, height: effectiveRect.height, scale: rasterScale)
            placement = resolveLabelPlacement(
              id,
              props: props,
              logicalWidth: effectiveRect.width,
              logicalHeight: effectiveRect.height,
              manualYOffset: gdi.yOffset,
              manualHeightExpansion: gdi.heightExpansion,
              expectedBackend: .native
            )
          }
          applyLabelVerticalAlignment(id, placement: placement)
          let xOffset = usesWinUI ? nativeLeafMeasurer.winUILabelXOffset(props) : 0
          return NativeAPI.Rectangle(
            x: effectiveRect.origin.x + xOffset + nativeOffset.x - outset,
            y: effectiveRect.origin.y + placement.frameYOffset + nativeOffset.y - outset,
            width: max(0, effectiveRect.width + max(0, -xOffset) + 2 * outset),
            height: max(0, effectiveRect.height + placement.frameHeightExpansion + 2 * outset)
          )
        }
        return Self.resolvedNativeFrame(
          kind: kinds[id] ?? .container,
          logicalRect: effectiveRect,
          offset: nativeOffset,
          outset: outset,
          usesWinUI: usesWinUI,
          centersNativeLabels: centersNativeLabels,
          winUIOverflow: { 0 },
          gdiAdjustment: { .zero },
          winUITextFieldYOffset: {
            guard let props = propsCache[id] else { return 0 }
            return Self.winUISingleLineTextFieldYOffset(props, scale: rasterScale)
          }
        )
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        var nativeWidth = effectiveRect.width
        var nativeY = effectiveRect.origin.y
        var nativeHeight = effectiveRect.height
        if kinds[id] == .text, let props = propsCache[id] {
          if usesNativeTruncation {
            nativeWidth -= nativeLeafMeasurer.linuxEllipsisInset(props, width: effectiveRect.width)
          }
          if (props.lineLimit == 1 && props.truncationMode != .tail)
            || nativeLeafMeasurer.usesParagraphSpacing(props)
          {
            updateLabelTracking(id, props: props, width: effectiveRect.width)
          }
          let adjustment = centersNativeLabels
            ? nativeLeafMeasurer.linuxLabelFrameAdjustment(
              props, height: effectiveRect.height, width: effectiveRect.width)
            : .zero
          let placement = resolveLabelPlacement(
            id,
            props: props,
            logicalWidth: effectiveRect.width,
            logicalHeight: effectiveRect.height,
            manualYOffset: adjustment.yOffset,
            manualHeightExpansion: adjustment.heightExpansion,
            expectedBackend: .native
          )
          applyLabelVerticalAlignment(id, placement: placement)
          nativeY += placement.frameYOffset
          nativeHeight += placement.frameHeightExpansion
        }
        return NativeAPI.Rectangle(
          x: effectiveRect.origin.x + offset.x - outset,
          y: nativeY + offset.y - outset,
          width: max(0, nativeWidth + 2 * outset),
          height: max(0, nativeHeight + 2 * outset)
        )
      #else
        return NativeAPI.Rectangle(
          x: effectiveRect.origin.x + offset.x - outset,
          y: effectiveRect.origin.y + offset.y - outset,
          width: max(0, effectiveRect.width + 2 * outset),
          height: max(0, effectiveRect.height + 2 * outset)
        )
      #endif
    }

    #if os(Windows)
      static func scrollResidual(_ position: Double, scale: Double) -> Double {
        guard scale > 0, scale.isFinite else { return 0 }
        let pixels = position * scale
        return (pixels - pixels.rounded()) / scale
      }

      // A padded button can round downwards on the pixel grid. Its title
      // already has a downward optical shift. Deduct the part contributed
      // by the button, preserving the common baseline of titles in a row.
      nonisolated static func winUITitleSnap(y: Double, scale: Double) -> Double {
        guard y.isFinite, scale.isFinite, scale > 0 else { return 0 }
        let pixels = y * scale
        return max(0, pixels.rounded() - pixels) / scale
      }

      // Only track padded direct titles. Finish after the frame batch, as
      // the parent or a retained ancestor can move without a label update.
      private func compensateTitleOrigins(
        _ updates: inout [NativeAPI.ViewFrameUpdate], indices: [NativeNodeID: Int]
      ) {
        for (id, previous) in titleSnaps {
          var y = 0.0
          var current = parentMap[id]
          while let parent = current {
            y += nodeFrames[parent]?.origin.y ?? 0
            current = parentMap[parent]
          }
          let snap = Self.winUITitleSnap(y: y, scale: rasterScale)
          guard snap != previous, let rect = nodeFrames[id], let view = views[id] else { continue }
          titleSnaps[id] = snap
          let frame = nativeFrame(id, rect)
          if let index = indices[id] {
            updates[index].frame = frame
          } else {
            updates.append(.init(viewId: view.id, frame: frame))
          }
        }
      }

      // ScrollContentPresenter snaps the content visual to physical pixels after
      // layout. Offset just its direct children, leaving logical frames, scroll
      // extents and the gesture tree unchanged. Resolve after the entire batch
      // because ancestors can move independently and in any order.
      private func compensateScrollOrigins(
        _ updates: inout [NativeAPI.ViewFrameUpdate], indices: [NativeNodeID: Int]
      ) {
        guard !scrollResiduals.isEmpty else { return }
        let origin = hostView.boundsInRoot
        for (scroll, previous) in scrollResiduals {
          var x = origin.x
          var y = origin.y
          var current: NativeNodeID? = scroll
          while let id = current {
            if let frame = nodeFrames[id] {
              x += frame.origin.x
              y += frame.origin.y
            }
            if id != scroll {
              let scrolled: CrossSwiftUIRuntime.Point?
              if let tracked = scrollPositions[id] {
                scrolled = tracked
              } else if let sv = views[id] as? NativeAPI.ScrollView {
                let raw = sv.scrollOffset
                scrolled = .init(x: raw.x, y: raw.y)
              } else {
                scrolled = nil
              }
              if let scrolled {
                x -= scrolled.x
                y -= scrolled.y
              }
            }
            current = parentMap[id]
          }
          let offset = CrossSwiftUIRuntime.Point(
            x: Self.scrollResidual(x, scale: rasterScale), y: Self.scrollResidual(y, scale: rasterScale))
          if offset != previous { scrollResiduals[scroll] = offset }
          if offset == .zero && previous == .zero { continue }
          for child in childOrder[scroll] ?? [] {
            if let index = indices[child] {
              updates[index].frame.x += offset.x
              updates[index].frame.y += offset.y
            } else if previous != offset, let rect = nodeFrames[child], let view = views[child] {
              updates.append(.init(viewId: view.id, frame: nativeFrame(child, rect, offset: offset)))
            }
          }
        }
      }

      private func refreshScrollOrigins() {
        var updates: [NativeAPI.ViewFrameUpdate] = []
        compensateScrollOrigins(&updates, indices: [:])
        if !updates.isEmpty { NativeAPI.View.setFrames(updates) }
      }
    #endif

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      // GtkFixed uses integer coordinates relative to each parent. Round
      // once in root space, so three 0.4 pt offsets add up to one pixel.
      // Pass only the fractional remainder to children. An ancestor-only
      // move can change a retained child's allocation without a layout edit.
      private func snapGtkOrigins(
        _ updates: inout [NativeAPI.ViewFrameUpdate], ids: [NativeNodeID]
      ) {
        var cache: [NativeNodeID: CrossSwiftUIRuntime.Point] = [:]
        func remainder(_ id: NativeNodeID?) -> CrossSwiftUIRuntime.Point {
          guard let id, virtualSlotParents[id] == nil, let frame = nodeFrames[id] else { return .zero }
          if let value = cache[id] { return value }
          let parent = remainder(parentMap[id])
          let x = parent.x + frame.origin.x
          let y = parent.y + frame.origin.y
          let value = CrossSwiftUIRuntime.Point(x: x - floor(x + 0.5), y: y - floor(y + 0.5))
          cache[id] = value
          return value
        }

        var queue = ids
        var scheduled = Set(ids)
        var index = 0
        while index < queue.count {
          let id = queue[index]
          let parent = remainder(parentMap[id])
          let x = updates[index].frame.x + parent.x
          let y = updates[index].frame.y + parent.y
          updates[index].frame.x = floor(x + 0.5)
          updates[index].frame.y = floor(y + 0.5)
          index += 1
          let current = remainder(id)
          guard current != (gtkRemainders[id] ?? .zero) else { continue }
          gtkRemainders[id] = current == .zero ? nil : current
          for child in childOrder[id] ?? [] {
            guard virtualSlotParents[child] == nil, let rect = nodeFrames[child],
              let view = views[child], scheduled.insert(child).inserted
            else { continue }
            queue.append(child)
            updates.append(.init(viewId: view.id, frame: nativeFrame(child, rect)))
          }
        }
      }
    #endif

    public func batchSetFrames(_ updates: [(NativeNodeID, CrossSwiftUIRuntime.Rect)]) {
      let mergedUpdates: [(NativeNodeID, CrossSwiftUIRuntime.Rect)]
      if pendingDeferredFrames.isEmpty {
        mergedUpdates = updates
      } else {
        var combined = updates
        let explicitIDs = Set(updates.map(\.0))
        for (id, rect) in pendingDeferredFrames where !explicitIDs.contains(id) {
          combined.append((id, rect))
        }
        pendingDeferredFrames.removeAll(keepingCapacity: true)
        mergedUpdates = combined
      }
      guard !mergedUpdates.isEmpty else { return }
      let perf = DesktopPerfLogger.shared
      let t0 = perf?.nowNs() ?? 0
      let startedBatch = commitDepth == 0
      if startedBatch {
        beginCommit()
      }
      defer {
        if startedBatch {
          endCommit()
        }
        perf?.record(
          since: t0,
          event: "batchSetFrames",
          count: mergedUpdates.count,
          views: views.count,
          popups: activePopups.count,
          hosted: hostedMounts.count
        )
      }
      var nativeUpdates: [NativeAPI.ViewFrameUpdate] = []
      nativeUpdates.reserveCapacity(mergedUpdates.count)
      var canvasRefreshIDs: [NativeNodeID] = []
      var popupRefreshIDs: [NativeNodeID] = []
      var hostedRefreshIDs: [NativeNodeID] = []
      #if os(Windows)
        var originIndices: [NativeNodeID: Int] = [:]
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        var gtkIDs: [NativeNodeID] = []
        gtkIDs.reserveCapacity(mergedUpdates.count)
      #endif

      for (id, rect) in mergedUpdates {
        let prevFrame = nodeFrames[id]
        nodeFrames[id] = rect
        guard let view = views[id] else { continue }
        if kinds[id] == .text,
          let props = propsCache[id],
          usesDisplayTruncation(props),
          prevFrame == nil || prevFrame?.width != rect.width
        {
          pendingTruncationRefresh.insert(id)
        }
        if overlayRootIDs.contains(id), (propsCache[id]?.popupStyle ?? 0) > 0 {
          popupRefreshIDs.append(id)
          continue
        }
        if let slotBinding = virtualSlotParents[id] {
          // VirtualList owns each slot root's (x, y) position in viewport space;
          // updating its frame directly would reset it to (0, 0) and stack rows.
          if let list = views[slotBinding.listID] as? NativeAPI.VirtualList {
            let isVertical = propsCache[slotBinding.listID]?.virtualListAxis != .horizontal
            let extent = isVertical ? rect.height : rect.width
            if extent > 0 {
              list.setSlotExtent(slotBinding.slotID, extent: extent)
            }
          }
          continue
        }
        #if os(Windows)
          if usesWinUI, kinds[id] == .text {
            if rect.minY > 0, let parent = parentMap[id], kinds[parent] == .button {
              if titleSnaps[id] == nil { titleSnaps[id] = 0 }
              originIndices[id] = nativeUpdates.count
            } else {
              titleSnaps[id] = nil
            }
          }
        #endif
        let nativeRect = nativeFrame(id, rect)
        #if os(Windows)
          if let parent = parentMap[id], scrollResiduals[parent] != nil {
            originIndices[id] = nativeUpdates.count
          }
        #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
          gtkIDs.append(id)
        #endif
        nativeUpdates.append(NativeAPI.ViewFrameUpdate(viewId: view.id, frame: nativeRect))
        if let kind = kinds[id], kind == .gradient || kind == .shape || kind == .path {
          let sizeChanged =
            prevFrame == nil || prevFrame?.width != rect.width || prevFrame?.height != rect.height
          if sizeChanged || canvasDrawCache[id] == nil || pendingInitialCanvasDraws.contains(id) {
            canvasRefreshIDs.append(id)
          }
        }
        if hostedMounts[id] != nil {
          hostedRefreshIDs.append(id)
        }
      }

      #if os(Windows)
        compensateTitleOrigins(&nativeUpdates, indices: originIndices)
        compensateScrollOrigins(&nativeUpdates, indices: originIndices)
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        snapGtkOrigins(&nativeUpdates, ids: gtkIDs)
      #endif
      if !nativeUpdates.isEmpty {
        NativeAPI.View.setFrames(nativeUpdates)
      }

      if !canvasRefreshIDs.isEmpty {
        let ct0 = perf?.nowNs() ?? 0
        for id in canvasRefreshIDs {
          if let canvas = views[id] as? NativeAPI.CanvasView, let props = propsCache[id] {
            applyCanvasDrawing(id: id, canvas, kind: kinds[id] ?? .shape, props: props, frame: nodeFrames[id])
          }
        }
        perf?.record(
          since: ct0,
          event: "canvasRefresh",
          count: canvasRefreshIDs.count,
          views: views.count,
          popups: activePopups.count,
          hosted: hostedMounts.count
        )
      }

      for id in popupRefreshIDs {
        presentOrUpdateOverlayPopup(id: id)
      }

      for id in hostedRefreshIDs {
        if let mount = hostedMounts[id], let bridge = hostedBridges[id] {
          bridge.updateMount(mount, frame: rootCGRect(for: id))
        }
      }
    }

    public func setScrollContentSize(_ scrollID: NativeNodeID, size: CrossSwiftUIRuntime.Size) {
      scrollContentSizes[scrollID] = size
      if let scroll = views[scrollID] as? NativeAPI.ScrollView {
        scroll.setContentSize(NativeAPI.Size(width: max(0, size.width), height: max(0, size.height)))
      }
    }

    public func setVirtualSlotExtent(_ listID: NativeNodeID, slotID: UInt64, extent: Double) {
      guard extent > 0, let list = views[listID] as? NativeAPI.VirtualList else { return }
      list.setSlotExtent(Int64(bitPattern: slotID), extent: extent)
    }

    public func virtualSlotFrame(_ listID: NativeNodeID, slotID: UInt64) -> CrossSwiftUIRuntime.Rect? {
      guard let list = views[listID] as? NativeAPI.VirtualList else { return nil }
      let rect = list.getSlotFrame(Int64(bitPattern: slotID))
      guard rect.width > 0 || rect.height > 0 else { return nil }
      return CrossSwiftUIRuntime.Rect(
        x: rect.x,
        y: rect.y,
        width: rect.width,
        height: rect.height
      )
    }

    // MARK: - Root & window listeners

    private func installRootListeners() {
      hostListener = hostView.addListener { [weak self] event in
        MainActor.assumeIsolated {
          self?.handleHostViewEvent(event)
        }
      }
      systemAppearanceObserver = NativeAPISystemAppearanceObserver(
        window: window,
        backend: NativeAPISystemAppearance.preferredBackend(for: hostView)
      ) { [weak self] snapshot, _ in
        guard let self else { return }
        if self.baseHostingEnvironment.applySystemAppearanceSnapshot(
          snapshot,
          preservesColorSchemeOverride: self.colorSchemeOverride != nil
        ) {
          self.onEnvironmentChanged?()
        }
      }
      windowListener = window.addListener { [weak self] event in
        MainActor.assumeIsolated {
          if case .becameKey = event {
            self?.updateWindowActivation(true)
          } else if case .resignedKey = event {
            self?.updateWindowActivation(false)
          } else if case .focused = event, !NativeAPI.Window.isKeyWindowSupported() {
            self?.updateWindowActivation(true)
          } else if case .blurred = event, !NativeAPI.Window.isKeyWindowSupported() {
            self?.updateWindowActivation(false)
          } else if case .resized = event {
            self?.syncSize()
          } else if case .scaleFactorChanged(_, let scale) = event {
            #if os(Windows)
              let previousScale = self?.rasterScale ?? 1
            #endif
            let scaleChanged: Bool
            if let self, scale.isFinite, scale > 0, self.rasterScale != scale {
              scaleChanged = true
              self.rasterScale = scale
              #if os(Windows)
                self.nativeLeafMeasurer.rasterScale = scale
              #endif
            } else {
              scaleChanged = false
            }
            self?.refreshFrameInsets()
            self?.invalidateMeasurementCaches()
            if let self, scaleChanged {
              #if os(Windows)
                self.refreshScrollOrigins()
              #endif
              var redraw: [(NativeNodeID, CrossSwiftUIRuntime.Rect)] = []
              for (id, state) in self.canvasDrawCache
              where state.antialiasing.needsRedrawOnScaleChange(stroke: state.drawing.stroke) {
                if let frame = self.nodeFrames[id] { redraw.append((id, frame)) }
              }
              for (id, _) in redraw { self.pendingInitialCanvasDraws.insert(id) }
              #if os(Windows)
                // The logical rect may not change when switching displays.
                // Refresh native baselines and editor rounding at the new DPI.
                for (id, kind) in self.kinds where kind == .text || (self.usesWinUI && kind == .textField) {
                  if kind == .textField, let props = self.propsCache[id],
                    let field = self.views[id] as? NativeAPI.TextField,
                    let size = Self.winUIEditorPointSizeOnScaleChange(props, from: previousScale, to: scale)
                  {
                    field.setFontSize(size)
                  }
                  if let frame = self.nodeFrames[id] {
                    redraw.append((id, frame))
                  }
                  if kind == .text, let props = self.propsCache[id], self.usesDisplayTruncation(props) {
                    self.pendingTruncationRefresh.insert(id)
                  }
                }
              #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
                for (id, kind) in self.kinds where kind == .text {
                  if let props = self.propsCache[id], self.usesDisplayTruncation(props) {
                    self.pendingTruncationRefresh.insert(id)
                  }
                }
              #endif
              self.batchSetFrames(redraw)
              self.flushPendingLabelTruncations()
            }
          } else if case .closed = event {
            DesktopPerfLogger.shared?.flush()
            self?.systemAppearanceObserver?.invalidate()
            self?.systemAppearanceObserver = nil
            self?.drainViewPool()
            self?.imageCache.removeAll(keepingCapacity: false)
            NativeAPI.View.releaseControlMeasureResources()
          }
        }
      }
    }

    private func updateWindowActivation(_ active: Bool) {
      refreshFrameInsets()
      if !active {
        onRawPointer?(
          PointerEvent(
            kind: .cancel,
            location: lastRawPointerRootPoint ?? .zero,
            timestamp: Date.timeIntervalSinceReferenceDate,
            modifiers: []
          )
        )
      }
      let clearedHovers = interactionTracker.updateWindowActivation(active)
      for id in clearedHovers {
        onHover?(id, false)
      }
      _ = systemAppearanceObserver?.reconcileWindowActive(active)
      if var snapshot = baseHostingEnvironment.nativeSystemAppearance, snapshot.windowActive != active {
        snapshot.windowActive = active
        baseHostingEnvironment.nativeSystemAppearance = snapshot
      }
      guard baseHostingEnvironment.desktopWindowActive != active else { return }
      baseHostingEnvironment.desktopWindowActive = active
      onEnvironmentChanged?()
    }

    private func hitNativeOSButton(at rootPoint: CrossSwiftUIRuntime.Point) -> NativeNodeID? {
      for (id, kind) in kinds where kind == .button {
        guard let props = propsCache[id], !props.isStyledButton,
          !props.hasDragSource,
          props.enabled, props.visible, props.hitTesting,
          views[id] is NativeAPI.Button
        else { continue }
        let bounds = rootCGRect(for: id)
        if rootPoint.x >= Double(bounds.minX) && rootPoint.x < Double(bounds.maxX)
          && rootPoint.y >= Double(bounds.minY) && rootPoint.y < Double(bounds.maxY)
        {
          return id
        }
      }
      return nil
    }

    private func rawPointerCoversNode(_ id: NativeNodeID) -> Bool {
      guard let pt = lastRawPointerRootPoint else { return false }
      let bounds = rootCGRect(for: id)
      return pt.x >= Double(bounds.minX) && pt.x < Double(bounds.maxX)
        && pt.y >= Double(bounds.minY) && pt.y < Double(bounds.maxY)
    }

    private func isNativeInteractiveControl(kind: NativeNodeKind, props: NativeNodeProps) -> Bool {
      switch kind {
      case .button: return !props.isStyledButton
      case .textField, .toggle, .checkbox, .slider, .picker: return true
      default: return false
      }
    }

    private func dispatchInteractionFocus(_ id: NativeNodeID, focused: Bool) {
      #if os(Linux)
        enqueueLinuxFocus(id, focused: focused)
      #else
        onFocusChanged?(id, focused)
      #endif
    }

    private func handleNativeControlEvent(
      id: NativeNodeID,
      kind: NativeNodeKind,
      event: NativeAPI.ViewEvent
    ) {
      guard views[id] != nil else { return }
      switch event {
      case .interactionStateChanged(_, let nativeState):
        let props = propsCache[id]
        let isNativeCtrl = props.map { isNativeInteractiveControl(kind: kind, props: $0) } ?? false
        let transition = interactionTracker.applyNativeInteractionState(
          id: id,
          nativeState: nativeState,
          props: props,
          isNativeControl: isNativeCtrl,
          rawPointerCoversNode: rawPointerCoversNode(id)
        )
        if let hovered = transition.hoverChanged {
          onHover?(id, hovered)
        }
        if let focused = transition.focusChanged {
          dispatchInteractionFocus(id, focused: focused)
        }
      case .focused:
        #if !os(macOS) && canImport(CrossAppKit)
          // Let the AppKit field editor proxy selection and IME queries to this input.
          if kind == .textField {
            NSTextView.noteNativeEditorFocus(views[id], focused: true)
          }
        #endif
        if let focused = interactionTracker.applyFocusEvent(
          id: id, focused: true, props: propsCache[id])
        {
          dispatchInteractionFocus(id, focused: focused)
        }
      case .blurred:
        #if !os(macOS) && canImport(CrossAppKit)
          if kind == .textField {
            NSTextView.noteNativeEditorFocus(views[id], focused: false)
          }
        #endif
        if let focused = interactionTracker.applyFocusEvent(
          id: id, focused: false, props: propsCache[id])
        {
          dispatchInteractionFocus(id, focused: focused)
        }
      case .buttonClicked where kind == .button:
        if interactionTracker.acceptNativeButtonClick(
          id: id,
          props: propsCache[id],
          timestamp: Date.timeIntervalSinceReferenceDate
        ) {
          onTap?(id)
        }
      case .textFieldChanged(_, let text) where kind == .textField:
        onTextChanged?(id, text ?? "")
      case .textFieldSubmitted where kind == .textField:
        onSubmit?(id)
      default:
        break
      }
    }

    private func installNativeControlListener(
      id: NativeNodeID,
      view: NativeAPI.View,
      kind: NativeNodeKind
    ) {
      viewListeners[id] = view.addListener { [weak self] event in
        MainActor.assumeIsolated {
          self?.handleNativeControlEvent(id: id, kind: kind, event: event)
        }
      }
    }

    private func resolveVisualCapabilities(
      id: NativeNodeID,
      view: NativeAPI.View,
      isCanvas: Bool
    ) -> DesktopVisualCapabilities {
      if let cached = nodeCapabilitiesCache[id] {
        return cached
      }
      #if os(Windows)
        let isWindows = true
        let isLinux = false
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        let isWindows = false
        let isLinux = true
      #else
        let isWindows = false
        let isLinux = false
      #endif
      let capabilities = DesktopVisualCapabilityResolver.resolveCapabilities(
        backend: view.backend,
        roundedCornerClipping: view.getFeatureSupport(.roundedCornerClipping),
        antialiasing: isCanvas ? view.getFeatureSupport(.antialiasing) : hostAntialiasingSupport,
        isCanvas: isCanvas,
        isWindows: isWindows,
        isLinux: isLinux,
        hostRoundedCornerClipping: hostRoundedCornerClippingSupport
      )
      nodeCapabilitiesCache[id] = capabilities
      return capabilities
    }

    private func handleHostViewEvent(_ event: NativeAPI.ViewEvent) {
      switch event {
      case .resized(_, let newSize):
        refreshFrameInsets()
        if newSize.width > 0 && newSize.height > 0 {
          let perf = DesktopPerfLogger.shared
          let t0 = perf?.nowNs() ?? 0
          onResize?(CrossSwiftUIRuntime.Size(width: newSize.width, height: newSize.height))
          perf?.record(
            since: t0,
            event: "resize",
            count: 1,
            views: views.count,
            popups: activePopups.count,
            hosted: hostedMounts.count
          )
        }
      case .pointer(_, let kind, let rootX, let rootY, let modifiers, clickCount: _):
        if kind == .leave {
          lastRawPointerRootPoint = nil
          for clearedID in interactionTracker.handleRawPointerHoverLeave() {
            onHover?(clearedID, false)
          }
        } else {
          lastRawPointerRootPoint = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
        }
        if !inWindowPopupOrder.isEmpty {
          var hasInteractivePopup = false
          for popupID in inWindowPopupOrder.reversed() {
            guard let entry = inWindowPopups[popupID], entry.interactive else { continue }
            hasInteractivePopup = true
            let b = entry.bounds
            if rootX >= b.minX && rootX <= b.maxX && rootY >= b.minY && rootY <= b.maxY {
              // Map host-space pointer coords into Layer 3's overlay coordinate frame.
              let origin = nodeFrames[popupID]?.origin ?? .zero
              let mappedX = (rootX - b.origin.x) + origin.x
              let mappedY = (rootY - b.origin.y) + origin.y
              dispatchRawPointer(kind: kind, rootX: mappedX, rootY: mappedY, modifiers: modifiers)
              return
            }
          }
          if hasInteractivePopup {
            if kind == .down || kind == .secondaryDown {
              let openIDs = inWindowPopupOrder.filter { inWindowPopups[$0]?.interactive == true }
              for popupID in openIDs {
                let dismiss = inWindowPopups[popupID]?.onDismiss
                dismissAnchoredPopup(nodeID: popupID)
                dismiss?()
              }
              return
            }
            if kind == .move || kind == .enter {
              dispatchRawPointer(kind: .leave, rootX: -1e6, rootY: -1e6, modifiers: modifiers)
              return
            }
          }
        }
        if (kind == .down || kind == .secondaryDown) && !activePopups.isEmpty {
          let interactiveIDs = activePopups.compactMap { $0.value.nonInteractive ? nil : $0.key }
          if !interactiveIDs.isEmpty {
            // Clicking anywhere on the owner window while an interactive anchored
            // popup is open dismisses it and swallows the click.
            for popupID in interactiveIDs {
              dismissAnchoredPopup(nodeID: popupID)
              onPopupDismiss?(popupID)
            }
            return
          }
          // Non-interactive popups (e.g. hover tooltips) dismiss on click without
          // swallowing the click so the underlying owner-window control receives it.
          let nonInteractiveIDs = Array(activePopups.keys)
          for popupID in nonInteractiveIDs {
            dismissAnchoredPopup(nodeID: popupID)
            onPopupDismiss?(popupID)
          }
        }
        syncUnmonitoredScrollOffsetsIfNeeded()
        if kind == .down || kind == .up || kind == .cancel || kind == .leave {
          let hitButtonID = (kind == .down || kind == .up)
            ? hitNativeOSButton(at: CrossSwiftUIRuntime.Point(x: rootX, y: rootY))
            : nil
          if interactionTracker.shouldSuppressRawPointerForNativeButton(
            kind: kind, hitNativeButtonID: hitButtonID)
          {
            return
          }
        }
        if kind == .move, let perf = DesktopPerfLogger.shared {
          let t0 = perf.nowNs()
          dispatchRawPointer(kind: kind, rootX: rootX, rootY: rootY, modifiers: modifiers)
          perf.record(
            since: t0,
            event: "pointerMove",
            count: 1,
            views: views.count,
            popups: activePopups.count,
            hosted: hostedMounts.count
          )
        } else {
          dispatchRawPointer(kind: kind, rootX: rootX, rootY: rootY, modifiers: modifiers)
        }
      case .key(_, let keyCode, let keyDown, let modifiers, _, request: _) where keyDown:
        if keyCode == 0xff1b || keyCode == 27 {
          let openIDs = inWindowPopupOrder.filter { inWindowPopups[$0]?.interactive == true }
          if !openIDs.isEmpty {
            for popupID in openIDs {
              let dismiss = inWindowPopups[popupID]?.onDismiss
              dismissAnchoredPopup(nodeID: popupID)
              dismiss?()
            }
            return
          }
          if onPreKeyDown == nil {
            onRawPointer?(
              PointerEvent(
                kind: .cancel,
                location: lastRawPointerRootPoint ?? .zero,
                timestamp: Date.timeIntervalSinceReferenceDate,
                modifiers: []
              )
            )
            return
          }
        }
        _ = onPreKeyDown?(Int(keyCode), EventModifiers(rawValue: Int(modifiers)))
      #if os(Windows)
        case .updating:
          animationUpdateRequested = false
          guard let tick = animationTick else { return }
          let keepGoing = tick()
          if keepGoing, let activeTick = animationTick, !animationUpdateRequested {
            if hostView.requestUpdate() {
              animationUpdateRequested = true
            } else {
              _ = requestAnimationFrame(activeTick)
            }
          } else if !keepGoing {
            animationTick = nil
          }
      #endif
      default:
        break
      }
    }

    private func syncUnmonitoredScrollOffsetsIfNeeded() {
      guard !unmonitoredScrollViews.isEmpty else { return }
      for scrollID in unmonitoredScrollViews {
        guard let scroll = views[scrollID] as? NativeAPI.ScrollView else { continue }
        let raw = scroll.scrollOffset
        let pt = CrossSwiftUIRuntime.Point(x: raw.x, y: raw.y)
        if lastSyncedScrollOffsets[scrollID] != pt {
          lastSyncedScrollOffsets[scrollID] = pt
          #if os(Windows)
            if usesWinUI { scrollPositions[scrollID] = pt }
          #endif
          let viewport = nodeFrames[scrollID]?.size ?? .zero
          let contentSize = scrollContentSizes[scrollID] ?? viewport
          onScrollGeometryChanged?(scrollID, pt, contentSize, viewport)
        }
      }
    }

    private func dispatchRawPointer(
      kind: NativeAPI.ViewPointerEventKind,
      rootX: Double,
      rootY: Double,
      modifiers: CInt
    ) {
      let mapped: PointerEventKind
      let location: CrossSwiftUIRuntime.Point
      switch kind {
      case .down:
        mapped = .down
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .move:
        mapped = .move
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .up:
        mapped = .up
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .cancel:
        mapped = .cancel
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .enter:
        mapped = .hover
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .leave:
        // Window/popup leave clears all hover & tooltips immediately.
        mapped = .hoverExit
        location = CrossSwiftUIRuntime.Point(x: -1e6, y: -1e6)
      case .secondaryDown:
        mapped = .secondaryDown
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      }
      onRawPointer?(
        PointerEvent(
          kind: mapped,
          location: location,
          timestamp: Date.timeIntervalSinceReferenceDate,
          modifiers: EventModifiers(rawValue: Int(modifiers))
        )
      )
    }

    // MARK: - Node lifecycle

    private func createNode(id: NativeNodeID, kind: NativeNodeKind, props: NativeNodeProps) {
      guard let view = makeNativeView(id: id, kind: kind, props: props) else { return }
      views[id] = view
      kinds[id] = kind
      #if os(Windows)
        if kind == .scrollView && usesWinUI { scrollResiduals[id] = .zero }
      #endif
      propsCache[id] = props
      childOrder[id] = []
      let initialNativeState = isNativeInteractiveControl(kind: kind, props: props)
        ? view.interactionState : nil
      interactionTracker.registerNode(
        id: id,
        kind: kind,
        props: props,
        windowActive: baseHostingEnvironment.desktopWindowActive,
        nativeState: initialNativeState
      )
      applyProps(id: id, view: view, kind: kind, changed: .all, props: props, isInitial: true)
    }

    private func dequeuePooledView(bucket: PooledViewBucket) -> NativeAPI.View? {
      guard var list = viewPool[bucket], let view = list.popLast() else { return nil }
      viewPool[bucket] = list
      pooledViewCount -= 1
      return view
    }

    private func pooledBucket(
      for view: NativeAPI.View,
      kind: NativeNodeKind?
    ) -> PooledViewBucket? {
      guard let kind else { return nil }
      switch kind {
      case .container, .vStack, .hStack, .zStack, .spacer, .grid, .button:
        return type(of: view) == NativeAPI.View.self ? .container : nil
      case .text:
        return view is NativeAPI.Label ? .text : nil
      case .shape, .path, .gradient:
        return view is NativeAPI.CanvasView ? .canvas : nil
      default:
        return nil
      }
    }

    private func tryRecycleView(
      _ view: NativeAPI.View,
      kind: NativeNodeKind?,
      prevProps: NativeNodeProps?,
      hadListener: Bool,
      wasOverlay: Bool,
      wasVirtualSlotRoot: Bool,
      hadTruncatedDisplayText: Bool = false,
      hadTruncationAccessibility: Bool = false,
      hadNonTopVerticalAlignment: Bool = false
    ) -> Bool {
      #if os(Linux)
        if hadTruncationAccessibility {
          return false
        }
      #endif
      guard !hadListener, !wasOverlay, !wasVirtualSlotRoot,
        pooledViewCount < Self.maxPooledViewsTotal,
        let bucket = pooledBucket(for: view, kind: kind),
        (viewPool[bucket]?.count ?? 0) < Self.maxPooledViewsPerBucket
      else {
        return false
      }

      if let parent = view.parent {
        _ = parent.removeSubview(view)
      }
      if view.subviewCount > 0 {
        view.clearSubviews()
      }

      if prevProps == nil || prevProps?.visible == false {
        view.setVisible(true)
      }
      if prevProps == nil || prevProps?.enabled == false {
        view.setEnabled(true)
      }
      if prevProps == nil || prevProps?.hitTesting == false || prevProps?.visible == false
        || bucket == .canvas
      {
        view.setHitTestVisible(true)
      }
      if prevProps == nil || prevProps?.opacity != 1.0 {
        view.setOpacity(1.0)
      }
      if bucket != .canvas {
        if prevProps == nil || prevProps?.background != nil {
          view.setBackgroundColor(.transparent)
        }
        if prevProps == nil || (prevProps?.borderWidth ?? 0) > 0 {
          view.setBorder(.transparent, width: 0)
        }
        if prevProps == nil || (prevProps?.cornerRadius ?? 0) > 0 {
          view.setCornerRadius(0)
        }
      } else if prevProps == nil || (prevProps?.clipped == true && (prevProps?.cornerRadius ?? 0) > 0) {
        view.setCornerRadius(0)
      }
      if prevProps == nil || prevProps?.clipped == true {
        view.setClipToBounds(false)
      }
      if prevProps == nil || (prevProps?.shadowColor != nil && (prevProps?.shadowRadius ?? 0) > 0) {
        view.clearShadow()
      }
      if prevProps == nil
        || prevProps?.scaleX != 1 || prevProps?.scaleY != 1 || prevProps?.rotationDegrees != 0
      {
        view.resetTransform()
      }
      if prevProps == nil || !(prevProps?.tooltip.isEmpty ?? true) {
        view.setTooltip(nil)
      }
      if prevProps == nil || !(prevProps?.accessibilityLabel.isEmpty ?? true)
        || hadTruncationAccessibility
      {
        view.setAccessibilityLabel(nil)
      }
      view.setFrame(NativeAPI.Rectangle(x: 0, y: 0, width: 0, height: 0))

      switch bucket {
      case .container:
        view.setLayout(.absolute)
      case .text:
        if let label = view as? NativeAPI.Label {
          let hadRuns =
            prevProps == nil
            || !(prevProps?.textRuns.isEmpty ?? true)
            || prevProps.map(labelUsesSyntheticRun) == true
          if hadRuns {
            label.clearTextRuns()
          }
          if prevProps == nil || !(prevProps?.text.isEmpty ?? true) || hadRuns
            || hadTruncatedDisplayText
          {
            label.setText("")
          }
          // A nominal regular system label can use a non-400 optical
          // face. Clear the actual native properties before reusing it.
          var previousFace = prevProps?.font
          #if os(Windows)
            if usesWinUI, let prevProps {
              previousFace = nativeLeafMeasurer.displayFont(
                text: prevProps.text, font: prevProps.font, tracking: prevProps.tracking,
                hasRuns: !prevProps.textRuns.isEmpty)
            }
          #endif
          if prevProps == nil || !(previousFace?.family.isEmpty ?? true) {
            label.setFontFamily(nil)
          }
          let prevWeight = Int((previousFace?.weight.value ?? 400).rounded())
          if prevProps == nil || prevWeight != 400 {
            label.setFontWeight(400)
          }
          if prevProps == nil || prevProps?.foreground != nil {
            label.setTextColor(.transparent)
          }
          if prevProps == nil || prevProps?.textAlignment != .leading {
            label.setTextAlignment(.start)
          }
          if hadNonTopVerticalAlignment {
            label.setTextVerticalAlignment(.top)
          }
          if prevProps == nil || (prevProps?.lineLimit ?? 0) > 0 {
            label.setLineLimit(0)
          }
          if prevProps?.truncationMode != .tail { label.setTruncationMode(.tail) }
          // A zero SwiftUI spacing can still require negative Pango
          // spacing to compensate for the host's extra leading.
          label.setLineHeight(0)
          label.setLineSpacing(0)
          label.setTracking(0)
        }
      case .canvas:
        // Avoid calling `clearDrawing()` while detached in the pool: that queues a
        // blank native `canvasPaint` on `endCommit()` for every unused pooled canvas
        // and during teardown. Recycled canvases instead synchronize antialiasing and
        // clear any absent path/fill/stroke on first reuse via `recycledCanvasIDs` in
        // `applyCanvasDrawing`.
        break
      }

      viewPool[bucket, default: []].append(view)
      pooledViewCount += 1
      return true
    }

    private func makeNativeView(
      id: NativeNodeID,
      kind: NativeNodeKind,
      props: NativeNodeProps
    ) -> NativeAPI.View? {
      switch kind {
      case .container, .vStack, .hStack, .zStack, .spacer, .grid:
        if let recycled = dequeuePooledView(bucket: .container) {
          return recycled
        }
        guard let v = NativeAPI.View.create() else { return nil }
        v.setLayout(.absolute)
        return v

      case .hostedView:
        guard let v = NativeAPI.View.create() else { return nil }
        v.setLayout(.absolute)
        return v

      case .scrollView:
        guard let sv = NativeAPI.ScrollView.create() else { return nil }
        sv.setLayout(.absolute)
        sv.contentView?.setLayout(.absolute)
        return sv

      case .virtualList:
        guard let vl = NativeAPI.VirtualList.create() else { return nil }
        vl.setBindSlotHandler { [weak self] slotID, rowIndex in
          MainActor.assumeIsolated {
            self?.handleBindVirtualSlot(listID: id, slotID: slotID, rowIndex: Int(rowIndex))
          }
        }
        vl.setRecycleSlotHandler { [weak self] slotID in
          MainActor.assumeIsolated {
            self?.onRecycleVirtualRow?(id, UInt64(bitPattern: slotID))
          }
        }
        vl.setTeardownSlotHandler { [weak self] slotID in
          MainActor.assumeIsolated {
            self?.onTeardownVirtualRow?(id, UInt64(bitPattern: slotID))
          }
        }
        vl.setScrolledHandler { [weak self] ox, oy in
          MainActor.assumeIsolated {
            guard let self else { return }
            let viewport = self.nodeFrames[id]?.size ?? .zero
            self.onScrollGeometryChanged?(
              id,
              CrossSwiftUIRuntime.Point(x: ox, y: oy),
              viewport,
              viewport
            )
          }
        }
        return vl

      case .text:
        if let recycled = dequeuePooledView(bucket: .text) as? NativeAPI.Label {
          if !props.text.isEmpty && props.textRuns.isEmpty {
            recycled.setText(props.text)
          }
          return recycled
        }
        return NativeAPI.Label.create(props.text)

      case .button:
        if props.isStyledButton {
          if let recycled = dequeuePooledView(bucket: .container) {
            return recycled
          }
          guard let v = NativeAPI.View.create() else { return nil }
          v.setLayout(.absolute)
          return v
        }
        guard let btn = NativeAPI.Button.create(props.text) else { return nil }
        installNativeControlListener(id: id, view: btn, kind: .button)
        return btn

      case .textField:
        guard let tf = makeTextField(props) else { return nil }
        installNativeControlListener(id: id, view: tf, kind: .textField)
        return tf

      case .toggle:
        guard let toggle = NativeAPI.Toggle.create(props.boolValue) else { return nil }
        installNativeControlListener(id: id, view: toggle, kind: .toggle)
        toggle.setChangedHandler { [weak self] isOn in
          MainActor.assumeIsolated {
            self?.onBoolChanged?(id, isOn)
          }
        }
        return toggle

      case .checkbox:
        guard let cb = NativeAPI.Checkbox.create(props.text, isChecked: props.boolValue) else { return nil }
        installNativeControlListener(id: id, view: cb, kind: .checkbox)
        cb.setChangedHandler { [weak self] isChecked in
          MainActor.assumeIsolated {
            self?.onBoolChanged?(id, isChecked)
          }
        }
        return cb

      case .slider:
        guard let slider = NativeAPI.Slider.create(props.minValue, maxValue: props.maxValue, value: props.doubleValue)
        else { return nil }
        installNativeControlListener(id: id, view: slider, kind: .slider)
        slider.setValueChangedHandler { [weak self] newValue in
          MainActor.assumeIsolated {
            self?.onDoubleChanged?(id, newValue)
          }
        }
        return slider

      case .picker:
        guard let picker = NativeAPI.Picker.create() else { return nil }
        installNativeControlListener(id: id, view: picker, kind: .picker)
        picker.setSelectionChangedHandler { [weak self] newIndex in
          MainActor.assumeIsolated {
            self?.onIntChanged?(id, Int(newIndex))
          }
        }
        return picker

      case .progress:
        return NativeAPI.ProgressBar.create(props.doubleValue)

      case .image:
        return NativeAPI.ImageView.create()

      case .shape, .path, .gradient:
        if let recycled = dequeuePooledView(bucket: .canvas) as? NativeAPI.CanvasView {
          recycledCanvasIDs.insert(id)
          return recycled
        }
        return NativeAPI.CanvasView.create()
      }
    }

    private func containerHostView(for parentID: NativeNodeID) -> NativeAPI.View? {
      guard let parentView = views[parentID] else { return nil }
      if let scroll = parentView as? NativeAPI.ScrollView {
        return scroll.contentView ?? scroll
      }
      return parentView
    }

    private func mountModalOverlay(id: NativeNodeID, view: NativeAPI.View, at index: Int) {
      if modalOverlayViews.contains(id) {
        let currentIndex = modalOverlayOrder.firstIndex(of: id)
        let targetClamped = max(0, min(index, max(0, modalOverlayOrder.count - 1)))
        if currentIndex == targetClamped {
          return
        }
        _ = hostView.removeSubview(view)
        if let currentIndex {
          modalOverlayOrder.remove(at: currentIndex)
        }
      } else {
        modalOverlayViews.insert(id)
      }
      let clamped = max(0, min(index, modalOverlayOrder.count))
      if clamped == modalOverlayOrder.count {
        modalOverlayOrder.append(id)
      } else {
        modalOverlayOrder.insert(id, at: clamped)
      }
      let baseOffset = (rootNodeID != nil && views[rootNodeID!] != nil) ? 1 : 0
      let nativeIndex = CUnsignedLong(min(baseOffset + clamped, Int(hostView.subviewCount)))
      hostView.insertSubview(nativeIndex, subview: view)
    }

    private func unmountModalOverlay(id: NativeNodeID, view: NativeAPI.View?) {
      guard modalOverlayViews.remove(id) != nil else { return }
      modalOverlayOrder.removeAll { $0 == id }
      if let view {
        _ = hostView.removeSubview(view)
      }
    }

    private func insertNode(id: NativeNodeID, parent: NativeNodeID?, index: Int) {
      guard let child = views[id] else { return }
      if let parent {
        let wasInSameParent = parentMap[id] == parent
        parentMap[id] = parent
        var siblings = childOrder[parent] ?? []
        if wasInSameParent {
          siblings.removeAll { $0 == id }
        }
        let clamped = max(0, min(index, siblings.count))
        if clamped == siblings.count {
          siblings.append(id)
        } else {
          siblings.insert(id, at: clamped)
        }
        childOrder[parent] = siblings
        if let container = containerHostView(for: parent) {
          let nativeIndex = CUnsignedLong(min(clamped, Int(container.subviewCount)))
          container.insertSubview(nativeIndex, subview: child)
        }
      } else {
        parentMap.removeValue(forKey: id)
        if id != rootNodeID {
          overlayRootIDs.insert(id)
          if (propsCache[id]?.popupStyle ?? 0) > 0 {
            unmountModalOverlay(id: id, view: child)
            if let frame = nodeFrames[id], frame.width > 0 || frame.height > 0 {
              presentOrUpdateOverlayPopup(id: id)
            }
          } else {
            dismissAnchoredPopup(nodeID: id)
            mountModalOverlay(id: id, view: child, at: index)
          }
        }
      }
    }

    private func moveNode(id: NativeNodeID, parent: NativeNodeID?, index: Int) {
      guard let child = views[id] else { return }
      #if os(Windows)
        let hadButtonAncestor =
          kinds[id] == .text && Self.hasButtonAncestor(of: id, parentMap: parentMap, kinds: kinds)
      #endif
      let oldParent = parentMap[id]
      if let oldParent, let oldContainer = containerHostView(for: oldParent) {
        _ = oldContainer.removeSubview(child)
        childOrder[oldParent]?.removeAll { $0 == id }
        parentMap.removeValue(forKey: id)
      } else if oldParent == nil, parent != nil {
        unmountModalOverlay(id: id, view: child)
      }
      let changedParent = oldParent != parent
      insertNode(id: id, parent: parent, index: index)
      if changedParent {
        invalidateBackdrop(id)
        #if os(Windows)
          // Reparenting can switch between inline and button-title optics
          // without a text or layout mutation. Reapply the new parent's offset.
          if centersNativeLabels, kinds[id] == .text, let frame = nodeFrames[id],
            oldParent.flatMap({ kinds[$0] }) == .button || parent.flatMap({ kinds[$0] }) == .button
              || hadButtonAncestor != Self.hasButtonAncestor(of: id, parentMap: parentMap, kinds: kinds)
          {
            scheduleDeferredFrameUpdate(id: id, rect: frame)
          }
        #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
          if let frame = nodeFrames[id] { scheduleDeferredFrameUpdate(id: id, rect: frame) }
        #endif
      }
    }

    private func removeNode(id: NativeNodeID) {
      // Detach the removed subtree root from its native parent once so WinUI 3 / GTK
      // does not pay per-descendant live-tree detach work before recursive disposal.
      if let view = views[id] {
        if let parentID = parentMap.removeValue(forKey: id),
          let container = containerHostView(for: parentID)
        {
          _ = container.removeSubview(view)
          childOrder[parentID]?.removeAll { $0 == id }
        } else if rootNodeID == id {
          _ = hostView.removeSubview(view)
          rootNodeID = nil
        } else if modalOverlayViews.contains(id) {
          unmountModalOverlay(id: id, view: view)
        } else if inWindowPopups.removeValue(forKey: id) != nil {
          inWindowPopupOrder.removeAll { $0 == id }
          _ = hostView.removeSubview(view)
        }
      } else {
        if let parentID = parentMap.removeValue(forKey: id) {
          childOrder[parentID]?.removeAll { $0 == id }
        }
        unmountModalOverlay(id: id, view: nil)
        if inWindowPopups.removeValue(forKey: id) != nil {
          inWindowPopupOrder.removeAll { $0 == id }
        }
      }
      disposeSubtree(id: id)
    }

    private func disposeSubtree(id: NativeNodeID) {
      if let children = childOrder.removeValue(forKey: id) {
        if !children.isEmpty, let container = containerHostView(for: id) {
          container.clearSubviews()
        }
        for childID in children {
          parentMap.removeValue(forKey: childID)
          disposeSubtree(id: childID)
        }
      }
      let wasPopup = activePopups[id] != nil || inWindowPopups[id] != nil
      dismissAnchoredPopup(nodeID: id)
      let wasOverlay = overlayRootIDs.remove(id) != nil || wasPopup
      if modalOverlayViews.remove(id) != nil {
        modalOverlayOrder.removeAll { $0 == id }
      }
      scrollViewsWithHandler.remove(id)
      unmonitoredScrollViews.remove(id)
      lastSyncedScrollOffsets.removeValue(forKey: id)
      #if os(Windows)
        wrappedLabels.remove(id)
      #endif
      appliedLabelTracking.removeValue(forKey: id)
      let hadTruncatedDisplayText = appliedLabelDisplayText.removeValue(forKey: id) != nil
      let hadNonTopVerticalAlignment = appliedLabelVerticalAlignment.removeValue(forKey: id) != nil
      let hadTruncationAccessibility = truncationAccessibleText.removeValue(forKey: id) != nil
      pendingTruncationRefresh.remove(id)
      deferredLabelTextWrite.remove(id)
      pendingDeferredFrames.removeValue(forKey: id)
      let wasVirtualSlotRoot = virtualSlotParents.removeValue(forKey: id) != nil
      hostedBridges.removeValue(forKey: id)
      hostedMounts.removeValue(forKey: id)?.dismantle()
      imageNaturalSizes.removeValue(forKey: id)
      scrollContentSizes.removeValue(forKey: id)
      interactionTracker.removeNode(id: id)
      nodeCapabilitiesCache.removeValue(forKey: id)
      #if os(Linux)
        pendingFocusEvents.removeAll { $0.0 == id }
      #endif
      #if os(Windows)
        titleSnaps.removeValue(forKey: id)
        scrollResiduals.removeValue(forKey: id)
        scrollPositions.removeValue(forKey: id)
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        gtkRemainders.removeValue(forKey: id)
      #endif
      canvasDrawCache.removeValue(forKey: id)
      pendingInitialCanvasDraws.remove(id)
      recycledCanvasIDs.remove(id)
      let kind = kinds.removeValue(forKey: id)
      let prevProps = propsCache.removeValue(forKey: id)
      nodeFrames.removeValue(forKey: id)
      if let view = views.removeValue(forKey: id) {
        let listener = viewListeners.removeValue(forKey: id)
        if let listener {
          _ = view.removeListener(listener)
        }
        if let sv = view as? NativeAPI.ScrollView {
          sv.setScrolledHandler(nil)
        } else if let vl = view as? NativeAPI.VirtualList {
          vl.setBindSlotHandler(nil)
          vl.setRecycleSlotHandler(nil)
          vl.setTeardownSlotHandler(nil)
          vl.setScrolledHandler(nil)
        } else if let toggle = view as? NativeAPI.Toggle {
          toggle.setChangedHandler(nil)
        } else if let cb = view as? NativeAPI.Checkbox {
          cb.setChangedHandler(nil)
        } else if let slider = view as? NativeAPI.Slider {
          slider.setValueChangedHandler(nil)
        } else if let picker = view as? NativeAPI.Picker {
          picker.setSelectionChangedHandler(nil)
        }
        if !tryRecycleView(
          view,
          kind: kind,
          prevProps: prevProps,
          hadListener: listener != nil,
          wasOverlay: wasOverlay,
          wasVirtualSlotRoot: wasVirtualSlotRoot,
          hadTruncatedDisplayText: hadTruncatedDisplayText,
          hadTruncationAccessibility: hadTruncationAccessibility,
          hadNonTopVerticalAlignment: hadNonTopVerticalAlignment
        ) {
          view.dispose()
        }
      }
    }

    private func setRootNode(id: NativeNodeID) {
      if let oldRoot = rootNodeID, oldRoot != id, let oldView = views[oldRoot] {
        _ = hostView.removeSubview(oldView)
      }
      rootNodeID = id
      if let view = views[id] {
        if modalOverlayOrder.isEmpty {
          hostView.addSubview(view)
        } else {
          hostView.insertSubview(0, subview: view)
        }
      }
    }

    private func handleBindVirtualSlot(listID: NativeNodeID, slotID: Int64, rowIndex: Int) {
      guard let list = views[listID] as? NativeAPI.VirtualList else { return }
      guard let rowNodeID = onBindVirtualRow?(listID, UInt64(bitPattern: slotID), rowIndex),
        let rowView = views[rowNodeID]
      else { return }
      virtualSlotParents[rowNodeID] = (listID: listID, slotID: slotID)
      list.setSlotContentView(slotID, contentView: rowView)
      if let frame = nodeFrames[rowNodeID] {
        let isVertical = propsCache[listID]?.virtualListAxis != .horizontal
        let extent = isVertical ? frame.height : frame.width
        if extent > 0 {
          list.setSlotExtent(slotID, extent: extent)
        }
      }
    }

    // MARK: - Property synchronization

    nonisolated static func canUsePlainTextFastPath(
      previous: NativeNodeProps,
      current: NativeNodeProps,
      changed: NativePropFields
    ) -> Bool {
      changed == .text
        && previous.text != current.text
        && previous.textRuns.isEmpty
        && current.textRuns.isEmpty
        && !previous.underline
        && !current.underline
        && !previous.strikethrough
        && !current.strikethrough
        && current.font?.isItalic != true
        && previous.font?.isItalic != true
        && previous.lineLimit == current.lineLimit
        && previous.textAlignment == current.textAlignment
        && previous.truncationMode == current.truncationMode
        && previous.lineSpacing == current.lineSpacing
        && previous.tracking == current.tracking
        // Fallback faces may differ in ascent even for two one-line
        // strings of the same logical height. Recheck the native frame.
        && TextMeasureRequest.usesDesktopMetrics(previous.text)
        && TextMeasureRequest.usesDesktopMetrics(current.text)
        && TextMeasureRequest.isDesktopParagraph(previous.text, font: previous.font ?? .body)
          == TextMeasureRequest.isDesktopParagraph(current.text, font: current.font ?? .body)
        && previous.fixedWidth == current.fixedWidth
        && previous.isMixedSizeBaselineText == current.isMixedSizeBaselineText
        && previous.composedTextRole == current.composedTextRole
    }

    private func updateNodeProps(id: NativeNodeID, changed: NativePropFields, props: NativeNodeProps) {
      let previous = propsCache.updateValue(props, forKey: id)
      guard let view = views[id], let kind = kinds[id] else { return }
      #if os(Windows)
        // A changed string, face or colour requires fresh runs even if
        // its frame stays fixed. Restore the plain label before diffing.
        if usesWinUI, kind == .text, !changed.isDisjoint(with: [.text, .font, .foreground, .clip]) {
          if wrappedLabels.remove(id) != nil, let label = view as? NativeAPI.Label {
            label.clearTextRuns()
            label.setTracking(appliedLabelTracking[id] ?? 0)
            label.setText(props.text)
          }
        }
        defer {
          if usesWinUI, kind == .text, props.lineLimit == nil,
            !changed.isDisjoint(with: [.text, .font, .foreground, .clip]),
            nativeLeafMeasurer.usesParagraphSpacing(props), let rect = nodeFrames[id]
          {
            updateWrappedLabel(id, props: props, width: rect.width)
          }
        }
      #endif
      // The text mask also covers alignment, line limits, truncation mode,
      // tracking and runs. A plain string replacement needs just one native
      // call. Keep the full path for rich text, synthesized runs and all
      // style transitions.
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        // Changing the string alone can enter or leave native ellipsizing.
        if kind == .text, usesNativeTruncation, let previous, let rect = nodeFrames[id],
          !changed.isDisjoint(with: [.text, .font, .clip]),
          nativeLeafMeasurer.linuxEllipsisInset(previous, width: rect.width)
            != nativeLeafMeasurer.linuxEllipsisInset(props, width: rect.width)
        {
          scheduleDeferredFrameUpdate(id: id, rect: rect)
        }
      #endif
      if kind == .text, let label = view as? NativeAPI.Label,
        let previous, Self.canUsePlainTextFastPath(previous: previous, current: props, changed: changed)
      {
        #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
          #if os(Windows)
            // A title can switch ink bounds without changing its logical size.
            if let parent = parentMap[id], kinds[parent] == .button {
              updateLabelOriginIfNeeded(id, previous: previous, current: props)
            }
          #endif
          // Equal fonts and line classes can still need different tracking.
          let tracking = nativeLeafMeasurer.labelTracking(props, width: nodeFrames[id]?.width)
          let old = appliedLabelTracking[id] ?? 0
          if tracking != old {
            label.setTracking(tracking)
            appliedLabelTracking[id] = tracking
          }
          if usesDisplayTruncation(props) {
            scheduleLabelTruncationRefresh(id: id, deferTextWrite: true)
            return
          }
          pendingTruncationRefresh.remove(id)
          deferredLabelTextWrite.remove(id)
          appliedLabelDisplayText.removeValue(forKey: id)
          if truncationAccessibleText[id] != nil {
            clearTruncationAccessibilityFallback(id: id, view: label, props: props)
          }
        #endif
        label.setText(props.text)
        if appliedLabelVerticalAlignment[id] != nil, let rect = nodeFrames[id] {
          scheduleDeferredFrameUpdate(id: id, rect: rect)
        }
        return
      }
      applyProps(id: id, view: view, kind: kind, changed: changed, props: props, previous: previous)
      if !changed.isDisjoint(with: [.visibility, .enabled, .controlValue, .pickerItems]) {
        let transition = interactionTracker.syncProps(id: id, kind: kind, props: props)
        if let hovered = transition.hoverChanged {
          onHover?(id, hovered)
        }
        if let focused = transition.focusChanged {
          dispatchInteractionFocus(id, focused: focused)
        }
      }
      if kind == .shape, let previous, let frame = nodeFrames[id],
        canvasOutset(previous) != canvasOutset(props) {
        scheduleDeferredFrameUpdate(id: id, rect: frame)
      }
      if !changed.isDisjoint(with: [.background, .opacity, .gradient]) {
        for child in childOrder[id] ?? [] { invalidateBackdrop(child) }
      }
      #if os(Windows)
        // The focus ring belongs to the parent. The child's logical frame
        // stays unchanged, so layout alone will not send a new native origin.
        if changed.contains(.border), usesWinUI, previous?.borderWidth != props.borderWidth {
          for child in childOrder[id] ?? [] where kinds[child] == .textField {
            if propsCache[child]?.hasDesktopFieldChrome == true, let frame = nodeFrames[child] {
              scheduleDeferredFrameUpdate(id: child, rect: frame)
            }
          }
        }
        // A change of script, font, or background need not change the logical frame.
        if kind == .text, let previous, let rect = nodeFrames[id] {
          if centersNativeLabels {
            if !changed.isDisjoint(with: [.font, .text, .clip, .background]) {
              updateLabelOriginIfNeeded(id, previous: previous, current: props)
            }
          } else {
            if Self.needsDeferredGDILabelFrameUpdate(
              kind: kind,
              usesWinUI: usesWinUI,
              changed: changed,
              previousAdjustment: nativeLeafMeasurer.gdiLabelFrameAdjustment(
                previous, height: rect.height, scale: rasterScale),
              currentAdjustment: nativeLeafMeasurer.gdiLabelFrameAdjustment(
                props, height: rect.height, scale: rasterScale)
            ) {
              scheduleDeferredFrameUpdate(id: id, rect: rect)
            }
          }
        } else if kind == .textField, usesWinUI, let previous, let rect = nodeFrames[id],
          Self.needsDeferredWinUITextFieldFrameUpdate(
            previous: previous, current: props, changed: changed, scale: rasterScale)
        {
          scheduleDeferredFrameUpdate(id: id, rect: rect)
        }
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        // A change of script, font, clipping, background, or border need not
        // change the logical frame, but can change baseline shift or expansion.
        if let previous, let rect = nodeFrames[id],
          Self.needsDeferredLinuxLabelFrameUpdate(
            kind: kind,
            centersNativeLabels: centersNativeLabels,
            changed: changed,
            previousAdjustment: nativeLeafMeasurer.linuxLabelFrameAdjustment(
              previous, height: rect.height, width: rect.width),
            currentAdjustment: nativeLeafMeasurer.linuxLabelFrameAdjustment(
              props, height: rect.height, width: rect.width)
          )
        {
          scheduleDeferredFrameUpdate(id: id, rect: rect)
        }
      #endif
      if kind == .text, appliedLabelVerticalAlignment[id] != nil,
        !changed.isDisjoint(with: [.text, .font, .clip]),
        let rect = nodeFrames[id]
      {
        scheduleDeferredFrameUpdate(id: id, rect: rect)
      }
      if changed.contains(.popup), overlayRootIDs.contains(id) {
        if props.popupStyle > 0 {
          unmountModalOverlay(id: id, view: view)
          presentOrUpdateOverlayPopup(id: id)
        } else {
          dismissAnchoredPopup(nodeID: id)
          mountModalOverlay(id: id, view: view, at: modalOverlayOrder.count)
        }
      }
    }

    private func applyProps(
      id: NativeNodeID,
      view: NativeAPI.View,
      kind: NativeNodeKind,
      changed: NativePropFields,
      props: NativeNodeProps,
      previous: NativeNodeProps? = nil,
      isInitial: Bool = false
    ) {
      if changed.contains(.visibility), (!isInitial || !props.visible) {
        view.setVisible(props.visible)
      }
      if changed.contains(.enabled), (!isInitial || !props.enabled) {
        view.setEnabled(props.enabled)
      }
      let isCanvas = (kind == .shape || kind == .path || kind == .gradient)
      if changed.contains(.visibility) || changed.contains(.enabled)
        || (isCanvas && changed.contains(.accessibility))
      {
        // Decorative canvas leaves (`.border`, `.rule`, strokes, fills, icons)
        // never host children or native OS input; keeping them non-hit-testable
        // (unless carrying a native tooltip) prevents overlay shapes from
        // blocking underlying `GtkScrolledWindow` / `ScrollViewer` wheel and
        // touch scrolling while `PointerGestureArbiter` still hit-tests them.
        let canvasBlocksNativeHitTest = isCanvas && props.tooltip.isEmpty
        let hitVisible = !canvasBlocksNativeHitTest && props.hitTesting && props.visible
        if !isInitial || !hitVisible {
          view.setHitTestVisible(hitVisible)
        }
      }
      let capabilities = resolveVisualCapabilities(id: id, view: view, isCanvas: isCanvas)
      let visualPlan = DesktopVisualCapabilityResolver.plan(
        props: props,
        isCanvas: isCanvas,
        capabilities: capabilities
      )
      // Drop the old rectangular clip before restoring a nonzero radius.
      let removeClip = changed.contains(.clip) && !isInitial && !visualPlan.clipToBounds
      if removeClip { view.setClipToBounds(false) }
      if changed.contains(.opacity), (!isInitial || visualPlan.opacity != 1.0) {
        view.setOpacity(visualPlan.opacity)
      }
      if !isCanvas {
        if changed.contains(.background) {
          if let bg = props.background {
            view.setBackgroundColor(Self.nativeColor(bg))
          } else if !isInitial {
            view.setBackgroundColor(.transparent)
          }
        }
        if changed.contains(.border) {
          if props.borderWidth > 0, let bc = props.borderColor {
            view.setBorder(Self.nativeColor(bc), width: props.borderWidth)
          } else if !isInitial {
            view.setBorder(.transparent, width: 0)
          }
        }
        let cornerRadiusNeedsSync =
          changed.contains(.cornerRadius)
          || (capabilities.backend == .winUi3 && changed.contains(.clip))
          || (capabilities.cornerRadiusImplicitlyClipsChildren
            && !changed.isDisjoint(with: [.clip, .background, .border]))
        if cornerRadiusNeedsSync, (!isInitial || visualPlan.cornerRadius > 0) {
          view.setCornerRadius(visualPlan.cornerRadius)
        }
      } else if changed.contains(.cornerRadius) || changed.contains(.clip) {
        if !isInitial || visualPlan.cornerRadius > 0 {
          view.setCornerRadius(visualPlan.cornerRadius)
        }
      }
      if changed.contains(.clip), visualPlan.clipToBounds {
        view.setClipToBounds(true)
      }
      if changed.contains(.shadow) {
        if let sc = props.shadowColor, props.shadowRadius > 0 {
          view.setShadow(
            Self.nativeColor(sc),
            radius: props.shadowRadius,
            offsetX: props.shadowOffsetX,
            offsetY: props.shadowOffsetY
          )
        } else if !isInitial {
          view.clearShadow()
        }
      }
      if changed.contains(.layout) {
        if visualPlan.applyTransformNatively {
          view.setTransform(
            visualPlan.scaleX,
            scaleY: visualPlan.scaleY,
            rotationDegrees: visualPlan.rotationDegrees
          )
        } else if !isInitial, capabilities.supportsNativeTransform {
          view.resetTransform()
        }
      }
      if changed.contains(.accessibility) {
        if !isInitial || !props.tooltip.isEmpty {
          view.setTooltip(props.tooltip.isEmpty ? nil : props.tooltip)
        }
        if !isInitial || !props.accessibilityLabel.isEmpty {
          view.setAccessibilityLabel(props.accessibilityLabel.isEmpty ? nil : props.accessibilityLabel)
        }
      }

      switch kind {
      case .text:
        if let label = view as? NativeAPI.Label {
          applyLabelProps(
            id: id,
            label,
            changed: changed,
            props: props,
            previous: previous,
            isInitial: isInitial
          )
        }
      case .button:
        if let button = view as? NativeAPI.Button {
          applyButtonProps(button, changed: changed, props: props, isInitial: isInitial)
        }
      case .textField:
        if let tf = view as? NativeAPI.TextField {
          applyTextFieldProps(tf, changed: changed, props: props, previous: previous, isInitial: isInitial)
        }
      case .toggle:
        if let toggle = view as? NativeAPI.Toggle {
          if changed.contains(.controlValue), !isInitial {
            toggle.setChecked(props.boolValue)
          }
          #if os(Windows) || os(Linux)
            if changed.contains(.foreground) || changed.contains(.background) {
              if let tint = props.foreground {
                toggle.setBackgroundColor(Self.nativeColor(tint))
              } else if props.background == nil && !isInitial {
                toggle.setBackgroundColor(.transparent)
              }
            }
          #endif
        }
      case .checkbox:
        if let cb = view as? NativeAPI.Checkbox {
          if changed.contains(.text), !isInitial { cb.setText(props.text) }
          if changed.contains(.controlValue), !isInitial { cb.setChecked(props.boolValue) }
        }
      case .slider:
        if let slider = view as? NativeAPI.Slider, changed.contains(.controlValue) {
          if !isInitial {
            slider.setRange(props.minValue, maxValue: props.maxValue)
            slider.setValue(props.doubleValue)
          }
          if props.stepValue > 0 { slider.setStep(props.stepValue) }
        }
      case .picker:
        if let picker = view as? NativeAPI.Picker, changed.contains(.pickerItems) {
          picker.setItems(props.pickerItems)
          picker.setSelectedIndex(CInt(props.selectedIndex))
        }
      case .progress:
        if let progress = view as? NativeAPI.ProgressBar {
          if changed.contains(.controlValue) {
            if !isInitial || props.isIndeterminate {
              progress.setIndeterminate(props.isIndeterminate)
            }
            if !isInitial {
              progress.setValue(props.doubleValue)
            }
          }
          #if os(Windows)
            if changed.contains(.foreground) || changed.contains(.background) {
              if let tint = props.foreground {
                progress.setBackgroundColor(Self.nativeColor(tint))
              } else if props.background == nil && !isInitial {
                progress.setBackgroundColor(.transparent)
              }
            }
          #endif
        }
      case .scrollView:
        if let scroll = view as? NativeAPI.ScrollView, changed.contains(.scroll) {
          if isInitial || previous?.scrollAxes != props.scrollAxes {
            scroll.setScrollAxes(
              props.scrollAxes.contains(.horizontal),
              vertical: props.scrollAxes.contains(.vertical)
            )
          }
          if isInitial || previous?.showsScrollIndicators != props.showsScrollIndicators {
            scroll.setShowsScrollIndicators(props.showsScrollIndicators)
          }
          if props.hasScrollGeometryHandler {
            unmonitoredScrollViews.remove(id)
            if scrollViewsWithHandler.insert(id).inserted {
              scroll.setScrolledHandler { [weak self] ox, oy in
                MainActor.assumeIsolated {
                  guard let self else { return }
                  let perf = DesktopPerfLogger.shared
                  let t0 = perf?.nowNs() ?? 0
                  let pt = CrossSwiftUIRuntime.Point(x: ox, y: oy)
                  self.lastSyncedScrollOffsets[id] = pt
                  #if os(Windows)
                    if self.usesWinUI {
                      self.scrollPositions[id] = pt
                      if self.scrollResiduals.count > 1 { self.refreshScrollOrigins() }
                    }
                  #endif
                  let viewport = self.nodeFrames[id]?.size ?? .zero
                  let contentSize = self.scrollContentSizes[id] ?? viewport
                  self.onScrollGeometryChanged?(
                    id,
                    pt,
                    contentSize,
                    viewport
                  )
                  perf?.record(
                    since: t0,
                    event: "wheel",
                    count: 1,
                    views: self.views.count,
                    popups: self.activePopups.count,
                    hosted: self.hostedMounts.count
                  )
                }
              }
            }
          } else {
            if scrollViewsWithHandler.remove(id) != nil {
              scroll.setScrolledHandler(nil)
            }
            unmonitoredScrollViews.insert(id)
          }
        }
      case .virtualList:
        if let list = view as? NativeAPI.VirtualList, changed.contains(.virtualList) {
          let axisChanged = isInitial || previous?.virtualListAxis != props.virtualListAxis
          let spacingChanged = isInitial || previous?.virtualListSpacing != props.virtualListSpacing
          let countChanged = isInitial || previous?.virtualListCount != props.virtualListCount
          let dataChanged = isInitial
            || previous?.virtualListRevision != props.virtualListRevision
            || previous?.virtualListGridLanes != props.virtualListGridLanes
            || previous?.virtualListGridMinItemExtent != props.virtualListGridMinItemExtent
          if axisChanged {
            list.setVertical(props.virtualListAxis != .horizontal)
          }
          if spacingChanged {
            list.setSpacing(props.virtualListSpacing)
          }
          if countChanged {
            list.setItemCount(CInt(max(0, props.virtualListCount)))
          }
          if axisChanged || spacingChanged || countChanged || dataChanged {
            list.reloadData()
          }
        }
      case .image:
        if let iv = view as? NativeAPI.ImageView, changed.contains(.image) {
          if let img = loadNativeImage(props: props) {
            let natural = img.size
            if natural.width > 0 && natural.height > 0 {
              imageNaturalSizes[id] = CrossSwiftUIRuntime.Size(
                width: natural.width,
                height: natural.height
              )
            } else {
              imageNaturalSizes.removeValue(forKey: id)
            }
            iv.setImage(img)
            if props.aspectFit, let frame = nodeFrames[id],
              let nat = imageNaturalSizes[id]
            {
              let fitted = Self.aspectFitRect(natural: nat, inside: frame)
              iv.setFrame(
                NativeAPI.Rectangle(
                  x: fitted.origin.x,
                  y: fitted.origin.y,
                  width: max(0, fitted.width),
                  height: max(0, fitted.height)
                )
              )
            }
          } else {
            imageNaturalSizes.removeValue(forKey: id)
            iv.setImage(nil)
          }
        }
      case .shape, .path, .gradient:
        if let canvas = view as? NativeAPI.CanvasView,
          changed.contains(.path) || changed.contains(.gradient) || changed.contains(.background)
            || changed.contains(.foreground) || changed.contains(.border)
            || changed.contains(.cornerRadius) || changed.contains(.clip)
            || (!capabilities.supportsNativeTransform && changed.contains(.layout))
        {
          if nodeFrames[id] == nil && (isInitial || commitDepth > 0) {
            pendingInitialCanvasDraws.insert(id)
          } else {
            applyCanvasDrawing(id: id, canvas, kind: kind, props: props, frame: nodeFrames[id])
          }
        }
      case .container, .vStack, .hStack, .zStack, .spacer, .grid, .hostedView:
        break
      }
    }

    private func usesDisplayTruncation(_ props: NativeNodeProps) -> Bool {
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        if (props.lineLimit ?? 0) > 1 {
          guard props.truncationMode == .tail else { return false }
          #if os(Windows)
            guard usesWinUI else { return false }
          #else
            guard !nativeLeafMeasurer.environment.usesConfiguredIOS27Appearance else { return false }
          #endif
          if !props.textRuns.isEmpty { return props.textRuns.contains { !$0.text.isEmpty } }
          guard !props.text.isEmpty else { return false }
          if !TextMeasureRequest.usesDesktopMetrics(props.text)
            || props.underline || props.strikethrough || props.font?.isItalic == true
          { return true }
          #if os(Windows)
            // Keep native XAML tail trimming for plain, single-paragraph text.
            return false
          #else
            return props.text.contains(" ")
          #endif
        }
      #endif
      return supportsDesktopSingleLineTruncation && !usesNativeTruncation && DesktopTextTruncation.isEligible(props)
    }

    private func scheduleLabelTruncationRefresh(id: NativeNodeID, deferTextWrite: Bool) {
      if deferTextWrite {
        deferredLabelTextWrite.insert(id)
      }
      if commitDepth > 0 {
        pendingTruncationRefresh.insert(id)
      } else {
        syncLabelTruncation(id: id)
      }
    }

    private func flushPendingLabelTruncations() {
      guard !pendingTruncationRefresh.isEmpty else { return }
      let pending = pendingTruncationRefresh
      pendingTruncationRefresh.removeAll(keepingCapacity: true)
      for id in pending {
        syncLabelTruncation(id: id)
      }
    }

    private func syncLabelTruncation(id: NativeNodeID) {
      let forceWrite = deferredLabelTextWrite.remove(id) != nil
      guard kinds[id] == .text,
        let label = views[id] as? NativeAPI.Label,
        var props = propsCache[id]
      else {
        appliedLabelDisplayText.removeValue(forKey: id)
        truncationAccessibleText.removeValue(forKey: id)
        return
      }

      props.text = DesktopTextTruncation.logicalText(for: props)
      let needsSyntheticRun = labelUsesSyntheticRun(props)

      guard usesDisplayTruncation(props) else {
        let wasTruncated = appliedLabelDisplayText.removeValue(forKey: id) != nil
        if truncationAccessibleText[id] != nil {
          clearTruncationAccessibilityFallback(id: id, view: label, props: props)
        }
        if forceWrite || wasTruncated {
          if needsSyntheticRun {
            applySyntheticLabelRun(label, text: props.text, props: props)
          } else if props.textRuns.isEmpty {
            label.setText(props.text)
          }
        }
        return
      }

      let availableWidth = nodeFrames[id]?.width ?? 0
      let displayText: String
      if availableWidth.isFinite && availableWidth > 0 {
        displayText = computeTruncatedLabelText(
          id: id,
          props: props,
          availableWidth: availableWidth,
          usesSyntheticRun: needsSyntheticRun
        )
      } else {
        displayText = props.text
      }

      let currentDisplayed: String? = forceWrite ? nil : (appliedLabelDisplayText[id] ?? props.text)
      let isTruncated = displayText != props.text
      if isTruncated {
        appliedLabelDisplayText[id] = displayText
      } else {
        appliedLabelDisplayText.removeValue(forKey: id)
      }

      if currentDisplayed != displayText {
        if !props.textRuns.isEmpty {
          applyStyledLabelRuns(label, text: displayText, props: props)
        } else if needsSyntheticRun {
          applySyntheticLabelRun(label, text: displayText, props: props)
        } else {
          label.setText(displayText)
        }
      }

      syncTruncationAccessibilityFallback(
        id: id,
        view: label,
        props: props,
        isTruncated: isTruncated
      )
    }

    private func applyStyledLabelRuns(_ label: NativeAPI.Label, text: String, props: NativeNodeProps) {
      let source = text == DesktopTextTruncation.logicalText(for: props) ? props.textRuns
        : DesktopTextTruncation.displayedRuns(props.textRuns, display: text, text: \.text)
      let runs = source.enumerated().map { index, run -> NativeAPI.TextRun in
        let rf = (run.font ?? props.font).map {
          nativeLeafMeasurer.resolvedLabelFont($0, text: run.text)
        }
        let fg = run.foreground ?? props.foreground
        #if os(Linux)
          let resolvedColor = fg.map(Self.nativeColor) ?? defaultLinuxPrimaryColor()
          let hasFg = true
        #else
          let resolvedColor = fg.map(Self.nativeColor) ?? .black
          let hasFg = fg != nil
        #endif
        return NativeAPI.TextRun(
          text: run.text,
          fontFamily: rf.flatMap { $0.family.isEmpty ? nil : $0.family },
          fontSize: rf.map { Double($0.size) } ?? 0.0,
          fontWeight: rf.map { CInt($0.weight.value.rounded()) } ?? 400,
          italic: rf?.isItalic ?? false,
          underline: run.underline || props.underline,
          strikethrough: run.strikethrough || props.strikethrough,
          hasForeground: hasFg,
          foreground: resolvedColor,
          tracking: nativeLeafMeasurer.runTracking(
            run.tracking != 0 ? run.tracking : props.tracking, font: run.font ?? props.font,
            text: run.text, lineLimit: props.lineLimit, paragraph: text,
            previous: index > 0 ? source[index - 1].text : nil,
            next: index + 1 < source.count ? source[index + 1].text : nil),
          linkIndex: CInt(run.linkIndex ?? -1)
        )
      }
      label.setTextRuns(runs)
    }

    private func computeTruncatedLabelText(
      id: NativeNodeID,
      props: NativeNodeProps,
      availableWidth: Double,
      usesSyntheticRun: Bool
    ) -> String {
      let displayFont = nativeLeafMeasurer.displayFont(
        text: props.text,
        font: props.font,
        tracking: props.tracking,
        hasRuns: !props.textRuns.isEmpty
      )
      let tracking = nativeLeafMeasurer.usesHardLineRuns(props)
        ? nativeLeafMeasurer.labelTracking(props, width: availableWidth)
        : (appliedLabelTracking[id] ?? nativeLeafMeasurer.labelTracking(props, width: availableWidth))
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        if let limit = props.lineLimit, limit > 1 {
          #if os(Windows)
            let width = availableWidth
          #else
            let width = availableWidth.rounded()
          #endif
          guard width > 0 else { return props.text }
          let request = TextMeasureRequest(
            text: props.text, font: displayFont, maxWidth: width,
            lineSpacing: props.lineSpacing, tracking: tracking)
          let options = nativeLeafMeasurer.makeTextLayoutOptions(
            for: request, textAlignment: Self.nativeTextAlignment(props.textAlignment))
          func lines(_ candidate: String) -> Int? {
            let layout: NativeAPI.TextLayoutMetrics
            if props.textRuns.isEmpty {
              layout = NativeAPI.View.measureTextLayout(candidate, options: options)
            } else {
              var probe = request
              probe.text = candidate
              // Inherited runs need the logical face before per-run font resolution.
              probe.font = props.font
              let runs = candidate == props.text ? props.textRuns
                : DesktopTextTruncation.displayedRuns(props.textRuns, display: candidate, text: \.text)
              probe.runs = runs.map(TextMeasureRun.init)
              #if os(Linux)
                // Styled tails have their own spacing compensation. Keep one
                // point for Pango rounding instead of charging the full margin twice.
                let tail = probe.runs.last
                let styled = tail?.font?.isItalic == true || tail?.font?.weight == .bold
                let calibrated = styled && tail?.font?.family == Font.body.family
                  && probe.tracking == 0 && tail?.tracking == 0
                  && !nativeLeafMeasurer.environment.usesConfiguredIOS27Appearance
                let margin = calibrated ? 1 : NativeAPILeafMeasurer.gtkRunMargin
                if candidate.hasSuffix("…"), candidate != props.text, width > margin {
                  probe.maxWidth = width - margin
                }
              #endif
              guard let measured = nativeLeafMeasurer.measureTextRunsLayoutMetrics(probe) else { return nil }
              layout = measured
            }
            // A blank paragraph can legitimately measure zero points wide.
            guard layout.valid, layout.backend == nativeLeafMeasurer.expectedTextBackend,
              layout.lineCount > 0, layout.size.width.isFinite, layout.size.width >= 0,
              layout.size.height.isFinite, layout.size.height > 0
            else { return nil }
            return layout.size.width <= width ? Int(layout.lineCount) : Int.max
          }
          if let visible = DesktopTextTruncation.paragraphTail(props.text, limit: limit),
            let count = lines(visible), count <= limit
          {
            return visible
          }
          return DesktopTextTruncation.multilineTail(props.text, limit: limit, lineCount: lines)
        }
      #endif
      #if os(Windows)
        if usesWinUI {
          return DesktopTextTruncation.truncateWinUI(
            text: props.text,
            mode: props.truncationMode,
            font: displayFont,
            tracking: tracking,
            availableWidth: availableWidth
          )
        }
        return DesktopTextTruncation.truncateWin32GDI(
          text: props.text,
          mode: props.truncationMode,
          font: displayFont,
          tracking: tracking,
          underline: props.underline,
          strikethrough: props.strikethrough,
          usesSyntheticRun: usesSyntheticRun,
          lineSpacing: props.lineSpacing,
          availableWidth: availableWidth,
          scale: rasterScale
        )
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        return DesktopTextTruncation.truncateLinuxGTK(
          text: props.text,
          mode: props.truncationMode,
          font: displayFont,
          tracking: tracking,
          availableWidth: availableWidth
        )
      #else
        return props.text
      #endif
    }

    private func syncTruncationAccessibilityFallback(
      id: NativeNodeID,
      view: NativeAPI.View,
      props: NativeNodeProps,
      isTruncated: Bool
    ) {
      guard props.accessibilityLabel.isEmpty else {
        truncationAccessibleText.removeValue(forKey: id)
        return
      }
      if isTruncated {
        let logical = DesktopTextTruncation.logicalText(for: props)
        if truncationAccessibleText[id] != logical {
          view.setAccessibilityLabel(logical)
          truncationAccessibleText[id] = logical
        }
      } else {
        clearTruncationAccessibilityFallback(id: id, view: view, props: props)
      }
    }

    private func clearTruncationAccessibilityFallback(
      id: NativeNodeID,
      view: NativeAPI.View,
      props: NativeNodeProps
    ) {
      guard truncationAccessibleText[id] != nil else { return }
      guard props.accessibilityLabel.isEmpty else {
        truncationAccessibleText.removeValue(forKey: id)
        return
      }
      #if os(Linux)
        let logicalText = DesktopTextTruncation.logicalText(for: props)
        if truncationAccessibleText[id] != logicalText {
          view.setAccessibilityLabel(logicalText)
          truncationAccessibleText[id] = logicalText
        }
      #else
        view.setAccessibilityLabel(nil)
        truncationAccessibleText.removeValue(forKey: id)
      #endif
    }

    #if os(Windows)
      // A resize can change wrapping without a new props transaction.
      private func updateWrappedLabel(_ id: NativeNodeID, props: NativeNodeProps, width: Double) {
        guard let label = views[id] as? NativeAPI.Label else { return }
        if let runs = nativeLeafMeasurer.winUIWrappedRuns(props, width: width) {
          guard wrappedLabels.insert(id).inserted else { return }
          label.setTracking(0)
          applySyntheticLabelRun(label, text: props.text, props: props, wrappedRuns: runs)
        } else if wrappedLabels.remove(id) != nil {
          label.clearTextRuns()
          label.setTracking(appliedLabelTracking[id] ?? 0)
          label.setText(props.text)
        }
      }
    #endif

    private func labelUsesSyntheticRun(_ props: NativeNodeProps) -> Bool {
      guard props.textRuns.isEmpty, !props.text.isEmpty else { return false }
      if props.underline || props.strikethrough || (props.font?.isItalic ?? false) {
        return true
      }
      return nativeLeafMeasurer.usesHardLineRuns(props)
    }

    private func applySyntheticLabelRun(
      _ label: NativeAPI.Label,
      text: String,
      props: NativeNodeProps,
      displayFont: Font? = nil,
      wrappedRuns: [(String, Double)]? = nil
    ) {
      let fg = props.foreground
      #if os(Linux)
        let resolvedColor = fg.map(Self.nativeColor) ?? defaultLinuxPrimaryColor()
        let hasFg = true
      #else
        let resolvedColor = fg.map(Self.nativeColor) ?? .black
        let hasFg = fg != nil
      #endif
      let rf = displayFont ?? nativeLeafMeasurer.displayFont(
        text: props.text,
        font: props.font,
        tracking: props.tracking,
        hasRuns: false
      )
      let split = nativeLeafMeasurer.usesHardLineRuns(props)
      let lines = wrappedRuns?.map { $0.0 } ?? (split ? NativeAPILeafMeasurer.hardLines(text) : [text])
      label.setTextRuns(lines.enumerated().map { index, line in
        NativeAPI.TextRun(
          text: line,
          fontFamily: rf.family.isEmpty ? nil : rf.family,
          fontSize: Double(rf.size),
          fontWeight: CInt(rf.weight.value.rounded()),
          italic: rf.isItalic,
          underline: props.underline,
          strikethrough: props.strikethrough,
          hasForeground: hasFg,
          foreground: resolvedColor,
          tracking: split
            ? nativeLeafMeasurer.trackingForLine(line, face: props.font ?? .body, paragraph: props.text)
            : wrappedRuns?[index].1 ?? props.tracking,
          linkIndex: -1
        )
      })
    }

    private func applyLabelProps(
      id: NativeNodeID,
      _ label: NativeAPI.Label,
      changed: NativePropFields,
      props: NativeNodeProps,
      previous: NativeNodeProps? = nil,
      isInitial: Bool = false
    ) {
      let displayFont = nativeLeafMeasurer.displayFont(
        text: props.text, font: props.font, tracking: props.tracking, hasRuns: !props.textRuns.isEmpty)
      // A text-only change can switch between a calibrated Latin face and
      // the system composite. Refresh both family and weight together.
      let changedFace = changed.contains(.text) && previous.map {
        nativeLeafMeasurer.displayFont(
          text: $0.text, font: $0.font, tracking: $0.tracking, hasRuns: !$0.textRuns.isEmpty)
          != displayFont
      } == true
      if changed.contains(.font) || changedFace {
        if !isInitial || !displayFont.family.isEmpty {
          label.setFontFamily(displayFont.family.isEmpty ? nil : displayFont.family)
        }
      }
      if changed.contains(.font) || changedFace || (changed.contains(.text) && props.font?.weight == .medium) {
        let weight = CInt(displayFont.weight.value.rounded())
        if !isInitial || weight != 400 {
          label.setFontWeight(weight)
        }
      }
      if changed.contains(.foreground) {
        if let fg = props.foreground {
          label.setTextColor(Self.nativeColor(fg))
        } else {
          #if os(Linux)
            label.setTextColor(defaultLinuxPrimaryColor())
          #else
            if !isInitial {
              label.setTextColor(.transparent)
            }
          #endif
        }
      }
      let needsSyntheticRun = labelUsesSyntheticRun(props)
      let hadSyntheticRun = previous.map(labelUsesSyntheticRun) ?? false
      let eligibleForTruncation = usesDisplayTruncation(props)
      var deferPlainTextWrite = false
      var deferredSyntheticRun = false

      if changed.contains(.accessibility) {
        if !props.accessibilityLabel.isEmpty {
          truncationAccessibleText.removeValue(forKey: id)
        } else if appliedLabelDisplayText[id] != nil {
          // `applyProps` just cleared the native accessibility label with `nil`;
          // re-apply the logical text fallback immediately.
          truncationAccessibleText.removeValue(forKey: id)
          syncTruncationAccessibilityFallback(
            id: id,
            view: label,
            props: props,
            isTruncated: true
          )
        } else if truncationAccessibleText[id] != nil {
          #if os(Linux)
            truncationAccessibleText[id] = ""
            clearTruncationAccessibilityFallback(id: id, view: label, props: props)
          #else
            truncationAccessibleText.removeValue(forKey: id)
          #endif
        }
      }

      if changed.contains(.text) {
        if !isInitial || props.textAlignment != .leading {
          label.setTextAlignment(Self.nativeTextAlignment(props.textAlignment))
        }
        if usesNativeTruncation && (!isInitial || props.truncationMode != .tail) {
          switch props.truncationMode {
          case .head: label.setTruncationMode(.head)
          case .middle: label.setTruncationMode(.middle)
          case .tail: label.setTruncationMode(.tail)
          }
        }
        let limit = CInt(max(0, props.lineLimit ?? 0))
        if !isInitial || limit > 0 {
          label.setLineLimit(limit)
        }
        if !isInitial && props.textRuns.isEmpty && !needsSyntheticRun {
          let hadRuns =
            previous == nil
            || !(previous?.textRuns.isEmpty ?? true)
            || hadSyntheticRun
          if hadRuns {
            label.clearTextRuns()
          }
          if eligibleForTruncation {
            deferPlainTextWrite = hadRuns || previous?.text != props.text
          } else {
            appliedLabelDisplayText.removeValue(forKey: id)
            pendingTruncationRefresh.remove(id)
            deferredLabelTextWrite.remove(id)
            if truncationAccessibleText[id] != nil {
              clearTruncationAccessibilityFallback(id: id, view: label, props: props)
            }
            label.setText(props.text)
          }
        }
      } else if !isInitial && hadSyntheticRun && !needsSyntheticRun && props.textRuns.isEmpty {
        label.clearTextRuns()
        if eligibleForTruncation {
          deferPlainTextWrite = true
        } else {
          label.setText(props.text)
        }
      }
      if !changed.isDisjoint(with: [.text, .font, .clip]) {
        label.setFontSize(Double(displayFont.size))
        var spacing = props.lineSpacing
        #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
          if centersNativeLabels {
            let height = nativeLeafMeasurer.labelLineHeight(props)
            if !isInitial || height != 0 { label.setLineHeight(height) }
            spacing = nativeLeafMeasurer.labelLineSpacing(props, face: displayFont)
          }
        #endif
        if !isInitial || spacing != 0 { label.setLineSpacing(spacing) }
        let tracking = nativeLeafMeasurer.usesHardLineRuns(props)
          ? 0 : nativeLeafMeasurer.labelTracking(props, width: nodeFrames[id]?.width)
        if !isInitial || tracking != 0 {
          label.setTracking(tracking)
        }
        appliedLabelTracking[id] = tracking
      }
      if eligibleForTruncation {
        if !isInitial && DesktopTextTruncation.propsAffectTruncation(changed) {
          if needsSyntheticRun {
            let mustRewriteRun =
              !hadSyntheticRun
              || previous?.text != props.text
              || changed.contains(.font)
              || changed.contains(.foreground)
              || previous?.underline != props.underline
              || previous?.strikethrough != props.strikethrough
              || previous?.tracking != props.tracking
            scheduleLabelTruncationRefresh(id: id, deferTextWrite: mustRewriteRun)
            deferredSyntheticRun = true
          } else {
            scheduleLabelTruncationRefresh(
              id: id, deferTextWrite: deferPlainTextWrite || !props.textRuns.isEmpty)
          }
        }
      } else if !isInitial {
        pendingTruncationRefresh.remove(id)
        deferredLabelTextWrite.remove(id)
        appliedLabelDisplayText.removeValue(forKey: id)
        if truncationAccessibleText[id] != nil {
          clearTruncationAccessibilityFallback(id: id, view: label, props: props)
        }
      }
      if (!props.textRuns.isEmpty || (needsSyntheticRun && !deferredSyntheticRun))
        && (changed.contains(.text) || changed.contains(.font) || changed.contains(.foreground))
      {
        if !props.textRuns.isEmpty {
          // A deferred reflow writes the new runs once their width is known.
          // Never slice new content using a previous label's cached prefix.
          if !deferredLabelTextWrite.contains(id) {
            applyStyledLabelRuns(
              label, text: appliedLabelDisplayText[id] ?? DesktopTextTruncation.logicalText(for: props),
              props: props)
          }
        } else {
          let runText = eligibleForTruncation ? (appliedLabelDisplayText[id] ?? props.text) : props.text
          applySyntheticLabelRun(label, text: runText, props: props, displayFont: displayFont)
        }
      }
    }

    private func applyButtonProps(
      _ button: NativeAPI.Button,
      changed: NativePropFields,
      props: NativeNodeProps,
      isInitial: Bool = false
    ) {
      if changed.contains(.text), !isInitial {
        button.setText(props.text)
      }
      if changed.contains(.font) {
        let font = props.font ?? .body
        if !isInitial || !font.family.isEmpty {
          button.setFontFamily(font.family.isEmpty ? nil : font.family)
        }
        button.setFontSize(Double(font.size))
        let weight = CInt(font.weight.value.rounded())
        if !isInitial || weight != 400 {
          button.setFontWeight(weight)
        }
      }
    }

    func makeTextField(_ props: NativeNodeProps) -> NativeAPI.TextField? {
      // WinUI discards line breaks assigned before TextBox.AcceptsReturn.
      // Install the full value after setMultiline, before observing edits.
      let deferText = props.multiline && hostView.backend == .winUi3
      guard let tf = NativeAPI.TextField.create(deferText ? "" : props.text) else { return nil }
      if deferText {
        tf.setMultiline(true)
        if !props.text.isEmpty { tf.setText(props.text) }
      }
      return tf
    }

    private func applyTextFieldProps(
      _ tf: NativeAPI.TextField,
      changed: NativePropFields,
      props: NativeNodeProps,
      previous: NativeNodeProps?,
      isInitial: Bool
    ) {
      // Focus requests share this mask. Reapplying WinUI's multiline mode
      // also resets vertical alignment and invalidates the native measure.
      var updateStyle = changed.contains(.textFieldFlags)
      #if os(Windows)
        if usesWinUI, let previous, !isInitial {
          updateStyle = updateStyle && (previous.secure != props.secure
            || previous.multiline != props.multiline || previous.plainTextField != props.plainTextField
            || previous.hasDesktopFieldChrome != props.hasDesktopFieldChrome)
        }
      #endif
      if updateStyle {
        if !isInitial || props.secure {
          tf.setSecure(props.secure)
        }
        if !isInitial || (props.multiline && tf.backend != .winUi3) {
          tf.setMultiline(props.multiline)
        }
        if !isInitial || props.plainTextField {
          tf.setBordered(!props.plainTextField)
          if let bg = props.background {
            tf.setBackgroundColor(Self.nativeColor(bg))
          }
        }
      }
      if changed.contains(.text) {
        if !isInitial || props.textAlignment != .leading {
          tf.setTextAlignment(Self.nativeTextAlignment(props.textAlignment))
        }
        if !isInitial, tf.text != props.text {
          tf.setText(props.text)
        }
      }
      if changed.contains(.placeholder), (!isInitial || !props.placeholder.isEmpty) {
        tf.setPlaceholder(props.placeholder.isEmpty ? nil : props.placeholder)
      }
      if changed.contains(.font) {
        let font = props.font ?? .body
        if !isInitial || !font.family.isEmpty {
          tf.setFontFamily(font.family.isEmpty ? nil : font.family)
        }
        #if os(Windows)
          tf.setFontSize(usesWinUI ? Self.winUIEditorPointSize(props, scale: rasterScale) : Double(font.size))
        #else
          tf.setFontSize(Double(font.size))
        #endif
        let weight = CInt(font.weight.value.rounded())
        if !isInitial || weight != 400 {
          tf.setFontWeight(weight)
        }
      } else {
        #if os(Windows)
          if usesWinUI,
            let adjustedSize = Self.winUIEditorPointSizeRefresh(
              previous: previous, current: props, changed: changed, scale: rasterScale)
          {
            tf.setFontSize(adjustedSize)
          }
        #endif
      }
      if changed.contains(.foreground) || changed.contains(.colorScheme) || changed.contains(.enabled) {
        if let fg = props.foreground {
          tf.setTextColor(Self.nativeColor(fg))
        } else {
          #if os(Linux)
            tf.setTextColor(defaultLinuxTextFieldColor(props: props))
          #else
            if !isInitial {
              tf.setTextColor(.transparent)
            }
          #endif
        }
      }
      if changed.contains(.textFieldFlags), props.focusRequested && !tf.isFocused {
        tf.focus()
      }
    }

    // Defer until the hierarchy and any new colors are committed. Opaque
    // surfaces isolate their descendants from changes further up the tree.
    private func invalidateBackdrop(_ id: NativeNodeID) {
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        guard !commitUsesConfiguredIOS27Appearance, let props = propsCache[id] else { return }
        if kinds[id] == .shape {
          if let fill = props.background ?? props.foreground, fill.opacity > 0, fill.opacity < 1 {
            pendingInitialCanvasDraws.insert(id)
          }
          return
        }
        if props.background?.opacity == 1 { return }
        for child in childOrder[id] ?? [] { invalidateBackdrop(child) }
      #endif
    }

    private func canvasFill(
      id: NativeNodeID, kind: NativeNodeKind, props: NativeNodeProps
    ) -> CrossSwiftUIRuntime.Color? {
      let fill = props.background ?? props.foreground
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        if !commitUsesConfiguredIOS27Appearance, kind == .shape, let fill,
          fill.opacity > 0, fill.opacity < 1, props.opacity == 1, props.gradient == nil,
          !props.isGlassSurface, props.alphaMaskGradient == nil
        {
          #if os(Windows)
            let premultiply: CrossSwiftUIRuntime.Color.DesktopPremultiply = .nearest
          #else
            let premultiply: CrossSwiftUIRuntime.Color.DesktopPremultiply = .cairo
          #endif
          var parent = parentMap[id]
          while let ancestor = parent, let surface = propsCache[ancestor] {
            guard surface.opacity == 1, surface.gradient == nil,
              !surface.isGlassSurface, surface.alphaMaskGradient == nil
            else { break }
            if let bg = surface.background, bg.opacity > 0 {
              return fill.desktopFill(over: bg, premultiply: premultiply)
            }
            parent = parentMap[ancestor]
          }
        }
      #endif
      return fill
    }

    private func applyCanvasDrawing(
      id: NativeNodeID,
      _ canvas: NativeAPI.CanvasView,
      kind: NativeNodeKind,
      props: NativeNodeProps,
      frame: CrossSwiftUIRuntime.Rect?
    ) {
      pendingInitialCanvasDraws.remove(id)
      let wasRecycled = recycledCanvasIDs.remove(id) != nil
      let w = max(0, frame?.width ?? 0)
      let h = max(0, frame?.height ?? 0)
      // Empty custom paths draw nothing. Only implicit box shapes and
      // gradients use the canvas bounds as their geometry.
      let emptyPath = kind == .path && props.pathCommands.isEmpty
      let drawing = props.shapeDrawing
      let box = kind == .shape && drawing.box != nil && props.gradient == nil
      let pen = drawing.strokeStyle
      let ring = pen == nil && box && drawing.stroke != nil && props.borderWidth > 0 && props.borderColor != nil
      let fill = ring ? props.borderColor : (emptyPath ? nil : canvasFill(id: id, kind: kind, props: props))
      let strokeColor: CrossSwiftUIRuntime.Color? =
        (!ring && !emptyPath && props.borderWidth > 0) ? props.borderColor : nil
      let strokeWidth: Double = (strokeColor != nil) ? props.borderWidth : 0
      let outset = box ? canvasOutset(props) : 0
      let outlineWidth = ring ? props.borderWidth : 0
      let prev = canvasDrawCache[id]
      let antialiasing = NativeAPICanvasAntialiasing.resolveAndApply(
        on: canvas,
        desired: drawing.antialiased,
        previous: prev?.antialiasing,
        wasRecycled: wasRecycled,
        rasterScale: rasterScale
      )
      let capabilities = resolveVisualCapabilities(id: id, view: canvas, isCanvas: true)
      let visualPlan = DesktopVisualCapabilityResolver.plan(
        props: props,
        isCanvas: true,
        capabilities: capabilities
      )
      let fallbackScaleX = visualPlan.applyCanvasPathTransformFallback ? visualPlan.scaleX : 1.0
      let fallbackScaleY = visualPlan.applyCanvasPathTransformFallback ? visualPlan.scaleY : 1.0
      let fallbackRotation = visualPlan.applyCanvasPathTransformFallback ? visualPlan.rotationDegrees : 0.0
      let canvasWidth = w + 2 * outset
      let canvasHeight = h + 2 * outset

      let commands = NativeAPICanvasAntialiasing.preparePathCommands(
        props.pathCommands,
        drawing: drawing,
        antialiasing: antialiasing
      )
      let next = CanvasDrawState(
        width: w,
        height: h,
        drawing: drawing,
        antialiasing: antialiasing,
        outset: outset,
        outlineWidth: outlineWidth,
        pathCommands: commands,
        pathFillRule: props.pathFillRule,
        cornerRadius: props.cornerRadius,
        gradient: emptyPath ? nil : props.gradient,
        fillColor: fill,
        strokeColor: strokeColor,
        strokeWidth: strokeWidth,
        fallbackScaleX: fallbackScaleX,
        fallbackScaleY: fallbackScaleY,
        fallbackRotationDegrees: fallbackRotation
      )
      if !wasRecycled && prev == next {
        return
      }
      canvasDrawCache[id] = next
      let hadPriorDrawing = prev != nil || wasRecycled

      let sizeChanged = prev == nil || prev?.width != w || prev?.height != h
      let fallbackTransformChanged = prev == nil
        || prev?.fallbackScaleX != fallbackScaleX
        || prev?.fallbackScaleY != fallbackScaleY
        || prev?.fallbackRotationDegrees != fallbackRotation
      let pathChanged: Bool = {
        guard let prev else { return true }
        if prev.pathCommands != next.pathCommands || prev.pathFillRule != next.pathFillRule
          || prev.drawing != next.drawing || prev.antialiasing != next.antialiasing
          || prev.outset != outset || prev.outlineWidth != outlineWidth
          || fallbackTransformChanged {
          return true
        }
        if next.pathCommands.isEmpty {
          return sizeChanged || prev.cornerRadius != next.cornerRadius
            || prev.strokeWidth != next.strokeWidth
        }
        return false
      }()
      let fillChanged: Bool = {
        guard let prev else { return true }
        if prev.gradient != next.gradient || prev.fillColor != next.fillColor {
          return true
        }
        if next.gradient != nil && sizeChanged {
          return true
        }
        return false
      }()
      let strokeChanged: Bool = {
        guard let prev else { return true }
        return prev.strokeColor != next.strokeColor || prev.strokeWidth != next.strokeWidth
          || prev.drawing.strokeStyle != next.drawing.strokeStyle
      }()

      func finalizePathCommands(_ raw: [Double]) -> [NativeAPI.PathCommand] {
        let transformed = visualPlan.applyCanvasPathTransformFallback
          ? DesktopVisualCapabilityResolver.transformPathCommands(
            raw,
            width: canvasWidth,
            height: canvasHeight,
            scaleX: fallbackScaleX,
            scaleY: fallbackScaleY,
            rotationDegrees: fallbackRotation
          )
          : raw
        return Self.decodePathCommands(transformed)
      }

      if pathChanged {
        if !commands.isEmpty {
          canvas.setPath(finalizePathCommands(commands), evenOdd: props.pathFillRule == 0)
        } else if box && w > 0 && h > 0 {
          let inset = pen != nil && drawing.stroke == .inside ? strokeWidth / 2 : 0
          let frame = CGRect(x: outset, y: outset, width: w, height: h).insetBy(dx: inset, dy: inset)
          let outline = drawing.outline(
            in: frame, radius: max(0, props.cornerRadius - inset), lineWidth: outlineWidth)
          let raw = NativeAPICanvasAntialiasing.preparePathCommands(
            outline.commands,
            drawing: drawing,
            antialiasing: antialiasing
          )
          canvas.setPath(finalizePathCommands(raw), evenOdd: ring)
        } else if !emptyPath && w > 0 && h > 0 {
          // Inset stroked box shapes by half the stroke width so strokes drawn
          // centered on the path lie completely within the canvas bounds instead
          // of being clipped in half along all four edges by GtkDrawingArea/Win2D.
          let inset = strokeWidth > 0 ? min(strokeWidth * 0.5, min(w, h) * 0.5) : 0
          let rect = CGRect(
            x: inset,
            y: inset,
            width: max(0, w - inset * 2),
            height: max(0, h - inset * 2)
          )
          let radius = props.cornerRadius > 0 ? max(0, props.cornerRadius - inset) : 0
          let rectPath = Path(roundedRect: rect, cornerRadius: radius)
          let raw = NativeAPICanvasAntialiasing.preparePathCommands(
            rectPath.commands,
            drawing: drawing,
            antialiasing: antialiasing
          )
          canvas.setPath(finalizePathCommands(raw), evenOdd: false)
        } else if hadPriorDrawing {
          canvas.setPath([], evenOdd: false)
        }
      }

      if fillChanged {
        if let grad = next.gradient, !grad.colors.isEmpty {
          let stops = Self.nativeGradientStops(grad)
          switch grad.kind {
          case .linear:
            canvas.setLinearGradient(
              NativeAPI.Point(x: Double(grad.start.x) * w, y: Double(grad.start.y) * h),
              end: NativeAPI.Point(x: Double(grad.end.x) * w, y: Double(grad.end.y) * h),
              stops: stops
            )
          case .radial:
            canvas.setRadialGradient(
              NativeAPI.Point(x: Double(grad.start.x) * w, y: Double(grad.start.y) * h),
              startRadius: grad.startRadius,
              endRadius: grad.endRadius > 0 ? grad.endRadius : max(w, h) * 0.5,
              stops: stops
            )
          case .angular:
            canvas.setAngularGradient(
              NativeAPI.Point(x: Double(grad.start.x) * w, y: Double(grad.start.y) * h),
              startAngleDegrees: grad.startAngle,
              endAngleDegrees: grad.endAngle,
              stops: stops
            )
          }
        } else if let fill {
          canvas.setFillColor(Self.nativeColor(fill))
        } else if hadPriorDrawing {
          canvas.clearFill()
        }
      }

      if strokeChanged {
        if let strokeColor, strokeWidth > 0 {
          if let pen {
            let style = NativeAPI.CanvasStrokeStyle(
              width: strokeWidth,
              lineCap: .init(rawValue: CInt(pen.lineCap.rawValue)) ?? .butt,
              lineJoin: .init(rawValue: CInt(pen.lineJoin.rawValue)) ?? .miter,
              miterLimit: Double(pen.miterLimit), dashPhase: Double(pen.dashPhase))
            canvas.setStrokeStyle(
              Self.nativeColor(strokeColor), style: style,
              dashes: pen.dash.map { NativeAPI.StrokeDash(length: Double($0)) })
          } else {
            canvas.setStroke(Self.nativeColor(strokeColor), width: strokeWidth)
          }
        } else if hadPriorDrawing {
          canvas.clearStroke()
        }
      }
    }

    // MARK: - Native control intrinsic measurement

    nonisolated static func controlMeasureSpec(
      for request: ControlMeasureRequest
    ) -> (options: NativeAPI.ControlMeasureOptions, items: [String])? {
      let fontFamily = request.font.flatMap { $0.family.isEmpty ? nil : $0.family }
      let fontSize: Double = request.font.flatMap {
        let size = Double($0.size)
        return (size.isFinite && size > 0) ? size : nil
      } ?? 0
      let fontWeight: CInt = request.font.map { CInt($0.weight.value.rounded()) } ?? 0
      let italic = request.font?.isItalic ?? false

      switch request.kind {
      case .button where !request.isPlain:
        return (
          NativeAPI.ControlMeasureOptions(
            kind: .button,
            text: request.label,
            fontFamily: fontFamily,
            fontSize: fontSize,
            fontWeight: fontWeight,
            italic: italic,
            checked: false,
            selectedIndex: -1
          ),
          []
        )

      case .checkbox:
        return (
          NativeAPI.ControlMeasureOptions(
            kind: .checkbox,
            text: request.label,
            fontFamily: fontFamily,
            fontSize: fontSize,
            fontWeight: fontWeight,
            italic: italic,
            checked: false,
            selectedIndex: -1
          ),
          []
        )

      case .picker:
        let sample = request.label.isEmpty ? request.placeholder : request.label
        let items = sample.isEmpty ? [] : [sample]
        let selectedIndex: CInt = sample.isEmpty ? -1 : 0
        return (
          NativeAPI.ControlMeasureOptions(
            kind: .picker,
            text: sample.isEmpty ? nil : sample,
            fontFamily: fontFamily,
            fontSize: fontSize,
            fontWeight: fontWeight,
            italic: italic,
            checked: false,
            selectedIndex: selectedIndex
          ),
          items
        )

      default:
        return nil
      }
    }

    nonisolated static func validatedControlMeasureSize(
      _ result: NativeAPI.ControlMeasureResult
    ) -> CrossSwiftUIRuntime.Size? {
      guard result.valid else { return nil }
      var width = result.naturalSize.width.isFinite ? result.naturalSize.width : 0
      var height = result.naturalSize.height.isFinite ? result.naturalSize.height : 0
      if result.hasMinimumSize {
        if result.minimumSize.width.isFinite {
          width = max(width, result.minimumSize.width)
        }
        if result.minimumSize.height.isFinite {
          height = max(height, result.minimumSize.height)
        }
      }
      guard width > 0 && height > 0 else { return nil }
      return CrossSwiftUIRuntime.Size(width: width, height: height)
    }

    private func measureNativeControl(
      for request: ControlMeasureRequest
    ) -> CrossSwiftUIRuntime.Size? {
      guard let spec = Self.controlMeasureSpec(for: request) else { return nil }
      let result = NativeAPI.View.measureControl(spec.options, items: spec.items, window: window)
      return Self.validatedControlMeasureSize(result)
    }

    private func measureNativeControlIntrinsicSize(
      _ request: ControlMeasureRequest
    ) -> CrossSwiftUIRuntime.Size? {
      switch request.kind {
      case .toggle:
        if let cached = intrinsicChromeCache[.toggle] {
          return request.label.isEmpty ? cached : nil
        }
        guard let toggle = NativeAPI.Toggle.create(false) else { return nil }
        defer { toggle.dispose() }
        let s = toggle.intrinsicSize
        guard s.width > 0 && s.height > 0 else { return nil }
        let size = CrossSwiftUIRuntime.Size(width: s.width, height: s.height)
        intrinsicChromeCache[.toggle] = size
        return request.label.isEmpty ? size : nil

      case .checkbox:
        let cacheEmptyChrome = request.label.isEmpty && request.font == nil
        if cacheEmptyChrome, let cached = intrinsicChromeCache[.checkbox] {
          return cached
        }
        guard let size = measureNativeControl(for: request) else { return nil }
        if cacheEmptyChrome {
          intrinsicChromeCache[.checkbox] = size
        }
        return size

      case .slider:
        if let cached = intrinsicChromeCache[.slider] {
          return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? cached.width, height: cached.height)
        }
        guard let slider = NativeAPI.Slider.create(0, maxValue: 1, value: 0.5) else { return nil }
        defer { slider.dispose() }
        let s = slider.intrinsicSize
        guard s.height > 0 else { return nil }
        let size = CrossSwiftUIRuntime.Size(width: max(120, s.width), height: s.height)
        intrinsicChromeCache[.slider] = size
        return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? size.width, height: size.height)

      case .progressIndicator:
        if let cached = intrinsicChromeCache[.progressIndicator] {
          return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? cached.width, height: cached.height)
        }
        guard let bar = NativeAPI.ProgressBar.create(0.5) else { return nil }
        defer { bar.dispose() }
        let s = bar.intrinsicSize
        guard s.height > 0 else { return nil }
        let size = CrossSwiftUIRuntime.Size(width: max(120, s.width), height: s.height)
        intrinsicChromeCache[.progressIndicator] = size
        return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? size.width, height: size.height)

      case .button where !request.isPlain:
        return measureNativeControl(for: request)

      case .picker:
        return measureNativeControl(for: request)

      default:
        return nil
      }
    }

    // MARK: - Conversion helpers

    private func loadNativeImage(props: NativeNodeProps) -> NativeAPI.Image? {
      let cacheKey = props.imagePath
      if !cacheKey.isEmpty, let cached = imageCache.value(forKey: cacheKey) {
        return cached
      }
      let loaded: NativeAPI.Image?
      if let data = props.imageData, !data.isEmpty {
        loaded = NativeAPI.Image.fromBytes(toNativeData(data))
      } else if cacheKey.hasPrefix("mem://"),
        let data = ImageFrameStore.shared.bytes(for: cacheKey),
        !data.isEmpty
      {
        loaded = NativeAPI.Image.fromBytes(toNativeData(data))
      } else if cacheKey.hasPrefix("data:"),
        let comma = cacheKey.firstIndex(of: ",")
      {
        let payload = String(cacheKey[cacheKey.index(after: comma)...])
        loaded = payload.isEmpty ? nil : NativeAPI.Image.fromBase64(payload)
      } else if !cacheKey.isEmpty {
        loaded = NativeAPI.Image.fromFile(cacheKey)
      } else {
        loaded = nil
      }
      if let loaded, !cacheKey.isEmpty {
        imageCache.setValue(loaded, forKey: cacheKey)
      }
      return loaded
    }

    private static func aspectFitRect(
      natural: CrossSwiftUIRuntime.Size,
      inside container: CrossSwiftUIRuntime.Rect
    ) -> CrossSwiftUIRuntime.Rect {
      guard natural.width > 0 && natural.height > 0 && container.width > 0 && container.height > 0
      else {
        return container
      }
      let scale = min(container.width / natural.width, container.height / natural.height)
      let w = natural.width * scale
      let h = natural.height * scale
      return CrossSwiftUIRuntime.Rect(
        x: container.origin.x + (container.width - w) * 0.5,
        y: container.origin.y + (container.height - h) * 0.5,
        width: w,
        height: h
      )
    }

    private static func nativeColor(_ color: CrossSwiftUIRuntime.Color) -> NativeAPI.Color {
      func byte(_ v: Double) -> UInt8 {
        UInt8(max(0, min(255, (v * 255.0).rounded())))
      }
      return NativeAPI.Color(
        r: byte(color.red),
        g: byte(color.green),
        b: byte(color.blue),
        a: byte(color.opacity)
      )
    }

    private static func nativeTextAlignment(
      _ alignment: CrossSwiftUIRuntime.TextAlignment
    ) -> NativeAPI.TextAlignment {
      switch alignment {
      case .leading: return .start
      case .center: return .center
      case .trailing: return .end
      }
    }

    private static func nativeGradientStops(_ grad: LinearGradient.Data) -> [NativeAPI.GradientStop] {
      let count = grad.colors.count
      guard count > 0 else { return [] }
      return grad.colors.enumerated().map { idx, color in
        let location: Double
        if idx < grad.locations.count {
          location = grad.locations[idx]
        } else if count == 1 {
          location = 0.0
        } else {
          location = Double(idx) / Double(count - 1)
        }
        return NativeAPI.GradientStop(color: nativeColor(color), location: location)
      }
    }

    private static func decodePathCommands(_ raw: [Double]) -> [NativeAPI.PathCommand] {
      var result: [NativeAPI.PathCommand] = []
      var i = 0
      while i < raw.count {
        let op = Int(raw[i])
        switch op {
        case 0, 1:
          guard i + 2 < raw.count else { return result }
          result.append(
            NativeAPI.PathCommand(
              op: CInt(op),
              x1: raw[i + 1],
              y1: raw[i + 2],
              x2: 0,
              y2: 0,
              x3: 0,
              y3: 0
            )
          )
          i += 3
        case 2:
          guard i + 6 < raw.count else { return result }
          result.append(
            NativeAPI.PathCommand(
              op: 2,
              x1: raw[i + 1],
              y1: raw[i + 2],
              x2: raw[i + 3],
              y2: raw[i + 4],
              x3: raw[i + 5],
              y3: raw[i + 6]
            )
          )
          i += 7
        case 3:
          result.append(NativeAPI.PathCommand(op: 3, x1: 0, y1: 0, x2: 0, y2: 0, x3: 0, y3: 0))
          i += 1
        default:
          return result
        }
      }
      return result
    }
  }
#endif
